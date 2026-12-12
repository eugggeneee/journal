#!/usr/bin/env python3
"""Install native Journal widgets into the transient Flutter iOS Xcode project."""
import plistlib
import re
import shutil
import subprocess
from pathlib import Path

GROUP = 'group.eugggeneee.journal'
SCHEME = 'journal-widget'
HERE = Path(__file__).resolve().parent

SCENE_WARM = '''
  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    let otherContexts = Set(contexts.filter { !JournalWidgetBridge.open($0.url) })
    if !otherContexts.isEmpty { super.scene(scene, openURLContexts: otherContexts) }
  }
'''

SCENE_COLD = '''
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    for link in connectionOptions.urlContexts.sorted(by: { $0.url.absoluteString < $1.url.absoluteString }) {
      JournalWidgetBridge.open(link.url)
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }
'''

APP_ROUTE = '''
  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    JournalWidgetBridge.open(url) || super.application(app, open: url, options: options)
  }
'''


def inject_once(text, anchor, extra):
    if extra.strip() in text:
        return text
    if text.count(anchor) != 1:
        raise ValueError(f'Unsupported generated Swift template: {anchor}')
    return text.replace(anchor, anchor + extra, 1)


def install_sources(root):
    ios = root / 'ios'
    runner = ios / 'Runner'
    target = ios / 'JournalWidgets'
    target.mkdir(exist_ok=True)
    for name in ('JournalWidgets.swift', 'JournalWidgetSnapshot.swift', 'JournalWidgetBridge.swift',
                 'WidgetInfo.plist', 'Widgets.xcconfig'):
        shutil.copyfile(HERE / 'ios' / name, target / name)
    (target / 'JournalWidgetGroups.entitlements').write_bytes(plistlib.dumps({
        'com.apple.security.application-groups': [GROUP],
    }))
    plist_path = runner / 'Info.plist'
    config = plistlib.loads(plist_path.read_bytes())
    config['JournalWidgetGroup'] = '$(JOURNAL_WIDGET_GROUP)'
    config['FlutterDeepLinkingEnabled'] = False
    urls = config.setdefault('CFBundleURLTypes', [])
    if not any(SCHEME in row.get('CFBundleURLSchemes', []) for row in urls):
        urls.append({'CFBundleURLName': 'eugggeneee.journal.widget', 'CFBundleTypeRole': 'Editor',
                     'CFBundleURLSchemes': [SCHEME]})
    plist_path.write_bytes(plistlib.dumps(config, sort_keys=False))
    app = runner / 'AppDelegate.swift'
    text = app.read_text()
    as_implicit = 'GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)'
    as_classic = 'GeneratedPluginRegistrant.register(with: self)'
    if as_implicit in text:
        text = inject_once(text, as_implicit, '\n    JournalWidgetBridge.register(with: engineBridge.pluginRegistry)')
    else:
        text = inject_once(text, as_classic, '\n    JournalWidgetBridge.register(with: self)')
    text, count = re.subn(r'(class AppDelegate[^\n]*\{)(?!\s*override func application\(\s*_ app:)',
                           r'\1' + APP_ROUTE, text, count=1)
    if count == 0 and APP_ROUTE.strip() not in text:
        raise ValueError('Generated AppDelegate class not found')
    app.write_text(text)
    scene = runner / 'SceneDelegate.swift'
    if scene.exists():
        text = scene.read_text()
        if 'import UIKit' not in text:
            text = 'import UIKit\n' + text
        anchor = 'class SceneDelegate: FlutterSceneDelegate {'
        scene.write_text(inject_once(text, anchor, SCENE_COLD + SCENE_WARM))
    elif as_implicit in text:
        raise ValueError('UIScene Flutter template has no SceneDelegate.swift')


def install(root):
    root = Path(root)
    install_sources(root)
    revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True).strip()
    if not re.fullmatch(r'[a-f0-9]{40}', revision):
        raise ValueError('Could not establish exact build revision')
    for plist_path in (root/'ios/Runner/Info.plist', root/'ios/JournalWidgets/WidgetInfo.plist'):
        info = plistlib.loads(plist_path.read_bytes())
        info['JournalWidgetBuildSHA'] = revision
        plist_path.write_bytes(plistlib.dumps(info, sort_keys=False))
    subprocess.run(['ruby', str(HERE / 'ios/JournalWidgetProject.rb'),
                    str(root / 'ios/Runner.xcodeproj')], check=True)


if __name__ == '__main__':
    install(HERE.parents[1])
