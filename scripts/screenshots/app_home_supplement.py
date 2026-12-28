"""Exact beta.27 supplementary native Home artwork atlas.

The original published beta.27 gallery is immutable; its equivalent views are
aliases, never recaptured or replaced. Every new callback is an actual tagged
Journal UI on the existing native test transport, not a painter or mock screen.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
SOURCE = "074e57efe4dab65a1079990cedcba87e7d3ebc8b"
TAG = "v1.1.1-beta.27"
SHARDS = 5
MODES = ("light", "dark")
FOLDS = ("expanded", "collapsed")

# These 25 cases are independently exercised by home_state_contract_test.dart.
# Negative responses and malformed data are synthetic *inputs*, not an alleged
# live student schedule. The defensive whitespace group is additionally guarded
# by the real JournalApp route (a truly empty group opens onboarding instead).
NEGATIVE = (
    ("loading", "Загрузка расписания", "Отложенный ответ источника"),
    ("waiting", "Расписание пока отсутствует", "Расписание ещё не опубликовано"),
    ("no-group", "Расписание для группы не найдено", "Группа выбрана, источник не вернул занятий"),
    ("offline", "Нет интернета", "Ответ источника offline, без кэша"),
    ("error", "Ошибка загрузки", "Ответ источника error, без кэша"),
    ("archive", "Архив недоступен", "Защитное состояние: ответ archiveUnavailable"),
    ("confirmed-rest", "Подтверждённый выходной", "Ответ dayOff без предположения"),
    ("published-empty", "Опубликованный пустой день", "Успешное расписание с пустым списком пар"),
    ("possible-rest", "Возможно, выходной", "Ответ источника с причиной possible"),
    ("deadline-rest", "Возможно, выходной после срока публикации", "Ответ с причиной deadline"),
    ("saturday-rest", "Суббота без занятий", "Дата 21 ноября 2026, причина saturdayNoLessons"),
    ("sunday-rest", "Воскресенье", "Дата 22 ноября 2026, причина sunday"),
    ("wrong-group", "Несовпадение группы (защитное состояние)", "Некорректная группа в успешном ответе, не запись пользователя"),
    ("wrong-date", "Несовпадение даты (защитное состояние)", "Некорректная дата в успешном ответе"),
    ("duplicate-slots", "Повтор пары (защитное состояние)", "Некорректный успешный ответ с повтором номера пары"),
)
TIMED = (
    ("before", "До первой пары", "Подтверждённые звонки, ближайшая пара впереди"),
    ("active", "Идёт текущая пара", "Исходный подтверждённый пример опубликованной галереи beta.27"),
    ("inner-break", "Перерыв внутри пары", "Звонки с внутренним перерывом"),
    ("between", "Перерыв между парами", "Звонки с обычным межпарным перерывом"),
    ("inner-lunch", "Обед внутри пары", "Звонки с внутренним обедом"),
    ("lunch-between", "Обед между парами", "Звонки с обедом между парами"),
    ("finished", "Пары закончились", "Подтверждённые звонки, последний звонок прошёл"),
    ("partial-bells", "Текущая пара с неполным временем", "Известен текущий звонок, время остальных пар отсутствует"),
    ("no-bells", "Без времени звонков", "Есть расписание, известный звонок прошёл, остальные неизвестны"),
)
CHOOSE = ("choose-group", "Некорректная группа (защитное состояние)",
          "Контролируемая пробельная группа в памяти: настоящий защитный экран Home; обычная пустая группа ведёт в onboarding")
STATES = NEGATIVE + TIMED + (CHOOSE,)
BASE_NEGATIVE = {
    "loading": "home-loading", "waiting": "home-waiting", "no-group": "home-no-group",
    "offline": "home-offline", "error": "home-error", "archive": "home-archive",
    "confirmed-rest": "home-rest", "possible-rest": "home-possible-rest", "deadline-rest": "home-deadline-rest",
}
BASE_TIMED = {
    "before": "home-phase-before", "inner-break": "home-phase-inner-break",
    "between": "home-phase-between", "inner-lunch": "home-phase-inner-lunch",
    "lunch-between": "home-phase-lunch-between", "finished": "home-phase-after",
}


def _index(shard):
    if type(shard) is not int or not 0 <= shard < SHARDS:
        raise ValueError("Exact Home artwork shard must be an integer 0..4")
    return shard


def home_scene(state, fold, motif):
    return f"home-supplement-{state}-{fold}-{motif:02d}"


def schedule_scene(motif):
    return f"schedule-supplement-collapsed-{motif:02d}"


def catalog():
    rows = []
    for state, caption, fixture in STATES:
        for fold in FOLDS:
            for motif in range(1, 11):
                scene = home_scene(state, fold, motif)
                base = None
                if state == "active":
                    base = f"home-artwork{'-folded' if fold == 'collapsed' else ''}-{motif:02d}"
                elif motif == 1 and state in BASE_NEGATIVE:
                    base = BASE_NEGATIVE[state] + ("-folded" if fold == "collapsed" else "")
                elif motif == 1 and fold == "expanded" and state in BASE_TIMED:
                    base = BASE_TIMED[state]
                rows.append(dict(scene=scene, sourceScene=base or scene, baseScene=base,
                    origin="baseline" if base else "supplement", shard=None if base else (motif-1)//2,
                    state=state, fold=fold, motif=motif, fixture=fixture, caption=caption,
                    defensive=state in {"archive", "wrong-group", "wrong-date", "duplicate-slots", "choose-group"}))
    for motif in range(1, 11):
        scene = schedule_scene(motif)
        rows.append(dict(scene=scene, sourceScene=scene, baseScene=None, origin="supplement",
            shard=(motif-1)//2, state="schedule-current", fold="collapsed", motif=motif,
            fixture="Тот же подтверждённый пример исходной опубликованной галереи beta.27 (schedule-artwork); реальное нажатие сворачивает текущую пару",
            caption="Текущая пара в расписании · свёрнутая", defensive=False))
    return rows


def scenes(shard):
    return sorted(r["sourceScene"] for r in catalog() if r["shard"] == _index(shard))


def required(shard):
    return {f"{theme}/{scene}.png" for theme in MODES for scene in scenes(shard)}


def validate_catalog(app):
    # Use the exact original registry, not a transport's optional shard mode.
    from app_states import extra_scenes
    actual = set(extra_scenes(app))
    aliases = {r["baseScene"] for r in catalog() if r["baseScene"]}
    if not aliases <= actual:
        raise ValueError("Missing published beta.27 equivalent Home screenshots: " + str(sorted(aliases-actual)))
    all_new = [r["scene"] for r in catalog() if r["origin"] == "supplement"]
    if actual.intersection(all_new) or len(all_new) != len(set(all_new)):
        raise ValueError("Supplement must not overwrite/duplicate released gallery IDs")
    if len(catalog()) != 510 or len(aliases) != 44 or len(all_new) != 466:
        raise ValueError("Incorrect semantic Home/schedule coverage")


def _verify_source(app):
    if subprocess.check_output(["git", "-C", str(app), "rev-parse", "HEAD"], text=True).strip() != SOURCE:
        raise ValueError("Supplement only accepts the exact published beta.27 source")
    if subprocess.run(["git", "-C", str(app), "symbolic-ref", "-q", "HEAD"], stdout=subprocess.DEVNULL).returncode != 1:
        raise ValueError("Detached release checkout required")
    if subprocess.run(["git", "-C", str(app), "diff", "--quiet", "HEAD", "--", "lib", "assets"]).returncode != 0:
        raise ValueError("Release app source or assets have been changed")
    validate_catalog(app)


def make(app: Path, shard: int, *, preflight=False):
    """Build from the release fixture's real store, demo repo, and navigation imports."""
    _index(shard)
    source=(app/"scripts/screenshots/scenes.dart.in").read_text()
    marker="void main() {"
    if source.count(marker)!=1:
        raise ValueError("Unknown original release fixture")
    source=source.split(marker,1)[0]
    # The released file declares the fixture above main(), but also imports
    # other routes only used by its ordinary catalogue. Keep this independent
    # supplement analyzer-clean without duplicating any fixture implementation.
    keep={"dart:io","package:flutter_test/flutter_test.dart","package:integration_test/integration_test.dart",
          "package:material_ui/material_ui.dart","package:shared_preferences/shared_preferences.dart",
          "package:journal/main.dart","package:journal/data/models.dart","package:journal/data/store.dart",
          "package:journal/logic/bells.dart","package:journal/logic/schedule/schedule_parser.dart",
          "package:journal/logic/schedule/schedule_service.dart","package:journal/logic/schedule/day_rules.dart"}
    import re
    source=re.sub(r"^import '([^']+)'[^;\n]*;\n", lambda m:m[0] if m[1] in keep else "", source, flags=re.M)
    imports=("dart:async", "package:journal/core/dates.dart",
        "package:journal/ui/home/home_page.dart", "package:journal/ui/home/day_bar.dart",
        "package:journal/ui/home/hero_emblem.dart", "package:journal/ui/home/hero_surface.dart",
        "package:journal/ui/home/day_metrics.dart", "package:journal/ui/kit/animation/visible_clock.dart",
        "package:journal/ui/kit/foundation/journal_artwork.dart", "package:journal/ui/schedule/schedule_page.dart")
    if preflight:
        source=source.replace("import 'package:integration_test/integration_test.dart';", "import 'package:flutter/foundation.dart';")
    source=source.replace("import 'dart:io';", "import 'dart:io';\n"+"".join(f"import '{p}';\n" for p in imports if f"import '{p}';" not in source),1)
    suffix=(HERE/"app_home_supplement.dart.in").read_text()
    variants=[2*shard,2*shard+1]
    values={"@VARIANTS@":json.dumps(variants),"@EXPECTED@":json.dumps(scenes(shard)),
        "@BINDING@":"TestWidgetsFlutterBinding.ensureInitialized();" if preflight else "IntegrationTestWidgetsFlutterBinding.ensureInitialized();",
        "@PREFLIGHT_SETUP@":'''const platform=String.fromEnvironment('JOURNAL_PREFLIGHT_PLATFORM',defaultValue:'ios');
    debugDefaultTargetPlatformOverride=platform=='ios'?TargetPlatform.iOS:TargetPlatform.android;
    tester.view.physicalSize=platform=='ios'?const Size(1206,2622):const Size(1080,2424);
    tester.view.devicePixelRatio=platform=='ios'?3:2.5;
    addTearDown(() { tester.view.reset(); debugDefaultTargetPlatformOverride=null; });''' if preflight else "",
        "@TRANSPORT@":'''print('SUPPLEMENT_OK $name');''' if preflight else '''final request=await client.postUrl(Uri.http('127.0.0.1:8765','/$name'));
      final nativeView=tester.view.physicalSize;
      request.headers.set('x-journal-native-view','${nativeView.width.round()}x${nativeView.height.round()}');
      request.headers.set('x-journal-native-dpr',tester.view.devicePixelRatio.toString());
      final response=await request.close().timeout(const Duration(seconds:60));
      await response.drain<void>();
      expect(response.statusCode,204,reason:name);'''}
    for needle,value in values.items():
        if suffix.count(needle)!=1:
            raise ValueError("Malformed supplementary template: "+needle)
        suffix=suffix.replace(needle,value)
    return source+suffix


