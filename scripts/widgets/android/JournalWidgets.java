package eugggeneee.journal.widgets;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.AtomicFile;
import android.util.Log;
import android.util.SizeF;
import android.util.TypedValue;
import android.view.View;
import android.widget.RemoteViews;

import eugggeneee.journal.MainActivity;
import eugggeneee.journal.R;

import org.json.JSONObject;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Actual launcher widgets. No network, exact-alarm permission, process keepalive, or third-party SDK. */
public abstract class JournalWidgets extends AppWidgetProvider {
    public static final String CHANNEL = "journal/widgets";
    private static final String WIDGET_OPEN = "eugggeneee.journal.WIDGET_OPEN";
    private static final String TICK = "eugggeneee.journal.WIDGET_TICK";
    private static final String TAG = "JournalWidgets";
    private static final Set<String> ROUTES = new HashSet<>(Arrays.asList(
            "home", "schedule", "grades", "absences", "tasks", "teacher", "changes",
            "add-grade", "add-absence", "add-note"));
    private static final ExecutorService QUEUE = Executors.newSingleThreadExecutor();
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static final List<Class<? extends JournalWidgets>> TYPES = Arrays.asList(
            Timer.class, Next.class, Progress.class, Agenda.class, Week.class, Summary.class,
            Tasks.class, Deadline.class, Average.class, Allowance.class, QuickAdd.class,
            Teacher.class, Changes.class, LockTimer.class, LockNext.class, LockProgress.class,
            LockAgenda.class, LockOpen.class);
    private static final int[] ROWS = {R.id.jw_row1, R.id.jw_row2, R.id.jw_row3, R.id.jw_row4};
    private static final int[] ACTIONS = {R.id.jw_action1, R.id.jw_action2, R.id.jw_action3};
    private static final Map<String, String> LABELS = new LinkedHashMap<>();
    static {
        LABELS.put("add-grade", "Отметка");
        LABELS.put("add-absence", "Пропуск");
        LABELS.put("add-note", "Пометка");
    }

    public static final class Timer extends JournalWidgets {}
    public static final class Next extends JournalWidgets {}
    public static final class Progress extends JournalWidgets {}
    public static final class Agenda extends JournalWidgets {}
    public static final class Week extends JournalWidgets {}
    public static final class Summary extends JournalWidgets {}
    public static final class Tasks extends JournalWidgets {}
    public static final class Deadline extends JournalWidgets {}
    public static final class Average extends JournalWidgets {}
    public static final class Allowance extends JournalWidgets {}
    public static final class QuickAdd extends JournalWidgets {}
    public static final class Teacher extends JournalWidgets {}
    public static final class Changes extends JournalWidgets {}
    public static final class LockTimer extends JournalWidgets {}
    public static final class LockNext extends JournalWidgets {}
    public static final class LockProgress extends JournalWidgets {}
    public static final class LockAgenda extends JournalWidgets {}
    public static final class LockOpen extends JournalWidgets {}

    public interface SyncResult { void complete(boolean success); }

    /**
     * Removes the private scheme before FlutterActivity sees the intent, while preserving app
     * links owned by other features. Only the fixed, non-mutating navigation routes are accepted.
     */
    public static String consume(Intent intent) {
        if (intent == null || !WIDGET_OPEN.equals(intent.getAction())) return null;
        Uri uri = intent.getData();
        intent.setData(null);
        if (uri == null || !"journal-widget".equals(uri.getScheme()) || !"open".equals(uri.getHost())
                || uri.getPort() != -1 || uri.getUserInfo() != null || uri.getQuery() != null
                || uri.getFragment() != null || uri.getPathSegments().size() != 1) return null;
        String action = uri.getPathSegments().get(0);
        return ROUTES.contains(action) ? action : null;
    }

    /** Snapshot is local credential-encrypted app-private storage and excluded from device backup. */
    private static AtomicFile cache(Context context) {
        return new AtomicFile(new File(context.getNoBackupFilesDir(), "journal-widget-v1.json"));
    }

