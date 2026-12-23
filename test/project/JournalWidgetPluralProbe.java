package eugggeneee.journal;

import org.json.JSONArray;
import org.json.JSONObject;

/** Independent Russian UI-copy checks. Cases include teen exceptions and a full 100-cycle. */
final class JournalWidgetPluralProbe {
    private static final String[][] NOUNS={
        {"пара","пары","пар"},{"задание","задания","заданий"},{"отметка","отметки","отметок"},
        {"час","часа","часов"},{"минута","минуты","минут"},{"день","дня","дней"}
    };
    private static String reference(int n,String[] words) {
        // Explicit endings, independent of production's category calculation.
        int last=Math.abs(n%100);
        for(int ending:new int[]{1,21,31,41,51,61,71,81,91}) if(last==ending)return words[0];
        for(int ending:new int[]{2,3,4,22,23,24,32,33,34,42,43,44,52,53,54,62,63,64,72,73,74,82,83,84,92,93,94}) if(last==ending)return words[1];
        return words[2];
    }
    private static int checked;
    private static void must(boolean pass,String where){checked++;if(!pass)throw new AssertionError(where);}
    static String run(JSONObject seed) throws Exception {
        checked=0;
        for(int n=0;n<=120;n++)for(String[] forms:NOUNS) {
            String want=reference(n,forms);
            must(JournalWidgetModelV2.word(n,forms[0],forms[1],forms[2]).equals(want),"Russian unit: "+n+" "+forms[0]);
            must(JournalWidgetModelV2.counted(n,forms[0],forms[1],forms[2]).equals(n+" "+want),"Russian count: "+n+" "+forms[0]);
        }
        JSONObject data=new JSONObject(seed.toString()),days=data.getJSONObject("days");
        String today=data.getString("studyDate");
        JSONObject day=days.getJSONObject(today);long start=day.getLong("startMs"),minute=60000L,at=start+510*minute;
        JSONObject personal=data.getJSONObject("personal"),tasks=personal.getJSONObject("tasks"),grades=personal.getJSONObject("grades");
        for(int n=0;n<=120;n++) {
            tasks.put("count",n).put("totalCount",n);
            grades.put("count",n);if(n>0)grades.put("average",7.5);else grades.remove("average");
            JournalWidgetModelV2 t=JournalWidgetModelV2.build(data,new JSONObject(),"tasks",at,false);
            must(t.number.equals(""+n)&&t.unit.equals(reference(n,NOUNS[1])),"visible Android tasks: "+n+" "+t.unit);
            JournalWidgetModelV2 g=JournalWidgetModelV2.build(data,new JSONObject(),"grades",at,false);
            if(n>0)must(g.detail.equals(n+" "+reference(n,NOUNS[2])),"visible Android grades: "+g.detail);
        }
        // Replace unrelated days with empty confirmed days to make the weekly total unambiguous.
        for(java.util.Iterator<String> it=days.keys();it.hasNext();){JSONObject d=days.getJSONObject(it.next());d.put("status","empty").put("slots",new JSONArray());}
        String tomorrow=JournalWidgetStoreV2.shift(today,1);
        for(int n=1;n<=7;n++){
            JSONArray slots=new JSONArray();
            for(int j=1;j<=n;j++)slots.put(new JSONObject().put("number",j).put("startMs",start+(510+60*j)*minute).put("endMs",start+(560+60*j)*minute));
            day.put("status","scheduled").put("timingValid",true).put("slots",slots);
            JSONObject td=days.optJSONObject(tomorrow);if(td!=null)td.put("status","empty").put("slots",new JSONArray());
            String expected=n+" "+reference(n,NOUNS[0]);
            JournalWidgetModelV2 s=JournalWidgetModelV2.build(data,new JSONObject(),"schedule",at,false);
            must((s.number+" "+s.unit).equals(expected),"visible Android schedule: "+s.number+" "+s.unit);
            JournalWidgetModelV2 w=JournalWidgetModelV2.build(data,new JSONObject(),"week",at,false);
            must((w.number+" "+w.unit).equals(expected),"visible Android week total "+w.number+" "+w.unit);
            must(w.rows.stream().anyMatch(r->r.route.equals("schedule/"+today)&&r.text.equals(expected)),"visible Android week row "+expected);
            if(td!=null){
                td.put("status","scheduled").put("slots",slots);
                JournalWidgetModelV2 finished=JournalWidgetModelV2.build(data,new JSONObject(),"now",start+1300*minute,false);
                must(finished.detail.contains(expected),"after classes: "+finished.detail+" expected "+expected);
            }
        }
        return checked+" Russian unit and actual Android copy checks passed";
    }
    public static void main(String[] args)throws Exception {
        String s=new String(java.nio.file.Files.readAllBytes(java.nio.file.Paths.get(args[0])),java.nio.charset.StandardCharsets.UTF_8);
        System.out.println(run(new JSONObject(s)));
    }
}
