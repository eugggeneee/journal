package eugggeneee.journal;
import org.json.*;
import java.util.List;

/** Actual native geometry vs settled Flutter measurements from a mounted DayBar. */
final class JournalDayRailTruth {
 private static void must(boolean v,String s){if(!v)throw new IllegalStateException(s);}
 static int run(JSONObject suite)throws JSONException{
  JSONArray rails=suite.getJSONArray("railCases");
  for(int z=0;z<rails.length();z++){
   JSONObject tc=rails.getJSONObject(z),d=suite.getJSONObject("railDays").getJSONObject(tc.getString("signature"));
   long base=d.getLong("startMs"),at=base+tc.getInt("minute")*60000L;JSONArray expectedParts=tc.getJSONArray("parts");
   List<JournalDayRailV2.Part> actual=JournalDayRailV2.geometry(d.getJSONArray("slots"),at,(float)tc.getDouble("width"));
   must(actual.size()==expectedParts.length(),"rail count "+tc.getString("id"));
   for(int j=0;j<actual.size();j++){
    JournalDayRailV2.Part a=actual.get(j);JSONObject g=expectedParts.getJSONObject(j);
    String ident=a.pause()?"pause-"+(a.start-base)/60000L+"-"+(a.end-base)/60000L:"node-"+a.number;
    must(ident.equals(g.getString("id"))&&Math.abs(a.x-g.getDouble("x"))<.61&&Math.abs(a.width-g.getDouble("w"))<.61&&a.active==g.getBoolean("selected"),"wrong daybar geometry "+tc.getString("id")+" "+ident);
   }
  }
  return rails.length();
 }
 public static void main(String[] args)throws Exception{
  String json=new String(java.nio.file.Files.readAllBytes(java.nio.file.Paths.get(args[0])),java.nio.charset.StandardCharsets.UTF_8);
  System.out.println(run(new JSONObject(json))+" native geometry cases passed");
 }
}
