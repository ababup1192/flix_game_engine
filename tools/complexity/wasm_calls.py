"""Count entries in a local TeaVM diagnostic copy. No code or index shifts in existing functions."""
from pathlib import Path
import re
import sys
from io import BytesIO


def u(stream):
    v = 0
    for shift in range(0,35,7):
        b = stream.read(1)[0]
        v |= (b & 127) << shift
        if b < 128:
            return v
    raise ValueError("LEB128")


def enc(n):
    return bytes([n]) if n < 128 else bytes([128 | (n & 127)]) + enc(n >> 7)


def blob(s):
    return enc(len(s)) + s


def instrument(src, pattern):
    names = BytesIO((src/'classes.names').read_bytes())
    if u(names)!=1:
        raise ValueError("classes.names")
    u(names)
    selected = {}
    for _ in range(u(names)):
        i = u(names)
        name = names.read(u(names)).decode().split('$flix_game_engine.')[-1]
        if re.search(pattern, name):
            selected[i] = name
    if not selected:
        raise ValueError("no functions")
    stream = BytesIO((src/'classes.wasm').read_bytes())
    out = bytearray(stream.read(8))
    imports = globals_in = 0
    patched = 0
    while b := stream.read(1):
        data = BytesIO(stream.read(u(stream)))
        if b==b'\x02':
            for _ in range(u(data)):
                data.read(u(data))
                data.read(u(data))
                kind = u(data)
                if kind == 0:
                    imports += 1
                    u(data)
                elif kind == 3:
                    globals_in += 1
                    if data.read(1)[0] in (99,100):
                        u(data)
                    u(data)
                elif kind == 2:
                    flags = u(data)
                    u(data)
                    if flags & 1:
                        u(data)
                else:
                    raise ValueError(f"unsupported import {kind}")
            data.seek(0)
        if b==b'\x06':
            base = u(data)
            ids = {i:globals_in+base+j for j,i in enumerate(selected)}
            payload = enc(base+len(ids))+data.read()+b'\x7f\x01\x41\x00\x0b'*len(ids)
        elif b==b'\x07':
            payload = enc(u(data)+len(ids))+data.read()+b''.join(
                blob(('probe:'+name).encode())+b'\x03'+enc(ids[i]) for i,name in selected.items())
        elif b==b'\x0a':
            size = u(data)
            payload = bytearray(enc(size))
            for i in range(imports,imports+size):
                body = data.read(u(data))
                if i in ids:
                    loc = BytesIO(body)
                    for _ in range(u(loc)):
                        u(loc)
                        if loc.read(1)[0] in (99,100):
                            u(loc)
                    at = loc.tell()
                    g = enc(ids[i])
                    body = body[:at]+b'\x23'+g+b'\x41\x01\x6a\x24'+g+body[at:]
                    patched += 1
                payload.extend(blob(body))
        else:
            payload = data.read()
        out.extend(b+blob(payload))
    if patched!=len(selected):
        raise ValueError("unmatched index")
    return out


if __name__=='__main__':
    src, dest, pattern = sys.argv[1:]
    result = instrument(Path(src),pattern)
    with Path(dest).open('xb') as f:
        f.write(result)
