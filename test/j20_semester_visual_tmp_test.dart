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
import 'package:journal/ui/settings/settings_pages.dart';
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
          ('a','Математика',6,'Ответ',-7),('b','Математика',8,'Ответ',-6),
          ('c','Математика',10,'ОКР',-5),('d','Математика',9,'ОКР',-4),
          ('e','Информатика',8,'Ответ',-3),('f','Информатика',10,'ОКР',-2),
          ('g','Физика',9,'Ответ',-1),
        ]) {
          store.saveGrade(Grade(id:id,subject:subject,value:value,kind:kind,date:addDays(today(),day)));
        }
        final key=GlobalKey();
        Future<void> mount(Widget page, {bool pushed = false}) async {
          final nav = GlobalKey<NavigatorState>();
          await tester.pumpWidget(RepaintBoundary(
            key:key,
            child: MaterialApp(
              navigatorKey:nav,
              debugShowCheckedModeBanner: false,
              key:UniqueKey(),
              theme: AppTheme.themeFor('auto',brightness),
              builder:(context,navigator)=>MediaQuery(
                data:MediaQuery.of(context).copyWith(disableAnimations:true),
                child:StoreScope(store:store,repo:ScheduleRepo(store),child:navigator!),
              ),
              home:pushed ? const Scaffold() : Scaffold(body:page),
            ),
          ));
          await tester.pumpAndSettle();
          if (pushed) {
            nav.currentState!.push<void>(MaterialPageRoute<void>(builder: (_) => page));
            await tester.pumpAndSettle();
            expect(nav.currentState!.canPop(), isTrue);
          }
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
        await mount(const AbsenceSettingsPage(),pushed:true);
        await tap(find.text('Завершить 1-й семестр'));
        await save('05-Сброс-семестра');
        await tap(find.byKey(const ValueKey('semester-grade-e')));
        await save('06-Выбор-отметки');
        await tap(find.text('Выбрать все'));
        await save('07-Выбраны-все');
        await tap(find.text('Продолжить'));
        await save('08-Подтверждение-удаления');
        await tap(find.text('Отмена'));
        await tap(find.text('Завершить 1-й семестр'));
        await tap(find.text('Сохранить все отметки'));
        await save('09-Завершение-без-удаления');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      });
    }
  }
}
