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
import java.util.Locale
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** Explicit receiver for launcher refresh targets. It never opens MainActivity. */
class JournalWidgetRefreshReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            val pending = goAsync()
            Widgets.enqueue(context) { pending.finish() }
            return
        }
        if (intent.action != WidgetRefresh.ACTION) return
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID) return
        val tappedAt = System.currentTimeMillis()
        val tapCalendar = Calendar.getInstance().apply { timeInMillis = tappedAt }
        val pending = goAsync()
        WidgetRefresh.receive(context, id, tappedAt, tapCalendar) { pending.finish() }
    }
}

/** Durable UI deadline. WorkManager may defer it; ordinary widget renders also check the deadline. */
class JournalWidgetRefreshExpiry(context: Context, params: WorkerParameters) : Worker(context, params) {
    override fun doWork(): Result {
        val day = inputData.getString("day")?.takeIf(WidgetRefresh::isDay) ?: return Result.success()
        val requestId = inputData.getString("requestId") ?: return Result.success()
        WidgetRefresh.expire(applicationContext, day, requestId)
        return Result.success()
    }
}

object WidgetRefresh {
    const val ACTION = "eugggeneee.journal.widget.REFRESH"
    const val RESULT_PREFIX = "flutter.widgetRefreshResult:"
    private const val TASK = "eugggeneee.journal.widget.refresh"
    private const val STATUS_PREFS = "journal.widgets.refresh"
    private const val TIMEOUT_MS = 50_000L
    private const val SHOW_RESULT_MS = 7_000L
    private const val COOLDOWN_MS = 3_000L
    private val datePattern = Regex("[0-9]{4}-[0-9]{2}-[0-9]{2}")
    private val known = setOf("updated", "unchanged", "unavailable", "error")
    private val worker = Executors.newSingleThreadExecutor()
    private val lock = Any()
    private val main = Handler(Looper.getMainLooper())

    data class Indicator(val glyph: String, val label: String, val loading: Boolean = false)
    private data class State(val requestId: String, val started: Long, val at: Long, val status: String)
    val Idle = Indicator("↻", "Проверить расписание")
    private val Loading = Indicator("↻", "Проверяем расписание…", loading = true)
    private val Updated = Indicator("✓", "Расписание обновлено")
    private val Unchanged = Indicator("✓", "Расписание без изменений")
    private val Unavailable = Indicator("!", "Расписание недоступно")
    private val Error = Indicator("!", "Не удалось проверить расписание")

    fun isDay(value: String) = datePattern.matches(value)

    /** Match Flutter dateOnly(journalNow()) and the displayed widget date, not the auto-check window zone. */
    fun dayFor(key: String, at: Calendar = Calendar.getInstance()): String {
        val local = Calendar.getInstance(java.util.TimeZone.getTimeZone("Europe/Minsk"), Locale.ROOT)
        local.timeInMillis = at.timeInMillis
        if (key == "tomorrow") local.add(Calendar.DAY_OF_MONTH, 1)
        return String.format(Locale.ROOT, "%04d-%02d-%02d", local.get(Calendar.YEAR),
            local.get(Calendar.MONTH) + 1, local.get(Calendar.DAY_OF_MONTH))
    }

    private fun prefs(c: Context) = c.getSharedPreferences(STATUS_PREFS, Context.MODE_PRIVATE)

    private fun get(c: Context, day: String): State? = runCatching {
        val s = JSONObject(prefs(c).getString(day, null) ?: return null)
        State(s.getString("requestId"), s.getLong("started"), s.getLong("at"), s.getString("status"))
    }.getOrNull()

