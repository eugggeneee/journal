package eugggeneee.journal.widgets;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Collections;
import java.util.Comparator;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;

/** Validates the bounded Dart snapshot. No I/O and no personal lock-screen data projection. */
final class WidgetSnapshot {
    static final int MAX_BYTES = 192_000;
    static final long MINUTE = 60_000L;
    static final long DAY = 24 * 60 * MINUTE;
    private static final long MAX_EPOCH = 4102444800000L; // 2100-01-01
    private static final Locale RU = Locale.forLanguageTag("ru");
    private static final String[] DAY_NAMES = {"Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"};

    static final class Lesson {
        final String subject, room, teacher;
        final long start, end, breakStart, breakEnd;
        final int number;

        Lesson(JSONObject value) {
            start = epoch(value, "start");
            end = epoch(value, "end");
            number = Math.max(0, Math.min(20, value.optInt("number")));
            subject = clean(value.optString("subject", ""), 88);
            room = clean(value.optString("room", ""), 32);
            teacher = clean(value.optString("teacher", ""), 64);
            long a = epoch(value, "breakStart"), b = epoch(value, "breakEnd");
            boolean within = a > start && b > a && b < end;
            breakStart = within ? a : 0;
            breakEnd = within ? b : 0;
        }

        boolean valid() { return end > start && start > 0 && end - start <= DAY; }
    }

    static final class Day {
        final String date, status;
        final List<Lesson> lessons;
        final int changes;

        Day(JSONObject value) {
            date = value.optString("date");
            String state = value.optString("status");
            status = "empty".equals(state) || "scheduled".equals(state) ? state : "unknown";
            changes = Math.max(0, Math.min(99, value.optInt("changes")));
            List<Lesson> parsed = new ArrayList<>();
            JSONArray list = value.optJSONArray("lessons");
            if ("scheduled".equals(status) && list != null) {
                for (int i = 0; i < Math.min(list.length(), 20); i++) {
                    JSONObject row = list.optJSONObject(i);
                    if (row == null) continue;
                    Lesson l = new Lesson(row);
                    if (l.valid()) parsed.add(l);
                }
            }
            parsed.sort(Comparator.comparingLong(l -> l.start));
            lessons = Collections.unmodifiableList(parsed);
        }

        boolean known() { return "empty".equals(status) || !lessons.isEmpty(); }
    }

    static final class Task {
        final String title;
        final long due;
        Task(JSONObject json) {
            title = clean(json.optString("title", ""), 76);
            due = epoch(json, "due");
        }
    }

    static final class Card {
        final String title, value, hint;
        final List<String> rows;
        final long countdown;
        final int completed, total;
        final boolean buttons;
        final List<Lesson> track;
        final boolean alternate;

        Card(String title, String value, String hint) {
            this(title, value, hint, Collections.emptyList(), 0, 0, 0, false,
                    Collections.emptyList(), false);
        }

        Card(String title, String value, String hint, List<String> rows, long countdown,
             int completed, int total, boolean buttons, List<Lesson> track, boolean alternate) {
            this.title = title;
            this.value = value;
            this.hint = hint;
            this.rows = rows;
            this.countdown = countdown;
            this.completed = completed;
            this.total = total;
            this.buttons = buttons;
            this.track = track;
            this.alternate = alternate;
        }
    }

    final static WidgetSnapshot EMPTY = new WidgetSnapshot(new JSONObject());
    final boolean configured;
    final String themeMode;
    final long generatedAt, validUntil;
    final JSONObject palette;
    final List<Day> days;
    final List<Task> tasks;
    final int taskCount, gradeCount;
    final double absencesHours, average, remaining, limit;

