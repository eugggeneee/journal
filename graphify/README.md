# Граф проекта

В этой папке хранятся сжатый граф Graphify, манифест с Git blob ID каждого входного файла и отчёт. Автоматическая сборка читает зафиксированное дерево проекта. Три сгенерированных файла исключены из собственных входных данных. Обычная работа и просмотр графа обходятся без сервиса и API-ключей.

Установите `graphifyy==0.9.122` через pipx или uv. Из корня проекта выполните:

```sh
python scripts/project/graph.py
python scripts/project/graph.py --check
```

Для поиска зависимостей распакуйте данные и передайте путь штатному инструменту:

```sh
python -c "import gzip,pathlib; pathlib.Path('build').mkdir(exist_ok=True); pathlib.Path('build/graph.json').write_bytes(gzip.open('graphify/graph.json.gz').read())"
graphify explain ReleaseUpdates --graph build/graph.json
```

Для визуального просмотра откройте [просмотрщик](index.html) в браузере и выберите локальный файл `graph.json.gz`. Поиск принимает путь или имя сущности. Выбор узла показывает его входящие и исходящие связи.
