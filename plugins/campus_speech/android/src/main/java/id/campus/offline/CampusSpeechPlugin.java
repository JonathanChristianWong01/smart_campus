package id.campus.offline;

import android.media.*;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import java.nio.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicBoolean;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodChannel;

public class CampusSpeechPlugin implements FlutterPlugin {
    private MethodChannel channel;
    private final ExecutorService worker=Executors.newSingleThreadExecutor();
    private final Handler main=new Handler(Looper.getMainLooper());
    private final AtomicBoolean cancelled=new AtomicBoolean(false), running=new AtomicBoolean(false);
    private static boolean nativeReady=false;
    static { try {System.loadLibrary("campus_speech"); nativeReady=true;}catch(Throwable ignored){} }
    private static native byte[] transcribeNative(String model,float[] samples);
    private static native void cancelNative();
    @Override public void onAttachedToEngine(FlutterPluginBinding binding) {
        channel=new MethodChannel(binding.getBinaryMessenger(),"campus_speech");
        channel.setMethodCallHandler((call,result)->{
            if(call.method.equals("cancel")) {cancelled.set(true);if(nativeReady)cancelNative();result.success(null);return;}
            if(!call.method.equals("transcribe")){result.notImplemented();return;}
            if(!running.compareAndSet(false,true)){result.error("BUSY","Audio sedang diproses.",null);return;}
            cancelled.set(false);
            worker.execute(()->{
                try{
                    if(!nativeReady)throw new Exception("Mesin audio ARM64 gagal dimuat.");
                    float[] samples=decode((String)call.argument("path"));
                    Map<String,Object> value=new HashMap<>();
                    if(samples.length<1600){value.put("status","no_audio");value.put("text","");}
                    else {
                        double energy=0;for(float x:samples)energy+=x*x;
                        if(Math.sqrt(energy/samples.length)<0.002){value.put("status","silent");value.put("text","");}
                        else {
                            if(cancelled.get())throw new Exception("Dibatalkan.");
                            byte[] bytes=transcribeNative((String)call.argument("model"),samples);
                            if(cancelled.get())throw new Exception("Dibatalkan.");
                            value.put("status","transcribed");value.put("text",new String(bytes,StandardCharsets.UTF_8));
                        }
                    }
                    main.post(()->{running.set(false);result.success(value);});
                }catch(Throwable e){main.post(()->{running.set(false);result.error("AUDIO",e.getMessage(),null);});}
            });
        });
    }
    private float[] decode(String path)throws Exception{
        if(new java.io.File(path).length()>150L*1024*1024)throw new Exception("Video maksimal 150 MB.");
        MediaExtractor extractor=new MediaExtractor();MediaCodec codec=null;
        try{
            extractor.setDataSource(path);
            int track=-1;MediaFormat format=null;
            for(int i=0;i<extractor.getTrackCount();i++){
                MediaFormat f=extractor.getTrackFormat(i);String mime=f.getString(MediaFormat.KEY_MIME);
                if(mime!=null&&mime.startsWith("audio/")){track=i;format=f;break;}
            }
            if(track<0)return new float[0];
            if(format.containsKey(MediaFormat.KEY_DURATION)&&format.getLong(MediaFormat.KEY_DURATION)>61000000L)
                throw new Exception("Audio video terlalu panjang (maksimal 60 detik).");
            extractor.selectTrack(track);
            codec=MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME));
            codec.configure(format,null,null,0);codec.start();
            int rate=format.getInteger(MediaFormat.KEY_SAMPLE_RATE), channels=format.getInteger(MediaFormat.KEY_CHANNEL_COUNT);
            int encoding=AudioFormat.ENCODING_PCM_16BIT;
            boolean inputDone=false,outputDone=false;int outputCount=0;long frameIndex=0;
            double nextOutputFrame=0;
            float[] output=new float[960000];MediaCodec.BufferInfo info=new MediaCodec.BufferInfo();
            long deadline=SystemClock.elapsedRealtime()+90000;
            while(!outputDone&&outputCount<output.length){
                if(cancelled.get())throw new Exception("Dibatalkan.");
                if(SystemClock.elapsedRealtime()>deadline)throw new Exception("Decoder audio terlalu lama.");
                if(!inputDone){
                    int index=codec.dequeueInputBuffer(10000);
                    if(index>=0){
                        ByteBuffer in=codec.getInputBuffer(index);int size=extractor.readSampleData(in,0);
                        long timestamp=extractor.getSampleTime();
                        if(size<0||timestamp>=60000000L){codec.queueInputBuffer(index,0,0,0,MediaCodec.BUFFER_FLAG_END_OF_STREAM);inputDone=true;}
                        else {codec.queueInputBuffer(index,0,size,timestamp,0);extractor.advance();}
                    }
                }
                int index=codec.dequeueOutputBuffer(info,10000);
                if(index==MediaCodec.INFO_OUTPUT_FORMAT_CHANGED){
                    MediaFormat out=codec.getOutputFormat();
                    rate=out.getInteger(MediaFormat.KEY_SAMPLE_RATE);channels=out.getInteger(MediaFormat.KEY_CHANNEL_COUNT);
                    if(out.containsKey(MediaFormat.KEY_PCM_ENCODING))encoding=out.getInteger(MediaFormat.KEY_PCM_ENCODING);
                    if(rate<=0||channels<1||channels>8)throw new Exception("Format audio tidak didukung.");
                    if(encoding!=AudioFormat.ENCODING_PCM_16BIT&&encoding!=AudioFormat.ENCODING_PCM_FLOAT)
                        throw new Exception("Decoder harus menghasilkan PCM16 atau PCM float.");
                }else if(index>=0){
                    ByteBuffer raw=codec.getOutputBuffer(index);
                    if(raw!=null&&info.size>0){
                        raw.position(info.offset);raw.limit(info.offset+info.size);raw.order(ByteOrder.LITTLE_ENDIAN);
                        int width=encoding==AudioFormat.ENCODING_PCM_FLOAT?4:2;
                        while(raw.remaining()>=channels*width&&outputCount<output.length){
                            float sum=0;for(int c=0;c<channels;c++)sum+=(width==4?raw.getFloat():raw.getShort()/32768f);
                            float mono=Math.max(-1f,Math.min(1f,sum/channels));
                            if(Float.isNaN(mono)||Float.isInfinite(mono))mono=0;
                            while(nextOutputFrame<=frameIndex&&outputCount<output.length){
                                output[outputCount++]=mono;nextOutputFrame+=rate/16000.0;
                            }
                            frameIndex++;
                        }
                    }
                    outputDone=(info.flags&MediaCodec.BUFFER_FLAG_END_OF_STREAM)!=0;
                    codec.releaseOutputBuffer(index,false);
                }
            }
            return Arrays.copyOf(output,outputCount);
        }finally{
            if(codec!=null){try{codec.stop();}catch(Exception ignored){}codec.release();}
            extractor.release();
        }
    }
    @Override public void onDetachedFromEngine(FlutterPluginBinding binding){
        channel.setMethodCallHandler(null);cancelled.set(true);if(nativeReady)cancelNative();worker.shutdown();
    }
}
