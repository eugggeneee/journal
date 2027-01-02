"""Platform generation, private data isolation and the sole user-opted-in presentation."""
from pathlib import Path
import plistlib
import tempfile
import unittest

from scripts.tracking.ios.install import install
from scripts.tracking.ios.project import embed


class TrackingGeneratorTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.ios = self.root / 'ios'
        self.runner = self.ios / 'Runner'
        self.runner.mkdir(parents=True)
        self.proj = self.ios / 'Runner.xcodeproj/project.pbxproj'
        self.proj.parent.mkdir()
        # The integration is additive. Include each exact upstream anchor once;
        # unrelated sources, registrations and Info.plist keys must survive.
        sections = ('PBXFileReference','PBXBuildFile','PBXSourcesBuildPhase','PBXCopyFilesBuildPhase',
                    'PBXTargetDependency','PBXNativeTarget','XCBuildConfiguration','XCConfigurationList')
        self.original = '\n'.join(f'/* End {s} section */' for s in sections) + '\n' + '\n'.join(
            '\t\t\t\t' + x + ',' for x in ('97C146EE1CF9000F007C117D /* Runner.app */',
            '97C146F01CF9000F007C117D /* Runner */','97C146ED1CF9000F007C117D /* Runner */',
            '3B06AD1E1E4923F5004D2608 /* Thin Binary */')) + '\n\t\t\t);\n\t\t\tname = Runner;\n' + (
            'PRODUCT_BUNDLE_IDENTIFIER = eugggeneee.journal;\n'*3)
        self.proj.write_text(self.original)
        self.delegate = self.runner / 'AppDelegate.swift'
        self.delegate.write_text('import Flutter\nimport UIKit\n'
            '    UNUserNotificationCenter.current().delegate = self\n'
            '    return super.application(application, didFinishLaunchingWithOptions: launchOptions)\n'
            '    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)\n'
            '    AppIconChannel.register(with: engineBridge.pluginRegistry)\n'
            '    JournalTransparencyChannel.register(with: engineBridge.pluginRegistry)\n')
        self.info = self.runner / 'Info.plist'
        self.info.write_bytes(plistlib.dumps({'CFBundleURLTypes':[{'CFBundleURLSchemes':['other']}],
                                             'UTExportedTypeDeclarations':[{'UTTypeIdentifier':'eugggeneee.journal.backup'}]}))

    def test_build_configuration_and_capabilities(self):
        install(self.root)
        ext = self.ios / 'JournalTracking'
        self.assertEqual({p.name for p in ext.iterdir()},{'Info.plist','JournalTracking.swift'})
        info = plistlib.loads((ext / 'Info.plist').read_bytes())
        self.assertEqual(info['NSExtension'],{'NSExtensionPointIdentifier':'com.apple.widgetkit-extension'})
        self.assertEqual(info['CFBundleVersion'],'$(FLUTTER_BUILD_NUMBER)')
        self.assertNotIn('UIAppFonts',info)
        project = self.proj.read_text()
        self.assertEqual(project.count('PRODUCT_BUNDLE_IDENTIFIER = eugggeneee.journal.tracking;'),3)
        self.assertEqual(project.count('PRODUCT_BUNDLE_IDENTIFIER = eugggeneee.journal;'),3)
        self.assertEqual(project.count('path = JournalTracking.appex;'),1)
        self.assertNotIn('CODE_SIGN_ENTITLEMENTS',project)
        source = (ext / 'JournalTracking.swift').read_text()
        self.assertEqual(source.count('ActivityConfiguration(for:'),1)
        self.assertNotIn('UserDefaults',source)
        self.assertNotIn('ConfigurationIntent',source)
        self.assertNotIn('TimelineProvider',source)
        self.assertNotIn('StaticConfiguration',source)
        self.assertNotIn('AppIntentConfiguration',source)
        # Host and presentation must compile the identical full identity model.
        model = (Path(__file__).resolve().parents[2] / 'scripts/tracking/ios/JournalActivityModel.swift').read_text().rstrip()
        host = self.delegate.read_text()
        self.assertEqual(source.count(model), 1)
        self.assertEqual(host.count(model), 1)
        self.assertIn('state.matchesWindow(number:window.number,', host)
        self.assertIn('segmentEnd:window.segmentEndMs,lessonEnd:window.endMs)', host)
        self.assertFalse(any(self.ios.rglob('*.entitlements')))

    def test_idempotent_host_including_background_notifications_backup_and_icons(self):
        install(self.root)
        def snapshot():
            return {p.relative_to(self.ios):p.read_bytes() for p in self.ios.rglob('*') if p.is_file()}
        first = snapshot()
        install(self.root)
        self.assertEqual(first,snapshot())
        info = plistlib.loads(self.info.read_bytes())
        self.assertEqual(info['BGTaskSchedulerPermittedIdentifiers'],['eugggeneee.journal.schedule'])
        self.assertEqual(info['UIBackgroundModes'],['fetch'])
        self.assertTrue(info['NSSupportsLiveActivities'])
        self.assertEqual(len(info['CFBundleURLTypes']),2)
        self.assertEqual(info['UTExportedTypeDeclarations'][0]['UTTypeIdentifier'],'eugggeneee.journal.backup')
        s = self.delegate.read_text()
        for token in ('UNUserNotificationCenter.current().delegate = self',
                      'AppIconChannel.register(with: engineBridge.pluginRegistry)',
                      'JournalTransparencyChannel.register(with: engineBridge.pluginRegistry)',
                      'WorkmanagerPlugin.registerPeriodicTask', 'eugggeneee.journal/tracking',
                      'LessonTrackingBridge.register(engineBridge.pluginRegistry, foreground: true)'):
            self.assertEqual(s.count(token),1,token)

    def test_rejects_stale_generated_target_without_destroying_it(self):
        self.proj.write_text(self.original + '\nBA775718AAEEA12300000000')
        old = self.proj.read_bytes()
        with self.assertRaises(ValueError): embed(self.proj)
        self.assertEqual(self.proj.read_bytes(),old)
        self.assertFalse((self.ios/'JournalTracking').exists())


if __name__ == '__main__':
    unittest.main()
