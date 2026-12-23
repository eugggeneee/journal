package eugggeneee.journal;
import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.os.Build;
import org.json.*;
import java.util.*;
import static eugggeneee.journal.JournalWidgetStoreV2.*;

/** A one-lesson, user-initiated activity. Ambient schedules never post notifications. */
final class JournalWidgetLiveV2 {
    static final String STOP="eugggeneee.journal.widget.v2.STOP",CHANNEL="journal.tracked-lesson.v2",TAG="journal.lesson.v2";static final int ID=25421;
    static boolean active(Context c){
        if(Build.VERSION.SDK_INT<36)return false;NotificationManager m=c.getSystemService(NotificationManager.class);
        for(android.service.notification.StatusBarNotification n:m.getActiveNotifications())if(TAG.equals(n.getTag())&&n.getId()==ID)return true;return false;
    }
    static Map<String,Boolean> status(Context c){Map<String,Boolean> s=new HashMap<>();s.put("supported",Build.VERSION.SDK_INT>=36);s.put("active",active(c));return s;}
    static boolean stop(Context c){c.getSystemService(NotificationManager.class).cancel(TAG,ID);prefs(c).edit().remove("liveKey").remove("liveEnd").apply();return true;}
    static boolean eligibleAt(JSONObject d,long at){
        long verified=d.optLong("verifiedAtMs");if(!"scheduled".equals(d.optString("status"))||verified<=0||verified>at||at-verified>=20*60_000L||d.optBoolean("loading")||d.optBoolean("stale")||d.has("warning"))return false;
        JournalWidgetModelV2.Phase p=JournalWidgetModelV2.phase(d,at,true);
        return p.valid&&p.active!=null&&!p.inner&&p.end>at;
    }
    static boolean track(Context c,Map<?,?> req){
        if(Build.VERSION.SDK_INT<36||c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)return false;
        NotificationManager m=c.getSystemService(NotificationManager.class);if(!m.areNotificationsEnabled()||!m.canPostPromotedNotifications())return false;
        long at=System.currentTimeMillis();JSONObject snap=snapshot(c,true,at),d=obj(obj(snap,"days"),day(at));JournalWidgetModelV2.Phase p=JournalWidgetModelV2.phase(d,at,true);
        if(!eligibleAt(d,at))return false;long start=p.active.optLong("startMs"),end=p.active.optLong("endMs");int number=p.active.optInt("number");
        if(req!=null){Object ep=req.get("epoch"),n=req.get("number"),a=req.get("startMs"),b=req.get("endMs");if(!(ep instanceof Number&&n instanceof Number&&a instanceof Number&&b instanceof Number)||((Number)ep).longValue()!=snap.optLong("epoch")||((Number)n).intValue()!=number||((Number)a).longValue()!=start||((Number)b).longValue()!=end)return false;}
        NotificationChannel channel=new NotificationChannel(CHANNEL,"Отслеживание текущей пары",NotificationManager.IMPORTANCE_LOW);m.createNotificationChannel(channel);
        if(m.getNotificationChannel(CHANNEL).getImportance()==NotificationManager.IMPORTANCE_NONE)return false;
        PendingIntent stop=PendingIntent.getBroadcast(c,ID,new Intent(c,JournalWidgetEventsV2.class).setAction(STOP),PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
        // Public version contains no subjects, room, group, tasks or grades.
        Notification.Builder b=new Notification.Builder(c,CHANNEL).setSmallIcon(R.drawable.v2_status_bell).setContentTitle("Идёт "+number+"-я пара").setContentText("До звонка в "+JournalWidgetModelV2.time(p.end)).setOngoing(true).setOnlyAlertOnce(true).setShowWhen(true).setWhen(p.end).setUsesChronometer(true).setChronometerCountDown(true).setTimeoutAfter(p.end-at).setVisibility(Notification.VISIBILITY_PUBLIC).setDeleteIntent(stop).addAction(new Notification.Action.Builder(null,"Открепить",stop).build()).setContentIntent(JournalWidgetRenderV2.open(c,-1,"now"));
        // AndroidX uses this documented extras key; it also works against the base API 36 SDK.
        b.getExtras().putBoolean("android.requestPromotedOngoing",true);
        try{m.notify(TAG,ID,b.build());prefs(c).edit().putString("liveKey",day(at)+":"+number+":"+start).putLong("liveEnd",p.end).apply();return true;}catch(SecurityException denied){return false;}
    }
    static void reconcile(Context c){if(!prefs(c).contains("liveKey"))return;long at=System.currentTimeMillis();JSONObject s=snapshot(c,true,at);JournalWidgetModelV2 model=JournalWidgetModelV2.build(s,new JSONObject(),"now",at,true);if(!eligibleAt(obj(obj(s,"days"),day(at)),at)||at>=prefs(c).getLong("liveEnd",0)||!model.liveKey.equals(prefs(c).getString("liveKey",""))||!active(c))stop(c);}
}
