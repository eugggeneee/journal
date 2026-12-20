import unittest
from scripts.project.test_groups import groups

class DiscoveryTest(unittest.TestCase):
    def test_all_files_once_even_without_timings(self):
        files = list("abcdefgh")
        a,b = groups(files,{"a":700,"b":500,"old":900})
        self.assertCountEqual(a+b,files)
        self.assertFalse(set(a)&set(b))
        self.assertNotIn('b',a)
        self.assertEqual([a,b],groups(files[::-1],{"a":700,"b":500,"old":900}))
        with self.assertRaises(ValueError):
            groups([], {})
