"""Reject missing, duplicate or metadata-only native motif evidence."""
from pathlib import Path
import sys
import tempfile
import unittest
from PIL import Image, PngImagePlugin

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/screenshots'))
from app_capture import artwork_context_proof
from app_states import ARTWORK_CONTEXTS


class NativeArtworkEvidence(unittest.TestCase):
    def test_exact_contexts_and_ten_content_changes(self):
        with tempfile.TemporaryDirectory() as work:
            root=Path(work); images=set()
            for mode in ('light','dark'):
                (root/mode).mkdir()
                for context in ARTWORK_CONTEXTS:
                    for i in range(1,11):
                        rel=f'{mode}/{context}-{i:02d}.png';images.add(rel)
                        Image.new('RGBA',(40,60),(i*20,64,100,255)).save(root/rel)
            result=artwork_context_proof(root,images)
            self.assertEqual(result['verifiedScreens'],240)
            self.assertEqual(result['variantsPerContext'],10)
            self.assertEqual(result['contexts'],list(ARTWORK_CONTEXTS))
            a=f'light/{ARTWORK_CONTEXTS[0]}-01.png';b=f'light/{ARTWORK_CONTEXTS[0]}-02.png'
            with self.assertRaisesRegex(ValueError,'Incomplete'):
                artwork_context_proof(root,images-{b})
            # Different encoding/metadata and changed system top row are not
            # a different visible artwork in the drawable screen.
            with Image.open(root/a) as source:
                duplicate=source.convert('RGBA')
            duplicate.putpixel((0,0),(255,255,255,255))
            metadata=PngImagePlugin.PngInfo();metadata.add_text('test','different PNG metadata')
            duplicate.save(root/b,pnginfo=metadata)
            self.assertNotEqual((root/a).read_bytes(),(root/b).read_bytes())
            with self.assertRaisesRegex(ValueError,'Duplicate visible native artwork'):
                artwork_context_proof(root,images)
