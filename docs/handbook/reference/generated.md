# Паспорт приложения

Параметры взяты из исходников этой ревизии, а не с устройства и не из списка опубликованных релизов.

## Сборка и данные

| Параметр | Значение | Источник |
| --- | --- | --- |
| Версия в рабочем дереве | `1.1.1-beta.24+100` | [pubspec.yaml](../../../pubspec.yaml) |
| Dart SDK | `>=3.13.0 <4.0.0` | [pubspec.yaml](../../../pubspec.yaml) |
| Ограничение Flutter SDK | `>=3.47.0` | [pubspec.yaml](../../../pubspec.yaml) |
| Закреплённая версия Flutter | `3.50.3` | [.fvmrc](../../../.fvmrc) |
| Целевая минимальная iOS расширения WidgetKit | 17.0 | [scripts/widgets/project.py](../../../scripts/widgets/project.py) |
| Версия формата, записываемого JournalEncoder | 3 | [lib/data/journal_encoder.dart](../../../lib/data/journal_encoder.dart) |

Ограничение SDK и закреплённая версия для сборки — не одно и то же. Целевая iOS расширения не задаёт минимальную версию всего приложения.

## Главная навигация

Порядок вкладок в [Shell](../../../lib/ui/app/shell.dart): Главная → Расписание → Отметки → Пропуски.

## Виджеты в новой галерее

Публичный каталог [JournalWidgetKind](../../../lib/logic/widget_catalog_v2.dart) использует следующие ключи. Идентификаторы для совместимости со старыми установками сюда не включены.

| Ключ | Название |
| --- | --- |
| `now` | Сейчас |
| `schedule` | Расписание |
| `tasks` | Задания |
| `grades` | Отметки |
| `absences` | Пропуски |
| `week` | Неделя |
| `actions` | Действия |

## Цветовые темы

Таблица из [assets/icons/palette.json](../../../assets/icons/palette.json) перечисляет исходные цвета палитр. Это не готовые цвета всех кнопок и поверхностей.

| Палитра | Ключ | Исходный цвет |
| --- | --- | --- |
| Стандартная | `default` | `#3B5BDB` |
| Чёрно-белая | `mono` | `#757575` |
| Красная | `red` | `#F44336` |
| Розовая | `pink` | `#E91E63` |
| Пурпурная | `purple` | `#9C27B0` |
| Фиолетовая | `deepPurple` | `#673AB7` |
| Индиго | `indigo` | `#3F51B5` |
| Синяя | `blue` | `#2196F3` |
| Голубая | `lightBlue` | `#03A9F4` |
| Бирюзовая | `cyan` | `#00BCD4` |
| Изумрудная | `teal` | `#009688` |
| Зелёная | `green` | `#4CAF50` |
| Салатовая | `lightGreen` | `#8BC34A` |
| Лаймовая | `lime` | `#CDDC39` |
| Жёлтая | `yellow` | `#FFEB3B` |
| Янтарная | `amber` | `#FFC107` |
| Оранжевая | `orange` | `#FF9800` |
| Коралловая | `deepOrange` | `#FF5722` |
| Коричневая | `brown` | `#795548` |
| Серо-синяя | `blueGrey` | `#607D8B` |

## Карта интерфейса

Символы, найденные [сканером](../../../scripts/screenshots/app_route_inventory.py), сопоставлены с [реестром съёмки](../../../scripts/screenshots/app_route_catalog.json). Наличие сценария не доказывает, что в этом запуске снят свежий кадр. Карта не перечисляет все внутренние диалоги и состояния ОС.

