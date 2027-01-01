package eugggeneee.journal;

import android.app.Application;
import eugggeneee.journal.tracking.LessonRefreshPlugin;
import java.util.Map;
import java.util.function.Consumer;

/** Narrow application-scoped entry for a confirmed background schedule refresh. */
public final class LessonTrackingApplication extends Application implements LessonRefreshPlugin.Host {
    @Override public void onCreate() {
        super.onCreate();
        LessonTracking.QUEUE.execute(() -> {
            // Exactly the private stores owned by the removed integrations. No
            // projection is decoded, and neither Flutter data nor notification
            // preferences nor the independent active session is touched.
            for (String legacy : new String[]{"journal.widgets.v2", "journal.widgets.v2.refresh",
                    "journal.widgets", "journal.widgets.refresh"}) {
                try { deleteSharedPreferences(legacy); }
                catch (RuntimeException unavailable) { /* retry on next process start */ }
            }
        });
    }

    @Override public void refreshActiveLesson(Map<?, ?> observation, Consumer<Boolean> response) {
        LessonTracking.QUEUE.execute(() -> {
            boolean ok = false;
            try { ok = LessonTracking.refreshActive(this, observation); }
            catch (RuntimeException unavailable) { /* the OS deadline remains authoritative */ }
            response.accept(ok);
        });
    }
}
