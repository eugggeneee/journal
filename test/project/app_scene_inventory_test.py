import hashlib
import json
import tempfile
import sys
import unittest
from pathlib import Path

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"scripts/screenshots"))
import app_route_inventory as inv
import app_states

class AppSceneInventoryTest(unittest.TestCase):
    def setUp(self):
        self.catalog=json.loads(inv.REGISTRY.read_text())

    def test_existing_source_has_no_unreviewed_public_routes(self):
        report=inv.audit(ROOT,self.catalog)
        self.assertIn("showGradeCalculator",report["publicRouteSymbols"])
        self.assertEqual(report["freshCaptureProfiles"],["ios/portrait","android"])
        self.assertNotEqual(report["additionalScenes"],[])
        self.assertFalse(report["archiveChecked"])

    def test_missing_route_entry_is_not_success(self):
        del self.catalog["routes"]["showGradeSheet"]
        with self.assertRaisesRegex(ValueError,"Review new UI routes"):
            inv.audit(ROOT,self.catalog)

    def test_silent_scene_drop_or_alias_is_rejected(self):
        self.catalog["routes"]["showGradeSheet"]["scene"]="invented-mockup-not-a-route"
        with self.assertRaisesRegex(ValueError,"no approved active route fixture"): inv.audit(ROOT,self.catalog)
        self.assertEqual(len(app_states.extra_scenes(ROOT)),len(set(app_states.extra_scenes(ROOT))))

    def test_signed_historical_and_current_sets(self):
        stable,previous,new,current=self.catalog["versions"]
        self.assertEqual(new["additionalScenes"],current["additionalScenes"])
        self.assertEqual(set(new["additionalScenes"])-set(previous["additionalScenes"]), {"appearance-oled","schedule-possible"})
        old=set(stable["additionalScenes"]);new=set(new["additionalScenes"])
        self.assertLess(old,new)
        self.assertTrue({"schedule-offline-cached","grade-new","home-countdown-61"}<=old)
        self.assertTrue({"schedule-week","reminder-task-time","schedule-changes","grade-calculator"}<=new-old)
        self.assertFalse(any(x.startswith(("home-widget","lock-widget","launcher")) for x in new))
        self.assertEqual(len(self.catalog["archive"]["pages"]),24)
        self.assertEqual(len({p["id"] for p in self.catalog["archive"]["pages"]}),24)

    def test_current_tree_does_not_store_historical_archive(self):
        self.assertFalse((ROOT/self.catalog["archive"]["path"]).exists())
        with self.assertRaisesRegex(ValueError,"use the pinned historical checkout"):
            inv.audit(ROOT,self.catalog,verify_archive=True)

    def test_historical_checkout_archive_uses_its_own_catalog(self):
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp)
            record={"path":"design/penpot/history.penpot",
                    "sha256":hashlib.sha256(b"historical bytes").hexdigest()}
            local=root/"original-position/history.penpot"
            local.parent.mkdir()
            local.write_bytes(b"historical bytes")
            historical=root/"scripts/screenshots/app_route_catalog.json"
            historical.parent.mkdir(parents=True)
            saved={"archive":{"path":local.relative_to(root).as_posix(),
                              "sha256":record["sha256"]}}
            historical.write_text(json.dumps(saved))
            inv.verify_historical_archive(root,record)
            local.write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError,"bytes changed"):
                inv.verify_historical_archive(root,record)
            saved["archive"]["sha256"]="0"*64
            historical.write_text(json.dumps(saved))
            with self.assertRaisesRegex(ValueError,"catalog digest differs"):
                inv.verify_historical_archive(root,record)
            saved["archive"]={"path":"../outside.penpot","sha256":record["sha256"]}
            historical.write_text(json.dumps(saved))
            with self.assertRaisesRegex(ValueError,"escapes the source checkout"):
                inv.verify_historical_archive(root,record)

    def test_fixture_injection_is_source_gated_not_replacement_widgets(self):
        from app_prepare import inject
        legacy=(ROOT/"scripts/screenshots/scenes.dart.in").read_text()
        text=app_states.inject(inject(legacy,ROOT),ROOT)
        for actual in ("showBellsSheet(context()", "showMarkSheet(context()", "ctl.jumpTo(", "find.byType(PairReminder)", "cachedDiff.withPreviousSlots("):
            self.assertIn(actual,text)
        self.assertNotIn("RenderRepaintBoundary",text)
        self.assertNotIn("toImageSync",text)
        with self.assertRaisesRegex(ValueError,"Unrecognized release capture fixture"):
            app_states.inject(text.replace("await page('$brightness/data', const DataSettingsPage());",""),ROOT)

    def test_only_app_routes_reach_native_capture(self):
        import os
        from unittest.mock import patch
        from record import allowed_scenes
        from app_capture import scenes
        with patch.dict(os.environ, JOURNAL_APP_DEVICE_RECEIPT=""):
            palette = allowed_scenes(ROOT, palette=True)
            self.assertIn("home-default", palette)
            self.assertNotIn("home-red", palette)
            self.assertIn("orientation-probe", allowed_scenes(ROOT, wide=True))
        with patch.dict(os.environ, JOURNAL_APP_DEVICE_RECEIPT="proof.json"):
            self.assertEqual(allowed_scenes(ROOT, palette=True), set(scenes(ROOT)))
            for wide in (False, True):
                allowed = allowed_scenes(ROOT, wide=wide)
                self.assertFalse(allowed & {"widgets-settings", "home-widget", "lock-screen", "launcher"})
        with patch.object(app_states, "extra_scenes", return_value=["widgets-settings"]):
            with self.assertRaisesRegex(ValueError, "Only Journal"):
                scenes(ROOT)
