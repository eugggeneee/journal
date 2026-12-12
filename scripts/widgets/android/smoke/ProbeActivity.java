package dev.journal.widgetprobe;

import android.app.Activity;
import android.appwidget.AppWidgetHost;
import android.appwidget.AppWidgetHostView;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProviderInfo;
import android.content.ComponentName;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.res.Resources;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.Process;
import android.os.SystemClock;
import android.util.Log;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/** A real AppWidgetHost installed as a separate test-only APK, never packaged with Journal. */
public final class ProbeActivity extends Activity {
    private static final String APP = "eugggeneee.journal";
    private static final String PREFIX = APP + ".widgets.JournalWidgets$";
    private static final String LOG = "JournalWidgetProbe";
    private static final String[] EXPECTED = {"Timer", "Next", "Progress", "Agenda", "Week", "Summary",
            "Tasks", "Deadline", "Average", "Allowance", "QuickAdd", "Teacher", "Changes",
            "LockTimer", "LockNext", "LockProgress", "LockAgenda", "LockOpen"};
    private static final String[] BOUND = {"Average", "QuickAdd", "Agenda", "LockAgenda", "Timer"};
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final List<AppWidgetHostView> cards = new ArrayList<>();
    private AppWidgetHost host;
    private AppWidgetManager manager;
    private SharedPreferences ids;
    private LinearLayout board;
    private String mode;
    private long started;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        try {
            mode = getIntent().getStringExtra("mode");
            if (mode == null) throw new IllegalStateException("Missing probe mode");
            ids = getSharedPreferences("widget-ids", MODE_PRIVATE);
            manager = AppWidgetManager.getInstance(this);
            host = new AppWidgetHost(this, 3270);
            startBoard();
            verifyProviders();
            host.startListening();
            for (String name : BOUND) attach(name);
            started = SystemClock.elapsedRealtime();
            handler.post(checkUntilReady);
        } catch (RuntimeException error) { fail(error); }
    }

    private void startBoard() {
        ScrollView scroll = new ScrollView(this);
        board = new LinearLayout(this);
        board.setOrientation(LinearLayout.VERTICAL);
        board.setPadding(dp(16), dp(12), dp(16), dp(16));
        scroll.addView(board);
        TextView header = new TextView(this);
        header.setText("Journal · Android AppWidgetHost");
        header.setTextSize(17);
        board.addView(header);
        setContentView(scroll);
    }

    private void verifyProviders() {
        Set<String> names = new HashSet<>();
        for (AppWidgetProviderInfo info :
                manager.getInstalledProvidersForPackage(APP, Process.myUserHandle())) {
            String name = info.provider.getClassName();
            if (name.startsWith(PREFIX)) names.add(name.substring(PREFIX.length()));
        }
        if (names.size() != EXPECTED.length)
            throw new IllegalStateException("Expected 18 Journal providers, found " + names);
        for (String name : EXPECTED)
            if (!names.contains(name)) throw new IllegalStateException("Missing provider: " + name);
    }

    private void attach(String name) {
        ComponentName component = new ComponentName(APP, PREFIX + name);
        int id = ids.getInt(name, -1);
        Bundle options = new Bundle();
        options.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 304);
        options.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 304);
        options.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 144);
        options.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 144);
        options.putInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY,
                name.startsWith("Lock") ? AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD
                        : AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN);
        if (id == -1) {
            if (!"bind".equals(mode)) throw new IllegalStateException("Lost prior widget id for " + name);
            id = host.allocateAppWidgetId();
            if (!manager.bindAppWidgetIdIfAllowed(id, Process.myUserHandle(), component, options))
                throw new IllegalStateException("Android did not allow binding " + name);
            if (!ids.edit().putInt(name, id).commit()) throw new IllegalStateException("Cannot save widget ID");
        }
        AppWidgetProviderInfo info = manager.getAppWidgetInfo(id);
        if (info == null || !component.equals(info.provider))
            throw new IllegalStateException("Unexpected registered widget " + name);
        AppWidgetHostView view = host.createView(this, id, info);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(153));
        lp.bottomMargin = dp(7);
        board.addView(view, lp);
        view.updateAppWidgetSize(options, 304, 144, 304, 144);
        cards.add(view);
    }

    private final Runnable checkUntilReady = new Runnable() {
        @Override public void run() {
            try {
                String average = text(cards.get(0));
                String quick = text(cards.get(1));
                String agenda = text(cards.get(2));
                String lock = text(cards.get(3));
                String timer = text(cards.get(4));
                String averageValue = "refresh".equals(mode) ? "9" : "8";
                boolean ok = average.contains("Средний балл") && line(average, averageValue)
                        && agenda.contains("ProbeSubject") && quick.contains("Пометка")
                        && lock.contains("Пар сегодня") && timer.contains("До конца");
                if (!ok) {
                    if (SystemClock.elapsedRealtime() - started > 35_000)
                        throw new IllegalStateException("Real RemoteViews did not settle: "
                                + average + "/" + quick + "/" + agenda + "/" + lock + "/" + timer);
                    handler.postDelayed(this, 400);
                    return;
                }
                if (lock.contains("ProbeSubject") || lock.contains("ProbeTeacher") || lock.contains("902"))
                    throw new IllegalStateException("Personal schedule field reached LockAgenda");
                Log.i(LOG, "JOURNAL_ANDROID_WIDGET_READY " + mode);
                if ("click".equals(mode)) handler.postDelayed(new Runnable() {
                    @Override public void run() {
                        try { clickGrade(); }
                        catch (RuntimeException error) { fail(error); }
                    }
                }, 350);
            } catch (RuntimeException error) { fail(error); }
        }
    };

    private void clickGrade() {
        Resources res;
        try { res = getPackageManager().getResourcesForApplication(APP); }
        catch (PackageManager.NameNotFoundException e) { throw new IllegalStateException(e); }
        int id = res.getIdentifier("jw_action1", "id", APP);
        View action = cards.get(1).findViewById(id);
        if (id == 0 || action == null || !action.isShown() || !action.performClick())
            throw new IllegalStateException("Native widget action did not fire");
        Log.i(LOG, "JOURNAL_ANDROID_WIDGET_CLICK");
    }

    private static boolean line(String text, String value) {
        for (String s : text.split("\\n")) if (s.equals(value)) return true;
        return false;
    }

    private static String text(View view) {
        StringBuilder out = new StringBuilder();
        addText(view, out);
        return out.toString();
    }

    private static void addText(View view, StringBuilder out) {
        if (view.getVisibility() != View.VISIBLE) return;
        if (view instanceof TextView) out.append(((TextView) view).getText()).append('\n');
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); i++) addText(group.getChildAt(i), out);
        }
    }

    private int dp(int value) { return Math.round(value * getResources().getDisplayMetrics().density); }
    private void fail(RuntimeException error) { Log.e(LOG, "JOURNAL_ANDROID_WIDGET_FAIL", error); }

    @Override public void onDestroy() {
        handler.removeCallbacksAndMessages(null);
        if (host != null) host.stopListening();
        super.onDestroy();
    }
}
