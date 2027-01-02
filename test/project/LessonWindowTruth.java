package eugggeneee.journal;

import java.util.HashMap;
import java.util.Map;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.atomic.AtomicReference;

/** JVM checks of the exact privacy-preserving input accepted by Android. */
public final class LessonWindowTruth {
    private static final long NOW = 1_800_000_000_000L;
    private static int assertions;
    private static void require(boolean value) {
        assertions++;
        if (!value) throw new AssertionError("case " + assertions);
    }
    private static Map<String, Object> input() {
        Map<String, Object> p = new HashMap<>();
        p.put("epoch", 0); p.put("number", 3);
        p.put("startMs", NOW - 10_000); p.put("endMs", NOW + 720_000);
        p.put("segmentStartMs", NOW - 10_000); p.put("segmentEndMs", NOW + 300_000); p.put("verifiedAtMs", NOW - 60_000);
        return p;
    }
    private static Map<String, Object> with(String key, Object value) {
        Map<String, Object> p = input(); p.put(key, value); return p;
    }
    /** Exercise both FIFO interleavings of the domain predicates; no Android runtime is simulated. */
    private static void concurrentObservations(LessonWindow stale, LessonWindow fresh) throws Exception {
        ExecutorService queue = Executors.newSingleThreadExecutor();
        try {
            for (boolean backgroundFirst : new boolean[]{true, false}) {
                AtomicReference<LessonWindow> confirmed = new AtomicReference<>(stale);
                Callable<Void> foreground = () -> {
                    if (!stale.olderThanLive(confirmed.get(), NOW)) confirmed.set(stale);
                    return null;
                };
                Callable<Void> background = () -> {
                    LessonWindow old = confirmed.get();
                    if (fresh.newerFor(old, old.deadline, NOW)) confirmed.set(fresh);
                    return null;
                };
                for (Future<Void> task : queue.invokeAll(backgroundFirst ?
                        List.of(background, foreground) : List.of(foreground, background))) task.get();
                require(confirmed.get().samePublication(fresh));
                require(confirmed.get().deadline > stale.deadline);
            }
        } finally { queue.shutdownNow(); }
    }
    public static void main(String[] args) throws Exception {
        LessonWindow a = LessonWindow.read(input(), NOW);
        require(a != null && a.deadline == NOW + 300_000);
        for (String key : LessonWindow.FIELDS) {
            Map<String, Object> p = input(); p.remove(key);
            require(LessonWindow.read(p, NOW) == null);
            for (Object bad : new Object[] {null, true, "3", 3.0, -1L})
                require(LessonWindow.read(with(key,bad), NOW) == null);
        }
        for (Object n : new Object[]{0,8,Long.MAX_VALUE,Long.MIN_VALUE})
            require(LessonWindow.read(with("number", n), NOW) == null);
        require(LessonWindow.read(with("number",7L), NOW) != null);
        require(LessonWindow.read(with("startMs",NOW+1), NOW) == null);
        require(LessonWindow.read(with("segmentStartMs",NOW), NOW) != null);
        require(LessonWindow.read(with("segmentStartMs",NOW+1), NOW) == null);
        require(LessonWindow.read(with("segmentStartMs",NOW-10_001), NOW) == null);
        Map<String, Object> secondHalf = with("segmentStartMs", NOW - 5);
        require(LessonWindow.read(secondHalf, NOW-6) == null);
        require(LessonWindow.read(with("segmentEndMs",NOW), NOW) == null);
        require(LessonWindow.read(with("endMs",NOW+100), NOW) == null);
        require(LessonWindow.read(with("verifiedAtMs",NOW+1), NOW) == null);
        require(LessonWindow.read(with("verifiedAtMs",NOW-LessonWindow.FRESH_MS), NOW) == null);
        LessonWindow b = LessonWindow.read(with("verifiedAtMs",NOW-LessonWindow.FRESH_MS+1), NOW);
        require(b != null && b.deadline == NOW+1 && b.sameLesson(a) && !b.samePublication(a));
        require(a.samePublication(LessonWindow.read(input(),NOW)));
        require(a.liveAt(NOW) && !a.liveAt(a.deadline) && !a.liveAt(a.segmentStart - 1));
        require(!a.sameLesson(LessonWindow.read(with("epoch",5L),NOW)));
        require(!a.sameLesson(LessonWindow.read(with("segmentEndMs",NOW+100_000),NOW)));
        require(LessonWindow.read(with("subject","private"), NOW) == null);
        Map<String, Object> invalid = new HashMap<>(); invalid.put("epoch", 7);
        require(LessonWindow.invalidation(invalid));
        require(LessonWindow.read(invalid,NOW) == null);
        require(!LessonWindow.invalidation(input()) && !LessonWindow.invalidation(null));
        invalid.put("epoch",1.0); require(!LessonWindow.invalidation(invalid));
        LessonWindow newer = LessonWindow.read(with("verifiedAtMs", NOW), NOW);
        require(newer.newerFor(a, a.deadline, NOW));
        require(!a.newerFor(newer, newer.deadline, NOW));
        require(!a.newerFor(a, a.deadline, NOW));
        require(!newer.newerFor(a, a.deadline - 1, NOW));
        require(!newer.newerFor(a, a.deadline, a.deadline));
        require(!newer.newerFor(null, a.deadline, NOW));
        require(!newer.newerFor(LessonWindow.read(with("epoch",3), NOW), a.deadline, NOW));
        require(!newer.newerFor(LessonWindow.read(secondHalf, NOW), a.deadline, NOW));
        LessonWindow oldReceipt = LessonWindow.read(with("verifiedAtMs", NOW-LessonWindow.FRESH_MS+30_000), NOW);
        LessonWindow newReceipt = LessonWindow.read(with("verifiedAtMs", NOW-LessonWindow.FRESH_MS+90_000), NOW);
        require(oldReceipt.olderThanLive(newReceipt, NOW));
        require(!newReceipt.olderThanLive(oldReceipt, NOW));
        require(!oldReceipt.olderThanLive(oldReceipt, NOW));
        require(!oldReceipt.olderThanLive(null, NOW));
        require(!oldReceipt.olderThanLive(newReceipt, oldReceipt.deadline));
        require(!oldReceipt.olderThanLive(newReceipt, newReceipt.deadline));
        require(!oldReceipt.olderThanLive(LessonWindow.read(with("epoch", 1), NOW), NOW));
        require(!oldReceipt.olderThanLive(LessonWindow.read(secondHalf, NOW), NOW));
        require(!oldReceipt.olderThanLive(LessonWindow.read(with("endMs", NOW+360_000), NOW), NOW));
        concurrentObservations(oldReceipt, newReceipt);
        System.out.println("LessonWindow: " + assertions + " checks passed");
    }
}