def fixture_text(app: Path, shard: int):
    return make(app, shard)


def fixture_sha256(app: Path, shard: int):
    return hashlib.sha256(fixture_text(app,shard).encode('utf-8')).hexdigest()


def prepare(app: Path, shard: int):
    app=app.resolve(); _verify_source(app); _index(shard)
    target=app/"integration_test/journal_screens_test.dart"
    target.parent.mkdir(exist_ok=True)
    spec=app/"pubspec.yaml"
    text=spec.read_text()
    if "  integration_test:\n" not in text:
        if text.count("dev_dependencies:\n")!=1:
            raise ValueError("Unexpected beta.27 dependencies")
        spec.write_text(text.replace("dev_dependencies:\n", "dev_dependencies:\n  integration_test:\n    sdk: flutter\n",1))
    target.write_text(fixture_text(app,shard),encoding="utf-8")
    return target


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--catalog",action="store_true")
    parser.add_argument("--app",type=Path)
    parser.add_argument("--shard",type=int)
    parser.add_argument("--preflight",action="store_true")
    args=parser.parse_args()
    if args.catalog:
        print(json.dumps(catalog(),ensure_ascii=False,indent=2)); return
    if args.app is None or args.shard is None:
        parser.error("--app and --shard are required")
    if args.preflight:
        _verify_source(args.app)
        path=args.app/"test/journal_home_supplement_preflight_test.dart"
        path.parent.mkdir(exist_ok=True)
        path.write_text(make(args.app,args.shard,preflight=True))
        print(path)
    else:
        print(prepare(args.app,args.shard))


if __name__ == "__main__":
    main()
