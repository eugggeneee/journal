import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/sheets/sheet.dart';
import 'package:journal/ui/kit/sheets/select_sheet.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final (kind, width) in [
    ('sheet', 390.0),
    ('wide', 800.0),
    ('dialog', 390.0),
  ]) {
    testWidgets(
      '$kind: один маршрут до кадра, дочерний выбор и отмена остаются доступны',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width, 840);
        addTearDown(t.view.reset);
        late BuildContext host;
        late Future<String?> first;
        String? duplicate = 'pending', nested = 'pending';
        Future<String?> open(BuildContext c, WidgetBuilder build) =>
            kind == 'dialog'
            ? showJournalDialog<String>(c, build)
            : showAdaptiveSheet<String>(c, build);
        Widget panel(BuildContext panel) => Material(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Выбор действий'),
                TextButton(
                  onPressed: () {
                    open(
                      panel,
                      (child) => Material(
                        child: TextButton(
                          onPressed: () => Navigator.pop(child, 'chosen'),
                          child: const Text('Подтвердить выбор'),
                        ),
                      ),
                    ).then((v) => nested = v);
                  },
                  child: const Text('Выбрать предмет'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(panel),
                  child: const Text('Закрыть панель'),
                ),
              ],
            ),
          ),
        );
        await t.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (c) {
                host = c;
                return const Scaffold(body: Text('Главная'));
              },
            ),
          ),
        );
        first = open(host, panel);
        open(host, panel).then((value) => duplicate = value);
        await t.pumpAndSettle();
        expect(
          duplicate,
          isNull,
          reason: 'Второй синхронный запрос со старого экрана должен завершиться без нового маршрута.',
        );
        expect(
          find.text('Выбор действий', skipOffstage: false),
          findsOneWidget,
        );
        await t.tap(find.text('Выбрать предмет'));
        await t.pumpAndSettle();
        expect(find.text('Подтвердить выбор'), findsOneWidget);
        await t.tap(find.text('Подтвердить выбор'));
        await t.pumpAndSettle();
        expect(nested, 'chosen');
        await t.tap(find.text('Закрыть панель'));
        await t.pumpAndSettle();
        expect(await first, isNull);
        // A caller such as LessonDetails can intentionally hand over to the Navigator's own context.
        final nav = Navigator.of(host);
        final after = open(
          nav.context,
          (_) => const Material(child: Text('Данные записи')),
        );
        await t.pumpAndSettle();
        expect(find.text('Данные записи'), findsOneWidget);
        nav.pop('done');
        await t.pumpAndSettle();
        expect(await after, 'done');
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'смена выбора на редактор сразу после pop не требует ожидания анимации',
    (t) async {
      late BuildContext page;
      String? result;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              page = c;
              return const Scaffold();
            },
          ),
        ),
      );
      final opened = showAdaptiveSheet<void>(
        page,
        (sheet) => Material(
          child: TextButton(
            child: const Text('Открыть редактор'),
            onPressed: () {
              Navigator.pop(sheet);
              showAdaptiveSheet<String>(
                page,
                (ctx) => Material(
                  child: TextButton(
                    child: const Text('Готово'),
                    onPressed: () => Navigator.pop(ctx, 'saved'),
                  ),
                ),
              ).then((v) => result = v);
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Открыть редактор'));
      await t.pumpAndSettle();
      await opened;
      expect(find.text('Готово'), findsOneWidget);
      await t.tap(find.text('Готово'));
      await t.pumpAndSettle();
      expect(result, 'saved');
    },
  );
  for (final from in ['выбор', 'действие', 'подтверждение']) {
    testWidgets(
      '$from: второй callback закрытой шторки не закрывает родителя и не повторяет запись',
      (t) async {
        late BuildContext host;
        late BuildContext page;
        await t.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (c) {
                host = c;
                return const Scaffold();
              },
            ),
          ),
        );
        Navigator.of(host).push(
          MaterialPageRoute<void>(
            builder: (c) {
              page = c;
              return const Scaffold(body: Text('Экран предмета'));
            },
          ),
        );
        await t.pumpAndSettle();
        var commits = 0;
        late VoidCallback fire;
        if (from == 'подтверждение') {
          final result = confirmDialog(
            page,
            title: 'Сохранить?',
            message: 'Записать один раз',
            confirmLabel: 'Подтвердить',
          );
          await t.pumpAndSettle();
          fire = t
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Подтвердить'),
              )
              .onPressed!;
          result.then((yes) {
            if (yes) commits++;
          });
        } else {
          showSelectSheet<int>(
            page,
            title: 'Предмет',
            options: const [MenuOption(1, 'Математика')],
            onSelected: (_) {
              commits++;
            },
            actions: [
              MenuAction(
                icon: Icons.add,
                label: 'Добавить',
                onTap: () {
                  commits++;
                },
              ),
            ],
          );
          await t.pumpAndSettle();
          fire = t
              .widget<OptionTile>(
                find.widgetWithText(
                  OptionTile,
                  from == 'выбор' ? 'Математика' : 'Добавить',
                ),
              )
              .onTap;
        }
        fire();
        fire();
        await t.pumpAndSettle();
        expect(commits, 1);
        expect(find.text('Экран предмета'), findsOneWidget);
        expect(ModalRoute.of(page)!.isCurrent, isTrue);
        expect(t.takeException(), isNull);
      },
    );
  }
}