    private fun put(c: Context, day: String, state: State) {
        // apply() updates in-process state first. Keep only the current two dates, plus any
        // older request still inside its deadline, so midnight does not orphan a running check.
        val now = System.currentTimeMillis()
        val current = setOf(dayFor("day"), dayFor("tomorrow"), day)
        val store = prefs(c)
        val edit = store.edit()
        for (key in store.all.keys) {
            if (key !in current && (get(c, key)?.let { now - it.started !in 0..TIMEOUT_MS } != false))
                edit.remove(key)
        }
        edit.putString(day, JSONObject().put("requestId",state.requestId)
            .put("started",state.started).put("at",state.at).put("status",state.status).toString()).apply()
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

    fun pending(c: Context, widgetId: Int): PendingIntent {
        val intent = Intent(c,JournalWidgetRefreshReceiver::class.java).setAction(ACTION)
            .setData(Uri.Builder().scheme("journal-widget-refresh").authority(c.packageName)
                .appendPath(widgetId.toString()).build())
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
        return PendingIntent.getBroadcast(c,widgetId,intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    fun receive(c: Context, widgetId: Int, tappedAt: Long, tap: Calendar, done: () -> Unit) {
        val app = c.applicationContext
        worker.execute {
            try {
                val manager = AppWidgetManager.getInstance(app)
                val component = manager.getAppWidgetInfo(widgetId)?.provider ?: return@execute
                if (component.packageName != app.packageName) return@execute
                val key = providers.entries.firstOrNull { it.key.name == component.className }?.value
                    ?.takeIf(Widgets.refreshKeys::contains) ?: return@execute
                val home = AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN
                val host = manager.getAppWidgetOptions(widgetId)
                    .getInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY, home)
                if (host != home && host != 0) return@execute
                begin(app, dayFor(key,tap), tappedAt)
            } catch (_: Exception) {
                // Invalid or removed widget bindings have no UI to update.
            } finally { done() }
        }
    }

    private fun begin(c: Context, day: String, tappedAt: Long) {
        synchronized(lock) {
            val now = System.currentTimeMillis()
            val old = get(c,day)
            if (old != null && (now-old.at in 0L until COOLDOWN_MS ||
                    old.status=="loading" && now-old.started in 0L until TIMEOUT_MS)) return
            val requestId = UUID.randomUUID().toString()
            if (SharedPreferenceHelper.getCallbackHandle(c) < 0L) {
                put(c,day,State(requestId,tappedAt,now,"error"))
                redraw(c,day)
                fade(c,day,requestId)
                return
            }
            put(c,day,State(requestId,tappedAt,now,"loading"))
            redraw(c,day)
            main.postDelayed({ worker.execute { expire(c,day,requestId) } },TIMEOUT_MS)
            try {
                val wm = WorkManager.getInstance(c)
                val unique = "$TASK:$day"
                val request = OneTimeWorkRequest.Builder(BackgroundWorker::class.java)
                    .setInputData(buildTaskInputData(TASK,
                        mapOf("day" to day, "requestId" to requestId, "requestedAt" to tappedAt),
                        uniqueName = unique))
                // Pre-31 expedited workers require a foreground service and a notification.
                // Keep this silent. On API 31+ quota exhaustion falls back to normal work.
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
                    request.setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
                wm.enqueueUniqueWork("$TASK:expiry:$day",ExistingWorkPolicy.REPLACE,
                    OneTimeWorkRequest.Builder(JournalWidgetRefreshExpiry::class.java)
                        .setInitialDelay(TIMEOUT_MS,TimeUnit.MILLISECONDS)
                        .setInputData(Data.Builder().putString("day",day).putString("requestId",requestId).build())
                        .build())
                // Repeated taps never replace live work. Supersede an expired loading token
                // only: after process death the older OS work can still be queued.
                val policy = if (old?.status == "loading") ExistingWorkPolicy.REPLACE else ExistingWorkPolicy.KEEP
                wm.enqueueUniqueWork(unique,policy,request.build())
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

    /** Takes a durable result from the callback's SharedPreferences, without an Activity channel. */
    fun result(c: Context, day: String, raw: String) {
        if (!isDay(day)) return
        val app = c.applicationContext
        worker.execute {
            synchronized(lock) {
                val state = get(app,day) ?: return@execute
                val status = parseResult(raw,day,state.requestId) ?: return@execute
                finishLocked(app,day,state.requestId,status)
            }
        }
    }

    private fun finishLocked(c: Context, day: String, requestId: String, status: String) {
        val state = get(c,day) ?: return
        if (state.requestId != requestId || state.status != "loading") return
        put(c,day,state.copy(at=System.currentTimeMillis(),status=status))
        redraw(c,day)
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
                    // A terminal flag alone does not prove the separate frame
                    // listener saved the new projection before process death.
                    val confirmed = if (completed == "updated") {
                        val projected = c.getSharedPreferences("FlutterSharedPreferences",Context.MODE_PRIVATE)
                            .getString("flutter.backgroundWidgets",null)
                        val shown = c.getSharedPreferences("journal.widgets",Context.MODE_PRIVATE)
                            .getString("data",null)
                        if (projected != null && projected == shown) completed else "error"
                    } else completed
                    finishLocked(c,day,requestId,confirmed)
                    return
                }
                // The worker is now stale; cancel waiting work rather than retrying endlessly.
                runCatching { WorkManager.getInstance(c).cancelUniqueWork("$TASK:$day") }
                finishLocked(c,day,requestId,"error")
            } else if (now-state.at !in 0L until SHOW_RESULT_MS) {
                prefs(c).edit().remove(day).apply()
                redraw(c,day)
            }
        }
    }

    private fun fade(c: Context, day: String, requestId: String) {
        main.postDelayed({ worker.execute { expire(c,day,requestId) } },SHOW_RESULT_MS)
    }

    private fun redraw(c: Context, day: String) {
        Widgets.enqueue(c,onlyDay=day) {}
    }
}
