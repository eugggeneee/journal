package eugggeneee.journal.widgets;

import org.json.JSONArray;
import org.json.JSONObject;
import java.time.Instant;
import java.util.TimeZone;

public final class WidgetSnapshotProbe {
    private static void must(boolean v, String message) { if (!v) throw new AssertionError(message); }

    public static void main(String[] args) {
        TimeZone.setDefault(TimeZone.getTimeZone("Europe/Minsk"));
        long start = Instant.parse("2026-11-18T07:10:00Z").toEpochMilli();
        long next = start + 110 * 60_000L;
        long now = start + 30 * 60_000L;
        long pause = start + 45 * 60_000L;
        JSONObject lesson = new JSONObject().put("number", 3).put("start", start)
                .put("end", start + 95 * 60_000L).put("subject", "PRIVATE_SUBJECT")
                .put("room", "PRIVATE_ROOM").put("teacher", "PRIVATE_TEACHER")
                .put("breakStart", pause).put("breakEnd", pause + 300_000);
        JSONObject later = new JSONObject().put("number", 4).put("start", next)
                .put("end", next + 95*60_000L).put("subject", "PRIVATE_SUBJECT")
                .put("room", "PRIVATE_ROOM").put("teacher", "PRIVATE_TEACHER");
        JSONObject day = new JSONObject().put("date", "2026-11-18").put("status", "scheduled")
                .put("changes", 2).put("lessons", new JSONArray().put(later).put(lesson));
        JSONObject raw = new JSONObject().put("v", 1).put("configured", true)
                .put("generatedAt", now - 60_000).put("validUntil", now + 86_400_000)
                .put("days", new JSONArray().put(day))
                .put("tasks", new JSONArray().put(new JSONObject().put("title", "PRIVATE_TASK")
                        .put("due", now + 10_000)))
                .put("counts", new JSONObject().put("tasks", 1).put("grades", 2))
                .put("average", 8.5);
        WidgetSnapshot s = WidgetSnapshot.parse(raw.toString());
        must(s != null && s.current(now), "fresh contract invalid");
        must(s.card("Timer", now).countdown == pause, "in-lesson break countdown");
        must(s.card("Timer", pause).countdown == pause + 300_000, "during break countdown");
        must(s.card("Timer", pause + 300_000).countdown == start + 95 * 60_000, "after break");
        must(s.card("Next", now).value.equals("12:00"), "local time");
        must(s.card("Agenda", now).rows.size() == 2, "agenda listing");
        must(s.card("Changes", now).value.equals("2"), "schedule changes");
        must(s.card("Average", now).value.equals("8,5"), "localized metric");
        must(s.card("Deadline", now).hint.equals("PRIVATE_TASK"), "correct native detail");
        for (String type : new String[]{"LockTimer", "LockNext", "LockProgress", "LockAgenda", "LockOpen"}) {
            WidgetSnapshot.Card privacy = s.card(type, now);
            must(!(privacy.title + privacy.value + privacy.hint + privacy.rows).contains("PRIVATE"),
                    "lock widget exposed private data " + type);
            must(!privacy.buttons && privacy.rows.isEmpty() && privacy.track.isEmpty(), "lock detailed controls/tracks");
        }
        must(s.refreshAfter(now) == pause, "next refresh wrong");
        must(s.card("Progress", next).completed == 1, "completed lesson count");
        must(s.card("Teacher", now + 86_400_001).hint.contains("обновления"), "stale snapshot not hidden");
        must(WidgetSnapshot.parse(raw.put("v", 2).toString()) == null, "unsupported schema");
        raw.put("v", 1).put("configured", false);
        must(WidgetSnapshot.parse(raw.toString()).card("Timer", now).hint.contains("группу"), "no-group scenario");
        raw.put("configured", true).put("days", new JSONArray()
                .put(new JSONObject().put("date", "2026-11-18").put("status", "empty")));
        must(WidgetSnapshot.parse(raw.toString()).card("Timer", now).hint.contains("нет"), "known-empty scenario");
        raw.put("days", new JSONArray());
        must(WidgetSnapshot.parse(raw.toString()).card("Timer", now).hint.contains("не загружено"), "unknown scenario");
        System.out.println("Journal widgets: 24 snapshot, privacy, and clock assertions passed.");
    }
}
