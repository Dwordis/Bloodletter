"""Reads the English text page 160 out of the game's own data and writes it as a loose text file
in which the message printed by "/logcombat on" is changed.
usage: text_page.py <RDB folder> <en.tdbl> <out file> [new text]"""
import hashlib, struct, sys, zlib
PAGE, MESSAGE = 160, 156046308

def page_instance(tdbl, page):
    b = open(tdbl, 'rb').read(); p = 4
    for _ in range(4):
        n = struct.unpack_from('<I', b, p)[0]; p += 4 + n + 1
    n = struct.unpack_from('<I', b, p)[0]; p += 4
    return dict(struct.unpack_from('<II', b, p + 8 * i) for i in range(n))[page]

def resource(rdb, kind, inst):
    with open(rdb + '/le.idx', 'rb') as f:
        n = struct.unpack('<4sI16sI', f.read(28))[3]; ids = f.read(8 * n)
        want = struct.pack('<II', kind, inst); i = ids.find(want)
        while i % 8: i = ids.find(want, i + 1)
        f.seek(28 + 8 * n + 44 * (i // 8)); u, off, size = struct.unpack('<III', f.read(12))
    with open('%s/%02d.rdbdata' % (rdb, u & 255), 'rb') as f:
        f.seek(off); b = f.read(size)
    return zlib.decompress(b[8:]) if b[:4] == b'IOz1' else b

def parse(b):
    assert b[:4] == b'TDC2'; page, flags, size, count = struct.unpack_from('<4I', b, 4); block = b[36:36 + size]
    assert hashlib.md5(block).digest() == b[20:36]
    return page, flags, [(i, w, block[o:o + l]) for i, w, o, l in (struct.unpack_from('<4I', b, 36 + size + 16 * k) for k in range(count))]

def build(page, flags, rows):
    block = b''; recs = b''
    for i, w, t in rows:
        recs += struct.pack('<4I', i, w, len(block), len(t)); block += t + b'\0'
    return b'TDC2' + struct.pack('<4I', page, flags, len(block), len(rows)) + hashlib.md5(block).digest() + block + recs

if __name__ == '__main__':
    raw = resource(sys.argv[1], 1030002, page_instance(sys.argv[2], PAGE))[12:]
    page, flags, rows = parse(raw); text = (sys.argv[4] if len(sys.argv) > 4 else '').encode('utf8')
    print('page', page, 'flags', flags, 'texts', len(rows), 'bytes', len(raw), 'rebuilt the same:', build(page, flags, rows) == raw[:len(build(page, flags, rows))])
    print('was:', [t for i, w, t in rows if i == MESSAGE])
    out = build(page, flags, [(i, w, text if i == MESSAGE else t) for i, w, t in rows]); assert len(parse(out)[2]) == len(rows)
    open(sys.argv[3], 'wb').write(out); print('wrote', len(out))
