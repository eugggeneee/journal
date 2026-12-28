"""Small structurally valid Mach-O/SuperBlob/DER fixtures. Not signed binaries."""

import plistlib
import struct

GROUP_KEY = "com.apple.security.application-groups"
GROUP = "group.eugggeneee.journal"


def tlv(tag, body):
    size = len(body)
    if size < 128:
        length = bytes([size])
    else:
        raw = size.to_bytes((size.bit_length() + 7) // 8, "big")
        length = bytes([0x80 | len(raw)]) + raw
    return bytes([tag]) + length + body


def der_value(value):
    if isinstance(value, bool):
        return tlv(0x01, b"\xff" if value else b"\x00")
    if isinstance(value, str):
        return tlv(0x0C, value.encode())
    if isinstance(value, bytes):
        return tlv(0x04, value)
    if isinstance(value, int):
        raw = value.to_bytes(8, "big", signed=True)
        while len(raw) > 1 and (raw[0] == 0 and raw[1] < 128
                                or raw[0] == 255 and raw[1] >= 128):
            raw = raw[1:]
        return tlv(0x02, raw)
    if isinstance(value, list):
        return tlv(0x30, b"".join(der_value(item) for item in value))
    if isinstance(value, dict):
        return tlv(0xB0, b"".join(der_entry(key, item) for key, item in value.items()))
    raise TypeError(value)


def der_entry(key, value):
    return tlv(0x30, der_value(key) + der_value(value))


def der_plist(rights):
    return tlv(0x70, tlv(0x02, b"\x01") + der_value(rights))


def signed_binary(*, xml_rights=None, der_rights=None, xml=None, der=None,
                  omit_der=False, der_magic=0xFADE7172, duplicate=False):
    """Make an entitlement fixture with the actual Xcode DER container."""
    if xml_rights is None:
        xml_rights = {GROUP_KEY: [GROUP]}
    if der_rights is None:
        der_rights = xml_rights
    if xml is None:
        xml = plistlib.dumps(xml_rights)
    if der is None:
        der = der_plist(der_rights)
    entries = [(5, 0xFADE7171, xml)]
    if not omit_der:
        entries.append((7, der_magic, der))
    if duplicate:
        entries.append((5, 0xFADE7171, xml))
    slots, blobs = b"", b""
    for kind, magic, body in entries:
        slots += struct.pack(">II", kind, 12 + 8*len(entries) + len(blobs))
        blobs += struct.pack(">II", magic, 8 + len(body)) + body
    size = 12 + len(slots) + len(blobs)
    signature = struct.pack(">III", 0xFADE0CC0, size, len(entries)) + slots + blobs
    header = struct.pack("<8I", 0xFEEDFACF, 0x0100000C, 0, 2, 1, 16, 0, 0)
    return header + struct.pack("<4I", 0x1D, 16, 48, size) + signature
