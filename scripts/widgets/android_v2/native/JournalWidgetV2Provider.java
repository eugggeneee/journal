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
    /** AOSP's responsive RemoteViews cap is 16. Keep the entire valid host set up to that cap.
     * With a nonconforming oversized list retain our canonical families, then spread other samples
     * across both axes. Ordering and duplicate OEM entries must never change the selected set. */
    static List<SizeF> responsiveSizes(Collection<SizeF> raw){
        TreeSet<SizeF> valid=new TreeSet<>((a,b)->{int cmp=Float.compare(a.getWidth(),b.getWidth());return cmp!=0?cmp:Float.compare(a.getHeight(),b.getHeight());});
        if(raw!=null)for(SizeF s:raw)if(s!=null&&Float.isFinite(s.getWidth())&&Float.isFinite(s.getHeight())&&s.getWidth()>0&&s.getHeight()>0)valid.add(s);
        if(valid.size()<=16)return new ArrayList<>(valid);
        LinkedHashSet<SizeF> keep=new LinkedHashSet<>();for(int[] pair:JournalWidgetConfigureV2.SIZES){SizeF s=new SizeF(pair[0],pair[1]);if(valid.contains(s))keep.add(s);}
        keep.add(valid.first());keep.add(valid.last());
        while(keep.size()<16){SizeF far=null;double best=-1;for(SizeF candidate:valid){if(keep.contains(candidate))continue;double dist=Double.POSITIVE_INFINITY;for(SizeF chosen:keep){double dx=Math.log((double)candidate.getWidth()/chosen.getWidth()),dy=Math.log((double)candidate.getHeight()/chosen.getHeight());dist=Math.min(dist,dx*dx+dy*dy);}if(dist>best){best=dist;far=candidate;}}if(far==null)break;keep.add(far);}
        return new ArrayList<>(keep);
    }
    static RemoteViews viewsForSizes(Context c,int id,String k,List<SizeF> sizes,boolean lock,long at){
        // 16 is the documented RemoteViews size-map maximum; guard buggy host values.
        LinkedHashMap<SizeF,RemoteViews> indexed=new LinkedHashMap<>();
        List<SizeF> picked=responsiveSizes(sizes);android.util.DisplayMetrics dm=c.getResources().getDisplayMetrics();
        long perSize=Math.max(1024,5L*Math.max(1,dm.widthPixels)*Math.max(1,dm.heightPixels)/Math.max(1,picked.size()));
        for(SizeF s:picked)indexed.put(s,JournalWidgetRenderV2.bounded(c,id,k,s.getWidth(),s.getHeight(),lock,at,perSize));
        return indexed.isEmpty()?null:indexed.size()==1?indexed.values().iterator().next():new RemoteViews(indexed);
    }
    static boolean renderOne(Context c,int id,String k,long at){
        AppWidgetManager mgr=AppWidgetManager.getInstance(c);if(!k.equals(kind(c,id)))return false;
        Gate privacy=gate(c);Bundle b=mgr.getAppWidgetOptions(id);boolean lock=locked(b);RemoteViews view=null;
        if(Build.VERSION.SDK_INT>=31){
            ArrayList<SizeF> sizes=b.getParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES);
            if(sizes!=null&&!sizes.isEmpty()){
                view=viewsForSizes(c,id,k,sizes,lock,at);
            }
        }
        if(view==null){
            float minW=b.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,250),minH=b.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,110),maxW=b.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH,(int)minW),maxH=b.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,(int)minH);
            RemoteViews portrait=JournalWidgetRenderV2.render(c,id,k,minW,maxH,lock,at);
            view=minW==maxW&&minH==maxH?portrait:new RemoteViews(JournalWidgetRenderV2.render(c,id,k,maxW,minH,lock,at),portrait);
        }
        // A privacy change during a responsive (multi-size) render must not
        // submit the old home frame after the newer revocation. The gate
        // listener and host options callback already queue the new frame.
        if(!privacy.same(gate(c))||!k.equals(kind(c,id))||lock!=locked(mgr.getAppWidgetOptions(id)))return false;
        mgr.updateAppWidget(id,view);return true;
    }
    private static void warn(String k,RuntimeException ex){
        android.util.Log.w("JournalWidget","Host did not accept "+k+" update: "+ex.getClass().getSimpleName());
    }
    private static void renderSafely(Context c,int id,String k,long at){
        try{renderOne(c,id,k,at);}catch(RuntimeException ex){warn(k,ex);}
    }
    /** Save one instance on the renderer's serial queue. A rejected host
     * update can't silently close the editor or mutate other instances. */
    static boolean saveConfiguration(Context c,int id,String k,JSONObject draft,long at){
        if(!k.equals(kind(c,id)))return false;
        SharedPreferences store=prefs(c);String key=prefKey(id),previous=store.getString(key,null);
        String selected=validateConfig(draft).toString();boolean saved=false;
        try{
            if(store.edit().putString(key,selected).commit())saved=renderOne(c,id,k,at);
        }catch(RuntimeException failure){warn(k,failure);}
        if(!saved){
            SharedPreferences.Editor undo=store.edit();
            if(previous==null||!k.equals(kind(c,id)))undo.remove(key);else undo.putString(key,previous);
            undo.commit(); // restore previous options even on a failed disk write
            renderSafely(c,id,k,at);
        }
        try{plan(c,at);}catch(RuntimeException failure){warn(k,failure);}
        return saved;
    }
    private void run(Context c,int[] ids){
        Context app=c.getApplicationContext();BroadcastReceiver.PendingResult token=goAsync();
        EXEC.execute(()->{try{long n=System.currentTimeMillis();for(int id:ids){String k=kind(app,id);if(k!=null)renderSafely(app,id,k,n);}try{plan(app,n);}catch(RuntimeException failure){warn("clock",failure);}}finally{token.finish();}});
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
        for(String k:KEYS)for(int id:m.getAppWidgetIds(component(c,k)))renderSafely(c,id,k,n);
        try{JournalWidgetLiveV2.reconcile(c);}catch(RuntimeException failure){warn("tracking",failure);}
        try{plan(c,n);}catch(RuntimeException failure){warn("clock",failure);}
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
