package eugggeneee.journal

import android.app.Activity
import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.os.Bundle
import java.io.File

// Injected only into the debug checkout of beta.17, never the shipping app.
class Pin : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val host = AppWidgetHost(this,120)
        val manager = AppWidgetManager.getInstance(this)
        val ids = listOf(JournalDay::class.java, JournalNow::class.java, JournalGrades::class.java).map {
            val id = host.allocateAppWidgetId()
            check(manager.bindAppWidgetIdIfAllowed(id,ComponentName(this,it)))
            id
        }
        File(filesDir,"pins.txt").writeText(ids.joinToString(" "))
        finish()
    }
}
