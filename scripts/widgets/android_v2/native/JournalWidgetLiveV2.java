package eugggeneee.journal;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.SystemClock;
import android.service.notification.StatusBarNotification;
import org.json.*;
import java.util.*;
import static eugggeneee.journal.JournalWidgetStoreV2.*;

/** One current lesson, explicitly initiated by the user. Mutations run
 * on the provider's serial queue; ambient schedule/clock events only reconcile. */
final class JournalWidgetLiveV2 {
    static final String STOP="eugggeneee.journal.widget.v2.STOP",CHANNEL="journal.tracked-lesson.v2",TAG="journal.lesson.v2";
    static final int ID=25421;
    static final String TOKEN="journal.live.token",DEADLINE="journal.live.deadline",KEY="liveKey",END="liveEnd",EPOCH_KEY="liveEpoch",SLOT_END="liveSlotEnd",SAVED_TOKEN="liveToken",SAVED_DEADLINE="liveDeadline";
    private static final long FRESH_MS=20*60_000L;

    /** Numeric, protected projection only; no subject, group, room or record. */
    static final class Window {
        final long epoch,start,slotEnd,segmentEnd,checkAt;
        final int number;
        final String key;
        Window(long epoch,int number,long start,long slotEnd,long segmentEnd,long checkAt,String day){
            this.epoch=epoch;this.number=number;this.start=start;this.slotEnd=slotEnd;
            this.segmentEnd=segmentEnd;this.checkAt=checkAt;key=day+":"+number+":"+start;
        }
    }
    static boolean eligibleAt(JSONObject d,long at){
        long verified=d.optLong("verifiedAtMs");
        if(!"scheduled".equals(d.optString("status"))||verified<=0||verified>at||at-verified>=FRESH_MS||
            d.optBoolean("loading")||d.optBoolean("stale")||d.has("warning"))return false;
        JournalWidgetModelV2.Phase p=JournalWidgetModelV2.phase(d,at,true);
        return p.valid&&p.active!=null&&!p.inner&&p.end>at&&p.active.optInt("number")>=1&&p.active.optInt("number")<=7;
    }
    static Window currentWindow(JSONObject snap,long at){
        Object epoch=snap.opt("epoch");
        if(snap.optInt("schema")!=2||!"lock".equals(snap.optString("scope"))||
            !(epoch instanceof Integer||epoch instanceof Long)||snap.optLong("epoch",-1)<0||snap.optLong("validUntilMs")<=at)return null;
        String date=day(at);JSONObject d=obj(obj(snap,"days"),date);
        if(!eligibleAt(d,at))return null;
        JournalWidgetModelV2.Phase p=JournalWidgetModelV2.phase(d,at,true);
        long verified=d.optLong("verifiedAtMs");
        long expiry=verified>Long.MAX_VALUE-FRESH_MS?Long.MAX_VALUE:verified+FRESH_MS;
        return new Window(snap.optLong("epoch"),p.active.optInt("number"),p.active.optLong("startMs"),
            p.active.optLong("endMs"),p.end,Math.min(p.end,Math.min(expiry,snap.optLong("validUntilMs"))),date);
    }
    private static Window window(Context c,long at){return currentWindow(snapshot(c,true,at),at);}
    private static boolean integral(Object value,long expected){
        return (value instanceof Integer||value instanceof Long)&&((Number)value).longValue()==expected;
    }
    static boolean requestMatches(Window w,Map<?,?> req){
        return w!=null&&(req==null||(integral(req.get("epoch"),w.epoch)&&integral(req.get("number"),w.number)&&
            integral(req.get("startMs"),w.start)&&integral(req.get("endMs"),w.slotEnd)&&integral(req.get("segmentEndMs"),w.segmentEnd)));
    }
    static boolean sessionMatches(Window w,Map<String,?> state){
        return w!=null&&w.key.equals(state.get(KEY))&&integral(state.get(EPOCH_KEY),w.epoch)&&
            integral(state.get(SLOT_END),w.slotEnd)&&integral(state.get(END),w.segmentEnd)&&
            state.get(SAVED_TOKEN) instanceof String&&!((String)state.get(SAVED_TOKEN)).isEmpty()&&deadline(state)>0;
    }
    static long deadline(Map<String,?> state){
        Object value=state.get(SAVED_DEADLINE);
        return (value instanceof Integer||value instanceof Long)?((Number)value).longValue():-1L;
    }
    static boolean stopMatches(Map<String,?> state,String token){
        return token!=null&&!token.isEmpty()&&token.equals(state.get(SAVED_TOKEN));
    }
    private static boolean hasSession(Map<String,?> state){
        return state.containsKey(KEY)||state.containsKey(END)||state.containsKey(EPOCH_KEY)||
            state.containsKey(SLOT_END)||state.containsKey(SAVED_TOKEN)||state.containsKey(SAVED_DEADLINE);
    }
    static long nextBoundary(Context c,long at){
        Map<String,?> state=prefs(c).getAll();if(!hasSession(state))return Long.MAX_VALUE;
        Window w=window(c,at);return sessionMatches(w,state)?Math.max(at,Math.min(w.checkAt,deadline(state))):at;
    }
    private static NotificationManager manager(Context c){return c.getSystemService(NotificationManager.class);}
    static StatusBarNotification posted(Context c){
        if(Build.VERSION.SDK_INT<36)return null;
        try{for(StatusBarNotification n:manager(c).getActiveNotifications())
            if(TAG.equals(n.getTag())&&n.getId()==ID)return n;
        }catch(RuntimeException denied){return null;}
        return null;
    }
    static boolean active(Context c){return posted(c)!=null;}
    private static boolean activeToken(Context c,String token,long deadline){
        StatusBarNotification n=posted(c);
        return n!=null&&n.getNotification().extras!=null&&token.equals(n.getNotification().extras.getString(TOKEN))&&
            n.getNotification().extras.getLong(DEADLINE,-1L)==deadline;
    }
    // NotificationManager enqueues the operation; wait off the main thread
    // for the actual active notification rather than acknowledge its request.
    private static boolean awaitNotification(Context c,String token,long validityDeadline){
        long deadline=SystemClock.elapsedRealtime()+800L;
        do{
            if(token==null?!active(c):activeToken(c,token,validityDeadline))return true;
            SystemClock.sleep(40L);
        }while(SystemClock.elapsedRealtime()<deadline);
        return token==null?!active(c):activeToken(c,token,validityDeadline);
    }
    static boolean permissions(Context c){
        if(Build.VERSION.SDK_INT<36||c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)return false;
        try{NotificationManager m=manager(c);return m.areNotificationsEnabled()&&m.canPostPromotedNotifications();}
        catch(RuntimeException|LinkageError denied){return false;}
    }
    static boolean promotable(Notification value){
        try{return value.hasPromotableCharacteristics();}
        catch(RuntimeException|LinkageError unavailable){return false;}
    }
    private static boolean suitableChannel(NotificationChannel channel){
        return channel!=null&&channel.getImportance()!=NotificationManager.IMPORTANCE_NONE&&channel.getImportance()!=NotificationManager.IMPORTANCE_MIN;
    }
    private static boolean suitableChannel(Context c){
        try{return suitableChannel(manager(c).getNotificationChannel(CHANNEL));}
        catch(RuntimeException denied){return false;}
    }
    private static boolean clear(Context c){
        boolean stored=prefs(c).edit().remove(KEY).remove(END).remove(EPOCH_KEY).remove(SLOT_END).remove(SAVED_TOKEN).remove(SAVED_DEADLINE).commit();
        try{manager(c).cancel(TAG,ID);return stored&&awaitNotification(c,null,0L);}
        catch(RuntimeException denied){return false;}
    }
    private static boolean plan(Context c){
        try{JournalWidgetV2Provider.plan(c,System.currentTimeMillis());return true;}
        catch(RuntimeException failure){return false;}
    }
    static Map<String,Boolean> status(Context c){
        if(reconcile(c))plan(c);
        Map<String,Boolean> s=new HashMap<>();s.put("supported",Build.VERSION.SDK_INT>=36);s.put("active",active(c));return s;
    }
    static boolean stop(Context c){boolean stopped=clear(c);plan(c);return stopped;}
    static boolean stopIfToken(Context c,String token){
        return stopMatches(prefs(c).getAll(),token)&&clear(c);
    }

