package eugggeneee.journal

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.*
import android.content.*
import android.content.res.Configuration
import android.graphics.*
import android.graphics.drawable.Icon
import android.os.Bundle
import android.os.SystemClock
import android.text.TextPaint
import android.text.TextUtils
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.concurrent.Executors
import kotlin.math.*

class JournalApplication : android.app.Application() {
    override fun onCreate() {
        super.onCreate()
        val p=getSharedPreferences("FlutterSharedPreferences",Context.MODE_PRIVATE)
        val listener=SharedPreferences.OnSharedPreferenceChangeListener { prefs, key ->
            when {
                key == "flutter.backgroundWidgets" -> {
                    val data=prefs.getString(key,null) ?: return@OnSharedPreferenceChangeListener
                    if (Widgets.accepts(this, data)) {
                        getSharedPreferences("journal.widgets",Context.MODE_PRIVATE).edit().putString("data",data).apply()
                        Widgets.enqueue(this) {}
                    } else {
                        prefs.edit().remove(key).apply()
                    }
                }
                key == "flutter.widgetEpoch" || key == "flutter.widgetPrivate" || key == "flutter.widgetRooms" -> {
                    val cache = getSharedPreferences("journal.widgets",Context.MODE_PRIVATE)
                    cache.getString("data", null)?.let {
                        if (!Widgets.accepts(this, it)) cache.edit().remove("data").apply()
                    }
                    prefs.getString("flutter.backgroundWidgets", null)?.let {
                        if (!Widgets.accepts(this, it)) prefs.edit().remove("flutter.backgroundWidgets").apply()
                    }
                    Widgets.enqueue(this) {}
                }
                key?.startsWith(WidgetRefresh.RESULT_PREFIX) == true -> {
                    val value=prefs.getString(key,null) ?: return@OnSharedPreferenceChangeListener
                    WidgetRefresh.result(this,key.removePrefix(WidgetRefresh.RESULT_PREFIX),value)
                }
            }
        }
        changed=listener
        p.registerOnSharedPreferenceChangeListener(listener)
    }
    private var changed:SharedPreferences.OnSharedPreferenceChangeListener?=null
}

open class JournalProvider : AppWidgetProvider() {
    private fun enqueue(context: Context, previousFrame: Long = -1L) {
        val pending = goAsync()
        Widgets.enqueue(context,previousFrame) { pending.finish() }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        enqueue(context)
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) =
        enqueue(context)
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == "journal.tick") enqueue(context,intent.getLongExtra("frame",-1L))
        else super.onReceive(context, intent)
    }
}

object Widgets {
    internal val refreshKeys = setOf("day","tomorrow","now","next","first","remaining","bell","finish","countdown")
    private const val route = "journal.widget"
    private fun prefs(c: Context) = c.getSharedPreferences("journal.widgets", Context.MODE_PRIVATE)

    // A worker may have started before the user hid a field. An old
    // projection without disclosure flags cannot prove it is safe.
    internal fun accepts(c: Context, raw: String): Boolean = runCatching {
        val policy = c.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val data = JSONObject(raw)
        data.optLong("epoch",0L) == policy.getLong("flutter.widgetEpoch",0L) &&
            (policy.getBoolean("flutter.widgetPrivate", false) || data.opt("personal") == false) &&
            (policy.getBoolean("flutter.widgetRooms", true) || data.opt("rooms") == false)
    }.getOrDefault(false)

    // Rendering both orientations and themes must not stall Flutter or race a timer update.
    private val worker = Executors.newSingleThreadExecutor()

    fun enqueue(context: Context, previousFrame: Long = -1L, onlyDay: String? = null, complete: (Boolean) -> Unit) {
        val app = context.applicationContext
        worker.execute {
            complete(runCatching { refresh(app,previousFrame,onlyDay); true }.getOrDefault(false))
        }
    }

    // configureFlutterEngine and onNewIntent both run on the main thread.
    private fun validRoute(key: String) =
        key in providers.values || key == "checkToday" || key == "checkTomorrow"

    fun notifyRoute(engine: FlutterEngine?, intent: Intent) {
        if (engine == null || intent.getStringExtra(route)?.let(::validRoute) != true) return
        MethodChannel(engine.dartExecutor.binaryMessenger, "eugggeneee.journal/widgets")
            .invokeMethod("routeAvailable", null)
    }

