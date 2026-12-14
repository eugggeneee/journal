<div align="center">

<img src="docs/logo.png" width="112" alt="Значок Journal для iOS">

# Journal

Дневник студента МГТЭК: расписание, отметки, пропуски и задания.<br>
Android и iOS. Без рекламы и аккаунтов, работает офлайн.

<!-- release-badges:start -->
<p>
  <a href="https://github.com/eugggeneee/journal/releases/tag/v1.1.0"><img src="docs/readme/stable.svg" alt="Стабильная версия 1.1.0"></a>
  <a href="https://github.com/eugggeneee/journal/releases/tag/v1.1.1-beta.6"><img src="docs/readme/beta.svg" alt="Бета-версия 1.1.1-beta.6"></a>
</p>
<!-- release-badges:end -->

</div>

> [!NOTE]
> Неофициальное приложение. Расписание берётся с общедоступной страницы сайта колледжа и может отличаться от актуального.

## Возможности

- **Главная.** В верхней карточке видны текущая пара, крупный отсчёт до звонка, ход дня и три показателя журнала. Ниже расположены действия текущей пары и следующая пара. Блоки можно скрывать и переставлять. Во время пары здесь можно поставить отметку, отметить пропуск и записать свою пометку. Нажатие на номер в «Ходе дня» открывает пару.
- **Расписание.** Неделя листается свайпом. Часы идут по вертикали, занятия занимают своё время в сетке. Карточки чередуют два близких нейтральных тона при смене предмета. Одинаковые пары подряд сохраняют одну заливку. На телефоне и планшете доступны один день и неделя по общей шкале. Если неделя не помещается на экране, её можно прокрутить по горизонтали. В меню выбранной даты можно отметить весь день или изменить звонки. На карточке видны предметы подгрупп, кабинеты, преподаватели, пометки, пропуск, задания и сроки. Загруженные дни открываются без интернета.
- **Отметки.** Шкала 1-10, предмет, тип работы, заметка. Средний балл и динамика по предметам, цель по предмету и прогноз: сколько нужно получить, чтобы дотянуть.
- **Пропуски.** Отметка у пары или на весь день, уважительная причина, лимиты 10 часов в месяц и 72 часа в семестр с предупреждениями заранее, календарь месяца с тепловой картой.
- **Задания.** Домашнее задание и заметки к парам со сроком, отметка «сделано», напоминание на главной.
- **Оформление.** Material 3 Expressive, светлая и тёмная темы, 20 цветовых тем со своим значком, цвета обоев на Android 12+, настраиваемые анимации.
- **Данные.** Отмена любого действия, резервная копия в файл .json или через буфер обмена.

При первом запуске выберите группу и подтвердите звонки для будней, субботы и сокращённого дня. Каждый профиль можно выбрать из шаблонов или настроить вручную.

## Установка

Две плашки релизов вверху показывают актуальные версии.

