"""Model matching for the transparent GitHub mockups used by the handbook."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from docs_capture_frames import capture_housing


def spec(platform, size, kind="device-capture", theme="light"):
    return capture_housing(dict(platform=platform, width=size[0], height=size[1], kind=kind, theme=theme))


class CaptureHousingTests(unittest.TestCase):
    def test_exact_profiles_and_native_orientations(self):
        self.assertEqual(spec("iPhone 17 Simulator", (1206, 2622)), ("portrait", "light", "iPhone 17"))
        self.assertEqual(spec("iPhone 17 Simulator", (2622, 1206), theme="dark"), ("iphone", "dark", "iPhone 17"))
        self.assertEqual(spec("iPad Simulator", (2360, 1640)), ("ipad", "silver", "iPad (A16)"))
        self.assertEqual(spec("Pixel 10 Emulator", (1080, 2424)), ("android", "indigo", "Pixel 10"))
        self.assertEqual(spec("Pixel Tablet Emulator", (2560, 1600)), ("tablet", "porcelain", "Pixel Tablet"))

    def test_does_not_substitute_frames_for_unmatched_models_or_renders(self):
        self.assertIsNone(spec("Pixel 10 Emulator", (1080, 2400)))
        self.assertIsNone(spec("Системный хост виджетов · Pixel 6 Emulator", (1080, 2400)))
        self.assertIsNone(spec("iPhone 17 Simulator", (1206, 2622), "flutter-qa"))
        self.assertIsNone(spec("iPhone 17 Simulator", (1206, 2622), "widget-render"))


if __name__ == "__main__":
    unittest.main()
