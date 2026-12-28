# Макеты Journal

Актуальный атлас: [Journal 1.1.1-beta.25](penpot/Journal-1.1.1-beta.25.penpot) · [кадры и источники](penpot/Journal-1.1.1-beta.25-captures.json) · [проверка](penpot/Journal-1.1.1-beta.25-release.json).

[Значки и логотипы](icon-variants/README.md) · [Снимки приложения](../screenshots/README.md)

[Предыдущий атлас Journal 1.1.1-beta.22](penpot/Journal-1.1.1-beta.22.penpot) · [Архив Journal 1.1.1-beta.20](https://github.com/eugggeneee/journal/raw/refs/heads/main/docs/designs/penpot/Journal-1.1.1-beta.20.penpot) · [Каталог сцен](penpot/STATES.md) · [Импорт и архивы](penpot/README.md)

В архиве beta.20 было 43 страницы. Страницы 40–42 содержат 144 кадра главной, расчёта отметок, завершения семестра, настроек, файлового переноса, расписания и записей из запущенного кода 1.1.1-beta.20 (Flutter QA). Для сравнения сохранены 528 нативных снимков приложения из beta.18, четыре вида виджетов для iOS и Android, проверка настроек и редактируемые компоненты. [Архив beta.16](https://github.com/eugggeneee/journal/releases/download/v1.1.1-beta.16/Journal-1.1.1-beta.16.penpot), [beta.14](https://github.com/eugggeneee/journal/releases/download/v1.1.1-beta.14/Journal-1.1.1-beta.14.penpot) и [beta.12](penpot/Journal-1.1.1-beta.12.penpot) сохранены.

Агентам: [работа в Penpot](../../.agents/skills/journal-penpot/SKILL.md) · [проверка полноты макетов](../../.agents/skills/journal-design-qa/SKILL.md) · [гайдлайны Journal](../STYLE.md).

[Журнал сверки beta.7 Expressive](https://github.com/eugggeneee/journal/blob/fc233ba59cfb878e056d23861efb315e8dfbc901/docs/designs/penpot/beta.7.md) · [единый атлас Journal](penpot/README.md) · [галереи более новых сборок](../screenshots/README.md). Версии отдельных страниц могут отличаться от текущей версии приложения.

## Правило полноты

При добавлении или изменении экрана, компонента, меню или сценария обновляйте атлас в составе той же задачи. Новый экран включается со всеми визуально различимыми состояниями, которые реально существуют в приложении, в стандартной светлой и тёмной темах. Это относится также к шторкам, продвинутым формам, состояниям загрузки, ошибкам, пустым данным и адаптивным вариантам. Сверяйте новый файл с предыдущим: старые действующие состояния не теряются.

Случайные сочетания данных и типографически одинаковые кадры не считаются отдельными состояниями. Используйте обезличенные или синтетические данные и не публикуйте системные окна как экраны Journal.
