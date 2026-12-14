import plistlib
import struct
import unittest

from scripts.release.verify_group import signed_groups


class AppGroupTest(unittest.TestCase):
    def test_signed_groups(self):
        group = "group.eugggeneee.journal"
        xml = plistlib.dumps({"com.apple.security.application-groups": [group]})
        xml_blob = struct.pack(">II", 0xFADE7171, 8 + len(xml)) + xml
        der_blob = struct.pack(">II", 0xFADE7172, 8)
        size = 28 + len(xml_blob) + len(der_blob)
        slots = struct.pack(">IIII", 5, 28, 7, 28 + len(xml_blob))
        signature = struct.pack(">III", 0xFADE0CC0, size, 2) + slots + xml_blob + der_blob
        header = struct.pack("<8I", 0xFEEDFACF, 0x0100000C, 0, 2, 1, 16, 0, 0)
        binary = header + struct.pack("<4I", 0x1D, 16, 48, size) + signature
        self.assertEqual(signed_groups(binary), [group])
        with self.assertRaises(ValueError):
            signed_groups(binary[:-1])
        with self.assertRaisesRegex(ValueError, "XML и DER"):
            signed_groups(binary.replace(slots, bytes(len(slots))))
