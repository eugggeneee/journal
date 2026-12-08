"""Проверка локальных скиллов и входной карты для агентов."""
from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[2]
SKILLS = ROOT / '.agents' / 'skills'
LINK = re.compile(r'\]\((\.agents/skills/[a-z0-9-]+/SKILL\.md)\)')


class AgentSkillsTest(unittest.TestCase):
    def test_project_map_indexes_every_skill(self):
        actual = {p.relative_to(ROOT).as_posix() for p in SKILLS.glob('*/SKILL.md')}
        listed = set(LINK.findall((ROOT / 'AGENTS.md').read_text(encoding='utf-8')))
        self.assertTrue(actual, 'Нет локальных скиллов проекта')
        self.assertEqual(listed, actual)

    def test_skill_frontmatter_and_folder_names(self):
        for folder in SKILLS.iterdir():
            if not folder.is_dir():
                continue
            with self.subTest(skill=folder.name):
                raw = (folder / 'SKILL.md').read_text(encoding='utf-8')
                match = re.fullmatch(r'---\nname: ([a-z0-9-]+)\ndescription: ([^\n]+)\n---\n(.+)', raw, re.S)
                self.assertIsNotNone(match, 'Ожидаются имя, описание и инструкция')
                name, description, body = match.groups()
                self.assertRegex(name, r'^[a-z0-9]+(?:-[a-z0-9]+)*$')
                self.assertEqual(name, folder.name)
                self.assertLessEqual(len(name), 64)
                self.assertLessEqual(len(description), 1024)
                self.assertTrue(body.strip())
