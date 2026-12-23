package eugggeneee.journal;

import android.app.*;
import android.appwidget.*;
import android.content.*;
import android.os.*;
import android.net.Uri;
import android.util.SizeF;
import android.widget.RemoteViews;
import java.util.*;
import java.util.concurrent.*;
import org.json.*;
import static java.lang.Math.*;
import static eugggeneee.journal.JournalWidgetStoreV2.*;

public class JournalWidgetV2Provider extends AppWidgetProvider {
    static final ExecutorService EXEC=Executors.newSingleThreadExecutor();
    static final String TICK="eugggeneee.journal.widget.v2.TICK";
    static boolean locked(Bundle o){return o.getInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY,0)!=AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN;}
    static PendingIntent refresh(Context c,int id,String date){
        Intent i=new Intent().setClassName(c,c.getPackageName()+".JournalWidgetRefreshReceiverV2").setAction("eugggeneee.journal.widget.v2.REFRESH").setData(new Uri.Builder().scheme("journal-widget-refresh-v2").authority(c.getPackageName()).appendPath(""+id).appendPath(date).build()).putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,id).putExtra("day",date);
        return PendingIntent.getBroadcast(c,id,i,PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
    }
    static void renderOne(Context c,int id,String k,long at){
        AppWidgetManager mgr=AppWidgetManager.getInstance(c);if(!k.equals(kind(c,id)))return;
        Bundle b=mgr.getAppWidgetOptions(id);boolean lock=locked(b);RemoteViews view=null;
        if(Build.VERSION.SDK_INT>=31){
            ArrayList<SizeF> sizes=b.getParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES);
            if(sizes!=null&&!sizes.isEmpty()){
                // 16 is the documented RemoteViews size-map maximum; guard buggy host values.
                LinkedHashMap<SizeF,RemoteViews> indexed=new LinkedHashMap<>();
                for(SizeF s:sizes){if(s!=null&&Float.isFinite(s.getWidth())&&Float.isFinite(s.getHeight())&&s.getWidth()>0&&s.getHeight()>0&&!indexed.containsKey(s)){indexed.put(s,JournalWidgetRenderV2.render(c,id,k,s.getWidth(),s.getHeight(),lock,at));}if(indexed.size()>=4)break;}
                if(!indexed.isEmpty())view=indexed.size()==1?indexed.values().iterator().next():new RemoteViews(indexed);
            }
        }
        if(view==null){
            float minW=b.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,250),minH=b.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,110),maxW=b.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH,(int)minW),maxH=b.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,(int)minH);
            RemoteViews portrait=JournalWidgetRenderV2.render(c,id,k,minW,maxH,lock,at);
            view=minW==maxW&&minH==maxH?portrait:new RemoteViews(JournalWidgetRenderV2.render(c,id,k,maxW,minH,lock,at),portrait);
        }mgr.updateAppWidget(id,view);
    }
    private void run(Context c,int[] ids){
        Context app=c.getApplicationContext();BroadcastReceiver.PendingResult token=goAsync();
        EXEC.execute(()->{try{long n=System.currentTimeMillis();for(int id:ids){String k=kind(app,id);if(k!=null)renderOne(app,id,k,n);}plan(app,n);}finally{token.finish();}});
    }
    @Override public void onUpdate(Context c,AppWidgetManager m,int[] ids){run(c,ids);}
    @Override public void onAppWidgetOptionsChanged(Context c,AppWidgetManager m,int id,Bundle o){run(c,new int[]{id});}
    @Override public void onDeleted(Context c,int[] ids){SharedPreferences.Editor e=prefs(c).edit();for(int id:ids)e.remove(prefKey(id));e.apply();super.onDeleted(c,ids);}
    @Override public void onDisabled(Context c){EXEC.execute(()->plan(c.getApplicationContext(),System.currentTimeMillis()));}
    @Override public void onRestored(Context c,int[] oldIds,int[] newIds){
        SharedPreferences p=prefs(c);SharedPreferences.Editor edit=p.edit();HashMap<Integer,String> restored=new HashMap<>();
        for(int i=0;i<min(oldIds.length,newIds.length);i++){String raw=p.getString(prefKey(oldIds[i]),null);if(raw!=null)restored.put(newIds[i],raw);edit.remove(prefKey(oldIds[i]));}
        for(Map.Entry<Integer,String> v:restored.entrySet())edit.putString(prefKey(v.getKey()),validateConfig(object(v.getValue())).toString());edit.apply();
        if(Build.VERSION.SDK_INT>=30)for(int id:newIds){Bundle done=new Bundle();done.putBoolean(AppWidgetManager.OPTION_APPWIDGET_RESTORE_COMPLETED,true);AppWidgetManager.getInstance(c).updateAppWidgetOptions(id,done);}
    }
    static void all(Context c){
        long n=System.currentTimeMillis();AppWidgetManager m=AppWidgetManager.getInstance(c);
        for(String k:KEYS)for(int id:m.getAppWidgetIds(component(c,k)))try{renderOne(c,id,k,n);}catch(RuntimeException ex){android.util.Log.w("JournalWidget","Host did not accept "+k+" update: "+ex.getClass().getSimpleName());}
        JournalWidgetLiveV2.reconcile(c);plan(c,n);
    }
    static void plan(Context c,long now){
        AppWidgetManager m=AppWidgetManager.getInstance(c);AlarmManager am=c.getSystemService(AlarmManager.class);
        PendingIntent pi=PendingIntent.getBroadcast(c,0,new Intent(c,JournalWidgetEventsV2.class).setAction(TICK),PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
        Calendar cal=Calendar.getInstance(ZONE,RU);cal.setTimeInMillis(now);cal.add(Calendar.DATE,1);cal.set(Calendar.HOUR_OF_DAY,0);cal.set(Calendar.MINUTE,0);cal.set(Calendar.SECOND,0);cal.set(Calendar.MILLISECOND,0);long next=cal.getTimeInMillis();
        long liveEnd=prefs(c).getLong("liveEnd",0);boolean pinned=false;if(liveEnd>now)next=min(next,liveEnd);
        for(String k:KEYS){int[] ids=m.getAppWidgetIds(component(c,k));if(ids.length==0)continue;pinned=true;
            if(!Arrays.asList("now","schedule","actions").contains(k))continue;
            for(int id:ids){JSONObject o=options(c,id);boolean strict=locked(m.getAppWidgetOptions(id))||o.optBoolean("hidePersonal");JSONObject sn=snapshot(c,strict,now);
                JournalWidgetModelV2 model=JournalWidgetModelV2.build(sn,o,k,now,strict);next=min(next,model.boundary);if(model.timed)next=min(next,now-now%60000+60000);}
        }
        if(!pinned&&liveEnd<=now){am.cancel(pi);return;}next=max(now+400,next);
        // No wakeups or permission requests. The OS may defer a render in Doze.
        try{if(Build.VERSION.SDK_INT<31||am.canScheduleExactAlarms())am.setExact(AlarmManager.RTC,next,pi);else am.set(AlarmManager.RTC,next,pi);}catch(SecurityException ignored){am.set(AlarmManager.RTC,next,pi);}
    }
}
