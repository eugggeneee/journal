package eugggeneee.journal;
import android.app.Activity;
import android.appwidget.*;
import android.content.*;
import android.content.pm.*;
import android.os.Bundle;
import android.os.SystemClock;
import java.io.*;
import java.util.*;
import org.json.*;

// Test-only activity compiled into a pinned predecessor. No new provider types linked.
public final class PinBeforeV2 extends Activity {
 public static final String RECORD="{\"settings\":{\"group\":\"QA-709\"},\"grades\":[{\"subject\":\"Тестовый предмет\",\"value\":8}]}";
 // Exact class suffixes from pinned predecessor 265918ec197741c4f93212e9dfbfc83c206b2b86.
 private static final String[] OLD={"Countdown","Now","Bell","Next","Day","Finish","Tomorrow","Tasks","Deadline","Note","Grades","Recent","Goal","Limits","Calendar","First","Remaining","Overdue","DueTomorrow","Add","AddGrade"};
 private static final String[] PINS={"Countdown","Day"};
 private Thread worker;
 private static void must(boolean v,String m){if(!v)throw new IllegalStateException(m);}
 @Override public void onCreate(Bundle b) {super.onCreate(b);
  worker=new Thread(()->{
   try{pin();}catch(Exception e){android.util.Log.e("JournalProbe","baseline pin failed",e);
    try(FileWriter out=new FileWriter(new File(getFilesDir(),"baseline-failed.txt"))){out.write(android.util.Log.getStackTraceString(e));}catch(IOException ignored){}
   }finally{runOnUiThread(this::finish);}
  },"journal-baseline-registry");worker.start();
 }
 @Override protected void onDestroy(){if(worker!=null&&worker.isAlive())worker.interrupt();super.onDestroy();}
 private void pin()throws Exception{
   final String prefix=getPackageName()+".Journal";
   Set<String> expected=new TreeSet<>(),declared=new TreeSet<>();
   for(String type:OLD)expected.add(prefix+type);
   Intent update=new Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE).setPackage(getPackageName());
   for(ResolveInfo row:getPackageManager().queryBroadcastReceivers(update,PackageManager.GET_META_DATA)){
    ActivityInfo info=row.activityInfo;
    if(info!=null&&info.metaData!=null&&info.metaData.containsKey(AppWidgetManager.META_DATA_APPWIDGET_PROVIDER))declared.add(info.name);
   }
   must(declared.equals(expected),"pinned predecessor declares wrong provider set: "+declared);
   AppWidgetManager manager=AppWidgetManager.getInstance(this);
   Map<String,AppWidgetProviderInfo> reported=new TreeMap<>();
   long start=SystemClock.elapsedRealtime();
   // A cold Android emulator may publish its AppWidgetService registry after
   // PackageManager has installed the APK. Retry exclusively the empty result.
   do{
    reported.clear();
    for(AppWidgetProviderInfo p:manager.getInstalledProviders())if(p.provider.getPackageName().equals(getPackageName()))reported.put(p.provider.getClassName(),p);
    long elapsed=SystemClock.elapsedRealtime()-start;
    if(elapsed>=30_000L||!reported.isEmpty())break;
    Thread.sleep(250L);
   }while(true);
   must(!reported.isEmpty()&&expected.containsAll(reported.keySet()),"wrong baseline service providers: "+reported.keySet());
   AppWidgetHost host=new AppWidgetHost(this,324);
   JSONArray pins=new JSONArray();
   for(String type:PINS){
    AppWidgetProviderInfo p=reported.get(prefix+type);
    must(p!=null&&(p.widgetFeatures&AppWidgetProviderInfo.WIDGET_FEATURE_HIDE_FROM_PICKER)==0,"missing visible baseline provider "+type);
    int id=host.allocateAppWidgetId();
    must(manager.bindAppWidgetIdIfAllowed(id,p.provider),"no bind permission for "+type);
    AppWidgetProviderInfo bound=manager.getAppWidgetInfo(id);
    must(bound!=null&&p.provider.equals(bound.provider),"baseline host not bound for "+type);
    pins.put(new JSONObject().put("id",id).put("provider",p.provider.getClassName()));
   }
   must(pins.length()==PINS.length,"both baseline pins required");
   if(!getSharedPreferences("FlutterSharedPreferences",0).edit().putString("flutter.data_v1",RECORD).commit())throw new IOException("sentinel");
   File temp=new File(getFilesDir(),"before-v2.tmp");
   try(FileWriter out=new FileWriter(temp)){out.write(pins.toString());}
   if(!temp.renameTo(new File(getFilesDir(),"before-v2.json")))throw new IOException("publish baseline receipt");
 }
}
