package eugggeneee.journal;

import android.content.Context;
import android.content.ContextWrapper;
import android.content.SharedPreferences;
import android.os.SystemClock;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;
import org.json.JSONArray;
import org.json.JSONObject;
import java.util.TimeZone;

/** Acceptance-only: exercises the production Android model and tracking gate,
 * with isolated synthetic preference writes, no network/notifications and no
 * dependence on a particular launcher. */
final class JournalWidgetTruthProbe {
    private static final long MINUTE = 60_000L;
    // 2026-12-31 00:00 in Europe/Minsk, obtained independently of device TZ.
    private static final long MIDNIGHT = 1798664400000L;
    private static final String DATE = "2026-12-31";
    private static int checked;
    private static void must(boolean assertion, String why) {
        checked++;
        if (!assertion) throw new AssertionError(why);
    }
    private static long at(int minute) { return MIDNIGHT + minute * MINUTE; }
    private static JSONObject slot(int n) throws Exception {
        return new JSONObject().put("number", n)
            .put("entries", new JSONArray().put(new JSONObject().put("subject", "Предмет " + n)))
            .put("startMs", at(350+100*n)).put("endMs", at(430+100*n))
            .put("breakStartMs", at(385+100*n)).put("breakEndMs", at(395+100*n));
    }
    private static JSONObject day(int mask) throws Exception {
        JSONArray slots = new JSONArray();
        for (int n=1; n<=7; n++) if ((mask & (1<<(n-1)))!=0) slots.put(slot(n));
        return new JSONObject().put("status", mask==0?"empty":"scheduled")
            .put("timingValid",mask!=0).put("startMs",at(0)).put("endMs",at(1440))
            .put("verifiedAtMs",at(600)).put("slots",slots);
    }
    private static JSONObject snapshot(JSONObject facts) throws Exception {
        return new JSONObject().put("schema",2).put("scope","home")
            .put("studyDate",DATE).put("validUntilMs",at(1440))
            .put("roomsAllowed",true).put("personalAllowed",true)
            .put("days",new JSONObject().put(DATE,facts));
    }
    private static JournalWidgetModelV2 view(JSONObject facts,String kind,int minute,JSONObject options) throws Exception {
        return JournalWidgetModelV2.build(snapshot(facts),options,kind,at(minute),false);
    }
    private static boolean route(JournalWidgetModelV2 m,String route) {
        for (JournalWidgetModelV2.Row row:m.rows) if (route.equals(row.route)) return true;
        return false;
    }

