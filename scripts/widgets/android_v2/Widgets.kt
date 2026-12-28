package eugggeneee.journal

import android.app.AlarmManager
import android.app.Application
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.Configuration
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.work.WorkManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class JournalApplication : Application() {
    private lateinit var listener: SharedPreferences.OnSharedPreferenceChangeListener
    private var widgetConfiguration: Configuration? = null
    private var materialPalette: IntArray? = null
    override fun onCreate() {
        super.onCreate()
        widgetConfiguration=Configuration(resources.configuration)
        materialPalette=runCatching { JournalWidgetRenderV2.palette(this,"materialYou") }.getOrNull()
        val p=JournalWidgetStoreV2.bridge(this)
        listener=SharedPreferences.OnSharedPreferenceChangeListener { prefs, key ->
            when {
                key == JournalWidgetStoreV2.BG -> JournalWidgetV2Provider.EXEC.execute {
                    val raw=prefs.getString(key,null)
                    if(raw!=null && JournalWidgetStoreV2.acceptBackground(this,raw)) JournalWidgetV2Provider.all(this)
                }
                key in setOf(JournalWidgetStoreV2.EPOCH,"flutter.widgetV2Rooms","flutter.widgetV2Personal") -> {
                    JournalWidgetStoreV2.purgeStale(this)
                    JournalWidgetV2Provider.EXEC.execute { JournalWidgetV2Provider.all(this) }
                }
                key?.startsWith(WidgetRefreshV2.RESULT_PREFIX)==true -> prefs.getString(key,null)?.let {
                    WidgetRefreshV2.result(this,key.removePrefix(WidgetRefreshV2.RESULT_PREFIX),it)
                }
                key=="flutter.backgroundWidgets" || key?.startsWith("flutter.widgetRefreshResult:")==true ->
                    if(prefs.contains(key)) prefs.edit().remove(key).apply()
            }
        }
        p.registerOnSharedPreferenceChangeListener(listener)
        JournalWidgetV2Provider.EXEC.execute {
            retireWidgetCaches()
            JournalWidgetStoreV2.purgeStale(this)
            p.getString(JournalWidgetStoreV2.BG,null)?.let { JournalWidgetStoreV2.restoreBackground(this,it) }
            JournalWidgetV2Provider.all(this)
        }
    }

    // Existing RemoteViews have concrete native text sizes/ink and rail
    // art. Rebuild them when the system's relevant display roles change.
    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val old=widgetConfiguration
        val oldPalette=materialPalette
        val palette=runCatching { JournalWidgetRenderV2.palette(this,"materialYou") }.getOrNull()
        widgetConfiguration=Configuration(newConfig)
        materialPalette=palette
        if(old==null||old.uiMode!=newConfig.uiMode||old.fontScale!=newConfig.fontScale||
            old.densityDpi!=newConfig.densityDpi||old.layoutDirection!=newConfig.layoutDirection||
            oldPalette==null||palette==null||!oldPalette.contentEquals(palette)){
            JournalWidgetV2Provider.EXEC.execute { JournalWidgetV2Provider.all(this) }
        }
    }

    /** Remove only retired widget projections and their own scheduled work, never school data. */
    private fun retireWidgetCaches() {
        val fresh=JournalWidgetStoreV2.prefs(this)
        if(fresh.getBoolean("legacyRetired",false)) return
        val p=JournalWidgetStoreV2.bridge(this)
        val old=getSharedPreferences("journal.widgets.refresh",MODE_PRIVATE)
        val dates=old.all.keys.filter(JournalWidgetStoreV2::date).toMutableSet()
        p.all.keys.filter { it.startsWith("flutter.widgetRefreshResult:") }.forEach {
            dates.add(it.substringAfter(':'));p.edit().remove(it).apply()
        }
        val today=JournalWidgetStoreV2.day(System.currentTimeMillis())
        for(i in -2..2) dates.add(JournalWidgetStoreV2.shift(today,i))
        val wm=WorkManager.getInstance(this)
        for(day in dates.filter(JournalWidgetStoreV2::date)){
            wm.cancelUniqueWork("eugggeneee.journal.widget.refresh:"+day)
            wm.cancelUniqueWork("eugggeneee.journal.widget.refresh:expiry:"+day)
        }
        val oldTick=Intent().setClassName(this,packageName+".JournalNow").setAction("journal.tick")
        PendingIntent.getBroadcast(this,0,oldTick,PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE)?.let {
            getSystemService(AlarmManager::class.java).cancel(it);it.cancel()
        }
        getSharedPreferences("journal.widgets",MODE_PRIVATE).edit().clear().apply()
        old.edit().clear().apply()
        p.edit().remove("flutter.backgroundWidgets").apply()
        fresh.edit().putBoolean("legacyRetired",true).apply()
    }
}

object Widgets {
    private const val route="journal.widget"
    private const val channel="eugggeneee.journal/widgets"
    private val ui=Handler(Looper.getMainLooper())
    private fun validRoute(s:String):Boolean {
        if(s in JournalWidgetStoreV2.KEYS || s in setOf("addMark","addAbsence","addGrade"))return true
        val a=s.split('/');return a.size==2 && a[0] in setOf("schedule","week","changes") && JournalWidgetStoreV2.date(a[1])
    }
    fun notifyRoute(engine:FlutterEngine?,intent:Intent){
        if(engine!=null && intent.getStringExtra(route)?.let(::validRoute)==true)
            MethodChannel(engine.dartExecutor.binaryMessenger,channel).invokeMethod("routeAvailable", null)
    }
    fun bind(activity:MainActivity,engine:FlutterEngine){
        MethodChannel(engine.dartExecutor.binaryMessenger,channel).setMethodCallHandler { call,result ->
            when(call.method){
                "deviceZone" -> result.success(java.util.TimeZone.getDefault().id)
                "settings" -> {activity.startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,Uri.parse("package:"+activity.packageName)));result.success(null)}
                "open" -> {val value=activity.intent?.getStringExtra(route);activity.intent?.removeExtra(route);result.success(value?.takeIf(::validRoute))}
                "sync" -> {val payload=call.arguments as? Map<*,*>;JournalWidgetV2Provider.EXEC.execute{
                    val accepted=runCatching {
                        JournalWidgetV2Provider.publish(activity.applicationContext,payload)
                    }.getOrDefault(false)
                    ui.post{result.success(accepted)}
                }}
                "trackingStatus" -> JournalWidgetV2Provider.EXEC.execute {
                    val state=runCatching { JournalWidgetLiveV2.status(activity.applicationContext) }
                        .getOrDefault(mapOf("supported" to false,"active" to false))
                    ui.post { result.success(state) }
                }
                "trackNow" -> {
                    val required=call.arguments as? Map<*,*>
                    JournalWidgetV2Provider.EXEC.execute {
                        val ok=runCatching { required!=null && JournalWidgetLiveV2.track(activity.applicationContext,required) }.getOrDefault(false)
                        ui.post { result.success(ok) }
                    }
                }
                "stopTracking" -> JournalWidgetV2Provider.EXEC.execute {
                    val ok=runCatching { JournalWidgetLiveV2.stop(activity.applicationContext) }.getOrDefault(false)
                    ui.post { result.success(ok) }
                }
                else -> result.notImplemented()
            }
        }
    }
}
