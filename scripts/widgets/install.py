"""Install native providers after generating the platform projects and launcher icons."""
from pathlib import Path
import plistlib
from xml.etree import ElementTree as ET
import re
import shutil
import sys

from art import resources

HERE = Path(__file__).parent
ROOT = HERE.parent.parent
CARDS = {
    'countdown': 'Отсчёт дня',
    'now': 'Текущая пара', 'bell': 'До звонка', 'next': 'Следующий кабинет',
    'day': 'Расписание', 'finish': 'До конца занятий', 'tomorrow': 'Завтра',
    'tasks': 'Задания', 'deadline': 'Сдать сегодня', 'note': 'Пометки',
    'grades': 'Средний балл', 'recent': 'Последние отметки', 'goal': 'Прогноз',
    'limits': 'Пропуски', 'calendar': 'Дни с пропусками',
    'first': 'Первая пара', 'remaining': 'Осталось пар',
    'overdue': 'Просрочено', 'dueTomorrow': 'Сдать завтра',
    'add': 'Новое задание', 'addGrade': 'Новая отметка',
}


# Provider IDs and old launch routes are stable across in-place updates.
CATALOG = {'countdown':'Сейчас и дальше','day':'Сегодня','tomorrow':'Завтра','tasks':'Задания'}
CATALOG_HELP = {
    'countdown': 'Сколько времени осталось до звонка или перерыва и какая пара будет следующей.',
    'day': 'Пары на сегодня и их порядок. Текущая пара выделена в списке.',
    'tomorrow': 'Когда начинаются занятия завтра, какие пары стоят в расписании и где они пройдут.',
    'tasks': 'Сколько заданий осталось и что нужно сдать в ближайшие дни.',
}



def android():
    root = ROOT / 'android/app/src/main'
    resources(root / 'assets', CARDS)
    activity = next((root / 'kotlin').rglob('MainActivity.kt'))
    code = activity.read_text()
    hook = 'super.configureFlutterEngine(flutterEngine)'
    if hook not in code:
        raise RuntimeError('Сначала настройте значки Android')
    if 'Widgets.bind' not in code:
        code = code.replace(hook, hook + '\n        Widgets.bind(this, flutterEngine)')
    if 'override fun onNewIntent(' not in code:
        # FlutterActivity forwards the callback but does not update getIntent().
        # Keep the new explicit widget action for the next onResume.
        marker = '    override fun configureFlutterEngine('
        if marker not in code:
            raise RuntimeError('Не найдена точка регистрации переходов Android')
        code = code.replace(marker, '''    override fun onNewIntent(intent: android.content.Intent) {
        setIntent(intent)
        super.onNewIntent(intent)
    }

''' + marker, 1)
    signal = 'Widgets.notifyRoute(flutterEngine, intent)'
    if signal not in code:
        intent_hook = '        super.onNewIntent(intent)'
        if intent_hook not in code:
            raise RuntimeError('Не найдена точка доставки переходов Android')
        code = code.replace(intent_hook, intent_hook + '\n        ' + signal, 1)
    activity.write_text(code)
    manifest = root / 'AndroidManifest.xml'
    xml = re.sub(r'\s*<!-- JournalWidgets -->.*?<!-- /JournalWidgets -->', '', manifest.read_text(), flags=re.S)
    res = root / 'res'
    for folder in ('layout', 'xml', 'font', 'values'):
        (res / folder).mkdir(exist_ok=True)
    strings = ET.Element('resources')
    for key, help_text in CATALOG_HELP.items():
        ET.SubElement(strings, 'string', name=f'journal_widget_{key}_description').text = help_text
    ET.ElementTree(strings).write(res / 'values/journal_widget_catalog.xml', encoding='utf-8', xml_declaration=True)
    shutil.copy(ROOT / 'assets/fonts/JournalTimerDigits-Regular.ttf', res / 'font/journal_timer.ttf')
    shutil.copy(ROOT / 'assets/fonts/RobotoFlex.ttf', res / 'font/journal_roboto_flex.ttf')
    (res / 'drawable').mkdir(exist_ok=True)
    (res / 'drawable/journal_refresh_tone.xml').write_text(
        '<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle"><corners android:radius="24dp"/>'
        '<solid android:color="#40808080"/></shape>'
    )
    shutil.copy(HERE / 'widget.xml', res / 'layout/journal_widget.xml')
    # Flutter's workmanager_android library declares work-runtime as implementation,
    # so the application also needs a direct dependency for this native enqueue.
    app = root.parent.parent
    gradle = next((p for p in (app/'build.gradle.kts', app/'build.gradle') if p.is_file()), None)
    if gradle is None:
        raise RuntimeError('Не найден Android build.gradle')
    dependency = 'implementation("androidx.work:work-runtime:2.11.2")'
    build = gradle.read_text()
    if dependency not in build:
        gradle.write_text(build.rstrip() + '\n\ndependencies {\n    ' + dependency + '\n}\n')
    shutil.copy(HERE / 'StudyClock.kt', activity.parent / 'StudyClock.kt')
    shutil.copy(HERE / 'WidgetRefresh.kt', activity.parent / 'WidgetRefresh.kt')
    classes = []
    receivers = ['''        <receiver android:name=".JournalWidgetRefreshReceiver" android:exported="false">
            <intent-filter><action android:name="android.intent.action.MY_PACKAGE_REPLACED"/></intent-filter>
        </receiver>''']
    # AppWidgetProviderInfo: home_screen (1) + explicit opt-out (8).
    # The numerical mask also works with SDKs lacking the newer flag name.
    home_only = 0x01 | 0x08
    # В этих карточках экран блокировки получает только заголовок и число.
    lock_safe = {'countdown', 'bell', 'finish', 'first', 'remaining', 'day', 'tomorrow'}
    for key, title in CARDS.items():
        name = 'Journal' + key[0].upper() + key[1:]
        title = CATALOG.get(key, title)
        features = '' if key in CATALOG else 'android:widgetFeatures="2"'  # HIDE_FROM_PICKER
        description = f'android:description="@string/journal_widget_{key}_description"' if key in CATALOG else ''
        category = 0x01 | 0x02 if key in lock_safe else home_only
        min_width, min_height = (125, 120) if key in ('day','tomorrow','remaining','tasks','countdown') else (40, 40)
        width, height = (1, 1) if key.startswith('add') else (4, 3) if key in ('day','tomorrow','remaining','tasks') else (4,2) if key in ('now', 'countdown') else (2,2)
        (res / f'xml/journal_{key.lower()}.xml').write_text(f'''<appwidget-provider xmlns:android="http://schemas.android.com/apk/res/android"
    android:minWidth="{width * 70 - 30}dp" android:minHeight="{height * 70 - 30}dp"
    android:targetCellWidth="{width}" android:targetCellHeight="{height}"
    android:minResizeWidth="{min_width}dp" android:minResizeHeight="{min_height}dp"
    {features} {description} android:resizeMode="horizontal|vertical" android:widgetCategory="{category}"
    android:updatePeriodMillis="1800000" android:initialLayout="@layout/journal_widget" />''')
        classes.append(f'class {name} : JournalProvider()')
        receivers.append(f'''        <receiver android:name=".{name}" android:label="{title}" android:exported="false">
            <intent-filter><action android:name="android.appwidget.action.APPWIDGET_UPDATE"/></intent-filter>
            <meta-data android:name="android.appwidget.provider" android:resource="@xml/journal_{key.lower()}"/>
        </receiver>''')
    entries = '\n'.join(f'    {cl.split()[1]}::class.java to "{key}",' for cl,key in zip(classes,CARDS))
    (activity.parent/'Widgets.kt').write_text((HERE/'Widgets.kt').read_text() + '\n'.join(classes) +
        '\nval providers = mapOf(\n' + entries + '\n)\n')
    block = '\n        <!-- JournalWidgets -->\n'+'\n'.join(receivers)+'\n        <!-- /JournalWidgets -->\n    '
    xml = xml.replace('android:name="${applicationName}"', 'android:name=".JournalApplication"')
    manifest.write_text(re.sub(r'\s*</application>', lambda _: block+'</application>', xml, count=1))


