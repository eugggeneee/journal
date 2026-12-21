package eugggeneee.journal

import android.app.Activity
import android.appwidget.*
import android.content.ComponentName
import android.graphics.*
import android.os.Bundle
import android.view.View
import android.widget.FrameLayout
import org.json.JSONObject
import java.io.File

// Debug-only host. Never merged into the release manifest.
class Probe : Activity() {
    private val host by lazy { AppWidgetHost(this, 120) }
    private val manager by lazy { AppWidgetManager.getInstance(this) }
    private val root by lazy { FrameLayout(this) }
    private val out by lazy { File(filesDir,"shots").apply { mkdirs() } }
    private val light = intArrayOf(0xfff6efff.toInt(),0xff24202c.toInt(),0xff53348c.toInt(),Color.WHITE,
        0xffc3ece2.toInt(),0xff082821.toInt(),0xffe5e0fc.toInt(),0xff261844.toInt())
    private val dark = intArrayOf(0xff211b2b.toInt(),Color.WHITE,0xffd1bcff.toInt(),0xff311060.toInt(),
        0xff205048.toInt(),Color.WHITE,0xff302547.toInt(),Color.WHITE)
    private val cases by lazy { JSONObject(assets.open("cases.json").bufferedReader().use { it.readText() }) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(root)
        val frame = JSONObject().put("at",1).put("until",0).put("cards",cases.getJSONObject("7"))
        val snapshot = JSONObject().put("personal",false).put("rooms",true)
            .put("light",org.json.JSONArray(light.toList())).put("dark",org.json.JSONArray(dark.toList()))
            .put("frames",org.json.JSONArray().put(frame))
        check(Widgets.accepts(this,snapshot.toString()))
        check(!Widgets.accepts(this,JSONObject(snapshot.toString()).put("personal",true).toString()))
        getSharedPreferences("journal.widgets",MODE_PRIVATE).edit().putString("data",snapshot.toString()).apply()
        host.startListening()
        val pins = File(filesDir,"pins.txt").readText().split(" ").map { it.toInt() }
        val names = listOf("JournalDay","JournalNow","JournalGrades")
        pins.forEachIndexed { index,id ->
            val info = checkNotNull(manager.getAppWidgetInfo(id))
            check(info.provider.shortClassName == "."+names[index])
            check(((info.widgetFeatures and AppWidgetProviderInfo.WIDGET_FEATURE_HIDE_FROM_PICKER)!=0) == (index!=0))
        }
        bind(pins.first())
    }

    private fun bind(id:Int) {
        val view = host.createView(this,id,manager.getAppWidgetInfo(id))
        val density = resources.displayMetrics.density
        root.addView(view,FrameLayout.LayoutParams((310*density).toInt(),(300*density).toInt()))
        view.updateAppWidgetSize(Bundle(),310,300,310,300)
        Widgets.enqueue(this) { ok ->
            check(ok)
            root.postDelayed({
                val label = view.findViewById<View>(R.id.card_art)?.contentDescription.toString()
                check(label.contains("Сегодня")) { label }
                check(view.findViewById<View>(R.id.refresh_target).isShown)
                save(view,"host-day")
                repeat(2) {
                    val timer = host.allocateAppWidgetId()
                    check(manager.bindAppWidgetIdIfAllowed(timer,ComponentName(this,JournalCountdown::class.java)))
                }
                Widgets.enqueue(this,previousFrame=1L) { success ->
                    check(success)
                    val metrics = File(filesDir,"renders.txt").readText()
                    val (hits,misses)=metrics.split(" ").map { it.toInt() }
                    check(hits>=2 && misses in 1..2 && hits+misses==6) { metrics }
                    root.post { fixtures(id) }
                }
            },1800)
        }
    }

    private fun save(v:View, name:String) {
        val bitmap=Bitmap.createBitmap(v.width,v.height,Bitmap.Config.ARGB_8888)
        v.draw(Canvas(bitmap))
        File(out,"$name.png").outputStream().use { check(bitmap.compress(Bitmap.CompressFormat.PNG,100,it)) }
        bitmap.recycle()
    }

