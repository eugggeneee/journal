"""Deterministic facts derived from Journal build inputs. No network or SDK required."""
from __future__ import annotations

import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
OUT = 'docs/handbook/reference/generated.md'


def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


def one(pattern, text, label):
    values = re.findall(pattern, text, re.MULTILINE)
    if len(values) != 1:
        raise ValueError(f'{label}: ожидается одно значение, найдено {len(values)}')
    return values[0]


def plain_yaml(text, key):
    value = one(rf'^{key}:\s*([^\n]+)$', text, key).strip()
    if value[:1] in {'"', "'"} and value[-1:] == value[:1]:
        return value[1:-1]
    if value.startswith(('|', '>', '{', '[')) or ' #' in value:
        raise ValueError(f'{key}: неподдерживаемая форма YAML; обновите извлечение')
    return value


def link(path, label=None):
    if not (ROOT / path).is_file():
        raise ValueError(f'Нет указанного источника: {path}')
    return '[' + (label or str(path)) + '](../../../' + str(path) + ')'


def table(headers, rows):
    def row(cells):
        return '| ' + ' | '.join(str(cell).replace('|', r'\|') for cell in cells) + ' |'
    return '\n'.join([row(headers), row(['---'] * len(headers)), *(row(cells) for cells in rows)])


def widget_kinds(source):
    """Read the actual public enum; fail closed if its declaration changes shape."""
    literal = one(r'(?s)\benum\s+JournalWidgetKind\s*\{(.*?);', source, 'JournalWidgetKind')
    entry = re.compile(r"\s*([A-Za-z][A-Za-z0-9_]*)\s*\(\s*'([^'\n]+)'\s*\)\s*")
    parts = literal.strip().rstrip(',').split(',')
    matches = [entry.fullmatch(item) for item in parts]
    if not matches or not all(matches):
        raise ValueError('Не удалось разобрать каждый вид JournalWidgetKind')
    rows = [match.groups() for match in matches]
    if len(set(key for key, _ in rows)) != len(rows) or len(set(title for _, title in rows)) != len(rows):
        raise ValueError('Повтор идентификатора или заголовка в JournalWidgetKind')
    return rows


