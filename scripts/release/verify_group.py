"""Check the signed entitlements AltStore will read from each arm64 iOS binary."""

import plistlib
import struct
import sys
from pathlib import Path


def signed_groups(binary: bytes) -> list[str]:
    # The release is built for physical iOS devices, a single 64-bit ARM slice.
    magic, cpu = struct.unpack_from("<II", binary)
    if (magic, cpu) != (0xFEEDFACF, 0x0100000C):
        raise ValueError("Ожидался исполняемый файл Mach-O arm64")
    offset = 32
    for _ in range(struct.unpack_from("<I", binary, 16)[0]):
        command, size = struct.unpack_from("<II", binary, offset)
        if command == 0x1D:  # LC_CODE_SIGNATURE
            start, length = struct.unpack_from("<II", binary, offset + 8)
            signature = binary[start:start + length]
            break
        offset += size
    else:
        raise ValueError("Нет подписи")

    magic, length, count = struct.unpack_from(">III", signature)
    if magic != 0xFADE0CC0 or length > len(signature):
        raise ValueError("Повреждена подпись")
    slots = dict(struct.iter_unpack(">II", signature[12:12 + 8 * count]))
    if 5 not in slots or 7 not in slots:
        raise ValueError("В подписи нужны права в форматах XML и DER")
    start = slots[5]
    magic, size = struct.unpack_from(">II", signature, start)
    if magic != 0xFADE7171 or start + size > length:
        raise ValueError("Повреждены права в формате XML")
    rights = plistlib.loads(signature[start + 8:start + size])
    return rights.get("com.apple.security.application-groups", [])


if __name__ == "__main__":
    bundle = Path(sys.argv[1])
    info = plistlib.loads((bundle / "Info.plist").read_bytes())
    executable = bundle / info["CFBundleExecutable"]
    if signed_groups(executable.read_bytes()) != ["group.eugggeneee.journal"]:
        raise SystemExit(f"Отсутствует общая группа Journal в {executable}")
    print("App Group verified", executable)