    private static Map<String,Object> envelope(String marker,Object homeTick,Object lockTick,long epoch)throws Exception{
        JSONObject h=snapshot(day(1)).put("epoch",epoch).put("weekStart","2026-12-28")
            .put("validUntilMs",System.currentTimeMillis()+86_400_000L);
        h.getJSONObject("days").getJSONObject(DATE).getJSONArray("slots").getJSONObject(0)
            .getJSONArray("entries").getJSONObject(0).put("subject",marker);
        JSONObject l=new JSONObject(h.toString()).put("scope","lock").put("roomsAllowed",false).put("personalAllowed",false);
        if(homeTick!=null)h.put("publicationTickUs",homeTick);
        if(lockTick!=null)l.put("publicationTickUs",lockTick);
        Map<String,Object> result=new HashMap<>();result.put("home",h.toString());result.put("lock",l.toString());result.put("config","{}");return result;
    }
    private static String raw(Map<String,Object> pair){return new JSONObject(pair).toString();}
    private static String accepted(Context c){return JournalWidgetStoreV2.prefs(c).getString("snapshot","");}
    /** Exercise the real persistent store and both acceptance paths, without
     * replacing the app's/test host's actual widget instance selections. */
    private static void transferOrdering(Context base)throws Exception{
        String prefix="journal-widget-proof-"+UUID.randomUUID()+":";
        Context isolated=new ContextWrapper(base){
            @Override public SharedPreferences getSharedPreferences(String name,int mode){
                return base.getSharedPreferences(prefix+name,mode);
            }
        };
        SharedPreferences bridge=JournalWidgetStoreV2.bridge(isolated),store=JournalWidgetStoreV2.prefs(isolated);
        bridge.edit().putLong(JournalWidgetStoreV2.EPOCH,88).putBoolean("flutter.widgetV2Rooms",true)
            .putBoolean("flutter.widgetV2Personal",true).commit();
        long t=Math.max(100,SystemClock.uptimeMillis()*1000L-10_000);
        try{
            Map<String,Object> legacy=envelope("Старый фон",null,null,88),foreground=envelope("Передний план",null,null,88);
            bridge.edit().putString(JournalWidgetStoreV2.BG,raw(legacy)).commit();
            must(JournalWidgetStoreV2.accept(isolated,foreground),"legacy foreground acceptance");
            must(!JournalWidgetStoreV2.restoreBackground(isolated,raw(legacy))&&accepted(isolated).contains("Передний план"),
                "startup replay overwrote foreground");
            store.edit().clear().commit();
            must(JournalWidgetStoreV2.restoreBackground(isolated,raw(legacy))&&accepted(isolated).contains("Старый фон"),
                "first start must recover sole valid legacy snapshot");
            // New app restores privacy gates, then receives current VM-monotonic snapshots.
            Map<String,Object> newer=envelope("Текущая пара",t+50,t+50,88);
            newer.put("forceReload","true");
            must(JournalWidgetStoreV2.accept(isolated,newer),"monotonic foreground acceptance and optional retry");
            must(!store.getString("lock","").contains("Текущая пара")&&
                JournalWidgetStoreV2.object(store.getString("lock","")).getLong("publicationTickUs")==t+50,
                "ordered lock snapshot must not include subject");
            String old=raw(envelope("Запоздалая запись",t+20,t+20,88));
            bridge.edit().putString(JournalWidgetStoreV2.BG,old).commit();
            must(!JournalWidgetStoreV2.acceptBackground(isolated,old)&&accepted(isolated).contains("Текущая пара"),"late background writer");
            must(!JournalWidgetStoreV2.restoreBackground(isolated,old)&&accepted(isolated).contains("Текущая пара"),"process restart replay");
            String pending=raw(envelope("Фоновое обновление",t+80,t+80,88));
            bridge.edit().putString(JournalWidgetStoreV2.BG,pending).commit();
            must(JournalWidgetStoreV2.accept(isolated,envelope("Новая запись",t+70,t+70,88)),"newer foreground");
            must(JournalWidgetStoreV2.restoreBackground(isolated,pending)&&accepted(isolated).contains("Фоновое обновление"),
                "newer unread durable background must recover after restart");
            must(!JournalWidgetStoreV2.restoreBackground(isolated,pending),"exact background receipt is one shot");
            must(JournalWidgetStoreV2.accept(isolated,envelope("Просроченный передний план",t+60,t+60,88))&&
                accepted(isolated).contains("Фоновое обновление"),"late foreground may connect without overwriting newer valid data");
            for(Object malformed:new Object[]{"1",1.25,0,-1L,Long.MAX_VALUE,JSONObject.NULL}){
                must(!JournalWidgetStoreV2.accept(isolated,envelope("Invalid",malformed,malformed,88)),"invalid publication tick");
            }
            must(!JournalWidgetStoreV2.accept(isolated,envelope("Mismatch",t+100,t+101,88)),"home/lock publication mismatch");
            must(!JournalWidgetStoreV2.accept(isolated,envelope("Missing",t+100,null,88)),"asymmetric publication timestamp");
            must(!JournalWidgetStoreV2.acceptBackground(isolated,raw(legacy))&&accepted(isolated).contains("Фоновое обновление"),"legacy background cannot roll back current metadata");
            store.edit().putString("publicationScope","boot:previous").commit();
            String oldBoot=raw(envelope("Предыдущая загрузка",t+90,t+90,88));
            must(!JournalWidgetStoreV2.restoreBackground(isolated,oldBoot)&&accepted(isolated).contains("Фоновое обновление"),"previous-boot startup inbox must not replace valid frame");
            must(JournalWidgetStoreV2.acceptBackground(isolated,raw(envelope("Новая загрузка",t+5,t+5,88)))&&
                accepted(isolated).contains("Новая загрузка"),"first live new-boot frame may have lower monotonic tick");
            Map<String,Object> wallBack=envelope("Изменённые часы",t+10,t+10,88);
            for(String key:new String[]{"home","lock"}){
                JSONObject q=JournalWidgetStoreV2.object((String)wallBack.get(key));
                q.put("studyDate","2026-12-30");wallBack.put(key,q.toString());
            }
            must(JournalWidgetStoreV2.accept(isolated,wallBack)&&accepted(isolated).contains("Изменённые часы"),
                "new monotonic publication survives moving wall time backwards");
            JournalWidgetStoreV2.Gate oldGate=JournalWidgetStoreV2.gate(isolated);
            must(oldGate.same(JournalWidgetStoreV2.gate(isolated)),"stable disclosure snapshot");
            bridge.edit().putBoolean("flutter.widgetV2Rooms",false).commit();
            must(!oldGate.same(JournalWidgetStoreV2.gate(isolated)),"room revoke at host publication must invalidate built frame");
            bridge.edit().putBoolean("flutter.widgetV2Rooms",true).commit();
            must(oldGate.same(JournalWidgetStoreV2.gate(isolated)),"option restored in isolated test");
            bridge.edit().putLong(JournalWidgetStoreV2.EPOCH,89).putBoolean("flutter.widgetV2Personal",false).commit();
            must(!oldGate.same(JournalWidgetStoreV2.gate(isolated)),"epoch and disclosure revoke invalidate built frame");
            must(!JournalWidgetStoreV2.acceptBackground(isolated,pending)&&JournalWidgetStoreV2.snapshot(isolated,false,System.currentTimeMillis()).length()==0,
                "old generation cannot regain disclosure");
            Map<String,Object> revoked=envelope("Новая приватность",t+2,t+2,89);
            JSONObject h=JournalWidgetStoreV2.object((String)revoked.get("home"));h.put("personalAllowed",false);revoked.put("home",h.toString());
            must(JournalWidgetStoreV2.accept(isolated,revoked)&&accepted(isolated).contains("Новая приватность"),"new epoch is independent of old ordering");
        }finally{
            bridge.edit().clear().commit();store.edit().clear().commit();
            if(android.os.Build.VERSION.SDK_INT>=24){
                base.deleteSharedPreferences(prefix+JournalWidgetStoreV2.STORE);base.deleteSharedPreferences(prefix+"FlutterSharedPreferences");
            }
        }
    }

