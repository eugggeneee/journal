package eugggeneee.journal;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.util.Log;

/** Only the app's immutable stop intent and system clock/upgrade notifications reach this receiver. */
public final class LessonTrackingEvents extends BroadcastReceiver {
    @Override public void onReceive(Context context, Intent intent) {
        Context app = context.getApplicationContext();
        PendingResult result = goAsync();
        LessonTracking.QUEUE.execute(() -> {
            try {
                if (LessonTracking.STOP.equals(intent.getAction()))
                    LessonTracking.stopIfToken(app, intent.getStringExtra(LessonTracking.TOKEN));
                else LessonTracking.reconcile(app, Intent.ACTION_TIME_CHANGED.equals(intent.getAction()));
            } catch (RuntimeException denied) {
                // Some OEM notification services are unavailable during early boot. The
                // already-posted notification still carries its own bounded OS timeout.
                Log.w("JournalTracking", "Notification service unavailable");
            } finally { result.finish(); }
        });
    }
}
