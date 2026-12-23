"""Both native implementations must use the same extracted vector motif."""
import re
from pathlib import Path
import unittest

ROOT=Path(__file__).resolve().parents[2]
class WidgetArtTest(unittest.TestCase):
    def test_exact_native_vector_coordinates_and_opacity(self):
        swift=(ROOT/'scripts/widgets/ios_v2/JournalWidgetMotif.swift').read_text()
        kotlin=(ROOT/'scripts/widgets/android_v2/JournalWidgetMotif.kt').read_text()
        s=re.findall(r'\((0\.0[58]), \[(.*?)\]\)',swift)
        k=re.findall(r'(0\.0[58])f to floatArrayOf\((.*?)\)',kotlin)
        self.assertEqual(len(s),2)
        self.assertEqual(len(k),2)
        for (alpha,points),(other,flat) in zip(s,k):
            self.assertEqual(alpha,other)
            xy=[float(v) for v in re.findall(r'-?\d+\.\d+',points)]
            native=[float(v) for v in re.findall(r'(-?\d+\.\d+)f',flat)]
            self.assertEqual(xy,native)
            self.assertEqual(len(xy),96)
        self.assertFalse((ROOT/'assets/widgets/countdown.json').exists())
        self.assertFalse((ROOT/'scripts/widgets/art.py').exists())
        self.assertNotIn('assets/widgets/countdown.json',(ROOT/'pubspec.yaml').read_text())
