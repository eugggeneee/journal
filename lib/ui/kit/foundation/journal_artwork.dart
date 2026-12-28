import 'dart:math' show Random;

import 'package:flutter/foundation.dart' show visibleForTesting;

/// Decorative choices are sampled once per Dart process, never during a
/// rebuild. Families remain stable through folding, route transitions,
/// brightness, accessibility changes, and rapid animation reversals.
abstract final class JournalArtwork {
  static const int variants = 10;
  static final int _launchSeed = Random().nextInt(0x7fffffff);

  // The capture-only override produces reproducible galleries. An ordinary
  // production launch has no fixed variant and draws from the full set.
  static const int _captureVariant = int.fromEnvironment(
    'JOURNAL_ARTWORK_VARIANT',
    defaultValue: -1,
  );

  @visibleForTesting
  static int? debugVariantOverride;

  static int variant(String family) {
    final fixed = debugVariantOverride ?? _captureVariant;
    if (fixed >= 0 && fixed < variants) return fixed;
    // A deterministic, platform-independent family hash, rather than a new
    // RNG allocation per card. The launch seed alone changes between launches.
    var hash = _launchSeed;
    for (final unit in family.codeUnits) {
      hash = ((hash ^ unit) * 31) & 0x7fffffff;
    }
    return hash % variants;
  }
}
