"""Reviewed native native artwork across Journal screens."""
from pathlib import Path
import re
import shutil
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/screenshots"))
import app_states
from app_capture import scenes


class NativeArtworkGallery(unittest.TestCase):
    def test_exact_explicit_native_contexts(self):
        parts = app_states._parts()
        declared = [name for line in re.findall(
            r"^\s*// requires: ([-a-z0-9 ]+)$", parts["artwork"], re.M)
                    for name in line.split()]
        self.assertEqual(len(declared), len(set(declared)))
        self.assertEqual(set(declared), app_states.ARTWORK_SCENES)
        self.assertEqual(len(app_states.ARTWORK_CONTEXTS), 11)
        self.assertEqual(len(app_states.ARTWORK_SCENES), 110)
        for context in app_states.ARTWORK_CONTEXTS:
            self.assertEqual(sum(f"{context}-{index:02d}" in app_states.ARTWORK_SCENES
                                 for index in range(1,11)),10)

    def test_historical_capture_unchanged_new_source_must_supply_all_motifs(self):
        with tempfile.TemporaryDirectory() as tmp:
            app = Path(tmp)
            shutil.copytree(ROOT / "lib", app / "lib")
            (app / "assets/icons").mkdir(parents=True)
            shutil.copyfile(ROOT / "assets/icons/icons.json", app / "assets/icons/icons.json")
            (app / "pubspec.yaml").write_text("version: 1.1.1-beta.26+102\n")
            old = set(scenes(app))
            new_ids = app_states.ARTWORK_SCENES
            self.assertFalse(old & new_ids)
            (app / "pubspec.yaml").write_text("version: 1.1.1-beta.27+103\n")
            new = set(scenes(app))
            self.assertEqual(new & new_ids, new_ids)
            self.assertEqual(len(new-old), 24+len(new_ids))
            (app / "lib/ui/kit/components/record_motif.dart").unlink()
            with self.assertRaisesRegex(ValueError, "missing source"):
                scenes(app)

    def test_actual_route_state_and_reversible_harness(self):
        parts = app_states._parts()
        art = parts["artwork"]
        for code in ("JournalApp(store:store,repo:repo)", "JournalArtwork.debugVariantOverride = variant",
                     "JournalArtwork.debugVariantOverride = previousArtwork",
                     "tester.widget<RecordMotif>", "HomeMetricDetail", "pult-subgroup-",
                     "Свернуть карточку", "Развернуть карточку", "store.saveGrade(grade)",
                     "store.saveTask(task)", "find.byType(SettingsHeroArtwork)",
                     "find.byType(ExpressiveState)"):
            self.assertIn(code, art)
        for prohibited in ("RenderRepaintBoundary", "toImageSync", "ImageRenderer", "RemoteViews"):
            self.assertNotIn(prohibited, art)

    def test_paired_iphone_current_timeout_preserves_historical_25_and_current_40(self):
        from app_prepare import inject
        from palette_capture import fixture
        for minutes in (25,40):
            with tempfile.TemporaryDirectory() as tmp:
                app = Path(tmp)
                tests = app / "integration_test"
                tests.mkdir()
                path = tests / "journal_screens_test.dart"
                base = inject((ROOT / "scripts/screenshots/scenes.dart.in").read_text(), ROOT)
                base = base.replace("const Timeout(Duration(minutes: 25))",
                                    f"const Timeout(Duration(minutes: {minutes}))")
                path.write_text(base)
                fixture(app, ["default"], False, keep_home_variants=True)
                output = path.read_text()
                self.assertIn("const Timeout(Duration(minutes: 45))", output)
                self.assertIn("registerPortrait(\"default\");", output)

if __name__ == "__main__":
    unittest.main()
