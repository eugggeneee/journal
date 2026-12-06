# Graphify для ИИ и сопровождения Journal

Graphify — обязательный локальный источник связей проекта. Он нужен, чтобы перед изменением понять владельца поведения, найти все потребители модели или API и не создавать параллельную реализацию. Для вопросов о коде, архитектуре, файлах, документации и влиянии изменения сначала выполняется запрос к графу, затем читаются найденные исходники.

## Где лежит граф

- `graphify/graph.json.gz` — переносимый полный снимок исходного дерева;
- `graphify/manifest.json` — commit, список файлов и хэши снимка;
- `graphify/REPORT.md` — краткий отчёт о покрытии;
- `graphify/README.md` — базовая справка и пример просмотра;
- `scripts/project/graph.py` — единственная точка обновления и проверки;
- `graphify-out/` — локальный граф после обычного запуска Graphify, не источник истины для коммита.

Снимок включает все файлы Git-дерева, включая файлы без извлечённых сущностей. Узлы `file:` гарантируют, что покрытие не ограничено только Dart-кодом.

## Обязательный порядок для ИИ

1. Перейти в корень репозитория `C:\Users\Eugene\Documents\Journal`.
2. Проверить переносимый снимок:

   ```powershell
   python scripts/project/graph.py --check
   ```

3. Если проверка сообщает, что граф устарел, обновить его после понимания текущего дерева:

   ```powershell
   python scripts/project/graph.py
   ```

4. Для точечного поиска распаковать снимок и использовать `graphify explain`:

   ```powershell
   New-Item -ItemType Directory -Force build | Out-Null
   python -c "import gzip,pathlib; pathlib.Path('build/graph.json').write_bytes(gzip.open('graphify/graph.json.gz').read())"
   graphify explain ScheduleRepo --graph build/graph.json
   graphify explain DayMark --graph build/graph.json
   ```

5. Проверить входящие и исходящие связи найденного узла, затем открыть только необходимые файлы. Граф — карта связей, а не замена чтению кода: фактическое поведение всегда сверяется с исходником и тестом.

## Полезные сущности Journal

- `ScheduleService`, `ScheduleRepo`, `FetchStatus`, `DayStatus` — загрузка, дедлайн и состояния расписания;
- `ScheduleParser`, `ParsedPage`, `ParsedRow` — источник всех групп и точные ФИО;
- `DaySchedule`, `DayMark`, `AppStore` — локальные модели и сохранение;
- `DayView`, `WeekView`, `HomePage`, `TeacherSchedulePage` — потребители расписания;
- `journal_theme.dart`, `AppTheme`, `AppPalette` — Material 3 роли, темы и контраст;
- `scripts/project/check.py`, `.github/workflows/ci.yml`, `.github/workflows/release.yml` — проверки и выпуск;
- `CHANGELOG.md`, `CONTRIBUTING.md`, `docs/TESTING.md` — процесс изменений.

## Обновление после изменений

После логического изменения исходников, тестов или документации:

```powershell
python scripts/project/graph.py
python scripts/project/graph.py --check
python scripts/project/check.py
flutter analyze
flutter test
```

В commit должны попасть только `graphify/graph.json.gz`, `graphify/manifest.json` и `graphify/REPORT.md`. Нельзя вручную добавлять придуманные связи, менять `graphify-out/` вместо переносимого снимка или удалять узлы только потому, что Graphify не смог распознать формат файла.
