package id.campus.pustaka;
import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.os.Build;
import org.json.*;

/** Generic notifications intentionally do not expose borrower, title or amount on lockscreen. */
public final class PustakaAlarms {
    private static final String PREF="campus_pustaka_alarms_v1", CHANNEL="campus_pustaka_v1";
    private static android.content.SharedPreferences prefs(Context c){return c.getSharedPreferences(PREF,Context.MODE_PRIVATE);}
    public static boolean enabled(Context c){return prefs(c).getBoolean("enabled",false)&&allowed(c);}
    public static boolean allowed(Context c){
        if(Build.VERSION.SDK_INT>=33&&c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)return false;
        return c.getSystemService(NotificationManager.class).areNotificationsEnabled();
    }
    private static PendingIntent pending(Context c,int id){
        Intent i=new Intent(c,PustakaAlarmReceiver.class).putExtra("id",id);
        return PendingIntent.getBroadcast(c,id,i,PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
    }
    private static JSONArray stored(Context c)throws JSONException{return new JSONArray(prefs(c).getString("plans","[]"));}
    public static synchronized void setEnabled(Context c,boolean value)throws Exception{
        prefs(c).edit().putBoolean("enabled",value).commit();rearm(c);
    }
    public static synchronized void sync(Context c,JSONArray plans)throws Exception{
        AlarmManager manager=c.getSystemService(AlarmManager.class);
        JSONArray old=stored(c);
        for(int n=0;n<old.length();n++)manager.cancel(pending(c,old.getJSONObject(n).getInt("id")));
        JSONArray clean=new JSONArray();
        for(int n=0;n<plans.length()&&n<100;n++){
            JSONObject p=plans.getJSONObject(n);int id=p.getInt("id");long at=p.getLong("at");
            if(id>0&&at>System.currentTimeMillis())clean.put(new JSONObject().put("id",id).put("at",at));
        }
        if(!prefs(c).edit().putString("plans",clean.toString()).commit())throw new Exception("Gagal menyimpan jadwal pengingat.");
        rearm(c);
    }
    public static synchronized void rearm(Context c)throws Exception{
        AlarmManager manager=c.getSystemService(AlarmManager.class);JSONArray plans=stored(c);
        for(int n=0;n<plans.length();n++){
            JSONObject plan=plans.getJSONObject(n);PendingIntent pi=pending(c,plan.getInt("id"));manager.cancel(pi);
            if(enabled(c)&&plan.getLong("at")>System.currentTimeMillis()){
                // Inexact: no exact-alarm permission is required. Android may delay delivery.
                manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,plan.getLong("at"),pi);
            }
        }
    }
    public static synchronized void fire(Context c,int id)throws Exception{
        JSONArray plans=stored(c),remaining=new JSONArray();boolean found=false;
        for(int n=0;n<plans.length();n++){
            JSONObject p=plans.getJSONObject(n);
            if(p.getInt("id")==id)found=true;else remaining.put(p);
        }
        prefs(c).edit().putString("plans",remaining.toString()).commit();
        if(!found||!enabled(c))return;
        NotificationManager manager=c.getSystemService(NotificationManager.class);
        if(Build.VERSION.SDK_INT>=26){
            NotificationChannel channel=new NotificationChannel(CHANNEL,"Pengingat Pustaka",NotificationManager.IMPORTANCE_DEFAULT);
            channel.setDescription("Status dan jatuh tempo Pustaka lokal satu HP.");channel.setLockscreenVisibility(Notification.VISIBILITY_PRIVATE);
            manager.createNotificationChannel(channel);
        }
        Intent launch=c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
        Notification.Builder builder=Build.VERSION.SDK_INT>=26?new Notification.Builder(c,CHANNEL):new Notification.Builder(c);
        builder.setSmallIcon(R.drawable.ic_pustaka).setContentTitle("Pustaka Smart Campus")
            .setContentText("Ada pembaruan atau pengingat Pustaka. Buka aplikasi dan masuk ke akun Anda.")
            .setVisibility(Notification.VISIBILITY_PRIVATE).setAutoCancel(true);
        if(launch!=null)builder.setContentIntent(PendingIntent.getActivity(c,id,launch,PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE));
        manager.notify(id,builder.build());
    }
}
