package eugggeneee.journal;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.SystemClock;
import android.service.notification.StatusBarNotification;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.TimeZone;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** A promoted notification is an explicitly started, finite session. Nothing in sync starts one. */
final class LessonTracking {
    static final ExecutorService QUEUE = Executors.newSingleThreadExecutor();
    static final String STOP = "eugggeneee.journal.tracking.STOP";
    static final String OPEN = "eugggeneee.journal.tracking.OPEN_NOW";
    static final String TOKEN = "journal.live.token";
    private static final String DEADLINE = "journal.live.deadline";
    // Keep the public channel so its user's importance and permission choices survive an upgrade.
    private static final String CHANNEL = "journal.tracked-lesson.v2", TAG = "journal.lesson.v2";
    private static final int ID = 25421;

    // Owned by QUEUE. Users who never opt in leave no tracking projection on disk.
    private static LessonWindow latest;
    private static boolean received, foregroundSynced;

    private static SharedPreferences session(Context c) {
        return c.getSharedPreferences("journal.tracking.session", Context.MODE_PRIVATE);
    }
    private static NotificationManager manager(Context c) { return c.getSystemService(NotificationManager.class); }
    private static LessonWindow current(Context c, long at) {
        if (received) return latest != null && latest.liveAt(at) ? latest : null;
        return savedWindow(c, at);
    }

    private static LessonWindow savedWindow(Context c, long at) {
        // A system clock/package broadcast may start a fresh process. Recover only the
        // numeric bounds of an existing explicitly started session, never an ambient snapshot.
        Map<String, ?> saved = session(c).getAll();
        if (!(saved.get(TOKEN) instanceof String)) return null;
        Map<String, Object> input = new HashMap<>();
        for (String key : LessonWindow.FIELDS) input.put(key, saved.get(key));
        return LessonWindow.read(input, at);
    }

    static boolean sync(Context c, Map<?, ?> raw) {
        long now = System.currentTimeMillis();
        LessonWindow fresh = LessonWindow.read(raw, now);
        LessonWindow confirmed = current(c, now);
        if (fresh != null && fresh.olderThanLive(confirmed, now)) {
            SharedPreferences state = session(c);
            // A new engine can observe older SQLite data just as another engine
            // renews the notification. Trust a persisted observation only while
            // the matching OS session is still present. No stale opt-in ACK.
            if (received || activeToken(c, state.getString(TOKEN, null), state.getLong(DEADLINE, -1))) {
                reconcile(c);
                return false;
            }
        }
        // Missing/invalid data or different boundaries are never suppressed.
        latest = fresh;
        received = true;
        foregroundSynced = true;
        reconcile(c);
        return fresh == null ? LessonWindow.invalidation(raw) :
                fresh.samePublication(current(c, System.currentTimeMillis()));
    }

