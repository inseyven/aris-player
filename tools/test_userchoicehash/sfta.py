# Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
# faithful Python port of PS-SFTA's Get-Hash (reference for the C++ version)
import hashlib, struct, base64, sys
def get_long(b, i=0): return struct.unpack_from('<i', b, i)[0]
def shr(v, n):
    return ((v >> n) ^ 0xFFFF0000) if (v & 0x80000000) else (v >> n)
def i32(v):
    v &= 0xFFFFFFFF
    return v - (1 << 32) if v & 0x80000000 else v
def get_hash(base):
    data = base.encode('utf-16-le') + b'\0\0'
    md5 = hashlib.md5(data).digest()
    lb = len(base) * 2 + 2
    length = (1 if (lb & 4) <= 1 else 0) + shr(lb, 2) - 1
    if length <= 1: return ''
    out = bytearray(16)
    # pass 1
    cache = 0; o1 = 0; p = 0
    md51 = (get_long(md5) | 1) + 0x69FB0000
    md52 = (get_long(md5, 4) | 1) + 0x13DB0000
    counter = shr(length - 2, 1) + 1
    while counter:
        r0 = i32(get_long(data, p) + o1)
        r1 = i32(get_long(data, p + 4))
        p += 8
        r2 = i32(r0 * md51 - 0x10FA9605 * shr(r0, 16))
        r2b = i32(0x79F8A395 * r2 + 0x689B6B9F * shr(r2, 16))
        r3 = i32(0xEA970001 * r2b - 0x3C101569 * shr(r2b, 16))
        r4 = i32(r3 + r1)
        r5 = i32(cache + r3)
        r6 = i32(r4 * md52 - 0x3CE8EC25 * shr(r4, 16))
        r6b = i32(0x59C3AF2D * r6 - 0x2232E0F1 * shr(r6, 16))
        o1 = i32(0x1EC90001 * r6b + 0x35BD1EC9 * shr(r6b, 16))
        o2 = i32(r5 + o1)
        cache = o2
        counter -= 1
    struct.pack_into('<ii', out, 0, o1, o2)
    # pass 2
    cache = 0; o1 = 0; p = 0
    md51 = get_long(md5) | 1
    md52 = get_long(md5, 4) | 1
    counter = shr(length - 2, 1) + 1
    while counter:
        r0 = i32(get_long(data, p) + o1)
        p += 8
        r1 = i32(r0 * md51)
        r1b = i32(0xB1110000 * r1 - 0x30674EEF * shr(r1, 16))
        r2 = i32(0x5B9F0000 * r1b - 0x78F7A461 * shr(r1b, 16))
        r2b = i32(0x12CEB96D * shr(r2, 16) - 0x46930000 * r2)
        r3 = i32(0x1D830000 * r2b + 0x257E1D83 * shr(r2b, 16))
        r4 = i32(md52 * (r3 + get_long(data, p - 4)))
        r4b = i32(0x16F50000 * r4 - 0x5D8BE90B * shr(r4, 16))
        r5 = i32(0x96FF0000 * r4b - 0x2C7C6901 * shr(r4b, 16))
        r5b = i32(0x2B890000 * r5 + 0x7C932B89 * shr(r5, 16))
        o1 = i32(0x9F690000 * r5b - 0x405B6097 * shr(r5b, 16))
        o2 = i32(o1 + cache + r3)
        cache = o2
        counter -= 1
    struct.pack_into('<ii', out, 8, o1, o2)
    h1 = get_long(out, 8) ^ get_long(out, 0)
    h2 = get_long(out, 12) ^ get_long(out, 4)
    return base64.b64encode(struct.pack('<ii', h1, h2)).decode()
for line in sys.stdin:
    print(get_hash(line.rstrip('\n')))
