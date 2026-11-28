package id.campus.pustaka;
import android.content.*;
public class PustakaBootReceiver extends BroadcastReceiver {
    @Override public void onReceive(Context c,Intent i){
        if(Intent.ACTION_BOOT_COMPLETED.equals(i.getAction())){try{PustakaAlarms.rearm(c);}catch(Exception ignored){/* In-app fallback. */}}
    }
}
