import plistlib
import struct
import unittest

from scripts.release.verify_group import signed_groups, verify_journal_group

# unittest discover imports from this directory; support direct module runs too.
if __package__:
    from .ipa_signature_fixture import (
        GROUP, GROUP_KEY, signed_binary, der_entry, der_plist, tlv,
    )
else:
    from ipa_signature_fixture import (
        GROUP, GROUP_KEY, signed_binary, der_entry, der_plist, tlv,
    )


class AppGroupTest(unittest.TestCase):
    def test_signed_groups(self):
        binary = signed_binary()
        self.assertEqual(signed_groups(binary), [GROUP])
        verify_journal_group(binary)
        with self.assertRaises(ValueError):
            signed_groups(binary[:-1])
        with self.assertRaisesRegex(ValueError, "XML и DER"):
            signed_groups(signed_binary(omit_der=True))

    def test_types_long_lengths_and_nested_entitlements_agree(self):
        rights = {GROUP_KEY: [GROUP], "extra": {
            "enabled": True, "limit": 256, "count": -1000,
            "data": b"a" * 140, "values": ["строка", 1, False, b"b"]}}
        self.assertEqual(signed_groups(signed_binary(xml_rights=rights)), [GROUP])

    def test_missing_different_or_multiple_group_is_rejected(self):
        for groups in [[], ["group.other"], [GROUP, GROUP], [GROUP, "group.other"]]:
            with self.subTest(groups=groups), self.assertRaises(ValueError):
                verify_journal_group(signed_binary(xml_rights={GROUP_KEY: groups}))
        with self.assertRaises(ValueError):
            verify_journal_group(signed_binary(xml_rights={}))

    def test_differing_xml_der_rights_are_never_accepted(self):
        for xml, der in [
            ({GROUP_KEY: [GROUP]}, {GROUP_KEY: ["group.other"]}),
            ({GROUP_KEY: [GROUP]}, {}),
            ({GROUP_KEY: [GROUP], "extra": True}, {GROUP_KEY: [GROUP], "extra": 1}),
            ({GROUP_KEY: [GROUP], "extra": 42}, {GROUP_KEY: [GROUP], "extra": 43}),
        ]:
            with self.subTest(xml=xml, der=der), self.assertRaisesRegex(ValueError, "не совпадают"):
                signed_groups(signed_binary(xml_rights=xml, der_rights=der))

    def test_malformed_xml_and_der_fail_closed(self):
        duplicate_der_key = tlv(0x70, tlv(0x02, b"\x01") + tlv(
            0xB0, 2 * der_entry(GROUP_KEY, [GROUP])))
        duplicate_xml_key = plistlib.dumps({GROUP_KEY: [GROUP]}).replace(
            b"</dict>", b"<key>" + GROUP_KEY.encode() + b"</key><array><string>"
            + GROUP.encode() + b"</string></array></dict>", 1)
        der = der_plist({GROUP_KEY: [GROUP]})
        for binary in [
            signed_binary(der=b""),
            signed_binary(der=der[:-1]),
            signed_binary(der=der + b"\x00"),
            signed_binary(der=bytes([0x70, 0x80]) + der[2:]),
            signed_binary(der=bytes([0x70, 0x81, der[1]]) + der[2:]),
            signed_binary(der=duplicate_der_key),
            signed_binary(xml=duplicate_xml_key),
            signed_binary(xml=b"<?xml invalid"),
            signed_binary(xml=plistlib.dumps({GROUP_KEY: [GROUP]}, fmt=plistlib.FMT_BINARY)),
            signed_binary(der_magic=0xFADE7171),
            signed_binary(duplicate=True),
            signed_binary(xml_rights={GROUP_KEY: "not-an-array"}),
        ]:
            with self.subTest(index=binary[:4], size=len(binary)), self.assertRaises(ValueError):
                signed_groups(binary)

    def test_mach_o_lengths_and_overlapping_signature_slots_are_invalid(self):
        original = signed_binary()

        def overwrite(at, fmt, value):
            return original[:at] + struct.pack(fmt, value) + original[at+4:]

        # Mach-O command table, LC_CODE_SIGNATURE, superblob count and slots.
        for damaged in [
            original[:31],
            overwrite(16, "<I", 999999),
            overwrite(20, "<I", 0),
            overwrite(36, "<I", 0),
            overwrite(40, "<I", 0),
            overwrite(44, "<I", 0xffffffff),
            overwrite(56, ">I", 0xffffffff),
            overwrite(64, ">I", 12),  # slot points into index
            overwrite(72, ">I", 28),  # two records overlap
            overwrite(80, ">I", 0xffffffff),  # XML blob length
        ]:
            with self.subTest(damaged=damaged[:40]), self.assertRaises(ValueError):
                signed_groups(damaged)
