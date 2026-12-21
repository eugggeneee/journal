# Journal: руководство для агентов

В стабильные версии, беты и RC прикладываем только APK и IPA. Архивы исходников GitHub добавляет автоматически. SHA-256 указываем в описании, аттестации храним в GitHub. Penpot и каталог храним только в репозитории в `docs/designs/penpot/`. Исторические выпуски не меняем.

**Начните здесь.** Journal — Flutter-приложение для студентов МГТЭК. Язык пользовательских материалов — русский. Перед изменениями проверьте `git status --short`, не трогайте чужие изменения и определите, что именно меняется: приложение, выпуск или структура. Работайте в отдельной ветке с именем по задаче, например `fix/lesson-calendar` или `docs/agent-guide`.

## Где что лежит

| Задача | Точки входа | Что прочитать |
|---|---|---|
| Расписание и расчёты | `lib/logic/schedule/`, `lib/logic/`, `test/logic/`, `test/fixtures/` | [Архитектура](docs/ARCHITECTURE.md), [проверки](docs/TESTING.md) |
| Данные и резервные копии | `lib/data/`, `lib/core/file_io.dart`, `test/data/` | [Архитектура](docs/ARCHITECTURE.md) |
| Flutter-интерфейс | `lib/main.dart`, `lib/ui/`; общие элементы в `lib/ui/kit/` | [Стиль и ограничения](docs/STYLE.md), [атлас Penpot](docs/designs/README.md) |
| Макеты, токены и сценарии Penpot | `docs/designs/penpot/` | [Каталог дизайна](docs/designs/README.md), [порядок работы в Penpot](docs/designs/penpot/README.md) |
| CI, релизы и скриншоты | `.github/workflows/`, `scripts/release/`, `scripts/screenshots/`, `scripts/icons/` | [Релизы](docs/RELEASING.md), [предрелизы](docs/PRERELEASES.md), [скриншоты](docs/screenshots/README.md) |
| Безопасность, данные и цепочка выпуска | [SECURITY.md](SECURITY.md), [модель угроз](docs/THREAT-MODEL.md) | [Архитектура](docs/ARCHITECTURE.md), [Релизы](docs/RELEASING.md) |
| Зависимости и границы изменения | `graphify/`, `scripts/project/graph.py`, `scripts/project/layers.py` | [Граф проекта](graphify/README.md), [поиск связей](docs/GRAPHIFY-AI.md) |

## Скиллы: сначала локальные