    static boolean supported() { return Build.VERSION.SDK_INT >= 36; }
    private static StatusBarNotification posted(Context c) {
        if (!supported()) return null;
        for (StatusBarNotification n : manager(c).getActiveNotifications())
            if (TAG.equals(n.getTag()) && n.getId() == ID) return n;
        return null;
    }
    private static boolean activeToken(Context c, String token, long deadline) {
        StatusBarNotification n = posted(c);
        return n != null && token != null && n.getNotification().extras != null &&
                token.equals(n.getNotification().extras.getString(TOKEN)) &&
                deadline == n.getNotification().extras.getLong(DEADLINE, -1);
    }
    // A notify/cancel request is asynchronous in Android. Confirm the OS outcome off the UI thread.
    private static boolean await(Context c, String token, long deadline) {
        long until = SystemClock.elapsedRealtime() + 800;
        do {
            if (token == null ? posted(c) == null : activeToken(c, token, deadline)) return true;
            SystemClock.sleep(40);
        } while (SystemClock.elapsedRealtime() < until);
        return token == null ? posted(c) == null : activeToken(c, token, deadline);
    }
    private static boolean permissions(Context c) {
        if (!supported() || c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return false;
        try { return manager(c).areNotificationsEnabled() && manager(c).canPostPromotedNotifications(); }
        catch (RuntimeException | LinkageError denied) { return false; }
    }
    private static boolean channelAllowed(Context c) {
        NotificationChannel n = manager(c).getNotificationChannel(CHANNEL);
        return n != null && n.getImportance() != NotificationManager.IMPORTANCE_NONE &&
                n.getImportance() != NotificationManager.IMPORTANCE_MIN;
    }
    private static boolean clear(Context c) {
        boolean saved = session(c).edit().clear().commit();
        manager(c).cancel(TAG, ID);
        return saved && await(c, null, 0);
    }
    static boolean stop(Context c) { return clear(c); }

    static void stopIfToken(Context c, String token) {
        if (token != null && token.equals(session(c).getString(TOKEN, null))) clear(c);
    }

    static Map<String, Boolean> status(Context c) {
        reconcile(c);
        Map<String, Boolean> result = new HashMap<>();
        result.put("supported", supported());
        result.put("active", posted(c) != null);
        return result;
    }

    static boolean isOpen(Intent intent) {
        return intent != null && OPEN.equals(intent.getAction());
    }
    private static Notification notification(Context c, LessonWindow w, String token, long now) {
        Intent stopIntent = new Intent(c, LessonTrackingEvents.class).setAction(STOP)
                .setData(new Uri.Builder().scheme("journal-tracking").authority("stop").appendPath(token).build())
                .putExtra(TOKEN, token);
        int flags = PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT;
        PendingIntent stop = PendingIntent.getBroadcast(c, ID, stopIntent, flags);
        Intent open = new Intent().setClassName(c, c.getPackageName() + ".MainActivity")
                .setAction(OPEN).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP |
                        Intent.FLAG_ACTIVITY_CLEAR_TOP);
        SimpleDateFormat time = new SimpleDateFormat("HH:mm", Locale.ROOT);
        time.setTimeZone(TimeZone.getTimeZone("Europe/Minsk"));
        Notification.Builder b = new Notification.Builder(c, CHANNEL).setSmallIcon(R.drawable.ic_journal_alert)
                .setContentTitle("Идёт " + w.number + "-я пара").setContentText("До звонка в " + time.format(new Date(w.segmentEnd)))
                .setOngoing(true).setOnlyAlertOnce(true).setShowWhen(true).setWhen(w.segmentEnd)
                .setUsesChronometer(true).setChronometerCountDown(true).setTimeoutAfter(Math.max(1, w.deadline - now))
                .setVisibility(Notification.VISIBILITY_PUBLIC).setDeleteIntent(stop)
                .addAction(new Notification.Action.Builder(null, "Открепить", stop).build())
                .setContentIntent(PendingIntent.getActivity(c, ID, open, flags));
        b.getExtras().putBoolean("android.requestPromotedOngoing", true);
        b.getExtras().putString(TOKEN, token);
        b.getExtras().putLong(DEADLINE, w.deadline);
        return b.build();
    }
    private static boolean promotable(Notification n) {
        try { return n.hasPromotableCharacteristics(); }
        catch (RuntimeException | LinkageError unsupported) { return false; }
    }
    private static boolean matches(Context c, LessonWindow w) {
        if (w == null) return false;
        Map<String, ?> s = session(c).getAll();
        return w.epoch == LessonWindow.integer(s.get("epoch")) && w.number == LessonWindow.integer(s.get("number")) &&
                w.start == LessonWindow.integer(s.get("startMs")) && w.end == LessonWindow.integer(s.get("endMs")) &&
                w.segmentStart == LessonWindow.integer(s.get("segmentStartMs")) &&
                w.segmentEnd == LessonWindow.integer(s.get("segmentEndMs"));
    }
    private static boolean publish(Context c, LessonWindow w, String token, long previous) {
        long now = System.currentTimeMillis();
        if (!w.samePublication(current(c, now)) || !permissions(c) || !channelAllowed(c)) return false;
        Notification n = notification(c, w, token, now);
        if (!promotable(n)) return false;
        // A refresh is not permission to re-create a dismissed or timed-out session.
        now = System.currentTimeMillis();
        if (!w.samePublication(current(c, now)) || (previous > 0 &&
                (now >= previous || !activeToken(c, token, previous)))) return false;
        manager(c).notify(TAG, ID, n);
        if (!await(c, token, w.deadline) || !w.samePublication(current(c, System.currentTimeMillis())) ||
                !permissions(c)) return false;
        return session(c).edit().putString(TOKEN, token).putLong(DEADLINE, w.deadline)
                .putLong("epoch", w.epoch).putInt("number", w.number).putLong("startMs", w.start)
                .putLong("endMs", w.end).putLong("segmentStartMs", w.segmentStart).putLong("segmentEndMs", w.segmentEnd)
                .putLong("verifiedAtMs", w.verifiedAt).commit();
    }
    static void reconcile(Context c) { reconcile(c, false); }
    static void reconcile(Context c, boolean wallClockChanged) {
        SharedPreferences s = session(c);
        String token = s.getString(TOKEN, null);
        if (token == null) {
            // In-place update may leave an older posted notification. Never adopt it as a new session.
            if (posted(c) != null) clear(c);
            return;
        }
        long now = System.currentTimeMillis(), oldDeadline = s.getLong(DEADLINE, -1);
        LessonWindow w = current(c, now);
        if (!matches(c, w) || now >= oldDeadline || !permissions(c) || !channelAllowed(c) ||
                !activeToken(c, token, oldDeadline)) { clear(c); return; }
        // Android notification timeouts run on elapsed time. Re-base one when the wall clock changes.
        if (w.deadline != oldDeadline || wallClockChanged) {
            boolean renewed = false;
            try { renewed = publish(c, w, token, oldDeadline); }
            finally { if (!renewed) clear(c); }
        }
    }
    /** The headless engine has only this command. No ambient publication may start, stop,
     * adopt, or move a session to a different segment. The receiver/button shares this queue. */
    static boolean refreshActive(Context c, Map<?, ?> raw) {
        if (!permissions(c) || !channelAllowed(c)) return false;
        long at = System.currentTimeMillis();
        LessonWindow next = LessonWindow.read(raw, at), saved = savedWindow(c, at);
        SharedPreferences state = session(c);
        String token = state.getString(TOKEN, null);
        long oldDeadline = state.getLong(DEADLINE, -1);
        if (next == null || !next.newerFor(saved, oldDeadline, at) || token == null ||
                (received && (!next.sameLesson(latest) || next.verifiedAt <= latest.verifiedAt)) ||
                !activeToken(c, token, oldDeadline)) return false;

        LessonWindow before = latest;
        boolean hadReceipt = received, ok = false;
        latest = next;
        received = true;
        try {
            if (next.deadline == oldDeadline) {
                // Same visible deadline: no reason to repost an otherwise identical notification.
                ok = System.currentTimeMillis() < oldDeadline && activeToken(c, token, oldDeadline) &&
                        state.edit().putLong("verifiedAtMs", next.verifiedAt).commit();
            } else {
                ok = publish(c, next, token, oldDeadline);
            }
            return ok;
        } finally {
            if (!ok) {
                latest = before;
                received = hadReceipt;
                // Keep the older valid notification after a failed extension. Revoke
                // only a partially applied refresh, never an unrelated notification.
                if (activeToken(c, token, next.deadline) && next.deadline != oldDeadline) clear(c);
            }
        }
    }

    static boolean track(Context c, Map<?, ?> request) {
        if (!foregroundSynced || !permissions(c)) return false;
        long now = System.currentTimeMillis();
        LessonWindow w = LessonWindow.read(request, now);
        if (w == null || !w.samePublication(current(c, now))) return false;
        manager(c).createNotificationChannel(new NotificationChannel(CHANNEL, "Отслеживание текущей пары", NotificationManager.IMPORTANCE_LOW));
        if (!channelAllowed(c)) return false;
        reconcile(c);
        if (matches(c, w) && activeToken(c, session(c).getString(TOKEN, null), w.deadline)) return true;
        try {
            if (publish(c, w, UUID.randomUUID().toString(), -1)) return true;
        } catch (RuntimeException failed) { /* revoke any partial start */ }
        clear(c);
        return false;
    }
}