Выберите [стабильный выпуск](https://github.com/eugggeneee/journal/releases/latest) или [бета-версию](https://github.com/eugggeneee/journal/releases?q=beta&expanded=true). Файлы находятся в **Assets** выбранного релиза.

- **Android:** скачайте APK из Assets и установите его.
- **iPhone / iPad:** скачайте IPA из Assets. Сборку нужно подписать перед установкой.

<details>
<summary>Проверка файла</summary>

```bash
sha256sum -c SHA256SUMS.txt
gh attestation verify Journal-vX.Y.Z-android.apk --repo eugggeneee/journal
```

</details>

## Виджеты

В бета-версии 1.1.1-beta.7 доступны 17 виджетов главного экрана. «Отсчёт дня» показывает оставшееся время так же, как главная карточка Journal. На iPhone его можно добавить и на экран блокировки. В разделе **Настройки → Виджеты** можно выбрать палитру, иллюстрации и видимость кабинетов. Оценки, пропуски и тексты записей скрыты по умолчанию. Откройте Journal, чтобы обновить сохранённое расписание. Частотой обновлений управляет система.

На iOS 17 и новее при переподписи IPA нужно сохранить расширение JournalWidgets. Приложению и расширению требуется одна разрешённая группа `group.eugggeneee.journal`. При отсутствии права App Groups данные не будут доступны виджетам. В режимах прозрачности и тонирования iOS использует системную палитру.

[Галерея виджетов для iPhone 17 и Pixel 10](https://github.com/eugggeneee/journal/tree/screenshots/pack/widgets/beta) · [Как устроена съёмка](docs/screenshots/README.md)

## Скриншоты интерфейса

<p align="center">
  <img alt="Главная в стабильной версии Journal" src="https://raw.githubusercontent.com/eugggeneee/journal/screenshots/pack/stable/ios/light/home-default-framed-light.webp" width="31%">
  <img alt="Расписание в стабильной версии Journal" src="https://raw.githubusercontent.com/eugggeneee/journal/screenshots/pack/stable/ios/light/schedule-framed-light.webp" width="31%">
  <img alt="Журнал отметок в стабильной версии Journal" src="https://raw.githubusercontent.com/eugggeneee/journal/screenshots/pack/stable/ios/light/grades-framed-light.webp" width="31%">
</p>

[Версия и номер сборки на снимках](https://raw.githubusercontent.com/eugggeneee/journal/screenshots/pack/stable/build.json)

[Стабильная галерея](https://github.com/eugggeneee/journal/tree/screenshots/pack/stable) и [галерея последней снятой беты](https://github.com/eugggeneee/journal/tree/screenshots/pack/beta) показывают соответствующие версии Journal на iPhone в двух режимах оформления и главную во всех 20 цветовых темах. Для каждого кадра доступны светлый и тёмный корпус на прозрачном фоне. [Фирменные макеты Journal](https://github.com/eugggeneee/journal/tree/screenshots/pack/stable/mockups) и [рамки PNG](https://github.com/eugggeneee/journal/tree/screenshots/pack/stable/frames) можно скачать отдельно. Макеты доступны в светлой и тёмной теме, включая отдельную композицию первого запуска в новых выпусках. На бета-макетах рядом с Journal стоит плашка «бета». На каждом снимке вымышленные данные группы 0000. [Скачать ZIP с исходниками и рамками](https://github.com/eugggeneee/journal/archive/refs/heads/screenshots.zip). [Как собрать новый пак](docs/screenshots/README.md)

## Конфиденциальность

- Приложение хранит отметки, пропуски и настройки локально и не отправляет их на сервер. Экспортируемая копия содержит читаемые данные: храните её в защищённом месте.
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

С бесплатным Apple ID подпись действует 7 дней. Продлите подпись тем же инструментом, которым устанавливали приложение.

</details>

<details>
<summary>Как не потерять данные при смене телефона?</summary>

Перед переездом сделайте резервную копию. Journal хранит записи локально и не синхронизирует их; системная копия зависит от настроек устройства. Файл и текст копии не защищены паролем.

</details>

## Разработка

Для работы с исходниками на [Dart](https://dart.dev) нужны [Flutter](https://flutter.dev) из [`.fvmrc`](.fvmrc) и Python 3.10 или новее. [Результаты проверок CI](https://github.com/eugggeneee/journal/actions/workflows/ci.yml).

```bash
python3 scripts/project/create_native.py
```

Если подготовка платформ создала демонстрационный `test/widget_test.dart`, удалите только этот файл, убедившись, что он не отслеживается (`git ls-files -- test/widget_test.dart` ничего не выводит). Собственные тесты проекта остаются в `test/`.

```bash
flutter pub get --enforce-lockfile
flutter analyze
flutter test
python3 scripts/project/check.py
flutter run
```

Папки `android/` и `ios/` создаются локально. Скрипт подготовки сохраняет корневой `pubspec.lock`, который обычный `flutter create` перезаписывает. Идентификатор приложения: `eugggeneee.journal`. Перед коммитом выполните `python3 scripts/project/check.py`.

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
