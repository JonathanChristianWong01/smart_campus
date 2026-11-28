#include <jni.h>
#include "llama.h"
#include "mtmd.h"
#include "mtmd-helper.h"
#include <atomic>
#include <memory>
#include <string>
#include <vector>
#include <stdexcept>
#include <mutex>
#include <algorithm>
#include <chrono>

namespace {
std::atomic<bool> cancelled{false};
std::once_flag backend_once;
llama_model * model = nullptr;
llama_context * context = nullptr;
mtmd_context * vision = nullptr;
std::string current_model, current_projector;
bool current_light=false;
jbyteArray output(JNIEnv *, const std::string &);
thread_local JNIEnv * event_env = nullptr;
thread_local jclass event_class = nullptr;
thread_local std::chrono::steady_clock::time_point deadline;
bool timed_out() { return std::chrono::steady_clock::now() >= deadline; }
bool aborted(void *) { return cancelled.load() || timed_out(); }
void progress(const std::string & stage, const std::string & text="") {
    if (!event_env || !event_class) return;
    auto method=event_env->GetStaticMethodID(event_class,"emitProgress","(Ljava/lang/String;[B)V");
    if (!method) { event_env->ExceptionClear(); return; }
    auto label=event_env->NewStringUTF(stage.c_str());
    auto bytes=output(event_env,text);
    event_env->CallStaticVoidMethod(event_class,method,label,bytes);
    event_env->DeleteLocalRef(label);event_env->DeleteLocalRef(bytes);
    if(event_env->ExceptionCheck()) event_env->ExceptionClear();
}
bool load_progress(float, void *) { return !aborted(nullptr); }
std::string path(JNIEnv * e, jstring s) {
    if (!s) return "";
    const char * p = e->GetStringUTFChars(s, nullptr);
    std::string out(p); e->ReleaseStringUTFChars(s,p); return out;
}
std::string utf8(JNIEnv * e, jbyteArray bytes) {
    jsize len = e->GetArrayLength(bytes);
    std::string out(len,'\0');
    e->GetByteArrayRegion(bytes,0,len,reinterpret_cast<jbyte*>(out.data())); return out;
}
jbyteArray output(JNIEnv * e, const std::string & s) {
    auto out=e->NewByteArray(s.size());
    e->SetByteArrayRegion(out,0,s.size(),reinterpret_cast<const jbyte*>(s.data())); return out;
}
void release_all() {
    if (vision) mtmd_free(vision);
    if (context) llama_free(context);
    if (model) llama_model_free(model);
    vision=nullptr; context=nullptr; model=nullptr;
    current_model.clear(); current_projector.clear();
}
void ensure(const std::string & m, const std::string & p, bool with_image, bool light) {
    std::call_once(backend_once, [] { llama_backend_init(); });
    if (!model || current_model!=m || current_light!=light) {
        release_all();
        auto mp=llama_model_default_params(); mp.n_gpu_layers=0; mp.use_mmap=true; mp.use_mlock=false;
        progress(light ? "Memuat model CHAT ringan 0.5B..." : "Memuat model VISUAL Qwen VL...");
        mp.progress_callback=load_progress;
        model=llama_model_load_from_file(m.c_str(),mp);
        if (!model) throw std::runtime_error("Model gagal dimuat. Periksa file dan ruang RAM.");
        progress("Menyiapkan konteks dan RAM...");
        auto cp=llama_context_default_params();
        cp.n_ctx=light ? 1536 : 4096; cp.n_batch=light ? 64 : 128; cp.n_ubatch=light ? 64 : 128;
        cp.n_threads=2; cp.n_threads_batch=2;
        cp.abort_callback=aborted;
        context=llama_init_from_model(model,cp);
        if (!context) { release_all(); throw std::runtime_error("Konteks model gagal dibuat; periksa RAM."); }
        current_model=m; current_light=light;
    }
    if (with_image && (!vision || current_projector!=p)) {
        if (vision) { mtmd_free(vision); vision=nullptr; }
        auto vp=mtmd_context_params_default(); vp.use_gpu=false; vp.n_threads=2; vp.print_timings=false;
        progress("Memuat projector gambar...");
        vision=mtmd_init_from_file(p.c_str(),model,vp);
        if (!vision || !mtmd_support_vision(vision)) throw std::runtime_error("Projector tidak cocok dengan model vision.");
        current_projector=p;
    }
}
std::vector<llama_token> tokenize(const llama_vocab * vocab, const std::string & prompt) {
    int count=llama_tokenize(vocab,prompt.c_str(),prompt.size(),nullptr,0,true,true);
    if (count==0) throw std::runtime_error("Prompt kosong.");
    std::vector<llama_token> tokens(count<0 ? -count : count);
    count=llama_tokenize(vocab,prompt.c_str(),prompt.size(),tokens.data(),tokens.size(),true,true);
    if (count<0) throw std::runtime_error("Tokenizer gagal.");
    tokens.resize(count); return tokens;
}
}
extern "C" JNIEXPORT void JNICALL Java_id_campus_offline_CampusVisionPlugin_cancelNative(JNIEnv*,jclass) {
    cancelled.store(true);
}
extern "C" JNIEXPORT void JNICALL Java_id_campus_offline_CampusVisionPlugin_releaseNative(JNIEnv*,jclass) {
    release_all();
}
extern "C" JNIEXPORT jbyteArray JNICALL Java_id_campus_offline_CampusVisionPlugin_visionNative(
    JNIEnv * e,jclass klass,jstring jm,jstring jp,jbyteArray jq,jstring ji,jint limit,jboolean jl) {
    try {
        cancelled.store(false);
        event_env=e; event_class=klass;
        deadline=std::chrono::steady_clock::now()+std::chrono::seconds(300);
        const auto m=path(e,jm),p=path(e,jp),image=path(e,ji);
        const auto prompt=utf8(e,jq);
        const bool light=jl==JNI_TRUE;
        if(light && !image.empty()) throw std::runtime_error("Jalur chat tidak menerima gambar.");
        ensure(m,p,!image.empty(),light);
        if (aborted(nullptr)) throw std::runtime_error("Dibatalkan atau batas 300 detik tercapai.");
        progress("Membaca pertanyaan / gambar...");
        llama_memory_clear(llama_get_memory(context),true);
        const auto * vocab=llama_model_get_vocab(model);
        llama_pos pos=0;
        const int max_output=limit<64 ? 64 : (limit>384 ? 384 : limit);
        if (!image.empty()) {
            std::unique_ptr<mtmd_bitmap,decltype(&mtmd_bitmap_free)> bitmap(
                mtmd_helper_bitmap_init_from_file(vision,image.c_str()),mtmd_bitmap_free);
            if (!bitmap) throw std::runtime_error("Gambar tidak dapat dibaca mesin vision.");
            std::unique_ptr<mtmd_input_chunks,decltype(&mtmd_input_chunks_free)> chunks(
                mtmd_input_chunks_init(),mtmd_input_chunks_free);
            mtmd_input_text input{prompt.c_str(),true,true};
            const mtmd_bitmap * ptr=bitmap.get();
            if (mtmd_tokenize(vision,chunks.get(),&input,&ptr,1)) throw std::runtime_error("Tokenisasi gambar gagal.");
            if (mtmd_helper_get_n_tokens(chunks.get()) + max_output + 32 > 4096) throw std::runtime_error("Konteks gambar terlalu besar. Gunakan gambar lebih sederhana.");
            if (mtmd_helper_eval_chunks(vision,context,chunks.get(),0,0,128,true,&pos)) throw std::runtime_error("Evaluasi vision gagal atau dihentikan.");
        } else {
            auto tokens=tokenize(vocab,prompt);
            if (tokens.size()+max_output+32>(light ? 1536u : 4096u)) throw std::runtime_error("Prompt terlalu panjang; kurangi konteks.");
            for (size_t i=0;i<tokens.size();i+=(light ? 64 : 128)) {
                int n=std::min<size_t>(light ? 64 : 128,tokens.size()-i);
                auto batch=llama_batch_get_one(tokens.data()+i,n);
                const int rc=llama_decode(context,batch);
                if (rc) throw std::runtime_error(timed_out() ? "Batas 300 detik saat evaluasi teks." : cancelled.load() ? "Evaluasi dibatalkan pengguna." : "Evaluasi teks gagal; kode llama_decode="+std::to_string(rc));
            }
            pos=tokens.size();
        }
        std::unique_ptr<llama_sampler,decltype(&llama_sampler_free)> sampler(llama_sampler_init_greedy(),llama_sampler_free);
        std::string response;
        progress("Menghasilkan jawaban...");
        for (int i=0;i<max_output && !aborted(nullptr);i++) {
            auto token=llama_sampler_sample(sampler.get(),context,-1);
            if (llama_vocab_is_eog(vocab,token)) break;
            std::vector<char> piece(256);
            int n=llama_token_to_piece(vocab,token,piece.data(),piece.size(),0,true);
            if(n<0) { piece.resize(-n); n=llama_token_to_piece(vocab,token,piece.data(),piece.size(),0,true); }
            if(n>0) response.append(piece.data(),n);
            if(i%4==0) progress("Menghasilkan jawaban (teks sementara)...",response);
            if (pos>=(light ? 1536 : 4096)) break;
            llama_pos token_pos=pos++;
            int32_t nseq=1; llama_seq_id seq=0; llama_seq_id * seqptr=&seq; int8_t logits=1;
            llama_batch batch{}; batch.n_tokens=1; batch.token=&token; batch.pos=&token_pos;
            batch.n_seq_id=&nseq; batch.seq_id=&seqptr; batch.logits=&logits;
            if (llama_decode(context,batch)) throw std::runtime_error("Generasi gagal atau dihentikan.");
        }
        if (aborted(nullptr)) throw std::runtime_error("Dibatalkan atau batas 300 detik tercapai. Teks sementara bukan jawaban final.");
        progress("Jawaban selesai.", response);
        return output(e,response);
    } catch (const std::exception & ex) {
        release_all();
        e->ThrowNew(e->FindClass("java/lang/RuntimeException"),ex.what()); return nullptr;
    }
}
