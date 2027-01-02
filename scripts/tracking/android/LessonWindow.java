package eugggeneee.journal;

import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;

/** The native projection contains only the currently eligible lesson, never its title or room. */
final class LessonWindow {
    static final long FRESH_MS = 20 * 60_000L;
    static final Set<String> FIELDS = Collections.unmodifiableSet(new HashSet<>(Arrays.asList(
            "epoch", "number", "startMs", "endMs", "segmentStartMs", "segmentEndMs", "verifiedAtMs")));
    final long epoch, start, end, segmentStart, segmentEnd, verifiedAt, deadline;
    final int number;

    private LessonWindow(long epoch, int number, long start, long end, long segmentStart, long segmentEnd, long verifiedAt) {
        this.epoch = epoch;
        this.number = number;
        this.start = start;
        this.end = end;
        this.segmentStart = segmentStart;
        this.segmentEnd = segmentEnd;
        this.verifiedAt = verifiedAt;
        this.deadline = Math.min(segmentEnd, verifiedAt + FRESH_MS);
    }

    static long integer(Object value) {
        return value instanceof Integer || value instanceof Long ? ((Number) value).longValue() : -1;
    }

    static boolean invalidation(Map<?, ?> raw) {
        return raw != null && raw.size() == 1 && integer(raw.get("epoch")) >= 0;
    }

    static LessonWindow read(Map<?, ?> raw, long now) {
        if (raw == null || !FIELDS.equals(raw.keySet())) return null;
        long epoch = integer(raw.get("epoch")), n = integer(raw.get("number"));
        long start = integer(raw.get("startMs")), end = integer(raw.get("endMs"));
        long segmentStart = integer(raw.get("segmentStartMs"));
        long segmentEnd = integer(raw.get("segmentEndMs")), verified = integer(raw.get("verifiedAtMs"));
        if (epoch < 0 || n < 1 || n > 7 || start <= 0 || start > segmentStart || segmentStart > now ||
                segmentEnd <= now || segmentEnd > end || verified <= 0 || verified > now ||
                verified > Long.MAX_VALUE - FRESH_MS || now - verified >= FRESH_MS) return null;
        return new LessonWindow(epoch, (int) n, start, end, segmentStart, segmentEnd, verified);
    }

    boolean liveAt(long now) {
        return segmentStart <= now && verifiedAt <= now && now < deadline;
    }

    boolean sameLesson(LessonWindow other) {
        return other != null && epoch == other.epoch && number == other.number &&
                start == other.start && end == other.end && segmentStart == other.segmentStart && segmentEnd == other.segmentEnd;
    }

    /** Background work can renew the same active segment but never cross an old deadline. */
    boolean newerFor(LessonWindow old, long oldDeadline, long at) {
        return sameLesson(old) && old.liveAt(at) && liveAt(at) && oldDeadline == old.deadline &&
                at < oldDeadline && verifiedAt > old.verifiedAt && deadline >= oldDeadline;
    }

    /** A foreground cache read that raced a newer confirmation must not shorten it. */
    boolean olderThanLive(LessonWindow confirmed, long at) {
        return sameLesson(confirmed) && liveAt(at) && confirmed.liveAt(at) && verifiedAt < confirmed.verifiedAt;
    }

    boolean samePublication(LessonWindow other) {
        return sameLesson(other) && verifiedAt == other.verifiedAt;
    }
}