    /** Real Notification Builder is also exercised by the debug native probe.
     * The platform, not the app, decides whether the status chip is promoted. */
    static Notification notification(Context c,Window w,String token,long at){
        Intent intent=new Intent(c,JournalWidgetEventsV2.class).setAction(STOP)
            .setData(new Uri.Builder().scheme("journal-widget-live-v2").authority(c.getPackageName()).appendPath(token).build())
            .putExtra(TOKEN,token);
        PendingIntent stop=PendingIntent.getBroadcast(c,ID,intent,PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
        Notification.Builder b=new Notification.Builder(c,CHANNEL).setSmallIcon(R.drawable.v2_status_bell)
            .setContentTitle("Идёт "+w.number+"-я пара").setContentText("До звонка в "+JournalWidgetModelV2.time(w.segmentEnd))
            .setOngoing(true).setOnlyAlertOnce(true).setShowWhen(true).setWhen(w.segmentEnd).setUsesChronometer(true)
            .setChronometerCountDown(true).setTimeoutAfter(Math.max(1L,w.checkAt-at)).setVisibility(Notification.VISIBILITY_PUBLIC)
            .setDeleteIntent(stop).addAction(new Notification.Action.Builder(null,"Открепить",stop).build())
            .setContentIntent(JournalWidgetRenderV2.open(c,-1,"now"));
        // AndroidX documents this extras key for the base API 36 SDK.
        b.getExtras().putBoolean("android.requestPromotedOngoing",true);
        b.getExtras().putString(TOKEN,token);
        b.getExtras().putLong(DEADLINE,w.checkAt);
        return b.build();
    }
    /** Only extend an existing, still posted user session. A prior OS
     * timeout or dismissal is terminal; do not start a replacement. */
    private static boolean renew(Context c,Window w,Map<String,?> state,long at){
        long previous=deadline(state);String token=(String)state.get(SAVED_TOKEN);
        if(at>=previous||!activeToken(c,token,previous))return false;
        if(w.checkAt==previous)return true;
        Notification update=notification(c,w,token,at);
        if(!promotable(update)||!permissions(c)||!activeToken(c,token,previous))return false;
        if(!prefs(c).edit().putLong(SAVED_DEADLINE,w.checkAt).commit())return false;
        long checked=System.currentTimeMillis();Window current=window(c,checked);
        if(checked>=previous||current==null||current.checkAt!=w.checkAt||
            !sessionMatches(current,prefs(c).getAll())||!activeToken(c,token,previous))return false;
        manager(c).notify(TAG,ID,update);
        return awaitNotification(c,token,w.checkAt)&&sessionMatches(window(c,System.currentTimeMillis()),prefs(c).getAll());
    }
    static boolean track(Context c,Map<?,?> req){
        // Callers are explicit UI actions on the same queue as reconciliation
        // and notification delete/stop; never auto-start on publication.
        if(!permissions(c))return false;
        long at=System.currentTimeMillis();Window w=window(c,at);
        if(!requestMatches(w,req))return false;
        NotificationManager m=manager(c);
        try{
            NotificationChannel channel=new NotificationChannel(CHANNEL,"Отслеживание текущей пары",NotificationManager.IMPORTANCE_LOW);
            m.createNotificationChannel(channel);
            if(!suitableChannel(m.getNotificationChannel(CHANNEL)))return false;
            Map<String,?> previous=prefs(c).getAll();
            if(sessionMatches(w,previous)&&at<deadline(previous)&&activeToken(c,(String)previous.get(SAVED_TOKEN),deadline(previous))){
                if(renew(c,w,previous,at)&&plan(c))return true;
                clear(c);plan(c);return false;
            }
            if((hasSession(previous)||active(c))&&!clear(c))return false;
            String token=UUID.randomUUID().toString();
            // Group permissions or clock may have changed during preparation.
            at=System.currentTimeMillis();Window current=window(c,at);
            Map<String,Object> identity=new HashMap<>();
            identity.put(KEY,w.key);identity.put(EPOCH_KEY,w.epoch);identity.put(SLOT_END,w.slotEnd);
            identity.put(END,w.segmentEnd);identity.put(SAVED_TOKEN,token);identity.put(SAVED_DEADLINE,w.checkAt);
            if(!sessionMatches(current,identity)||!permissions(c))return false;
            Notification outgoing=notification(c,w,token,at);
            if(!promotable(outgoing))return false;
            if(!prefs(c).edit().putString(KEY,w.key).putLong(EPOCH_KEY,w.epoch).putLong(SLOT_END,w.slotEnd)
                .putLong(END,w.segmentEnd).putString(SAVED_TOKEN,token).putLong(SAVED_DEADLINE,w.checkAt).commit()){
                clear(c);plan(c);return false;
            }
            m.notify(TAG,ID,outgoing);
            if(awaitNotification(c,token,w.checkAt)&&System.currentTimeMillis()<w.checkAt&&sessionMatches(window(c,System.currentTimeMillis()),prefs(c).getAll())&&permissions(c)&&plan(c))return true;
            clear(c);plan(c);return false;
        }catch(RuntimeException denied){clear(c);plan(c);return false;}
    }
    static boolean reconcile(Context c){
        Map<String,?> state=prefs(c).getAll();
        if(!hasSession(state)&&!active(c))return false;
        long at=System.currentTimeMillis();Window w=window(c,at);
        if(!permissions(c)||!suitableChannel(c)||!sessionMatches(w,state)||at>=deadline(state)||
            !activeToken(c,(String)state.get(SAVED_TOKEN),deadline(state))){
            clear(c);return true;
        }
        if(w.checkAt!=deadline(state)){
            try{if(renew(c,w,state,at))return true;}catch(RuntimeException failure){}
            clear(c);return true;
        }
        return false;
    }
}
