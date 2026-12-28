import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/logic/limits.dart';
import 'package:journal/logic/stats.dart';
import 'package:journal/ui/absences/absence_limit.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/kit/components/record_motif.dart';
import 'package:journal/ui/kit/foundation/journal_artwork.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('unforced motif stays stable across routes and rebuilds', () {
    JournalArtwork.debugVariantOverride = null;
    final grade = JournalArtwork.variant('grades.hero');
    final absence = JournalArtwork.variant('absence.hero');
    for (var n = 0; n < 100; n++) {
      expect(JournalArtwork.variant('grades.hero'), grade);
      expect(JournalArtwork.variant('absence.hero'), absence);
    }
    expect(grade, inInclusiveRange(0, 9));
    expect(absence, inInclusiveRange(0, 9));
  });

  for (final (size, scale, direction) in [
    (const Size(402, 874), 1.0, TextDirection.ltr),
    (const Size(320, 900), 2.0, TextDirection.ltr),
    (const Size(853, 393), 1.0, TextDirection.rtl),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets(
        '10 record motifs preserve real hero geometry, data and actions: ${size.width}dp / ${scale}x / ${brightness.name}',
        (t) async {
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          // testWidgets already enables semantics; no extra handle is needed.
          addTearDown(() => JournalArtwork.debugVariantOverride = null);
          final date = DateTime(2026, 12, 28);
          final grades = [
            for (var i = 1; i <= 10; i++)
              Grade(id: 'g$i', subject: 'Алгебра', date: date, value: i),
          ];
          final stats = GradeStats.of(grades);
          final semester = semesterFor(date, {});
          var taps = 0;

          // Test both real GradesHero configurations (main and subject)
          // and LimitCounters, rather than a synthetic stand-alone painter.
          for (final scene in [0, 1, 2]) {
            final isAbsence = scene == 2;
            final hero = find.byKey(
              ValueKey(isAbsence ? 'reserve-hero' : 'grades-summary-hero'),
            );
            final art = find.byType(RecordMotif);
            const block = ValueKey('record-motif-boundary');
            Widget panel() => switch (scene) {
              0 => GradesHero(stats: stats, onCalculator: () => taps++),
              1 => GradesHero(
                stats: stats,
                details: const ['10 отметок', 'от 1 до 10', '+0,21'],
              ),
              _ => LimitCounters(
                monthHours: 1,
                semesterHours: 2,
                semester: semester,
                onSemesterTap: () => taps++,
                animateEntrance: false,
              ),
            };
            Future<void> start(int variant, {bool highContrast = false}) async {
              JournalArtwork.debugVariantOverride = variant;
              await t.pumpWidget(
                MaterialApp(
                  theme: AppTheme.themeFor('default', brightness),
                  builder: (context, navigator) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      textScaler: TextScaler.linear(scale),
                      highContrast: highContrast,
                      disableAnimations: true,
                    ),
                    child: Directionality(
                      textDirection: direction,
                      child: navigator!,
                    ),
                  ),
                  home: Scaffold(
                    body: SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: RepaintBoundary(key: block, child: panel()),
                      ),
                    ),
                  ),
                ),
              );
              await t.pumpAndSettle();
              expect(t.takeException(), isNull);
            }

            Rect? originalCard;
            Size? originalBody;
            List<Rect>? originalReadouts;
            final hashes = <int>{};
            for (var v = 0; v < JournalArtwork.variants; v++) {
              await start(v);
              expect(art, findsOneWidget);
              final motif = t.widget<RecordMotif>(art);
              expect(motif.variant, v);
              expect(
                motif.family,
                isAbsence
                    ? RecordMotifFamily.absence
                    : RecordMotifFamily.grades,
              );
              expect(t.getSize(art), Size.square(isAbsence ? 230 : 224));
              final rect = t.getRect(hero);
              final size = t.getSize(find.byKey(block));
              originalCard ??= rect;
              originalBody ??= size;
              expect(rect, originalCard);
              expect(size, originalBody);
              if (isAbsence) {
                final month = find.byKey(const ValueKey('reserve-fill-month'));
                final term = find.byKey(
                  const ValueKey('reserve-fill-semester'),
                );
                expect(
                  t.widget<ReserveGauge>(month).fraction,
                  closeTo(.9, .0001),
                );
                expect(
                  t.widget<ReserveGauge>(term).fraction,
                  closeTo(70 / 72, .0001),
                );
                expect(find.text('Запас часов'), findsOneWidget);
                expect(find.text('1 из 10 ч'), findsOneWidget);
                expect(find.text('2 из 72 ч'), findsOneWidget);
                final readouts = [t.getRect(month), t.getRect(term)];
                originalReadouts ??= readouts;
                expect(readouts, originalReadouts);
              } else {
                expect(find.text('Средний балл'), findsOneWidget);
                expect(find.text('Распределение отметок'), findsOneWidget);
                for (var grade = 1; grade <= 10; grade++) {
                  expect(
                    find.bySemanticsLabel('Отметка $grade, 1 отметка'),
                    findsOneWidget,
                  );
                }
                final chart = find.bySemanticsLabel('Распределение отметок');
                final readouts = [
                  t.getRect(chart),
                  t.getRect(find.text('Средний балл')),
                ];
                originalReadouts ??= readouts;
                expect(readouts, originalReadouts);
              }

              // At normal phone size, render the actual card and chart.
              // Every approved variant must have a distinct visible result,
              // not just a changed enum or an invisible painter.
              if (scale == 1 && direction == TextDirection.ltr) {
                final signature = await t.runAsync(() async {
                  final boundary = t.renderObject<RenderRepaintBoundary>(
                    find.byKey(block),
                  );
                  final image = await boundary.toImage(pixelRatio: 1);
                  try {
                    final data = (await image.toByteData(
                      format: ui.ImageByteFormat.rawRgba,
                    ))!;
                    return Object.hashAll(data.buffer.asUint8List());
                  } finally {
                    image.dispose();
                  }
                });
                expect(signature, isNotNull);
                expect(
                  hashes.add(signature!),
                  isTrue,
                  reason: 'duplicate visible motif for scene $scene variant $v',
                );
              }
            }
            if (scene == 0) {
              // The action's full tooltip is inherited from the real
              // calculator; select by the actual icon regardless of width.
              final icon = find.byIcon(Icons.calculate_outlined);
              expect(icon, findsOneWidget);
              await t.ensureVisible(icon);
              await t.tap(icon);
              await t.pumpAndSettle();
              expect(taps, 1);
            } else if (isAbsence) {
              final semester = find.byKey(const ValueKey('reserve-semester'));
              await t.ensureVisible(semester);
              await t.tap(semester);
              await t.pumpAndSettle();
              expect(taps, 2);
            }
            await start(9, highContrast: true);
            expect(art, findsNothing);
            expect(hero, findsOneWidget);
            expect(t.takeException(), isNull);
          }
        },
      );
    }
  }
}
