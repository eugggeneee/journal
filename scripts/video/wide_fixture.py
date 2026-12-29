"""Extend the existing native landscape journey with actual in-app route coverage.

No substitute rendering. The source template's verified native navigation and
orientation calibration remain unchanged; older source without the later
teacher-schedule menu key uses the already reviewed direct Navigator route.
"""
from pathlib import Path

CORE=('home','schedule','teacher-schedule','grades','absences')
PAGES=(('tasks','TasksPage()','ui/tasks/tasks_page.dart'),
       ('settings','SettingsHomePage()','ui/settings/settings_home.dart'),
       ('appearance','ThemePage()','ui/settings/theme_page.dart'),
       ('layout','HomeLayoutPage()','ui/settings/home_layout_page.dart'),
       ('schedule-settings','ScheduleSettingsPage()','ui/settings/settings_pages.dart'),
       ('absence-settings','AbsenceSettingsPage()','ui/settings/settings_pages.dart'),
       ('behavior','BehaviorSettingsPage()','ui/settings/settings_pages.dart'),
       ('data','DataSettingsPage()','ui/settings/settings_pages.dart'),
       ('subject',"SubjectPage(subject: 'Математика')",'ui/grades/subject_page.dart'),
       ('bells-week','BellsPage(initialKey: kBellWeek)','ui/settings/bells_page.dart'))
OPTIONAL_PAGES=(('notifications','AlertSettingsPage()','ui/settings/settings_pages.dart','ui/settings/alert_settings.dart'),
                ('widget-catalog','WidgetSettingsPage()','ui/settings/widget_settings.dart','ui/settings/widget_settings.dart'),
                ('transparency','TransparencyPage()','ui/settings/transparency_page.dart','ui/settings/transparency_page.dart'))
FORMS=(('grade-form',"showGradeSheet(context(), edit: store.grades.firstWhere((row) => row.id == 'grade-0'))"),
       ('absence-form',"showAbsenceForm(context(), edit: store.absences.firstWhere((row) => row.id == 'absence-0'))"),
       ('task-form',"showTaskSheet(context(), edit: store.tasks.firstWhere((row) => row.id == 'task-0'))"))
FORM_IMPORTS=('ui/grades/grade_sheet.dart','ui/absences/absence_sheet.dart','ui/tasks/task_sheet.dart', 'data/models.dart','ui/app/shell.dart')


def contract(app):
    pages=list(PAGES)
    for name,widget,route,marker in OPTIONAL_PAGES:
        if (app/'lib'/marker).is_file():pages.append((name,widget,route))
    imports=sorted({*FORM_IMPORTS,*(path for _,_,path in pages)})
    for path in imports:
        if not (app/'lib'/path).is_file():
            raise ValueError('Missing actual landscape route source: '+path)
    return pages,imports


def ids(app):
    pages,_=contract(app)
    return set(CORE)|{name for name,_,_ in pages}|{name for name,_ in FORMS}


def extend(source, app, platform):
    pages,imports=contract(app)
    def once(old,new):
        nonlocal source
        if source.count(old)!=1: raise ValueError('Unknown landscape fixture structure: '+old)
        source=source.replace(old,new)
    once("import 'package:flutter/widgets.dart';\n",'')
    once("import 'dart:io';", "import 'dart:io';\n"+''.join(f"import 'package:journal/{path}';\n" for path in imports))
    schedule=(app/'lib/ui/schedule/schedule_page.dart').read_text()
    if 'open-teacher-schedule' not in schedule:
        # Old stable already exposes TeacherSchedulePage; its capture fixture
        # uses a direct push. Do not invent a button absent from this release.
        start="""          final teachers = find.byKey(const ValueKey('open-teacher-schedule'));
          expect(teachers, findsOneWidget);
          await tester.ensureVisible(teachers);
          await tester.tap(teachers);"""
        once(start,"""          tester.state<NavigatorState>(find.byType(Navigator).first).push(
            MaterialPageRoute<void>(builder: (_) => const TeacherSchedulePage()),
          );""")
    if platform=='android':
        # Existing Android path has direct landscape framebuffer/viewport proof.
        start=source.index('    // A non-public probe')
        source=source[:start]+source[source.index('    const posterScene',start):]
        start=source.index('      if (!calibrated)')
        source=source[:start]+source[source.index('      await settle();\n      for (var i',start):]
        once('    var calibrated = false;\n','')
        once('DeviceOrientation.landscapeRight','DeviceOrientation.landscapeLeft')
        anchor="      final size = tester.view.physicalSize;"
        once(anchor,anchor+"\n      request.headers.set('x-journal-native-dpr', tester.view.devicePixelRatio.toString());")
    elif platform!='ios':
        raise ValueError('Unknown platform')
    anchor='''      }
    }
  });
}'''
    extension='''      }
      NavigatorState nav() => tester.state<NavigatorState>(find.byType(Navigator).first);
      BuildContext context() => nav().overlay!.context;
      Future<void> route(String name, Widget child) async {
        nav().push(MaterialPageRoute<void>(builder: (_) => child));
        await settle();
        expect(find.byType(child.runtimeType), findsWidgets, reason: name);
        expect(tester.takeException(), isNull, reason: name);
        await shot(mode, name);
        nav().pop();
        await settle();
      }
      Future<void> form(String name, void Function() open) async {
        final route = ModalRoute.of(tester.element(find.byType(Shell).first));
        open();
        await settle();
        expect(route?.isCurrent, isFalse, reason: name);
        expect(tester.takeException(), isNull, reason: name);
        await shot(mode, name);
        nav().pop();
        await settle();
      }
'''
    extension+=''.join(f"      await route('{name}', const {widget});\n" for name,widget,_ in pages)
    extension+=''.join(f"      await form('{name}', () => {code});\n" for name,code in FORMS)
    extension+='''    }
  }, timeout: const Timeout(Duration(minutes: 25)));
}'''
    once(anchor,extension)
    return source