    static String run(Context context) throws Exception {
        checked=0;transferOrdering(context);
        // The configuration editor must only create dates that the real Flutter
        // router accepts. Its chosen date is still useful if there is no cache.
        for(String exact:new String[]{"2020-01-01","2028-02-29","2100-01-01"}){
            JSONObject opts=JournalWidgetStoreV2.validateConfig(new JSONObject().put("scheduleDay",exact));
            must(exact.equals(opts.optString("scheduleDay")),"valid custom widget date: "+exact);
            must(("schedule/"+exact).equals(JournalWidgetModelV2.build(new JSONObject(),opts,"schedule",at(460),false).route),
                "no data must still open the selected date: "+exact);
        }
        for(String invalid:new String[]{"2019-12-31","2100-01-02","2027-02-29","2026-2-1"}){
            JSONObject opts=JournalWidgetStoreV2.validateConfig(new JSONObject().put("scheduleDay",invalid));
            must("today".equals(opts.optString("scheduleDay")),"unroutable saved date does not survive restore: "+invalid);
        }
        must(DATE.equals(JournalWidgetStoreV2.day(at(0))),"Minsk fixture day");
        must("2027-01-01".equals(JournalWidgetStoreV2.day(at(1440))),"Minsk year rollover");
        for (int mask=0; mask<128; mask++) {
            JSONObject facts=day(mask);
            for (int n=1;n<=7;n++) {
                int start=350+100*n, stop=430+100*n, split=385+100*n, resume=395+100*n;
                boolean present=(mask & (1<<(n-1)))!=0;
                for (int minute:new int[]{start-1,start,split-1,split,resume-1,resume,stop-1,stop}) {
                    JournalWidgetModelV2.Phase p=JournalWidgetModelV2.phase(facts,at(minute),true);
                    boolean active=p.valid && p.active!=null && !p.inner && p.active.optInt("number")==n;
                    boolean oracle=present&&minute>=start&&minute<stop&&(minute<split||minute>=resume);
                    must(active==oracle,"mask="+mask+" pair="+n+" minute="+minute);
                }
            }
        }
        JSONObject one=day(1), noTimes=day(3).put("timingValid",false);
        JournalWidgetModelV2 uncertain=view(noTimes,"schedule",460,new JSONObject());
        for(JournalWidgetModelV2.Row r:uncertain.rows)
            if(r.route.equals("schedule/"+DATE)) must(!r.selected,"partial bells are not a live lesson");
        // When break countdown is disabled, a label claiming 'until resume'
        // cannot show the full lesson's end instead of the real break end.
        JournalWidgetModelV2 paused=view(one,"now",488,new JSONObject().put("countBreaks",false));
        must(!paused.detail.toLowerCase(java.util.Locale.ROOT).contains("до продолжения") ||
            paused.detail.contains(JournalWidgetModelV2.time(at(495))),"resume label names wrong bell");
        JSONObject deleted=day(0).put("changes",new JSONArray().put(
            new JSONObject().put("number",1).put("type","removed")));
        must(route(view(deleted,"schedule",480,new JSONObject()),"changes/"+DATE),
            "removal of last pair still opens the dated change");
        JSONObject fresh=day(1).put("verifiedAtMs",at(450));
        must(JournalWidgetLiveV2.eligibleAt(fresh,at(460)),"fresh ongoing interval");
        must(!JournalWidgetLiveV2.eligibleAt(fresh,at(449)),"future verification or before pair");
        must(!JournalWidgetLiveV2.eligibleAt(fresh,at(470)),"twenty-minute freshness boundary is exclusive");
        must(!JournalWidgetLiveV2.eligibleAt(fresh,at(471)),"verification exceeded twenty minutes");
        JSONObject pending=day(1).put("verifiedAtMs",at(455)).put("loading",true);
        must(!JournalWidgetLiveV2.eligibleAt(pending,at(460)),"do not start tracking during an in-flight check");
        JSONObject window=day(5).put("loading",true);
        window.getJSONArray("slots").getJSONObject(1).put("gapBefore","window");
        JSONObject locked=snapshot(window).put("scope","lock").put("epoch",3)
            .put("weekStart","2026-12-28").put("roomsAllowed",false).put("personalAllowed",false);
        JSONObject redacted=JournalWidgetStoreV2.lockCopy(locked).getJSONObject("days").getJSONObject(DATE);
        must(redacted.optBoolean("loading")&&JournalWidgetModelV2.phase(redacted,at(600),true).window,
           "sanitized numeric calendar must preserve its known gap type and loading state");
        JSONObject unknown=day(0).put("status","unknown").put("loading",true);
        must(view(unknown,"schedule",460,new JSONObject()).title.toLowerCase(java.util.Locale.ROOT).contains("загруз"),
            "loading is not a permanent missing schedule");
        window.getJSONArray("slots").getJSONObject(1).put("gapBefore","PRIVATE-FREE-TEXT");
        must(!JournalWidgetStoreV2.lockCopy(locked).toString().contains("PRIVATE-FREE-TEXT"),
            "only enum values may cross the lock boundary");
        for(String flag:new String[]{"stale","warning"}) {
            JSONObject d=day(1).put("verifiedAtMs",at(455)).put(flag,flag.equals("stale")?(Object)true:"offline");
            must(!JournalWidgetLiveV2.eligibleAt(d,at(460)),"must not start on "+flag);
        }
        must(!JournalWidgetLiveV2.eligibleAt(day(1).put("verifiedAtMs",at(485)),at(489)),"inside break");
        must(!JournalWidgetLiveV2.eligibleAt(noTimes.put("verifiedAtMs",at(458)),at(460)),"no genuine clock");
        // Personal deadlines/months follow the actual phone, not the college's study timezone.
        final TimeZone previous=TimeZone.getDefault();
        try {
            TimeZone.setDefault(TimeZone.getTimeZone("America/Los_Angeles"));
            final JSONObject personal=new JSONObject().put("tasks",new JSONObject().put("count",1).put("totalCount",1)
                .put("items",new JSONArray().put(new JSONObject().put("due","2026-12-30").put("text","Задание"))));
            final JSONObject root=snapshot(day(0)).put("personal",personal);
            JournalWidgetModelV2 task=JournalWidgetModelV2.build(root,new JSONObject(),"tasks",at(30),false);
            must(task.rows.size()==1&&task.rows.get(0).lead.equals("Сегодня"),"task date uses phone timezone");
            personal.put("tasks",new JSONObject().put("count",0).put("totalCount",0));
            String empty=JournalWidgetModelV2.build(root,new JSONObject(),"tasks",at(30),false).title;
            personal.getJSONObject("tasks").put("totalCount",3);
            String done=JournalWidgetModelV2.build(root,new JSONObject(),"tasks",at(30),false).title;
            must(!empty.equals(done),"no tasks and all complete have distinct labels");
        } finally {TimeZone.setDefault(previous);}
        return checked+" checks passed; 128 day masks, independent time oracle, dated changes, freshness, privacy-bound activity and ordered persistent sync. No notifications posted.\n";
    }
}
