package eugggeneee.journal;

import android.appwidget.*;
import android.content.*;
import android.os.Build;
import android.os.SystemClock;
import android.provider.Settings;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import org.json.*;
import java.util.*;
import java.text.*;

/** The only native persistent values are a replaceable projection and per-instance options. */
final class JournalWidgetStoreV2 {
    static final String STORE="journal.widgets.v2", BG="flutter.widgetV2Background", EPOCH="flutter.widgetEpoch";
    static final String PUBLICATION_TICK="publicationTickUs";
    static final String REFRESH_STORE="journal.widgets.v2.refresh";
    private static final String ORDER_SCOPE="publicationScope", BACKGROUND_RECEIPT="backgroundReceipt";
    // BOOT_COUNT is optional on old/OEM builds. The process scope still
    // orders both Flutter engines without ever comparing unrelated boots.
    private static final String PROCESS_SCOPE="process:"+UUID.randomUUID();
    static final String[] KEYS={"now","schedule","tasks","grades","absences","week","actions"};
    static final String[] TITLES={"Сейчас","Расписание","Задания","Отметки","Пропуски","Неделя","Действия"};
    static final String[] COLORS={"dark","light","amoled","graphite","teal","rose","purple","materialYou"};
    static final String[] SWITCHES={"illustration","rooms","showTimes","bottomStats","hidePersonal","countBreaks","tomorrowAfter"};
    static final String[] LABELS={"Иллюстрации","Показывать кабинеты","Время вместо номеров пар","Нижняя статистика","Скрывать личные данные","Отсчёт до обеда и перемен","Показывать завтра после занятий"};
    static final String[] THEMES={"Тёмная","Светлая","AMOLED","Графит","Бирюза","Роза","Фиолет","Material You"};
    static final String[] MOTIFS={"01","02","03","04","05","06","07","08","09","10","solid"};
    static final String[] MOTIF_LABELS={"Классический","Орбита","Лепестки","Прилив","Складка","Ленты","Расцвет","Облако","Срез","Эхо","Сплошной фон"};
    static SharedPreferences prefs(Context c){return c.getSharedPreferences(STORE,0);}
    static SharedPreferences bridge(Context c){return c.getSharedPreferences("FlutterSharedPreferences",0);}
    static JSONObject object(String raw){try{return new JSONObject(raw);}catch(Exception e){return new JSONObject();}}
    static JSONObject obj(JSONObject x,String k){JSONObject v=x==null?null:x.optJSONObject(k);return v==null?new JSONObject():v;}
    static JSONArray arr(JSONObject x,String k){JSONArray v=x==null?null:x.optJSONArray(k);return v==null?new JSONArray():v;}
    static String prefKey(int id){return "instance:"+id;}
    static int index(String key){return Arrays.asList(KEYS).indexOf(key);}
    static String kind(Context c,int id){
        AppWidgetProviderInfo p=AppWidgetManager.getInstance(c).getAppWidgetInfo(id);
        if(p==null||p.provider==null||!c.getPackageName().equals(p.provider.getPackageName()))return null;
        for(String k:KEYS)if(component(c,k).equals(p.provider))return k;
        return null;
    }
    static ComponentName component(Context c,String key){return new ComponentName(c,c.getPackageName()+".JournalV2"+Character.toUpperCase(key.charAt(0))+key.substring(1));}
    static boolean bool(JSONObject o,String key,boolean fallback){Object v=o.opt(key);return v instanceof Boolean?(Boolean)v:fallback;}
    /** A valid explicit choice is authoritative. Legacy false suppresses
     * artwork only when there is no valid new motif; migration is idempotent. */
    static String motif(JSONObject raw){
        Object explicit=raw.opt("motif");
        if(explicit instanceof String&&Arrays.asList(MOTIFS).contains(explicit))return (String)explicit;
        return bool(raw,"illustration",true)?"01":"solid";
    }
    static JSONObject validateConfig(JSONObject raw){
        JSONObject out=new JSONObject();
        try{
            String theme=raw.optString("color","dark");
            out.put("color",Arrays.asList(COLORS).contains(theme)?theme:"dark");
            for(String s:SWITCHES)out.put(s,bool(raw,s,!s.equals("hidePersonal")||raw.has("hidePersonal")));
            String motif=motif(raw);out.put("motif",motif);
            // Derived for old consumers; never a competing user control.
            out.put("illustration",!motif.equals("solid"));
            String day=raw.optString("scheduleDay","today");
            out.put("scheduleDay",day.equals("tomorrow")||routeDate(day)?day:"today");
        }catch(JSONException impossible){throw new AssertionError(impossible);}
        return out;
    }
    static JSONObject options(Context c,int id){SharedPreferences p=prefs(c);return validateConfig(object(p.getString(prefKey(id),p.getString("defaults","{}"))));}
    static boolean date(String s){
        if(s==null||!s.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}"))return false;
        SimpleDateFormat f=format("yyyy-MM-dd"); f.setLenient(false);
        try{return s.equals(f.format(f.parse(s)));}catch(ParseException e){return false;}
    }
    static boolean routeDate(String s){return date(s)&&s.compareTo("2020-01-01")>=0&&s.compareTo("2100-01-01")<=0;}
    static final TimeZone ZONE=TimeZone.getTimeZone("Europe/Minsk");
    static final Locale RU=new Locale("ru","BY");
    static SimpleDateFormat format(String pat){SimpleDateFormat f=new SimpleDateFormat(pat,RU);f.setTimeZone(ZONE);return f;}
    static String day(long ms){return format("yyyy-MM-dd").format(new Date(ms));}
    static String shift(String day,int n){
        if(!date(day))return "";try {Calendar c=Calendar.getInstance(ZONE,RU);c.setTime(format("yyyy-MM-dd").parse(day));c.add(Calendar.DATE,n);return day(c.getTimeInMillis());}catch(Exception ignored){return "";}
    }
    static String monday(long now){Calendar c=Calendar.getInstance(ZONE,RU);c.setTimeInMillis(now);return shift(day(now),-(c.get(Calendar.DAY_OF_WEEK)+5)%7);}
    /** Capture the disclosure generation/flags as one preference-map read.
     * Re-check it at the host publication boundary, not just model creation. */
    static final class Gate {
        private final long epoch;private final boolean personal,rooms;
        Gate(long epoch,boolean personal,boolean rooms){this.epoch=epoch;this.personal=personal;this.rooms=rooms;}
        boolean same(Gate other){return other!=null&&epoch==other.epoch&&personal==other.personal&&rooms==other.rooms;}
    }
    static Gate gate(Context c){
        Map<String,?> p=bridge(c).getAll();Object epoch=p.get(EPOCH);
        return new Gate(epoch instanceof Long?(Long)epoch:0L,
            Boolean.TRUE.equals(p.get("flutter.widgetV2Personal")),Boolean.TRUE.equals(p.get("flutter.widgetV2Rooms")));
    }
    static long currentEpoch(Context c){return gate(c).epoch;}
    /** A day is not an identity: two groups can refresh the same calendar
     * date. Legacy or revoked tokens must never affect the new frame. */
    static JSONObject refreshState(Context c,String day){
        try{
            JSONObject state=object(c.getSharedPreferences(REFRESH_STORE,0).getString(day,""));
            Object epoch=state.opt("epoch");
            return (epoch instanceof Integer||epoch instanceof Long)&&
                ((Number)epoch).longValue()==currentEpoch(c)?state:new JSONObject();
        }catch(RuntimeException malformed){return new JSONObject();}
    }
    static boolean allowed(Context c,JSONObject s,boolean lock){return allowed(gate(c),s,lock);}
    private static boolean allowed(Gate gate,JSONObject s,boolean lock){
        if(s.optInt("schema")!=2||!(lock?"lock":"home").equals(s.optString("scope"))||s.optLong("epoch",-1)!=gate.epoch||!date(s.optString("studyDate"))||s.optJSONObject("days")==null)return false;
        if(!(s.opt("personalAllowed") instanceof Boolean)||!(s.opt("roomsAllowed") instanceof Boolean))return false;
        return (!s.optBoolean("personalAllowed")||(!lock&&gate.personal)) && (!s.optBoolean("roomsAllowed")||(!lock&&gate.rooms));
    }
    /** Rebuild a lock payload from an explicit numeric/enumerated allowlist, without private text. */
    static JSONObject lockCopy(JSONObject src) throws JSONException{
        JSONObject out=new JSONObject();for(String k:new String[]{"schema","epoch","scope","studyDate","weekStart","validUntilMs","personalAllowed","roomsAllowed"})out.put(k,src.get(k));
        if(!date(out.optString("weekStart")))throw new JSONException("week");
        if(src.has(PUBLICATION_TICK))out.put(PUBLICATION_TICK,publicationTick(src));
        JSONObject days=obj(src,"days"),safe=new JSONObject();
        for(Iterator<String> it=days.keys();it.hasNext();){String k=it.next();if(!date(k))continue;
            JSONObject d=obj(days,k),q=new JSONObject();
            String st=d.optString("status","unknown"), reason=d.optString("reason","");
            if(!Arrays.asList("scheduled","empty","possibleRest","notPublished","groupMissing","noGroup","unknown","offline","error","archiveUnavailable","loading").contains(st))st="unknown";
            q.put("status",st);if(d.opt("loading") instanceof Boolean)q.put("loading",d.getBoolean("loading"));if(d.has("warning")||d.optBoolean("stale"))q.put("stale",true);if(Arrays.asList("sunday","saturday","rest","holiday","publishedEmpty","dayOff","vacation").contains(reason))q.put("reason",reason);
            for(String t:new String[]{"startMs","endMs","verifiedAtMs"})if(d.opt(t) instanceof Number)q.put(t,d.getLong(t));
            q.put("timingValid",bool(d,"timingValid",false));JSONArray slots=arr(d,"slots"),list=new JSONArray();for(int i=0;i<Math.min(32,slots.length());i++){
                JSONObject a=slots.optJSONObject(i),b=new JSONObject();if(a==null||a.optInt("number")<1)continue;
                for(String f:new String[]{"number","startMs","endMs","breakStartMs","breakEndMs"})if(a.opt(f) instanceof Number)b.put(f,a.getLong(f));
                for(String f:new String[]{"lunchInside","lunchAfter","windowAfter"})if(a.opt(f) instanceof Boolean)b.put(f,a.getBoolean(f));
                String gap=a.optString("gapBefore","");if(Arrays.asList("window","lunch","break").contains(gap))b.put("gapBefore",gap);
                list.put(b);
            }q.put("slots",list);safe.put(k,q);
        }out.put("days",safe);return out;
    }
    /** A Dart Timeline.now tick uses CLOCK_MONOTONIC, not the user-adjustable
     * wall clock. Reject malformed, mismatched and implausibly future ticks;
     * a missing field still permits old local upgrade/fixture payloads. */
    private static long publicationTick(JSONObject value)throws JSONException{
        if(!value.has(PUBLICATION_TICK))return -1L;
        Object raw=value.get(PUBLICATION_TICK);
        if(!(raw instanceof Integer)&&!(raw instanceof Long))throw new JSONException("publication tick");
        long tick=((Number)raw).longValue();
        if(tick<=0)throw new JSONException("publication tick");
        return tick;
    }
    private static long pairedTick(JSONObject home,JSONObject lock)throws JSONException{
        long tick=publicationTick(home);
        if(tick!=publicationTick(lock)||tick>SystemClock.uptimeMillis()*1000L+1_000_000L)
            throw new JSONException("publication tick mismatch");
        return tick;
    }
    static String orderScope(Context c){
        if(Build.VERSION.SDK_INT>=24)try{
            int boot=Settings.Global.getInt(c.getContentResolver(),Settings.Global.BOOT_COUNT,-1);
            if(boot>=0)return "boot:"+boot;
        }catch(RuntimeException ignored){}
        return PROCESS_SCOPE;
    }
    private static String receipt(String raw)throws Exception{
        if(raw==null||raw.isEmpty())return "";
        byte[] digest=MessageDigest.getInstance("SHA-256").digest(raw.getBytes(StandardCharsets.UTF_8));
        StringBuilder text=new StringBuilder(64);
        for(byte b:digest)text.append(String.format(Locale.ROOT,"%02x",b&255));
        return text.toString();
    }
    private static Map<String,Object> fields(String raw){
        JSONObject m=object(raw);Map<String,Object> result=new HashMap<>();
        for(String k:new String[]{"home","lock","config"})result.put(k,m.opt(k));
        return result;
    }
    private static long backgroundTick(String raw){
        try{
            Map<String,Object> m=fields(raw);
            if(!(m.get("home") instanceof String)||!(m.get("lock") instanceof String))return -1;
            return pairedTick(object((String)m.get("home")),object((String)m.get("lock")));
        }catch(JSONException invalid){return -1;}
    }
    private static boolean usable(Context c,JSONObject h,JSONObject l,long now){
        Gate gate=gate(c);
        return allowed(gate,h,false)&&allowed(gate,l,true)&&h.optLong("epoch")==l.optLong("epoch")
            &&now<h.optLong("validUntilMs")&&now<l.optLong("validUntilMs");
    }
    /** The startup durable fallback is a one-shot recovery inbox, never an
     * unconditional overwrite of a newer accepted foreground projection. */
    static synchronized boolean restoreBackground(Context c,String raw){
        return accept(c,fields(raw),raw,true);
    }
    static synchronized boolean acceptBackground(Context c,String raw){
        return accept(c,fields(raw),raw,false);
    }
    static synchronized boolean accept(Context c,Map<?,?> map){
        return accept(c,map,null,false);
    }
    /** All writers serialize through this lock. The payload, order scope and
     * consumed-background receipt are committed atomically in one store. */
    private static boolean accept(Context c,Map<?,?> map,String background,boolean startup){
        try{
            if(map==null||!(map.get("home") instanceof String)||!(map.get("lock") instanceof String)||!(map.get("config") instanceof String))return false;
            String hRaw=(String)map.get("home");
            JSONObject h=object(hRaw),l=object((String)map.get("lock"));
            // An incoming projection may have expired while a worker or launcher
            // was suspended. Never replace a still-usable frame with expired data.
            if(!usable(c,h,l,System.currentTimeMillis()))return false;
            if(!h.optString("studyDate").equals(l.optString("studyDate"))||
                !h.optString("weekStart").equals(l.optString("weekStart"))||
                h.optLong("validUntilMs")!=l.optLong("validUntilMs"))return false;
            long tick=pairedTick(h,l);
            SharedPreferences p=prefs(c);String scope=orderScope(c);
            JSONObject previousHome=object(p.getString("snapshot","")),previousLock=object(p.getString("lock",""));
            boolean current=usable(c,previousHome,previousLock,System.currentTimeMillis()),
                sameScope=scope.equals(p.getString(ORDER_SCOPE,""));
            long prior;
            try{prior=publicationTick(previousHome);}catch(JSONException invalid){prior=-1;}
            boolean sameEpoch=previousHome.optLong("epoch",-1)==h.optLong("epoch",-2),
                comparable=allowed(c,previousHome,false)&&sameScope&&sameEpoch&&prior>0&&tick>0;
            String bgDigest=background==null?"":receipt(background);
            if(background!=null){
                if(bgDigest.equals(p.getString(BACKGROUND_RECEIPT,"")))return false;
                // After a restart on a different boot (or a legacy upgrade)
                // the unread cached raw value cannot prove it is newer. Keep
                // valid foreground data; a subsequent live publication can win.
                if((startup&&current&&!comparable)||(current&&sameEpoch&&prior>0&&tick<0)||
                    (comparable&&tick<=prior)){
                    p.edit().putString(BACKGROUND_RECEIPT,bgDigest).commit();return false;
                }
            }else if(comparable&&tick<prior){
                // The new channel connection works and another live engine
                // has already supplied a strictly newer valid projection.
                return current;
            }
            String safeLock=lockCopy(l).toString();
            String defaults=validateConfig(object((String)map.get("config"))).toString();
            // The privacy boundary can advance during JSON validation.
            if(!usable(c,h,l,System.currentTimeMillis()))return false;
            SharedPreferences.Editor edit=p.edit().putString("snapshot",hRaw).putString("lock",safeLock)
                .putString("defaults",defaults).putString(ORDER_SCOPE,scope);
            if(background!=null)edit.putString(BACKGROUND_RECEIPT,bgDigest);
            else{
                // Consume old inbox bytes when foreground takes ownership.
                // A genuinely newer pending background publication remains
                // recoverable by the listener (or the next startup).
                String pending=bridge(c).getString(BG,null);
                long pendingTick=backgroundTick(pending);
                if(pending!=null&&(tick<0||pendingTick<=tick))edit.putString(BACKGROUND_RECEIPT,receipt(pending));
            }
            return edit.commit();
        }catch(Exception e){return false;}
    }
    static synchronized void purgeStale(Context c){
        SharedPreferences p=prefs(c);Gate current=gate(c);SharedPreferences.Editor edit=p.edit();
        if(!allowed(current,object(p.getString("snapshot","")),false))edit.remove("snapshot");
        if(!allowed(current,object(p.getString("lock","")),true))edit.remove("lock");
        edit.apply();
    }
    /** A terminal worker result cannot prove delivery. Confirm the real
     * accepted projection, allowing a newer verified result for this date to
     * supersede an exact background payload (e.g. foreground resumed). */
    static synchronized boolean backgroundPublished(Context c,String day,long requestedAt,long now){
        if(!date(day))return false;
        SharedPreferences p=prefs(c);
        String shown=p.getString("snapshot","");
        JSONObject home=object(shown),lock=object(p.getString("lock",""));
        if(!usable(c,home,lock,now))return false;
        JSONObject current=obj(obj(home,"days"),day);
        String status=current.optString("status");
        if(!Arrays.asList("scheduled","empty").contains(status)||current.optBoolean("stale")||
            current.has("warning")&&!current.isNull("warning"))return false;
        long checked=current.optLong("verifiedAtMs");
        if(checked<=0||checked>now)return false;
        if(checked>=requestedAt)return true;
        // A foreground request may share a check that finished immediately
        // before the tap. Its exact accepted home frame is still proof.
        String raw=bridge(c).getString(BG,null);
        String submitted=raw==null?"":object(raw).optString("home","");
        return !submitted.isEmpty()&&submitted.equals(shown)&&
            checked>=Math.max(0L,requestedAt-4_000L);
    }
    static JSONObject snapshot(Context c,boolean lock,long now){JSONObject s=object(prefs(c).getString(lock?"lock":"snapshot",""));return allowed(c,s,lock)&&now<s.optLong("validUntilMs")?s:new JSONObject();}
    static String title(String k){int n=index(k);return n<0?"Journal":TITLES[n];}
}
