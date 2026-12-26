package eugggeneee.journal;

/** A short, damped radius spring. Its units are press progress and seconds. */
final class JournalPressCurveV2 {
    private double from, velocity, target, decay, frequency;
    double value, speed;

    void snap(double endpoint) {
        value = target = from = endpoint;
        speed = velocity = 0;
    }

    void retarget(double endpoint) {
        from = value;
        velocity = speed;
        target = endpoint;
        // A prompt compression; a slightly gentler release. Neither moves text.
        double omega = endpoint > .5 ? 34 : 29;
        double damping = .84;
        decay = omega * damping;
        frequency = omega * Math.sqrt(1 - damping * damping);
    }

    void sample(double seconds) {
        double delta = from - target;
        double impulse = (velocity + decay * delta) / frequency;
        double envelope = Math.exp(-decay * seconds);
        double c = Math.cos(frequency * seconds), s = Math.sin(frequency * seconds);
        double offset = delta * c + impulse * s;
        value = target + envelope * offset;
        speed = envelope * (frequency * (impulse * c - delta * s) - decay * offset);
    }
}
