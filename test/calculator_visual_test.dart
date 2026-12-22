import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/grades/grade_calculator_sheet.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final loader = FontLoader(family)..addFont(rootBundle.load(path));
      await loader.load();
    }
  });
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final brightness in Brightness.values) {
      testWidgets('Visual evidence · $platform · $brightness', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = platform == TargetPlatform.iOS
            ? const Size(402, 874) : const Size(432, 970);
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        store.setGroup('6312');
        for(final (id, subject, value, kind, day) in [
          ('a','Электротехника',6,'Ответ',-7),('b','Электротехника',8,'Ответ',-6),
          ('c','Электротехника',10,'ОКР',-5),('d','Электротехника',9,'ОКР',-4),
          ('e','Информатика',8,'Ответ',-3),('f','Информатика',10,'ОКР',-2),
          ('g','Физика',9,'Ответ',-1),
        ]) {
          store.saveGrade(Grade(id:id,subject:subject,value:value,kind:kind,date:addDays(today(),day)));
        }
        final key=GlobalKey();
        Future<void> mount(Widget page) async {
          await tester.pumpWidget(RepaintBoundary(
            key:key,
            child: MaterialApp(
              key:UniqueKey(),
              debugShowCheckedModeBanner:false,
              theme: AppTheme.themeFor('auto',brightness),
              builder:(context,navigator)=>MediaQuery(
                data:MediaQuery.of(context).copyWith(disableAnimations:true),
                child:StoreScope(store:store,repo:ScheduleRepo(store),child:navigator!),
              ),
              home:Scaffold(body:page),
            ),
          ));
          await tester.pumpAndSettle();
        }
        Future<void> save(String scene) async {
          expect(tester.takeException(),isNull);
          final bound=key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image=bound.toImageSync(pixelRatio:2);
          try {
            await tester.runAsync(() async {
              final bytes=(await image.toByteData(format:ui.ImageByteFormat.png))!;
              final dir=Platform.environment['J20_CAPTURE_DIR']!;
              final name='${platform.name}-${brightness.name}-$scene.png';
              await File('$dir/$name').writeAsBytes(bytes.buffer.asUint8List());
            });
          } finally {image.dispose();}
        }
        Future<void> tap(Finder f) async {
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          await tester.tap(f);
          await tester.pumpAndSettle();
        }
        await mount(const GradesPage());
        final appContext=tester.element(find.byType(GradesPage));
        showGradeCalculator(appContext);
        await tester.pumpAndSettle();
        Future<void> choose(String key, String next) async {
          await tap(find.byKey(ValueKey('grade-calculator-$key')));
          await tap(find.text(next).last);
        }
        Future<void> number(String k,String value) async {
          final input=find.byKey(ValueKey('grade-calculator-$k'));
          await tester.ensureVisible(input);
          await tester.enterText(input,value);
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
        }
        Future<void> top() async {
          final field = tester.element(find.byKey(const ValueKey('grade-calculator-subject')));
          final scroll = Scrollable.of(field).position;
          scroll.jumpTo(scroll.minScrollExtent);
          await tester.pumpAndSettle();
        }
        await choose('subject','Электротехника');
        await number('target','9,00');
        await number('count','2');
        await number('okr-count','1');
        await top();
        final solutions=find.text('Варианты для цели 9,00');
        expect(solutions,findsOneWidget);
        await Scrollable.ensureVisible(tester.element(solutions),alignment:.08);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('grade-calculator-plan-1')),findsOneWidget);
        await save('12-Калькулятор');
        await choose('subject','Физика');
        await choose('rule','Простое среднее');
        await number('target','9,00');
        await number('count','2');
        await number('okr-count','0');
        await top();
        await save('13-Калькулятор-без-ОКР');
        await choose('subject','Электротехника');
        await choose('rule','Итоговая ОКР');
        await number('target','9,00');
        await top();
        await save('16-Итоговая-ОКР');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      });
    }
  }
}