    private fun fixtures(id:Int) {
        val jobs=ArrayDeque<() -> Unit>()
        for(state in cases.keys()) {
            if (state=="tinted") continue // WidgetKit rendering mode only
            val cards=cases.getJSONObject(state)
            for(key in cards.keys()) {
                if(state !in listOf("7","0") && key !in cases.getJSONObject("Нет сети").keys().asSequence().toSet()) continue
                val card=cards.getJSONArray(key)
                val lines=List(card.length()) { card.getString(it) }
                for((w,h) in listOf(96 to 80,180 to 160,320 to 300,400 to 148)) {
                    for(night in listOf(false,true)) jobs.add {
                        val panel=Widgets.Panel(w,h,if(night) dark else light,400000f,1f)
                        val indicator = when(state) {
                            "offline" -> WidgetRefresh.Indicator("!","Не удалось проверить расписание")
                            "loading" -> WidgetRefresh.Indicator("↻","Обновляем",true)
                            "updated" -> WidgetRefresh.Indicator("✓","Обновлено")
                            "unchanged" -> WidgetRefresh.Indicator("✓","Расписание без изменений")
                            else -> WidgetRefresh.Idle
                        }
                        val rv=panel.draw(this,id,key,lines,true,0,false,false,night,indicator)
                        rv.setImageViewBitmap(R.id.card_art,panel.image)
                        fun capture(content:View,prefix:String) {
                        val scale=resources.displayMetrics.density
                        fun exact(n:Int)=View.MeasureSpec.makeMeasureSpec((n*scale).toInt(),View.MeasureSpec.EXACTLY)
                        content.measure(exact(w),exact(h))
                        content.layout(0,0,content.measuredWidth,content.measuredHeight)
                        val label=content.findViewById<View>(R.id.card_art).contentDescription.toString()
                        check(label.contains(lines[0]))
                        if(prefix=="fixture") {
                            val button=content.findViewById<View>(R.id.refresh_target)
                            val expected=w>=154 && key!="tasks" && "Выберите группу" !in lines
                            check((button.visibility==View.VISIBLE)==expected)
                            if(expected) {
                                check(button.hasOnClickListeners())
                                check(button.width+1>=48*scale && button.height+1>=48*scale)
                            }
                            check(content.hasOnClickListeners())
                            check(lines[1] !in listOf("—","–","-",""))
                        }
                        save(content,"$prefix-$key-$state-$w-$night")
                        }
                        capture(rv.apply(this,root),"fixture")
                        if(key in setOf("countdown","bell","finish","first","remaining","day","tomorrow") && w in setOf(96,180)) {
                            val lock=Widgets.Panel(w,h,if(night) dark else light,400000f,1f)
                            val safe=lock.draw(this,id,key,lines.take(2),false,0,true,night,false,WidgetRefresh.Idle)
                            safe.setImageViewBitmap(R.id.card_art,lock.image)
                            val locked=safe.apply(this,root)
                            check(locked.findViewById<View>(R.id.refresh_target).visibility==View.GONE)
                            val summary=locked.findViewById<View>(R.id.card_art).contentDescription.toString()
                            check(summary==lines.take(2).joinToString(". ")+
                                (if(java.util.TimeZone.getDefault().id=="Europe/Minsk") "" else ". Время пар — по Минску"))
                            capture(locked,"lock")
                        }
                        if(state=="7") {
                            val old=Widgets.LegacyPanel(w,h,if(night) dark else light,400000f,1f)
                            val before=old.draw(this,id,key,lines,true,0,false,false,night,WidgetRefresh.Idle)
                            before.setImageViewBitmap(R.id.card_art,old.image)
                            capture(before.apply(this,root),"baseline")
                        }
                    }
                }
            }
        }
        fun step() {
            if(jobs.isEmpty()) {
                File(out,"done.txt").writeText(out.listFiles()!!.size.toString())
            } else {
                jobs.removeFirst().invoke()
                root.post { step() }
            }
        }
        step()
    }
}