    fun bind(activity: MainActivity, engine: FlutterEngine) {
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "eugggeneee.journal/widgets")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "deviceZone" -> result.success(java.util.TimeZone.getDefault().id)
                "settings" -> {
                    activity.startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        android.net.Uri.parse("package:"+activity.packageName)))
                    result.success(null)
                }
                "sync" -> {
                    val raw = call.arguments as String
                    if (!accepts(activity, raw)) {
                        result.success(false)
                    } else {
                        prefs(activity).edit().putString("data", raw).apply()
                        enqueue(activity) { result.success(it) }
                    }
                }
                "open" -> {
                    val key = activity.intent?.getStringExtra(route)
                    activity.intent?.removeExtra(route)
                    result.success(key?.takeIf(::validRoute))
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun refresh(c: Context, previousFrame: Long, onlyDay: String?) {
        val mgr = AppWidgetManager.getInstance(c)
        val raw = prefs(c).getString("data", null)?.takeIf { accepts(c,it) }
        val data = JSONObject(raw ?: "{}")
        val frames = data.optJSONArray("frames")
        val now = System.currentTimeMillis()
        var frame: JSONObject? = null
        var next = 0L
        for (i in 0 until (frames?.length() ?: 0)) {
            val item = frames!!.getJSONObject(i)
            val at = item.getLong("at")
            if (at > now) { next = at; break }
            frame = item
        }
        // An in-phase minute tick changes just the day counter. Any delayed
        // delivery across a bell or midnight must refresh the entire set.
        val currentFrame = frame?.optLong("at") ?: -1L
        val minuteOnly = previousFrame >= 0L && previousFrame == currentFrame
        val config = c.resources.configuration
        val dark = when (data.optInt("mode")) {
            1 -> false
            2 -> true
            else -> (config.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        }
        fun colors(night: Boolean): IntArray {
            if (android.os.Build.VERSION.SDK_INT >= 31 && data.optBoolean("wallpaper")) {
                val roles = if (night) intArrayOf(
                    android.R.color.system_accent1_800,android.R.color.system_accent1_100,
                    android.R.color.system_accent1_200,android.R.color.system_accent1_900,
                    android.R.color.system_accent3_800,android.R.color.system_accent3_100,
                    android.R.color.system_neutral1_900,android.R.color.system_neutral1_50
                ) else intArrayOf(
                    android.R.color.system_accent1_100,android.R.color.system_accent1_900,
                    android.R.color.system_accent1_700,android.R.color.system_accent1_0,
                    android.R.color.system_accent3_100,android.R.color.system_accent3_900,
                    android.R.color.system_neutral1_50,android.R.color.system_neutral1_900)
                return IntArray(8) { c.getColor(roles[it]) }
            }
            val palette = data.optJSONArray(if (night) "dark" else "light")
            return IntArray(8) { palette?.optLong(it)?.toInt() ?: if (it%2 == 0) Color.LTGRAY else Color.BLACK }
        }
        // Android 12+ resolves the pair whenever the launcher reapplies the RemoteViews.
        val adaptive = android.os.Build.VERSION.SDK_INT >= 31 && data.optInt("mode") == 0
        val primary = colors(!adaptive && dark)
        val night = if (adaptive) colors(true) else null
        // One refresh has a single snapshot, clock and palette pair. Keep at
        // most two orientations per surface. Never cache PendingIntents by size.
        val alarm = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        // Without a reliable boundary callback a host Chronometer continues
        // past zero. Keep the verified Minsk end time on restricted hosts.
        val canStop = android.os.Build.VERSION.SDK_INT<31 || alarm.canScheduleExactAlarms()
        val ticks = linkedMapOf<Triple<Int,Int,Boolean>,Pair<RemoteViews,Int>>()
        var active = false
        for ((provider, original) in providers) {
            val key = when(original) {
                "now","next","bell","finish" -> "countdown"
                "first","remaining" -> "day"
                "overdue","dueTomorrow","deadline" -> "tasks"
                else -> original
            }
            for (id in mgr.getAppWidgetIds(ComponentName(c, provider))) {
                val options = mgr.getAppWidgetOptions(id)
                val home = AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN
                val host = options.getInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY,home)
                val locked = host == AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD &&
                    key in setOf("countdown", "bell", "finish", "day", "tomorrow", "first", "remaining")
                if (!locked && host != home && host != 0) {
                    // Clear any cached content if an older host retained the previous instance.
                    val empty = RemoteViews(c.packageName,R.layout.journal_widget)
                    empty.setViewVisibility(R.id.panel,View.GONE)
                    mgr.updateAppWidget(id,empty)
                    continue
                }
                active = true
                if (minuteOnly && key != "countdown") continue
                val refreshDay = if (!locked && key in refreshKeys) WidgetRefresh.dayFor(key) else null
                if (onlyDay != null && refreshDay != onlyDay) continue
                val indicator = refreshDay?.let { WidgetRefresh.indicator(c,it,now) } ?: WidgetRefresh.Idle
                val card = frame?.optJSONObject("cards")?.optJSONArray(key)
                val until=frame?.optLong("until") ?: 0L
                val cardLines = when {
                    key=="countdown" && card!=null && card.length()>=3 && until>now -> {
                        val left=(until-now+59999)/60000
                        val value=if(left>60) "${left/60}:${(left%60).toString().padStart(2,'0')}" else "$left"
                        val minute=(now/60000+1)*60000
                        next=if(next>now) min(next,minute) else minute
                        List(card.length()) { if(it==1) value else card.getString(it) }
                    }
                    key !in refreshKeys && key !in setOf("tasks","add","addGrade") ->
                        listOf("Journal", "Открыть раздел", "Добавьте новый виджет")
                    key == "add" -> listOf("Задание", "+", "Добавить")
                    key == "addGrade" -> listOf("Отметка", "+", "Добавить")
                    frames?.length()==0 -> listOf("Journal", "Выберите группу", "Настройки")
                    card == null || card.length()<3 -> listOf("Первая загрузка", "Откройте Journal", "Нет данных")
                    else -> List(card.length()) { card.getString(it) }
                }
                // Никогда не передаём имена предметов и кабинеты в описание на экране блокировки.
                val verified = frame?.optJSONObject("verified")?.optLong(if(key=="tomorrow") "tomorrow" else "day") ?: 0L
                val stale = key in refreshKeys && verified>0 && (now-verified !in 0L until 1_200_000L)
                val safe = if (locked) cardLines.take(2) else cardLines
                val lines = if(stale) listOf(safe.first()+" · Из кэша")+safe.drop(1) else safe
                val timer = if (canStop && (key == "bell" || key == "now")) frame?.optLong("until") ?: 0L else 0L
                val dm=c.resources.displayMetrics
                val budget=dm.widthPixels.toFloat()*dm.heightPixels*(if(adaptive) .34f else .68f)
                fun view(width: Int, height: Int): RemoteViews {
                    fun panel(palette: IntArray) =
                        Panel(width.coerceIn(44,540),height.coerceIn(44,660),palette,budget,dm.density)
                    val slot = Triple(width,height,locked)
                    val cacheable = minuteOnly && indicator == WidgetRefresh.Idle &&
                        android.os.Build.VERSION.SDK_INT >= 28
                    if (cacheable) ticks[slot]?.let { (template,target) ->
                        val copy = RemoteViews(template)
                        if(target != 0) copy.setOnClickPendingIntent(target, WidgetRefresh.pending(c,id))
                        return copy
                    }
                    val day = panel(primary)
                    val art = data.optBoolean("art",true)
                    val digitsOnly = data.optBoolean("digitsOnly",false)
                    val more = data.optBoolean("more",false)
                    val result = day.draw(c,id,key,lines,art,timer,locked,digitsOnly,more,indicator)
                    if (android.os.Build.VERSION.SDK_INT >= 31 && night != null) {
                        val darkPanel = panel(night)
                        darkPanel.draw(c,id,key,lines,art,timer,locked,digitsOnly,more,indicator)
                        result.setIcon(R.id.card_art,"setImageIcon",
                            Icon.createWithBitmap(day.image),Icon.createWithBitmap(darkPanel.image))
                        result.setColorInt(R.id.refresh,"setTextColor",day.foreground,darkPanel.foreground)
                        result.setColorInt(R.id.countdown,"setTextColor",day.foreground,darkPanel.foreground)
                    } else {
                        result.setImageViewBitmap(R.id.card_art,day.image)
                    }
                    if (cacheable && ticks.size < 4) ticks[slot] = RemoteViews(result) to day.refreshTarget
                    return result
                }
                val portrait = view(options.getInt("appWidgetMinWidth",160),options.getInt("appWidgetMaxHeight",140))
                val landscape = view(options.getInt("appWidgetMaxWidth",180),options.getInt("appWidgetMinHeight",110))
                mgr.updateAppWidget(id,RemoteViews(landscape,portrait))
            }
        }
        if (onlyDay != null) return // Visual feedback never changes the normal minute-tick alarm.
        val intent = Intent(c,JournalNow::class.java).setAction("journal.tick").putExtra("frame",currentFrame)
        val tick = PendingIntent.getBroadcast(c,0,intent,PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        when {
            !active || next<=now -> alarm.cancel(tick)
            canStop ->
                try { alarm.setExact(AlarmManager.RTC,next,tick) }
                catch (_: SecurityException) { alarm.set(AlarmManager.RTC,next,tick) }
            else -> alarm.set(AlarmManager.RTC,next,tick)
        }
    }

    private var drawings: JSONObject? = null
    private data class Faces(val body: Typeface, val strong: Typeface, val display: Typeface, val timer: Typeface)

    private val typefaces = mutableMapOf<String, Faces>()

    private fun faces(c: Context): Faces = synchronized(typefaces) {
        typefaces.getOrPut(c.packageName) {
            val body = androidx.core.content.res.ResourcesCompat.getFont(c, R.font.journal_roboto_flex)
                ?: Typeface.DEFAULT
            fun weight(value: Int): Typeface = if (android.os.Build.VERSION.SDK_INT >= 28) {
                Typeface.create(body, value, false)
            } else {
                Typeface.create(body, if (value >= 700) Typeface.BOLD else Typeface.NORMAL)
            }
            Faces(weight(500), weight(700), weight(900),
                androidx.core.content.res.ResourcesCompat.getFont(c, R.font.journal_timer) ?: body)
        }
    }

    private fun radius(c: Context, outer: Boolean): Float =
        if (android.os.Build.VERSION.SDK_INT >= 31) {
            val id = if (outer) android.R.dimen.system_app_widget_background_radius
                     else android.R.dimen.system_app_widget_inner_radius
            c.resources.getDimension(id) / c.resources.displayMetrics.density
        } else if (outer) 24f else 16f
    private class Panel(width: Int,height: Int,val colors: IntArray, budget: Float, density: Float) {
        private val fullWidth = width.toFloat()
        private val fullHeight = height.toFloat()
        var w = fullWidth
        var h = height.toFloat()
        // The binder limit applies to both orientations together (1.5 screens).
        val scale = min(max(density, 3f), sqrt(budget / (w*h)))
        val image = Bitmap.createBitmap((w*scale).toInt(),(h*scale).toInt(),Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image).apply { scale(scale,scale) }
        val ink = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        var refreshTarget = 0
        var foreground = Color.BLACK
        private lateinit var type: Faces
        val bold get() = type.strong
        val black get() = type.display
        private var innerRadius = 16f

        fun label(s:String,x:Float,mid:Float,size:Float,span:Float,color:Int,
                  face:Typeface=type.body, floor:Float=.68f, center:Boolean=false,
                  tabular:Boolean=false, fit:Boolean=true):Float {
            ink.typeface=face
            ink.fontFeatureSettings=if(tabular) "'tnum'" else null
            ink.color=color
            ink.textSize=size
            if (span <= 2 || size <= 0 || s.isEmpty()) return 0f
            if (fit) {
                ink.textSize=max(min(11f,size),size*((span-2f)/ink.measureText(s).coerceAtLeast(1f)).coerceIn(floor,1f))
                if (ink.measureText(s)>span && ink.textSize>10f) {
                    ink.textSize=max(10f,ink.textSize*(span-2f)/ink.measureText(s))
                }
            }
            val shown=TextUtils.ellipsize(s,ink,span.coerceAtLeast(1f),TextUtils.TruncateAt.END).toString()
            val metrics=ink.fontMetrics
            val left = if (center) x+(span-ink.measureText(shown))/2 else x
            canvas.drawText(shown,left,mid-(metrics.ascent+metrics.descent)/2,ink)
            return ink.measureText(shown)
        }

        private fun timerValue(value:String, unit:String, x:Float, mid:Float,
                               preferred:Float, span:Float, color:Int) {
            if (span <= 2 || preferred <= 0) return
            ink.color=color
            ink.fontFeatureSettings="'tnum'"
            ink.typeface=type.timer
            ink.textSize=preferred
            val reserved=ink.measureText("88:88")
            ink.typeface=type.strong
            ink.textSize=preferred*.36f
            val gap=preferred*.08f
            val width=(reserved+gap+ink.measureText("мин")).coerceAtLeast(1f)
            val size=preferred*min(1f,(span-2f)/width)
            ink.typeface=type.timer
            ink.textSize=size
            val digitsWidth=ink.measureText(value)
            val digitsMetrics=ink.fontMetrics
            val baseline=mid-(digitsMetrics.ascent+digitsMetrics.descent)/2
            ink.typeface=type.strong
            ink.textSize=size*.36f
            val unitWidth=if(unit.isBlank()) 0f else size*.08f+ink.measureText(unit.trim())
            val left=x+(span-digitsWidth-unitWidth)/2
            ink.typeface=type.timer
            ink.textSize=size
            canvas.drawText(value,left,baseline,ink)
            if(unitWidth>0) {
                ink.typeface=type.strong
                ink.textSize=size*.36f
                canvas.drawText(unit.trim(),left+digitsWidth+size*.08f,baseline,ink)
            }
        }

        fun capsule(x:Float,mid:Float,width:Float,height:Float,index:Int) {
            ink.color=colors[index]
            canvas.drawRoundRect(x,mid-height/2,x+width,mid+height/2,height/2,height/2,ink)
        }

        // Connected strips keep the selected lesson distinct from buttons.
        fun strip(x:Float,mid:Float,width:Float,height:Float,index:Int,first:Boolean,last:Boolean) {
            val r=min(innerRadius,min(width,height)*.5f)
            val a=if(first) r else min(4f,r)
            val b=if(last) r else min(4f,r)
            ink.color=colors[index]
            canvas.drawPath(Path().apply {
                addRoundRect(RectF(x,mid-height/2,x+width,mid+height/2),
                    floatArrayOf(a,a,a,a,b,b,b,b),Path.Direction.CW)
            },ink)
        }

        fun draw(c:Context,widgetId:Int,key:String,lines:List<String>,showArt:Boolean,timer:Long,
                 locked:Boolean,digitsOnly:Boolean,more:Boolean,indicator:WidgetRefresh.Indicator):RemoteViews {
            type=faces(c)
            innerRadius=radius(c,false)
            val rv=RemoteViews(c.packageName,R.layout.journal_widget)
            val role=when(key) {
                "grades","calendar","recent","addGrade","bell" -> 2
                "tasks","goal","note","deadline","add","dueTomorrow","overdue" -> 4
                "day","tomorrow","remaining","limits" -> 6
                else -> 0
            }
            val fg=if(locked) Color.WHITE else colors[role+1]
            foreground=fg
            val radius=min(radius(c,true),min(w,h)*.5f)
            ink.color=colors[role]
            if (!locked) canvas.drawRoundRect(0f,0f,w,h,radius,radius,ink)
            canvas.clipPath(Path().apply { addRoundRect(0f,0f,w,h,radius,radius,Path.Direction.CW) })
            val minsk=(key in refreshKeys) && java.util.TimeZone.getDefault().id!="Europe/Minsk"
            if(minsk) {
                val strip=min(19f,h*.24f)
                label(if(w<100) "Минск" else "По Минску",0f,h-strip*.6f,strip*.72f,w,fg,bold,.65f,true)
                h-=strip
            }
            val refresh=!locked && key in refreshKeys && w>=154 && h>=104 && lines[1]!="Откройте Journal" && "Выберите группу" !in lines
            val visible=refresh
            val retry=lines.take(2).any { it in setOf("Нет данных","Нет сети","Не опубликовано","Не обновилось","Дата не подтверждена") }
            val actionText=when {
                indicator.loading -> "Обновляем"
                indicator.glyph=="!" -> "Повторить"
                indicator.glyph=="✓" -> if ("без изменений" in indicator.label) "Без изменений" else "Обновлено"
                else -> "Обновить"
            }
            val fullAction=visible && retry && android.os.Build.VERSION.SDK_INT>=31 && w>=260
            val actionWidth=if(fullAction) 136f else 48f
            val agenda=key=="day" || key=="tomorrow"
            val tasks=key=="tasks"
            val timerCard=key=="countdown"
            val edge=min(20f,min(h,w)*.09f)
            val span=w-2*edge
            val scaleText=c.resources.configuration.fontScale.coerceIn(1f,1.45f)
            val value=lines[1]
            val number=value.isNotEmpty() && value.all { it.isDigit() || it==':' }
            val unit=when {
                timerCard && number && ':' !in value -> " мин"
                key=="day" && number -> when(value) { "1" -> " пара"; "2","3","4" -> " пары"; else -> " пар" }
                else -> ""
            }
            val main=when {
                value=="0" && tasks -> lines.getOrNull(2) ?: "Нет заданий"
                value=="0" && agenda -> "Пар нет"
                else -> value+unit
            }
            val titleSpan=span-if(visible) actionWidth else 0f
            val compact=locked || h<96 || w<115
            if(compact) {
                val digits=locked && digitsOnly && number && value!="0"
                if(h>=52 && !digits) label(lines[0],edge,h*.24f,min(15f,h*.23f),span,fg,bold,.65f,true)
                val mid=if(h<52 || digits) h*.5f else h*.64f
                val size=min(48f,h*(if(digits) .59f else .37f))
                if(timerCard && number && value!="0") {
                    timerValue(value,if(digits) "" else unit,edge,mid,size,span,fg)
                } else {
                    label(if(digits) value else main,edge,mid,size,span,fg,black,.24f,true)
                }
            } else {
                val heading=if(indicator!=WidgetRefresh.Idle && !fullAction) {
                    if(indicator.glyph=="!") (if(number) "Из кэша" else "Не обновилось") else actionText
                } else lines[0]
                val listCard=agenda || tasks
                val available=number && value!="0"
                val head=if(visible) 56f else 43f
                val icon=showArt && w>=300 && indicator==WidgetRefresh.Idle && !fullAction
                if(icon) {
                    ink.color=fg
                    ink.style=Paint.Style.STROKE
                    ink.strokeWidth=2f
                    val x=edge+9f
                    val y=head*.52f
                    when {
                        tasks -> { canvas.drawLine(x-7,y,x-2,y+5,ink); canvas.drawLine(x-2,y+5,x+7,y-6,ink) }
                        timerCard -> { canvas.drawCircle(x,y,8f,ink); canvas.drawLine(x,y-5,x,y,ink); canvas.drawLine(x,y,x+4,y+2,ink) }
                        else -> { canvas.drawRoundRect(x-8,y-7,x+8,y+7,3f,3f,ink); canvas.drawLine(x-7,y-2,x+7,y-2,ink) }
                    }
                    ink.style=Paint.Style.FILL
                }
                val iconWidth=if(icon) 26f else 0f
                val countWidth=if(listCard && available && w>=245 && !fullAction) 72f else 0f
                label(heading,edge+iconWidth,head*.52f,19f*scaleText,titleSpan-countWidth-iconWidth,fg,black)
                if(countWidth>0) {
                    capsule(edge+titleSpan-countWidth,head*.52f,countWidth-6,32f,2)
                    label(main,edge+titleSpan-countWidth,head*.52f,16f,countWidth-6,colors[3],bold,.65f,true)
                }
                val body=h-head-edge
                if(listCard && available) {
                    val rows=lines.drop(2)
                    val capacity=max(1,(body/((if(more) 27f else 29f)*scaleText)).toInt())
                    val count=min(rows.size,capacity)
                    val current=rows.indexOfFirst { it.startsWith("▸ ") }
                    val start=current.coerceIn(0,rows.size-count)
                    val step=min(62f,body/count.coerceAtLeast(1))
                    val track=if(agenda && w>=232) min(94f,span*.37f) else 0f
                    val tail=if(rows.size>count) 42f else 0f
                    val inset=track+14f
                    val rowSize=min(18f*scaleText,step*.56f)
                    for(i in 0 until count) {
                        val item=rows[start+i]
                        val selected=item.startsWith("▸ ")
                        val y=head+step*(i+.5f)
                        val fill=if(selected) 2 else if(tasks) 6 else 0
                        strip(edge*.65f,y,w-1.3f*edge,step-3,fill,i==0,i==count-1)
                        val text=colors[fill+1]
                        val badge=i==count-1 && rows.size>count
                        val clean=item.removePrefix("▸ ")
                        val parts=clean.split(" · ",limit=2)
                        if(track>0 && parts.size==2) label(parts.first(),edge+5,y,
                            min(14f*scaleText,step*.56f),track-3,text,bold,tabular=true,fit=false)
                        if(selected) {
                            ink.color=text
                            canvas.drawCircle(edge+track+6,y,3f,ink)
                        }
                        label(if(track>0 && parts.size==2) parts.last() else clean,edge+inset,y,
                            rowSize,span-inset-tail-4,text,bold,fit=false)
                        if(badge) label("Ещё ${rows.size-count}",w-edge-tail,y,12f,tail,text)
                    }
                } else {
                    val subtitle=lines.getOrNull(2)?.takeIf { it!=main && body>=50 }
                    val subject=lines.getOrNull(3)?.takeIf { timerCard && (body>=68 || w>=258 && body>=54) }
                    val split=w>=258 && timerCard && subject!=null
                    val left=if(split) span*.41f else span
                    val hero=if(split) body else if(subject!=null) body*.50f else if(subtitle!=null) body*.65f else body
                    if(timerCard && available) {
                        strip(edge*.7f,head+hero/2,left,hero-2,2,true,false)
                    }
                    val preferred=min(68f,hero*.68f)
                    if(timerCard && available) {
                        timerValue(value,unit,edge,head+hero*.5f,preferred,left-edge*.6f,colors[3])
                    } else {
                        label(main,edge,head+hero*.5f,preferred,left-edge*.6f,fg,black,.2f,true)
                    }
                    val dx=if(split) left+9 else 0f
                    val x=edge+dx
                    val size=span-dx
                    if(subtitle!=null) label(subtitle,x,head+body*(if(split) .20f else if(subject!=null) .62f else .82f),15f*scaleText,size,fg,bold,.65f,!split)
                    if(subject!=null) label(subject,x,head+body*(if(split) .49f else .86f),19f*scaleText,size,fg,black,.7f,!split)
                    if(split && lines.size>4) label(lines[4],x,head+body*.80f,15f*scaleText,size,fg)
                }
            }
            rv.setViewVisibility(R.id.countdown,View.GONE)
            rv.setViewVisibility(R.id.panel,View.VISIBLE)
            val description=lines.joinToString(". ")+(if(minsk) ". Время пар — по Минску" else "")
            rv.setContentDescription(R.id.card_art,
                if(refresh && !visible) "$description. ${indicator.label}" else description)
            fun openCard():PendingIntent {
                val intent=Intent(c,MainActivity::class.java).putExtra(route,key)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                return PendingIntent.getActivity(c,key.hashCode(),intent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            }
            val check=if(refresh) WidgetRefresh.pending(c,widgetId) else null
            refreshTarget=if(check==null) 0 else if(visible) R.id.refresh_target else R.id.panel
            rv.setOnClickPendingIntent(R.id.panel,if(!visible && check!=null) check else openCard())
            rv.setViewVisibility(R.id.refresh_target,if(visible) View.VISIBLE else View.GONE)
            rv.setViewVisibility(R.id.refresh,if(visible && !indicator.loading) View.VISIBLE else View.GONE)
            rv.setViewVisibility(R.id.refresh_progress,if(visible && indicator.loading) View.VISIBLE else View.GONE)
            if(visible && check!=null) {
                if(android.os.Build.VERSION.SDK_INT>=31) {
                    rv.setViewLayoutWidth(R.id.refresh_target,actionWidth,TypedValue.COMPLEX_UNIT_DIP)
                }
                rv.setTextViewTextSize(R.id.refresh,TypedValue.COMPLEX_UNIT_SP,if(fullAction) 13f else 24f)
                rv.setTextViewText(R.id.refresh,if(fullAction) actionText else indicator.glyph)
                rv.setTextColor(R.id.refresh,fg)
                rv.setProgressBar(R.id.refresh_progress,0,0,true)
                rv.setContentDescription(R.id.refresh_target,indicator.label)
                rv.setOnClickPendingIntent(R.id.refresh_target,check)
            }
            return rv
        }
    }
}
