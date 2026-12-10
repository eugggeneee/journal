import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

const _root = 'assets/icons/android';
const _adaptive = '$_root/drawable-nodpi';
const _namespace = 'http://schemas.android.com/apk/res/android';
const _layerSize = 432;
const _canvasDp = 108;
const _visibleRadius = 36;
const _safeRadius = 33;

String _resourceSuffix(String id) =>
    id.replaceAllMapped(RegExp(r'[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');

Future<ByteData> _rgba(String path) async {
  final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
  try {
    final frame = await codec.getNextFrame();
    try {
      expect(frame.image.width, _layerSize, reason: path);
      expect(frame.image.height, _layerSize, reason: path);
      return (await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

void main() {
  final ids = (jsonDecode(
    File('assets/icons/icons.json').readAsStringSync(),
  ) as List<dynamic>).cast<String>();

  test(
    'Android: в цвете и монохроме весь колокольчик внутри safe zone',
    () async {
      final mono = await _rgba('$_adaptive/ic_mono_shared.png');
      const dpPerPixel = _canvasDp / _layerSize;
      for (final id in ids) {
        final suffix = _resourceSuffix(id);
        final color = await _rgba('$_adaptive/ic_fg_$suffix.png');
        final background = await _rgba('$_adaptive/ic_bg_$suffix.png');
        final occupiedRows = <int>[];
        var largestRadiusSquared = 0.0;
        var outsideCircle = 0;
        var outsideSquircle = 0;
        var mismatchedAlpha = 0;
        var backgroundHoles = 0;
        for (var y = 0; y < _layerSize; y++) {
          final dy = (y + .5 - _layerSize / 2) * dpPerPixel;
          var hasOpaquePixel = false;
          for (var x = 0; x < _layerSize; x++) {
            final index = (y * _layerSize + x) * 4 + 3;
            final colorAlpha = color.getUint8(index);
            if (colorAlpha != mono.getUint8(index)) mismatchedAlpha++;
            if (background.getUint8(index) != 255) backgroundHoles++;
            // Пропускаем почти прозрачный фильтр на внешних пикселях.
            if (colorAlpha <= 8) continue;
            if (colorAlpha > 32) hasOpaquePixel = true;
            final dx = (x + .5 - _layerSize / 2) * dpPerPixel;
            final radiusSquared = dx * dx + dy * dy;
            largestRadiusSquared = math.max(
              largestRadiusSquared,
              radiusSquared,
            );
            if (radiusSquared > _visibleRadius * _visibleRadius)
              outsideCircle++;
            // Приближение мягкого квадрата One UI, не измерение на устройстве.
            if (math.pow(dx.abs() / _visibleRadius, 4.5) +
                    math.pow(dy.abs() / _visibleRadius, 4.5) >
                1) {
              outsideSquircle++;
            }
          }
          if (hasOpaquePixel) occupiedRows.add(y);
        }
        expect(mismatchedAlpha, 0, reason: '$id: совпадение монохромной формы');
        expect(backgroundHoles, 0, reason: '$id: фон доходит до края слоя');
        expect(
          largestRadiusSquared,
          lessThan(_safeRadius * _safeRadius),
          reason: id,
        );
        expect(outsideCircle, 0, reason: '$id: круглая маска');
        expect(outsideSquircle, 0, reason: '$id: маска в стиле One UI');
        final heightDp =
            (occupiedRows.last - occupiedRows.first + 1) * dpPerPixel;
        expect(
          heightDp,
          inInclusiveRange(48, 62),
          reason: '$id: читаемая высота',
        );
        // Купол и отделённый от него язычок должны быть видны.
        final gaps = [
          for (var y = 1; y < occupiedRows.length; y++)
            if (occupiedRows[y] > occupiedRows[y - 1] + 1) y,
        ];
        expect(gaps, hasLength(1), reason: '$id: промежуток над язычком');
        expect(
          (occupiedRows.length - gaps.single) * dpPerPixel,
          greaterThanOrEqualTo(4),
          reason: '$id: высота язычка',
        );
      }
    },
  );

  test('Android: ресурсы каждого алиаса и legacy-размеры сохранены', () {
    const densities = {
      'mdpi': 48,
      'hdpi': 72,
      'xhdpi': 96,
      'xxhdpi': 144,
      'xxxhdpi': 192,
    };
    for (final id in ids) {
      final suffix = _resourceSuffix(id);
      final name = id == 'default' ? 'ic_launcher' : 'ic_launcher_$suffix';
      for (final ending in ['', '_round']) {
        final xml = File('$_root/mipmap-anydpi-v26/$name$ending.xml')
            .readAsStringSync();
        expect(xml, contains('xmlns:android="$_namespace"'));
        expect(
          xml,
          contains('<foreground android:drawable="@drawable/ic_fg_$suffix"'),
        );
        expect(
          xml,
          contains('<background android:drawable="@drawable/ic_bg_$suffix"'),
        );
        expect(
          xml,
          contains('<monochrome android:drawable="@drawable/ic_mono_shared"'),
        );
        for (final MapEntry(key: density, value: size) in densities.entries) {
          final path = '$_root/mipmap-$density/$name$ending.png';
          final buffer = File(path).openSync();
          final ByteData bytes;
          try {
            bytes = ByteData.sublistView(buffer.readSync(24));
          } finally {
            buffer.closeSync();
          }
          expect(bytes.getUint32(16), size, reason: path);
          expect(bytes.getUint32(20), size, reason: path);
        }
      }
    }
  });
}
