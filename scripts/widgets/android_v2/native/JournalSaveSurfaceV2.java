package eugggeneee.journal;

import android.animation.ValueAnimator;
import android.graphics.Rect;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.provider.Settings;
import android.view.animation.LinearInterpolator;
import android.widget.Button;

/** Native state-driven ink shape; ripple, accessibility, focus and taps stay on the Button. */
final class JournalSaveSurfaceV2 extends GradientDrawable {
    private final Button host;
    private final int fill, muted;
    private final float pillRadius, pressedRadius, disabledRadius;
    private final JournalPressCurveV2 spring = new JournalPressCurveV2();
    private final ValueAnimator clock = ValueAnimator.ofFloat(0f, 1f);
    private boolean enabled = true, down;
    private static final long SETTLE_MILLIS = 460;

    JournalSaveSurfaceV2(Button button, int fill, int muted, int pill, int pressed, int disabled) {
        host = button;
        this.fill = fill;
        this.muted = muted;
        pillRadius = pill;
        pressedRadius = pressed;
        disabledRadius = disabled;
        setColor(fill);
        setCornerRadius(pill);
        clock.setDuration(SETTLE_MILLIS);
        clock.setInterpolator(new LinearInterpolator());
        clock.addUpdateListener(a -> {
            float t = a.getAnimatedFraction();
            // ValueAnimator already applies the global animator-duration scale.
            if (t >= 1f) spring.snap(down ? 1 : 0);
            else spring.sample(t * SETTLE_MILLIS / 1000.0);
            paintRadius();
        });
    }

    @Override public boolean isStateful() { return true; }

    @Override protected boolean onStateChange(int[] states) {
        boolean changed = super.onStateChange(states);
        if (host == null || clock == null) return changed; // Superclass construction.
        boolean active = false, pressed = false;
        for (int state : states) {
            if (state == android.R.attr.state_enabled) active = true;
            if (state == android.R.attr.state_pressed) pressed = true;
        }
        pressed &= active;
        if (enabled == active && down == pressed) return changed;
        boolean recolor = enabled != active;
        enabled = active;
        down = pressed;
        if (recolor) setColor(active ? fill : muted);
        clock.cancel(); // The current displayed position *and speed* are still held by spring.
        if (recolor || !host.isShown() || !host.isAttachedToWindow() || !motionAllowed()) {
            settle();
        } else {
            spring.retarget(pressed ? 1 : 0);
            // ValueAnimator can retain a seek fraction after a paused/inspected leg.
            // Reset its local playhead, not the sampled spring position or velocity.
            clock.setCurrentPlayTime(0);
            clock.start();
        }
        return true;
    }

    private boolean motionAllowed() {
        if (Build.VERSION.SDK_INT >= 26) return ValueAnimator.areAnimatorsEnabled();
        return Settings.Global.getFloat(host.getContext().getContentResolver(),
                Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0;
    }

    @Override protected void onBoundsChange(Rect bounds) {
        super.onBoundsChange(bounds);
        if (host != null) paintRadius();
    }

    private void paintRadius() {
        // A pill's *visible* radius is half its shorter side, not an arbitrary 100dp.
        float half = Math.min(getBounds().height(), getBounds().width()) * .5f;
        float rest = half > 0 ? Math.min(half, pillRadius) : pillRadius;
        float press = Math.min(rest, pressedRadius);
        setCornerRadius(enabled ? Math.max(0f, rest + (press - rest) * (float) spring.value) : disabledRadius);
    }

    private void settle() {
        spring.snap(down ? 1 : 0);
        paintRadius();
    }

    @Override public void jumpToCurrentState() {
        super.jumpToCurrentState();
        clock.cancel();
        settle();
    }

    @Override public boolean setVisible(boolean visible, boolean restart) {
        boolean changed = super.setVisible(visible, restart);
        if (!visible && clock != null) jumpToCurrentState();
        return changed;
    }
}
