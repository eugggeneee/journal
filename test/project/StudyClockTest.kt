package eugggeneee.journal

import java.io.File
import java.util.Calendar
import java.util.TimeZone

fun main() {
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
