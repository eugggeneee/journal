import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/ui/home/day_bar.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

const _entries = [LessonEntry(subject: 'Математика', room: '214', teacher: '')];
const _slots = [
  LessonSlot(number: 1, entries: _entries),
  LessonSlot(number: 2, entries: _entries),
  LessonSlot(number: 3, entries: _entries),
  LessonSlot(number: 4, entries: _entries),
];
const _profile = BellProfile(
  slots: {
    1: BellSlot(start: 500, end: 595, breakStart: 545, breakEnd: 555),
    2: BellSlot(start: 615, end: 710),
    3: BellSlot(start: 740, end: 835),
    4: BellSlot(start: 850, end: 945),
  },
);

Finder _part(String id) => find.byKey(ValueKey('home-day-$id'));
final _rail = find.byKey(const ValueKey('home-timeline-track'));

Future<void> _screen(
  WidgetTester tester, {
  required int minute,
  List<LessonSlot> slots = _slots,
  BellProfile profile = _profile,
  Brightness theme = Brightness.dark,
  double width = 392,
  double scale = 1,
  bool compact = false,
  bool reduce = false,
  ValueChanged<LessonSlot>? open,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeFor('default', theme),
      builder: (context, navigator) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: reduce,
        ),
        child: navigator!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: DayBar(
              slots: slots,
              profile: profile,
              minute: minute,
              fg: theme == Brightness.dark ? Colors.white : Colors.indigo,
              bg: theme == Brightness.dark
                  ? Colors.indigo.shade900
                  : Colors.white,
              compact: compact,
              onOpen: open ?? (_) {},
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('паузы внутри и между парами используют реальные звонки', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final opens = <LessonSlot>[];
    await _screen(tester, minute: 550, open: opens.add);
    expect(_part('pause-545-555'), findsNothing);
    expect(_part('node-1'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(_part('pause-710-740'), findsOneWidget);
    expect(
      tester.getSize(_part('pause-710-740')).width,
      greaterThan(tester.getSize(_part('pause-595-615')).width),
    );
    expect(find.text('Перерыв · 10 мин'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        '1 пара, Математика, 08:20, перерыв внутри пары, 09:05–09:15, сейчас на перерыве',
      ),
      findsOneWidget,
    );
    await tester.tap(_part('node-1'));
    expect(opens, [_slots.first]);
    await _screen(tester, minute: 575);
    await tester.pumpAndSettle();
    expect(find.text('1 пара · до 09:55'), findsOneWidget);
    await _screen(tester, minute: 721);
    await tester.pumpAndSettle();
    expect(find.text('Перерыв · 30 мин'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Перерыв, 11:50–12:20, 30 мин, сейчас'),
      findsOneWidget,
    );
    await _screen(tester, minute: 945);
    await tester.pumpAndSettle();
    expect(find.text('День завершён'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets(
    'положение сегментов не скачет при переходе пара — перерыв — пара',
    (tester) async {
      await _screen(tester, minute: 708);
      final a = _part('node-2'),
          b = _part('pause-710-740'),
          c = _part('node-3');
      final bounds = [
        for (final part in [a, b, c]) tester.getRect(part),
      ];
      for (final m in [710, 725, 740]) {
        await _screen(tester, minute: m);
        for (final offset in [0, 80, 240]) {
          await tester.pump(Duration(milliseconds: offset));
          expect([
            for (final part in [a, b, c]) tester.getRect(part),
          ], bounds);
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpAndSettle();
    },
  );

  testWidgets('320dp, крупный шрифт, обе темы и свёрнутая карточка', (
    tester,
  ) async {
    final slots = [
      for (var i = 1; i <= 7; i++) LessonSlot(number: i, entries: _entries),
    ];
    final profile = BellProfile(
      slots: {
        for (var i = 1; i <= 7; i++)
          i: BellSlot(
            start: 450 + i * 90,
            end: 520 + i * 90,
            breakStart: 475 + i * 90,
            breakEnd: 485 + i * 90,
          ),
      },
    );
    for (final theme in Brightness.values) {
      for (final slim in [false, true]) {
        await _screen(
          tester,
          profile: profile,
          slots: slots,
          minute: 600,
          theme: theme,
          compact: slim,
          width: 280,
          scale: 2,
          reduce: true,
        );
        final rect = tester.getRect(_rail);
        expect(rect.width, 280);
        expect(tester.getRect(_part('node-1')).left, rect.left);
        expect(tester.getRect(_part('node-7')).right, rect.right);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets(
    'не придумывает перерыв при выключенных звонках и в одиночной паре',
    (tester) async {
      await _screen(
        tester,
        minute: 650,
        slots: _slots.skip(1).take(1).toList(),
      );
      expect(_part('node-2'), findsOneWidget);
      expect(find.text('перерывы'), findsNothing);
      expect(
        tester.getSize(_part('node-2')).width,
        tester.getSize(_rail).width,
      );
      await _screen(tester, minute: 650, profile: const BellProfile());
      expect(_rail, findsNothing);
    },
  );
}
