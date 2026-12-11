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

1. Перейти в корень своего checkout: должна быть видна папка `graphify/`. В примерах используется `python3`; в Windows можно использовать `py -3`.
2. Проверить, соответствует ли переносимый снимок зафиксированному дереву текущего коммита:

   ```sh
   python3 scripts/project/graph.py --check
   ```

3. Если снимок устарел, не считать его полным. Для локальной проверки можно построить снимок по нужному коммиту (подготовка Graphify: [graphify/README.md](../graphify/README.md)):

   ```sh
   python3 scripts/project/graph.py --ref HEAD
   python3 scripts/project/graph.py --check --ref HEAD
   ```

   Генератор читает только Git-дерево `--ref`, а не рабочую папку. Незакоммиченные правки проверяйте в исходниках и тестах, даже когда снимок `HEAD` свежий.

4. Для точечного поиска распаковать снимок и использовать `graphify explain`:

   ```sh
   python3 -c "import gzip,pathlib; pathlib.Path('build').mkdir(exist_ok=True); pathlib.Path('build/graph.json').write_bytes(gzip.open('graphify/graph.json.gz').read())"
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

[Workflow «Граф проекта»](../.github/workflows/graph.yml) обновляет переносимый снимок автоматически после изменений в `main`. Он проверяет результат и записывает отдельным коммитом только `graphify/graph.json.gz`, `graphify/manifest.json` и `graphify/REPORT.md`. Обычному PR не нужно дублировать этот снимок; локальная генерация полезна для проверки конкретного коммита или диагностики workflow.

Не добавляйте придуманные связи вручную, не подменяйте переносимый снимок каталогом `graphify-out/` и не удаляйте узлы файлов только потому, что инструмент не распознал формат. Проверки самих изменений выполняются по [TESTING.md](TESTING.md).
