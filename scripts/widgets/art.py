"""One palette-indexed vector master for Canvas and SwiftUI, viewBox 0 0 120 120."""
from math import cos, sin, pi
import json


def illustration(key):
    # A closed fill (width 0), or a rounded open stroke. Negative width = ellipse.
    paths = []

    def path(color, *points, stroke=0):
        paths.append([color, stroke, *points])

    def disk(color, x, y, r, ry=None):
        path(color, x, y, r, ry or r, stroke=-1)

    def radial(color, x, y, n, radius, depth, phase=0):
        pts = []
        for i in range(144):
            a = i * pi / 72
            r = radius - depth * (1 - cos(a * n + phase))
            pts.extend((round(x+r*cos(a), 1), round(y+r*sin(a), 1)))
        path(color, *pts)

    def shine(x, y, r, color):
        path(color, x, y-r, x+r*.26, y-r*.26, x+r, y, x+r*.26, y+r*.26,
             x, y+r, x-r*.26, y+r*.26, x-r, y, x-r*.26, y-r*.26)

    def smile(x, y, color):
        for i in (-6, 6):
            disk(color, x+i, y, 2, 4)
        path(color, x-6, y+7, x-3, y+10, x, y+11, x+3, y+10, x+6, y+7, stroke=2.5)

    def star(x, y, r, color, phase=-1.38):
        pts = []
        for i in range(10):
            a = phase + i*pi/5
            v = r * (.55 if i%2 else 1)
            pts.extend((round(x+cos(a)*v, 1), round(y+sin(a)*v, 1)))
        path(color, *pts)

    # Offset die-cut silhouettes and floating paper confetti.
    dark = key in ('grades', 'recent', 'calendar', 'addGrade', 'bell')
    base, paper, ink = (0, 3, 1) if dark else (2, 3, 2)
    accent = 0 if key in ('tasks','note','goal','deadline','add') else 4
    petals = {'grades': 7, 'add': 5, 'goal': 6, 'limits': 4, 'tasks': 4,
              'tomorrow': 9, 'countdown': 12, 'next': 5, 'now': 8}.get(key, 10)
    radial(accent, 58, 65, petals, 51, 4, 1.8)
    radial(base, 62, 57, petals, 50, 3 if petals > 8 else 5, .4)
    if key in ('countdown', 'bell'):
        disk(ink, 59, 61, 34)
        disk(paper, 62, 57, 34)
        for i in range(12):
            a = i*pi/6
            disk(ink, round(62+27*cos(a), 1), round(57+27*sin(a), 1), 2 if not i%3 else 1.2)
        path(ink, 46, 48, 62, 57, 72, 38, stroke=5)
        path(5, 58, 51, 76, 77, stroke=2)
        disk(4, 62, 57, 5)
        disk(5, 62, 57, 2.5)
        if key == 'bell':
            path(4, 24, 31, 39, 19, stroke=11)
            path(4, 84, 18, 99, 29, stroke=11)
        else:
            for n in (0, 7):
                path(5, 10+n, 91, 15+n, 88, 21+n, 88, 28+n, 93, 34+n, 93, 39+n, 90, stroke=3)
    elif key in ('tasks', 'day', 'calendar'):
        path(ink, 27, 35, 83, 25, 94, 83, 36, 93)
        path(paper, 29, 33, 85, 23, 96, 80, 39, 90)
        path(4, 29, 33, 85, 23, 88, 40, 32, 50)
        for x,y in [(41,30),(57,27),(73,24)]:
            path(5, x, y-4, x+2, y+7, stroke=5)
        if key == 'tasks':
            path(ink, 46, 64, 57, 72, 77, 50, stroke=7)
        else:
            for i in range(3):
                for j in range(2):
                    disk(ink, 47+15*i+3*j, 57+14*j-3*i, 4)
            if key == 'calendar':
                disk(4, 84, 76, 17)
                path(5, 78, 70, 90, 82, stroke=4)
                path(5, 78, 82, 90, 70, stroke=4)
    elif key == 'first':
        disk(4,60,62,23)
        for i in range(7):
            a = pi + pi*i/6
            path(paper,60+28*cos(a),62+28*sin(a),60+36*cos(a),62+36*sin(a),stroke=4)
        path(ink,20,65,100,65,100,90,20,90)
        for y,r in [(65,37),(75,25),(85,12)]:
            path(paper,60-r,y,60+r,y,stroke=5)
    elif key == 'remaining':
        for y, length in [(36,53),(58,38),(80,20)]:
            path(paper,35,y,88,y,stroke=13)
            path(4,35,y,35+length,y,stroke=9)
    elif key == 'overdue':
        path(paper,60,22,101,89,19,89)
        path(5,60,47,60,65,stroke=7)
        disk(5,60,78,4)
    elif key == 'dueTomorrow':
        path(paper,31,26,86,26,86,92,31,92)
        path(4,41,43,75,43,stroke=6)
        path(ink,43,64,55,76,76,54,stroke=6)
    elif key == 'now':
        path(4, 22, 38, 58, 47, 98, 36, 100, 79, 61, 90, 23, 81)
        path(paper, 24, 33, 42, 33, 57, 40, 60, 82, 42, 75, 26, 74)
        path(paper, 62, 40, 80, 30, 95, 29, 96, 70, 81, 72, 65, 81)
        for y in (46,54,62):
            path(ink, 34, y, 42, y+1, 50, y+4, stroke=3)
        path(4, 77, 33, 87, 30, 88, 56, 83, 52, 78, 58)
    elif key in ('note', 'add'):
        path(0, 30, 79, 32, 91, 63, 83, 97, 45, 80, 25)
        path(4, 30, 71, 29, 92, 48, 86, 95, 39, 77, 24)
        path(paper, 30, 71, 29, 92, 48, 86)
        path(ink, 29, 82, 29, 92, 39, 89)
        path(5, 72, 33, 87, 46, stroke=4)
        path(5, 42, 73, 72, 42, stroke=3)
    elif key == 'next':
        path(0, 40, 88, 40, 27, 85, 27, 85, 88)
        path(paper, 45, 88, 45, 33, 80, 33, 80, 88)
        path(4, 40, 88, 40, 27, 68, 38, 68, 98)
        disk(5, 59, 66, 3)
        path(5, 25, 52, 54, 52, stroke=5)
        path(5, 46, 44, 54, 52, 46, 60, stroke=5)
    elif key in ('finish', 'tomorrow'):
        if key == 'finish':
            path(paper, 40, 92, 53, 24, stroke=5)
            path(4, 55, 25, 96, 52, 48, 61)
            star(65, 45, 10, 5)
        else:
            radial(4, 61, 55, 10, 36, 5)
            smile(61, 52, 5)
            for x,y,r in [(36,77,12),(50,73,17),(68,78,11)]:
                disk(paper,x,y,r)
            path(paper, 36, 84, 68, 84, stroke=10)
    elif key == 'goal':
        for r,c in [(33,3),(25,2),(18,3),(10,2)]:
            disk(c,57,62,r)
        path(5,57,62,90,30,stroke=5)
        path(5,75,43,76,28,95,11,94,28,108,28,91,43)
    elif key == 'deadline':
        path(3, 35, 29, 86, 29, 82, 44, 66, 57, 82, 70, 87, 86, 35, 86, 40, 70, 56, 57, 40, 44)
        path(4, 43, 41, 79, 41, 61, 56)
        path(4, 43, 82, 61, 68, 79, 82)
        path(5, 33, 27, 89, 27, stroke=7)
        path(5, 33, 88, 89, 88, stroke=7)
        path(4, 61, 54, 61, 64, stroke=2)
    elif key == 'limits':
        disk(paper,60,58,32)
        disk(base,60,58,22)
        path(4,60,58,60,25,85,29,100,47,98,68,88,84)
        path(paper,60,58,83,36,stroke=4)
        disk(5,60,58,6)
    else:
        star(61,61,38,1)
        star(63,56,38,4)
        if key == 'recent':
            shine(35,32,14,3)
        smile(62,54,5)
    if key.startswith('add'):
        disk(5,89,85,23)
        path(4,78,85,100,85,stroke=5)
        path(4,89,74,89,96,stroke=5)
    shine(17,26,13,4 if dark else 5)
    shine(104,12,8,base)
    if not key.startswith('add'):
        shine(101,94,15,4 if dark else 5)
    disk(base,14,42,3)
    disk(base,91,109,3)
    return paths


def resources(folder, cards):
    from pathlib import Path
    import shutil
    folder.mkdir(exist_ok=True)
    fonts = Path(__file__).resolve().parents[2] / 'assets/fonts'
    for name in ('JournalTimerDigits-Regular.ttf', 'RobotoFlex.ttf'):
        shutil.copyfile(fonts / name, folder / name)
    (folder / 'journal-art.json').write_text(json.dumps(
        {key: illustration(key) for key in cards}, separators=(',', ':')))
