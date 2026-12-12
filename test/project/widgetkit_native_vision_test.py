import sys
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'scripts/widgets'))
from springboard_vision_fallback import (CANCEL, OPEN_MODAL, UnexpectedNativeDisplay,
                                        coordinate, find, live_small, safe_home_background)

def row(text,y=900,confidence=.88):
    return dict(text=text,confidence=confidence,x=450,y=y,width=280,height=70)

def home():
    return dict(text=[row('Camera'),row('Photos'),row('До звонка'),row('До конца пары')],
                neutralTimerRegions=[{'width':486,'height':495,'points':1990}])

class VisionEvidenceTest(unittest.TestCase):
    def test_native_home_not_gallery(self):
        data=home()
        self.assertTrue(live_small(data))
        large=home()
        large['neutralTimerRegions'][0]['width']=980
        self.assertFalse(live_small(large))
        self.assertFalse(live_small(dict(data,text=data['text'][2:])))
        self.assertFalse(live_small(dict(data,text=[*data['text'],row('Add Widget')])))

    def test_unique_control_and_observed_dialog_match(self):
        data={'text':[row('Journal',80),row('Journal',876),row('Journal',1040,.50)]}
        with self.assertRaises(UnexpectedNativeDisplay):
            find(data,('Journal',))
        self.assertEqual(coordinate(find(data,('Journal',),lambda r:r['y']>140)),('197','304'))
        self.assertEqual(safe_home_background(home()),('200','697'))
        modal={'text':[row('Open in “Journal”?',1155),row('Cancel',1330)]}
        self.assertIsNotNone(find(modal,OPEN_MODAL))
        self.assertIsNotNone(find(modal,CANCEL))
        self.assertIsNone(find({'text':[row('Open in “Calendar”?')]}, OPEN_MODAL))
