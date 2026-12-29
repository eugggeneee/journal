import copy
import json
from pathlib import Path
import sys
import unittest

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/project'))
import penpot_beta27_promote as promote

class ExactPromotionCoverage(unittest.TestCase):
    def test_pinned_primary_and_complete_structural_counts(self):
        raw=(ROOT/'design/penpot/Journal-1.1.1-beta.27-captures.json').read_bytes()
        primary=json.loads(raw)
        rows=copy.deepcopy(primary['images'])
        for r in rows:r['objectId']='canonical-'+r['objectId']
        addition=[dict(profile='synthetic-fixture',path=str(i),pageId='new-page',imageId='new-'+str(i),mediaId='media-'+str(i))
                  for i in range(4908)]
        refs=[]
        for group,n in [('app',176),('widgets',498)]:
            for i,r in enumerate(rows[:n]):
                original={k:r[k] for k in ('profile','path','sha256','width','height','pageId','imageId','objectId')}
                refs.append(dict(group=group,slot=[i],original=original))
        plan=dict(baseRevision=promote.BASE,sourceRevision=promote.SOURCE,artifacts={str(i):{} for i in range(14)},
                  publication=dict(releaseId=500870294,sourceRevision=promote.SOURCE,tag=promote.TAG),
                  captureRun=dict(id=52365410311,androidRecovery={'id':52375360761},iosRecovery={'id':52461561697},ipadRecovery={'id':52461624642}))
        cap=dict(schema='journal-beta27-single-current-v1',basePages=0,excludedHistoricalPages=76,
                 primaryImages=3844,additionalImages=4908,images=rows+addition,baseReferences=refs,
                 base=dict(pages=95,archiveSha256=promote.PRIMARY,capturesSha256=promote.CAPTURES,baseRevision=promote.BASE),
                 identity=plan,pages=primary['pages']+[dict(id='new-page',index=19,sceneCount=4908)])
        self.assertEqual(promote.validate_cap(cap,primary_raw=raw),plan)
        import penpot_motif_ipad_seal as seal
        from penpot_motif_ipad_seal_test import Attempt1ReceiptTest
        source_fixture=Attempt1ReceiptTest();source_fixture.setUp()
        source=source_fixture.verify()
        plan['captureRun']['ipadRecovery']=dict(kind='sealed-preverify',id=999,workflowRevision='a'*40,
                                              workflowSha256='b'*64,sourceReceipt=source)
        prior=plan['artifacts'].pop('0')
        plan['artifacts']['iPad']=dict(id=1000,run=999,jobId=2000,workflowRevision='a'*40,
                                     name='widget-motif-supplement-ios-iPad-999')
        self.assertEqual(promote.validate_cap(cap,primary_raw=raw),plan)
        plan['artifacts']['iPad']['id']=seal.RAW_ID
        with self.assertRaisesRegex(ValueError,'Fresh sealed iPad run'):promote.validate_cap(cap,primary_raw=raw)
        plan['artifacts'].pop('iPad');plan['artifacts']['0']=prior
        plan['captureRun']['ipadRecovery']={'id':52461624642}

        cap['images'][0]['sha256']='bad'
        with self.assertRaisesRegex(ValueError,'Original current native frame'):promote.validate_cap(cap,primary_raw=raw)
        cap['images'][0]['sha256']=primary['images'][0]['sha256']
        cap['identity']['captureRun']['iosRecovery']['id']=1
        with self.assertRaisesRegex(ValueError,'Wrong exact supplement'):promote.validate_cap(cap,primary_raw=raw)
        cap['identity']['captureRun']['iosRecovery']['id']=52461561697
        cap['baseReferences'].pop()
        with self.assertRaisesRegex(ValueError,'Incomplete exact'):promote.validate_cap(cap,primary_raw=raw)