def ios():
    root = ROOT / 'ios'
    runner = root / 'Runner'
    folder = root / 'JournalWidgets'
    folder.mkdir(exist_ok=True)
    resources(folder, CARDS)
    shared = shared_swift()
    (folder/'JournalWidgets.swift').write_text(widget_source(shared))
    group = {'com.apple.security.application-groups':['group.eugggeneee.journal']}
    for directory in (runner,folder):
        (directory/'Widgets.entitlements').write_bytes(plistlib.dumps(group))
    info = dict(UIAppFonts=['JournalTimerDigits-Regular.ttf', 'RobotoFlex.ttf'], CFBundleDisplayName='Journal', CFBundleName='JournalWidgets',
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
    delegate.write_text(code+'\n'+marker+'\n'+shared+(HERE/'Bridge.swift').read_text())
    from project import embed
    embed(root/'Runner.xcodeproj/project.pbxproj')


def shared_swift():
    return '\n'.join((HERE / name).read_text() for name in (
        'WidgetStore.swift', 'WidgetRefreshCore.swift', 'WidgetRefreshStore.swift',
    )) + '\n'


def widget_source(shared):
    # The intent lives only in the WidgetKit target. Runner receives only
    # Foundation-only config/storage support; no duplicate intent registration.
    swift = shared + (HERE / 'WidgetRefreshIntent.swift').read_text() + '\n' + (
        HERE / 'JournalWidgets.swift').read_text()
    # WidgetBundleBuilder on earlier SDKs has a limited number of children.
    keys = list(CATALOG.items())
    widgets = []
    for key, title in keys:
        name = 'Journal' + key[0].upper() + key[1:]
        swift += f"""
private struct {name}: Widget {{
    var body: some WidgetConfiguration {{
        CardWidget(key: "{key}", title: "{title}", galleryDescription: "{CATALOG_HELP[key]}").configuration
    }}
}}
"""
        widgets.append(f'        {name}()')
    for i in reversed(range(0,len(keys),4)):
        name = 'JournalBundle' + str(i)
        swift += ('\n@main\n' if not i else '\n') + f'struct {name}: WidgetBundle {{\n    var body: some Widget {{\n'
        swift += '\n'.join(widgets[i:i+4]) + '\n'
        if i+4 < len(keys):
            swift += f'        JournalBundle{i+4}().body\n'
        swift += '    }\n}\n'
    return swift


if __name__ == '__main__':
    if sys.argv[1] == 'swift':
        print(widget_source(shared_swift()))
    else:
        {'android':android, 'ios':ios}[sys.argv[1]]()
