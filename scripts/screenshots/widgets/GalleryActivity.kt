package eugggeneee.journal

import android.app.Activity
import android.appwidget.*
import android.content.ComponentName
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.util.Log
import android.view.Gravity
import android.view.WindowInsetsController
import android.widget.*
import org.json.JSONObject

// Only copied into the capture build. The regular providers deliver RemoteViews via Android.
class GalleryActivity : Activity() {
    private val host by lazy { AppWidgetHost(this, 1000) }
    override fun onCreate(state:Bundle?) {
        super.onCreate(state)
        val dark=intent.getStringExtra("mode")=="dark"
        val page=intent.getIntExtra("page",0)
        val keys=listOf(listOf("now","grades","next","tasks"),listOf("day","recent","note","finish"),
            listOf("tomorrow","deadline","limits","goal"),listOf("bell","add","addGrade","calendar"),
            List(4){"countdown"})[page]
        val data=JSONObject(assets.open("sample.json").bufferedReader().use { it.readText() })
        data.put("mode",if(dark) 2 else 1)
        getSharedPreferences("journal.widgets", MODE_PRIVATE).edit().putString("data",data.toString()).commit()
        val mgr=AppWidgetManager.getInstance(this)
        host.deleteHost()
        host.startListening()
        window.setDecorFitsSystemWindows(false)
        val root=FrameLayout(this)
        val colors=data.getJSONArray(if(dark)"dark" else "light")
        fun color(i:Int)=colors.getLong(i).toInt()
        root.background=GradientDrawable(GradientDrawable.Orientation.TL_BR,intArrayOf(color(4),color(0),color(2)))
        setContentView(root)
        val appearance=WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
        window.insetsController?.setSystemBarsAppearance(if(dark) 0 else appearance,appearance)
        val density=resources.displayMetrics.density
        fun dp(n:Int)=(n*density).toInt()
        val badge=TextView(this)
        badge.text=listOf("Сейчас","Сегодня","На неделе","Мой журнал","Отсчёт дня")[page]
        badge.setTextColor(color(5))
        badge.textSize=30f
        badge.typeface=android.graphics.Typeface.DEFAULT_BOLD
        root.addView(badge,FrameLayout.LayoutParams(-1,dp(54)).apply {leftMargin=dp(25);topMargin=dp(77)})
        val ids=mutableListOf<Int>()
        for ((i,key) in keys.withIndex()) {
            val width=if(i==1||i==2) 176 else 370
            val locked=page==4 && i>=2
            val height=if(locked) 84 else if(i==1||i==2) 176 else 212
            val options=Bundle().apply {
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,width)
                putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH,width)
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,height)
                putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,height)
                putInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY,if(locked) AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD else AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN)
            }
            val id=host.allocateAppWidgetId()
            val provider=ComponentName(this,providers.entries.first{it.value==key}.key)
            check(mgr.bindAppWidgetIdIfAllowed(id,provider,options))
            ids.add(id)
            val view=host.createView(this,id,mgr.getAppWidgetInfo(id))
            view.setPadding(0,0,0,0)
            root.addView(view,FrameLayout.LayoutParams(dp(width),dp(height)).apply {
                leftMargin=dp(if(i==2)215 else 21)
                topMargin=dp(if(page==4 && i==2) 443 else listOf(160,396,396,596)[i])
            })
        }
        if(page==4) {
            val caption=TextView(this)
            caption.text="Экран блокировки"
            caption.setTextColor(color(1))
            caption.textSize=18f
            caption.gravity=Gravity.CENTER
            root.addView(caption,FrameLayout.LayoutParams(dp(370),dp(54)).apply {leftMargin=dp(21);topMargin=dp(699)})
        }
        Widgets.refresh(this)
        root.postDelayed({
            check(ids.size==4)
            Log.i("JournalCapture","READY $page $keys")
        },1200)
    }
    override fun onDestroy() {
        host.stopListening()
        super.onDestroy()
    }
}
