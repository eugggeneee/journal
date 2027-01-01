"""Check the arm64 ad-hoc signature envelope inside the published installer.

Apple's codesign verifies the actual sealed code and resources before the ZIP
is built. These checks ensure the ZIP still contains the expected installation
form: arm64 device code, ad-hoc CodeDirectory, no signer or entitlement claims.
"""
import struct


def inspect(binary):
    def require(ok, message):
        if not ok:
            raise ValueError(message)

    require(len(binary) >= 32 and struct.unpack_from('<II', binary) ==
            (0xfeedfacf, 0x0100000c), 'Expected a thin arm64 executable')
    count, size = struct.unpack_from('<II', binary, 16)
    end = 32 + size
    require(0 < count <= 4096 and end <= len(binary), 'Invalid Mach-O commands')
    off = 32
    sig = None
    device = False
    for _ in range(count):
        require(off + 8 <= end, 'Truncated load command')
        cmd, length = struct.unpack_from('<II', binary, off)
        require(length >= 8 and length % 8 == 0 and off+length <= end, 'Invalid load command')
        if cmd == 0x32:  # LC_BUILD_VERSION
            require(length >= 24, 'Invalid platform version')
            platform = struct.unpack_from('<I', binary, off+8)[0]
            require(platform == 2, 'Expected iPhoneOS, not a simulator')
            device = True
        if cmd == 0x1d:  # LC_CODE_SIGNATURE
            require(length == 16 and sig is None, 'Invalid LC_CODE_SIGNATURE')
            sig = struct.unpack_from('<II', binary, off+8)
        off += length
    require(off == end and device and sig is not None, 'Missing iPhoneOS platform/signature')
    start, size = sig
    require(start >= end and size >= 12 and start+size <= len(binary), 'Invalid signature span')
    data = memoryview(binary)[start:start+size]
    magic, length, count = struct.unpack_from('>III', data)
    header = 12 + 8*count
    require(magic == 0xfade0cc0 and 1 <= count <= 128 and header <= length <= size, 'Invalid signature index')
    spans = []
    slots = set()
    for kind, at in struct.iter_unpack('>II', data[12:header]):
        require(kind not in slots and header <= at <= length-8, 'Invalid signature slot')
        slots.add(kind)
        magic, size = struct.unpack_from('>II', data, at)
        require(8 <= size <= length-at, 'Invalid signature blob')
        spans.append((at, at+size))
        if kind in (5, 7):
            raise ValueError('Ad-hoc installer unexpectedly requests entitlements')
        if kind == 0 or 0x1000 <= kind < 0x1005:
            require(magic == 0xfade0c02 and size >= 44 and
                    struct.unpack_from('>I', data, at+12)[0] & 2, 'Expected ad-hoc CodeDirectory')
        if kind == 0x10000:
            require(magic == 0xfade0b01 and size == 8, 'Unexpected CMS signature')
    spans.sort()
    require(0 in slots and all(x[1] <= y[0] for x,y in zip(spans,spans[1:])), 'Invalid signature layout')