    private WidgetSnapshot(JSONObject json) {
        configured = json.optBoolean("configured");
        themeMode = json.optString("themeMode", "system");
        generatedAt = epoch(json, "generatedAt");
        validUntil = epoch(json, "validUntil");
        palette = json.optJSONObject("colors");
        List<Day> dayList = new ArrayList<>();
        JSONArray jDays = json.optJSONArray("days");
        if (jDays != null) {
            for (int i = 0; i < Math.min(jDays.length(), 16); i++) {
                JSONObject row = jDays.optJSONObject(i);
                if (row != null && row.optString("date").matches("[0-9]{4}-[0-9]{2}-[0-9]{2}")) {
                    dayList.add(new Day(row));
                }
            }
        }
        dayList.sort(Comparator.comparing(day -> day.date));
        days = Collections.unmodifiableList(dayList);
        List<Task> taskList = new ArrayList<>();
        JSONArray jTasks = json.optJSONArray("tasks");
        if (jTasks != null) {
            for (int i = 0; i < Math.min(jTasks.length(), 32); i++) {
                JSONObject row = jTasks.optJSONObject(i);
                if (row == null) continue;
                Task task = new Task(row);
                if (!task.title.isEmpty()) taskList.add(task);
            }
        }
        taskList.sort(Comparator.comparingLong(t -> t.due > 0 ? t.due : Long.MAX_VALUE));
        tasks = Collections.unmodifiableList(taskList);
        JSONObject counts = json.optJSONObject("counts");
        taskCount = counts == null ? 0 : Math.max(0, Math.min(999, counts.optInt("tasks")));
        gradeCount = counts == null ? 0 : Math.max(0, Math.min(999, counts.optInt("grades")));
        absencesHours = metric(counts, "absencesHours", 999);
        average = metric(json, "average", 10);
        JSONObject allowance = json.optJSONObject("allowance");
        remaining = metric(allowance, "remaining", 999);
        limit = metric(allowance, "limit", 999);
    }

    static WidgetSnapshot parse(String raw) {
        if (raw == null || raw.isEmpty() || raw.length() > MAX_BYTES ||
                raw.getBytes(java.nio.charset.StandardCharsets.UTF_8).length > MAX_BYTES) return null;
        try {
            JSONObject data = new JSONObject(raw);
            if (data.optInt("v") != 1 || !(data.opt("configured") instanceof Boolean)) return null;
            WidgetSnapshot snapshot = new WidgetSnapshot(data);
            return snapshot.generatedAt > 0 && snapshot.validUntil >= snapshot.generatedAt
                    && snapshot.validUntil - snapshot.generatedAt <= 30 * DAY ? snapshot : null;
        } catch (JSONException ignored) { return null; }
    }

    private static double metric(JSONObject obj, String key, double max) {
        if (obj == null || obj.isNull(key)) return -1;
        double v = obj.optDouble(key, -1.0);
        return Double.isFinite(v) && v >= 0 && v <= max ? v : -1;
    }

    private static long epoch(JSONObject obj, String key) {
        long n = obj.optLong(key);
        return n > 0 && n < MAX_EPOCH ? n : 0;
    }

    private static String clean(String s, int max) {
        if ("null".equals(s)) return "";
        String filtered = s.replaceAll("[\\p{Cntrl}\\u202A-\\u202E\\u2066-\\u2069]", " ").trim();
        if (filtered.length() <= max) return filtered;
        int n = Character.isHighSurrogate(filtered.charAt(max - 1)) ? max - 1 : max;
        return filtered.substring(0, n) + "…";
    }

    boolean current(long now) {
        return generatedAt > 0 && generatedAt <= now + 5 * MINUTE && validUntil >= now;
    }

    Day day(long timestamp) {
        String target = date("yyyy-MM-dd", timestamp, Locale.ROOT);
        for (Day d : days) if (d.date.equals(target)) return d;
        return new Day(new JSONObject());
    }

    private Lesson next(long now) {
        Lesson best = null;
        for (Day d : days) {
            for (Lesson l : d.lessons) {
                if (l.start > now && (best == null || l.start < best.start)) best = l;
            }
        }
        return best;
    }

    private static Lesson active(Day today, long now) {
        for (Lesson l : today.lessons) if (l.start <= now && now < l.end) return l;
        return null;
    }

    private static String date(String pattern, long now, Locale locale) {
        SimpleDateFormat format = new SimpleDateFormat(pattern, locale);
        format.setTimeZone(TimeZone.getDefault());
        return format.format(new Date(now));
    }

    private static String hour(long t) { return date("HH:mm", t, Locale.ROOT); }
    private static String dayLabel(long t) { return date("d MMM", t, RU); }
    private static String dayTime(long t, long now) {
        return date("yyyy-MM-dd", t, Locale.ROOT).equals(date("yyyy-MM-dd", now, Locale.ROOT))
                ? hour(t) : dayLabel(t) + " · " + hour(t);
    }

