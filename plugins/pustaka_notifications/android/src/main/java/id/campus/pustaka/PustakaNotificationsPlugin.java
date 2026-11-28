package id.campus.pustaka;
import android.Manifest;
import android.app.Activity;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;
import java.util.*;
import org.json.*;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.*;
import io.flutter.plugin.common.*;

public class PustakaNotificationsPlugin implements FlutterPlugin,ActivityAware,PluginRegistry.RequestPermissionsResultListener {
    private MethodChannel channel;private Context context;private ActivityPluginBinding binding;private MethodChannel.Result permissionResult;
    private static final int REQUEST=43801;
    @Override public void onAttachedToEngine(FlutterPluginBinding b){
        context=b.getApplicationContext();channel=new MethodChannel(b.getBinaryMessenger(),"pustaka_notifications");
        channel.setMethodCallHandler((call,result)->{
            try{
                switch(call.method){
                    case "enabled":result.success(PustakaAlarms.enabled(context));break;
                    case "sync":
                        List<Map<String,Object>> values=call.argument("plans");JSONArray plans=new JSONArray();
                        if(values!=null)for(Map<String,Object> row:values)plans.put(new JSONObject(row));
                        PustakaAlarms.sync(context,plans);result.success(null);break;
                    case "disable":PustakaAlarms.setEnabled(context,false);result.success(null);break;
                    case "request":
                        if(permissionResult!=null){result.error("BUSY","Dialog izin masih terbuka.",null);break;}
                        if(Build.VERSION.SDK_INT>=33&&context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED){
                            if(binding==null){result.success(false);break;}
                            permissionResult=result;binding.getActivity().requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS},REQUEST);
                        }else{
                            boolean allowed=PustakaAlarms.allowed(context);PustakaAlarms.setEnabled(context,allowed);result.success(allowed);
                        }break;
                    default:result.notImplemented();
                }
            }catch(Exception e){result.error("PUSTAKA_NOTIFICATIONS",e.getMessage(),null);}
        });
    }
    @Override public boolean onRequestPermissionsResult(int code,String[] permissions,int[] grants){
        if(code!=REQUEST)return false;
        boolean ok=grants.length>0&&grants[0]==PackageManager.PERMISSION_GRANTED;
        try{PustakaAlarms.setEnabled(context,ok);}catch(Exception e){ok=false;}
        if(permissionResult!=null){permissionResult.success(ok);permissionResult=null;}return true;
    }
    @Override public void onAttachedToActivity(ActivityPluginBinding b){binding=b;b.addRequestPermissionsResultListener(this);}
    @Override public void onDetachedFromActivityForConfigChanges(){detach();}
    @Override public void onReattachedToActivityForConfigChanges(ActivityPluginBinding b){onAttachedToActivity(b);}
    @Override public void onDetachedFromActivity(){detach();if(permissionResult!=null){permissionResult.success(false);permissionResult=null;}}
    private void detach(){if(binding!=null)binding.removeRequestPermissionsResultListener(this);binding=null;}
    @Override public void onDetachedFromEngine(FlutterPluginBinding b){channel.setMethodCallHandler(null);detach();}
}
