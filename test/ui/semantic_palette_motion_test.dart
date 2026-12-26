import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:material_ui/material_ui.dart';

// Locked beta.23 [light background, ink, strong, dark background, ink, strong].
const _grades = [
  (0xfff6d5dc, 0xff5f1b2a, 0xff7f3948, 0xff592732, 0xfff4cdd5, 0xffe09aa9),
  (0xfff6d9d5, 0xff5f231b, 0xff7f4139, 0xff592d27, 0xfff4d1cd, 0xffe0a29a),
  (0xfff6e2d5, 0xff5f361b, 0xff7f5539, 0xff593b27, 0xfff4dccd, 0xffe0b69a),
  (0xfff6ecd5, 0xff5f4b1b, 0xff7f6a39, 0xff594a27, 0xfff4e8cd, 0xffe0cb9a),
  (0xfff6f3d5, 0xff5f5a1b, 0xff7f7939, 0xff595427, 0xfff4f1cd, 0xffe0da9a),
  (0xfff1f6d5, 0xff545f1b, 0xff737f39, 0xff505927, 0xffedf4cd, 0xffd4e09a),
  (0xffe6f6d5, 0xff3e5f1b, 0xff5d7f39, 0xff415927, 0xffe1f4cd, 0xffbee09a),
  (0xffdbf6d5, 0xff275f1b, 0xff467f39, 0xff305927, 0xffd4f4cd, 0xffa6e09a),
  (0xffd5f6dd, 0xff1b5f2b, 0xff397f49, 0xff275932, 0xffcdf4d6, 0xff9ae0aa),
  (0xffd5f6ed, 0xff1b5f4c, 0xff397f6b, 0xff27594b, 0xffcdf4e9, 0xff9ae0cc),
];

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + .05;
  final y = b.computeLuminance() + .05;
  return x > y ? x / y : y / x;
}

void main() {
  final light = JournalAccents.fromScheme(const ColorScheme.light());
  final dark = JournalAccents.fromScheme(const ColorScheme.dark());

  test(
    'static grade and absence-art colors keep their exact released values',
    () {
      for (final (i, ref) in _grades.indexed) {
        final a = light.gradeFamily(i + 1);
        final b = dark.gradeFamily(i + 1);
        expect(
          (a.bg, a.fg, a.strong, b.bg, b.fg, b.strong),
          (
            Color(ref.$1),
            Color(ref.$2),
            Color(ref.$3),
            Color(ref.$4),
            Color(ref.$5),
            Color(ref.$6),
          ),
        );
      }
      expect(
        (light.absenceArt.bg, light.absenceArt.fg),
        (const Color(0xffd5e9f6), const Color(0xff1b455f)),
      );
      expect(
        (dark.absenceArt.bg, dark.absenceArt.fg),
        (const Color(0xff274659), const Color(0xffcde5f4)),
      );
      expect(light.gradeFamily(-1), same(light.gradeFamily(1)));
      expect(dark.gradeFamily(12), same(dark.gradeFamily(10)));
    },
  );

  for (final n in [60, 120]) {
    test('semantic fills travel continuously with readable ink: $n steps', () {
      for (final (a, b) in [(light, dark), (dark, light)]) {
        final previousInk = List<bool?>.filled(11, null);
        final polarityChanges = List<int>.filled(11, 0);
        for (var i = 0; i <= n; i++) {
          final t = i / n;
          final p = a.lerp(b, t);
          final w = identical(a, light) ? t : 1 - t;
          expect(p.darkWeight, closeTo(w, 1e-12));
          for (var j = 0; j <= 10; j++) {
            final Tone tone;
            final Color bg0;
            final Color bg1;
            if (j == 0) {
              tone = p.absenceArt;
              bg0 = light.absenceArt.bg;
              bg1 = dark.absenceArt.bg;
            } else {
              final grade = p.gradeFamily(j);
              tone = grade.tone;
              bg0 = light.gradeFamily(j).bg;
              bg1 = dark.gradeFamily(j).bg;
              final strong = grade.strong!;
              final expectedStrong = Color.lerp(
                light.gradeFamily(j).strong,
                dark.gradeFamily(j).strong,
                w,
              )!;
              // HSLColor.fromColor rounds to 8 bits before computing hue.
              // Compare the unrounded channel proportions instead: blending
              // toward black or white must change lightness, not hue.
              List<double> chroma(Color c) {
                final ordered = [c.r, c.g, c.b]..sort();
                final span = ordered.last - ordered.first;
                expect(span, greaterThan(0));
                return [
                  for (final v in [c.r, c.g, c.b]) (v - ordered.first) / span,
                ];
              }

              final actual = chroma(strong), expected = chroma(expectedStrong);
              for (var k = 0; k < 3; k++) {
                expect(actual[k], closeTo(expected[k], 1e-10));
              }
              expect(_contrast(strong, tone.bg), greaterThanOrEqualTo(3));
              expect(
                _contrast(Color(strong.toARGB32()), Color(tone.bg.toARGB32())),
                greaterThanOrEqualTo(3),
              );
            }
            expect(tone.bg.toARGB32(), Color.lerp(bg0, bg1, w)!.toARGB32());
            final darkInk =
                tone.fg.computeLuminance() < tone.bg.computeLuminance();
            if (previousInk[j] != null && previousInk[j] != darkInk) {
              polarityChanges[j]++;
            }
            previousInk[j] = darkInk;
            expect(_contrast(tone.fg, tone.bg), greaterThanOrEqualTo(4.5));
            expect(
              _contrast(Color(tone.fg.toARGB32()), Color(tone.bg.toARGB32())),
              greaterThanOrEqualTo(4.5),
            );
          }
        }
        expect(polarityChanges, everyElement(1));
      }
    });
  }

  test(
    'ThemeData carries the live semantic position through reversal and copy',
    () {
      final a = ThemeData.light().copyWith(extensions: [light]);
      final b = ThemeData.dark().copyWith(extensions: [dark]);
      final forward = ThemeData.lerp(a, b, .72);
      final midway = ThemeData.lerp(
        forward,
        a,
        .25,
      ).extension<JournalAccents>()!;
      expect(midway.copyWith().darkWeight, closeTo(.54, 1e-12));
      final expected = light.lerp(dark, .54);
      for (var i = 1; i <= 10; i++) {
        final x = midway.gradeFamily(i), y = expected.gradeFamily(i);
        expect(
          (x.bg.toARGB32(), x.fg.toARGB32(), x.strong!.toARGB32()),
          (y.bg.toARGB32(), y.fg.toARGB32(), y.strong!.toARGB32()),
        );
      }
    },
  );
}
