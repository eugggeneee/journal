import hashlib
import json
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[2] / 'scripts/widgets'
sys.path.insert(0, str(SCRIPTS))
from check_ios_media import gate


class WidgetKitMediaGateTest(unittest.TestCase):
    def write(self, path, value):
        path.write_text(json.dumps(value))

    def test_require_exact_hash_and_native_springboard_evidence(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            spring = root/'springboard'
            spring.mkdir()
            sha = 'a' * 40
            self.write(root/'proof.json', {'schema':'journal-widgetkit-smoke/v1',
                       'appGroupWrite':True,'commit':sha})
            clip = spring/'home-add-small-timer.mp4'
            content = bytes(4) + b'ftyp' + bytes(4100)
            clip.write_bytes(content)
            row = {'kind':'timer','screen':'home','mp4':clip.name,'confirmedBy':'test witness',
                   'sha256':hashlib.sha256(content).hexdigest()}
            proof = {'schema':'journal-widgetkit-springboard-probe/v1','commit':sha,
                     'model':'iPhone 17','os':'26.2','screenEvidence':[], 'confirmedClips':[row]}
            self.write(spring/'probe.json',proof)
            with self.assertRaisesRegex(ValueError,'No verified'):
                gate(root)
            proof['screenEvidence'].append({'springboard':True,'ax':'home.json'})
            self.write(spring/'probe.json',proof)
            gate(root)
            clip.write_bytes(content + b'extra')
            with self.assertRaisesRegex(ValueError,'No genuine'):
                gate(root)
            proof['commit'] = 'b' * 40
            self.write(spring/'probe.json',proof)
            with self.assertRaisesRegex(ValueError,'do not match'):
                gate(root)
