package eugggeneee.journal;

/** Exercises the exact Android editor spring in a JVM, independent of Choreographer frame rate. */
public final class JournalWidgetPressProbe {
    private static void near(double a, double b, double tolerance, String message) {
        if (Double.isNaN(a) || Math.abs(a - b) > tolerance) throw new AssertionError(message + ": " + a + " vs " + b);
    }
    public static void main(String[] args) {
        JournalPressCurveV2 curve = new JournalPressCurveV2();
        curve.snap(0); curve.retarget(1); curve.sample(.060);
        if (curve.value <= .45 || curve.value >= .90 || curve.speed <= 0) throw new AssertionError("no readable press");
        double position = curve.value, velocity = curve.speed;
        curve.retarget(0); curve.sample(0);
        near(curve.value, position, 1e-12, "reversal lost visible radius");
        near(curve.speed, velocity, 1e-10, "reversal lost velocity");
        curve.sample(.460); near(curve.value, 0, .001, "release did not settle");
        JournalPressCurveV2 exact = new JournalPressCurveV2();
        exact.snap(0); exact.retarget(1); exact.sample(.25);
        for (int cadence : new int[]{30,60,90,120,144}) {
            curve.snap(0); curve.retarget(1);
            for (int frame=1; frame < cadence * .25; frame++) curve.sample(frame / (double)cadence);
            curve.sample(.25);
            near(curve.value, exact.value, 1e-12, "frame-rate dependent radius");
            near(curve.speed, exact.speed, 1e-12, "frame-rate dependent speed");
        }
        curve.snap(0); curve.retarget(1);
        curve.sample(.112); double t = curve.value; curve.sample(.116);
        double v = (curve.value - t) / .004;
        curve.sample(.114); near(curve.speed, v, .01, "invalid rendered velocity");
        curve.snap(0);
        for (int i=0; i<500; i++) {
            curve.retarget((i + 1) & 1); curve.sample(.005 + (i % 39) / 1000.0);
            if (!Double.isFinite(curve.speed) || !Double.isFinite(curve.value) || curve.value < -.05 || curve.value > 1.05) throw new AssertionError("unbounded thrash");
        }
        curve.snap(0); near(curve.value, 0, 0, "reduced-motion radius"); near(curve.speed, 0, 0, "hidden clock");
    }
}
