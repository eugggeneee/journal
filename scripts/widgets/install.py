"""Install native providers after generating the platform projects and launcher icons."""
from pathlib import Path
import plistlib
import shutil
import sys

from android_v2 import install_project as install_android_v2
from ios_intents import source as instance_configuration

HERE = Path(__file__).parent
ROOT = HERE.parent.parent
def android():
    install_android_v2(ROOT)


def ios():
    root = ROOT / 'ios'
    runner = root / 'Runner'
    folder = root / 'JournalWidgets'
    folder.mkdir(exist_ok=True)
    # Native SF supplies every non-countdown label in WidgetKit; ship only
    # the exact Journal home countdown asset in the extension.
    font = 'JournalTimerDigits-Regular.ttf'
    shutil.copy(ROOT/'assets/fonts'/font, folder/font)
    (folder/'RobotoFlex.ttf').unlink(missing_ok=True)
    # This file only ever belonged to the old widget renderer, not to the app.
    (folder/'journal-art.json').unlink(missing_ok=True)
    shared = shared_swift()
    (folder/'JournalWidgets.swift').write_text(widget_source(shared))
    group = {'com.apple.security.application-groups':['group.eugggeneee.journal']}
    for directory in (runner,folder):
        (directory/'Widgets.entitlements').write_bytes(plistlib.dumps(group))
    info = dict(UIAppFonts=['JournalTimerDigits-Regular.ttf'], CFBundleDisplayName='Journal', CFBundleName='JournalWidgets',
                CFBundlePackageType='XPC!', CFBundleExecutable='$(EXECUTABLE_NAME)',
                CFBundleIdentifier='$(PRODUCT_BUNDLE_IDENTIFIER)', CFBundleInfoDictionaryVersion='6.0',
                CFBundleShortVersionString='$(FLUTTER_BUILD_NAME)', CFBundleVersion='$(FLUTTER_BUILD_NUMBER)',
                NSExtension={'NSExtensionPointIdentifier':'com.apple.widgetkit-extension'})
    (folder/'Info.plist').write_bytes(plistlib.dumps(info))
    path = runner/'Info.plist'
    info = plistlib.loads(path.read_bytes())
    url = dict(CFBundleURLSchemes=['journal-study'],CFBundleTypeRole='Viewer')
    types = info.setdefault('CFBundleURLTypes',[])
    if url not in types:
        types.append(url)
    info['FlutterDeepLinkingEnabled'] = False
    info['NSSupportsLiveActivities'] = True
    for key, value in [('UIBackgroundModes','fetch'), ('BGTaskSchedulerPermittedIdentifiers','eugggeneee.journal.schedule')]:
        values = info.setdefault(key, [])
        if value not in values:
            values.append(value)
    path.write_bytes(plistlib.dumps(info))
    delegate = runner/'AppDelegate.swift'
    code = delegate.read_text()
    hook = 'AppIconChannel.register(with: engineBridge.pluginRegistry)'
    if hook not in code:
        raise RuntimeError('Сначала настройте значки iOS')
    if 'import workmanager_apple' not in code:
        code = 'import workmanager_apple\n' + code
        launch = '    return super.application('
        if launch not in code:
            raise RuntimeError('Не найдена точка регистрации фоновой проверки')
        code = code.replace(launch, """    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
      WidgetBridge.register(registry)
    }
    WorkmanagerPlugin.registerPeriodicTask(withIdentifier: "eugggeneee.journal.schedule", earliestBeginInSeconds: 900)
""" + launch, 1)
    marker = '// Journal widget bridge'
    code = code.split(marker)[0].rstrip()
    foreground_hook = 'WidgetBridge.register(engineBridge.pluginRegistry, foreground: true)'
    old_foreground_hook = 'WidgetBridge.register(engineBridge.pluginRegistry)'
    if old_foreground_hook in code:
        code = code.replace(old_foreground_hook, foreground_hook, 1)
    elif foreground_hook not in code:
        code = code.replace(hook, hook + '\n    ' + foreground_hook, 1)
    delegate.write_text(code+'\n'+marker+'\n'+activity_source(shared)+(HERE/'Bridge.swift').read_text())
    from project import embed
    embed(root/'Runner.xcodeproj/project.pbxproj')


def shared_swift():
    return '\n'.join((HERE / name).read_text() for name in (
        'WidgetStore.swift', 'WidgetProjection.swift', 'WidgetRefreshCore.swift', 'WidgetRefreshStore.swift',
    )) + '\n'


def activity_source(shared):
    # This is the exact ActivityKit implementation appended to Runner.
    # It is an app-only compilation unit, not an extension API surface.
    folder = HERE / 'ios_v2'
    return shared + (folder/'JournalActivityModel.swift').read_text() + '\n' + \
        (folder/'JournalActivityController.swift').read_text() + '\n'


IOS_WIDGETS = (
    ('now','Сейчас','Текущая пара, кабинет, отсчёт до звонка и ход дня.'),
    ('schedule','Расписание','Пары и замены на выбранный день.'),
    ('tasks','Задания','Ближайшие задания и сроки сдачи.'),
    ('grades','Отметки','Средний балл и последние отметки.'),
    ('absences','Пропуски','Пропущенные часы и остаток лимита.'),
    ('week','Неделя','Расписание по дням учебной недели.'),
    ('actions','Действия','Добавить отметку, пропуск или пометку.'),
)


def widget_source(shared):
    parts = [shared, (HERE/'WidgetRefreshIntent.swift').read_text()]
    folder = HERE/'ios_v2'
    for name in ('JournalActivityModel', 'JournalBoard', 'JournalDaySegments', 'JournalTimelineMoments',
                 'JournalPreferences', 'JournalNativeRefresh', 'JournalProvider', 'JournalWidgetMotif', 'JournalWidgetTypography', 'JournalDayRail',
                 'JournalWidgetView','JournalActivityView'):
        parts.append((folder/(name+'.swift')).read_text())
    for key, title, description in IOS_WIDGETS:
        parts.append(instance_configuration(key, title))
        parts.append(f'''private struct JournalV2{key.title()}: Widget {{
    var body: some WidgetConfiguration {{
        AppIntentConfiguration(kind: JournalBoard.{key}.kind, intent: Journal{key.title()}Configuration.self,
            provider: JournalBoardProvider<Journal{key.title()}Configuration>(kind:.{key})) {{ entry in JournalWidgetView(entry:entry) }}
            .contentMarginsDisabled()
            .configurationDisplayName("{title}").description("{description}")
            .supportedFamilies(JournalFamilies.supported)
    }}
}}''')
    # Seven visible widgets plus ActivityConfiguration (not an eighth gallery kind).
    parts.append('''#if !JOURNAL_WIDGET_PROBE
private struct JournalExtraWidgets: WidgetBundle {
    var body: some Widget { JournalV2Absences(); JournalV2Week(); JournalV2Actions(); JournalLessonLiveWidget() }
}
@main
struct JournalBundle0: WidgetBundle {
    var body: some Widget { JournalV2Now(); JournalV2Schedule(); JournalV2Tasks(); JournalV2Grades(); JournalExtraWidgets().body }
}
#endif''')
    return '\n'.join(parts) + '\n'


if __name__ == '__main__':
    if sys.argv[1] == 'swift':
        print(widget_source(shared_swift()))
    elif sys.argv[1] == 'activity':
        print(activity_source(shared_swift()))
    else:
        {'android':android, 'ios':ios}[sys.argv[1]]()
