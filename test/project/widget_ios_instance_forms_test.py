"""Verify what really goes through the release installer and @Parameter metadata."""
import re
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

class IOSWidgetEditSheets(unittest.TestCase):
    def test_only_applicable_fields_are_registered_for_each_kind(self):
        swift = subprocess.check_output([sys.executable, str(ROOT/'scripts/widgets/install.py'), 'swift'], text=True)
        same = {'color', 'motif', 'hidePersonal'}
        schedule = {'rooms', 'times', 'showTomorrow'}
        for key in ('now', 'schedule', 'tasks', 'grades', 'absences', 'week', 'actions'):
            name = 'Journal' + key.title() + 'Configuration'
            start = swift.index('struct ' + name + ': WidgetConfigurationIntent')
            block = swift[start:swift.index(f'private struct JournalV2{key.title()}: Widget', start)]
            fields = same | (schedule if key in ('now','schedule') else set()) | ({'statistics','includePauses'} if key == 'now' else set())
            self.assertEqual(set(re.findall(r'@Parameter\([^)]*\) var (\w+):', block)), fields|{'illustrations'}, key)
            self.assertEqual(set(re.findall(r'\\\.\$(\w+)', block)), fields, key)
            self.assertIn('@Parameter(title:"Фон") var motif:JournalMotif?', block)
            self.assertIn('motif:JournalMotif.effective(motif,legacy:illustrations)', block)
            self.assertIn(f'JournalBoard.{key}.kind, intent: {name}.self', swift)
            self.assertIn(f'JournalBoardProvider<{name}>(kind:.{key})', swift)
        self.assertEqual(swift.count('private struct JournalV2'),7)
        self.assertNotIn('struct JournalBoardConfiguration:',swift)

if __name__ == '__main__': unittest.main()
