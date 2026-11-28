package id.campus.pustaka;
import android.content.*;
public class PustakaAlarmReceiver extends BroadcastReceiver {
    @Override public void onReceive(Context c,Intent i){try{PustakaAlarms.fire(c,i.getIntExtra("id",-1));}catch(Exception ignored){/* In-app notices remain available. */}}
}
