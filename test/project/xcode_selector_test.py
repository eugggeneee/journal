"""Prove selector drains xcodebuild stdout before selecting the required SDK."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[2]
SELECTOR=ROOT/'scripts/icons/select_xcode.sh'

class XcodeSelectorTest(unittest.TestCase):
    def run_selector(self,version):
        with tempfile.TemporaryDirectory() as td:
            root=Path(td);bin_dir=root/'bin';bin_dir.mkdir()
            fake=root/'Selected Xcode.app'
            developer=fake/'Contents/Developer';developer.mkdir(parents=True)
            tool=fake/'Contents/Applications/Icon Composer.app/Contents/Executables/ictool'
            tool.parent.mkdir(parents=True);tool.touch();tool.chmod(0o755)
            (bin_dir/'xcode-select').write_text('#!/bin/sh\nprintf "%s\\n" "$FAKE_DEVELOPER"\n')
            (bin_dir/'sudo').write_text(
                '#!/bin/sh\n'
                'test "$1" = xcode-select && test "$2" = --switch || exit 99\n'
                'printf "%s\\n" "$3" >> "$FAKE_SELECTED"\n'
            )
            # Emulate Xcode's actual separate writes and abort on early close.
            # The old | head -n1 selects briefly, then raises exit 134.
            (bin_dir/'xcodebuild').write_text(
                '#!/usr/bin/env python3\n'
                'import os,sys,time\n'
                'from pathlib import Path\n'
                'assert sys.argv[1:]==["-version"]\n'
                'try:\n'
                '    os.write(1,(os.environ["FAKE_XCODE_VERSION"]+chr(10)).encode())\n'
                '    time.sleep(0.25)\n'
                '    os.write(1,b"Build version 27A9275"+bytes([10]))\n'
                'except BrokenPipeError: os._exit(134)\n'
                'with Path(os.environ["FAKE_COMPLETED"]).open("a") as out:out.write("complete"+chr(10))\n'
            )
            for tool in bin_dir.iterdir():tool.chmod(0o755)
            env={**os.environ,'PATH':str(bin_dir)+os.pathsep+os.environ['PATH'],'JOURNAL_XCODE_MAJOR':'27',
                 'FAKE_DEVELOPER':str(developer),'FAKE_XCODE_VERSION':version,
                 'FAKE_SELECTED':str(root/'selected.txt'),'FAKE_COMPLETED':str(root/'complete.txt')}
            result=subprocess.run(['bash',str(SELECTOR)],env=env,cwd=root,capture_output=True,text=True,timeout=20)
            selection=(root/'selected.txt').read_text().splitlines() if (root/'selected.txt').exists() else []
            complete=(root/'complete.txt').read_text().splitlines() if (root/'complete.txt').exists() else []
            if selection:self.assertEqual(Path(selection[0]).resolve(),developer.resolve())
            return result,selection,complete

    def test_multiline_version_producer_is_not_cut_off(self):
        result,selection,complete=self.run_selector('Xcode 27.1')
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual(len(selection),1)
        self.assertEqual(complete,['complete','complete'])
        self.assertIn('Xcode 27.1',result.stdout)
        self.assertIn('Build version 27A9275',result.stdout)

    def test_wrong_major_still_refused(self):
        result,selection,complete=self.run_selector('Xcode 26.6')
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(selection,[])
        self.assertGreaterEqual(len(complete),1)

if __name__=='__main__':unittest.main()
