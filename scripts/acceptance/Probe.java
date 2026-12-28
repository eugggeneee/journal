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
import java.util.concurrent.*;

// Uses the installed OS AppWidgetManager and real production RemoteViews. This
// is a test host, not Pixel Launcher or an OEM lock screen.
public final class Probe extends Activity {
 private final String[] kinds={"now","schedule","tasks","grades","absences","week","actions"};
 private final Map<String,Integer> ids=new LinkedHashMap<>();
 private final JSONArray rows=new JSONArray();
 private final Handler handler=new Handler(Looper.getMainLooper());
 private final ExecutorService worker=Executors.newSingleThreadExecutor();
 private volatile boolean stopped;private volatile long maxUiMs;private volatile int uiSteps;
 private interface Task{void run()throws Exception;}
 private void work(Task task){if(stopped)return;worker.execute(()->{try{must(Looper.myLooper()!=Looper.getMainLooper(),"background job dispatched to UI");if(!stopped)task.run();}catch(Throwable e){fail(e);}});}
 private void ui(String stage,Task task){handler.post(()->{if(stopped)return;try{
  long start=SystemClock.elapsedRealtime();task.run();long dt=SystemClock.elapsedRealtime()-start;
  uiSteps++;maxUiMs=Math.max(maxUiMs,dt);must(dt<4000,"main thread near ANR ("+dt+"ms): "+stage);
 }catch(Throwable e){fail(e);}});}

