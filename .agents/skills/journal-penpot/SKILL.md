---
name: journal-penpot
description: Use for importing, inspecting, editing or exporting the Journal Penpot atlas, prototyping its flows, or translating Journal design roles between Penpot and Flutter.
---

# Работа с атласом Journal в Penpot

1. Начните с [каталога дизайна](../../../docs/designs/README.md), [порядка работы в Penpot](../../../docs/designs/penpot/README.md) и [проектных правил интерфейса](../../../docs/STYLE.md). Уточните версию приложения и цель: аудит, правка макета, сценарий или реализация в Flutter.
2. Импортируйте копию `.penpot` через Import files. Сначала сверьте страницы 00–05: логика, тема, система, знак и кликабельные сценарии. Не разбирайте растровые кадры Flutter на выдуманные слои: они эталон отображения, а не библиотека виджетов. Для нового редактируемого компонента используйте компоненты Penpot, Flex/Grid и семантические токены.
3. Для цветов отталкивайтесь от `AppTheme.themeFor('default', brightness)` и `JournalAccents`, а не от оттенка на снимке. Привязывайте дизайн к ролям `surface`, `primary`, `tertiary` и их контрастным парам. Значки и логотипы берите из `docs/designs/icon-variants/`; не путайте знак Journal со ссылкой на Material 3.
4. MCP опционален. Если он настроен по [официальной инструкции](https://help.penpot.app/mcp/), сначала проверьте нужный экземпляр, сессию, файл и страницу чтением. Не сохраняйте ключи в Git. Изменяйте только согласованный файл, не переключайте общую активную тему и не публикуйте прототип без отдельной задачи.
5. Перед экспортом пройдите [journal-design-qa](../journal-design-qa/SKILL.md). Проверьте копию экспорта повторным импортом, если есть доступ. Если нет, проверьте архив и обозначьте, что живой импорт и клики не проверены. Не заменяйте атлас по частичному экспорту. Изменения приложения идут отдельно по [journal-flutter](../journal-flutter/SKILL.md).
