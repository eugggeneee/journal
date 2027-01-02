package eugggeneee.journal.tracking;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import java.util.Map;
import java.util.function.Consumer;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodChannel;

/** Auto-registered in a WorkManager FlutterEngine. A headless engine cannot start or stop tracking. */
public final class LessonRefreshPlugin implements FlutterPlugin {
    public interface Host {
        void refreshActiveLesson(Map<?, ?> observation, Consumer<Boolean> response);
    }
    private MethodChannel channel;

    @Override public void onAttachedToEngine(FlutterPluginBinding binding) {
        Context app = binding.getApplicationContext();
        Handler main = new Handler(Looper.getMainLooper());
        MethodChannel bound = new MethodChannel(binding.getBinaryMessenger(), "eugggeneee.journal/tracking");
        channel = bound;
        bound.setMethodCallHandler((call, result) -> {
            if (!"refreshActiveTracking".equals(call.method)) { result.notImplemented(); return; }
            if (!(app instanceof Host) || !(call.arguments instanceof Map)) { result.success(false); return; }
            ((Host) app).refreshActiveLesson((Map<?, ?>) call.arguments, ok ->
                    main.post(() -> { if (bound == channel) result.success(ok); }));
        });
    }

    @Override public void onDetachedFromEngine(FlutterPluginBinding binding) {
        if (channel != null) channel.setMethodCallHandler(null);
        channel = null;
    }
}
