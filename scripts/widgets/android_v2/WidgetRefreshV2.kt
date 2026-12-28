package eugggeneee.journal

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequest
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import dev.fluttercommunity.workmanager.BackgroundWorker
import dev.fluttercommunity.workmanager.SharedPreferenceHelper
import dev.fluttercommunity.workmanager.buildTaskInputData
import org.json.JSONObject
import java.util.Calendar
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** Explicit receiver for launcher refresh targets. It never opens MainActivity. */
class JournalWidgetRefreshReceiverV2 : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != WidgetRefreshV2.ACTION) return
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID) return
        val tappedAt = System.currentTimeMillis()
        val requested = intent.getStringExtra("day")?.takeIf(JournalWidgetStoreV2::date) ?: return
        val pending = goAsync()
        WidgetRefreshV2.receive(context, id, tappedAt, requested) { pending.finish() }
    }
}

/** Durable UI deadline. WorkManager may defer it; ordinary widget renders also check the deadline. */
class JournalWidgetRefreshExpiryV2(context: Context, params: WorkerParameters) : Worker(context, params) {
    override fun doWork(): Result {
        val day = inputData.getString("day")?.takeIf(WidgetRefreshV2::isDay) ?: return Result.success()
        val requestId = inputData.getString("requestId") ?: return Result.success()
        WidgetRefreshV2.expire(applicationContext, day, requestId)
        return Result.success()
    }
}

object WidgetRefreshV2 {
    const val ACTION = "eugggeneee.journal.widget.v2.REFRESH"
    const val RESULT_PREFIX = "flutter.widgetV2RefreshResult:"
    private const val TASK = "eugggeneee.journal.widget.v2.refresh"
    private const val TIMEOUT_MS = 50_000L
    private const val SHOW_RESULT_MS = 7_000L
    private const val COOLDOWN_MS = 3_000L
    private val datePattern = Regex("[0-9]{4}-[0-9]{2}-[0-9]{2}")
    private val known = setOf("updated", "unchanged", "unavailable", "error")
    private val worker = Executors.newSingleThreadExecutor()
    private val lock = Any()
    private val main = Handler(Looper.getMainLooper())

    data class Indicator(val glyph: String, val label: String, val loading: Boolean = false)
    private data class State(val requestId: String, val started: Long, val at: Long, val status: String, val epoch: Long)
    val Idle = Indicator("↻", "Проверить расписание")
    private val Loading = Indicator("↻", "Проверяем расписание…", loading = true)
    private val Updated = Indicator("✓", "Расписание обновлено")
    private val Unchanged = Indicator("✓", "Расписание без изменений")
    private val Unavailable = Indicator("!", "Расписание недоступно")
    private val Error = Indicator("!", "Не удалось проверить расписание")

    fun isDay(value: String) = datePattern.matches(value) && JournalWidgetStoreV2.date(value)

    fun dayFor(key: String, at: Calendar = Calendar.getInstance()): String =
        StudyClock.dayFor(key, at.timeInMillis)

    private fun prefs(c: Context) = c.getSharedPreferences(JournalWidgetStoreV2.REFRESH_STORE, Context.MODE_PRIVATE)

    private fun get(c: Context, day: String): State? = runCatching {
        val s = JournalWidgetStoreV2.refreshState(c,day)
        State(s.getString("requestId"), s.getLong("started"), s.getLong("at"), s.getString("status"), s.getLong("epoch"))
    }.getOrNull()

    private fun put(c: Context, day: String, state: State): Boolean {
        if(state.epoch!=JournalWidgetStoreV2.currentEpoch(c))return false
        // apply() updates in-process state first. Keep only the current two
        // weeks plus current-epoch requests inside their deadline.
        val now = System.currentTimeMillis()
        val monday=JournalWidgetStoreV2.monday(now)
        val current = (0..13).map { JournalWidgetStoreV2.shift(monday,it) }.toSet()+day
        val store = prefs(c)
        val edit = store.edit()
        for (key in store.all.keys) {
            if (key !in current && (get(c, key)?.let { now - it.started !in 0..TIMEOUT_MS } != false))
                edit.remove(key)
        }
        edit.putString(day, JSONObject().put("requestId",state.requestId)
            .put("started",state.started).put("at",state.at).put("status",state.status)
            .put("epoch",state.epoch).toString()).apply()
        return state.epoch==JournalWidgetStoreV2.currentEpoch(c)
    }

