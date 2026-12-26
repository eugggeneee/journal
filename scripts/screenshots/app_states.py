"""Append current in-app states to a release's own test harness. No widget/OS capture.

The same injected navigation runs inside Journal on both native runners. Source
checks avoid quietly dropping cases if a future tag renames an entry point.
"""
from pathlib import Path
import re

HERE = Path(__file__).parent
# Each group matches its actual entry points, not a purported lookalike.
# Missing newer feature files on a truly older tag are not fabricated.
CHECKS = {
    "clock": {"ui/home/day_card.dart": ("home-timer-clock",), "logic/bells.dart": ("generateBells(",)},
    "homefocus": {
        "ui/home/home_focus.dart": ("'home-focus-tasks'", "'home-focus-schedule'"),
        "ui/home/home_page.dart": ("'home-focus-tasks-content'", "'home-focus-schedule-content'"),
    },
    "schedule": {"ui/schedule/day_view.dart": ("DayStatus.archiveUnavailable", "Сайт недоступен"),
                 "ui/schedule/schedule_page.dart": ("class ScheduleController", "void jumpTo(")},
    "rest": {"ui/schedule/day_view.dart": ("RestReason.possible", "Возможно, выходной"),
             "ui/settings/theme_page.dart": ("Режим OLED", "store.setOled")},
    "week": {"ui/schedule/schedule_page.dart": ("final week = store.settings.weekView;",)},
    "records": {"ui/grades/goal_card.dart": ("Цель по предмету",),
                "ui/settings/bells_sheet.dart": ("showBellsSheet(",),
                "ui/kit/inputs/pickers.dart": ("class SubjectPicker ", "class KindPicker ")},
    "empty": {"ui/kit/components/empty_records.dart": ("class EmptyRecordsPage ",)},
    "calculator": {"ui/grades/grade_calculator_sheet.dart": ("showGradeCalculator(", "grade-calculator-target", "Отметки для прогноза")},
    "diff": {"ui/schedule/schedule_changes_sheet.dart": ("showScheduleChanges(", "schedule-changes", "compareScheduleSlots(", "Что изменилось")},
    "quickactions": {"ui/schedule/schedule_action_deck.dart": ("schedule-action-deck", "Быстрые действия")},
    "transparency": {"ui/settings/transparency_page.dart": ("class TransparencyPage", "Выразительная", "Нижнее меню", "Верхние панели")},
    "reminders": {"ui/app/reminder_field.dart": ("class ReminderField ", "class PairReminder ", "Выбрать дату и время",)},
}
NEW = {"empty", "calculator", "diff", "reminders"}

def available(app: Path):
    spec=(app/"pubspec.yaml").read_text()
    m=re.search(r"^version:\s*\S+\+(\d+)\s*$", spec, re.M)
    if not m:
        raise ValueError("Cannot identify Journal source build for app-screen registry")
    out=[]
    for group, files in CHECKS.items():
        if group=="rest" and int(m[1]) < 87:
            continue
        if group=="homefocus" and int(m[1]) < 90:
            continue  # The two-mode Home was introduced in build 90.
        if group=="week":
            route=(app/"lib/ui/schedule/schedule_page.dart").read_text()
            if "final week = wide && store.settings.weekView;" in route:
                continue  # Available on wide screens only; never pretend on a phone.
        # beta.21 shares the daily presentation between Home and Schedule.
        # Older tagged releases still house these same states in DayView.
        if group == "rest" and (app/"lib/ui/schedule/day_presentation.dart").is_file():
            files = dict(files)
            files["ui/schedule/day_presentation.dart"] = files.pop("ui/schedule/day_view.dart")
        missing=[rel for rel in files if not (app/"lib"/rel).is_file()]
        if missing and group == "quickactions" and int(m[1]) < 99 and len(missing)==len(files):
            continue
        if missing and group == "transparency" and int(m[1]) < 101 and len(missing)==len(files):
            continue
        if missing and group in NEW and int(m[1])<86 and len(missing)==len(files):
            continue
        if missing:
            raise ValueError(f"{group}: missing source for current screen: {missing}")
        for rel, anchors in files.items():
            src=(app/"lib"/rel).read_text()
            if any(anchor not in src for anchor in anchors):
                raise ValueError(f"{group}: source no longer matches approved scene in {rel}")
        out.append(group)
    return out