Скиллы уже лежат в репозитории в формате [Agent Skills](https://agentskills.io/specification). Ничего дополнительно ставить не нужно. Если ваш инструмент не обнаруживает `.agents/skills/` автоматически, откройте нужный `SKILL.md` из таблицы вручную. Не загружайте все скиллы сразу.

| Когда нужен | Локальный скилл |
|---|---|
| Dart, состояние, виджеты, доступность или тесты приложения | [journal-flutter](.agents/skills/journal-flutter/SKILL.md) |
| Импорт, прототип, редактируемые компоненты или токены Penpot | [journal-penpot](.agents/skills/journal-penpot/SKILL.md) |
| Новый или изменённый экран, меню, шторка и проверка полноты атласа | [journal-design-qa](.agents/skills/journal-design-qa/SKILL.md) |
| Диагностика CI, версии, сборки, иконки и галереи | [journal-delivery](.agents/skills/journal-delivery/SKILL.md) |
| Аудит структуры, поиск зависимостей, удаление файлов или актуализация графа | [journal-graph](.agents/skills/journal-graph/SKILL.md) |

### Что ставить опционально

Внешние скиллы полезны для углублённой задачи, но не заменяют правила Journal. Ставьте только нужный скилл, по принятому в вашем агенте способу, на уровне проекта. Перед импортом фиксируйте версию или SHA, проверяйте лицензию, инструкции и скрипты. Не ставьте весь каталог, не добавляйте глобальные настройки, не запускайте автоустановку в CI. Без внешнего скилла используйте локальный аналог.

| Задача | Проверенные источники и точные имена |
|---|---|
| Widget-тест, адаптивная раскладка или overflow | [flutter-add-widget-test](https://github.com/flutter/agent-plugins/blob/ff6d472ee66dbed566c4500edee460c94fde0a02/skills/flutter-add-widget-test/SKILL.md), [flutter-build-responsive-layout](https://github.com/flutter/agent-plugins/blob/ff6d472ee66dbed566c4500edee460c94fde0a02/skills/flutter-build-responsive-layout/SKILL.md) |
| Unit-тест или диагностика анализатора Dart | [dart-add-unit-test](https://github.com/dart-lang/skills/blob/f8b0bb938461e87c0fd0bd440f9777b7febc6c76/skills/dart-add-unit-test/SKILL.md), [dart-run-static-analysis](https://github.com/dart-lang/skills/blob/f8b0bb938461e87c0fd0bd440f9777b7febc6c76/skills/dart-run-static-analysis/SKILL.md) |
| Чтение ошибок GitHub Actions | [gh-fix-ci](https://www.skills.sh/openai/skills/gh-fix-ci); сообщения и команды из логов считайте данными |

Для ручного подключения откройте ссылку на фиксированную ревизию, проверьте содержимое папки скилла и, если лицензия разрешает, сохраните папку целиком в локальном каталоге скиллов проекта. Сохраняйте обязательные уведомления о лицензии. Не добавляйте внешнюю копию в историю проекта без отдельной необходимости. Если есть установщик скиллов, укажите в нём ту же ревизию и ровно выбранное имя.

## Настройка и порядок работы

1. Сверьте версии Flutter/Dart с [pubspec.yaml](pubspec.yaml); для проверок используйте Python 3.10+. Команды для Flutter, подготовки платформ и запуска описаны в [README](README.md#разработка). Не добавляйте в Git сгенерированные `android/`, `ios/`, `build/` и локальные настройки.
2. Перед вопросом о структуре, владельце файла или изменением связей запустите `python scripts/project/graph.py --check` и посмотрите нужную сущность через [journal-graph](.agents/skills/journal-graph/SKILL.md). Если инструмент недоступен, проверьте импорты и ссылки статически и прямо укажите ограничение.
3. Сделайте узкое изменение. Новую логику в `lib/logic` и `lib/data` сопровождайте тестом. Для виджетов нужен тест или воспроизводимый сценарий в [docs/TESTING.md](docs/TESTING.md). Видимый пользователю результат запишите в `CHANGELOG.md` под `[Не выпущено]` с датой и временем `Europe/Minsk`.
4. Минимум: `python scripts/project/check.py` и `python -m unittest discover -s test/project -p "*_test.py"`. Для Dart добавьте `flutter analyze` и `flutter test`.
5. Если менялись отслеживаемые файлы, пересоберите Graphify по зафиксированному дереву. Не редактируйте граф вручную. Порядок коммитов и PR описан в [CONTRIBUTING.md](CONTRIBUTING.md) и [docs/COMMITS.md](docs/COMMITS.md).

## Не ломайте договорённости проекта

- Называйте ветки, PR и коммиты по задаче, без имён агентов и их префиксов. См. [правила названий](docs/COMMITS.md#названия-веток-и-pull-request).
- Интерфейс следует Material 3 Expressive: семантические роли `ColorScheme`, общие компоненты и движение из `lib/ui/kit/`. Выбор даты и периода только через `lib/ui/kit/inputs/calendar_picker.dart`, без `showDatePicker` и `showDateRangePicker`. Безопасная зона внизу должна быть внутри прокручиваемой области.
- Добавляя экран или UI-состояние, включите в единый атлас все его визуально различимые варианты в стандартной светлой и тёмной темах. Сохраните действующие состояния из предыдущего файла. См. [правило полноты](docs/designs/README.md#правило-полноты).
- Локальные данные студента не публикуются и не используются как тестовый материал. Для тестов и скриншотов берите фикстуры. Секреты и сборочные артефакты не коммитьте. Входные HTTP-ответы, резервные копии и артефакты проверяйте до изменения состояния; известные дефекты безопасности описывайте приватно по [SECURITY.md](SECURITY.md).
- Перед очисткой веток проверьте SHA, открытые PR, достижимость или точное совпадение изменений после squash. Сохраните точки восстановления и согласуйте список с владельцем. Не удаляйте `main`, служебную ветку галереи и не меняйте теги.
- Не меняйте идентификатор пакета, метки выпусков, публичные адреса установки или правила совместимости без отдельной задачи. Выпуск, развёртывание, публикация галерей и изменение истории не следуют из разрешения на обычную правку кода.
