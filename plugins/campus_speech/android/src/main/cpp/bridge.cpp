#include <jni.h>
#include "whisper.h"
#include <atomic>
#include <memory>
#include <string>
#include <vector>
#include <stdexcept>
#include <chrono>
namespace { std::atomic<bool> cancelled{false};
std::atomic<int64_t> deadline_ms{0};
int64_t now_ms() { return std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now().time_since_epoch()).count(); }
bool aborted(void*) { return cancelled.load() || now_ms()>=deadline_ms.load(); } }
extern "C" JNIEXPORT void JNICALL Java_id_campus_offline_CampusSpeechPlugin_cancelNative(JNIEnv*,jclass) { cancelled=true; }
extern "C" JNIEXPORT jbyteArray JNICALL Java_id_campus_offline_CampusSpeechPlugin_transcribeNative(
    JNIEnv * e,jclass,jstring path,jfloatArray pcm) {
    try {
        cancelled=false;
        deadline_ms.store(now_ms()+180000);
        const char * raw=e->GetStringUTFChars(path,nullptr); std::string model(raw); e->ReleaseStringUTFChars(path,raw);
        auto cp=whisper_context_default_params(); cp.use_gpu=false;
        std::unique_ptr<whisper_context,decltype(&whisper_free)> ctx(whisper_init_from_file_with_params(model.c_str(),cp),whisper_free);
        if(!ctx) throw std::runtime_error("Model Whisper gagal dimuat.");
        auto n=e->GetArrayLength(pcm);
        if(n<1600 || n>960000) throw std::runtime_error("Audio harus 0,1–60 detik.");
        std::vector<float> samples(n); e->GetFloatArrayRegion(pcm,0,n,samples.data());
        auto params=whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
        params.n_threads=2; params.language="auto"; params.translate=false;
        params.no_context=true; params.print_progress=false; params.print_realtime=false; params.print_timestamps=false;
        params.suppress_blank=true; params.suppress_nst=true;
        params.abort_callback=aborted;
        if(whisper_full(ctx.get(),params,samples.data(),n)!=0 || aborted(nullptr)) throw std::runtime_error("Transkripsi gagal atau dibatalkan.");
        std::string result;
        for(int i=0;i<whisper_full_n_segments(ctx.get());i++) {
            result += "["+std::to_string(whisper_full_get_segment_t0(ctx.get(),i)/100.0)+"–"+
                std::to_string(whisper_full_get_segment_t1(ctx.get(),i)/100.0)+" dtk] ";
            result += whisper_full_get_segment_text(ctx.get(),i); result+='\n';
        }
        auto out=e->NewByteArray(result.size());
        e->SetByteArrayRegion(out,0,result.size(),reinterpret_cast<const jbyte*>(result.data())); return out;
    } catch(const std::exception & ex) {
        e->ThrowNew(e->FindClass("java/lang/RuntimeException"),ex.what()); return nullptr;
    }
}
