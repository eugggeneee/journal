<div align="center">

<img src="docs/logo.png" width="112" alt="Значок Journal для iOS">

# Journal

Дневник студента МГТЭК: расписание, отметки, пропуски и задания.<br>
Android и iOS. Без рекламы и аккаунтов, работает офлайн.

<a href="https://flutter.dev"><img src="https://img.shields.io/badge/Flutter-%2302569B.svg?style=for-the-badge&logo=Flutter&logoColor=white" alt="Flutter"></a>
<a href="https://github.com/eugggeneee/journal/releases/latest"><img src="https://img.shields.io/github/v/release/eugggeneee/journal?style=for-the-badge&label=%D1%81%D1%82%D0%B0%D0%B1%D0%B8%D0%BB%D1%8C%D0%BD%D0%B0%D1%8F&logo=github&logoColor=white&color=121011" alt="Текущий стабильный релиз"></a>
<a href="https://github.com/eugggeneee/journal/releases?q=beta&expanded=true"><img src="https://img.shields.io/github/v/release/eugggeneee/journal?include_prereleases&filter=v%2A-beta.%2A&sort=semver&style=for-the-badge&label=%D0%B1%D0%B5%D1%82%D0%B0&logo=github&logoColor=white&color=121011" alt="Текущий beta-релиз"></a>
<a href="https://dart.dev"><img src="https://img.shields.io/badge/dart-%230175C2.svg?style=for-the-badge&logo=dart&logoColor=white" alt="Dart"></a>
<a href="https://developer.android.com"><img src="https://img.shields.io/badge/Android-%233DDC84.svg?style=for-the-badge&logo=android&logoColor=white" alt="Android"></a>
<a href="https://developer.apple.com/ios/"><img src="https://img.shields.io/badge/iOS-%23000000.svg?style=for-the-badge&logo=ios&logoColor=white" alt="iOS"></a>
<a href="https://github.com/eugggeneee/journal/actions/workflows/ci.yml"><img src="https://img.shields.io/badge/github%20actions-%232671E5.svg?style=for-the-badge&logo=githubactions&logoColor=white" alt="GitHub Actions"></a>
<a href="https://eugggeneee.github.io/journal/"><img src="https://img.shields.io/badge/github_pages-%23222222.svg?style=for-the-badge&logo=githubpages&logoColor=white&logoSize=auto" alt="GitHub Pages"></a>
<a href="LICENSE"><img src="https://img.shields.io/github/license/eugggeneee/journal?style=for-the-badge" alt="MIT license"></a>

</div>

> [!NOTE]
> Неофициальное приложение. Расписание берётся с общедоступной страницы сайта колледжа и может отличаться от актуального.

## Возможности

- **Главная.** В верхней карточке видны текущая пара, крупный отсчёт до звонка, ход дня и три показателя журнала. Ниже расположены действия текущей пары и следующая пара. Блоки можно скрывать и переставлять. Во время пары здесь можно поставить отметку, отметить пропуск и записать свою пометку. Нажатие на номер в «Ходе дня» открывает пару.
- **Расписание.** Неделя листается свайпом. Часы идут по вертикали, занятия занимают своё время в сетке. Карточки чередуют два близких нейтральных тона при смене предмета. Одинаковые пары подряд сохраняют одну заливку. На телефоне виден один день, на широком экране можно сопоставить семь дней по одной шкале. В меню выбранной даты можно отметить весь день или изменить звонки. На карточке видны предметы подгрупп, кабинеты, преподаватели, пометки, пропуск, задания и сроки. Загруженные дни открываются без интернета.
- **Отметки.** Шкала 1-10, предмет, тип работы, заметка. Средний балл и динамика по предметам, цель по предмету и прогноз: сколько нужно получить, чтобы дотянуть.
- **Пропуски.** Отметка у пары или на весь день, уважительная причина, лимиты 10 часов в месяц и 72 часа в семестр с предупреждениями заранее, календарь месяца с тепловой картой.
- **Задания.** Домашнее задание и заметки к парам со сроком, отметка «сделано», напоминание на главной.
- **Оформление.** Material 3 Expressive, светлая и тёмная темы, 20 цветовых тем со своим значком, цвета обоев на Android 12+, настраиваемые анимации.
- **Данные.** Отмена любого действия, резервная копия в файл .json или через буфер обмена.

