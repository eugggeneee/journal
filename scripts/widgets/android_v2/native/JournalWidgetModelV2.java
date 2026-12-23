package eugggeneee.journal;

import org.json.*;
import java.util.*;
import static eugggeneee.journal.JournalWidgetStoreV2.*;

/** Immutable-by-consumer view projection: no demo labels, no fake bell times. */
final class JournalWidgetModelV2 {
    static final class Row{ final String lead,text,tail,route;final boolean selected;
        Row(String l,String t,String a,String r,boolean s){lead=l;text=t;tail=a;route=r;selected=s;}}
    String kicker="",title="",number="",unit="",detail="",badge="",route="",refreshDay="",liveKey="";
    String consistency="",stats="",scaleDescription=""; double scaleValue=-1; final String[] metricValues={"","",""}; long liveEnd, boundary=Long.MAX_VALUE; boolean timed=false,rail=false;
    final ArrayList<Row> rows=new ArrayList<>(); JSONArray slots=new JSONArray();long shownAt;
    static String time(long ms){return ms>0?format("HH:mm").format(new Date(ms)):"";}
    static String caption(String date){if(!date(date))return "";try{return format("d MMMM").format(format("yyyy-MM-dd").parse(date));}catch(Exception e){return "";}}
    static String weekday(String d){if(!date(d))return "";try{return format("EE").format(format("yyyy-MM-dd").parse(d));}catch(Exception e){return "";}}
    /** Russian cardinal inflection; ordinal lesson positions are written separately (3-я пара). */
    static String word(int n,String one,String few,String many){int a=(int)(Math.abs((long)n)%100),b=a%10;return a>=11&&a<=14?many:b==1?one:b>=2&&b<=4?few:many;}
    static String counted(int n,String one,String few,String many){return n+" "+word(n,one,few,many);}
    static String value(double x){return String.format(RU,"%.2f",x);}
    static String status(JSONObject day){
        if(bool(day,"loading",false)&&!Arrays.asList("scheduled","empty").contains(day.optString("status")))return "Загрузка…";
        switch(day.optString("status","unknown")){
            case "empty":return "Занятий нет";case "possibleRest":return "Возможно, выходной";case "notPublished":return "Расписание не опубликовано";
            case "groupMissing":return "Группа не найдена";case "noGroup":return "Выберите группу";case "offline":return "Нет сети";case "error":return "Не удалось получить расписание";
            case "archiveUnavailable":return "Архив недоступен";case "loading":return "Загрузка…";default:return "Расписание не найдено";
        }
    }
    static String join(JSONObject slot,String k){LinkedHashSet<String> parts=new LinkedHashSet<>();JSONArray a=arr(slot,"entries");for(int i=0;i<a.length();i++){JSONObject e=a.optJSONObject(i);if(e!=null&&!e.optString(k).isEmpty())parts.add(e.optString(k));}return android.text.TextUtils.join(" / ",parts);}
    static String subject(JSONObject s){String q=join(s,"subject");return !q.isEmpty()?q:s.optInt("number")+"-я пара";}
    static final class Phase{JSONObject first,last,active,next,prior;boolean valid,inner,after,before,lunch,window;long end,start;}
    static Phase phase(JSONObject day,long at,boolean breaks){
        Phase p=new Phase();JSONArray a=arr(day,"slots");p.valid=bool(day,"timingValid",false)&&a.length()>0;
        for(int i=0;i<a.length();i++){JSONObject s=a.optJSONObject(i);if(s==null)continue;long start=s.optLong("startMs"),end=s.optLong("endMs");if(start<=0||end<=start){p.valid=false;continue;}
            if(p.first==null||start<p.first.optLong("startMs"))p.first=s;if(p.last==null||end>p.last.optLong("endMs"))p.last=s;
            if(start<=at&&at<end&&(p.active==null||start<p.active.optLong("startMs")))p.active=s;
            if(start>at&&(p.next==null||start<p.next.optLong("startMs")))p.next=s;
            if(end<=at&&(p.prior==null||end>p.prior.optLong("endMs")))p.prior=s;
        }
        if(!p.valid||p.first==null)return p;
        p.before=at<p.first.optLong("startMs");p.after=at>=p.last.optLong("endMs");
        if(p.active!=null){JSONObject s=p.active;p.start=s.optLong("startMs");p.end=s.optLong("endMs");long b=s.optLong("breakStartMs"),r=s.optLong("breakEndMs");
            boolean split=b>p.start&&r>b&&r<p.end;for(int i=0;split&&i<a.length();i++){JSONObject o=a.optJSONObject(i);if(o!=null&&o!=s&&o.optInt("number")!=s.optInt("number")&&o.optLong("startMs")<r&&o.optLong("endMs")>b)split=false;}
            if(split&&at>=b&&at<r){p.inner=true;p.lunch=s.optBoolean("lunchInside");p.end=breaks?r:s.optLong("endMs");}
            else if(split&&breaks&&at<b)p.end=b;
        }else if(p.next!=null){p.end=p.next.optLong("startMs");if(p.prior!=null){p.start=p.prior.optLong("endMs");p.lunch="lunch".equals(p.next.optString("gapBefore"))||p.prior.optBoolean("lunchAfter");p.window="window".equals(p.next.optString("gapBefore"));}}
        return p;
    }
    static JournalWidgetModelV2 build(JSONObject snap,JSONObject o,String key,long at,boolean lock){
        JournalWidgetModelV2 m=new JournalWidgetModelV2();m.shownAt=at;m.route=key;m.kicker=title(key);String today=day(at),d=today;JSONObject days=obj(snap,"days"),cur=obj(days,today);
        final boolean personal=!lock&&!bool(o,"hidePersonal",false)&&bool(snap,"personalAllowed",false);
        final boolean rooms=!lock&&bool(o,"rooms",true)&&bool(snap,"roomsAllowed",false);
        java.text.SimpleDateFormat localFormat=new java.text.SimpleDateFormat("yyyy-MM-dd",Locale.ROOT);String localDay=localFormat.format(new Date(at));boolean breaks=bool(o,"countBreaks",true);
        Phase now=phase(cur,at,breaks);if(key.equals("schedule")){
            String wanted=o.optString("scheduleDay","today");
            if(routeDate(wanted))d=wanted;
            else if(wanted.equals("tomorrow")||now.after&&bool(o,"tomorrowAfter",true))d=shift(today,1);
        }
        JSONObject day=obj(days,d),person=obj(snap,"personal");
        if(key.equals("schedule"))m.route="schedule/"+d;
        String first=monday(at),last=shift(first,13);if((key.equals("schedule")||key.equals("week")||key.equals("now"))&&d.compareTo(first)>=0&&d.compareTo(last)<=0)m.refreshDay=d;
        if(snap.length()==0){
            m.title="Нет свежих данных";m.detail="Откройте Journal для обновления";return m;
        }
        if(!personal&&Arrays.asList("grades","tasks","absences").contains(key)){
            m.title="Личные данные скрыты";m.detail="Подробности в Journal";return m;
        }
        switch(key){
            case "schedule": case "now": case "actions":{
                m.route=key.equals("schedule")?"schedule/"+d:key;m.slots=arr(day,"slots");Phase ph=phase(day,at,breaks);m.rail=m.slots.length()>0&&ph.valid;
                m.title=status(day);m.detail=day.optString("status").equals("empty")?"В этот день пар нет":"Открыть расписание";
                for(int i=0;i<m.slots.length();i++){
                    JSONObject s=m.slots.optJSONObject(i);if(s==null)continue;
                    String lead=bool(o,"showTimes",true)&&s.optLong("startMs")>0?time(s.optLong("startMs")):Integer.toString(s.optInt("number"));
                    m.rows.add(new Row(lead,subject(s),rooms?join(s,"room"):"","schedule/"+d,ph.valid&&!ph.inner&&ph.active!=null&&s.optInt("number")==ph.active.optInt("number")));
                    for(String t:new String[]{"startMs","breakStartMs","breakEndMs","endMs"}){long b=s.optLong(t);if(b>at)m.boundary=Math.min(m.boundary,b);}
                }
                boolean scheduled="scheduled".equals(day.optString("status"))&&m.slots.length()>0;
                if(key.equals("schedule")){
                    m.kicker=caption(d);if(scheduled){
                        m.number=""+m.slots.length();m.badge=d.substring(8);m.unit=word(m.slots.length(),"пара","пары","пар");m.title=m.slots.length()==1?"Одна пара":"Занятия на день";
                        m.detail=ph.valid?"До "+time(ph.last.optLong("endMs")):"Время звонков неизвестно";
                    }
                    JSONArray changes=arr(day,"changes");if(!lock&&changes.length()>0){m.rows.add(0,new Row("↔","Изменения в расписании",""+changes.length(),"changes/"+d,true));}
                }else if(scheduled){
                    if(!ph.valid){m.title="Время звонков неизвестно";m.detail="Занятия есть в расписании";}
                    else if(ph.after){m.title="Пары закончились";m.badge="✓";m.detail="Последняя пара до "+time(ph.last.optLong("endMs"));
                        if(bool(o,"tomorrowAfter",true)){String tomorrow=shift(today,1);JSONObject t=obj(days,tomorrow);m.detail="Завтра: "+("scheduled".equals(t.optString("status"))?counted(arr(t,"slots").length(),"пара","пары","пар"):status(t).toLowerCase(RU));}}
                    else{
                        JSONObject current=ph.active;String reason;
                        if(ph.before){m.kicker="До первой пары";m.title=subject(ph.first);m.badge=""+ph.first.optInt("number");reason="до начала";}
                        else if(current!=null&&!ph.inner){m.kicker=current.optBoolean("changed")?"Замена":"Идёт сейчас";String room=rooms?join(current,"room"):"";if(!room.isEmpty())m.kicker+=" · ауд. "+room;m.title=subject(current);m.badge=""+current.optInt("number");
                            m.liveKey=today+":"+current.optInt("number")+":"+current.optLong("startMs");m.liveEnd=ph.end;
                            reason=ph.end==current.optLong("breakStartMs")?(current.optBoolean("lunchInside")?"до обеда":"до перемены"):"до звонка";}
                        else {m.kicker="Ход дня";m.title=ph.lunch?"Обед":ph.window?"Окно":"Перемена";m.badge=ph.lunch?"☀":"•";reason=ph.inner?(breaks?"до продолжения":"до конца пары"):"до пары";}
                        if(ph.end>at){long n=(ph.end-at+59999)/60000;m.number=n>60?String.format(RU,"%d:%02d",n/60,n%60):""+n;m.unit=n>60?"ч:мин":"мин";m.detail=reason+" · "+time(ph.end);m.timed=true;}
                    }
                }
                if(key.equals("actions")){
                    m.rows.clear();m.rail=false;m.timed=false;m.kicker="Действия";m.number=ph.valid&&!ph.inner&&ph.active!=null?""+ph.active.optInt("number"):"";m.unit=m.number.isEmpty()?"":"номер пары";m.detail="Быстрые действия";m.title=m.number.isEmpty()?"Добавить запись":subject(ph.active);
                    for(String[] r:new String[][]{{"＋","Отметка","addGrade"},{"◷","Пропуск","addAbsence"},{"✎","Пометка","addMark"}})m.rows.add(new Row(r[0],r[1],"",r[2],false));
                }
                if(key.equals("now")&&personal&&bool(o,"bottomStats",true)){
                    JSONObject g=obj(person,"grades"),a=obj(person,"absences"),t=obj(person,"tasks");
                    ArrayList<String> info=new ArrayList<>();if(g.has("average"))info.add("≈"+value(g.optDouble("average")));if(a.has("monthHours")&&localDay.startsWith(a.optString("month","!")))info.add(a.optInt("monthHours")+" ч пропусков");if(t.has("count"))info.add("Задания: "+t.optInt("count"));if(g.has("average"))m.metricValues[0]="≈"+value(g.optDouble("average"));if(a.has("monthHours")&&localDay.startsWith(a.optString("month","!")))m.metricValues[1]=a.optInt("monthHours")+" ч";if(t.has("count"))m.metricValues[2]=""+t.optInt("count");m.stats=android.text.TextUtils.join("   ·   ",info);
                }break;
            }
            case "week":{
                String monday=monday(at),end=shift(monday,6);m.route="week/"+monday;m.kicker="Неделя";m.title=monday.substring(0,7).equals(end.substring(0,7))?Integer.parseInt(monday.substring(8))+"–"+caption(end):caption(monday)+" – "+caption(end);
                int known=0,total=0;for(int i=0;i<7;i++){String v=shift(monday,i);JSONObject x=obj(days,v);String st=x.optString("status");int n=arr(x,"slots").length();
                    if(st.equals("scheduled")||st.equals("empty")){known++;total+=n;}String body=st.equals("scheduled")?counted(n,"пара","пары","пар"):st.isEmpty()||st.equals("unknown")?"Нет данных":status(x);
                    m.rows.add(new Row(weekday(v),body,"","schedule/"+v,today.equals(v)));}
                m.number=known>0?""+total:"";m.unit=word(total,"пара","пары","пар");m.scaleValue=known>0?known/7.0:-1;m.scaleDescription="Опубликовано дней: "+known+" из 7";m.detail=known==0?"Пока нет опубликованных дней":known==7?"За всю неделю":"По опубликованным дням";break;
            }
            case "tasks":{
                JSONObject t=obj(person,"tasks");int count=t.optInt("count");m.kicker="Задания";m.title=count>0?"Ближайшие сроки":t.optInt("totalCount")>0?"Всё выполнено":"Заданий пока нет";m.number=t.has("count")?""+count:"";m.unit=word(count,"задание","задания","заданий");int total=t.optInt("totalCount",-1);if(total>0&&count<=total){m.scaleValue=(total-count)/(double)total;m.scaleDescription="Выполнено заданий: "+(total-count)+" из "+total;}int nextDue=obj(t,"dueDays").optInt(shift(localDay,1));m.detail=count>0?(nextDue>0?"На завтра: "+nextDue:"Открыть список"):"Активных заданий нет";
                JSONArray a=arr(t,"items");for(int i=0;i<a.length();i++){JSONObject q=a.optJSONObject(i);if(q==null)continue;String date=q.optString("due","");m.rows.add(new Row(date.equals(localDay)?"Сегодня":caption(date),q.optString("text"),"",key,i==0));}break;
            }
            case "grades":{
                JSONObject g=obj(person,"grades");m.kicker="Успеваемость";m.title=g.has("average")?"Средний балл":"Отметок пока нет";m.number=g.has("average")?value(g.optDouble("average")):"";m.unit=g.has("average")?"≈":"";m.detail=g.has("average")?counted(g.optInt("count"),"отметка","отметки","отметок"):"Добавьте первую отметку";if(g.has("average")){m.scaleValue=g.optDouble("average")/10.;m.scaleDescription="Средний балл: "+value(g.optDouble("average"))+" из 10";}
                JSONArray a=arr(g,"latest");for(int i=0;i<a.length();i++){JSONObject q=a.optJSONObject(i);if(q!=null)m.rows.add(new Row(""+q.optInt("value"),q.optString("subject"),q.optString("kind"),key,i==0));}break;
            }
            case "absences":{
                JSONObject a=obj(person,"absences");boolean same=localDay.startsWith(a.optString("month","!"));m.kicker="Пропуски";if(!same){m.title="Данные за месяц устарели";m.detail="Обновите Journal";break;}
                int n=a.optInt("monthHours"),limit=a.optInt("monthLimit");m.title=n>limit?"Лимит превышен":n==limit&&n>0?"Лимит исчерпан":n==0?"Пропусков нет":"В пределах лимита";m.number=""+n;m.unit="ч";m.detail="из "+limit+" ч лимита";if(limit>0){m.scaleValue=n/(double)limit;m.scaleDescription="Использовано "+n+" ч из "+limit;}
                JSONArray latest=arr(a,"latest");for(int i=0;i<latest.length();i++){JSONObject q=latest.optJSONObject(i);if(q!=null)m.rows.add(new Row(q.optInt("hours")+" ч",q.optString("subject",caption(q.optString("date"))),weekday(q.optString("date")),key,i==0));}
                if(m.rows.isEmpty()){m.rows.add(new Row("Месяц","Остаток лимита",a.optInt("monthRemaining")+" ч",key,true));m.rows.add(new Row("Семестр","Остаток лимита",a.optInt("semesterRemaining")+" ч",key,false));}break;
            }
        }
        if(bool(day,"loading",false))m.consistency="Обновляется…";
        else if(day.optBoolean("stale")||day.has("warning"))m.consistency="Сохранённые данные";
        return m;
    }
}
