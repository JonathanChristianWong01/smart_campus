package id.campus.offline;
import android.content.Context;
import android.graphics.*;
import android.graphics.pdf.PdfRenderer;
import android.media.ExifInterface;
import android.media.MediaMetadataRetriever;
import android.os.ParcelFileDescriptor;
import android.os.SystemClock;
import com.google.mlkit.vision.common.InputImage;
import com.google.mlkit.vision.text.TextRecognizer;
import com.google.mlkit.vision.text.TextRecognition;
import com.google.mlkit.vision.text.latin.TextRecognizerOptions;
import com.google.android.gms.tasks.Tasks;
import java.io.File;
import java.util.*;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
/** Bundled Latin OCR only. Not object recognition/QR decoding or cloud inference. */
final class CampusMediaOcr {
 static void check(AtomicBoolean cancel,long deadline)throws Exception{
  if(cancel.get())throw new Exception("Dibatalkan.");
  if(SystemClock.elapsedRealtime()>deadline)throw new Exception("Ekstraksi OCR melewati 90 detik.");
 }
 static String recognize(TextRecognizer reader,Bitmap bitmap)throws Exception{
  return Tasks.await(reader.process(InputImage.fromBitmap(bitmap,0)),20,TimeUnit.SECONDS).getText();
 }
 static Map<String,Object> result(String text,String scope){
  Map<String,Object> map=new HashMap<>();map.put("text",text.length()>50000?text.substring(0,50000):text);map.put("scope",scope);return map;
 }
 static Map<String,Object> photo(Context context,String path,AtomicBoolean cancel)throws Exception{
  if(new File(path).length()>20L*1024*1024)throw new Exception("Foto maksimal 20 MB.");
  long deadline=SystemClock.elapsedRealtime()+90000;
  check(cancel,deadline);BitmapFactory.Options o=new BitmapFactory.Options();o.inJustDecodeBounds=true;BitmapFactory.decodeFile(path,o);
  if(o.outWidth<=0||o.outHeight<=0)throw new Exception("Gambar tidak terbaca.");
  int n=1;while(Math.max(o.outWidth,o.outHeight)/n>1600)n*=2;
  o.inJustDecodeBounds=false;o.inSampleSize=n;Bitmap b=BitmapFactory.decodeFile(path,o);
  if(b==null)throw new Exception("Gambar gagal didekode.");
  TextRecognizer reader=TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS);
  try{
   try{
    int orientation=new ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION,ExifInterface.ORIENTATION_NORMAL);
    Matrix m=new Matrix();switch(orientation){case 2:m.setScale(-1,1);break;case 3:m.setRotate(180);break;case 4:m.setScale(1,-1);break;case 5:m.setRotate(90);m.postScale(-1,1);break;case 6:m.setRotate(90);break;case 7:m.setRotate(-90);m.postScale(-1,1);break;case 8:m.setRotate(-90);break;}
    if(!m.isIdentity()){Bitmap rotated=Bitmap.createBitmap(b,0,0,b.getWidth(),b.getHeight(),m,true);if(rotated!=b)b.recycle();b=rotated;}
   }catch(java.io.IOException ignored){}
   String text=recognize(reader,b);check(cancel,deadline);
   return result(text,"OCR Latin foto, sisi maksimal sekitar 1600 piksel; teks bisa salah. Bukan pemahaman semua objek dan bukan pembaca/validasi QRIS.");
  }finally{b.recycle();reader.close();}
 }
 static Map<String,Object> pdf(Context context,String path,AtomicBoolean cancel)throws Exception{
  if(new File(path).length()>5L*1024*1024)throw new Exception("Dokumen maksimal 5 MB.");
  long deadline=SystemClock.elapsedRealtime()+90000;
  TextRecognizer reader=TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS);
  try(ParcelFileDescriptor fd=ParcelFileDescriptor.open(new File(path),ParcelFileDescriptor.MODE_READ_ONLY);PdfRenderer pdf=new PdfRenderer(fd)){
   int count=Math.min(8,pdf.getPageCount());StringBuilder all=new StringBuilder();
   for(int i=0;i<count;i++){
    check(cancel,deadline);
    try(PdfRenderer.Page page=pdf.openPage(i)){
     float scale=1400f/Math.max(page.getWidth(),page.getHeight());
     Bitmap b=Bitmap.createBitmap(Math.max(1,Math.round(page.getWidth()*scale)),Math.max(1,Math.round(page.getHeight()*scale)),Bitmap.Config.ARGB_8888);
     try{b.eraseColor(Color.WHITE);page.render(b,null,null,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);all.append("[OCR halaman ").append(i+1).append("]\n").append(recognize(reader,b)).append('\n');}finally{b.recycle();}
    }
    if(all.length()>50000)break;
   }
   check(cancel,deadline);return result(all.toString(),"OCR Latin maksimal "+count+" halaman awal dari "+pdf.getPageCount()+" halaman; tabel/layout/gambar dapat terlewat.");
  }finally{reader.close();}
 }
 static Map<String,Object> video(Context context,String path,AtomicBoolean cancel)throws Exception{
  if(new File(path).length()>150L*1024*1024)throw new Exception("Video maksimal 150 MB.");
  if(android.os.Build.VERSION.SDK_INT<27)throw new Exception("Frame video memerlukan Android 8.1/API27+.");
  long deadline=SystemClock.elapsedRealtime()+90000;
  MediaMetadataRetriever media=new MediaMetadataRetriever();TextRecognizer reader=TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS);
  try{
   media.setDataSource(path);String raw=media.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION);long ms=raw==null?0:Long.parseLong(raw);
   if(ms<=0||ms>60000)throw new Exception("Video maksimal 60 detik.");
   int frames=(int)Math.min(6,Math.max(1,(ms+9999)/10000));StringBuilder all=new StringBuilder();
   for(int i=0;i<frames;i++){
    check(cancel,deadline);long at=(ms*i)/frames;
    Bitmap b=media.getScaledFrameAtTime(at*1000,MediaMetadataRetriever.OPTION_CLOSEST,960,960);
    if(b==null)continue;
    try{String text=recognize(reader,b);if(!text.trim().isEmpty())all.append("[OCR frame sekitar ").append(at/1000.0).append(" detik]\n").append(text).append('\n');}finally{b.recycle();}
   }
   check(cancel,deadline);return result(all.toString(),"OCR Latin maksimal "+frames+" cuplikan, bukan seluruh video. Timestamp perkiraan; tidak mengenali gerakan/objek tanpa teks.");
  }finally{media.release();reader.close();}
 }
}
