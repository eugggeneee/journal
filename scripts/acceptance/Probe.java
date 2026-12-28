package eugggeneee.journal;
import android.app.Activity;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.Manifest;
import android.content.pm.PackageManager;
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
 private JSONObject syncReceipt;
 private Map<String,String> syncFrame;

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
  write("live-tracking.json",JournalWidgetV2Provider.EXEC.submit(this::verifyLiveTracking).get(35,TimeUnit.SECONDS).toString());
  ui("open host",this::startHost);
 }
 private Map<String,String> trackingFrame(long epoch,long at,long start,long slotEnd,long segmentEnd)throws Exception{
  return trackingFrame(epoch,at,start,slotEnd,segmentEnd,at-19*60_000L);
 }
 private Map<String,String> trackingFrame(long epoch,long at,long start,long slotEnd,long segmentEnd,long verifiedAt)throws Exception{
  String today=JournalWidgetStoreV2.day(at);Map<String,String> frame=new HashMap<>();
  for(String scope:new String[]{"home","lock"}){
   JSONObject slot=new JSONObject().put("number",2).put("startMs",start).put("endMs",slotEnd)
      .put("breakStartMs",segmentEnd).put("breakEndMs",segmentEnd+60_000L);
   if(scope.equals("home"))slot.put("entries",new JSONArray().put(new JSONObject().put("subject","PRIVATE_NATIVE_TRACKING_FIXTURE").put("room","PRIVATE_ROOM")));
   JSONObject facts=new JSONObject().put("status","scheduled").put("timingValid",true)
      .put("verifiedAtMs",verifiedAt).put("startMs",at-3_600_000L).put("endMs",at+3_600_000L)
      .put("slots",new JSONArray().put(slot));
   JSONObject snap=new JSONObject().put("schema",2).put("epoch",epoch).put("scope",scope).put("studyDate",today)
      .put("weekStart",JournalWidgetStoreV2.monday(at)).put("validUntilMs",at+3_600_000L)
      .put("roomsAllowed",false).put("personalAllowed",false).put("days",new JSONObject().put(today,facts));
   frame.put(scope,snap.toString());
  }
  frame.put("config","{}");return frame;
 }
 private Map<String,Object> liveRequest(long epoch,long start,long end,long segment){
  Map<String,Object> request=new HashMap<>();request.put("epoch",epoch);request.put("number",2);
  request.put("startMs",start);request.put("endMs",end);request.put("segmentEndMs",segment);return request;
 }
 /** Real NotificationManager in the disposable AVD, without a launcher or
  * any user records. Capability denial is a separate negative receipt. */
 private JSONObject verifyLiveTracking()throws Exception{
  long epoch=JournalWidgetStoreV2.currentEpoch(this),at=System.currentTimeMillis(),start=at-60_000L,end=at+600_000L,segment=at+180_000L;
  long checkAt=at+60_000L;boolean permission=false,promotionShape=false;
  SharedPreferences bridge=JournalWidgetStoreV2.bridge(this);
  try{
   must(JournalWidgetLiveV2.stop(this),"could not reset only the native tracking test session");
   must(JournalWidgetStoreV2.accept(this,trackingFrame(epoch,at,start,end,segment)),"tracking fixture rejected");
   must(!JournalWidgetLiveV2.active(this),"mere projection started a notification");
   Map<String,Object> request=liveRequest(epoch,start,end,segment);
   must(!JournalWidgetLiveV2.track(this,liveRequest(epoch+1,start,end,segment))&&!JournalWidgetLiveV2.active(this),"wrong group epoch posted tracking");
   must(!JournalWidgetLiveV2.track(this,liveRequest(epoch,start,end,segment+1))&&!JournalWidgetLiveV2.active(this),"wrong queued segment posted tracking");
   JournalWidgetLiveV2.Window w=JournalWidgetLiveV2.currentWindow(JournalWidgetStoreV2.snapshot(this,true,at),at);
   must(w!=null&&w.segmentEnd==segment&&w.checkAt==checkAt,"tracking expiry is not the earlier freshness boundary");
   NotificationManager notifications=getSystemService(NotificationManager.class);
   notifications.createNotificationChannel(new NotificationChannel(JournalWidgetLiveV2.CHANNEL,
       "Отслеживание текущей пары",NotificationManager.IMPORTANCE_LOW));
   NotificationChannel channel=notifications.getNotificationChannel(JournalWidgetLiveV2.CHANNEL);
   String[] requested=getPackageManager().getPackageInfo(getPackageName(),PackageManager.GET_PERMISSIONS).requestedPermissions;
   boolean manifestPromotion=requested!=null&&Arrays.asList(requested).contains("android.permission.POST_PROMOTED_NOTIFICATIONS");
   boolean ordinaryPermission=checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)==PackageManager.PERMISSION_GRANTED;
   boolean ordinaryEnabled=notifications.areNotificationsEnabled();
   boolean systemPermission=notifications.canPostPromotedNotifications();
   int channelImportance=channel==null?NotificationManager.IMPORTANCE_NONE:channel.getImportance();
   must(manifestPromotion&&ordinaryPermission&&ordinaryEnabled&&channelImportance>NotificationManager.IMPORTANCE_MIN,
       "disposable AVD tracking has missing manifest permission, ordinary notification permission or disabled channel");
   Notification shape=JournalWidgetLiveV2.notification(this,w,"structure-only",at);
   promotionShape=shape.hasPromotableCharacteristics();permission=JournalWidgetLiveV2.permissions(this);
   // Modern Android's published eligibility rules apply even when this image
   // has the older colorized-or-CallStyle policy. The production request must
   // satisfy them independently; permission denial cannot waive a bad shape.
   String template=shape.extras.getString(Notification.EXTRA_TEMPLATE,"");
   boolean modernFields=(shape.flags&Notification.FLAG_ONGOING_EVENT)!=0&&
       (shape.flags&Notification.FLAG_GROUP_SUMMARY)==0&&shape.getSmallIcon()!=null&&
       shape.extras.getBoolean("android.requestPromotedOngoing")&&!shape.extras.getBoolean(Notification.EXTRA_COLORIZED)&&
       template.isEmpty()&&shape.contentView==null&&shape.bigContentView==null&&shape.headsUpContentView==null;
   must(modernFields&&permission==systemPermission&&promotionShape==JournalWidgetLiveV2.promotable(shape),
       "production notification is not a valid modern promoted request or reported inconsistent capability");
   // Positive control solely for the legacy framework implementation: use a
   // separate builder and inspect the framework predicate. NEVER notify this
   // colorized control or use it to bypass the real production admission gate.
   Notification legacyControl=Notification.Builder.recoverBuilder(this,
       JournalWidgetLiveV2.notification(this,w,"legacy-shape-control-not-posted",at)).setColorized(true).build();
   boolean legacyShape=legacyControl.hasPromotableCharacteristics();
   must(legacyControl.extras.getBoolean(Notification.EXTRA_COLORIZED)&&!shape.extras.getBoolean(Notification.EXTRA_COLORIZED)&&
       !JournalWidgetLiveV2.active(this),"legacy predicate control mutated or posted the production request");
   // Fail closed on unexplained structural rejection. Early Android 16 uses
   // the colorized-or-call predicate; modern images use the inverse rule.
   must(promotionShape||legacyShape,"framework rejected modern shape without confirming the legacy policy");
   String eligibilityReason=!promotionShape?"legacyFrameworkPolicy":(!permission?"promotionDeniedBySystem":"modernEligible");
   must(shape.when==segment&&shape.getTimeoutAfter()==checkAt-at&&shape.actions!=null&&shape.actions.length==1&&
        "Идёт 2-я пара".contentEquals(shape.extras.getCharSequence(Notification.EXTRA_TITLE))&&
        ("До звонка в "+JournalWidgetModelV2.time(segment)).contentEquals(shape.extras.getCharSequence(Notification.EXTRA_TEXT))&&
        !shape.extras.toString().contains("PRIVATE_NATIVE_TRACKING_FIXTURE")&&!shape.extras.toString().contains("PRIVATE_ROOM"),
        "native timer does not count to exact nearest bell or is not anonymous");
   JSONObject proof=new JSONObject().put("clockMs",at).put("segmentEndMs",segment).put("checkAtMs",checkAt)
       .put("eligibleShape",promotionShape).put("promotionPermission",permission).put("noAmbientStart",true)
       .put("wrongEpochRejected",true).put("wrongSegmentRejected",true).put("anonymousTimer",true)
       .put("sdkInt",Build.VERSION.SDK_INT).put("buildId",Build.ID).put("modernFieldsValid",modernFields)
       .put("manifestPromotionDeclared",manifestPromotion).put("ordinaryPermissionGranted",ordinaryPermission)
       .put("ordinaryNotificationsEnabled",ordinaryEnabled).put("channelImportance",channelImportance)
       .put("promotionAllowedByManager",systemPermission).put("legacyColorizedControlAccepted",legacyShape)
       .put("legacyControlUnposted",true).put("eligibilityReason",eligibilityReason);
   if(!permission||!promotionShape){
    must(!JournalWidgetLiveV2.track(this,request)&&!JournalWidgetLiveV2.active(this),"unsupported platform falsely started tracking");
    return proof.put("result","platformUnavailable").put("posted",false).put("promoted",false);
   }
   must(JournalWidgetLiveV2.track(this,request),"eligible native tracking request was not posted");
   android.service.notification.StatusBarNotification shown=JournalWidgetLiveV2.posted(this);
   must(shown!=null,"native notification not observed");
   Notification notification=shown.getNotification();android.os.Bundle extras=notification.extras;
   boolean promoted=(notification.flags&Notification.FLAG_PROMOTED_ONGOING)!=0;
   must(notification.when==segment&&(notification.flags&Notification.FLAG_ONGOING_EVENT)!=0&&
        notification.visibility==Notification.VISIBILITY_PUBLIC&&extras.getBoolean("android.showChronometer")&&extras.getBoolean("android.chronometerCountDown")&&
        "Идёт 2-я пара".contentEquals(extras.getCharSequence(Notification.EXTRA_TITLE))&&
        ("До звонка в "+JournalWidgetModelV2.time(segment)).contentEquals(extras.getCharSequence(Notification.EXTRA_TEXT))&&
        !extras.toString().contains("PRIVATE_NATIVE_TRACKING_FIXTURE")&&!extras.toString().contains("PRIVATE_ROOM"),"actual notification differs from protected timer");
   String first=JournalWidgetStoreV2.prefs(this).getString(JournalWidgetLiveV2.SAVED_TOKEN,"");
   must(extras.getLong(JournalWidgetLiveV2.DEADLINE,-1)==checkAt&&notification.getTimeoutAfter()>0&&notification.getTimeoutAfter()<=checkAt-at,
       "system timeout must not remain alive after last confirmed schedule expires");
   must(!first.isEmpty()&&first.equals(extras.getString(JournalWidgetLiveV2.TOKEN))&&JournalWidgetLiveV2.nextBoundary(this,at)==checkAt,"active acknowledgment or alarm boundary absent");
   // Refresh the same protected pair before its old expiry. The actual
   // notification must retain the token and bell, extending only OS timeout.
   must(JournalWidgetStoreV2.accept(this,trackingFrame(epoch,at,start,end,segment,at))&&JournalWidgetLiveV2.reconcile(this),
       "matching fresh frame did not extend its existing active session");
   android.service.notification.StatusBarNotification renewed=JournalWidgetLiveV2.posted(this);
   must(renewed!=null&&first.equals(renewed.getNotification().extras.getString(JournalWidgetLiveV2.TOKEN))&&
        renewed.getNotification().extras.getLong(JournalWidgetLiveV2.DEADLINE,-1)==segment&&
        renewed.getNotification().when==segment&&renewed.getNotification().getTimeoutAfter()>0&&
        renewed.getNotification().getTimeoutAfter()<=segment-at&&JournalWidgetLiveV2.nextBoundary(this,at)==segment,
        "actual active timer extension changed bell/token or failed to update system expiry");
   must(JournalWidgetLiveV2.stop(this)&&!JournalWidgetLiveV2.active(this)&&JournalWidgetLiveV2.nextBoundary(this,at)==Long.MAX_VALUE,"explicit stop didn't clear current tracking");
   must(JournalWidgetLiveV2.track(this,request),"second explicit tracking start failed");
   String second=JournalWidgetStoreV2.prefs(this).getString(JournalWidgetLiveV2.SAVED_TOKEN,"");
   must(!first.equals(second)&&!JournalWidgetLiveV2.stopIfToken(this,first)&&JournalWidgetLiveV2.active(this),"old queued dismissal canceled new notification");
   must(JournalWidgetStoreV2.accept(this,trackingFrame(epoch,at,start,end+60_000L,segment))&&
        JournalWidgetLiveV2.reconcile(this)&&!JournalWidgetLiveV2.active(this),"revised full bell retained prior tracking");
   must(JournalWidgetLiveV2.track(this,liveRequest(epoch,start,end+60_000L,segment)),"explicit start after schedule correction failed");
   must(bridge.edit().putLong(JournalWidgetStoreV2.EPOCH,epoch+1).commit()&&
        JournalWidgetStoreV2.accept(this,trackingFrame(epoch+1,at,start,end+60_000L,segment))&&
        JournalWidgetLiveV2.reconcile(this)&&!JournalWidgetLiveV2.active(this),"same timetable of different group retained prior opt-in");
   return proof.put("result","posted").put("posted",true).put("promoted",promoted)
       .put("stopped",true).put("freshExtension",true).put("oldStopRejected",true).put("bellRevoked",true).put("epochRevoked",true);
  }finally{
   must(JournalWidgetLiveV2.stop(this),"could not remove synthetic test tracking notification");
   must(bridge.edit().putLong(JournalWidgetStoreV2.EPOCH,epoch).commit(),"could not restore fixture epoch");
   must(JournalWidgetStoreV2.accept(this,fixtureFrame("original")),"could not restore original native matrix fixture");
  }
 }
 private void verifyRefreshFeedback()throws Exception{
  String day=suite.getString("studyDate");long now=100000L;SharedPreferences p=getSharedPreferences("journal.widgets.v2.refresh",0);String previous=p.getString(day,null);
  try{for(String[] test:new String[][]{{"loading","49999","loading","Проверяем расписание"},{"loading","50000","ready","Обновить расписание"},{"updated","6999","success","Расписание обновлено"},{"unchanged","6999","success","Расписание не изменилось"},{"error","6999","error","Не удалось обновить расписание"},{"unavailable","6999","error","Не удалось обновить расписание"},{"updated","7000","ready","Обновить расписание"},{"loading","-1","ready","Обновить расписание"}}){
   must(p.edit().putString(day,new JSONObject().put("status",test[0]).put("at",now-Long.parseLong(test[1])).put("epoch",JournalWidgetStoreV2.currentEpoch(this)).toString()).commit(),"could not seed refresh feedback test");
   String[] actual=JournalWidgetRenderV2.refreshFeedback(this,day,now);must(actual[0].equals(test[2])&&actual[1].equals(test[3]),"wrong refresh feedback state: "+Arrays.toString(test));
  }
  long epoch=JournalWidgetStoreV2.currentEpoch(this);
  for(String state:new String[]{"loading","updated","unchanged","unavailable","error"}){
   JSONObject stale=new JSONObject().put("status",state).put("at",now-1).put("epoch",epoch-1);
   must(p.edit().putString(day,stale.toString()).commit(),"could not seed old-epoch state");
   must(JournalWidgetRenderV2.refreshFeedback(this,day,now)[0].equals("ready"),"old epoch displayed "+state);
  }
  JSONObject legacy=new JSONObject().put("status","loading").put("at",now-1);
  must(p.edit().putString(day,legacy.toString()).commit(),"could not seed legacy state");
  must(JournalWidgetRenderV2.refreshFeedback(this,day,now)[0].equals("ready"),"legacy unscoped refresh displayed");
  }finally{SharedPreferences.Editor editor=p.edit();if(previous==null)editor.remove(day);else editor.putString(day,previous);must(editor.commit(),"could not restore refresh test fixture");}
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
  JSONObject a=new JSONObject().put("rooms",false).put("hidePersonal",true).put("color","rose").put("motif","02");
  JournalWidgetStoreV2.prefs(this).edit().putString("instance:"+ids.get("now"),a.toString()).commit();
  must(!JournalWidgetStoreV2.options(this,ids.get("now")).getBoolean("rooms")&&JournalWidgetStoreV2.options(this,second).getBoolean("rooms"),"instance options leaked to new copy");
  verifySyncAck();
 }
 /** Every new projection traverses the actual serial native bridge used by
  * Flutter. A single controlled failed host must not skip the other IDs or
  * acknowledge success. Subsequent normal publication must repair it. */
 private void verifySyncAck()throws Exception{
  Map<String,String> original=fixtureFrame("original");
  JSONObject updated=new JSONObject(original.get("home"));
  updated.getJSONObject("personal").getJSONObject("grades").put("average",9.25);
  syncFrame=new HashMap<>(original);syncFrame.put("home",updated.toString());
  int denied=ids.get("grades");
  syncReceipt=JournalWidgetV2Provider.EXEC.submit(()->{
   Set<Integer> registered=new TreeSet<>();
   for(String kind:kinds)for(int id:manager.getAppWidgetIds(JournalWidgetStoreV2.component(this,kind)))registered.add(id);
   must(registered.containsAll(ids.values())&&registered.contains(second),"not all seven kinds and two instances registered");
   must(JournalWidgetV2Provider.publish(this,original),"initial real native publish failed");
   int first=ids.get("now");
   JSONObject firstOptions=JournalWidgetStoreV2.options(this,first);
   must(firstOptions.optString("motif").equals("02")&&JournalWidgetStoreV2.options(this,second).optString("motif").equals("01"),"native motif leaked to second bound instance");
   JSONObject changed=new JSONObject(firstOptions.toString()).put("motif","03");
   must(JournalWidgetV2Provider.saveConfiguration(this,first,"now",changed,System.currentTimeMillis()),"native motif editor save rejected");
   must(JournalWidgetStoreV2.options(this,first).optString("motif").equals("03")&&JournalWidgetStoreV2.options(this,second).optString("motif").equals("01"),"native motif save mutated another instance");
   must(JournalWidgetV2Provider.saveConfiguration(this,first,"now",firstOptions,System.currentTimeMillis()),"restore original native instance motif rejected");

   Set<Integer> attempted=new TreeSet<>();
   boolean failed=JournalWidgetV2Provider.publish(this,syncFrame,false,(c,id,kind,at)->{
    attempted.add(id);
    return id!=denied&&JournalWidgetV2Provider.renderOne(c,id,kind,at);
   });
   must(!failed&&registered.equals(attempted),"failed host falsely acknowledged or other IDs skipped");
   must(updated.toString().equals(JournalWidgetStoreV2.prefs(this).getString("snapshot","")),"failed dispatch lost committed data");
   must(JournalWidgetV2Provider.publish(this,syncFrame),"normal native retry did not dispatch to every host");
   Map<String,String> expired=new HashMap<>(syncFrame);
   long deadline=System.currentTimeMillis()-1;
   for(String key:new String[]{"home","lock"}){
    JSONObject q=new JSONObject(expired.get(key));q.put("validUntilMs",deadline);
    expired.put(key,q.toString());
   }
   must(!JournalWidgetV2Provider.publish(this,expired)&&updated.toString().equals(JournalWidgetStoreV2.prefs(this).getString("snapshot","")),"expired native frame falsely acknowledged");
   must(!JournalWidgetStoreV2.options(this,ids.get("now")).getBoolean("rooms")&&JournalWidgetStoreV2.options(this,second).getBoolean("rooms"),"sync changed per-instance choices");
   must(JournalWidgetStoreV2.options(this,first).optString("motif").equals("02")&&JournalWidgetStoreV2.options(this,second).optString("motif").equals("01"),"sync mutated per-instance motif");
   return new JSONObject().put("registered",new JSONArray(registered)).put("attempted",new JSONArray(attempted))
      .put("rejectedHost",denied).put("initialAck",true).put("failedAck",false)
      .put("durableAfterFailure",true).put("retryAck",true).put("expiredAck",false).put("isolatedInstances",true).put("isolatedMotifs",true);
  }).get(60,TimeUnit.SECONDS);
  current=null;
  ui("attach synchronized grade host",this::attachSyncHost);
 }
 private void attachSyncHost()throws Exception{
  int id=ids.get("grades");
  AppWidgetHostView v=host.createView(this,id,manager.getAppWidgetInfo(id));
  root.addView(v,new FrameLayout.LayoutParams(dp(this,338),dp(this,158)));
  Bundle options=new Bundle();options.putInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY,AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN);
  v.updateAppWidgetSize(options,338,158,338,158);
  work(()->{
   RemoteViews direct=JournalWidgetRenderV2.render(this,id,"grades",338,158,false,System.currentTimeMillis());
   ui("sample synchronized grade labels",()->{
    String expected=visibleLabels(direct.apply(this,new FrameLayout(this)));
    must(expected.contains("9,25"),"synchronization fixture did not produce the new average");
    awaitSyncHost(v,0);
   });
  });
 }
 private void awaitSyncHost(AppWidgetHostView v,int attempt){
  handler.postDelayed(()->ui("synchronized grade host",()->{
   View actual=v.getChildCount()==1?v.getChildAt(0):null;
   if(actual==null||actual.getWidth()<=0||actual.getHeight()<=0||!visibleLabels(actual).contains("9,25")){
    // Host insets/responsive dimensions can legitimately choose a different
    // layout. This is a delivery assertion on the distinct new numeric fact;
    // the existing pair of bound-host proofs checks full label/pixel parity.
    must(attempt<53,"Binder did not deliver the retried native grades projection");
    // Match the existing bound-host proof's retry cadence, but only through
    // the production wrapper. Never inject a hand-authored RemoteViews.
    if(attempt==12||attempt==28){
     work(()->{
      must(JournalWidgetV2Provider.EXEC.submit(()->JournalWidgetV2Provider.publish(this,syncFrame)).get(30,TimeUnit.SECONDS),"native sync retry rejected");
      ui("wait after sync retry",()->awaitSyncHost(v,attempt+1));
     });return;
    }
    awaitSyncHost(v,attempt+1);return;
   }
   Bitmap painted=snapshot(actual);
   syncReceipt.put("matchedVisibleAverage",true).put("shownAverage","9,25")
      .put("width",painted.getWidth()).put("height",painted.getHeight());
   root.removeView(v);
   work(()->{
    save(painted,"native-sync-grade.png");write("native-sync.json",syncReceipt.toString());seed("original");
    ui("draft views",()->{String proof=JournalWidgetDraftProbe.run(this,second,1798013200000L);
     work(()->{write("draft-preview.txt",proof);ui("attach bound host",this::attachHost);});});
   });
  }),100L);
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
  if(index==count){write("action-resize.txt",count+" actual compact action resize checks\n");checkTimerTypographyBounds(0);return;}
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
 // The ordinary image matrix primarily sees minute readings. Independently
 // apply real RemoteViews at 1:40 and 10:00 on every declared family and the
 // launcher min-resize geometry. Supplemental checks do not inflate PNG counts.
 private static final int[][] TIMER_SIZES={{180,96},{180,180},{360,96},{360,180},
     {360,380},{360,560},{720,340},{180,96},{108,44}};
 private static final int[] TIMER_MINUTES={120,620}; // lateClass first bell 12:00
 private static final String[] TIMER_READING={"10:00","1:40"};
 private void checkTimerTypographyBounds(int index)throws Exception{
  int sizes=TIMER_SIZES.length,scales=ACTION_SCALES.length,count=sizes*scales*TIMER_MINUTES.length;
  if(index==count){write("timer-typography.txt",count+" actual native timer typography checks\n");prepareNext();return;}
  seed("lateClass");
  int family=index%sizes,scaleIndex=(index/sizes)%scales,clock=index/(sizes*scales);
  int[] size=TIMER_SIZES[family];float scale=ACTION_SCALES[scaleIndex];boolean lock=family==7,minResize=family==8;
  Configuration cfg=new Configuration(getResources().getConfiguration());cfg.fontScale=scale;Context c=createConfigurationContext(cfg);
  int widget=ids.get("now");
  JSONObject options=new JSONObject().put("color",clock==0?"dark":"light");
  must(JournalWidgetStoreV2.prefs(this).edit().putString("instance:"+widget,options.toString()).commit(),"timer options");
  long midnight=suite.getJSONObject("sets").getJSONObject("lateClass").getJSONObject("home")
      .getJSONObject("days").getJSONObject(suite.getString("studyDate")).getLong("startMs");
  long now=midnight+60000L*TIMER_MINUTES[clock];
  RemoteViews rv=JournalWidgetRenderV2.render(c,widget,"now",size[0],size[1],lock,now);
  String label=TIMER_READING[clock]+" "+size[0]+"×"+size[1]+" @"+scale+(lock?" keyguard":"");
  ui("timer typography "+label,()->{
   View child=rv.apply(c,new FrameLayout(c));int w=dp(c,size[0]),h=dp(c,size[1]);
   child.measure(View.MeasureSpec.makeMeasureSpec(w,View.MeasureSpec.EXACTLY),View.MeasureSpec.makeMeasureSpec(h,View.MeasureSpec.EXACTLY));child.layout(0,0,w,h);
   JSONArray labels=new JSONArray();JSONObject counts=new JSONObject();inspect(child,labels,counts);
   must(counts.optInt("ellipsized")==0&&counts.optInt("incomplete")==0&&counts.optInt("zeroBounds")==0&&counts.optInt("clippedPaint")==0,"hour reading clips "+label+" "+counts);
   Typeface brand=c.getResources().getFont(R.font.journal_timer);
   must(nativeTypography(child,id("v2_countdown"),brand,label)>0,"no native hours typography "+label);
   TextView digits=child.findViewById(id("v2_countdown")),unit=child.findViewById(id("v2_unit"));
   must(digits!=null&&digits.getVisibility()==View.VISIBLE&&digits.getText().toString().equals(TIMER_READING[clock]),
       "hour reading lost native brand digits "+label+" "+labels);
   if(!minResize||unit!=null&&unit.getVisibility()==View.VISIBLE)
       must(unit!=null&&unit.getText().toString().equals("ч:мин"),"hour unit missing "+label);
   if(minResize)must(String.valueOf(child.getContentDescription()).contains(TIMER_READING[clock]+" ч:мин"),
       "min-resize lost spoken hour reading "+label);
   JSONArray visible=new JSONArray();visibleText(child,visible);
   JournalWidgetModelV2 projected=JournalWidgetModelV2.build(JournalWidgetStoreV2.snapshot(c,lock,now),
       JournalWidgetStoreV2.options(c,widget),"now",now,lock);
   must(projected.number.equals(TIMER_READING[clock])&&projected.timed,"incorrect genuine hour fixture "+label);
   if(!minResize&&!projected.consistency.isEmpty())must(visibleContains(visible,projected.consistency),"hour cache marker missing "+label);
   if(lock)must(!labels.toString().contains("Информатика"),"hour keyguard disclosed subject "+label);
   work(()->checkTimerTypographyBounds(index+1));
  });
 }
 private Map<String,String> fixtureFrame(String name)throws Exception{
  JSONObject pair=suite.getJSONObject("sets").getJSONObject(name);
  long wall=System.currentTimeMillis();
  // Historical screenshot facts still render at their pinned fixture clock.
  // Only extend the debug delivery envelope if that date's real-world expiry
  // has passed; never bypass the production native expiry admission guard.
  long expiry=Math.max(pair.getJSONObject("home").getLong("validUntilMs"),wall+86_400_000L);
  Map<String,String> frame=new HashMap<>();
  for(String key:new String[]{"home","lock"}){
   JSONObject value=new JSONObject(pair.getJSONObject(key).toString());value.put("validUntilMs",expiry);
   frame.put(key,value.toString());
  }
  frame.put("config","{}");return frame;
 }
 private void seed(String name)throws Exception{
  if(name.equals(current))return;
  must(JournalWidgetStoreV2.accept(this,fixtureFrame(name)),"production rejected fixture "+name);current=name;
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
 private static String viewName(View v){
  try{return v.getResources().getResourceEntryName(v.getId());}catch(RuntimeException ignored){return String.valueOf(v.getId());}
 }
 private static String clippedTextBounds(TextView t,Layout l){
  // Same real geometry gate as before. Report the exact role and local /
  // ancestor paint bounds on failure, without logging any text/record data.
  String base="id="+viewName(t)+" textPx="+t.getTextSize()+" view="+t.getWidth()+"x"+t.getHeight();
  if(l==null||l.getLineCount()==0)return base+" missing layout";
  int available=t.getHeight()-t.getCompoundPaddingTop()-t.getCompoundPaddingBottom();
  if(l.getHeight()>available+1)return base+" layout="+l.getWidth()+"x"+l.getHeight()+" availableHeight="+available;
  int room=available-l.getHeight(),gravity=t.getGravity()&Gravity.VERTICAL_GRAVITY_MASK;
  float dy=t.getCompoundPaddingTop()+((gravity==Gravity.CENTER_VERTICAL)?Math.max(0,room)/2f:gravity==Gravity.BOTTOM?Math.max(0,room):0);
  float x1=Float.POSITIVE_INFINITY,x2=Float.NEGATIVE_INFINITY,y1=dy+l.getLineTop(0),y2=dy+l.getLineBottom(l.getLineCount()-1);
  for(int line=0;line<l.getLineCount();line++){x1=Math.min(x1,t.getCompoundPaddingLeft()+l.getLineLeft(line));x2=Math.max(x2,t.getCompoundPaddingLeft()+l.getLineRight(line));}
  if(x1< -1||x2>t.getWidth()+1||y1< -1||y2>t.getHeight()+1)return base+" localBounds=["+x1+","+y1+","+x2+","+y2+"]";
  View child=t;while(child.getParent() instanceof ViewGroup){
   ViewGroup parent=(ViewGroup)child.getParent();float x=child.getLeft()-parent.getScrollX(),y=child.getTop()-parent.getScrollY();
   x1+=x;x2+=x;y1+=y;y2+=y;
   if(parent.getClipChildren()&&(x1< -1||x2>parent.getWidth()+1||y1< -1||y2>parent.getHeight()+1))
    return base+" clippedBy="+viewName(parent)+" ancestor="+parent.getWidth()+"x"+parent.getHeight()+" projectedBounds=["+x1+","+y1+","+x2+","+y2+"]";
   child=parent;
  }return null;
 }
 /** Validate real inflated TextView font metrics (not the generated XML string).
  * The display face contains digits/colon only; all other roles are Android
  * system sans-serif (normal or bold). Check the complete native subtree.
  */
 private static boolean sameFace(TextView view,Typeface expected,String sample){
  Paint actual=new Paint(view.getPaint()),reference=new Paint(actual);reference.setTypeface(expected);
  Paint.FontMetrics a=actual.getFontMetrics(),b=reference.getFontMetrics();
  return Math.abs(actual.measureText(sample)-reference.measureText(sample))<.05f
      &&Math.abs(a.ascent-b.ascent)<.05f&&Math.abs(a.descent-b.descent)<.05f;
 }
 private static int nativeTypography(View host,int countdownId,Typeface brand,String filename){
  if(host.getVisibility()!=View.VISIBLE)return 0;int checked=0;
  if(host instanceof TextView){
   TextView t=(TextView)host;if(t.getText().length()>0){
    boolean countdown=t.getId()==countdownId;
    Typeface system=Typeface.create("sans-serif",t.getTypeface()==null?Typeface.NORMAL:t.getTypeface().getStyle());
    must(sameFace(t,countdown?brand:system,countdown?"0123456789:":"Учебная пара 9,25"),
        "incorrect native typeface "+filename+" id="+t.getId());
    checked++;
   }
  }
  if(host instanceof ViewGroup){ViewGroup g=(ViewGroup)host;for(int j=0;j<g.getChildCount();j++)checked+=nativeTypography(g.getChildAt(j),countdownId,brand,filename);}
  return checked;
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
     String clipping=clippedTextBounds(t,l);
     if(clipping!=null){
      measured.put("clippedPaint",measured.optInt("clippedPaint")+1);
      JSONArray details=measured.optJSONArray("clippedPaintDetails");
      if(details==null){details=new JSONArray();measured.put("clippedPaintDetails",details);}
      details.put(clipping);
     }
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
  boolean railVisible=rail!=null&&rail.getVisibility()==View.VISIBLE&&rail.getWidth()>0&&rail.getHeight()>0;
  if(e.has("expectedRail"))must(railVisible==e.getBoolean("expectedRail"),"wrong actual rail placement "+filename);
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
  JSONObject opts=projectionOptions;
  String actualMotif="";
  if(e.has("expectedMotif")){
   View art=child.findViewById(id("v2_art"));boolean painted=art!=null&&art.getVisibility()==View.VISIBLE;
   if(painted)must(art instanceof ImageView&&((ImageView)art).getDrawable()!=null&&art.getWidth()>0&&art.getHeight()>0,"missing native motif art vector "+filename);
   actualMotif=painted?opts.getString("motif"):"solid";
   must(actualMotif.equals(e.getString("expectedMotif")),"wrong actual motif paint "+filename);
  }
  int actualLessonRows=0;
  if(e.has("expectedLessonRows")||e.has("expectedMaxLessonRows")){
   View list=child.findViewById(id("v2_rows"));
   Set<String> seen=new HashSet<>();Set<String> valid=new HashSet<>();
   for(JournalWidgetModelV2.Row modelRow:projected.rows)valid.add(modelRow.text);
   if(list instanceof ViewGroup&&list.getVisibility()==View.VISIBLE){
    ViewGroup group=(ViewGroup)list;
    for(int i=0;i<group.getChildCount();i++){
     View rendered=group.getChildAt(i);
     if(rendered.getVisibility()!=View.VISIBLE)continue;
     View title=rendered.findViewById(id("v2_row_title"));
     must(title instanceof TextView&&title.getVisibility()==View.VISIBLE&&title.getWidth()>0&&title.getHeight()>0,"missing genuine rendered lesson text "+filename);
     String value=((TextView)title).getText().toString();
     must(valid.contains(value)&&seen.add(value),"fabricated or duplicate rendered lesson "+filename+" "+value);
     actualLessonRows++;
    }
   }
   if(e.has("expectedLessonRows"))must(actualLessonRows==e.getInt("expectedLessonRows"),"wrong count of actual schedule rows "+filename+": "+actualLessonRows);
   else must(actualLessonRows>=e.getInt("expectedMinLessonRows")&&actualLessonRows<=e.getInt("expectedMaxLessonRows"),"actual upcoming rows outside permitted range "+filename+": "+actualLessonRows);
  }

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
  // Primary preview pairs must select different actual surfaces, not just
  // carry different host-theme names while both use the same dark setting.
  if(e.getString("id").equals(k+"-"+f+"-"+e.getString("theme"))){
   String tone=e.getString("theme");must(projectionOptions.getString("color").equals(tone),"preview selected wrong palette "+filename);
   android.graphics.drawable.Drawable background=child.getBackground();
   must(background instanceof android.graphics.drawable.GradientDrawable,"preview surface is not generated native shape "+filename);
   android.content.res.ColorStateList fill=((android.graphics.drawable.GradientDrawable)background).getColor();
   int expectedColor=tone.equals("light")?0xffe4e6ff:0xff3a4279;
   must(fill!=null&&fill.getDefaultColor()==expectedColor,"actual preview palette mismatch "+filename);
  }
  // Every declared family, theme and text-scale matrix applies real
  // production RemoteViews. A countdown must remain native brand digits with
  // a separate system-font unit, not a generic bold sentence or bitmap.
  Typeface brand=c.getResources().getFont(R.font.journal_timer);
  int fontChecks=nativeTypography(child,id("v2_countdown"),brand,filename);
  must(fontChecks>0,"empty native typography "+filename);
  if(projected.timed&&wid>=180&&hei>=96){
   TextView digits=child.findViewById(id("v2_countdown")),unit=child.findViewById(id("v2_unit"));
   must(digits!=null&&digits.getVisibility()==View.VISIBLE&&digits.getText().toString().equals(projected.number),
        "countdown lost exact brand reading "+filename+" "+visible);
   must(unit!=null&&unit.getVisibility()==View.VISIBLE&&unit.getText().toString().equals(projected.unit),
        "countdown lost exact unit "+filename+" "+visible);
   must(digits.getPaint().getTypeface()!=null&&sameFace(digits,brand,"0123456789:"),
        "countdown did not use bundled brand typeface "+filename);
  }
  JSONArray expectedRows=e.optJSONArray("rowsContain");if(expectedRows!=null)for(int x=0;x<expectedRows.length();x++)must(visibleContains(visible,expectedRows.getString(x)),"missing visible row token "+e.getString("id")+" "+expectedRows.getString(x));
  if(Arrays.asList("now","week","schedule").contains(k)&&projected.consistency.equals("Из кэша")){
   must(visibleContains(visible,projected.consistency),"missing visible freshness "+filename+" "+visible);
   if(k.equals("schedule")&&projected.route.startsWith("schedule/")){String date=projected.route.substring(9);must(visibleContains(visible,projected.kicker)||visibleContains(visible,date.substring(8)+"."+date.substring(5,7)),"missing visible schedule date "+filename+" "+visible);}
  }
  JSONObject o=new JSONObject().put("actualMeaning",verifiedMeaning).put("actualDeviceDate",actualDeviceDate).put("actualVisibleText",visible).put("id",e.getString("id")).put("kind",k).put("png",filename).put("width",wid).put("height",hei).put("pixelWidth",w).put("pixelHeight",h)
   .put("renderer","RemoteViews-applied").put("family",f).put("locked",lock).put("nativeText",counts).put("nativeTypography",new JSONObject().put("checked",fontChecks).put("countdown",projected.timed)).put("fallback",joined.contains("Открыть подробнее")||joined.contains("Открыть запись"));
  if(e.has("expectedReading")){
   View digits=child.findViewById(id("v2_countdown")),unitView=child.findViewById(id("v2_unit"));
   must(projected.timed&&digits instanceof TextView&&digits.getVisibility()==View.VISIBLE&&digits.getWidth()>0&&digits.getHeight()>0
       &&unitView instanceof TextView&&unitView.getVisibility()==View.VISIBLE&&unitView.getWidth()>0&&unitView.getHeight()>0,
       "hour matrix lost actual native digits or separate unit "+filename);
   String reading=((TextView)digits).getText().toString(),spoken=((TextView)unitView).getText().toString();
   must(reading.equals(e.getString("expectedReading"))&&spoken.equals(e.getString("expectedUnit"))&&reading.equals(projected.number),
        "wrong actual brand hour reading "+filename+" "+reading+" "+spoken);
   o.put("actualReading",reading).put("actualUnit",spoken);
  }
  if(e.has("expectedMotif"))o.put("actualMotif",actualMotif);
  if(e.has("expectedRail"))o.put("actualRail",railVisible);
  if(e.has("expectedLessonRows")||e.has("expectedMaxLessonRows"))o.put("actualLessonRows",actualLessonRows);
  Bitmap bitmap=snapshot(child);work(()->{save(bitmap,filename);rows.put(o);prepareNext();});
 });}
}
