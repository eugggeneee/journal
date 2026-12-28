"""Actual supervisor subprocess tests; mock Xcode, never mock native evidence."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts/screenshots'))
import ios_capture_supervisor as s


DEVICE = 'AB3C8B90-6A53-470E-8D37-8AC13060EA71'
FAILURE = '\n'.join((s.SETTINGS_ERROR, 'Could not build the application for the simulator.',
                     '00:00 +0 -1: loading journal_screens_test.dart [E]',
                     f'  Failed to load integration test: {s.LOADING_ERROR}', '00:00 +0 -1: Some tests failed.'))
SETTINGS = '''Build settings for action build and target Runner:
    CONFIGURATION = Debug
    PLATFORM_NAME = iphonesimulator
    PRODUCT_BUNDLE_IDENTIFIER = eugggeneee.journal
    TARGET_BUILD_DIR = /tmp/journal/build/ios/Debug-iphonesimulator
'''


class SettingsProof(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.app = Path(self.temp.name)
        self.log = self.app / 'native.log'
        self.command = ['flutter', 'test', '--no-pub', '-d', DEVICE, 'integration_test/journal_screens_test.dart']

    def script(self, output, *, code=1, pristine=lambda: True):
        body = f'import sys; print({output!r}, flush=True); sys.exit({code})'
        return s.run_capture([sys.executable, '-u', '-c', body], self.app, self.log,
                             total_timeout=4, pristine=pristine)

    def test_exact_observed_early_failure_classified(self):
        with self.assertRaises(s.BuildSettingsFailure):
            self.script(FAILURE)
        self.assertIn(s.SETTINGS_ERROR, self.log.read_text())

    def test_assertions_late_build_or_missing_loading_proof_never_retry(self):
        for output, code, pristine in [
            (s.SETTINGS_ERROR, 1, True), (FAILURE, 2, True), (FAILURE, 1, False),
            ('Xcode build done\n' + FAILURE, 1, True),
            ('Running Xcode build...\n' + FAILURE, 1, True),
            ('JOURNAL_DART_STARTED\n' + FAILURE, 1, True),
            ('Полный каталог вариантов главной Journal\n' + FAILURE, 1, True),
            (FAILURE + '\nEXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK', 1, True),
            (FAILURE + '\n00:01 +0 -1: test route [E]', 1, True),
            ('error: compile error\n' + FAILURE, 1, True),
        ]:
            with self.subTest(output=output, code=code, pristine=pristine):
                with self.assertRaises(subprocess.CalledProcessError) as caught:
                    self.script(output, code=code, pristine=lambda: pristine)
                self.assertIs(type(caught.exception), subprocess.CalledProcessError)

    def test_no_retry_after_actual_dart_callback_even_with_no_dart_log(self):
        # The existing post-build launch watchdog must not retry a live app.
        body = "import time; print('Xcode build done'); time.sleep(.25)"
        s.run_capture([sys.executable, '-u', '-c', body], self.app, self.log,
                      total_timeout=4, launch_timeout=.05, pristine=lambda: False)

    def test_exact_sdk_validated_resolve_and_destination_bound_show_settings(self):
        (self.app / '.fvmrc').write_text('{"flutter":"3.50.3"}')
        project = self.app / 'ios/Runner.xcodeproj/project.pbxproj'
        package = self.app / 'ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage/Package.swift'
        for path in (project, package):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('FlutterGeneratedPluginSwiftPackage')
        self.assertTrue(s.reviewed_sdk(self.app))
        self.assertFalse(s.project_ready(self.app))  # Flutter must generate its config too.
        (self.app / 'ios/Flutter/Generated.xcconfig').write_text('FLUTTER_ROOT=/sdk\n')
        self.assertTrue(s.project_ready(self.app))
        (resolve, cwd), (settings, settings_cwd) = s.xcode_commands(self.app, DEVICE, 'x86_64', {'FLUTTER_XCODE_TEST': '1'})
        cache = str(self.app / 'build/ios/SourcePackages')
        self.assertEqual(resolve, ['xcrun', 'xcodebuild', '-clonedSourcePackagesDirPath', cache, '-resolvePackageDependencies'])
        self.assertEqual(cwd, self.app / 'ios')
        self.assertEqual(settings, ['xcrun', 'xcodebuild', '-clonedSourcePackagesDirPath', cache,
            '-skipPackagePluginValidation', '-skipPackageSignatureValidation', '-project', str(project.parent),
            '-scheme', 'Runner', '-configuration', 'Debug', '-sdk', 'iphonesimulator', '-destination', f'id={DEVICE}',
            '-showBuildSettings', f'BUILD_DIR={self.app / "build/ios"}', 'TEST=1'])
        self.assertEqual(settings_cwd, project.parent)
        self.assertEqual(s.xcode_commands(self.app, DEVICE, 'arm64', {})[0][0][:3], ['/usr/bin/arch', '-arm64e', 'xcrun'])
        with self.assertRaises(ValueError):
            s.xcode_commands(self.app, 'invalid-device', 'x86_64', {})
        package.unlink()
        self.assertFalse(s.project_ready(self.app))

    def test_settings_must_be_real_runner_debug_simulator(self):
        self.assertEqual(s.verified_settings(SETTINGS)['CONFIGURATION'], 'Debug')
        for text in ('', SETTINGS.replace('target Runner', 'target Test'),
                     SETTINGS.replace('Debug', 'Release'), SETTINGS.replace('iphonesimulator', 'iphoneos'),
                     SETTINGS.replace('eugggeneee.journal', 'wrong.bundle'), SETTINGS*2,
                     SETTINGS.replace('/tmp/journal/', '')):
            with self.subTest(text=text), self.assertRaises(ValueError):
                s.verified_settings(text)

    def test_native_command_timeout_and_nonzero_preserve_real_log_and_fail(self):
        with self.assertRaises(subprocess.TimeoutExpired):
            s.run_native_command([sys.executable, '-u', '-c', "import time; print('blocked settings'); time.sleep(20)"],
                                 self.app, self.log, .2)
        self.assertIn('blocked settings', self.log.read_text())
        with self.assertRaises(subprocess.CalledProcessError):
            s.run_native_command([sys.executable, '-u', '-c', "print('real xcode error'); exit(2)"], self.app, self.log, 3)
        self.assertIn('real xcode error', self.log.read_text())
        self.assertEqual(s.run_native_command([sys.executable, '-u', '-c', "print('real settings')"], self.app, self.log, 3), 'real settings\n')

    def test_warm_proof_requires_positive_settings_and_resolve_success(self):
        with patch.object(s, 'project_ready', return_value=True), patch.object(s.platform, 'system', return_value='Darwin'), \
             patch.object(s.platform, 'machine', return_value='x86_64'), patch.object(s, 'run_native_command', side_effect=['resolved', SETTINGS]) as run:
            s.prewarm(self.app, DEVICE, self.log, lambda: 25)
            self.assertEqual(run.call_count, 2)
            self.assertTrue(all(call.args[-1] == 25 for call in run.call_args_list))
        with patch.object(s, 'project_ready', return_value=True), patch.object(s.platform, 'system', return_value='Darwin'), \
             patch.object(s.platform, 'machine', return_value='x86_64'), patch.object(s, 'run_native_command', side_effect=['resolved', '']) as run:
            with self.assertRaises(ValueError):
                s.prewarm(self.app, DEVICE, self.log, lambda: 25)
            self.assertEqual(run.call_count, 2)

    def test_guard_exact_one_prewarm_retry_verbose_and_no_argument_change(self):
        error = s.BuildSettingsFailure(1, self.command)
        with patch.object(s, 'reviewed_sdk', return_value=True), patch.object(s, 'project_ready', return_value=True), \
             patch.object(s, 'prewarm') as warm, patch.object(s, 'run_capture', side_effect=[error, None]) as run:
            s.guarded_capture(self.command, self.app, self.log, DEVICE, pristine=lambda: True, total_timeout=40)
            self.assertEqual(warm.call_count, 2)
            self.assertEqual(run.call_count, 2)
            self.assertEqual(run.call_args_list[0].args[0], self.command)
            self.assertEqual(run.call_args_list[1].args[0], ['flutter', '--verbose', *self.command[1:]])
            self.assertTrue(all(call.kwargs['total_timeout'] <= 40 for call in run.call_args_list))
        with patch.object(s, 'reviewed_sdk', return_value=True), patch.object(s, 'project_ready', return_value=False), \
             patch.object(s, 'prewarm') as warm, patch.object(s, 'run_capture', side_effect=error) as run:
            with self.assertRaises(s.BuildSettingsFailure):
                s.guarded_capture(self.command, self.app, self.log, DEVICE, pristine=lambda: True)
            self.assertEqual(warm.call_count, 1)
            self.assertEqual(run.call_count, 2)

    def test_initial_prewarm_failure_and_unclassified_test_fail_without_retry(self):
        error = subprocess.CalledProcessError(1, self.command)
        with patch.object(s, 'reviewed_sdk', return_value=True), patch.object(s, 'project_ready', return_value=True), \
             patch.object(s, 'prewarm', side_effect=ValueError('bad settings')) as warm, patch.object(s, 'run_capture') as run:
            with self.assertRaises(ValueError):
                s.guarded_capture(self.command, self.app, self.log, DEVICE, pristine=lambda: True)
            self.assertEqual(warm.call_count, 1); run.assert_not_called()
        with patch.object(s, 'reviewed_sdk', return_value=True), patch.object(s, 'project_ready', return_value=False), \
             patch.object(s, 'prewarm') as warm, patch.object(s, 'run_capture', side_effect=error) as run:
            with self.assertRaises(subprocess.CalledProcessError):
                s.guarded_capture(self.command, self.app, self.log, DEVICE, pristine=lambda: True)
            warm.assert_not_called(); self.assertEqual(run.call_count, 1)

    def test_unsupported_sdk_no_prewarm_and_no_recovery(self):
        error = s.BuildSettingsFailure(1, self.command)
        with patch.object(s, 'reviewed_sdk', return_value=False), patch.object(s, 'project_ready', return_value=True), \
             patch.object(s, 'prewarm') as warm, patch.object(s, 'run_capture', side_effect=error) as run:
            with self.assertRaises(s.BuildSettingsFailure):
                s.guarded_capture(self.command, self.app, self.log, DEVICE, pristine=lambda: True)
            warm.assert_not_called(); self.assertEqual(run.call_count, 1)

    def test_callback_before_recovery_fails_closed(self):
        error = s.BuildSettingsFailure(1, self.command)
        with patch.object(s, 'reviewed_sdk', return_value=True), patch.object(s, 'project_ready', return_value=False), \
             patch.object(s, 'prewarm') as warm, patch.object(s, 'run_capture', side_effect=error) as run:
            with self.assertRaises(s.BuildSettingsFailure):
                s.guarded_capture(self.command, self.app, self.log, DEVICE, pristine=lambda: False)
            warm.assert_not_called(); self.assertEqual(run.call_count, 1)


if __name__ == '__main__':
    unittest.main()
