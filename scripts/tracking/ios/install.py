"""Install Journal's iOS lesson tracking presentation, not shared user data."""
from pathlib import Path
import plistlib

if __package__:
    from .project import embed
else:
    from project import embed

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]


def combined(names):
    return '\n'.join((HERE / (name + '.swift')).read_text().rstrip() for name in names) + '\n'


def install(root):
    ios = root / 'ios'
    runner = ios / 'Runner'
    folder = ios / 'JournalTracking'
    delegate = runner / 'AppDelegate.swift'
    marker = '// Journal lesson tracking'
    code = delegate.read_text().split(marker)[0].rstrip()
    hook = 'AppIconChannel.register(with: engineBridge.pluginRegistry)'
    if hook not in code:
        raise ValueError('Не найдена регистрация значков в сгенерированном AppDelegate.')
    foreground = 'LessonTrackingBridge.register(engineBridge.pluginRegistry, foreground: true)'
    if foreground not in code:
        code = code.replace(hook, hook + '\n    ' + foreground, 1)
    if 'import workmanager_apple' not in code:
        code = 'import workmanager_apple\n' + code
        launch = '    return super.application('
        if code.count(launch) != 1:
            raise ValueError('Не найдена регистрация фонового обновления расписания.')
        code = code.replace(launch, '''    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
      LessonTrackingBridge.register(registry)
    }
    WorkmanagerPlugin.registerPeriodicTask(withIdentifier: "eugggeneee.journal.schedule", earliestBeginInSeconds: 900)
''' + launch, 1)

    embed(ios / 'Runner.xcodeproj/project.pbxproj')
    folder.mkdir(exist_ok=True)
    (folder / 'JournalTracking.swift').write_text(combined(('LessonClock','JournalActivityModel','JournalActivityView')))
    (folder / 'Info.plist').write_bytes(plistlib.dumps({
        'CFBundleDisplayName':'Journal', 'CFBundleName':'JournalTracking', 'CFBundlePackageType':'XPC!',
        'CFBundleExecutable':'$(EXECUTABLE_NAME)', 'CFBundleIdentifier':'$(PRODUCT_BUNDLE_IDENTIFIER)',
        'CFBundleInfoDictionaryVersion':'6.0', 'CFBundleVersion':'$(FLUTTER_BUILD_NUMBER)',
        'CFBundleShortVersionString':'$(FLUTTER_BUILD_NAME)',
        'NSExtension':{'NSExtensionPointIdentifier':'com.apple.widgetkit-extension'},
    }))
    plist = runner / 'Info.plist'
    info = plistlib.loads(plist.read_bytes())
    # Keep schedule refresh, notifications, document types, icons and other Runner capabilities.
    info.update(NSSupportsLiveActivities=True, FlutterDeepLinkingEnabled=False)
    for key, value in (('CFBundleURLTypes',{'CFBundleURLSchemes':['journal-study'],'CFBundleTypeRole':'Viewer'}),
                       ('UIBackgroundModes','fetch'),
                       ('BGTaskSchedulerPermittedIdentifiers','eugggeneee.journal.schedule')):
        if value not in info.setdefault(key, []):
            info[key].append(value)
    plist.write_bytes(plistlib.dumps(info))
    delegate.write_text(code + '\n' + marker + '\n' +
                        combined(('LessonClock','LessonWindow','JournalActivityModel','JournalActivityController','TrackingBridge')))


if __name__ == '__main__':
    install(ROOT)
