# Участие в проекте

## Перед началом

Для агентов начальная точка: [AGENTS.md](AGENTS.md). В нём карта проекта, скиллы и проверки по типу задачи.

1. Прочитать документы: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/STYLE.md](docs/STYLE.md), [docs/COMMITS.md](docs/COMMITS.md), [docs/VERSIONING.md](docs/VERSIONING.md), [docs/TESTING.md](docs/TESTING.md).
2. Подготовить окружение: команды в [README.md](README.md#разработка).

## Порядок работы

1. Создать ветку от `main`: `feat/короткое-имя`, `fix/короткое-имя`, `docs/короткое-имя`.
2. Внести изменение; логику в `lib/logic` и `lib/data` менять вместе с тестами, исправление ошибки начинать с теста ([docs/TESTING.md](docs/TESTING.md)).
3. Добавить запись в `CHANGELOG.md`, раздел `[Не выпущено]`, если меняется поведение для пользователя. Для каждого логического изменения указывать локальные дату и время по `Europe/Minsk` в формате `YYYY-MM-DD HH:mm Europe/Minsk`; несколько коммитов одной задачи объединяются в одну запись.
4. Общие элементы интерфейса добавлять в `lib/ui/kit`; длительности и кривые брать из `Motion`, цвета из темы.
5. Изменилась структура папок, правила или команды: обновить `docs/ARCHITECTURE.md` и связанные документы в том же коммите.
6. Не вносить в коммит неиспользуемые файлы, закомментированный код и временные артефакты. Служебные файлы и каталоги (`__pycache__`, `.idea`, `.dart_tool`, `build`, `.metadata`, `*.iml`) можно оставить локально, но не добавлять в Git. После создания платформенных папок не включать создаваемый шаблоном демонстрационный тест: порядок действий указан в [README.md](README.md#разработка).
7. Выполнить проверки после каждого изменения:
   ```bash
   python3 scripts/project/check.py
   flutter analyze
   flutter test
   ```
8. Закоммитить по [docs/COMMITS.md](docs/COMMITS.md) и открыть pull request.

## Проверка документации

1. Определите, какое действие, ограничение или команда изменились. Обновите соответствующие страницы в `docs/handbook/` в том же PR. Если поведение не изменилось, примените [порядок обоснованного пересмотра](docs/handbook/reference/maintenance.md), а не косметическую правку текста.
2. Если изменились вычисляемые данные, выполните `python3 scripts/docs_sync.py --write`, просмотрите diff и включите его в PR. Не редактируйте генерируемую страницу вручную.
3. Из корня репозитория в виртуальном окружении Python выполните:

   ```bash
   python3 -m pip install --require-hashes -r docs/site/requirements.txt
   python3 scripts/docs_sync.py --check
   python3 scripts/docs_sync.py --check --base origin/main
   python3 -m unittest discover -s scripts -p 'docs_sync_*test.py'
   python3 -m unittest discover -s test/project -p 'docs_*_test.py'
   preview="$(mktemp -d)"
   python3 scripts/build_docs.py --output "$preview/docs"
   python3 -m http.server 8000 --bind 127.0.0.1 --directory "$preview"
   ```

   Для сравнения с `origin/main` нужна актуальная копия базовой ветки. Проверьте результат по адресу `http://localhost:8000/docs/`: изменённую страницу, ссылки и общий сценарий со смартфона или узкого окна. Отмечайте в PR только действительно выполненные проверки. Готовый HTML не коммитьте.
4. После слияния в `main` GitHub Actions собирает [сайт](https://eugggeneee.github.io/journal/docs/) и сохраняет [источник AltStore](https://eugggeneee.github.io/journal/altstore.json) в том же артефакте. При ошибке сборки новая версия не отправляется в Pages. Публикация документации не создаёт тег приложения.

## Правила

- Flutter закреплён в `.fvmrc`, зависимости приложения — в корневом `pubspec.lock`. При осознанном обновлении проверяйте оба файла в PR; CI использует `flutter pub get --enforce-lockfile`.

- Один pull request, одна задача; один коммит, одно логическое изменение.
- Версию вручную меняют только релизным коммитом и пред-релизом ([docs/VERSIONING.md](docs/VERSIONING.md)).
- Формат коммитов и заголовок pull request совпадают: [docs/COMMITS.md](docs/COMMITS.md).
- Нельзя добавлять: эмодзи, секреты, ключи, платформенные папки (`android/`, `ios/`), сборочные артефакты.
- Нельзя обходить проверки и правила слоёв, переписывать опубликованную историю `main` и перемещать теги.
- Уязвимости не обсуждаются в issues: [SECURITY.md](SECURITY.md).

## Выпуск

Только владелец проекта: [docs/RELEASING.md](docs/RELEASING.md), тестовые версии: [docs/PRERELEASES.md](docs/PRERELEASES.md).
