"""Integrity checks for the current design without a running Penpot instance."""
from collections import Counter
import json
from pathlib import Path
import sys
import unittest
from zipfile import ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts/project"))
import penpot


class PenpotTest(unittest.TestCase):
    def test_snapshot(self):
        penpot.verify(penpot.CURRENT, penpot.CURRENT_SHA)
        penpot.verify(penpot.HISTORY, penpot.HISTORY_SHA)
        with ZipFile(penpot.CURRENT) as archive:
            def read(name):
                return json.loads(archive.read(name))

            root = "files/" + read("manifest.json")["files"][0]["id"] + "/"
            tokens = read(root + 'tokens.json')
            oled = tokens['Journal/oled']['color']
            self.assertEqual(oled['surface']['$value'], '#000000')
            self.assertEqual(oled['primary'], tokens['Journal/dark']['color']['primary'])
            pages = {}
            layers = {}
            for name in archive.namelist():
                if name.startswith(root + "pages/"):
                    data = read(name)
                    if name.count("/") == 3:
                        pages[data["id"]] = data["index"]
                    else:
                        layers.setdefault(data["pageId"], {})[data["id"]] = data
            self.assertEqual(sorted(pages.values()), list(range(24)))
            self.assertEqual(layers.keys(), pages.keys())
            images = {}
            motion = set()
            counts = Counter()
            for page, shapes in layers.items():
                for shape in shapes.values():
                    for child in shape.get("shapes", []):
                        self.assertEqual(shapes[child]["parentId"], shape["id"])
                    for link in shape.get("interactions", []):
                        self.assertEqual(shapes[link["destination"]]["type"], "frame")
                    for fill in shape.get("fills", []):
                        if "fillImage" not in fill or pages[page] < 5:
                            continue
                        image = fill["fillImage"]
                        media = read(root + "media/" + image["id"] + ".json")
                        obj = "objects/" + media["mediaId"]
                        suffix = media["mtype"].split("/")[1]
                        self.assertEqual(archive.getinfo(obj + "." + suffix).file_size,
                                         read(obj + ".json")["size"])
                        self.assertAlmostEqual(shape["width"] / shape["height"],
                                               image["width"] / image["height"])
                        if pages[page] == 23:
                            motion.add(obj)
                        else:
                            images.setdefault(obj, []).append(pages[page])
                        counts[pages[page]] += 1
            self.assertEqual((counts[23], len(motion)), (12, 12))
            # The same task form can be opened from a lesson and from the task list.
            shared = [sorted(v) for v in images.values() if len(v) > 1]
            self.assertEqual(shared, [[10, 14]])
            self.assertEqual(len(images), 559)
            self.assertEqual(sum(counts[p] for p in range(5, 18)), 480)
            self.assertEqual(sum(counts[p] for p in range(18, 21)), 40)
            self.assertEqual((counts[21], counts[22]), (20, 20))
