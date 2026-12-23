package eugggeneee.journal;

import android.appwidget.*;
import android.content.*;
import org.json.*;
import java.util.*;
import java.text.*;

/** The only native persistent values are a replaceable projection and per-instance options. */
final class JournalWidgetStoreV2 {
    static final String STORE="journal.widgets.v2", BG="flutter.widgetV2Background", EPOCH="flutter.widgetEpoch";
    static final String[] KEYS={"now","schedule","tasks","grades","absences","week","actions"};
    static final String[] TITLES={"Сейчас","Расписание","Задания","Отметки","Пропуски","Неделя","Действия"};
    static final String[] COLORS={"dark","light","amoled","graphite","teal","rose","purple","materialYou"};
    static final String[] SWITCHES={"illustration","rooms","showTimes","bottomStats","hidePersonal","countBreaks","tomorrowAfter"};
    static final String[] LABELS={"Иллюстрации","Показывать кабинеты","Время вместо номеров пар","Нижняя статистика","Скрывать личные данные","Отсчёт до обеда и перемен","Показывать завтра после занятий"};
    static final String[] THEMES={"Тёмная","Светлая","AMOLED","Графит","Бирюза","Роза","Фиолет","Material You"};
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
    static JSONObject validateConfig(JSONObject raw){
        JSONObject out=new JSONObject();
        try{
            String theme=raw.optString("color","dark");
            out.put("color",Arrays.asList(COLORS).contains(theme)?theme:"dark");
            for(String s:SWITCHES)out.put(s,bool(raw,s,!s.equals("hidePersonal")||raw.has("hidePersonal")));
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
    static boolean allowed(Context c,JSONObject s,boolean lock){
        SharedPreferences p=bridge(c);
        if(s.optInt("schema")!=2||!(lock?"lock":"home").equals(s.optString("scope"))||s.optLong("epoch",-1)!=p.getLong(EPOCH,0L)||!date(s.optString("studyDate"))||s.optJSONObject("days")==null)return false;
        if(!(s.opt("personalAllowed") instanceof Boolean)||!(s.opt("roomsAllowed") instanceof Boolean))return false;
        return (!s.optBoolean("personalAllowed")||(!lock&&p.getBoolean("flutter.widgetV2Personal",false))) && (!s.optBoolean("roomsAllowed")||(!lock&&p.getBoolean("flutter.widgetV2Rooms",false)));
    }
    /** Rebuild a lock payload from an explicit numeric/enumerated allowlist, without private text. */
    static JSONObject lockCopy(JSONObject src) throws JSONException{
        JSONObject out=new JSONObject();for(String k:new String[]{"schema","epoch","scope","studyDate","weekStart","validUntilMs","personalAllowed","roomsAllowed"})out.put(k,src.get(k));
        if(!date(out.optString("weekStart")))throw new JSONException("week");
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
    static synchronized boolean accept(Context c,Map<?,?> map){
        try{
            if(map==null||!(map.get("home") instanceof String)||!(map.get("lock") instanceof String)||!(map.get("config") instanceof String))return false;
            JSONObject h=object((String)map.get("home")),l=object((String)map.get("lock"));
            if(!allowed(c,h,false)||!allowed(c,l,true)||h.optLong("epoch")!=l.optLong("epoch"))return false;
            prefs(c).edit().putString("snapshot",(String)map.get("home")).putString("lock",lockCopy(l).toString()).putString("defaults",validateConfig(object((String)map.get("config"))).toString()).apply();return true;
        }catch(Exception e){return false;}
    }
    static boolean acceptBackground(Context c,String raw){JSONObject m=object(raw);Map<String,Object> fields=new HashMap<>();for(String k:new String[]{"home","lock","config"})fields.put(k,m.opt(k));return accept(c,fields);}
    static synchronized void purgeStale(Context c){
        SharedPreferences p=prefs(c);if(!allowed(c,object(p.getString("snapshot","")),false))p.edit().remove("snapshot").apply();if(!allowed(c,object(p.getString("lock","")),true))p.edit().remove("lock").apply();
    }
    static JSONObject snapshot(Context c,boolean lock,long now){JSONObject s=object(prefs(c).getString(lock?"lock":"snapshot",""));return allowed(c,s,lock)&&now<s.optLong("validUntilMs")?s:new JSONObject();}
    static String title(String k){int n=index(k);return n<0?"Journal":TITLES[n];}
}
