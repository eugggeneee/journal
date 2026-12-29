"""The native iPhone launcher gate must not accept a transient icon."""
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/icons'))
from launcher_receipt import REQUIRED, verify


def success():
    return [REQUIRED[0], 'Starting Journal', 'Lifecycle: AppLifecycleState.resumed',
            *REQUIRED[1:6], REQUIRED[6], 'Starting Journal',
            'Lifecycle: AppLifecycleState.resumed', *REQUIRED[7:]]


class LauncherReceiptTest(unittest.TestCase):
    def test_exact_persisted_two_launch_proof(self):
        verify(success())

    def test_transient_icon_or_false_persistence_rejected(self):
        for original, wrong in ((REQUIRED[2], 'Initial theme: teal followThemeIcon=true'),
                                (REQUIRED[3], 'Persisted theme: auto followThemeIcon=true'),
                                (REQUIRED[4], 'First-launch native icon: default'),
                                (REQUIRED[6], 'Pre-relaunch native icon: default'),
                                (REQUIRED[7], 'Restored theme: auto followThemeIcon=true'),
                                (REQUIRED[8], 'Relaunch native icon: default')):
            with self.subTest(wrong=wrong), self.assertRaises(ValueError):
                verify([wrong if x == original else x for x in success()])

    def test_missing_duplicate_or_reordered_start_rejected(self):
        for line in REQUIRED:
            with self.subTest(missing=line), self.assertRaises(ValueError):
                verify([x for x in success() if x != line])
        with self.assertRaises(ValueError):
            verify([*success(), REQUIRED[-1]])
        with self.assertRaises(ValueError):
            verify([*success(), 'Starting Journal'])
        once = success(); once.remove('Starting Journal')
        with self.assertRaises(ValueError):
            verify(once)
        reorder = success(); a,b = reorder.index(REQUIRED[3]),reorder.index(REQUIRED[4])
        reorder[a],reorder[b] = reorder[b],reorder[a]
        with self.assertRaises(ValueError):
            verify(reorder)

    def test_shell_requires_receipt_and_does_not_restart_on_timeout(self):
        shell = (ROOT / 'scripts/icons/check_iphone.sh').read_text()
        self.assertIn('if grep -qx \'JOURNAL_PROBE_ACTIVE_TEAL\' "$marker"; then', shell)
        self.assertIn('python3 scripts/icons/launcher_receipt.py "$marker"', shell)
        self.assertIn("! grep -qx 'JOURNAL_PROBE_ACTIVE_TEAL'", shell)
        self.assertIn('26-2', shell)
        self.assertIn('NSPOSIXErrorDomain', shell)
        self.assertIn('\\(35\\)', shell)
        self.assertIn('alternate icon persistence is unverified', shell)
        branch = shell.split('elif [[ $runtime == 26-2 ]]', 1)[1].split('else\n', 1)[0]
        self.assertIn('exit 1', branch)


if __name__ == '__main__':
    unittest.main()
