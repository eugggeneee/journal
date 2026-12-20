package eugggeneee.journal

import java.io.File
import java.util.Calendar
import java.util.TimeZone

fun main() {
    for (count in 0..7) for (current in 0..count) for (capacity in 2..8) {
        val input = (1..count).map { if (it == current) "▸ $it" else "$it" }
        val rows = AgendaRows.fit(input, capacity)
        check(rows.size == minOf(count, capacity))
        if (count <= capacity) check(rows == input) else {
            check(rows.last() == "Ещё ${count - capacity + 1}")
            check(input.windowed(capacity - 1).contains(rows.dropLast(1)))
        }
        if (current > 0) check("▸ $current" in rows)
        if (current < count && capacity >= 3) check("${current + 1}" in rows)
    }
    println("Agenda: 252 cases passed")
    val cases = File("test/fixtures/study_clock.csv").readLines()
    check(cases.size == 48)
    for (zone in listOf("Europe/Minsk", "Europe/Brussels", "Europe/Moscow", "America/Los_Angeles")) {
        TimeZone.setDefault(TimeZone.getTimeZone(zone))
        for (row in cases) {
            val (millis, day, tomorrow, minute) = row.split(',')
            val at = millis.toLong()
            val clock = StudyClock.calendar(at)
            check(StudyClock.dayFor("day", at) == day)
            check(StudyClock.dayFor("tomorrow", at) == tomorrow)
            check(clock.get(Calendar.HOUR_OF_DAY) * 60 + clock.get(Calendar.MINUTE) == minute.toInt())
        }
        println("$zone: ${cases.size} cases passed")
    }
}