    private static String value(double n) {
        if (n < 0) return "—";
        return n == Math.rint(n) ? Long.toString((long) n) : String.format(RU, "%.1f", n);
    }

    private static String optionalRoom(String room) {
        return room.isEmpty() ? "" : " · ауд. " + room;
    }

    long refreshAfter(long now) {
        Calendar midnight = Calendar.getInstance();
        midnight.setTimeInMillis(now);
        midnight.add(Calendar.DAY_OF_YEAR, 1);
        midnight.set(Calendar.HOUR_OF_DAY, 0);
        midnight.set(Calendar.MINUTE, 0);
        midnight.set(Calendar.SECOND, 0);
        midnight.set(Calendar.MILLISECOND, 0);
        long closest = Math.min(now + 30 * MINUTE, midnight.getTimeInMillis());
        if (!current(now)) return closest;
        closest = Math.min(closest, validUntil + 1000);
        for (Day d : days)
            for (Lesson l : d.lessons)
                for (long t : new long[]{l.start, l.end, l.breakStart, l.breakEnd})
                    if (t > now) closest = Math.min(closest, t);
        return Math.max(now + 1000, closest);
    }

    Card card(String family, long now) {
        if ("LockOpen".equals(family)) return new Card("Journal", "Открыть", "");
        if ("QuickAdd".equals(family))
            return new Card("Journal", "Добавить", "Отметка, пропуск или пометка",
                    Collections.emptyList(), 0, 0, 0, true, Collections.emptyList(), false);
        if (!current(now)) {
            String hint = generatedAt == 0 ? "Откройте Journal" : "Откройте для обновления";
            return new Card(family.startsWith("Lock") ? "Journal" : title(family), "—", hint);
        }
        switch (family) {
            case "Tasks": {
                List<String> rows = new ArrayList<>();
                for (Task t : tasks) rows.add((t.due > 0 ? dayLabel(t.due) + "   " : "") + t.title);
                return new Card("Задания", Integer.toString(taskCount), taskCount == 0 ? "Нет открытых" : "К выполнению",
                        rows, 0, 0, 0, false, Collections.emptyList(), true);
            }
            case "Deadline": {
                Task t = tasks.isEmpty() ? null : tasks.get(0);
                if (t == null || t.due == 0) return new Card("Дедлайн", "—", "Нет заданий со сроком");
                return new Card(t.due < now ? "Срок прошёл" : "Дедлайн", dayLabel(t.due), t.title);
            }
            case "Average": return new Card("Средний балл", value(average),
                    gradeCount > 0 ? "Отметок · " + gradeCount : "Пока нет отметок");
            case "Allowance": return new Card("Запас пропусков", value(remaining),
                    limit > 0 ? "Часов из " + value(limit) : "Лимит не задан");
            case "Summary": {
                List<String> rows = new ArrayList<>();
                rows.add("Средний балл · " + value(average));
                rows.add("Пропуски · " + value(absencesHours) + " ч");
                return new Card("Сводка", Integer.toString(taskCount), "Заданий к выполнению",
                        rows, 0, 0, 0, false, Collections.emptyList(), false);
            }
            default: break;
        }
        if (!configured) return new Card(title(family), "—", "Выберите группу");
        Day today = day(now);
        Lesson upcoming = next(now);
        Lesson active = active(today, now);
        switch (family) {
            case "Timer":
            case "LockTimer": {
                if (active == null && upcoming == null) return noDay(family, today);
                long boundary = active == null ? upcoming.start : active.end;
                String label = active == null ? "До начала" : "До конца";
                if (active != null && now < active.breakStart) {
                    label = "До перерыва"; boundary = active.breakStart;
                } else if (active != null && now >= active.breakStart && now < active.breakEnd) {
                    label = "Перерыв"; boundary = active.breakEnd;
                }
                // Outside the visible minute range, show the authoritative wall time.
                long timer = boundary - now <= 99 * MINUTE ? boundary : 0;
                return new Card(label, dayTime(boundary, now), "В " + dayTime(boundary, now),
                        Collections.emptyList(), timer, 0, 0, false, Collections.emptyList(), false);
            }
            case "Next":
            case "LockNext": {
                if (upcoming == null) return noDay(family, today);
                String at = dayTime(upcoming.start, now);
                if (family.startsWith("Lock")) return new Card("Следующая", at, "");
                return new Card("Следующая пара", at, upcoming.subject + optionalRoom(upcoming.room),
                        upcoming.teacher.isEmpty() ? Collections.emptyList()
                                : Collections.singletonList(upcoming.teacher),
                        0, 0, 0, false, Collections.emptyList(), true);
            }
            case "Agenda":
            case "LockAgenda": {
                if (!today.known() || today.lessons.isEmpty()) return noDay(family, today);
                String shortDate = dayLabel(now);
                if (family.startsWith("Lock")) return new Card("Пар сегодня", "" + today.lessons.size(), shortDate);
                List<String> rows = new ArrayList<>();
                for (Lesson l : today.lessons) rows.add(hour(l.start) + "   " + l.subject + optionalRoom(l.room));
                return new Card("Расписание", "" + today.lessons.size(), "Пар сегодня · " + shortDate,
                        rows, 0, 0, 0, false, Collections.emptyList(), false);
            }
            case "Progress":
            case "LockProgress": {
                if (!today.known() || today.lessons.isEmpty()) return noDay(family, today);
                int done = 0;
                for (Lesson l : today.lessons) if (l.end <= now) done++;
                int total = today.lessons.size();
                List<Lesson> track = family.startsWith("Lock") ? Collections.emptyList() : today.lessons;
                return new Card("Ход дня", done + " / " + total, done == total ? "День завершён" : "Пар завершено",
                        Collections.emptyList(), 0, done, total, false, track, false);
            }
            case "Week": {
                Calendar date = Calendar.getInstance();
                date.setTimeInMillis(now);
                int offset = (date.get(Calendar.DAY_OF_WEEK) + 5) % 7;
                date.add(Calendar.DAY_OF_YEAR, -offset);
                List<String> rows = new ArrayList<>();
                int pairs = 0, known = 0;
                StringBuilder line = new StringBuilder();
                for (int i = 0; i < 7; i++) {
                    Day d = day(date.getTimeInMillis());
                    if (d.known()) known++;
                    pairs += d.lessons.size();
                    if (line.length() != 0) line.append("   ");
                    line.append(DAY_NAMES[date.get(Calendar.DAY_OF_WEEK) - 1]).append(" ")
                            .append(d.known() ? "" + d.lessons.size() : "—");
                    if (i == 3 || i == 6) { rows.add(line.toString()); line.setLength(0); }
                    date.add(Calendar.DAY_OF_YEAR, 1);
                }
                return new Card("Учебная неделя", known > 0 ? Integer.toString(pairs) : "—",
                        known == 7 ? "Пар на неделе" : "Пар в доступных днях", rows, 0, 0, 0,
                        false, Collections.emptyList(), true);
            }
            case "Teacher": {
                Lesson relevant = active == null ? upcoming : active;
                if (relevant == null || relevant.teacher.isEmpty())
                    return new Card("Преподаватель", "—", "Нет данных о преподавателе");
                return new Card("Преподаватель", relevant.teacher, relevant.subject);
            }
            case "Changes":
                if (!today.known()) return noDay(family, today);
                return today.changes == 0 ? new Card("Изменения", "—", "Нет известных изменений")
                        : new Card("Изменения", "" + today.changes, "В расписании на сегодня");
            default: return new Card("Journal", "Открыть", "");
        }
    }

    private static Card noDay(String family, Day today) {
        if (!today.known()) return new Card(title(family), "—", "Расписание не загружено");
        return new Card(title(family), "—", today.lessons.isEmpty() ? "Сегодня пар нет" : "Пар больше нет");
    }

    static String title(String family) {
        switch (family) {
            case "Timer": case "LockTimer": return "Таймер пары";
            case "Next": case "LockNext": return "Следующая пара";
            case "Progress": case "LockProgress": return "Ход дня";
            case "Agenda": case "LockAgenda": return "Расписание";
            case "Week": return "Учебная неделя";
            case "Summary": return "Сводка";
            case "Tasks": return "Задания";
            case "Deadline": return "Дедлайн";
            case "Average": return "Средний балл";
            case "Allowance": return "Запас пропусков";
            case "Teacher": return "Преподаватель";
            case "Changes": return "Изменения";
            default: return "Journal";
        }
    }
}
