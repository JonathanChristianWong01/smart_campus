package id.campus.offline;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Matrix;
import android.media.ExifInterface;
import android.media.MediaMetadataRetriever;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicBoolean;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodChannel;

/** Local files only. All decoding and inference run off the UI thread. */
public class CampusVisionPlugin implements FlutterPlugin {
    private MethodChannel channel;
    private CampusOfflineTts tts;
    private static volatile MethodChannel progressChannel;
    public static void emitProgress(String stage,byte[] bytes) {
        final MethodChannel c=progressChannel;if(c==null)return;
        final Map<String,Object> data=new HashMap<>();data.put("stage",stage);
        data.put("text",new String(bytes,StandardCharsets.UTF_8));
        new Handler(Looper.getMainLooper()).post(()->{if(progressChannel==c)c.invokeMethod("progress",data);});
    }
    private final ExecutorService worker=Executors.newSingleThreadExecutor();
    private final Handler main=new Handler(Looper.getMainLooper());
    private final AtomicBoolean cancelled=new AtomicBoolean(false);
    private final AtomicBoolean running=new AtomicBoolean(false);
    private Context context;
    private static boolean nativeReady=false;
    private static String nativeError="";
    static { try { System.loadLibrary("campus_vision"); nativeReady=true; }
             catch(Throwable t) { nativeError=t.toString(); } }
    private static native byte[] visionNative(String model,String proj,byte[] prompt,String image,int output,boolean lightText);
    private static native void releaseNative();
    private static native void cancelNative();