| Символ | Статус | Сцена |
| --- | --- | --- |
| [`_RangePage`](../../../lib/ui/kit/inputs/calendar_picker.dart) | Сценарий съёмки | `teacher-schedule-range` |
| [`AbsenceSettingsPage`](../../../lib/ui/settings/absence_settings.dart) | Сценарий съёмки | `absence-settings` |
| [`AbsencesPage`](../../../lib/ui/absences/absences_page.dart) | Сценарий съёмки | `absences` |
| [`AlertSettingsPage`](../../../lib/ui/settings/alert_settings.dart) | Сценарий съёмки | `notifications` |
| [`BehaviorSettingsPage`](../../../lib/ui/settings/behavior_settings.dart) | Сценарий съёмки | `behavior` |
| [`BellsPage`](../../../lib/ui/settings/bells_page.dart) | Сценарий съёмки | `bells-week` |
| [`DataSettingsPage`](../../../lib/ui/settings/data_settings.dart) | Сценарий съёмки | `data` |
| [`EmptyRecordsPage`](../../../lib/ui/kit/components/empty_records.dart) | Сценарий съёмки | `grades-empty` |
| [`GradesPage`](../../../lib/ui/grades/grades_page.dart) | Сценарий съёмки | `grades` |
| [`HomeLayoutPage`](../../../lib/ui/settings/home_layout_page.dart) | Сценарий съёмки | `layout` |
| [`HomePage`](../../../lib/ui/home/home_page.dart) | Сценарий съёмки | `home-default` |
| [`LargePage`](../../../lib/ui/kit/components/page_layout.dart) | Общий элемент | Не назначена |
| [`OnboardingFlow`](../../../lib/ui/onboarding/onboarding.dart) | Сценарий съёмки | `welcome-1` |
| [`openGroupPicker`](../../../lib/ui/settings/group_picker.dart) | Сценарий съёмки | `group` |
| [`openRelease`](../../../lib/ui/app/release_link.dart) | Внешний переход | Не назначена |
| [`pickDay`](../../../lib/ui/kit/sheets/sheet.dart) | Сценарий съёмки | `date-picker` |
| [`pickMinutes`](../../../lib/ui/settings/bells_page.dart) | Сценарий съёмки | `bell-time-picker` |
| [`SchedulePage`](../../../lib/ui/schedule/schedule_page.dart) | Сценарий съёмки | `schedule` |
| [`ScheduleSettingsPage`](../../../lib/ui/settings/schedule_settings.dart) | Сценарий съёмки | `schedule-settings` |
| [`SettingsHomePage`](../../../lib/ui/settings/settings_home.dart) | Сценарий съёмки | `settings` |
| [`showAbsenceForm`](../../../lib/ui/absences/absence_sheet.dart) | Сценарий съёмки | `absence-form` |
| [`showAbsenceSheet`](../../../lib/ui/absences/absence_sheet.dart) | Сценарий съёмки | `absence-quick-chooser` |
| [`showBellsSheet`](../../../lib/ui/settings/bells_sheet.dart) | Сценарий съёмки | `schedule-bells` |
| [`showDayPicker`](../../../lib/ui/kit/inputs/calendar_picker.dart) | Сценарий съёмки | `date-picker` |
| [`showFeedbackAction`](../../../lib/ui/kit/components/feedback.dart) | Общий элемент | Не назначена |
| [`showGradeCalculator`](../../../lib/ui/grades/grade_calculator_sheet.dart) | Сценарий съёмки | `grade-calculator` |
| [`showGradeSheet`](../../../lib/ui/grades/grade_sheet.dart) | Сценарий съёмки | `grade-form` |
| [`showGroupSheet`](../../../lib/ui/settings/group_picker.dart) | Сценарий съёмки | `group` |
| [`showLessonAbsence`](../../../lib/ui/absences/absence_sheet.dart) | Сценарий съёмки | `absence-quick` |
| [`showLessonSheet`](../../../lib/ui/schedule/lesson_sheet.dart) | Сценарий съёмки | `lesson` |
| [`showMarkSheet`](../../../lib/ui/schedule/marks.dart) | Сценарий съёмки | `mark` |
| [`showNote`](../../../lib/ui/kit/components/feedback.dart) | Общий элемент | Не назначена |
| [`showPairSheet`](../../../lib/ui/settings/bells_page.dart) | Сценарий съёмки | `bell-editor` |
| [`showProblem`](../../../lib/ui/kit/components/feedback.dart) | Общий элемент | Не назначена |
| [`showRangePicker`](../../../lib/ui/kit/inputs/calendar_picker.dart) | Сценарий съёмки | `teacher-schedule-range` |
| [`showRestDayMarkMenu`](../../../lib/ui/schedule/marks.dart) | Сценарий съёмки | `rest-day-mark` |
| [`showScheduleChanges`](../../../lib/ui/schedule/schedule_changes_sheet.dart) | Сценарий съёмки | `schedule-changes` |
| [`showSuccess`](../../../lib/ui/kit/components/feedback.dart) | Общий элемент | Не назначена |
| [`showTaskSheet`](../../../lib/ui/tasks/task_sheet.dart) | Сценарий съёмки | `task-form` |
| [`showThemeColorSheet`](../../../lib/ui/settings/theme_widgets.dart) | Сценарий съёмки | `theme-picker` |
| [`showUndo`](../../../lib/ui/kit/components/feedback.dart) | Общий элемент | Не назначена |
| [`showWholeDayAbsence`](../../../lib/ui/absences/absence_sheet.dart) | Сценарий съёмки | `whole-day` |
| [`SubjectPage`](../../../lib/ui/grades/subject_page.dart) | Сценарий съёмки | `subject` |
| [`TasksPage`](../../../lib/ui/tasks/tasks_page.dart) | Сценарий съёмки | `tasks` |
| [`TeacherSchedulePage`](../../../lib/ui/schedule/teacher_schedule_page.dart) | Сценарий съёмки | `teacher-schedule` |
| [`ThemePage`](../../../lib/ui/settings/theme_page.dart) | Сценарий съёмки | `appearance` |
| [`TransparencyPage`](../../../lib/ui/settings/transparency_page.dart) | Сценарий съёмки | `transparency-soft` |
| [`WeekView`](../../../lib/ui/schedule/week_view.dart) | Сценарий съёмки | `schedule-week` |
| [`WidgetSettingsPage`](../../../lib/ui/settings/widget_settings.dart) | Исключён из этой съёмки | Не назначена |

