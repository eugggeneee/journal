package eugggeneee.journal

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.*
import android.content.*
import android.content.res.Configuration
import android.graphics.*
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
import kotlin.math.*

open class JournalProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        Widgets.refresh(context)
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) =
        Widgets.refresh(context)
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == "journal.tick") Widgets.refresh(context)
        else super.onReceive(context, intent)
    }
}

object Widgets {
    private const val route = "journal.widget"
    private fun prefs(c: Context) = c.getSharedPreferences("journal.widgets", Context.MODE_PRIVATE)

    fun bind(activity: MainActivity, engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "eugggeneee.journal/widgets")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sync" -> {
                        prefs(activity).edit().putString("data", call.arguments as String).apply()
                        result.success(runCatching { refresh(activity); true }.getOrDefault(false))
                    }
                    "open" -> {
                        val key = activity.intent?.getStringExtra(route)
                        activity.intent?.removeExtra(route)
                        result.success(key?.takeIf { it in providers.values })
                    }
                    else -> result.notImplemented()
                }
            }
    }

    fun refresh(c: Context) {
        val mgr = AppWidgetManager.getInstance(c)
        val data = JSONObject(prefs(c).getString("data", null) ?: "{}")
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
        val config = c.resources.configuration
        val dark = when (data.optInt("mode")) {
            1 -> false
            2 -> true
            else -> (config.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        }
        val palette = data.optJSONArray(if (dark) "dark" else "light")
        var active = false
        for ((provider, key) in providers) {
            for (id in mgr.getAppWidgetIds(ComponentName(c, provider))) {
                active = true
                val options = mgr.getAppWidgetOptions(id)
                val locked = options.getInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY) and
                    AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD != 0
                val hidden = locked && key !in listOf("bell", "finish", "deadline", "add", "addGrade")
                val card = frame?.optJSONObject("cards")?.optJSONArray(key)
                val lines = when {
                    hidden -> listOf("Journal", "•••", "Разблокируйте")
                    key == "add" -> listOf("Задание", "+", "Добавить")
                    key == "addGrade" -> listOf("Отметка", "+", "Добавить")
                    card == null -> listOf("Journal", "↗", "Откройте приложение")
                    else -> List(if (locked) min(3, card.length()) else card.length()) { card.getString(it) }
                }
                val colors = IntArray(8) { palette?.optLong(it)?.toInt() ?: if (it%2 == 0) Color.LTGRAY else Color.BLACK }
                val timer = if (!hidden && (key == "bell" || key == "now")) frame?.optLong("until") ?: 0L else 0L
                fun view(width: Int, height: Int): RemoteViews {
                    val renderer = Panel(width.coerceIn(44,540),height.coerceIn(44,660),colors)
                    return renderer.draw(c,key,lines,data.optBoolean("art",true),timer)
                }
                val portrait = view(options.getInt("appWidgetMinWidth",160),options.getInt("appWidgetMaxHeight",140))
                val landscape = view(options.getInt("appWidgetMaxWidth",180),options.getInt("appWidgetMinHeight",110))
                mgr.updateAppWidget(id,RemoteViews(landscape,portrait))
            }
        }
        val alarm = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val tick = PendingIntent.getBroadcast(c,0,Intent(c,JournalNow::class.java).setAction("journal.tick"),PendingIntent.FLAG_IMMUTABLE)
        if (active && next > now) alarm.set(AlarmManager.RTC, next, tick) else alarm.cancel(tick)
    }

    private class Panel(width: Int,height: Int,val colors: IntArray) {
        val w = width.toFloat()
        val h = height.toFloat()
        val scale = min(2.5f, sqrt(165000f / (w*h)))
        val image = Bitmap.createBitmap((w*scale).toInt(),(h*scale).toInt(),Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image).apply { scale(scale,scale) }
        val ink = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { typeface=Typeface.create("sans-serif", Typeface.BOLD) }
        val pad = min(18f,min(w,h)*.15f)
        fun text(s:String,x:Float,y:Float,size:Float,maxWidth:Float,color:Int) {
            ink.color=color
            ink.textSize=size
            val label=TextUtils.ellipsize(s,ink,maxWidth.coerceAtLeast(1f),TextUtils.TruncateAt.END)
            canvas.drawText(label.toString(),x,y,ink)
        }
        fun flower(x:Float,y:Float,r:Float,key:String) {
            canvas.save()
            canvas.translate(x,y)
            canvas.rotate(13f)
            ink.color=colors[2]
            for (j in 0..9) {
                canvas.rotate(36f)
                canvas.drawCircle(0f,-r*.65f,r*.35f,ink)
            }
            canvas.drawCircle(0f,0f,r*.78f,ink)
            ink.color=colors[3]
            ink.strokeWidth=r*.1f
            ink.strokeCap=Paint.Cap.ROUND
            if (key in listOf("now","bell","finish","next","deadline")) {
                canvas.drawCircle(0f,0f,r*.55f,ink)
                canvas.drawLine(-r*.53f,-r*.43f,-r*.33f,-r*.6f,ink)
                canvas.drawLine(r*.53f,-r*.43f,r*.33f,-r*.6f,ink)
                ink.color=colors[2]
                canvas.drawLine(0f,0f,-r*.18f,-r*.24f,ink)
                canvas.drawLine(0f,0f,r*.28f,-r*.27f,ink)
            } else if (key in listOf("tasks","note","add","day","tomorrow")) {
                canvas.drawRoundRect(-r*.35f,-r*.49f,r*.35f,r*.49f,4f,4f,ink)
                ink.color=colors[2]
                for (j in -1..1) canvas.drawLine(-r*.16f,r*.2f*j,r*.16f,r*.2f*j,ink)
            } else {
                val path=Path()
                for(j in 0..9) {
                    val a=j*PI/5-PI/2
                    val len=r*if(j%2==0) .59f else .29f
                    val u=cos(a).toFloat()*len
                    val v=sin(a).toFloat()*len
                    if(j==0) path.moveTo(u,v) else path.lineTo(u,v)
                }
                canvas.drawPath(path,ink)
            }
            canvas.restore()
        }

        fun draw(c:Context,key:String,lines:List<String>,art:Boolean,timer:Long):RemoteViews {
            val rv=RemoteViews(c.packageName,R.layout.journal_widget)
            val role=when(key) {
                "grades","calendar","recent","addGrade" -> 2
                "tasks","goal","note","deadline","add" -> 4
                "day","tomorrow","limits" -> 6
                else -> 0
            }
            val fg=colors[role+1]
            val radius=min(30f,min(w,h)*.46f)
            ink.color=colors[role]
            canvas.drawRoundRect(0f,0f,w,h,radius,radius,ink)
            val list = key in listOf("day","tasks","tomorrow","calendar","note") &&
                w>=205 && h>=122 && lines.size>3 && lines[1]!="•••"
            val compact = w<104 || h<90
            if(list) {
                val offset=if(key=="tasks" || key=="calendar") 3 else 2
                val count=min(lines.size-offset,((h-58)/35).toInt()).coerceAtLeast(1)
                val step=min(50f,(h-61)/count)
                text(lines[0],pad,35f,19f,w-125,fg)
                ink.color=colors[2]
                val pill=if(lines[1].length>3) 87f else 49f
                canvas.drawRoundRect(w-pad-pill,12f,w-pad,44f,16f,16f,ink)
                val length=lines[1].length
                text(lines[1],w-pad-pill/2-length*4.7f,34f,16f,pill,colors[3])
                for(i in 0 until count){
                    val label=lines[offset+i]
                    val selected=label.startsWith("▸")
                    val y=52+i*step
                    ink.color=colors[if(selected) 2 else 0]
                    canvas.drawRoundRect(12f,y,w-12,y+step-4,15f,15f,ink)
                    text(label,24f,y+step/2+3,min(16f,w*.049f),w-47,colors[if(selected) 3 else 1])
                }
                rv.setViewVisibility(R.id.countdown,View.GONE)
            } else if(compact && key.startsWith("add")){
                flower(w/2,h/2,min(w,h)*.43f,key)
                rv.setViewVisibility(R.id.countdown,View.GONE)
            } else {
                val rows=if(w<104) 0 else min((lines.size-3).coerceAtLeast(0),((h-121)/37).toInt().coerceAtLeast(0))
                val top=h-rows*37
                val tiny=compact
                val available=w-2*pad
                val icon=if (art && w>=204 && !tiny) min(47f,min(top*.31f,w*.135f)) else 0f
                if(icon>0) flower(w-pad-icon,top*.49f,icon,key)
                val span=available-icon*2.15f
                val y=if(tiny && w>=185) top*.85f else if (tiny) top*.67f else top*.63f
                val time=timer>System.currentTimeMillis() && w>=125 && android.os.Build.VERSION.SDK_INT>=24
                if(tiny && w>=185 && !time){
                    text(lines[0],pad,top*.38f,min(14f,top*.24f),span,fg)
                } else if(!tiny) {
                    text(lines[0],pad,top*.24f,min(19f,top*.15f),span,fg)
                    text(lines[2],pad,top*.87f,min(16f,top*.13f),available,fg)
                }
                if(time) {
                    val base=SystemClock.elapsedRealtime()+timer-System.currentTimeMillis()
                    rv.setChronometerCountDown(R.id.countdown,true)
                    rv.setChronometer(R.id.countdown,base,null,true)
                    rv.setTextColor(R.id.countdown,fg)
                    rv.setTextViewTextSize(R.id.countdown,TypedValue.COMPLEX_UNIT_DIP,min(top*.36f,span/4.5f))
                    val density=c.resources.displayMetrics.density
                    rv.setViewPadding(R.id.countdown,(pad*density).toInt(),0,0,(rows*37*density).toInt())
                } else {
                    val size=min(min(64f,if(tiny && w>=185) top*.41f else top*.46f),span/(max(1,lines[1].length)*.66f))
                    if(art && !tiny && key in listOf("next","grades","recent","goal","limits","addGrade","add")){
                        ink.typeface=Typeface.create("sans-serif-black",Typeface.NORMAL)
                        if (w<204 && lines[1].length<=2) flower(w-35f,top*.53f,24f,key)
                    }
                    text(lines[1],pad,y,size,span,fg)
                }
                rv.setViewVisibility(R.id.countdown,if(time) View.VISIBLE else View.GONE)
                for(j in 0 until rows) {
                    val offset=top+j*37
                    ink.color=colors[0]
                    canvas.drawRoundRect(10f,offset-6,w-10,offset+27,15f,15f,ink)
                    text(lines[3+j],19f,offset+16,14f,w-38,colors[1])
                }
            }
            rv.setImageViewBitmap(R.id.card_art,image)
            rv.setContentDescription(R.id.card_art,lines.joinToString(". "))
            val intent=Intent(c,MainActivity::class.java).putExtra(route,key)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            rv.setOnClickPendingIntent(R.id.panel,PendingIntent.getActivity(c,key.hashCode(),intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            return rv
        }
    }
}
