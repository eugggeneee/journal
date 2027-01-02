import unittest
from scripts.release.resignable import inspect
if __package__:
    from .ipa_signature_fixture import signed_binary
else:
    from ipa_signature_fixture import signed_binary

class ResignableEnvelope(unittest.TestCase):
    def test_device_adhoc(self):
        inspect(signed_binary())

    def test_rejects_non_device_and_unexpected_signing_state(self):
        for args in [dict(flags=0),dict(platform=7),dict(claims=True),dict(cms=b'signed'),dict(no_directory=True)]:
            with self.subTest(args=args), self.assertRaises(ValueError): inspect(signed_binary(**args))

    def test_rejects_incomplete_envelope(self):
        for end in (4,30,40,70,78,-1):
            with self.subTest(end=end),self.assertRaises(ValueError):inspect(signed_binary()[:end])