При первом запуске выберите группу и подтвердите звонки для будней, субботы и сокращённого дня. Каждый профиль можно выбрать из шаблонов или настроить вручную.

## Установка

Выберите платформу и канал. На странице установки указаны версия, размер файла и действия на устройстве.

| Платформа | Стабильная версия | Бета-версия |
|---|---|---|
| iPhone и iPad | [AltStore Classic или IPA](https://eugggeneee.github.io/journal/install/?platform=ios) | [Бета-источник и IPA](https://eugggeneee.github.io/journal/install/?platform=ios&channel=beta) |
| Android | [APK или Obtainium](https://eugggeneee.github.io/journal/install/?platform=android) | [Бета через APK или Obtainium](https://eugggeneee.github.io/journal/install/?platform=android&channel=beta) |

[Все выпуски](https://eugggeneee.github.io/journal/releases/) · [Помощь](https://eugggeneee.github.io/journal/help/) · [Сопровождение сайта](docs/SITE.md)

## Архитектура сайта

Сайт — статический Pages-артефакт с четырьмя основными страницами и страницей 404:

| Слой | Адрес | Ответственность |
|---|---|---|
| Главная | `/journal/` | Лендинг, интерактивный учебный день, палитры и быстрый переход к установке |
| Установка | `/journal/install/` | iPhone/Android, стабильный/бета-канал, AltStore Classic, IPA, APK и Obtainium |
| Выпуски | `/journal/releases/` | Единая лента карточек релизов, фильтр, заметки, SHA-256 и ссылки на файлы |
| Помощь | `/journal/help/` | FAQ, обратная связь с шифрованием и приватность |

`scripts/site/inputs.py` получает данные GitHub Releases и ветки `screenshots`; `scripts/site/build.py` собирает HTML, AltStore-каталоги, QR-коды, хешированные CSS/JS/шрифты и `media/sources.json`. Контент страниц разделён по файлам `home.py`, `install.py`, `archive.py`, `help_pages.py`, общая оболочка и навигация находятся в `layout.py`. Скриншоты и мокапы подключаются абсолютными raw-адресами ветки `screenshots` для главной, карточек выпусков и технических каталогов; отдельная страница кадров приложения на сайте не генерируется.

Сайт намеренно не генерирует страницы-обёртки для каждого выпуска, отдельные iOS/Android-маршруты и старые языковые/legacy HTML-редиректы: релизы раскрываются карточками на одной странице, а все новые ссылки ведут прямо на канонические разделы. Технические `/journal/ios/*.json` и `/journal/ios/icon.png` сохраняются для AltStore.

Внешняя иконка закреплена в [пакете вариантов](docs/design/icon-variants/): `journal-light.png`, `journal-dark.png` и `journal-tinted.png` сохраняют точные пиксели референса, а углы обрезаны прозрачной iOS‑style squircle‑маской без изменения колокольчика. Сайт, README, GitHub Release и AltStore используют эти варианты; единственное исключение — нативный iOS/Android‑рендер внутри уже установленного приложения.

<details>
<summary>Проверка файла</summary>

```bash
sha256sum -c SHA256SUMS.txt
gh attestation verify Journal-vX.Y.Z-android.apk --repo eugggeneee/journal
```

</details>

## Скриншоты интерфейса

<p align="center">
  <img alt="Главная в стабильной версии Journal" src="https://raw.githubusercontent.com/eugggeneee/journal/screenshots/pack/stable/ios/light/home-default-framed-light.webp" width="31%">
  <img alt="Расписание в стабильной версии Journal" src="https://raw.githubusercontent.com/eugggeneee/journal/screenshots/pack/stable/ios/light/schedule-framed-light.webp" width="31%">
  <img alt="Журнал отметок в стабильной версии Journal" src="https://raw.githubusercontent.com/eugggeneee/journal/screenshots/pack/stable/ios/light/grades-framed-light.webp" width="31%">
</p>

[Версия и номер сборки на снимках](https://raw.githubusercontent.com/eugggeneee/journal/screenshots/pack/stable/build.json)

[Стабильная галерея](https://github.com/eugggeneee/journal/tree/screenshots/pack/stable) и [галерея последней снятой беты](https://github.com/eugggeneee/journal/tree/screenshots/pack/beta) содержат одинаковые экраны iPhone в двух режимах оформления и главную во всех 20 цветовых темах. Для каждого кадра доступны светлый и тёмный корпус на прозрачном фоне. [Фирменные макеты Journal](https://github.com/eugggeneee/journal/tree/screenshots/pack/stable/mockups) и [обе рамки PNG](https://github.com/eugggeneee/journal/tree/screenshots/pack/stable/frames) можно скачать отдельно. Каждый из четырёх макетов доступен в светлой и тёмной теме. На бета-макетах рядом с Journal стоит плашка «бета». На каждом снимке вымышленные данные группы 0000. [Скачать ZIP с исходниками и рамками](https://github.com/eugggeneee/journal/archive/refs/heads/screenshots.zip). [Как собрать новый пак](docs/screenshots/README.md)

## Конфиденциальность

- Отметки, пропуски и настройки хранятся только на устройстве.
- Расписание загружается с сайта колледжа. Для проверки обновлений приложение запрашивает последний стабильный релиз на GitHub. Номер установленной версии виден в настройках.
- Нет аккаунтов, рекламы и аналитики.

## Вопросы

<details>
<summary>Нужен ли интернет?</summary>

Для загрузки расписания и проверки обновлений. Уже загруженные дни, отметки и пропуски доступны без сети.

</details>

<details>
<summary>Почему расписание может отличаться от актуального?</summary>

Приложение читает общедоступную страницу сайта колледжа и не является официальным. Если колледж изменил расписание после загрузки, данные в приложении устареют.

</details>

<details>
<summary>Почему на iPhone приложение нужно переподписывать?</summary>

С бесплатным Apple ID подпись действует 7 дней. Магазин может продлевать её в фоне. Если фоновое продление пропущено, нажмите **Refresh** в **My Apps** до истечения подписи. AltStore Classic для этого нужен доступ к AltServer.

</details>

<details>
<summary>Как не потерять данные при смене телефона?</summary>

Перед переездом сделайте резервную копию через буфер обмена: данные хранятся только на устройстве.

</details>

## Разработка

Нужны Flutter 3.47 или новее и Python 3.10 или новее.

```bash
flutter create --platforms=android,ios --org eugggeneee --project-name journal .
flutter pub get
flutter analyze
flutter test
python3 scripts/project/check.py
flutter run
```

Папки `android/` и `ios/` не хранятся в репозитории: их создаёт `flutter create`. Идентификатор приложения: `eugggeneee.journal`. Перед коммитом выполните `python3 scripts/project/check.py`.

| Документ | Содержание |
|---|---|
| [AGENTS.md](AGENTS.md) | Вход для агентов: карта проекта, настройка и выбор скилла |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Порядок работы и проверки перед коммитом |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Структура проекта, слои, данные |
| [docs/STYLE.md](docs/STYLE.md) | Правила кода и интерфейса |
| [docs/COMMITS.md](docs/COMMITS.md) | Формат коммитов |
| [docs/VERSIONING.md](docs/VERSIONING.md) | Нумерация версий |
| [docs/RELEASING.md](docs/RELEASING.md) | Выпуск релиза и ключ подписи |
| [docs/PRERELEASES.md](docs/PRERELEASES.md) | Тестовые версии |
| [docs/TESTING.md](docs/TESTING.md) | Автоматические и ручные проверки |
| [SECURITY.md](SECURITY.md) | Сообщения об уязвимостях |
| [CHANGELOG.md](CHANGELOG.md) | История изменений |
| [docs/GRAPHIFY-AI.md](docs/GRAPHIFY-AI.md) | Обязательный гайд по графу проекта для ИИ |

<div align="center"><sub>Лицензия <a href="LICENSE">MIT</a></sub></div>

[Граф файлов и связей проекта](graphify/README.md)