## Процессы GitHub Actions

Имена ниже относятся к файлам в этой ревизии. Состояние запусков смотрите в [Actions](https://github.com/eugggeneee/journal/actions).

| Процесс | Определение |
| --- | --- |
| Источник AltStore | [`altstore-feed.yml`](../../../.github/workflows/altstore-feed.yml) |
| Android native | [`android-native.yml`](../../../.github/workflows/android-native.yml) |
| Съёмка экранов приложения · Android | [`app-android-screens.yml`](../../../.github/workflows/app-android-screens.yml) |
| CI | [`ci.yml`](../../../.github/workflows/ci.yml) |
| Документация Journal | [`docs.yml`](../../../.github/workflows/docs.yml) |
| Граф проекта | [`graph.yml`](../../../.github/workflows/graph.yml) |
| Native icons | [`native-icons.yml`](../../../.github/workflows/native-icons.yml) |
| Полная галерея Journal | [`palette-galleries.yml`](../../../.github/workflows/palette-galleries.yml) |
| Атлас Penpot beta.23 | [`penpot-beta23.yml`](../../../.github/workflows/penpot-beta23.yml) |
| Атлас Penpot beta.24 | [`penpot-beta24.yml`](../../../.github/workflows/penpot-beta24.yml) |
| Версии в README | [`readme-badges.yml`](../../../.github/workflows/readme-badges.yml) |
| Release | [`release.yml`](../../../.github/workflows/release.yml) |
| Пак экранов приложения Journal | [`screenshots.yml`](../../../.github/workflows/screenshots.yml) |
| Проверка обновления Journal | [`upgrade.yml`](../../../.github/workflows/upgrade.yml) |
| Native widget probes | [`widget-probes.yml`](../../../.github/workflows/widget-probes.yml) |
| WidgetKit | [`widgetkit.yml`](../../../.github/workflows/widgetkit.yml) |

## Как обновить

Измените источник, а затем выполните `python3 scripts/docs_sync.py --write`. Команда `python3 scripts/docs_sync.py --check` сравнит страницу с текущими исходниками.