    fun indicator(c: Context, day: String, now: Long): Indicator {
        val s = get(c, day) ?: return Idle
        val elapsed = now - s.at
        if (s.status == "loading") {
            if (elapsed in 0L until TIMEOUT_MS) return Loading
            return if (elapsed in TIMEOUT_MS until TIMEOUT_MS + SHOW_RESULT_MS) Error else Idle
        }
        if (elapsed !in 0L until SHOW_RESULT_MS) return Idle
        return when(s.status) {
            "updated" -> Updated
            "unchanged" -> Unchanged
            "unavailable" -> Unavailable
            "error" -> Error
            else -> Idle
        }
    }

    fun receive(c: Context, widgetId: Int, tappedAt: Long, requested: String, done: () -> Unit) {
        val app = c.applicationContext
        worker.execute {
            try {
                val manager = AppWidgetManager.getInstance(app)
                val component = manager.getAppWidgetInfo(widgetId)?.provider ?: return@execute
                if (component.packageName != app.packageName) return@execute
                val key=JournalWidgetStoreV2.kind(app,widgetId) ?: return@execute
                if(key !in setOf("now","schedule","week"))return@execute
                val home = AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN
                val host = manager.getAppWidgetOptions(widgetId)
                    .getInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY, 0)
                if (host != home) return@execute
                val opt=JournalWidgetStoreV2.options(app,widgetId)
                if(opt.optBoolean("hidePersonal"))return@execute
                val epoch=JournalWidgetStoreV2.currentEpoch(app)
                val s=JournalWidgetStoreV2.snapshot(app,false,tappedAt)
                val model=JournalWidgetModelV2.build(s,opt,key,tappedAt,false)
                if(model.refreshDay!=requested)return@execute
                val start=JournalWidgetStoreV2.monday(tappedAt)
                if(requested<start || requested>JournalWidgetStoreV2.shift(start,13))return@execute
                begin(app, requested, tappedAt, epoch)
            } catch (_: Exception) {
                // Invalid or removed widget bindings have no UI to update.
            } finally { done() }
        }
    }

    private fun begin(c: Context, day: String, tappedAt: Long, epoch: Long) {
        synchronized(lock) {
            if(epoch!=JournalWidgetStoreV2.currentEpoch(c))return
            val now = System.currentTimeMillis()
            val old = get(c,day)
            if (old != null && (now-old.at in 0L until COOLDOWN_MS ||
                    old.status=="loading" && now-old.started in 0L until TIMEOUT_MS)) return
            val requestId = UUID.randomUUID().toString()
            if (SharedPreferenceHelper.getCallbackHandle(c) < 0L) {
                if(!put(c,day,State(requestId,tappedAt,now,"error",epoch)))return
                redraw(c)
                fade(c,day,requestId)
                return
            }
            if(!put(c,day,State(requestId,tappedAt,now,"loading",epoch)))return
            redraw(c)
            main.postDelayed({ worker.execute { expire(c,day,requestId) } },TIMEOUT_MS)
            try {
                val wm = WorkManager.getInstance(c)
                val unique = "$TASK:$day"
                val request = OneTimeWorkRequest.Builder(BackgroundWorker::class.java)
                    .setInputData(buildTaskInputData(TASK,
                        mapOf("day" to day,"requestId" to requestId,"requestedAt" to tappedAt,"selectedDay" to true),
                        uniqueName = unique))
                // Pre-31 expedited workers require a foreground service and a notification.
                // Keep this silent. On API 31+ quota exhaustion falls back to normal work.
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
                    request.setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
                wm.enqueueUniqueWork("$TASK:expiry:$day",ExistingWorkPolicy.REPLACE,
                    OneTimeWorkRequest.Builder(JournalWidgetRefreshExpiryV2::class.java)
                        .setInitialDelay(TIMEOUT_MS,TimeUnit.MILLISECONDS)
                        .setInputData(Data.Builder().putString("day",day).putString("requestId",requestId).build())
                        .build())
                // The lock/cooldown above already rejects taps on a live
                // token. Every new token owns its work: KEEP would silently
                // drop it if a completed/expired token's OS job still exists.
                if(epoch==JournalWidgetStoreV2.currentEpoch(c))
                    wm.enqueueUniqueWork(unique,ExistingWorkPolicy.REPLACE,request.build())
            } catch (_: Exception) {
                finishLocked(c,day,requestId,"error")
            }
        }
    }

    private fun parseResult(raw: String?, day: String, requestId: String): String? {
        if (raw == null || requestId.isEmpty()) return null
        val json = runCatching { JSONObject(raw) }.getOrNull() ?: return null
        if (json.optString("day") != day || json.optString("requestId") != requestId) return null
        return json.optString("status").takeIf(known::contains)
    }

    private fun confirmed(c: Context, day: String, started: Long, status: String): String =
        if ((status == "updated" || status == "unchanged") &&
            !JournalWidgetStoreV2.backgroundPublished(c,day,started,System.currentTimeMillis())) "error"
        else status

    /** Takes a durable result without an Activity channel. SharedPreferences
     * delivers the frame and result listeners in write order, but the result
     * worker must not overtake acceptance on the serial renderer queue. */
    fun result(c: Context, day: String, raw: String) {
        if (!isDay(day)) return
        val app = c.applicationContext
        JournalWidgetV2Provider.EXEC.execute {
            worker.execute resultWorker@{
                synchronized(lock) {
                    val state = get(app,day) ?: return@resultWorker
                    val status = parseResult(raw,day,state.requestId) ?: return@resultWorker
                    finishLocked(app,day,state.requestId,confirmed(app,day,state.started,status))
                }
            }
        }
    }

    private fun finishLocked(c: Context, day: String, requestId: String, status: String) {
        val state = get(c,day) ?: return
        if (state.requestId != requestId || state.status != "loading") return
        if(!put(c,day,state.copy(at=System.currentTimeMillis(),status=status)))return
        redraw(c)
        fade(c,day,requestId)
    }

    fun expire(c: Context, day: String, requestId: String) {
        synchronized(lock) {
            val state = get(c,day) ?: return
            if (state.requestId != requestId) return
            val now = System.currentTimeMillis()
            if (state.status == "loading") {
                if (now-state.started in 0L until TIMEOUT_MS) return
                // A process can die between the Dart preference write and delivery of the
                // listener callback. Recover a matching terminal result before timing out.
                val durable = c.getSharedPreferences("FlutterSharedPreferences",Context.MODE_PRIVATE)
                    .getString(RESULT_PREFIX+day,null)
                val completed = parseResult(durable,day,requestId)
                if (completed != null) {
                    finishLocked(c,day,requestId,confirmed(c,day,state.started,completed))
                    return
                }
                // The worker is now stale; cancel waiting work rather than retrying endlessly.
                runCatching { WorkManager.getInstance(c).cancelUniqueWork("$TASK:$day") }
                finishLocked(c,day,requestId,"error")
            } else if (now-state.at !in 0L until SHOW_RESULT_MS) {
                prefs(c).edit().remove(day).apply()
                redraw(c)
            }
        }
    }

    private fun fade(c: Context, day: String, requestId: String) {
        main.postDelayed({ worker.execute { expire(c,day,requestId) } },SHOW_RESULT_MS)
    }

    private fun redraw(c: Context) {
        JournalWidgetV2Provider.EXEC.execute { JournalWidgetV2Provider.all(c.applicationContext) }
    }
}