def generate():
    pub = read('pubspec.yaml')
    env = one(r'^environment:[ \t]*\n((?:[ \t]+[^\n]*\n)+)', pub, 'pubspec: environment')
    project = read('scripts/widgets/project.py')
    target = one(r'^\s*IPHONEOS_DEPLOYMENT_TARGET\s*=\s*([0-9.]+);', project, 'WidgetKit')
    data_version = one(r"^\s*'version':\s*(\d+),", read('lib/data/journal_encoder.dart'), 'JournalEncoder')
    shell = read('lib/ui/app/shell.dart')
    items = one(r'(?s)static const _items\s*=\s*\[(.*?)\];', shell, 'навигация Shell')
    tabs = re.findall(r"\(\s*Icons\.\w+\s*,\s*Icons\.\w+\s*,\s*'([^']+)'\s*\)", items)
    if not tabs or len(tabs) != items.count('('):
        raise ValueError('Изменился формат маршрутов Shell; обновите генератор')
    catalog = widget_kinds(read('lib/logic/widget_catalog_v2.dart'))
    palette = json.loads(read('assets/icons/palette.json'))
    pin = json.loads(read('.fvmrc'))['flutter']
    title = '# Паспорт приложения'
    blocks = [title, 'Параметры взяты из исходников этой ревизии, а не с устройства и не из списка опубликованных релизов.',
              '## Сборка и данные',
              table(['Параметр', 'Значение', 'Источник'], [
                  ('Версия в рабочем дереве', BQ + plain_yaml(pub, 'version') + BQ, link('pubspec.yaml')),
                  ('Dart SDK', BQ + plain_yaml(env, '  sdk') + BQ, link('pubspec.yaml')),
                  ('Ограничение Flutter SDK', BQ + plain_yaml(env, '  flutter') + BQ, link('pubspec.yaml')),
                  ('Закреплённая версия Flutter', BQ + pin + BQ, link('.fvmrc')),
                  ('Целевая минимальная iOS расширения WidgetKit', target, link('scripts/widgets/project.py')),
                  ('Версия формата, записываемого JournalEncoder', data_version, link('lib/data/journal_encoder.dart')),
              ]),
              'Ограничение SDK и закреплённая версия для сборки — не одно и то же. Целевая iOS расширения не задаёт минимальную версию всего приложения.',
              '## Главная навигация',
              'Порядок вкладок в ' + link('lib/ui/app/shell.dart', 'Shell') + ': ' + ' → '.join(tabs) + '.',
              '## Виджеты в новой галерее',
              'Публичный каталог ' + link('lib/logic/widget_catalog_v2.dart', 'JournalWidgetKind') +
              ' использует следующие ключи. Идентификаторы для совместимости со старыми установками сюда не включены.',
              table(['Ключ', 'Название'], [(BQ+k+BQ, v) for k, v in catalog]),
              '## Цветовые темы',
              'Таблица из ' + link('assets/icons/palette.json') +
              ' перечисляет исходные цвета палитр. Это не готовые цвета всех кнопок и поверхностей.',
              table(['Палитра', 'Ключ', 'Исходный цвет'],
                    [(row['name'], BQ+row['id']+BQ, BQ+'#'+row['seed']+BQ) for row in palette])]
    catalog_path = 'scripts/screenshots/app_route_catalog.json'
    registry = json.loads(read(catalog_path))['routes']
    # Share the actual coverage scanner, rather than maintaining a second route regex.
    sys.path.insert(0, str(ROOT / 'scripts/screenshots'))
    try:
        from app_route_inventory import current
        routes = current(ROOT)
    finally:
        sys.path.pop(0)
    if not routes or routes.keys() - registry.keys():
        raise ValueError('Найдены неклассифицированные маршруты: ' + ', '.join(sorted(routes.keys() - registry.keys())))
    kinds = {'captured': 'Сценарий съёмки', 'shared-component': 'Общий элемент',
             'excluded': 'Исключён из этой съёмки', 'external-handoff': 'Внешний переход'}
    blocks.extend(['## Карта интерфейса',
                   'Символы, найденные ' + link('scripts/screenshots/app_route_inventory.py', 'сканером') +
                   ', сопоставлены с ' + link(catalog_path, 'реестром съёмки') +
                   '. Наличие сценария не доказывает, что в этом запуске снят свежий кадр. Карта не перечисляет все внутренние диалоги и состояния ОС.',
                   table(['Символ', 'Статус', 'Сцена'],
                         [(link(routes[s], BQ+s+BQ), kinds[registry[s]['kind']],
                           BQ+registry[s]['scene']+BQ if registry[s].get('scene') else 'Не назначена')
                          for s in sorted(routes, key=str.casefold)]),
                   '## Процессы GitHub Actions',
                   'Имена ниже относятся к файлам в этой ревизии. Состояние запусков смотрите в [Actions](https://github.com/eugggeneee/journal/actions).'])
    workflows = sorted(p for p in (ROOT / '.github/workflows').iterdir() if p.suffix in {'.yml', '.yaml'})
    if not workflows:
        raise ValueError('Не найдены процессы GitHub Actions')
    blocks.append(table(['Процесс', 'Определение'], [
        (plain_yaml(p.read_text(encoding='utf-8'), 'name'), link(p.relative_to(ROOT), BQ+p.name+BQ)) for p in workflows]))
    blocks += ['## Как обновить', 'Измените источник, а затем выполните ' + BQ +
               'python3 scripts/docs_sync.py --write' + BQ + '. Команда ' + BQ +
               'python3 scripts/docs_sync.py --check' + BQ + ' сравнит страницу с текущими исходниками.']
    return '\n\n'.join(blocks) + '\n'


BQ = chr(96)
