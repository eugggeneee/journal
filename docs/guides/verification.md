# Проверка и доказательства

## По уровням

1. Локальная воспроизводимость: закреплённые `.fvmrc`, `pubspec.lock`, Python; `python3 scripts/project/check.py`, `python3 -m unittest discover -s test/project -p "*_test.py"`, `flutter analyze`, `flutter test`. Тест фиксирует поведение, а не только отсутствие исключения.
2. Проектная приемка: exact source SHA, CI и обязательные нативные матрицы iPhone/iPad/Pixel 6/Pixel Tablet. Отдельно проверять UI и widgets, 320dp / 200%, обе темы, RTL, reduce motion, landscape, смену даты и данных. CI-квитанция относится только к зафиксированному SHA.
3. Выпуск: APK/IPA, установочные идентификаторы, совместимость обновления и подписи; подтверждение полученных байтов, размера, SHA-256 и аттестаций. Проверять правильный тег и статус. Никаких обещаний о физическом устройстве по одной сборке, симулятору или визуальному рендеру.
4. Материалы: реальные originals из проверенной сборки, профиль, сценарий, тема, hash, версия рецепта; полный инвентарь применимых состояний. Penpot — проверенный атлас, а не подмена native snapshots. Видео — при отдельном запросе и по реально измеренным PTS/FPS.

Если проверка красная: фиксировать первый фактический сбой, отличать assertion от инфраструктуры runner, воспроизводить с тем же SDK и затем проверять исправление. Повторять только обоснованно; не скрывать failed job чужим успешным запуском.

## Ссылки

[CI и выпуск](../../.agents/skills/journal-delivery/SKILL.md), [CI security](../../.agents/skills/journal-ci-security/SKILL.md), [доступность](../../.agents/skills/journal-accessibility/SKILL.md), [визуальная приемка](../../.agents/skills/journal-design-qa/SKILL.md), [видеодоказательство](../../.agents/skills/journal-media-video/SKILL.md).
