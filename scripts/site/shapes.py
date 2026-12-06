"""Выразительные формы Material 3 Expressive: cookie, sunny, clover, burst и родственные.

Каждая форма задана радиусами по равномерной сетке углов, поэтому любые две формы
морфятся простой интерполяцией радиусов. Страницы получают статичный контур в HTML,
а journal.js читает те же радиусы из JSON и плавно переводит одну форму в другую.
"""
import json
import math

POINTS = 72
SIZE = 100  # viewBox 0 0 100 100, центр 50 50


def _soft(x, power):
    """Знак сохраняется, форма пика меняется: power<1 даёт плоские пики, power>1 острые."""
    return math.copysign(abs(x) ** power, x)


def _radius(kind, a):
    if kind == 'circle':
        return 1.0
    if kind == 'cookie':        # мягкое печенье, 9 лепестков
        return 1 + .075 * math.cos(9 * a)
    if kind == 'cookie12':
        return 1 + .06 * math.cos(12 * a)
    if kind == 'sunny':         # круглое солнце, 8 лучей
        return 1 + .15 * _soft(math.cos(8 * a), .72)
    if kind == 'clover':        # четырёхлистный клевер
        return 1 + .26 * _soft(math.cos(4 * a), .8)
    if kind == 'flower':        # цветок, 6 лепестков
        return 1 + .2 * _soft(math.cos(6 * a), .62)
    if kind == 'burst':         # взрыв, 12 острых лучей
        return 1 + .2 * (1 - 2 * abs(math.sin(6 * a)) ** .7)
    if kind == 'softburst':     # мягкий взрыв, 10 лучей
        return 1 + .13 * (1 - 2 * abs(math.sin(5 * a)) ** .85)
    if kind == 'pentagon':      # скруглённый пятиугольник
        return 1 + .1 * _soft(math.cos(5 * a), .55)
    if kind == 'gem':           # гемма, 6 граней
        return 1 + .09 * _soft(math.cos(6 * a), .45)
    raise KeyError(kind)


def radii(kind):
    """Радиусы, нормированные так, чтобы самый дальний луч касался границы viewBox."""
    raw = [_radius(kind, i / POINTS * math.tau) for i in range(POINTS)]
    top = max(raw)
    return [round(r / top * .98, 4) for r in raw]


SHAPES = ('circle', 'cookie', 'cookie12', 'sunny', 'clover', 'flower', 'burst', 'softburst', 'pentagon', 'gem')


def path(values, size=SIZE):
    """Замкнутый гладкий контур: квадратичные кривые через середины отрезков."""
    n = len(values)
    c = size / 2
    pts = [(c + c * values[i] * math.cos(i / n * math.tau - math.pi / 2),
            c + c * values[i] * math.sin(i / n * math.tau - math.pi / 2)) for i in range(n)]
    mids = [((pts[i][0] + pts[(i + 1) % n][0]) / 2, (pts[i][1] + pts[(i + 1) % n][1]) / 2) for i in range(n)]
    d = f'M{mids[-1][0]:.2f} {mids[-1][1]:.2f}'
    for i in range(n):
        d += f'Q{pts[i][0]:.2f} {pts[i][1]:.2f} {mids[i][0]:.2f} {mids[i][1]:.2f}'
    return d + 'Z'


def shape_path(kind):
    return path(radii(kind))


def shape_svg(kind, cls='shape', morph=''):
    """Готовая форма: SVG, которую journal.js может морфить (data-morph перечисляет формы по кругу)."""
    attr = f' data-morph="{morph}"' if morph else ''
    return (f'<svg class="{cls}" viewBox="0 0 100 100" aria-hidden="true" focusable="false" data-shape="{kind}"{attr}>'
            f'<path d="{shape_path(kind)}"/></svg>')


def shapes_json(names=SHAPES):
    return json.dumps({k: radii(k) for k in names}, separators=(',', ':'))
