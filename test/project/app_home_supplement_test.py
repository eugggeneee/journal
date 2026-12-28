"""The supplemental atlas is independent of the published full gallery."""
import hashlib
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/screenshots'))
import app_home_supplement as s


class HomeSupplementTest(unittest.TestCase):
    def test_complete_released_semantic_inventory_and_aliases(self):
        rows=s.catalog()
        self.assertEqual(len(s.STATES),25)
        self.assertEqual(len(rows),510)
        home=[r for r in rows if r['state']!='schedule-current']
        actual={(r['state'],r['fold'],r['motif']) for r in home}
        want={(state,fold,motif) for state,_,_ in s.STATES for fold in s.FOLDS for motif in range(1,11)}
        self.assertEqual(actual,want)
        aliases=[r for r in rows if r['origin']=='baseline']
        self.assertEqual(len(aliases),44)
        self.assertEqual(len({r['baseScene'] for r in aliases}),44)
        self.assertTrue(all(r['sourceScene']==r['baseScene'] and r['shard'] is None for r in aliases))
        self.assertEqual({r['state'] for r in rows if r['defensive']},
                         {'archive','wrong-group','wrong-date','duplicate-slots','choose-group'})
        self.assertTrue(all('onboarding' in r['fixture'] for r in rows if r['state']=='choose-group'))
        self.assertTrue(all(r['origin']=='supplement' for r in rows if r['state'] in {'saturday-rest','sunday-rest'}))
        s.validate_catalog(ROOT)

    def test_bounded_disjoint_native_shards(self):
        groups=[set(s.scenes(i)) for i in range(s.SHARDS)]
        self.assertEqual([len(g) for g in groups],[74,98,98,98,98])
        self.assertEqual([len(s.required(i)) for i in range(s.SHARDS)],[148,196,196,196,196])
        for i,g in enumerate(groups):
            self.assertEqual(s.required(i), {f'{mode}/{scene}.png' for mode in s.MODES for scene in g})
            self.assertTrue(all(g.isdisjoint(other) for other in groups[:i]))
            self.assertTrue(all(r['motif'] in {2*i+1,2*i+2} for r in s.catalog() if r['shard']==i))
        self.assertEqual(len(set.union(*groups)),466)
        self.assertFalse(any('home-supplement-active' in name for name in set.union(*groups)))
        for invalid in (-1,5,True,'0',None):
            with self.assertRaises(ValueError):s.scenes(invalid)

    def test_generated_fixture_is_real_deterministic_release_app(self):
        hashes=set()
        for shard in range(s.SHARDS):
            text=s.fixture_text(ROOT,shard)
            self.assertEqual(s.fixture_sha256(ROOT,shard),hashlib.sha256(text.encode('utf-8')).hexdigest())
            self.assertNotIn('@VARIANTS@',text)
            self.assertNotIn('@EXPECTED@',text)
            self.assertNotIn('@TRANSPORT@',text)
            self.assertIn('JournalApp(store:store,repo:repo)',text)
            self.assertIn('request.headers.set(\'x-journal-native-view\',',text)
            self.assertIn('request.headers.set(\'x-journal-native-dpr\',',text)
            self.assertIn('await tester.tap(row)',text)
            self.assertIn('expect(openBody,findsNothing',text)
            self.assertIn('visible.onVisibleClock(minskInstant(date,670),resumed:true)',text)
            self.assertIn('actualDate.weekday,DateTime.saturday',text)
            self.assertIn('actualDate.weekday,DateTime.sunday',text)
            self.assertIn('publication(\'0002\',actualDate,originalSlots)',text)
            self.assertIn('publication(group,addDays(actualDate,1),originalSlots)',text)
            self.assertIn('[originalSlots.first,originalSlots.first]',text)
            self.assertNotIn('RenderRepaintBoundary',text)
            self.assertNotIn('toImage(',text)
            self.assertEqual(text.count('const _expected = <String>['),1)
            self.assertNotIn("SUPPLEMENT_OK $name",text)
            hashes.add(s.fixture_sha256(ROOT,shard))
        self.assertEqual(len(hashes),5)

    def test_host_preflight_cannot_publish_native_callbacks(self):
        text=s.make(ROOT,0,preflight=True)
        self.assertIn("SUPPLEMENT_OK $name",text)
        self.assertNotIn('127.0.0.1:8765',text)
        self.assertNotIn("Uri.http('127.0.0.1:8765'",text)
        self.assertNotIn('IntegrationTestWidgetsFlutterBinding',text)
        self.assertIn('TestWidgetsFlutterBinding.ensureInitialized()',text)

    def test_wrong_release_fails_closed_before_writes(self):
        with patch.object(s.subprocess,'check_output',return_value='0'*40+'\n'):
            with self.assertRaisesRegex(ValueError,'exact published beta.27'):
                s._verify_source(ROOT)


if __name__=='__main__':unittest.main()
