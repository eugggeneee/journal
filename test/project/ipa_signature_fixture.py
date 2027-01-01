"""Small structured envelopes for installer metadata tests; not signed executables."""
import struct

def signed_binary(*, flags=2, platform=2, claims=False, cms=b'', no_directory=False):
    entries = [] if no_directory else [(0, 0xfade0c02, struct.pack('>II',0x20400,flags)+bytes(28))]
    if claims:
        entries.append((5, 0xfade7171, b'claims'))
    entries.append((0x10000, 0xfade0b01, cms))
    slots, blobs = b'', b''
    for kind, magic, body in entries:
        slots += struct.pack('>II',kind,12+8*len(entries)+len(blobs))
        blobs += struct.pack('>II',magic,8+len(body))+body
    size=12+len(slots)+len(blobs)
    sig=struct.pack('>III',0xfade0cc0,size,len(entries))+slots+blobs
    head=struct.pack('<8I',0xfeedfacf,0x0100000c,0,2,2,40,0,0)
    return head+struct.pack('<6I',0x32,24,platform,0,0,0)+struct.pack('<4I',0x1d,16,72,size)+sig
