package eugggeneee.journal;
import android.app.Activity;
import android.appwidget.*;
import android.content.*;
import android.os.Bundle;
import java.io.*;
import java.util.*;
import org.json.*;

// Test-only activity compiled into a pinned predecessor. No new provider types linked.
public final class PinBeforeV2 extends Activity {
 public static final String RECORD="{\"settings\":{\"group\":\"QA-709\"},\"grades\":[{\"subject\":\"Тестовый предмет\",\"value\":8}]}";
 @Override public void onCreate(Bundle b) {super.onCreate(b);
  try {
   AppWidgetHost host=new AppWidgetHost(this,324); AppWidgetManager manager=AppWidgetManager.getInstance(this);
   JSONArray a=new JSONArray();
   for(AppWidgetProviderInfo p:manager.getInstalledProviders()){
    if(!p.provider.getPackageName().equals(getPackageName())) continue;
    if((p.widgetFeatures&AppWidgetProviderInfo.WIDGET_FEATURE_HIDE_FROM_PICKER)!=0)continue;
    int id=host.allocateAppWidgetId(); if(!manager.bindAppWidgetIdIfAllowed(id,p.provider))throw new IllegalStateException("no bind permission");
    a.put(new JSONObject().put("id",id).put("provider",p.provider.getClassName())); if(a.length()==2)break;
   }
   if(a.length()==0)throw new IllegalStateException("No baseline providers");
   if(!getSharedPreferences("FlutterSharedPreferences",0).edit().putString("flutter.data_v1",RECORD).commit())throw new IOException("sentinel");
   try(FileWriter out=new FileWriter(new File(getFilesDir(),"before-v2.json"))) {out.write(a.toString());}
  } catch(Exception e){throw new IllegalStateException(e);} finish();
 }
}
