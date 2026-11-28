package id.campus.offline;
import android.content.Context;
import android.speech.tts.TextToSpeech;
import android.speech.tts.Voice;
import java.util.Locale;
import io.flutter.plugin.common.MethodChannel;
/** Uses installed offline voices only. Never silently selects a network voice. */
final class CampusOfflineTts {
 private TextToSpeech engine;private boolean ready=false;private boolean closed=false;
 CampusOfflineTts(Context c){engine=new TextToSpeech(c.getApplicationContext(),status->{if(!closed)ready=status==TextToSpeech.SUCCESS;});}
 void speak(String text,MethodChannel.Result result){
  if(!ready||engine==null){result.error("TTS","Mesin TTS belum siap/tidak tersedia. Periksa pengaturan Text-to-speech Android, lalu coba lagi.",null);return;}
  if(text==null||text.trim().isEmpty()){result.error("TTS","Belum ada jawaban untuk dibacakan.",null);return;}
  Voice selected=null;
  if(engine.getVoices()!=null)for(Voice v:engine.getVoices()){
   String lang=v.getLocale().getLanguage();
   if(!v.isNetworkConnectionRequired()&&(lang.equals("id")||lang.equals("in"))){selected=v;break;}
  }
  if(selected==null){result.error("TTS","Suara Bahasa Indonesia OFFLINE belum tersedia. Pasang data suara Indonesia di pengaturan Text-to-speech Android. Unduh sekali jika diperlukan.",null);return;}
  if(text.length()>TextToSpeech.getMaxSpeechInputLength()){result.error("TTS","Jawaban terlalu panjang untuk dibacakan sekaligus. Gunakan pertanyaan lebih singkat.",null);return;}
  if(engine.setVoice(selected)==TextToSpeech.ERROR){result.error("TTS","Suara offline gagal dipilih.",null);return;}
  int code=engine.speak(text,TextToSpeech.QUEUE_FLUSH,null,"campus-answer");
  if(code==TextToSpeech.ERROR)result.error("TTS","Mesin gagal memulai pembacaan.",null);else result.success(null);
 }
 void stop(){if(engine!=null)engine.stop();}
 void close(){closed=true;ready=false;if(engine!=null){engine.stop();engine.shutdown();engine=null;}}
}