    @Override public void onAttachedToEngine(FlutterPluginBinding binding) {
        context=binding.getApplicationContext();
        channel=new MethodChannel(binding.getBinaryMessenger(),"campus_vision");
        progressChannel=channel;
        tts=new CampusOfflineTts(context);
        channel.setMethodCallHandler((call,result)->{
            if(call.method.equals("ttsSpeak")){tts.speak((String)call.argument("text"),result);return;}
            if(call.method.equals("ttsStop")){tts.stop();result.success(null);return;}
            if(call.method.equals("cancel")) {
                cancelled.set(true); if(nativeReady) cancelNative(); result.success(null); return;
            }
            if(!running.compareAndSet(false,true)) { result.error("BUSY","Mesin visual sedang digunakan.",null); return; }
            cancelled.set(false);
            worker.execute(()->{
                try {
                    Object value;
                    switch(call.method) {
                        case "ocrPhoto": value=CampusMediaOcr.photo(context,(String)call.argument("path"),cancelled); break;
                        case "ocrVideo": value=CampusMediaOcr.video(context,(String)call.argument("path"),cancelled); break;
                        case "ocrPdf": value=CampusMediaOcr.pdf(context,(String)call.argument("path"),cancelled); break;
                        case "photo": value=photo((String)call.argument("path")); break;
                        case "video": value=video((String)call.argument("path")); break;
                        case "inferText":
                        case "infer":
                            requireNative();
                            byte[] bytes=visionNative((String)call.argument("model"),(String)call.argument("projector"),
                                ((String)call.argument("prompt")).getBytes(StandardCharsets.UTF_8),
                                (String)call.argument("image"),(Integer)call.argument("output"),call.method.equals("inferText"));
                            if(cancelled.get()) throw new Exception("Dibatalkan.");
                            value=new String(bytes,StandardCharsets.UTF_8); break;
                        case "release": if(nativeReady) releaseNative(); value=null; break;
                        case "cleanup": cleanup(); value=null; break;
                        default: throw new Exception("Metode tidak didukung.");
                    }
                    final Object answer=value; main.post(()->{running.set(false); result.success(answer);});
                } catch(Throwable e) { main.post(()->{running.set(false); result.error("VISION",e.getMessage(),null);}); }
            });
        });
    }
    private void requireNative() throws Exception {
        if(!nativeReady) throw new Exception("Native ARM64 gagal dimuat: "+nativeError);
    }
    private File tempDir() throws Exception {
        File d=new File(context.getCacheDir(),"campus_mm_frames");
        if(!d.isDirectory()&&!d.mkdirs()) throw new Exception("Tidak dapat membuat cache frame."); return d;
    }
    private String save(Bitmap bitmap,int number) throws Exception {
        if(cancelled.get()) { bitmap.recycle(); throw new Exception("Dibatalkan."); }
        File file=new File(tempDir(),"frame_"+number+".jpg");
        try(FileOutputStream out=new FileOutputStream(file)) {
            if(!bitmap.compress(Bitmap.CompressFormat.JPEG,85,out)) throw new Exception("Gagal menyimpan frame.");
        } finally { bitmap.recycle(); }
        return file.getAbsolutePath();
    }
    private Bitmap scale(Bitmap b) {
        int w=b.getWidth(),h=b.getHeight(); float factor=Math.min(1f,448f/Math.max(w,h));
        Bitmap scaled=Bitmap.createScaledBitmap(b,Math.max(1,Math.round(w*factor)),Math.max(1,Math.round(h*factor)),true);
        if(scaled!=b) b.recycle(); return scaled;
    }
    private Map<String,Object> photo(String path) throws Exception {
        cleanup(); File source=new File(path);
        if(source.length()>20L*1024*1024) throw new Exception("Foto maksimal 20 MB.");
        BitmapFactory.Options opt=new BitmapFactory.Options();opt.inJustDecodeBounds=true;
        BitmapFactory.decodeFile(path,opt);
        if(opt.outWidth<=0||opt.outHeight<=0) throw new Exception("Foto tidak terbaca. Gunakan JPG/PNG.");
        int sample=1;
        while(Math.max(opt.outWidth,opt.outHeight)/sample>896)sample*=2;
        opt.inJustDecodeBounds=false;opt.inSampleSize=sample;
        Bitmap b=BitmapFactory.decodeFile(path,opt);
        if(b==null) throw new Exception("Foto gagal didekode.");
        try {
            ExifInterface exif=new ExifInterface(path);
            int orientation=exif.getAttributeInt(ExifInterface.TAG_ORIENTATION,ExifInterface.ORIENTATION_NORMAL);
            Matrix m=new Matrix();
            switch(orientation) {
                case 2:m.setScale(-1,1);break;
                case 3:m.setRotate(180);break;
                case 4:m.setRotate(180);m.postScale(-1,1);break;
                case 5:m.setRotate(90);m.postScale(-1,1);break;
                case 6:m.setRotate(90);break;
                case 7:m.setRotate(-90);m.postScale(-1,1);break;
                case 8:m.setRotate(-90);break;
            }
            if(!m.isIdentity()) {
                Bitmap rotated=Bitmap.createBitmap(b,0,0,b.getWidth(),b.getHeight(),m,true);
                if(rotated!=b)b.recycle();b=rotated;
            }
        } catch(java.io.IOException ignored) { /* PNG without EXIF remains usable. */ }
        String out=save(scale(b),0);
        Map<String,Object> result=new HashMap<>();result.put("frames",Arrays.asList(out));
        result.put("times",Arrays.asList(0.0));return result;
    }
    private Map<String,Object> video(String path) throws Exception {
        cleanup();
        if(Build.VERSION.SDK_INT<27)throw new Exception("Ekstraksi video hemat RAM memerlukan Android 8.1/API27+. Foto/chat tersedia pada API24+.");
        if(new File(path).length()>150L*1024*1024)throw new Exception("Video maksimal 150 MB.");
        MediaMetadataRetriever retriever=new MediaMetadataRetriever();
        try {
            retriever.setDataSource(path);
            String raw=retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION);
            long duration=raw==null?0:Long.parseLong(raw);
            if(duration<=0||duration>60000)throw new Exception("Video harus berdurasi maksimal 60 detik. Potong video terlebih dahulu.");
            int count=(int)Math.min(6,Math.max(1,(duration+4999)/5000));
            List<String> frames=new ArrayList<>();List<Double> times=new ArrayList<>();
            for(int i=0;i<count;i++) {
                if(cancelled.get())throw new Exception("Dibatalkan.");
                long ms=(duration*i)/count;
                Bitmap b=retriever.getScaledFrameAtTime(ms*1000,MediaMetadataRetriever.OPTION_CLOSEST,448,448);
                if(b==null)throw new Exception("Frame video tidak dapat diambil. Coba MP4 H.264.");
                frames.add(save(scale(b),i));times.add(ms/1000.0);
            }
            Map<String,Object> result=new HashMap<>();result.put("frames",frames);result.put("times",times);
            result.put("duration",duration/1000.0);return result;
        } finally { retriever.release(); }
    }
    private void cleanup() throws Exception {
        File[] files=tempDir().listFiles();
        if(files!=null)for(File f:files)if(f.isFile()&&!f.delete())throw new Exception("Cache frame tidak dapat dihapus.");
    }
    @Override public void onDetachedFromEngine(FlutterPluginBinding binding) {
        progressChannel=null; if(tts!=null)tts.close();
        channel.setMethodCallHandler(null);cancelled.set(true);if(nativeReady)cancelNative();
        worker.execute(()->{if(nativeReady)releaseNative(); try{cleanup();}catch(Exception ignored){}});
        worker.shutdown();
    }
}
