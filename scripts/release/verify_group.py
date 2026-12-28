"""Verify matching XML/DER App Group entitlements in the ad hoc iOS binaries.

This checks the signed entitlement data, not a simulator or physical device's
provisioning. The packaging workflow separately runs Apple's codesign --verify;
AltStore will replace the ad hoc signature and the OS grants actual access.
"""

import plistlib
import struct
import sys
from xml.parsers.expat import ExpatError
from pathlib import Path


APP_GROUP_KEY = "com.apple.security.application-groups"
JOURNAL_GROUP = "group.eugggeneee.journal"
_MAX_ENTITLEMENTS = 262_144


def _entitlement_blobs(binary: bytes) -> tuple[bytes, bytes]:
    """Read bounded, unambiguous records from the arm64 code signature."""
    if len(binary) < 32 or struct.unpack_from("<II", binary) != (0xFEEDFACF, 0x0100000C):
        raise ValueError("Ожидался исполняемый файл Mach-O arm64")
    commands, command_bytes = struct.unpack_from("<II", binary, 16)
    table_end = 32 + command_bytes
    if not 1 <= commands <= 4096 or not 8 <= command_bytes <= 1_048_576 or table_end > len(binary):
        raise ValueError("Повреждена таблица Mach-O")
    offset = 32
    location = None
    for _ in range(commands):
        if offset + 8 > table_end:
            raise ValueError("Повреждена команда Mach-O")
        command, size = struct.unpack_from("<II", binary, offset)
        if size < 8 or size % 8 or offset + size > table_end:
            raise ValueError("Повреждена длина команды Mach-O")
        if command == 0x1D:  # LC_CODE_SIGNATURE
            if location is not None or size != 16:
                raise ValueError("Неоднозначная подпись Mach-O")
            location = struct.unpack_from("<II", binary, offset + 8)
        offset += size
    if offset != table_end:
        raise ValueError("Неполная таблица Mach-O")
    if location is None:
        raise ValueError("Нет подписи")

    start, size = location
    if start < table_end or size < 12 or start + size > len(binary):
        raise ValueError("Повреждена подпись")
    signature = memoryview(binary)[start:start + size]
    magic, length, count = struct.unpack_from(">III", signature)
    index_end = 12 + count * 8
    if magic != 0xFADE0CC0 or not 1 <= count <= 128 or not index_end <= length <= size:
        raise ValueError("Повреждена подпись")
    slots = {}
    ranges = []
    for kind, at in struct.iter_unpack(">II", signature[12:index_end]):
        if kind in slots or not index_end <= at <= length - 8:
            raise ValueError("Неоднозначная таблица подписи")
        blob_magic, blob_size = struct.unpack_from(">II", signature, at)
        if not 8 <= blob_size <= length - at:
            raise ValueError("Повреждена запись подписи")
        slots[kind] = (blob_magic, at, blob_size)
        ranges.append((at, at + blob_size))
    ranges.sort()
    if any(left[1] > right[0] for left, right in zip(ranges, ranges[1:])):
        raise ValueError("Записи подписи перекрываются")
    if 5 not in slots or 7 not in slots:
        raise ValueError("В подписи нужны права в форматах XML и DER")

    def get(kind, expected):
        blob_magic, at, blob_size = slots[kind]
        if blob_magic != expected or not 8 < blob_size <= 8 + _MAX_ENTITLEMENTS:
            raise ValueError("Повреждены права в формате XML или DER")
        return bytes(signature[at + 8:at + blob_size])

    return get(5, 0xFADE7171), get(7, 0xFADE7172)


