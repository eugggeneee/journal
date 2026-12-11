"""Проверка обязательных пользовательских сцен и полноты галереи."""
import importlib.util
import json
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
if not importlib.util.find_spec('PIL'):
    raise unittest.SkipTest('Для проверок галереи нужен Pillow')

sys.path.insert(0, str(ROOT / 'scripts/screenshots'))
from journeys import SOURCES
from pack import MODES, media_names, names, recipe_hashes


class GalleryPostersTest(unittest.TestCase):
    def setUp(self):
        icons = json.loads((ROOT / 'assets/icons/icons.json').read_text(encoding='utf-8'))
        self.scenes = names(icons)

    def test_new_posters_keep_all_scenes_and_theme_pairs(self):
        self.assertEqual(len(self.scenes), len(set(self.scenes)))
        self.assertEqual(len(self.scenes), 73)
        self.assertEqual(SOURCES['first-run'], ('welcome-1', 'welcome-2', 'welcome-3',
                                               'welcome-3-ready', 'welcome-4', 'welcome-5'))
        self.assertEqual(SOURCES['interactive-tour'], tuple(f'tour-{i}' for i in range(1, 10)))
        expected_media = media_names(self.scenes)
        for poster, scenes in SOURCES.items():
            self.assertIn(f'mockups/{poster}.webp', expected_media)
            self.assertIn(f'mockups/{poster}-dark.webp', expected_media)
            for mode in MODES:
                self.assertTrue(all(f'ios/{mode}/{scene}-raw.webp' in expected_media for scene in scenes))
        self.assertEqual(len(expected_media), 459)

    def test_recipe_changes_with_inventory(self):
        hashes = recipe_hashes(self.scenes)
        reduced = recipe_hashes(self.scenes[:-1])
        self.assertNotEqual(hashes['specSHA256'], reduced['specSHA256'])
        self.assertEqual(hashes['fixtureSHA256'], reduced['fixtureSHA256'])
        self.assertEqual(hashes, recipe_hashes(list(self.scenes)))
