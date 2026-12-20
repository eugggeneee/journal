package eugggeneee.journal

import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

internal object StudyClock {
    fun calendar(atMillis: Long): Calendar =
        Calendar.getInstance(TimeZone.getTimeZone("Europe/Minsk"), Locale.ROOT).apply {
            timeInMillis = atMillis
        }

    fun dayFor(key: String, atMillis: Long): String {
        val local = calendar(atMillis)
        if (key == "tomorrow") local.add(Calendar.DAY_OF_MONTH, 1)
        return String.format(Locale.ROOT, "%04d-%02d-%02d", local.get(Calendar.YEAR),
            local.get(Calendar.MONTH) + 1, local.get(Calendar.DAY_OF_MONTH))
    }
}

// The final line counts every omitted lesson, including those before the active one.
internal object AgendaRows {
    fun fit(items: List<String>, capacity: Int): List<String> {
        require(capacity >= 2)
        if (items.size <= capacity) return items
        val visible = capacity - 1
        val first = items.indexOfFirst { it.startsWith("▸ ") }.coerceIn(0, items.size - visible)
        return items.subList(first, first + visible) + "Ещё ${items.size - visible}"
    }
}