    private static WidgetSnapshot snapshot(Context context) {
        try {
            WidgetSnapshot model = WidgetSnapshot.parse(new String(cache(context).readFully(), StandardCharsets.UTF_8));
            return model == null ? WidgetSnapshot.EMPTY : model;
        } catch (IOException | RuntimeException e) {
            return WidgetSnapshot.EMPTY;
        }
    }

    public static void sync(Context context, String input, SyncResult result) {
        Context app = context.getApplicationContext();
        QUEUE.execute(() -> {
            WidgetSnapshot model = WidgetSnapshot.parse(input);
            if (model == null) { MAIN.post(() -> result.complete(false)); return; }
            AtomicFile output = cache(app);
            FileOutputStream handle = null;
            boolean ok = false;
            try {
                handle = output.startWrite();
                handle.write(input.getBytes(StandardCharsets.UTF_8));
                output.finishWrite(handle);
                handle = null;
                ok = true;
            } catch (IOException | RuntimeException e) {
                if (handle != null) output.failWrite(handle);
            }
            final boolean saved = ok;
            MAIN.post(() -> result.complete(saved));
            if (saved) refreshAll(app, model);
        });
    }

    public static void refresh(Context context) {
        Context app = context.getApplicationContext();
        QUEUE.execute(() -> refreshAll(app, snapshot(app)));
    }