def _der_entitlements(data: bytes) -> dict:
    """Decode Xcode codesign DER-plist v1 without external OpenSSL.

    The generated release uses APPLICATION 16, INTEGER version 1 and
    context-specific constructed 16 (dictionary). Support the plist value
    types codesign can encode, but reject unknown tags / non-minimal lengths,
    duplicate dictionary keys and unbounded structures. Equality with the
    independently parsed XML is type-exact via plistlib's canonical XML.
    """
    parsed = 0

    def record(data, at):
        nonlocal parsed
        parsed += 1
        if parsed > 4096 or len(data) - at < 2:
            raise ValueError("Повреждены записи DER")
        tag, first = data[at:at+2]
        at += 2
        if tag & 0x1F == 0x1F:
            raise ValueError("Неизвестный тег DER")
        if first < 128:
            length = first
        else:
            width = first & 127
            if not 1 <= width <= 4 or at + width > len(data) or data[at] == 0:
                raise ValueError("Повреждена длина DER")
            length = int.from_bytes(data[at:at+width], "big")
            at += width
            if length < 128:
                raise ValueError("Неканоническая длина DER")
        if length > len(data) - at:
            raise ValueError("Усечённые права DER")
        return tag, data[at:at+length], at+length

    def only(data, expected):
        tag, body, end = record(data, 0)
        if tag != expected or end != len(data):
            raise ValueError("Неожиданная структура DER")
        return body

    def string(body):
        if not body:
            return ""
        return body.decode("utf-8", errors="strict")

    def value(tag, body, depth):
        if depth > 16:
            raise ValueError("Слишком глубокие права DER")
        if tag == 0x0C:
            return string(body)
        if tag == 0x01 and body in (b"\x00", b"\xff"):
            return body == b"\xff"
        if tag == 0x02 and 1 <= len(body) <= 8:
            if len(body) > 1 and (body[0] == 0 and body[1] < 128
                                  or body[0] == 255 and body[1] >= 128):
                raise ValueError("Неканоническое число DER")
            return int.from_bytes(body, "big", signed=True)
        if tag == 0x04:
            return body
        if tag == 0x30:  # array
            offset = 0
            values = []
            while offset < len(body):
                item_tag, item, offset = record(body, offset)
                values.append(value(item_tag, item, depth + 1))
            return values
        if tag == 0xB0:  # dictionary
            offset = 0
            values = {}
            while offset < len(body):
                entry_tag, entry, offset = record(body, offset)
                if entry_tag != 0x30:
                    raise ValueError("Повреждён словарь DER")
                key_tag, key_body, next_at = record(entry, 0)
                if key_tag != 0x0C:
                    raise ValueError("Повреждён ключ DER")
                key = string(key_body)
                if not key or key in values:
                    raise ValueError("Повторяющийся или пустой ключ DER")
                item_tag, item, next_at = record(entry, next_at)
                if next_at != len(entry):
                    raise ValueError("Повреждена запись словаря DER")
                values[key] = value(item_tag, item, depth + 1)
            return values
        raise ValueError("Неподдерживаемый тип права DER")

    root = only(data, 0x70)
    tag, version, offset = record(root, 0)
    if tag != 0x02 or version != b"\x01":
        raise ValueError("Неизвестная версия прав DER")
    tag, body, end = record(root, offset)
    if tag != 0xB0 or end != len(root):
        raise ValueError("Повреждены права DER")
    return value(tag, body, 0)


def signed_groups(binary: bytes) -> list[str]:
    """Read group claims only when the complete XML and DER plists agree."""
    xml, der = _entitlement_blobs(binary)
    class UniqueKeys(dict):
        def __setitem__(self, key, value):
            if key in self:
                raise ValueError("Повторяющийся ключ XML")
            super().__setitem__(key, value)

    try:
        # codesign emits XML plist data. Binary plists are not accepted in the
        # XML signature slot and cannot silently replace the expected format.
        if not xml.startswith(b"<?xml"):
            raise ValueError("Ожидались права XML")
        rights = plistlib.loads(xml, fmt=plistlib.FMT_XML, dict_type=UniqueKeys)
        der_rights = _der_entitlements(der)
        if not isinstance(rights, dict) or plistlib.dumps(rights) != plistlib.dumps(der_rights):
            raise ValueError("Права XML и DER не совпадают")
    except (ValueError, TypeError, OverflowError, plistlib.InvalidFileException, ExpatError, RecursionError) as error:
        raise ValueError(f"Некорректные права XML/DER: {error}") from error
    groups = rights.get(APP_GROUP_KEY, [])
    if not isinstance(groups, list) or not all(isinstance(group, str) and group for group in groups):
        raise ValueError("Некорректные App Group в подписи")
    return groups


def verify_journal_group(binary: bytes) -> None:
    if signed_groups(binary) != [JOURNAL_GROUP]:
        raise ValueError("Отсутствует единственная общая группа Journal")


if __name__ == "__main__":
    bundle = Path(sys.argv[1])
    info = plistlib.loads((bundle / "Info.plist").read_bytes())
    executable = bundle / info["CFBundleExecutable"]
    try:
        verify_journal_group(executable.read_bytes())
    except (OSError, ValueError) as error:
        raise SystemExit(f"{executable}: {error}") from error
    print("XML + DER App Group verified", executable)
