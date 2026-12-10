import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

Future<(int, int, ByteData)> _decode(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  try {
    final frame = await codec.getNextFrame();
    try {
      final image = frame.image;
      return (
        image.width,
        image.height,
        (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!,
      );
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

void main() {
  test(
    'тёмный логотип использует прежнюю маску, без засвета по краю',
    () async {
      final dark = File('assets/icons/preview/brand-dark.png')
          .readAsBytesSync();
      for (final reference in [
        'docs/logo-dark.png',
        'docs/design/icon-variants/journal-dark.png',
      ]) {
        expect(File(reference).readAsBytesSync(), dark, reason: reference);
      }
      final (width, height, image) = await _decode(dark);
      final (lightWidth, lightHeight, light) = await _decode(
        File('assets/icons/preview/brand-light.png').readAsBytesSync(),
      );
      expect((width, height), (1024, 1024));
      expect((lightWidth, lightHeight), (width, height));
      var equalMasks = true;
      for (var i = 3; i < image.lengthInBytes; i += 4) {
        if (image.getUint8(i) != light.getUint8(i)) {
          equalMasks = false;
          break;
        }
      }
      expect(
        equalMasks,
        isTrue,
        reason: 'Форма светлого и тёмного знака одинакова',
      );
      expect(_edgeReds(image, width, height), lessThan(80));
    },
  );

  test('уменьшенный тёмный логотип не возвращает белую полосу', () async {
    final (width, height, image) = await _decode(
      File('docs/design/icon-variants/journal-decorative-dark.png')
          .readAsBytesSync(),
    );
    expect((width, height), (256, 256));
    expect(_edgeReds(image, width, height), lessThan(80));
  });
}

/// Берём только видимые пиксели правой кромки, где была белая полоса.
int _edgeReds(ByteData pixels, int width, int height) {
  var brightest = 0;
  var count = 0;
  final strip = width ~/ 128;
  for (var y = 0; y < height; y++) {
    for (var x = width - strip; x < width; x++) {
      final position = 4 * (y * width + x);
      if (pixels.getUint8(position + 3) < 16) continue;
      count++;
      final red = pixels.getUint8(position);
      if (red > brightest) brightest = red;
    }
  }
  expect(count, greaterThan(0), reason: 'Кромка не вырезана из маски');
  return brightest;
}