    @Override public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        Context app = context.getApplicationContext();
        PendingResult result = goAsync();
        QUEUE.execute(() -> {
            try {
                WidgetSnapshot model = snapshot(app);
                long now = System.currentTimeMillis();
                for (int id : ids) update(app, manager, id, getClass().getSimpleName(), model, now);
                schedule(app, model, now);
            } finally { result.finish(); }
        });
    }

    @Override public void onAppWidgetOptionsChanged(Context context, AppWidgetManager manager,
                                                     int id, Bundle options) {
        onUpdate(context, manager, new int[]{id});
    }

    @Override public void onDisabled(Context context) { refresh(context); }

    /** Non-waking, inexact refresh. The next-unlock system host may defer delivery. */
    public static final class Clock extends BroadcastReceiver {
        @Override public void onReceive(Context context, Intent intent) {
            String action = intent == null ? null : intent.getAction();
            if (!(TICK.equals(action) || Intent.ACTION_BOOT_COMPLETED.equals(action)
                    || Intent.ACTION_MY_PACKAGE_REPLACED.equals(action)
                    || Intent.ACTION_TIME_CHANGED.equals(action) || Intent.ACTION_TIMEZONE_CHANGED.equals(action)
                    || Intent.ACTION_LOCALE_CHANGED.equals(action))) return;
            Context app = context.getApplicationContext();
            PendingResult result = goAsync();
            QUEUE.execute(() -> {
                try { refreshAll(app, snapshot(app)); }
                finally { result.finish(); }
            });
        }
    }

    private static void refreshAll(Context app, WidgetSnapshot model) {
        AppWidgetManager manager = AppWidgetManager.getInstance(app);
        long now = System.currentTimeMillis();
        for (Class<? extends JournalWidgets> type : TYPES)
            for (int id : manager.getAppWidgetIds(new ComponentName(app, type)))
                update(app, manager, id, type.getSimpleName(), model, now);
        schedule(app, model, now);
    }

    private static void schedule(Context context, WidgetSnapshot model, long now) {
        AlarmManager alarms = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
        if (alarms == null) return;
        Intent intent = new Intent(context, Clock.class).setAction(TICK);
        PendingIntent trigger = PendingIntent.getBroadcast(context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        boolean pinned = false;
        for (Class<? extends JournalWidgets> type : TYPES) {
            if (manager.getAppWidgetIds(new ComponentName(context, type)).length != 0) {
                pinned = true; break;
            }
        }
        if (!pinned) alarms.cancel(trigger);
        else alarms.setAndAllowWhileIdle(AlarmManager.RTC, model.refreshAfter(now), trigger);
    }

    private static String target(String kind) {
        switch (kind) {
            case "Timer": case "Next": case "Progress": case "Agenda": case "Week":
            case "LockTimer": case "LockNext": case "LockProgress": case "LockAgenda": return "schedule";
            case "Tasks": case "Deadline": return "tasks";
            case "Average": return "grades";
            case "Allowance": return "absences";
            case "QuickAdd": return "add-grade";
            case "Teacher": return "teacher";
            case "Changes": return "changes";
            default: return "home";
        }
    }

    private static PendingIntent open(Context context, String action) {
        Intent intent = new Intent(context, MainActivity.class)
                .setAction(WIDGET_OPEN)
                .setData(new Uri.Builder().scheme("journal-widget").authority("open").appendPath(action).build())
                .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        return PendingIntent.getActivity(context, 0, intent, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    }

    private static boolean protectedHost(Bundle options) {
        return options.getInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY, 0)
                == android.appwidget.AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD;
    }

    private static void update(Context context, AppWidgetManager manager, int id, String kind,
                               WidgetSnapshot model, long now) {
        Bundle options = manager.getAppWidgetOptions(id);
        // Even if a third-party host ignores XML, keyguard explicitly marked by the host
        // never receives a personal card. Dedicated Lock variants always omit personal data.
        if (protectedHost(options) && !kind.startsWith("Lock")) kind = "LockOpen";
        try {
            manager.updateAppWidget(id, sized(context, options, kind, model, now));
        } catch (IllegalArgumentException | IllegalStateException e) {
            Log.w(TAG, "Launcher rejected responsive widget; using a minimal card.");
            RemoteViews view = new RemoteViews(context.getPackageName(), R.layout.jw_card);
            view.setTextViewText(R.id.jw_title, "Journal");
            view.setTextViewText(R.id.jw_hint, "Открыть");
            view.setOnClickPendingIntent(R.id.jw_root, open(context, target(kind)));
            try { manager.updateAppWidget(id, view); }
            catch (RuntimeException ignored) { Log.w(TAG, "Launcher rejected minimal widget."); }
        }
    }

    @SuppressWarnings("deprecation") // API 31 and 32 do not have the class-typed overload.
    private static ArrayList<SizeF> compatibleSizes(Bundle options) {
        return options.getParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES);
    }

    private static RemoteViews sized(Context ctx, Bundle options, String kind, WidgetSnapshot model, long now) {
        if (Build.VERSION.SDK_INT >= 31) {
            ArrayList<SizeF> sizes = Build.VERSION.SDK_INT >= 33
                    ? options.getParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES, SizeF.class)
                    : compatibleSizes(options);
            if (sizes != null && !sizes.isEmpty()) {
                Map<SizeF, RemoteViews> variants = new LinkedHashMap<>();
                for (SizeF size : sizes) {
                    if (variants.size() >= 4) break;
                    if (size != null && Float.isFinite(size.getWidth()) && Float.isFinite(size.getHeight())
                            && size.getWidth() > 0 && size.getHeight() > 0 && !variants.containsKey(size)) {
                        variants.put(size, view(ctx, kind, model, now, size.getWidth(), size.getHeight()));
                    }
                }
                if (!variants.isEmpty()) return new RemoteViews(variants);
            }
        }
        int width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 112);
        int height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 92);
        int maxW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, width);
        int maxH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, height);
        if (width <= 0 || height <= 0 || maxW <= 0 || maxH <= 0)
            return view(ctx, kind, model, now, 112, 92);
        RemoteViews portrait = view(ctx, kind, model, now, width, maxH);
        if (maxW == width && maxH == height) return portrait;
        return new RemoteViews(view(ctx, kind, model, now, maxW, height), portrait);
    }

    private static RemoteViews view(Context ctx, String kind, WidgetSnapshot model, long now, float w, float h) {
        w = Math.max(54, Math.min(544, w));
        h = Math.max(46, Math.min(414, h));
        WidgetSnapshot.Card card = model.card(kind, now);
        Tone tone = new Tone(ctx, model);
        int ink = tone.onSurface;
        int hint = tone.onSurfaceVariant;
        boolean privacy = kind.startsWith("Lock");
        float fontScale = Math.max(1f, ctx.getResources().getConfiguration().fontScale);
        float effective = h / fontScale;
        boolean tiny = w < 88 || effective < 55;
        boolean quick = card.buttons && w >= 218 && effective >= 106;
        boolean showTitle = effective >= 32;
        boolean showHint = !card.hint.isEmpty() && !tiny && (effective >= 65 || card.countdown > now);
        float big = tiny ? Math.max(12f, Math.min(20f, effective - (showTitle ? 20f : 8f)))
                : effective < 65 ? 20 : w >= 185 ? 34 : w >= 115 ? 28 : 23;
        if (card.value.length() >= 12) big = Math.min(big, 19);
        if (kind.equals("Teacher")) big = Math.min(big, 19);
        if (card.countdown > now && Build.VERSION.SDK_INT >= 24) {
            big = Math.min(big, w < 105 ? 22 : 32);
        }

        RemoteViews rv = new RemoteViews(ctx.getPackageName(), R.layout.jw_card);
        rv.setImageViewBitmap(R.id.jw_art, art(w, h, tone, card, kind, now));
        rv.setOnClickPendingIntent(R.id.jw_root, open(ctx, target(kind)));
        rv.setViewVisibility(R.id.jw_title, showTitle ? View.VISIBLE : View.GONE);
        text(rv, R.id.jw_title, card.title, hint, tiny ? 9 : effective < 60 ? 10 : 11);
        if (tiny) {
            float density = ctx.getResources().getDisplayMetrics().density;
            int x = Math.round(density * 7), y = Math.round(density * 3);
            rv.setViewPadding(R.id.jw_body, x, y, x, y);
        }
        boolean live = card.countdown > now && Build.VERSION.SDK_INT >= 24 && effective >= 64 && w >= 98;
        rv.setViewVisibility(R.id.jw_timer, live ? View.VISIBLE : View.GONE);
        rv.setViewVisibility(R.id.jw_value, live ? View.GONE : View.VISIBLE);
        text(rv, R.id.jw_value, card.value, ink, big);
        if (live) {
            text(rv, R.id.jw_timer, "", ink, big);
            rv.setChronometerCountDown(R.id.jw_timer, true);
            long remaining = card.countdown - now;
            rv.setChronometer(R.id.jw_timer, SystemClock.elapsedRealtime() + remaining, null, true);
        } else {
            rv.setChronometer(R.id.jw_timer, SystemClock.elapsedRealtime(), null, false);
        }
        rv.setViewVisibility(R.id.jw_hint, showHint && !quick ? View.VISIBLE : View.GONE);
        text(rv, R.id.jw_hint, card.hint, hint, effective < 60 ? 10 : 12);
        // Keep the square compact card at one glance. Larger hosts reveal up to four lines.
        float used = 40 + big * 0.9f + (showHint ? 15 : 0);
        int rows = privacy || quick || w < 140 ? 0
                : Math.max(0, Math.min(ROWS.length, (int) ((effective - used) / 17f)));
        if (card.rows.size() > 0 && effective >= 108 && w >= 178) rows = Math.max(rows, 1);
        for (int i = 0; i < ROWS.length; i++) {
            boolean visible = i < rows && i < card.rows.size();
            rv.setViewVisibility(ROWS[i], visible ? View.VISIBLE : View.GONE);
            if (visible) text(rv, ROWS[i], card.rows.get(i), ink, 12);
        }
        rv.setViewVisibility(R.id.jw_actions, quick ? View.VISIBLE : View.GONE);
        if (quick) {
            int i = 0;
            for (Map.Entry<String, String> item : LABELS.entrySet()) {
                text(rv, ACTIONS[i], item.getValue(), 0xffe3e1e9, 11);
                rv.setContentDescription(ACTIONS[i], "Добавить: " + item.getValue());
                rv.setOnClickPendingIntent(ACTIONS[i++], open(ctx, item.getKey()));
            }
        } else {
            StringBuilder desc = new StringBuilder(card.title).append(", ").append(card.value);
            if (!card.hint.isEmpty()) desc.append(", ").append(card.hint);
            for (int i = 0; i < Math.min(rows, card.rows.size()); i++) desc.append(", ").append(card.rows.get(i));
            rv.setContentDescription(R.id.jw_root, desc);
        }
        return rv;
    }

    private static void text(RemoteViews rv, int id, String value, int ink, float sp) {
        rv.setTextViewText(id, value);
        rv.setTextColor(id, ink);
        rv.setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_SP, sp);
    }

    private static final class Tone {
        final int bg, primary, secondary, tertiary, onSurface, onSurfaceVariant, outline;
        Tone(Context context, WidgetSnapshot model) {
            boolean dark = "dark".equals(model.themeMode) || !"light".equals(model.themeMode)
                    && (context.getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                    == Configuration.UI_MODE_NIGHT_YES;
            JSONObject set = model.palette == null ? null : model.palette.optJSONObject(dark ? "dark" : "light");
            bg = color(set, "container", dark ? 0xff1f1f25 : 0xffefedf4);
            primary = color(set, "primary", dark ? 0xffb8c3ff : 0xff4f5b92);
            secondary = color(set, "primaryContainer", dark ? 0xff374379 : 0xffccd4f6);
            tertiary = color(set, "tertiaryContainer", dark ? 0xff5c3d56 : 0xffffd7f3);
            onSurface = color(set, "onSurface", dark ? 0xffe3e1e9 : 0xff1b1b21);
            onSurfaceVariant = color(set, "onSurfaceVariant", dark ? 0xffc7c5d0 : 0xff494751);
            outline = color(set, "outline", dark ? 0xff918f9b : 0xff797681);
        }
        private static int color(JSONObject set, String key, int fallback) {
            String value = set == null ? "" : set.optString(key);
            return value.matches("#[0-9A-Fa-f]{6}") ? Color.parseColor(value) : fallback;
        }
    }

    /** Draw only decoration; real TextViews and native controls remain accessible and scalable. */
    private static Bitmap art(float width, float height, Tone tone, WidgetSnapshot.Card card,
                              String kind, long now) {
        float scale = Math.min(1.45f, Math.min(216f / width, 146f / height));
        int w = Math.max(1, Math.round(width * scale));
        int h = Math.max(1, Math.round(height * scale));
        Bitmap bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(bitmap);
        c.drawColor(tone.bg);
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        float mx = w * 0.91f, my = h * 0.29f, r = Math.min(h * 0.48f, w * 0.42f);
        if (card.total > 0) {
            drawTrack(c, p, w, h, tone, card, now);
        } else if (kind.contains("Timer") || kind.equals("Average") || kind.contains("Changes")) {
            p.setColor(tone.secondary);
            p.setAlpha(222);
            cookie(c, p, mx, my, r, 8);
            p.setColor(tone.tertiary);
            p.setAlpha(152);
            cookie(c, p, w * 1.01f, h * 0.61f, r * 0.59f, 4);
        } else if (kind.equals("Agenda") || kind.equals("Week") || kind.equals("Tasks")) {
            p.setColor(tone.secondary);
            p.setAlpha(215);
            float divider = w * 0.69f;
            c.drawRoundRect(new RectF(divider, h * 0.06f, w * 1.06f, h * 0.94f),
                    r * 0.63f, r * 0.63f, p);
            p.setColor(tone.primary); p.setAlpha(116);
            for (int i = 0; i < 3; i++)
                c.drawRoundRect(new RectF(divider + w * .045f, h * (.29f + i * .17f),
                        w * (.92f - (i % 2) * .06f), h * (.323f + i * .17f)), r * .12f, r * .12f, p);
        } else if (kind.equals("QuickAdd") || kind.equals("LockOpen")) {
            p.setColor(tone.tertiary);
            p.setAlpha(203);
            cookie(c, p, w * 0.87f, h * 0.27f, r, 4);
        } else if (kind.equals("Next") || kind.equals("LockNext") || kind.equals("Teacher")) {
            p.setColor(tone.secondary);
            p.setAlpha(216);
            c.drawRoundRect(new RectF(mx - r, my - r * 0.2f, mx + r * 1.2f, my + r * 1.17f),
                    r * .95f, r * .95f, p);
            p.setColor(tone.tertiary);
            p.setAlpha(163);
            c.drawRoundRect(new RectF(mx - r * .39f, my + r * .17f, mx + r * 1.08f, my + r * 1.14f),
                    r * .64f, r * .64f, p);
        } else {
            p.setColor(card.alternate ? tone.tertiary : tone.secondary);
            p.setAlpha(196);
            c.save();
            c.rotate(-21, mx, my);
            c.drawRoundRect(new RectF(mx - r * .8f, my - r, mx + r * .9f, my + r * 1.1f),
                    r * .79f, r * .79f, p);
            p.setColor(card.alternate ? tone.secondary : tone.tertiary);
            p.setAlpha(137);
            c.drawRoundRect(new RectF(mx + r * .2f, my - r, mx + r * 1.2f, my + r * 1.2f),
                    r * .48f, r * .48f, p);
            c.restore();
        }
        return bitmap;
    }

    private static void cookie(Canvas c, Paint p, float cx, float cy, float r, int lobes) {
        Path path = new Path();
        for (int i = 0; i <= 144; i++) {
            double a = 2 * Math.PI * i / 144;
            double radius = r * (0.90 + 0.10 * Math.cos(a * lobes));
            float x = cx + (float) (radius * Math.cos(a));
            float y = cy + (float) (radius * Math.sin(a));
            if (i == 0) path.moveTo(x, y); else path.lineTo(x, y);
        }
        path.close(); c.drawPath(path, p);
    }

    private static void drawTrack(Canvas c, Paint p, int w, int h, Tone tone,
                                  WidgetSnapshot.Card card, long now) {
        float start = w * .56f, end = w * .92f, y = h * .65f;
        p.setStrokeWidth(Math.max(2f, h * .037f));
        p.setStrokeCap(Paint.Cap.ROUND);
        p.setColor(tone.outline); p.setAlpha(128);
        c.drawLine(start, y, end, y, p);
        if (card.track.isEmpty()) {
            float done = start + (end - start) * card.completed / card.total;
            p.setColor(tone.primary); p.setAlpha(230);
            if (done > start) c.drawLine(start, y, done, y, p);
            return;
        }
        int spans = Math.min(12, card.track.size());
        for (int i = 0; i < spans; i++) {
            WidgetSnapshot.Lesson l = card.track.get(i);
            float a = start + (end - start) * i / spans;
            float b = start + (end - start) * (i + 1) / spans - Math.min(3f, (end - start) / spans * .16f);
            float elapsed = Math.max(0f, Math.min(1f, (float) (now - l.start) / (l.end - l.start)));
            p.setColor(tone.primary); p.setAlpha(111);
            c.drawLine(a, y, b, y, p);
            if (elapsed > 0) {
                p.setAlpha(244);
                p.setStyle(Paint.Style.STROKE);
                Path wave = new Path(); wave.moveTo(a, y);
                for (int j = 1; j <= 18; j++) {
                    float f = elapsed * j / 18;
                    wave.lineTo(a + (b - a) * f, y + (float) Math.sin(f * Math.PI * 4f) * h * .026f);
                }
                c.drawPath(wave, p); p.setStyle(Paint.Style.FILL);
            }
            if (l.breakStart > 0) {
                float pause = a + (b - a) * (l.breakStart - l.start) / (l.end - l.start);
                p.setColor(tone.bg); p.setAlpha(255);
                c.drawCircle(pause, y, Math.max(1.3f, h * .026f), p);
                p.setColor(tone.outline); p.setAlpha(230);
                c.drawCircle(pause, y, Math.max(.8f, h * .013f), p);
            }
        }
    }
}
