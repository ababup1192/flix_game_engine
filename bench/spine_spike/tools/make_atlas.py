# 見本の人形の部品の絵（assets/doll.png）を作る。外の素材を使わず、形はここで決める。
# 流し方: bin/py3 bench/spine_spike/tools/make_atlas.py（engine の根で）
# WhyNot PIL: 素の python3 だけで流せるように、PNG は zlib で自分で書く。
import math
import os
import struct
import zlib

W, H = 128, 128
px = [[(0, 0, 0, 0) for _ in range(W)] for _ in range(H)]


def put(x, y, rgb, a):
    if a <= 0:
        return
    r0, g0, b0, a0 = px[y][x]
    a1 = a + a0 * (1 - a)
    if a1 <= 0:
        return
    mix = lambda c, c0: (c * a + c0 * a0 * (1 - a)) / a1
    px[y][x] = (mix(rgb[0], r0), mix(rgb[1], g0), mix(rgb[2], b0), a1)


def lerp(c0, c1, t):
    return tuple(c0[i] + (c1[i] - c0[i]) * t for i in range(3))


def shape(rect, sdf, top, bottom, outline, extra=None):
    """sdf(lx, ly) は部品の左上を原点にした距離（内側が負）。上が明るく下が暗い面に 1px の縁。"""
    x0, y0, w, h = rect
    for y in range(h):
        for x in range(w):
            lx, ly = x + 0.5, y + 0.5
            d = sdf(lx, ly)
            cov = max(0.0, min(1.0, 0.5 - d))
            if cov <= 0:
                continue
            c = lerp(top, bottom, ly / h)
            if extra:
                c = extra(lx, ly, c)
            edge = max(0.0, min(1.0, d + 1.6))
            c = lerp(c, outline, edge)
            put(x0 + x, y0 + y, c, cov)


def capsule(w, h, r=None):
    r = r if r is not None else h / 2 - 0.5
    ax, bx, cy = r + 0.5, w - r - 0.5, h / 2

    def f(x, y):
        qx = min(max(x, ax), bx)
        return math.hypot(x - qx, y - cy) - r

    return f


def rbox(w, h, r):
    def f(x, y):
        qx = abs(x - w / 2) - (w / 2 - r)
        qy = abs(y - h / 2) - (h / 2 - r)
        return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - r

    return f


SHIRT_T, SHIRT_B = (92, 180, 170), (40, 104, 112)
SKIN_T, SKIN_B = (250, 214, 180), (206, 150, 120)
PANTS_T, PANTS_B = (86, 92, 150), (46, 48, 92)
OUTLINE = (34, 26, 40)
HAIR = (70, 44, 36)

REGIONS = {
    "torso": (2, 2, 36, 60),
    "head": (40, 2, 40, 40),
    "head_blink": (82, 2, 40, 40),
    "upper_arm": (40, 44, 34, 14),
    "lower_arm": (76, 44, 34, 12),
    "thigh": (2, 64, 48, 16),
    "shin": (52, 64, 48, 16),
}


def torso_detail(x, y, c):
    if 40 < y < 44:
        return (150, 110, 60)
    if abs(x - 18) < 1.2 and y < 38:
        return lerp(c, (20, 70, 80), 0.6)
    return c


shape(REGIONS["torso"], rbox(36, 60, 9), SHIRT_T, SHIRT_B, OUTLINE, torso_detail)


def head(blink):
    def detail(x, y, c):
        if math.hypot(x - 20, y - 16) < 19 and y < 15 - 3 * math.cos((x - 20) / 8):
            return HAIR
        for ex in (14, 27):
            if blink:
                if abs(y - 22) < 0.8 and abs(x - ex) < 3:
                    return OUTLINE
            elif math.hypot(x - ex, y - 22) < 2.4:
                return OUTLINE
        if abs(y - 30) < 0.8 and abs(x - 21) < 3.5:
            return (150, 70, 70)
        if math.hypot(x - 9, y - 28) < 3 or math.hypot(x - 32, y - 28) < 3:
            return lerp(c, (240, 130, 130), 0.45)
        return c

    return detail


shape(REGIONS["head"], lambda x, y: math.hypot(x - 20, y - 20) - 19, SKIN_T, SKIN_B, OUTLINE, head(False))
shape(REGIONS["head_blink"], lambda x, y: math.hypot(x - 20, y - 20) - 19, SKIN_T, SKIN_B, OUTLINE, head(True))
shape(REGIONS["upper_arm"], capsule(34, 14), SHIRT_T, SHIRT_B, OUTLINE)


def lower_arm_sdf(x, y):
    return min(capsule(28, 10)(x, y - 1), math.hypot(x - 28, y - 6) - 5.5)


shape(REGIONS["lower_arm"], lower_arm_sdf, SKIN_T, SKIN_B, OUTLINE)
shape(REGIONS["thigh"], capsule(48, 16), PANTS_T, PANTS_B, OUTLINE)


def shin_sdf(x, y):
    leg = capsule(42, 13)(x, y - 3)
    shoe = rbox(12, 16, 4)(x - 36, y)
    return min(leg, shoe)


def shin_detail(x, y, c):
    return lerp((80, 56, 44), (40, 26, 22), y / 16) if x > 37 else c


shape(REGIONS["shin"], shin_sdf, PANTS_T, PANTS_B, OUTLINE, shin_detail)


def write_png(path):
    raw = b"".join(
        b"\x00" + b"".join(struct.pack("4B", *(int(round(v)) for v in p[:3]), int(round(p[3] * 255))) for p in row)
        for row in px
    )

    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 6, 0, 0, 0)))
        f.write(chunk(b"IDAT", zlib.compress(raw, 9)))
        f.write(chunk(b"IEND", b""))


def write_atlas(path):
    lines = ["doll.png", "size: %d, %d" % (W, H), "filter: Linear, Linear", "pma: false"]
    for name, (x, y, w, h) in REGIONS.items():
        lines += [name, "bounds: %d, %d, %d, %d" % (x, y, w, h)]
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")


here = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")
write_png(os.path.join(here, "doll.png"))
write_atlas(os.path.join(here, "doll.atlas"))
print("wrote assets/doll.png assets/doll.atlas")