 private AppWidgetManager manager;private AppWidgetHost host;private FrameLayout root;private File out;
 private JSONObject suite;private JSONArray plan;private int next,second;private String current;
 private static void must(boolean v,String m){if(!v)throw new IllegalStateException(m);}
 static String read(InputStream is)throws IOException{try(InputStream in=is){return new String(in.readAllBytes(),java.nio.charset.StandardCharsets.UTF_8);}}
 private void write(String name,String s)throws IOException{try(FileWriter f=new FileWriter(new File(out,name))){f.write(s);}}
 private void fail(Throwable t){stopped=true;try{write("failed.txt",android.util.Log.getStackTraceString(t));}catch(Exception ignored){} android.util.Log.e("JournalProbe", "failed",t);}
 @Override protected void onCreate(Bundle b){super.onCreate(b);root=new FrameLayout(this);setContentView(root);out=new File(getFilesDir(),"shots-v2");out.mkdirs();root.post(()->work(this::prepare));}
 private int bind(String kind) {
  int id=host.allocateAppWidgetId();
  // These seven settings screenshots are for home-screen instances, not keyguard.
  // Never rely on a platform/OEM default: production conservatively conceals an unknown host.
  Bundle options=new Bundle();options.putInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY,AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN);
  options.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,360);options.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH,360);
  options.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,180);options.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,180);
  must(manager.bindAppWidgetIdIfAllowed(id,JournalWidgetStoreV2.component(this,kind),options),"bind denied for "+kind);
  must(manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY)==AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN,"home host category not registered");
  must(manager.getAppWidgetInfo(id)!=null,"not bound");return id;
 }
 private void prepare()throws Exception{
  // More than nine thousand assertions, JSON decoding and file writes are not UI work.
  write("android-truth.txt",JournalWidgetTruthProbe.run(this));
  suite=new JSONObject(read(getAssets().open("journal-widget-probe.json")));
  verifyRefreshFeedback();
  String device=getIntent().getStringExtra("device");plan=suite.getJSONObject("plans").getJSONArray(device);
  write("russian-copy.txt",JournalWidgetPluralProbe.run(suite.getJSONObject("sets").getJSONObject("original").getJSONObject("home")));
  write("daybar.txt",""+JournalDayRailTruth.run(suite));
  getSharedPreferences("FlutterSharedPreferences",0).edit().putBoolean("flutter.widgetV2Rooms",true)
   .putBoolean("flutter.widgetV2Personal",true).putLong("flutter.widgetEpoch",suite.getJSONObject("sets").getJSONObject("original").getJSONObject("home").getLong("epoch")).commit();
  ui("open host",this::startHost);
 }
 private void verifyRefreshFeedback()throws Exception{
  String day=suite.getString("studyDate");long now=100000L;SharedPreferences p=getSharedPreferences("journal.widgets.v2.refresh",0);String previous=p.getString(day,null);
  try{for(String[] test:new String[][]{{"loading","49999","loading","Проверяем расписание"},{"loading","50000","ready","Обновить расписание"},{"updated","6999","success","Расписание обновлено"},{"unchanged","6999","success","Расписание не изменилось"},{"error","6999","error","Не удалось обновить расписание"},{"unavailable","6999","error","Не удалось обновить расписание"},{"updated","7000","ready","Обновить расписание"},{"loading","-1","ready","Обновить расписание"}}){
   must(p.edit().putString(day,new JSONObject().put("status",test[0]).put("at",now-Long.parseLong(test[1])).toString()).commit(),"could not seed refresh feedback test");
   String[] actual=JournalWidgetRenderV2.refreshFeedback(this,day,now);must(actual[0].equals(test[2])&&actual[1].equals(test[3]),"wrong refresh feedback state: "+Arrays.toString(test));
  }}finally{SharedPreferences.Editor editor=p.edit();if(previous==null)editor.remove(day);else editor.putString(day,previous);must(editor.commit(),"could not restore refresh test fixture");}
 }
 private void startHost()throws Exception{
  manager=AppWidgetManager.getInstance(this);host=new AppWidgetHost(this,324);host.startListening();
  work(this::awaitRegistry);
 }
 static boolean registryReady(Set<?> reported,Set<?> expected,long elapsed){
  if(reported.equals(expected))return true;
  if(reported.isEmpty()&&elapsed<30_000L)return false;
  throw new IllegalStateException("wrong installed widget registry after "+elapsed+"ms: "+reported+"; expected "+expected);
 }
 private void awaitRegistry()throws Exception{
  // PackageManager can see the exact manifest before AppWidgetService publishes
  // a just-installed package. Only an entirely empty service result may retry.
  Set<ComponentName> declared=new HashSet<>(),expected=new HashSet<>();
  for(String kind:kinds)expected.add(JournalWidgetStoreV2.component(this,kind));
  Intent update=new Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE).setPackage(getPackageName());
  for(android.content.pm.ResolveInfo row:getPackageManager().queryBroadcastReceivers(update,android.content.pm.PackageManager.GET_META_DATA)){
   android.content.pm.ActivityInfo info=row.activityInfo;
   if(info!=null&&info.metaData!=null&&info.metaData.containsKey(AppWidgetManager.META_DATA_APPWIDGET_PROVIDER))declared.add(new ComponentName(info.packageName,info.name));
  }
  must(declared.equals(expected),"installed APK declares wrong provider set: "+declared);
  long start=SystemClock.elapsedRealtime();int emptyReads=0;
  while(!stopped){
   Set<ComponentName> reported=new HashSet<>();
   for(AppWidgetProviderInfo i:manager.getInstalledProviders())if(getPackageName().equals(i.provider.getPackageName())){
    must(i.configure!=null&&i.configure.getClassName().endsWith(".JournalWidgetConfigureV2"),"missing instance configuration");
    must((i.resizeMode&AppWidgetProviderInfo.RESIZE_BOTH)==AppWidgetProviderInfo.RESIZE_BOTH,"not resizable");reported.add(i.provider);
   }
   long elapsed=SystemClock.elapsedRealtime()-start;
   if(registryReady(reported,expected,elapsed)){write("registry.txt","7 manifest + 7 AppWidgetService providers; "+emptyReads+" empty reads; "+elapsed+"ms\n");break;}
   emptyReads++;Thread.sleep(250);
  }
  if(stopped)return;
  File old=new File(getFilesDir(),"before-v2.json"); if(getIntent().getBooleanExtra("upgrade",false)){
   must(old.isFile(),"missing baseline proof");
   must(PinBeforeV2.RECORD.equals(getSharedPreferences("FlutterSharedPreferences",0).getString("flutter.data_v1","")),"journal bytes changed during upgrade");
   JSONArray pins=new JSONArray(read(new FileInputStream(old)));for(int n=0;n<pins.length();n++){
    JSONObject pin=pins.getJSONObject(n);if(pin.getString("provider").contains(".JournalV2"))continue;
    must(manager.getAppWidgetInfo(pin.getInt("id"))==null,"retired provider still bound");
   }
   write("upgrade.txt","Old widget IDs detached; original Flutter data_v1 bytes survived package update.\n");
  }
  bindNext(0);
 }
 private void bindNext(int number){
  if(number<kinds.length){ui("bind "+kinds[number],()->{String k=kinds[number];ids.put(k,bind(k));bindNext(number+1);});return;}
  ui("bind second instance",()->{second=bind("now");work(this::prepareDraft);});
 }
 private void prepareDraft()throws Exception{
  JSONObject a=new JSONObject().put("rooms",false).put("hidePersonal",true).put("color","rose");
  JournalWidgetStoreV2.prefs(this).edit().putString("instance:"+ids.get("now"),a.toString()).commit();
  must(!JournalWidgetStoreV2.options(this,ids.get("now")).getBoolean("rooms")&&JournalWidgetStoreV2.options(this,second).getBoolean("rooms"),"instance options leaked to new copy");
  seed("original");
  ui("draft views",()->{String proof=JournalWidgetDraftProbe.run(this,second,1798013200000L);
     work(()->{write("draft-preview.txt",proof);ui("attach bound host",this::attachHost);});});
 }
 private void attachHost()throws Exception{
  int id=second;
  AppWidgetHostView v=host.createView(this,id,manager.getAppWidgetInfo(id));
  root.addView(v,new FrameLayout.LayoutParams(dp(this,338),dp(this,158)));
  Bundle hostOptions=new Bundle();hostOptions.putInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY,AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN);
  v.updateAppWidgetSize(hostOptions,338,158,338,158);
  // Observe two distinguishable production updates on the same bound ID. Merely
  // finding a v2 resource ID would also accept the previous/placeholder layout.
  bindCase(v,id,false,"");
 }
 private void bindCase(AppWidgetHostView v,int widget,boolean lesson,String prior)throws Exception{
  work(()->{seed(lesson?"showcase":"noGroup");RemoteViews rv=JournalWidgetRenderV2.render(this,widget,"now",338,158,false,1798005000000L);
   ui("sample bound labels",()->{
  View reference=rv.apply(this,new FrameLayout(this));
  String sig=visibleLabels(reference);must(!sig.isEmpty()&&!sig.equals(prior),"bound states indistinguishable");
  manager.updateAppWidget(widget,rv);awaitHost(v,widget,rv,reference,sig,prior,lesson,0);});});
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
 private void awaitHost(AppWidgetHostView v,int widget,RemoteViews rv,View reference,String sig,String prior,boolean lesson,int tick){handler.postDelayed(()->ui("bound match",()->{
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
  reference.layout(0,0,w,h);Bitmap reread=snapshot(reference),child=snapshot(actual),whole=snapshot(v);
  int[] a=new int[2],b=new int[2];actual.getLocationInWindow(a);v.getLocationInWindow(b);
  JSONObject proof=new JSONObject().put("states",new JSONArray().put("noGroup").put("showcase")).put("matchedVisibleLabels",true)
    .put("clockMs",1798005000000L).put("childX",a[0]-b[0]).put("childY",a[1]-b[1]).put("width",w).put("height",h);
  work(()->{save(reread,"bound-direct-reference.png");save(child,"bound-child.png");save(whole,"bound-host.png");
  write("bound-proof.json",proof.toString());
  write("binding.txt","Bound "+ids.size()+" catalog types; checked two independent now IDs and two distinct production states on the same AppWidgetHostView.\n");checkCompactActionResize(0);});
 }),150);}
 // Actual provider minResize and intermediate geometries; these are not
 // gallery families, so do not inflate the native image manifest counts.
 private static final int[][] COMPACT_ACTION_SIZES={{108,44},{132,110},{167,179},{168,110},{180,169},{250,110}};
 private static final float[] ACTION_SCALES={1f,1.3f,2f};
 private void checkCompactActionResize(int index)throws Exception{
  int count=COMPACT_ACTION_SIZES.length*ACTION_SCALES.length;
  if(index==count){write("action-resize.txt",count+" actual compact action resize checks\n");prepareNext();return;}
  int[] size=COMPACT_ACTION_SIZES[index%COMPACT_ACTION_SIZES.length];float scale=ACTION_SCALES[index/COMPACT_ACTION_SIZES.length];
  int widget=ids.get("actions");Configuration cfg=new Configuration(getResources().getConfiguration());cfg.fontScale=scale;Context c=createConfigurationContext(cfg);
  RemoteViews rv=JournalWidgetRenderV2.render(c,widget,"actions",size[0],size[1],false,1798005000000L);
  ui("action resize "+size[0]+"x"+size[1]+" @"+scale,()->{
   View child=rv.apply(c,new FrameLayout(c));int w=dp(c,size[0]),h=dp(c,size[1]);child.measure(View.MeasureSpec.makeMeasureSpec(w,View.MeasureSpec.EXACTLY),View.MeasureSpec.makeMeasureSpec(h,View.MeasureSpec.EXACTLY));child.layout(0,0,w,h);
   String label=size[0]+"×"+size[1]+" @"+scale;JSONArray labels=new JSONArray();JSONObject counts=new JSONObject();inspect(child,labels,counts);
   must(labels.length()>0&&counts.optInt("ellipsized")==0&&counts.optInt("incomplete")==0&&counts.optInt("zeroBounds")==0&&counts.optInt("clippedPaint")==0,"action resize native clipping "+label+" "+counts);
   JSONArray shown=new JSONArray();visibleText(child,shown);must(shown.length()>0,"blank compact action "+label);
   View tap=child.findViewById(android.R.id.background);must(tap!=null&&tap.hasOnClickListeners(),"missing compact action entry "+label);
   if(size[0]>=168&&size[1]>=66){for(int i=0;i<3;i++){View action=child.findViewById(id("v2_short_action_"+i));must(action!=null&&action.getVisibility()==View.VISIBLE&&action.hasOnClickListeners()&&Math.min(action.getWidth(),action.getHeight())+1>=dp(c,48),"undersized horizontal action "+label+" #"+i);}}
   else {View first=child.findViewById(id("v2_short_action_0")),list=child.findViewById(id("v2_rows"));must((first==null||first.getVisibility()!=View.VISIBLE)&&(list==null||list.getVisibility()!=View.VISIBLE),"impossible direct action targets "+label);}
   work(()->checkCompactActionResize(index+1));
  });
 }
 private void seed(String name)throws Exception{
  if(name.equals(current))return;JSONObject pair=suite.getJSONObject("sets").getJSONObject(name);
  Map<String,String> m=new HashMap<>();m.put("home",pair.getJSONObject("home").toString());m.put("lock",pair.getJSONObject("lock").toString());m.put("config","{}");
  must(JournalWidgetStoreV2.accept(this,m),"production rejected fixture "+name);current=name;
 }
 private int id(String name){return getResources().getIdentifier(name,"id",getPackageName());}
 private static int dp(Context c,float d){return Math.max(1,Math.round(c.getResources().getDisplayMetrics().density*d));}
 private static Bitmap snapshot(View view){
  must(view.getWidth()>0&&view.getHeight()>0,"unmeasured view");Bitmap image=Bitmap.createBitmap(view.getWidth(),view.getHeight(),Bitmap.Config.ARGB_8888);
  view.draw(new Canvas(image));return image;
 }
 private void save(Bitmap image,String filename)throws Exception{
  try(OutputStream f=new FileOutputStream(new File(out,filename))){must(image.compress(Bitmap.CompressFormat.PNG,100,f),"PNG failed");}
  finally{image.recycle();}
 }
 @Override protected void onDestroy(){stopped=true;handler.removeCallbacksAndMessages(null);worker.shutdownNow();if(host!=null)host.stopListening();super.onDestroy();}
 private static boolean clippedText(TextView t,Layout l){
  if(l==null||l.getLineCount()==0)return true;
  int available=t.getHeight()-t.getCompoundPaddingTop()-t.getCompoundPaddingBottom();
  if(l.getHeight()>available+1)return true;
  int room=available-l.getHeight(),gravity=t.getGravity()&Gravity.VERTICAL_GRAVITY_MASK;
  float dy=t.getCompoundPaddingTop()+((gravity==Gravity.CENTER_VERTICAL)?Math.max(0,room)/2f:gravity==Gravity.BOTTOM?Math.max(0,room):0);
  float x1=Float.POSITIVE_INFINITY,x2=Float.NEGATIVE_INFINITY,y1=dy+l.getLineTop(0),y2=dy+l.getLineBottom(l.getLineCount()-1);
  for(int line=0;line<l.getLineCount();line++){x1=Math.min(x1,t.getCompoundPaddingLeft()+l.getLineLeft(line));x2=Math.max(x2,t.getCompoundPaddingLeft()+l.getLineRight(line));}
  if(x1< -1||x2>t.getWidth()+1||y1< -1||y2>t.getHeight()+1)return true;
  View child=t;while(child.getParent() instanceof ViewGroup){
   ViewGroup parent=(ViewGroup)child.getParent();float x=child.getLeft()-parent.getScrollX(),y=child.getTop()-parent.getScrollY();
   x1+=x;x2+=x;y1+=y;y2+=y;
   if(parent.getClipChildren()&&(x1< -1||x2>parent.getWidth()+1||y1< -1||y2>parent.getHeight()+1))return true;
   child=parent;
  }return false;
 }
 private static JSONObject meaning(JournalWidgetModelV2 m)throws JSONException{
  JSONObject a=new JSONObject().put("title",m.title).put("reading",m.number).put("unit",m.unit).put("hint",m.detail).put("eyebrow",m.kicker).put("consistency",m.consistency).put("rowCount",""+m.rows.size());
  for(int i=0;i<m.rows.size();i++){JournalWidgetModelV2.Row r=m.rows.get(i);ArrayList<String> parts=new ArrayList<>();for(String p:new String[]{r.lead,r.text,r.tail})if(!p.isEmpty())parts.add(p);a.put("row"+i,android.text.TextUtils.join(" | ",parts));}
  int stats=0;for(String p:m.metricValues)if(!p.isEmpty())stats++;return a.put("statsCount",""+stats);
 }
 private static boolean visibleContains(JSONArray visible,String token){for(int i=0;i<visible.length();i++)if(visible.optString(i).contains(token))return true;return false;}
 private static void visibleText(View v,JSONArray text){
  if(v.getVisibility()!=View.VISIBLE)return;if(v instanceof TextView){String t=((TextView)v).getText().toString();if(!t.isEmpty())text.put(t);}
  if(v instanceof ViewGroup){ViewGroup g=(ViewGroup)v;for(int i=0;i<g.getChildCount();i++)visibleText(g.getChildAt(i),text);}
 }
 private static int viewCount(View v,int target){int n=v.getId()==target?1:0;if(v instanceof ViewGroup){ViewGroup g=(ViewGroup)v;for(int i=0;i<g.getChildCount();i++)n+=viewCount(g.getChildAt(i),target);}return n;}
 private static void inspect(View v,JSONArray text,JSONObject measured)throws JSONException{
  if(v.getVisibility()!=View.VISIBLE)return;
  if(v.getContentDescription()!=null)text.put(v.getContentDescription().toString());
  if(v instanceof TextView){TextView t=(TextView)v;String s=t.getText().toString();
   if(!s.isEmpty()){text.put(s);Layout l=t.getLayout();if(l==null||l.getLineCount()==0||t.getWidth()==0||t.getHeight()==0)measured.put("zeroBounds",measured.optInt("zeroBounds")+1);
    if(l!=null) {
     if(clippedText(t,l))measured.put("clippedPaint",measured.optInt("clippedPaint")+1);
     int ell=0;for(int n=0;n<l.getLineCount();n++)ell+=l.getEllipsisCount(n);
     measured.put("ellipsized",measured.optInt("ellipsized")+ell);
     if(l.getLineCount()>0 && l.getLineEnd(l.getLineCount()-1)<s.length())measured.put("incomplete",measured.optInt("incomplete")+1);
   }}
  }
  if(v instanceof ViewGroup){ViewGroup g=(ViewGroup)v;for(int j=0;j<g.getChildCount();j++)inspect(g.getChildAt(j),text,measured);}
 }
 private void prepareNext()throws Exception{
  if(next>=plan.length()){
   // Leave the actual checked, bound IDs in a known state for the seven
   // production configure-Activity screenshots. Cancel each editor without saving.
   seed("showcase");SharedPreferences.Editor editor=JournalWidgetStoreV2.prefs(this).edit();
   StringBuilder bindings=new StringBuilder();for(String k:kinds){editor.remove("instance:"+ids.get(k));bindings.append(k).append('\t').append(ids.get(k)).append('\n');}
   must(editor.commit(),"could not reset test-only editor defaults");
   write("configure-ids.tsv",bindings.toString());write("rows.json",rows.toString());// This UI barrier observes the measured duration of the final render before success is written.
   ui("finish barrier",()->work(()->{write("ui-budget.json",new JSONObject().put("maxUiMs",maxUiMs).put("steps",uiSteps).put("deadlineMs",4000).toString());write("done.txt","ok\n");}));return;
  }
  if(stopped)throw new IllegalStateException("probe activity stopped");
  JSONObject e=plan.getJSONObject(next++);String mode=e.getString("textScale");
  Configuration conf=new Configuration(getResources().getConfiguration());conf.fontScale=mode.equals("large")?1.3f:mode.equals("maximum")?2f:1f;
  conf.uiMode=(conf.uiMode&~Configuration.UI_MODE_NIGHT_MASK)|(e.getString("theme").equals("dark")?Configuration.UI_MODE_NIGHT_YES:Configuration.UI_MODE_NIGHT_NO);
  Context c=createConfigurationContext(conf);String k=e.getString("kind"),f=e.getString("family");int wid=e.getInt("width"),hei=e.getInt("height"),widget=ids.get(k);
  boolean lock=e.getBoolean("locked");seed(e.getString("case"));
  JournalWidgetStoreV2.prefs(this).edit().putString("instance:"+widget,e.getJSONObject("options").toString()).commit();
  long midnight=suite.getJSONObject("sets").getJSONObject(current).getJSONObject("home").getJSONObject("days").getJSONObject(suite.getString("studyDate")).getLong("startMs");
  long now=midnight+60000L*e.getInt("minute");
  JSONObject projectionOptions=JournalWidgetStoreV2.options(c,widget);boolean strict=lock||projectionOptions.optBoolean("hidePersonal");
  JournalWidgetModelV2 projected=JournalWidgetModelV2.build(JournalWidgetStoreV2.snapshot(c,strict,now),projectionOptions,k,now,strict);
  JSONObject actualMeaning=meaning(projected);
  JSONObject verifiedMeaning=new JSONObject();JSONObject expectedMeaning=e.optJSONObject("expectedMeaning");if(expectedMeaning!=null)for(Iterator<String> it=expectedMeaning.keys();it.hasNext();){String field=it.next();must(expectedMeaning.getString(field).equals(actualMeaning.optString(field)),"model meaning mismatch "+e.getString("id")+" "+field+": "+actualMeaning.optString(field));verifiedMeaning.put(field,actualMeaning.getString(field));}
  String actualDeviceDate=JournalWidgetModelV2.deviceDate(now);must(!e.has("expectedDeviceDate")||actualDeviceDate.equals(e.getString("expectedDeviceDate")),"device date mismatch "+e.getString("id"));
  RemoteViews rv=JournalWidgetRenderV2.render(c,widget,k,wid,hei,lock,now);
  // One UI block per frame; the worker never retains an unbounded bitmap backlog.
  ui("view "+e.getString("id"),()->{View child=rv.apply(c,new FrameLayout(c));
  int w=dp(c,wid),h=dp(c,hei);child.measure(View.MeasureSpec.makeMeasureSpec(w,View.MeasureSpec.EXACTLY),View.MeasureSpec.makeMeasureSpec(h,View.MeasureSpec.EXACTLY));child.layout(0,0,w,h);
  String filename=e.getString("id")+".png";JSONArray labels=new JSONArray();JSONObject counts=new JSONObject();inspect(child,labels,counts);
  must(labels.length()>0,"no readable content: "+filename);
  View rail=child.findViewById(id("v2_rail"));
  if(rail!=null&&rail.getVisibility()==View.VISIBLE){
   ViewGroup numbers=child.findViewById(id("v2_rail_labels"));float density=c.getResources().getDisplayMetrics().density;
   java.util.List<JournalDayRailV2.Part> geometry=JournalDayRailV2.geometry(projected.slots,now,numbers.getWidth()/density);
   must(geometry.size()==numbers.getChildCount(),"rail label count mismatch "+filename);
   for(int i=0;i<geometry.size();i++){JournalDayRailV2.Part part=geometry.get(i);View label=numbers.getChildAt(i);
    must(Math.abs(label.getLeft()-Math.round(part.x*density))<=2&&Math.abs(label.getRight()-Math.round((part.x+part.width+part.gap)*density))<=2,"rail label geometry mismatch "+filename+" part="+i);
    must(label instanceof TextView&&((TextView)label).getText().toString().equals(part.pause()?"":""+part.number),"rail label text mismatch "+filename);
   }
  }
  String joined=labels.toString();
  JSONObject opts=e.getJSONObject("options");
  for(String[] pair:new String[][]{{"illustration","v2_art"},{"bottomStats","v2_stats"}}) {
   View part=child.findViewById(id(pair[1]));if(part!=null&&!opts.getBoolean(pair[0]))must(part.getVisibility()==View.GONE,"hidden block retained footprint: "+pair[1]+" "+filename);
  }
  View tap=child.findViewById(android.R.id.background);must(tap!=null&&tap.hasOnClickListeners(),"primary widget tap not bound "+filename);
  int refreshId=id("v2_refresh");View refresh=child.findViewById(refreshId);
  must(viewCount(child,refreshId)<=1,"duplicated refresh target: "+filename);
  boolean refreshVisible=refresh!=null&&refresh.getVisibility()==View.VISIBLE;
  boolean guaranteedFit=mode.equals("normal")&&((wid>=249&&hei>=250)||(wid>=474&&hei>=142));
  if(!strict&&!projected.refreshDay.isEmpty()&&guaranteedFit)must(refreshVisible,"eligible refresh missing despite room: "+filename);
  if(refresh!=null&&!refreshVisible)must(!refresh.hasOnClickListeners(),"hidden refresh still interactive: "+filename);
  if(refreshVisible){
   must(!strict&&!projected.refreshDay.isEmpty()&&refresh.hasOnClickListeners()&&Math.min(refresh.getWidth(),refresh.getHeight())+1>=dp(c,48),"refresh target undersized, unsupported, or present on protected surface: "+filename);
   must(refresh instanceof ImageView&&((ImageView)refresh).getDrawable()!=null,"refresh is not a native fixed-size vector control: "+filename);
   android.graphics.drawable.Drawable glyph=((ImageView)refresh).getDrawable();
   must(Math.abs(glyph.getIntrinsicWidth()-dp(c,48))<=1&&Math.abs(glyph.getIntrinsicHeight()-dp(c,48))<=1,"refresh vector intrinsic geometry changed: "+filename);
   android.graphics.Rect bounds=new android.graphics.Rect(0,0,refresh.getWidth(),refresh.getHeight());((ViewGroup)child).offsetDescendantRectToMyCoords(refresh,bounds);
   must(bounds.left>=0&&bounds.top>=0&&bounds.right<=child.getWidth()+1&&bounds.bottom<=child.getHeight()+1,"refresh outside widget bounds: "+filename);
   String expected=JournalWidgetRenderV2.refreshFeedback(c,projected.refreshDay,now)[1]+": "+JournalWidgetModelV2.caption(projected.refreshDay);
   must(expected.contentEquals(refresh.getContentDescription()),"wrong refresh spoken action: "+filename);
  }
  if(!opts.getBoolean("rooms")||lock)for(String forbidden:new String[]{"Б-215","А-101","Б-999"})must(!joined.contains(forbidden),"room in concealed content: "+filename);

  if(lock){for(String leak:new String[]{"Технология программирования","Бухгалтерский учёт","Б-215","А-101","Сдать работу","Учебный предмет"})must(!joined.contains(leak),"private lock label "+leak);}
  // Full subject text must not be ellipsized by Android; report fitted fallbacks separately.
  must(counts.optInt("ellipsized")==0&&counts.optInt("incomplete")==0&&counts.optInt("zeroBounds")==0&&counts.optInt("clippedPaint")==0,"clipped native text in "+filename+" "+counts);
  if(k.equals("actions")&&wid>=132&&hei>=180){
   View direct=child.findViewById(id("v2_rows"));
   must(direct instanceof ViewGroup&&direct.getVisibility()==View.VISIBLE,"direct actions missing "+filename);
   ViewGroup cards=(ViewGroup)direct;
   must(cards.getChildCount()==3,"all three direct actions must fit "+filename);
   for(int a=0;a<3;a++){
    View action=cards.getChildAt(a);must(action.hasOnClickListeners()&&action.getHeight()+1>=dp(c,48),"direct action target smaller than 48dp "+filename);
   }
  }
  JSONArray visible=new JSONArray();visibleText(child,visible);
  if(k.equals("grades")&&!projected.number.isEmpty()&&hei<110&&hei>=96&&wid>=180&&mode.equals("normal")){
   TextView reading=child.findViewById(id("v2_title"));
   must(reading!=null&&reading.getText().toString().contains(projected.number)&&reading.getTextSize()+1>=16*c.getResources().getDisplayMetrics().scaledDensity,
       "average must be a legible primary number, not tiny ornament "+filename);
  }
  JSONArray expectedRows=e.optJSONArray("rowsContain");if(expectedRows!=null)for(int x=0;x<expectedRows.length();x++)must(visibleContains(visible,expectedRows.getString(x)),"missing visible row token "+e.getString("id")+" "+expectedRows.getString(x));
  if(Arrays.asList("now","week","schedule").contains(k)&&projected.consistency.equals("Из кэша")){
   must(visibleContains(visible,projected.consistency),"missing visible freshness "+filename+" "+visible);
   if(k.equals("schedule")&&projected.route.startsWith("schedule/")){String date=projected.route.substring(9);must(visibleContains(visible,projected.kicker)||visibleContains(visible,date.substring(8)+"."+date.substring(5,7)),"missing visible schedule date "+filename+" "+visible);}
  }
  JSONObject o=new JSONObject().put("actualMeaning",verifiedMeaning).put("actualDeviceDate",actualDeviceDate).put("actualVisibleText",visible).put("id",e.getString("id")).put("kind",k).put("png",filename).put("width",wid).put("height",hei).put("pixelWidth",w).put("pixelHeight",h)
   .put("renderer","RemoteViews-applied").put("family",f).put("locked",lock).put("nativeText",counts).put("fallback",joined.contains("Открыть подробнее")||joined.contains("Открыть запись"));
  Bitmap bitmap=snapshot(child);work(()->{save(bitmap,filename);rows.put(o);prepareNext();});
 });}
}
