import unittest
from xml.etree import ElementTree

from scripts.icons.setup_android import enable_predictive_back


class AndroidPredictiveBackTest(unittest.TestCase):
    def test_application_flag_is_enabled_and_patch_is_idempotent(self):
        for original in ('', ' android:enableOnBackInvokedCallback="false"'):
            with self.subTest(original=original):
                manifest = (
                    '<manifest xmlns:android="http://schemas.android.com/apk/res/android">'
                    f'<application android:label="Journal"{original}>'
                    '<activity android:name=".MainActivity"/>'
                    '</application></manifest>'
                )
                patched = enable_predictive_back(manifest)
                root = ElementTree.fromstring(patched)
                ns = '{http://schemas.android.com/apk/res/android}'
                self.assertEqual(root.find('application').get(ns+'enableOnBackInvokedCallback'), 'true')
                self.assertEqual(root.find('application/activity').get(ns+'name'), '.MainActivity')
                self.assertEqual(patched, enable_predictive_back(patched))
