package eugggeneee.journal;
import android.app.Activity;
import android.appwidget.*;
import android.content.*;
import android.content.res.Configuration;
import android.graphics.*;
import android.os.*;
import android.text.Layout;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.io.*;
import java.util.*;

// Uses the installed OS AppWidgetManager and real production RemoteViews. This
// is a test host, not Pixel Launcher or an OEM lock screen.
public final class Probe extends Activity {
 private final String[] kinds={"now","schedule","tasks","grades","absences","week","actions"};
 private final Map<String,Integer> ids=new LinkedHashMap<>();
 private final JSONArray rows=new JSONArray();
 private final Handler handler=new Handler(Looper.getMainLooper());
 private AppWidgetManager manager;private AppWidgetHost host;private FrameLayout root;private File out;
 private JSONObject suite;private JSONArray plan;private int next,second;private String current;
 private static void must(boolean v,String m){if(!v)throw new IllegalStateException(m);}
 static String read(InputStream is)throws IOException{try(InputStream in=is){return new String(in.readAllBytes(),java.nio.charset.StandardCharsets.UTF_8);}}
 private void write(String name,String s)throws IOException{try(FileWriter f=new FileWriter(new File(out,name))){f.write(s);}}
 private void fail(Throwable t){try{write("failed.txt",android.util.Log.getStackTraceString(t));}catch(Exception ignored){} android.util.Log.e("JournalProbe", "failed",t);}
 @Override protected void onCreate(Bundle b){super.onCreate(b);root=new FrameLayout(this);setContentView(root);out=new File(getFilesDir(),"shots-v2");out.mkdirs();root.post(()->{try{start();}catch(Throwable e){fail(e);}});}
 private int bind(String kind) {
  int id=host.allocateAppWidgetId();
  must(manager.bindAppWidgetIdIfAllowed(id,JournalWidgetStoreV2.component(this,kind)),"bind denied for "+kind);
  must(manager.getAppWidgetInfo(id)!=null,"not bound");return id;
 }
 private void start()throws Exception{
  manager=AppWidgetManager.getInstance(this);host=new AppWidgetHost(this,324);host.startListening();
  write("android-truth.txt",JournalWidgetTruthProbe.run(this));
  Set<ComponentName> reported=new HashSet<>(),expected=new HashSet<>();
  for(String kind:kinds)expected.add(JournalWidgetStoreV2.component(this,kind));
  for(AppWidgetProviderInfo i:manager.getInstalledProviders())if(getPackageName().equals(i.provider.getPackageName())){
   must(i.configure!=null&&i.configure.getClassName().endsWith(".JournalWidgetConfigureV2"),"missing instance configuration");
   must((i.resizeMode&AppWidgetProviderInfo.RESIZE_BOTH)==AppWidgetProviderInfo.RESIZE_BOTH,"not resizable");
   reported.add(i.provider);
  }
  must(reported.equals(expected),"registered gallery contains nonexistent/missing legacy/v2 kinds: "+reported);
  File old=new File(getFilesDir(),"before-v2.json"); if(getIntent().getBooleanExtra("upgrade",false)){
   must(old.isFile(),"missing baseline proof");
   must(PinBeforeV2.RECORD.equals(getSharedPreferences("FlutterSharedPreferences",0).getString("flutter.data_v1","")),"journal bytes changed during upgrade");
   JSONArray pins=new JSONArray(read(new FileInputStream(old)));for(int n=0;n<pins.length();n++){
    JSONObject pin=pins.getJSONObject(n);if(pin.getString("provider").contains(".JournalV2"))continue;
    must(manager.getAppWidgetInfo(pin.getInt("id"))==null,"retired provider still bound");
   }
   write("upgrade.txt","Old widget IDs detached; original Flutter data_v1 bytes survived package update.\n");
  }
  String device=getIntent().getStringExtra("device");
  suite=new JSONObject(read(getAssets().open("journal-widget-probe.json")));
  plan=suite.getJSONObject("plans").getJSONArray(device);
  write("russian-copy.txt",JournalWidgetPluralProbe.run(suite.getJSONObject("sets").getJSONObject("original").getJSONObject("home")));
  write("daybar.txt",""+JournalDayRailTruth.run(suite));
  getSharedPreferences("FlutterSharedPreferences",0).edit().putBoolean("flutter.widgetV2Rooms",true)
   .putBoolean("flutter.widgetV2Personal",true).putLong("flutter.widgetEpoch",suite.getJSONObject("sets").getJSONObject("original").getJSONObject("home").getLong("epoch")).commit();
  for(String k:kinds)ids.put(k,bind(k));second=bind("now");
  JSONObject a=new JSONObject().put("rooms",false).put("hidePersonal",true).put("color","rose");
  JournalWidgetStoreV2.prefs(this).edit().putString("instance:"+ids.get("now"),a.toString()).commit();
  must(!JournalWidgetStoreV2.options(this,ids.get("now")).getBoolean("rooms")&&JournalWidgetStoreV2.options(this,second).getBoolean("rooms"),"instance options leaked to new copy");
  seed("original");int id=second;
  write("draft-preview.txt",JournalWidgetDraftProbe.run(this,id,1798013200000L));
  AppWidgetHostView v=host.createView(this,id,manager.getAppWidgetInfo(id));
  root.addView(v,new FrameLayout.LayoutParams(dp(this,338),dp(this,158)));
  v.updateAppWidgetSize(new Bundle(),338,158,338,158);
  // Observe two distinguishable production updates on the same bound ID. Merely
  // finding a v2 resource ID would also accept the previous/placeholder layout.
  bindCase(v,id,false,"");
 }
 private void bindCase(AppWidgetHostView v,int widget,boolean lesson,String prior)throws Exception{
  seed(lesson?"showcase":"noGroup");
  RemoteViews rv=JournalWidgetRenderV2.render(this,widget,"now",338,158,false,1798005000000L);
  View reference=rv.apply(this,new FrameLayout(this));
  String sig=visibleLabels(reference);must(!sig.isEmpty()&&!sig.equals(prior),"bound states indistinguishable");
  manager.updateAppWidget(widget,rv);awaitHost(v,widget,rv,reference,sig,prior,lesson,0);
 }
 private static String visibleLabels(View v){
  if(v.getVisibility()!=View.VISIBLE)return "";
  StringBuilder s=new StringBuilder();if(v instanceof TextView){
   TextView t=(TextView)v;if(t.getText().length()>0){
    s.append(t.getId()).append(':').append(t.getText()).append('\n');
   }
  }
  if(v instanceof ViewGroup){ViewGroup g=(ViewGroup)v;for(int i=0;i<g.getChildCount();i++)s.append(visibleLabels(g.getChildAt(i)));}
  return s.toString();
 }
 private void awaitHost(AppWidgetHostView v,int widget,RemoteViews rv,View reference,String sig,String prior,boolean lesson,int tick){handler.postDelayed(()->{try{
  View actual=v.getChildCount()==1?v.getChildAt(0):null;
  if(actual==null||actual.getWidth()<=0||actual.getHeight()<=0||!sig.equals(visibleLabels(actual))){
   must(tick<53,"Binder did not deliver exact requested production "+(lesson?"lesson":"empty")+" state");
   // A concurrent resize callback may publish a system-clock render once.
   if(tick==12||tick==28)manager.updateAppWidget(widget,rv);
   awaitHost(v,widget,rv,reference,sig,prior,lesson,tick+1);return;
  }
  if(!lesson){bindCase(v,widget,true,sig);return;}
  int w=actual.getWidth(),h=actual.getHeight();
  reference.measure(View.MeasureSpec.makeMeasureSpec(w,View.MeasureSpec.EXACTLY),View.MeasureSpec.makeMeasureSpec(h,View.MeasureSpec.EXACTLY));
  reference.layout(0,0,w,h);save(reference,"bound-direct-reference.png");save(actual,"bound-child.png");save(v,"bound-host.png");
  int[] a=new int[2],b=new int[2];actual.getLocationInWindow(a);v.getLocationInWindow(b);
  JSONObject proof=new JSONObject().put("states",new JSONArray().put("noGroup").put("showcase")).put("matchedVisibleLabels",true)
    .put("clockMs",1798005000000L).put("childX",a[0]-b[0]).put("childY",a[1]-b[1]).put("width",w).put("height",h);
  write("bound-proof.json",proof.toString());
  write("binding.txt","Bound "+ids.size()+" catalog types; checked two independent now IDs and two distinct production states on the same AppWidgetHostView.\n");step();
 }catch(Throwable e){fail(e);}},150);}
 private void seed(String name)throws Exception{
  if(name.equals(current))return;JSONObject pair=suite.getJSONObject("sets").getJSONObject(name);
  Map<String,String> m=new HashMap<>();m.put("home",pair.getJSONObject("home").toString());m.put("lock",pair.getJSONObject("lock").toString());m.put("config","{}");
  must(JournalWidgetStoreV2.accept(this,m),"production rejected fixture "+name);current=name;
 }
 private int id(String name){return getResources().getIdentifier(name,"id",getPackageName());}
 private static int dp(Context c,float d){return Math.max(1,Math.round(c.getResources().getDisplayMetrics().density*d));}
 private void save(View v,String filename)throws Exception{
  must(v.getWidth()>0&&v.getHeight()>0,"unmeasured view");Bitmap image=Bitmap.createBitmap(v.getWidth(),v.getHeight(),Bitmap.Config.ARGB_8888);
  try{v.draw(new Canvas(image));try(OutputStream f=new FileOutputStream(new File(out,filename))){must(image.compress(Bitmap.CompressFormat.PNG,100,f),"PNG failed");}}finally{image.recycle();}
 }
 private static void inspect(View v,JSONArray text,JSONObject measured)throws JSONException{
  if(v.getVisibility()!=View.VISIBLE)return;
  if(v.getContentDescription()!=null)text.put(v.getContentDescription().toString());
  if(v instanceof TextView){TextView t=(TextView)v;String s=t.getText().toString();
   if(!s.isEmpty()){text.put(s);Layout l=t.getLayout();if(l==null||l.getLineCount()==0||t.getWidth()==0||t.getHeight()==0)measured.put("zeroBounds",measured.optInt("zeroBounds")+1);
    if(l!=null) {
     int ell=0;for(int n=0;n<l.getLineCount();n++)ell+=l.getEllipsisCount(n);
     measured.put("ellipsized",measured.optInt("ellipsized")+ell);
     if(l.getLineCount()>0 && l.getLineEnd(l.getLineCount()-1)<s.length())measured.put("incomplete",measured.optInt("incomplete")+1);
   }}
  }
  if(v instanceof ViewGroup){ViewGroup g=(ViewGroup)v;for(int j=0;j<g.getChildCount();j++)inspect(g.getChildAt(j),text,measured);}
 }
 private void step(){handler.post(()->{try{
  if(next>=plan.length()){
   // Leave the actual checked, bound IDs in a known state for the seven
   // production configure-Activity screenshots. Cancel each editor without saving.
   seed("showcase");SharedPreferences.Editor editor=JournalWidgetStoreV2.prefs(this).edit();
   StringBuilder bindings=new StringBuilder();for(String k:kinds){editor.remove("instance:"+ids.get(k));bindings.append(k).append('\t').append(ids.get(k)).append('\n');}
   must(editor.commit(),"could not reset test-only editor defaults");
   write("configure-ids.tsv",bindings.toString());write("rows.json",rows.toString());write("done.txt","ok\n");return;
  }
  if(isFinishing()||isDestroyed())throw new IllegalStateException("probe activity stopped");
  JSONObject e=plan.getJSONObject(next++);String mode=e.getString("textScale");
  Configuration conf=new Configuration(getResources().getConfiguration());conf.fontScale=mode.equals("large")?1.3f:mode.equals("maximum")?2f:1f;
  conf.uiMode=(conf.uiMode&~Configuration.UI_MODE_NIGHT_MASK)|(e.getString("theme").equals("dark")?Configuration.UI_MODE_NIGHT_YES:Configuration.UI_MODE_NIGHT_NO);
  Context c=createConfigurationContext(conf);String k=e.getString("kind"),f=e.getString("family");int wid=e.getInt("width"),hei=e.getInt("height"),widget=ids.get(k);
  boolean lock=e.getBoolean("locked");seed(e.getString("case"));
  JournalWidgetStoreV2.prefs(this).edit().putString("instance:"+widget,e.getJSONObject("options").toString()).commit();
  long midnight=suite.getJSONObject("sets").getJSONObject(current).getJSONObject("home").getJSONObject("days").getJSONObject(suite.getString("studyDate")).getLong("startMs");
  long now=midnight+60000L*e.getInt("minute");
  RemoteViews rv=JournalWidgetRenderV2.render(c,widget,k,wid,hei,lock,now);View child=rv.apply(c,new FrameLayout(c));
  int w=dp(c,wid),h=dp(c,hei);child.measure(View.MeasureSpec.makeMeasureSpec(w,View.MeasureSpec.EXACTLY),View.MeasureSpec.makeMeasureSpec(h,View.MeasureSpec.EXACTLY));child.layout(0,0,w,h);
  String filename=e.getString("id")+".png";save(child,filename);JSONArray labels=new JSONArray();JSONObject counts=new JSONObject();inspect(child,labels,counts);
  must(labels.length()>0,"no readable content: "+filename);
  String joined=labels.toString();
  JSONObject opts=e.getJSONObject("options");
  for(String[] pair:new String[][]{{"illustration","v2_art"},{"bottomStats","v2_stats"}}) {
   View part=child.findViewById(id(pair[1]));if(part!=null&&!opts.getBoolean(pair[0]))must(part.getVisibility()==View.GONE,"hidden block retained footprint: "+pair[1]+" "+filename);
  }
  View tap=child.findViewById(android.R.id.background);must(tap!=null&&tap.hasOnClickListeners(),"primary widget tap not bound "+filename);
  View refresh=child.findViewById(id("v2_refresh"));
  if(refresh!=null&&refresh.getVisibility()==View.VISIBLE)must(!lock&&refresh.hasOnClickListeners()&&Math.min(refresh.getWidth(),refresh.getHeight())+1>=dp(c,48),"refresh target overlaps, undersized, or present on lock: "+filename);
  if(!opts.getBoolean("rooms")||lock)for(String forbidden:new String[]{"Б-215","А-101","Б-999"})must(!joined.contains(forbidden),"room in concealed content: "+filename);

  if(lock){for(String leak:new String[]{"Технология программирования","Бухгалтерский учёт","Б-215","А-101","Сдать работу","Учебный предмет"})must(!joined.contains(leak),"private lock label "+leak);}
  // Full subject text must not be ellipsized by Android; report fitted fallbacks separately.
  must(counts.optInt("ellipsized")==0&&counts.optInt("incomplete")==0&&counts.optInt("zeroBounds")==0,"clipped native text in "+filename+" "+counts);
  JSONObject o=new JSONObject().put("id",e.getString("id")).put("kind",k).put("png",filename).put("width",wid).put("height",hei).put("pixelWidth",w).put("pixelHeight",h)
   .put("renderer","RemoteViews-applied").put("family",f).put("locked",lock).put("nativeText",counts).put("fallback",joined.contains("Открыть подробнее")||joined.contains("Открыть запись"));
  rows.put(o);step();
 }catch(Throwable err){fail(err);}});}
}
