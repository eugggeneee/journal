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
    private const val route = "journal.widget"
    private fun prefs(c: Context) = c.getSharedPreferences("journal.widgets", Context.MODE_PRIVATE)

    // Rendering both orientations and themes must not stall Flutter or race a timer update.
    private val worker = Executors.newSingleThreadExecutor()

    fun enqueue(context: Context, previousFrame: Long = -1L, complete: (Boolean) -> Unit) {
        val app = context.applicationContext
        worker.execute {
            complete(runCatching { refresh(app,previousFrame); true }.getOrDefault(false))
        }
    }

    fun bind(activity: MainActivity, engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "eugggeneee.journal/widgets")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sync" -> {
                        prefs(activity).edit().putString("data", call.arguments as String).apply()
                        enqueue(activity) { result.success(it) }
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

    private fun refresh(c: Context, previousFrame: Long) {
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
            val palette = data.optJSONArray(if (night) "dark" else "light")
            return IntArray(8) { palette?.optLong(it)?.toInt() ?: if (it%2 == 0) Color.LTGRAY else Color.BLACK }
        }
        // Android 12+ resolves the pair whenever the launcher reapplies the RemoteViews.
        val adaptive = android.os.Build.VERSION.SDK_INT >= 31 && data.optInt("mode") == 0
        val primary = colors(!adaptive && dark)
        val night = if (adaptive) colors(true) else null
        var active = false
        for ((provider, key) in providers) {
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
                val card = frame?.optJSONObject("cards")?.optJSONArray(key)
                val until=frame?.optLong("until") ?: 0L
                val cardLines = when {
                    key=="countdown" && card!=null && until>now -> {
                        val left=(until-now+59999)/60000
                        val value=if(left>60) "${left/60}:${(left%60).toString().padStart(2,'0')}" else "$left"
                        val minute=(now/60000+1)*60000
                        next=if(next>now) min(next,minute) else minute
                        listOf(card.getString(0),value,card.getString(2))
                    }
                    key == "add" -> listOf("Задание", "+", "Добавить")
                    key == "addGrade" -> listOf("Отметка", "+", "Добавить")
                    card == null -> listOf("Journal", "↗", "Откройте приложение")
                    else -> List(card.length()) { card.getString(it) }
                }
                // Никогда не передаём имена предметов и кабинеты в описание на экране блокировки.
                val lines = if (locked) cardLines.take(2) else cardLines
                val timer = if (key == "bell" || key == "now") frame?.optLong("until") ?: 0L else 0L
                val dm=c.resources.displayMetrics
                val budget=dm.widthPixels.toFloat()*dm.heightPixels*(if(adaptive) .34f else .68f)
                fun view(width: Int, height: Int): RemoteViews {
                    fun panel(palette: IntArray) =
                        Panel(width.coerceIn(44,540),height.coerceIn(44,660),palette,budget,dm.density)
                    val day = panel(primary)
                    val art = data.optBoolean("art",true)
                    val digitsOnly = data.optBoolean("digitsOnly",false)
                    val result = day.draw(c,key,lines,art,timer,locked,digitsOnly)
                    if (android.os.Build.VERSION.SDK_INT >= 31 && night != null) {
                        val darkPanel = panel(night)
                        darkPanel.draw(c,key,lines,art,timer,locked,digitsOnly)
                        result.setIcon(R.id.card_art,"setImageIcon",
                            Icon.createWithBitmap(day.image),Icon.createWithBitmap(darkPanel.image))
                        result.setColorInt(R.id.countdown,"setTextColor",day.foreground,darkPanel.foreground)
                    } else {
                        result.setImageViewBitmap(R.id.card_art,day.image)
                    }
                    return result
                }
                val portrait = view(options.getInt("appWidgetMinWidth",160),options.getInt("appWidgetMaxHeight",140))
                val landscape = view(options.getInt("appWidgetMaxWidth",180),options.getInt("appWidgetMinHeight",110))
                mgr.updateAppWidget(id,RemoteViews(landscape,portrait))
            }
        }
        val alarm = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(c,JournalNow::class.java).setAction("journal.tick").putExtra("frame",currentFrame)
        val tick = PendingIntent.getBroadcast(c,0,intent,PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        when {
            !active || next<=now -> alarm.cancel(tick)
            android.os.Build.VERSION.SDK_INT<31 || alarm.canScheduleExactAlarms() ->
                alarm.setExact(AlarmManager.RTC,next,tick)
            else -> alarm.set(AlarmManager.RTC,next,tick)
        }
    }

    private var drawings: JSONObject? = null
    private var digits: Typeface? = null
    private class Panel(width: Int,height: Int,val colors: IntArray, budget: Float, density: Float) {
        val w = width.toFloat()
        val h = height.toFloat()
        // The binder limit applies to both orientations together (1.5 screens).
        val scale = min(max(density, 3f), sqrt(budget / (w*h)))
        val image = Bitmap.createBitmap((w*scale).toInt(),(h*scale).toInt(),Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image).apply { scale(scale,scale) }
        val ink = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        var foreground = Color.BLACK
        val bold=Typeface.create("sans-serif",Typeface.BOLD)
        val black=Typeface.create("sans-serif-black",Typeface.NORMAL)
        val pad=min(24f,min(w,h)*.123f)

        fun label(s:String,x:Float,mid:Float,size:Float,span:Float,color:Int,
                  face:Typeface=bold, floor:Float=.68f, center:Boolean=false):Float {
            ink.typeface=face
            ink.color=color
            ink.textSize=size
            ink.textSize=size*((span-2f)/ink.measureText(s).coerceAtLeast(1f)).coerceIn(floor,1f)
            if (ink.measureText(s)>span && ink.textSize>10f) {
                ink.textSize=max(10f,ink.textSize*(span-2f)/ink.measureText(s))
            }
            val shown=TextUtils.ellipsize(s,ink,span.coerceAtLeast(1f),TextUtils.TruncateAt.END).toString()
            val bounds=Rect()
            ink.getTextBounds(shown,0,shown.length,bounds)
            val left = if (center) x+(span-ink.measureText(shown))/2 else x
            canvas.drawText(shown,left,mid-bounds.exactCenterY(),ink)
            return ink.measureText(shown)
        }

        fun capsule(x:Float,mid:Float,width:Float,height:Float,index:Int) {
            ink.color=colors[index]
            canvas.drawRoundRect(x,mid-height/2,x+width,mid+height/2,height/2,height/2,ink)
        }

        fun art(c:Context,key:String,x:Float,y:Float,side:Float) {
            val library=drawings ?: JSONObject(c.assets.open("journal-art.json").bufferedReader().use { it.readText() })
                .also { drawings=it }
            val items=library.getJSONArray(key)
            canvas.save()
            canvas.translate(x,y)
            canvas.scale(side/120,side/120)
            for(i in 0 until items.length()){
                val a=items.getJSONArray(i)
                fun v(n:Int)=a.getDouble(n).toFloat()
                ink.color=colors[a.getInt(0)]
                val line=v(1)
                if(line<0) {
                    canvas.drawOval(v(2)-v(4),v(3)-v(5),v(2)+v(4),v(3)+v(5),ink)
                } else {
                    val path=Path()
                    path.moveTo(v(2),v(3))
                    for(j in 4 until a.length() step 2) path.lineTo(v(j),v(j+1))
                    if(line==0f) path.close() else {
                        ink.style=Paint.Style.STROKE
                        ink.strokeWidth=line
                    }
                    canvas.drawPath(path,ink)
                    ink.style=Paint.Style.FILL
                }
            }
            canvas.restore()
        }

        // Высота строк зависит от числа занятий. На низкой широкой карточке
        // читаем сначала левую колонку, затем правую.
        fun agenda(c:Context,key:String,lines:List<String>,offset:Int,showArt:Boolean,fg:Int,accent:Int) {
            val count=lines.size-offset
            val columns=if (w>=300 && count>=5 && h<148) 2 else 1
            val rows=(count+columns-1)/columns
            val inset=min(w*.08f, min(18f,h*.09f))
            val header=min(70f,h*(if(showArt) .25f else .21f))
            val step=min(58f,(h-header-inset*.7f)/rows)
            val start=(h-header-inset*.7f-step*rows)/2
            val side=if(showArt) min(header*.94f,w*.2f) else 0f
            if (side>0) art(c,key,inset,start+(header-side)/2,side)
            label(lines[0]+"  ·  "+lines[1],inset+side,start+header/2,
                min(23f,header*.59f),w-2*inset-side,fg,black,center=!showArt)
            val col=(w-inset*2)/columns
            for (i in 0 until count) {
                val line=lines[offset+i]
                val selected=line.startsWith("▸ ")
                val y=start+header+(i%rows+.5f)*step
                val x=inset+(i/rows)*col
                val gap=min(4f,step*.12f)
                val inner=min(11f,col*.055f)
                if (selected || step>=24) {
                    capsule(x+gap/2,y,col-gap,step-gap,if(selected) accent else 0)
                }
                val color=if(selected) colors[accent+1] else if(step>=24) colors[1] else fg
                label(line.removePrefix("▸ "),x+inner,y,min(20f,step*.69f),col-inner*2,
                    color,if(selected) black else bold)
            }
        }

        fun draw(c:Context,key:String,lines:List<String>,showArt:Boolean,timer:Long,
                 locked:Boolean,digitsOnly:Boolean):RemoteViews {
            val rv=RemoteViews(c.packageName,R.layout.journal_widget)
            val role=when(key) {
                "grades","calendar","recent","addGrade","bell" -> 2
                "tasks","goal","note","deadline","add","dueTomorrow","overdue" -> 4
                "day","tomorrow","remaining","limits" -> 6
                else -> 0
            }
            val fg=if(locked) Color.WHITE else colors[role+1]
            foreground=fg
            val accent=if(role==2) 0 else 2
            val radius=min(42f,min(w,h)*.23f)
            ink.color=colors[role]
            if (!locked) canvas.drawRoundRect(0f,0f,w,h,radius,radius,ink)
            canvas.clipPath(Path().apply { addRoundRect(0f,0f,w,h,radius,radius,Path.Direction.CW) })
            val compact=w<115 || h<94
            val wide=w>=216 && w/h>1.18
            val countdown=key=="countdown" && lines[1].firstOrNull()?.isDigit()==true
            val offset=if(key in listOf("day","tomorrow","note")) 2 else 3
            val timetable=key in listOf("day","tomorrow","remaining") && lines.size>offset &&
                (lines.size>3 || lines[2].contains(" · "))
            val list=!locked && !timetable && key in listOf("tasks","deadline","dueTomorrow","overdue","calendar","note") &&
                w>=152 && h>=112 && lines.size>3
            val rowCount=min((lines.size-offset).coerceAtLeast(0),
                if(locked || timetable) 0 else if(list) ((h-45)/23).toInt() else if(h>=235 && w>=172) ((h-155)/39).toInt() else 0)
            val step=if(rowCount==0) 0f else min(if(list) 55f else 42f,(h-(if(list) 58 else 164))/rowCount)
            val top=h-step*rowCount
            val span=w-2*pad
            val live=timer>System.currentTimeMillis() && w>=125 && android.os.Build.VERSION.SDK_INT>=24
            val centered=!showArt
            if (locked) {
                val title=!digitsOnly && h>=64
                if (title) label(lines[0],pad,h*.19f,min(h*.21f,19f),span,fg,black,center=true)
                if (live) {
                    val base=SystemClock.elapsedRealtime()+timer-System.currentTimeMillis()
                    rv.setChronometerCountDown(R.id.countdown,true)
                    rv.setChronometer(R.id.countdown,base,null,true)
                    rv.setTextColor(R.id.countdown,fg)
                    rv.setTextViewTextSize(R.id.countdown,TypedValue.COMPLEX_UNIT_DIP,
                        min(h*(if(title) .54f else .77f),span/(if(timer-System.currentTimeMillis()>=3600000) 4.1f else 3f)))
                    rv.setViewPadding(R.id.countdown,0,if(title) (h*.25f*c.resources.displayMetrics.density).toInt() else 0,0,0)
                } else label(lines[1],pad,h*(if(title) .61f else .50f),h*(if(title) .61f else .79f),
                    span,fg,black,.1f,true)
            } else if (timetable) {
                agenda(c,key,lines,offset,showArt,fg,accent)
            } else if (list) {
                val side=if(showArt) min(top*.83f,64f) else 0f
                val mid=top*.5f
                if(showArt) art(c,key,pad*.6f,mid-side/2,side)
                val size=min(23f,top*.34f)
                val chip=min(span*.33f,if(lines[1].length>3) 84f else 49f)
                capsule(w-pad-chip,mid,chip,size*1.65f,accent)
                label(lines[1],w-pad-chip,mid,size,chip,colors[accent+1],black,center=true)
                label(lines[0],pad+side,mid,size,span-side-chip-6,fg,black)
            } else if(compact && key.startsWith("add")){
                val side=min(w,h)*.94f
                if(showArt) art(c,key,(w-side)/2,(h-side)/2,side)
                else label("+",0f,h/2,side*.88f,w,fg,black,center=true)
            } else {
                val short=lines[1].length<=3 && !live
                val side=when {
                    !showArt -> 0f
                    countdown && compact && w>=165 -> min(h*.92f,w*.34f)
                    compact -> 0f
                    wide -> min(top*.9f,w*.43f)
                    short -> min(top*.46f,w*.45f)
                    else -> min(top*.27f,w*.26f)
                }
                val corner=!wide && !short && !compact
                if(side>0) art(c,key,w-pad*.38f-side,if(corner) pad*.25f else top*.49f-side/2,side)
                val midSpan=span-if(corner) 0f else max(0f,side-pad*.45f)
                val titleSpan=span-if(!wide && short) 0f else max(0f,side-pad*.42f)
                val tiny=compact && (w<135 || h<56)
                if(!tiny) {
                    val title=if(!wide && lines[1]!="•••") when(lines[0]){
                        "Последняя отметка" -> "Отметка"
                        "Пометки на сегодня" -> "Пометки"
                        "Средний балл" -> "Средний"
                        else -> lines[0]
                    } else lines[0]
                    label(title,pad,top*(if(compact) .27f else .185f),
                        min(23f,top*(if(compact) .24f else .137f)),titleSpan,fg,center=centered)
                }
                if(!compact) {
                    val chipHeight=min(36f,top*.205f)
                    val font=chipHeight*.49f
                    val limit=if(wide) midSpan+side*.25f else span
                    ink.typeface=bold
                    ink.textSize=font
                    val chip=min(limit,ink.measureText(lines[2])+22)
                    val left=if(centered) (w-chip)/2 else pad
                    capsule(left,top*.828f,chip,chipHeight,accent)
                    label(lines[2],left+8,top*.828f,font,chip-16,colors[accent+1],bold,.57f,true)
                }
                if(live) {
                    val base=SystemClock.elapsedRealtime()+timer-System.currentTimeMillis()
                    rv.setChronometerCountDown(R.id.countdown,true)
                    rv.setChronometer(R.id.countdown,base,null,true)
                    rv.setTextColor(R.id.countdown,fg)
                    rv.setTextViewTextSize(R.id.countdown,TypedValue.COMPLEX_UNIT_DIP,
                        min(top*.36f,midSpan/(if(timer-System.currentTimeMillis()>=3600000) 3.9f else 2.95f)))
                    val d=c.resources.displayMetrics.density
                    rv.setViewPadding(R.id.countdown,(pad*d).toInt(),if(compact && !tiny) (h*.33f*d).toInt() else 0,(max(pad,w-pad-midSpan)*d).toInt(),(rowCount*step*d).toInt())
                } else {
                    val unit=countdown && !lines[1].contains(':') && midSpan>=106
                    val face=if(countdown) digits ?: Typeface.createFromAsset(c.assets,"JournalTimerDigits-Regular.ttf")
                        .also { digits=it } else black
                    val mid=if(compact && !tiny) top*.67f else top*.50f
                    val size=top*(if(tiny) .72f else if(compact) .47f else if(countdown) .49f else .45f)
                    val available=midSpan-if(unit) 37f else 0f
                    ink.typeface=face
                    ink.textSize=size
                    val left=pad+if(centered) max(0f,available-ink.measureText(lines[1]))/2 else 0f
                    val length=label(lines[1],left,mid,size,available,fg,face,.1f)
                    if(unit) label("мин",left+length+4,mid+min(size*.17f,17f),15f,33f,fg)
                }
            }
            rv.setViewVisibility(R.id.countdown,if(live) View.VISIBLE else View.GONE)
            for(i in 0 until rowCount) {
                val item=lines[offset+i]
                val selected=item.startsWith("▸")
                val y=top+(i+.5f)*step-7f
                val fill=if(selected) 2 else if(role==0) 6 else 0
                capsule(pad*.59f,y,w-pad*1.18f,step-4,fill)
                val dot=if(selected) 4 else 2
                ink.color=colors[dot]
                canvas.drawCircle(pad+5,y,if(selected) 5f else 3f,ink)
                label(item.removePrefix("▸ "),pad+18,y,min(18f,step*.42f),span-19,colors[fill+1])
            }
            rv.setViewVisibility(R.id.panel,View.VISIBLE)
            rv.setContentDescription(R.id.card_art,lines.joinToString(". "))
            val intent=Intent(c,MainActivity::class.java).putExtra(route,key)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            rv.setOnClickPendingIntent(R.id.panel,PendingIntent.getActivity(c,key.hashCode(),intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            return rv
        }
    }
}