def _parts():
    sections=re.split(r"^// @([a-z]+)\s*$",(HERE/"app_states.dart.in").read_text(),flags=re.M)
    if sections[0].strip() or len(set(sections[1::2]))!=len(sections[1::2]):
        raise ValueError("Invalid app-state suite sections")
    return dict(zip(sections[1::2],sections[2::2]))

def extra_scenes(app:Path)->list[str]:
    parts=_parts()
    ids=[name for group in available(app)
         for name in re.findall(r"^\s*// requires: ([-a-z0-9 ]+)$",parts[group],re.M)
         for name in name.split()]
    if not ids or len(ids)!=len(set(ids)):
        raise ValueError("Incomplete or overlapping additional state IDs")
    return sorted(ids)

def inject(source:str,app:Path)->str:
    groups=available(app)
    parts=_parts()
    def once(src,needle,new):
        if src.count(needle)!=1:
            raise ValueError("Unrecognized release capture fixture: "+needle)
        return src.replace(needle,new)
    imports=["dart:async","package:journal/core/dates.dart",
             "package:journal/ui/schedule/schedule_page.dart",
             "package:journal/ui/schedule/schedule_state_panel.dart",
             "package:journal/ui/kit/inputs/pickers.dart",
             "package:journal/ui/schedule/week_view.dart",
             "package:journal/ui/settings/bells_sheet.dart"]
    if "empty" in groups:
        imports+=["package:journal/ui/kit/components/empty_records.dart"]
    if "transparency" in groups:
        imports+=["package:journal/ui/settings/transparency_page.dart"]
    if "reminders" in groups:
        imports+=["package:journal/ui/app/reminder_field.dart"]
    if "calculator" in groups:
        imports+=["package:journal/ui/grades/grade_calculator_sheet.dart"]
    imports="".join(f"import '{p}';\n" for p in imports if f"import '{p}';" not in source)
    source=once(source,"import 'dart:io';", "import 'dart:io';\n"+imports)
    types=parts["types"]
    # Published tags before beta.15 keep their original fixture and scene contract.
    if "const captureRecentGradeValues =" not in source:
        types += "\nconst captureRecentGradeValues = <int>[];\n"
    if "calculator" in groups:
        types+=parts["calculatortypes"]
        smoke="        await shot('light/home-default');"
        source=once(source,smoke,smoke+"""
        await _gradeCalculator(tester, settle, nav, tab, (_) async {});
        print('App smoke: verified real calculator forecast, unreachable and invalid goals');""")
    source=once(source,"void main() {",types+"\nvoid main() {")
    anchor="      await page('$brightness/data', const DataSettingsPage());"
    source=once(source,anchor,anchor+"\n      {\n"+parts["helpers"]+"\n".join(parts[g] for g in groups)+"\n      }\n")
    if "DateTime studyDay(" in (app/"lib/core/dates.dart").read_text():
        source=once(source,"final now = journalNow();","final now = minskClock(journalNow());")
        source=once(source,"journalNow().hour*60+journalNow().minute",
                    "minskClock(journalNow()).hour*60+minskClock(journalNow()).minute")
    hero_reading = app/"lib/ui/home/hero_reading.dart"
    if hero_reading.is_file():
        source=once(source,"await checkShot('home-no-bells',find.text('Сегодня'));",
                    "await checkShot('home-no-bells',find.text('Расписание на сегодня'));")
    focus = app/"lib/ui/home/home_focus.dart"
    if focus.is_file() and "icon: Icon(" in focus.read_text():
        source=once(source,"matching: find.byType(Icon)), findsNothing,\n              reason: '$id uses a text-only selector');",
                    "matching: find.byType(Icon)), findsWidgets,\n              reason: '$id uses the iconic segmented selector');")
    presentation = app/"lib/ui/schedule/day_presentation.dart"
    if ((presentation.is_file() and "Возможно, выходной" in presentation.read_text())
            or "title: inferred ? 'Возможно, выходной'" in (app/"lib/ui/schedule/day_view.dart").read_text()):
        source=once(source,"RestReason.saturdayNoLessons),'Выходной'",
                    "RestReason.saturdayNoLessons),'Возможно, выходной'")
    return source
