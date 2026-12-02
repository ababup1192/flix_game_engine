# 立ち絵 1 枚（art_src/full.png）と、codex が編集で作った差分（目を閉じた・口を開けた・頭と髪を消した体）から、
# 動かすためのレイヤーを切り出し、assets/heroine/ に PNG・heroine.atlas・heroine.json（Spine 4.x の形）を書く。
# 流し方: bench/spine_spike で ../../bin/py3 tools/make_heroine.py
# WhyNot PIL / numpy: 素の python3 と ffmpeg だけで流せるように、画素は ffmpeg の rawvideo で受け渡す。
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "art_src")
OUT = os.path.join(HERE, "..", "assets", "heroine")
W, H = 1024, 1536

# 立ち絵の上で測った境目（キャンバスの画素・y は下向き）
NECK = (512, 760)          # 頭が回る中心（あごの下）
LOCK_TOP = 660             # これより下の髪は、揺れる房として頭から分ける
LOCK_BLEND = 50            # 房の上端を頭と重ねてぼかす幅（房が回っても継ぎ目に隙間を出さない）
SEAM_Y = 745               # これより上は全部頭。下は髪だけを頭の側へ
LOCK_L_PIVOT = (330, 640)
LOCK_R_PIVOT = (700, 640)
LOCK_L_X = (150, 410)      # 揺れる房を探す横の範囲（この外の髪の色は服の影として体に残す）
LOCK_R_X = (615, 875)
LOCK_BOTTOM = 1230
SHOULDER = (250, 830)      # 手を振る腕の肩（二の腕が回る中心）
ELBOW = (100, 1150)        # ひじ（前腕と手が回る中心）
ARM_SPLIT = ((100, 1150), (205, 890))   # この線の左が前腕と手・右が二の腕
ARM_BLEND = 24
EYES_BOX = (340, 455, 690, 590)   # x0, y0, x1, y1
MOUTH_BOX = (470, 620, 585, 695)


def load(name):
    path = os.path.join(SRC, name)
    if not os.path.exists(path):
        return None
    raw = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", path, "-vf", "scale=%d:%d" % (W, H),
                          "-f", "rawvideo", "-pix_fmt", "rgba", "-"], check=True, capture_output=True).stdout
    return bytearray(raw)


def save(name, buf, w, h):
    os.makedirs(OUT, exist_ok=True)
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "%dx%d" % (w, h),
                    "-i", "-", os.path.join(OUT, name)], input=bytes(buf), check=True)


def is_hair(r, g, b):
    """栗色の髪の色か。リボンの赤（g が b より小さい）と肌（g / r が大きい）と服の紺（b が r より大きい）を外す。"""
    mx, mn = max(r, g, b), min(r, g, b)
    if mx < 30 or b > r:
        return False
    sat = (mx - mn) / mx
    return sat > 0.25 and g > b + 4 and r > g + 15 and g / r < 0.66


def grow(mask, steps):
    """髪の縁の暗い線も拾うため、印を上下左右へ steps 画素ずつ広げる。"""
    for _ in range(steps):
        nxt = bytearray(mask)
        for y in range(1, H - 1):
            row = y * W
            for x in range(1, W - 1):
                p = row + x
                if not mask[p] and (mask[p - 1] or mask[p + 1] or mask[p - W] or mask[p + W]):
                    nxt[p] = 1
        mask = nxt
    return mask


def offset_of(base, other, box, search=12):
    """box の外側の帯で base と other を比べ、other をどれだけずらせば base に重なるかを返す（粗く探してから細かく）。"""
    def score(dx, dy, step):
        x0, y0, x1, y1 = box
        pad = 40
        d, n = 0, 0
        for y in range(max(0, y0 - pad), min(H, y1 + pad), step):
            for x in range(max(0, x0 - pad), min(W, x1 + pad), step):
                if x0 <= x < x1 and y0 <= y < y1:
                    continue
                ox, oy = x - dx, y - dy
                n += 1
                if not (0 <= ox < W and 0 <= oy < H):
                    d += 255
                    continue
                i, j = (y * W + x) * 4, (oy * W + ox) * 4
                d += abs(base[i] - other[j]) + abs(base[i + 1] - other[j + 1]) + abs(base[i + 2] - other[j + 2])
        return d / max(1, n)

    coarse = min(((score(dx, dy, 8), (dx, dy)) for dy in range(-search, search + 1, 2) for dx in range(-search, search + 1, 2)))
    cx, cy = coarse[1]
    fine = min(((score(dx, dy, 3), (dx, dy)) for dy in range(cy - 2, cy + 3) for dx in range(cx - 2, cx + 3)))
    return fine[1], fine[0]


def shifted(img, dx, dy):
    out = bytearray(W * H * 4)
    for y in range(H):
        sy = y - dy
        if not 0 <= sy < H:
            continue
        x0, x1 = max(0, dx), min(W, W + dx)
        out[(y * W + x0) * 4:(y * W + x1) * 4] = img[(sy * W + x0 - dx) * 4:(sy * W + x1 - dx) * 4]
    return out


def crop_layer(name, img, keep):
    """keep(x, y) が真の画素だけを残し、透明でない所の外接矩形で切る。返り値は (左上, 幅, 高さ)。"""
    xs, ys = [W, 0], [H, 0]
    buf = bytearray(W * H * 4)
    for y in range(H):
        for x in range(W):
            i = (y * W + x) * 4
            a = keep(x, y)
            if a <= 0 or img[i + 3] == 0:
                continue
            buf[i:i + 3] = img[i:i + 3]
            buf[i + 3] = int(img[i + 3] * a)
            xs = [min(xs[0], x), max(xs[1], x)]
            ys = [min(ys[0], y), max(ys[1], y)]
    x0, y0, x1, y1 = xs[0], ys[0], xs[1] + 1, ys[1] + 1
    w, h = x1 - x0, y1 - y0
    out = bytearray()
    for y in range(y0, y1):
        out += buf[(y * W + x0) * 4:(y * W + x1) * 4]
    save(name + ".png", out, w, h)
    print("  %-12s %4dx%-4d at (%d,%d)" % (name, w, h, x0, y0))
    return (x0, y0, w, h)


def feather(box, edge=14):
    x0, y0, x1, y1 = box

    def f(x, y):
        if not (x0 <= x < x1 and y0 <= y < y1):
            return 0.0
        d = min(x - x0, x1 - 1 - x, y - y0, y1 - 1 - y)
        return min(1.0, d / edge)

    return f


def arm_side(x, y):
    """ARM_SPLIT の線からの符号つきの距離（負が前腕の側）。"""
    (ax, ay), (bx, by) = ARM_SPLIT
    lx, ly = bx - ax, by - ay
    n = (lx * lx + ly * ly) ** 0.5
    return ((y - ay) * lx - (x - ax) * ly) / n


def add_wave_layers(layers, body_src):
    """手を振る版: 腕を消した体・二の腕・前腕と手。前腕と二の腕は継ぎ目を ARM_BLEND 画素重ねてぼかす。"""
    arm_src, body_wave_src = load("arm_wave.png"), load("body_no_left_arm.png")
    if arm_src is None or body_wave_src is None or body_src is None:
        print("手を振る腕の元（arm_wave.png・body_no_left_arm.png）が無いので、手を振る版は作らない")
        return
    (dx, dy), err = offset_of(body_src, body_wave_src, (300, 1250, 824, 1450))
    print("body_no_left_arm のずれ (%d,%d) 差 %.1f" % (dx, dy, err))
    layers["body_wave"] = crop_layer("body_wave", shifted(body_wave_src, dx, dy), lambda x, y: 1.0)

    def fore(x, y):
        return max(0.0, min(1.0, 0.5 - arm_side(x, y) / ARM_BLEND))

    def upper(x, y):
        return max(0.0, min(1.0, 0.5 + arm_side(x, y) / ARM_BLEND + 0.5))

    layers["arm_upper"] = crop_layer("arm_upper", arm_src, upper)
    layers["arm_fore"] = crop_layer("arm_fore", arm_src, fore)


def main():
    full = load("full.png")
    if full is None:
        sys.exit("art_src/full.png が無い")
    body_src = load("body_only.png")
    eyes_src = load("full_eyes_closed.png")
    mouth_src = load("full_mouth_open.png")

    body = full
    if body_src is not None:
        (dx, dy), err = offset_of(full, body_src, (200, 1250, 824, 1450))
        print("body_only のずれ (%d,%d) 差 %.1f" % (dx, dy, err))
        body = shifted(body_src, dx, dy)
    else:
        print("body_only.png が無いので full.png を体に使う（頭を傾けると下の頭が少し見える）")

    # 体の上に乗っている物（髪）: 体だけの版があれば元の絵との差、無ければ髪の色で拾う。
    over = bytearray(W * H)
    changed = bytearray(W * H)
    for p in range(W * H):
        i = p * 4
        if full[i + 3] == 0:
            continue
        if body_src is not None:
            d = abs(full[i] - body[i]) + abs(full[i + 1] - body[i + 1]) + abs(full[i + 2] - body[i + 2]) + abs(full[i + 3] - body[i + 3])
            changed[p] = 1 if d > 70 else 0
            over[p] = 1 if d > 70 and is_hair(full[i], full[i + 1], full[i + 2]) else 0
        else:
            over[p] = 1 if is_hair(full[i], full[i + 1], full[i + 2]) else 0
    # 差だけでは描き直された服の線も拾うので、髪の色で絞ってから縁の暗い線まで広げる。
    hair = grow(over, 3)
    # 首の高さまでは服が無いので、差のある所を全部髪とみなす（毛先の明るい所が色で抜けて、房と頭にまだらに割れるのを防ぐ）。
    changed = grow(changed, 2)
    for p in range(W * (SEAM_Y + 70)):
        x, y = p % W, p // W
        if changed[p] and (y < SEAM_Y + 15 or x < 300 or x >= 724):
            hair[p] = 1

    head_src = load("head_only.png")
    head_img = full
    if head_src is not None:
        (dx, dy), err = offset_of(full, head_src, (380, 430, 650, 720))
        print("head_only のずれ (%d,%d) 差 %.1f" % (dx, dy, err))
        head_img = shifted(head_src, dx, dy)
        # 切り抜きの透明でない所がそのまま髪と顔。色で拾った印は使わない。
        hair = bytearray(1 if head_img[p * 4 + 3] > 0 else 0 for p in range(W * H))

    def in_lock_x(x):
        return LOCK_L_X[0] <= x < LOCK_L_X[1] or LOCK_R_X[0] <= x < LOCK_R_X[1]

    def lock_weight(x, y):
        """房に入る重み。上端の LOCK_BLEND 画素は 0 から 1 へ上がり、その間は頭にも残す。"""
        if not (LOCK_TOP - LOCK_BLEND <= y < LOCK_BOTTOM and in_lock_x(x) and hair[y * W + x]):
            return 0.0
        return min(1.0, (y - (LOCK_TOP - LOCK_BLEND)) / LOCK_BLEND)

    def is_lock(x, y):
        return y >= LOCK_TOP and lock_weight(x, y) > 0

    layers = {}
    layers["body"] = crop_layer("body", body, lambda x, y: 1.0)
    if head_src is not None:
        layers["head"] = crop_layer("head", head_img, lambda x, y: 0.0 if is_lock(x, y) else 1.0)
    else:
        layers["head"] = crop_layer("head", full, lambda x, y: 0.0 if is_lock(x, y) else (1.0 if y < SEAM_Y or hair[y * W + x] else 0.0))
    layers["lock_l"] = crop_layer("lock_l", head_img, lambda x, y: lock_weight(x, y) if x < 512 else 0.0)
    layers["lock_r"] = crop_layer("lock_r", head_img, lambda x, y: lock_weight(x, y) if x >= 512 else 0.0)
    add_wave_layers(layers, body_src)
    for name, src, box in (("eyes_closed", eyes_src, EYES_BOX), ("mouth_open", mouth_src, MOUTH_BOX)):
        if src is None:
            print("%s の元が無い" % name)
            continue
        (dx, dy), err = offset_of(full, src, box)
        print("%s のずれ (%d,%d) 差 %.1f" % (name, dx, dy, err))
        layers[name] = crop_layer(name, shifted(src, dx, dy), feather(box))

    write_atlas(layers)
    write_skeleton(layers)


def write_atlas(layers):
    lines = []
    for name, (_, _, w, h) in layers.items():
        lines += ["%s.png" % name, "size: %d, %d" % (w, h), "filter: Linear, Linear", name, "bounds: 0, 0, %d, %d" % (w, h), ""]
    with open(os.path.join(OUT, "heroine.atlas"), "w") as f:
        f.write("\n".join(lines))


def spine(p):
    return (p[0] - W / 2, H - p[1])


def write_skeleton(layers):
    bones_world = {"root": (0, 0), "body": (0, 0), "neck": spine(NECK), "head": spine(NECK),
                   "lock_l": spine(LOCK_L_PIVOT), "lock_r": spine(LOCK_R_PIVOT),
                   "arm_upper": spine(SHOULDER), "arm_fore": spine(ELBOW)}
    parents = {"body": "root", "neck": "body", "head": "neck", "lock_l": "head", "lock_r": "head",
               "arm_upper": "body", "arm_fore": "arm_upper"}
    bones = [{"name": "root"}]
    for name in ["body", "neck", "head", "lock_l", "lock_r", "arm_upper", "arm_fore"]:
        px, py = bones_world[parents[name]]
        x, y = bones_world[name]
        bones.append({"name": name, "parent": parents[name], "x": round(x - px, 2), "y": round(y - py, 2)})
    slot_bone = {"body": "body", "head": "head", "lock_l": "lock_l", "lock_r": "lock_r", "eyes_closed": "head", "mouth_open": "head",
                 "arm_upper": "arm_upper", "arm_fore": "arm_fore"}
    order = ["body", "arm_upper", "head", "eyes_closed", "mouth_open", "lock_l", "lock_r", "arm_fore"]
    slots, skin = [], {}
    for name in order:
        if name not in layers:
            continue
        shown = name if name in ("body", "head", "lock_l", "lock_r") else None
        slot = {"name": name, "bone": slot_bone[name]}
        if shown:
            slot["attachment"] = shown
        slots.append(slot)
        x0, y0, w, h = layers[name]
        cx, cy = spine((x0 + w / 2, y0 + h / 2))
        bx, by = bones_world[slot_bone[name]]
        skin[name] = {name: {"x": round(cx - bx, 2), "y": round(cy - by, 2), "width": w, "height": h}}
    if "body_wave" in layers:
        x0, y0, w, h = layers["body_wave"]
        cx, cy = spine((x0 + w / 2, y0 + h / 2))
        skin["body"]["body_wave"] = {"x": round(cx, 2), "y": round(cy, 2), "width": w, "height": h}

    doc = {
        "skeleton": {"spine": "4.2.0", "x": -W / 2, "y": 0, "width": W, "height": H, "fps": 30},
        "bones": bones,
        "slots": slots,
        "skins": [{"name": "default", "attachments": skin}],
        "animations": dict([("idle", idle_animation(layers))] + ([("wave", wave_animation(layers))] if "arm_fore" in layers else [])),
    }
    with open(os.path.join(OUT, "heroine.json"), "w") as f:
        json.dump(doc, f, ensure_ascii=False, indent=1)
    print("書きました: assets/heroine/heroine.json・heroine.atlas")


def eased(points, key="value"):
    """(時刻, 値) の列を、どの間もゆっくり出てゆっくり止まるベジェでつないだキーにする。"""
    keys = []
    for i, (t, v) in enumerate(points):
        k = {"time": t, key: v}
        if i + 1 < len(points):
            t1, v1 = points[i + 1]
            dt = t1 - t
            k["curve"] = [round(t + dt * 0.4, 4), v, round(t1 - dt * 0.4, 4), v1]
        keys.append(k)
    return keys


def eased2(points):
    keys = []
    for i, (t, x, y) in enumerate(points):
        k = {"time": t, "x": x, "y": y}
        if i + 1 < len(points):
            t1, x1, y1 = points[i + 1]
            dt = t1 - t
            a, b = round(t + dt * 0.4, 4), round(t1 - dt * 0.4, 4)
            k["curve"] = [a, x, b, x1, a, y, b, y1]
        keys.append(k)
    return keys


def wave_animation(layers):
    """顔の横で手を振る 3 秒。前腕を左右に 4 往復・二の腕と頭も少しついてくる。"""
    swings = [(0.0, 0)]
    t = 0.25
    for i in range(9):
        swings.append((round(t, 3), 13 if i % 2 == 0 else -9))
        t += 0.3
    swings.append((3.0, 0))
    anim = idle_animation(layers)
    anim["bones"]["arm_fore"] = {"rotate": eased(swings)}
    anim["bones"]["arm_upper"] = {"rotate": eased([(0, 0), (0.8, 2.0), (1.6, -1.0), (2.4, 2.0), (3.0, 0)])}
    anim["bones"]["head"]["rotate"] = eased([(0, 0), (0.9, -3.0), (2.2, -2.2), (3.0, 0)])
    anim["slots"]["body"] = {"attachment": [{"time": 0, "name": "body_wave"}]}
    anim["slots"]["arm_upper"] = {"attachment": [{"time": 0, "name": "arm_upper"}]}
    anim["slots"]["arm_fore"] = {"attachment": [{"time": 0, "name": "arm_fore"}]}
    if "eyes_closed" in layers:
        anim["slots"]["eyes_closed"] = {"attachment": [{"time": 0, "name": None}, {"time": 2.3, "name": "eyes_closed"}, {"time": 2.43, "name": None}]}
    if "mouth_open" in layers:
        anim["slots"]["mouth_open"] = {"attachment": [{"time": 0, "name": None}, {"time": 0.4, "name": "mouth_open"}, {"time": 1.3, "name": None}]}
    return anim


def idle_animation(layers):
    head = [(0, 0), (1.2, 2.2), (2.8, -1.6), (4.0, 0)]
    lag = 0.45
    lock_l = [(0, 0.6), (1.2 + lag, -2.4), (2.8 + lag, 1.8), (4.0, 0.6)]
    lock_r = [(0, 0.4), (1.2 + lag + 0.1, -2.0), (2.8 + lag + 0.1, 1.6), (4.0, 0.4)]
    anim = {
        "bones": {
            "body": {
                "scale": eased2([(0, 1, 1), (1.0, 1.002, 1.007), (2.0, 1, 1), (3.0, 1.002, 1.007), (4.0, 1, 1)]),
                "rotate": eased([(0, 0), (1.3, 0.35), (2.9, -0.3), (4.0, 0)]),
            },
            "head": {
                "rotate": eased(head),
                "translate": eased2([(0, 0, 0), (1.2, -2.0, 0.5), (2.8, 1.6, -0.5), (4.0, 0, 0)]),
            },
            "lock_l": {"rotate": eased(lock_l)},
            "lock_r": {"rotate": eased(lock_r)},
        },
        "slots": {},
    }
    if "eyes_closed" in layers:
        anim["slots"]["eyes_closed"] = {"attachment": [
            {"time": 0, "name": None}, {"time": 0.9, "name": "eyes_closed"}, {"time": 1.03, "name": None},
            {"time": 3.25, "name": "eyes_closed"}, {"time": 3.38, "name": None}]}
    if "mouth_open" in layers:
        flips = [{"time": 0, "name": None}]
        t, open_ = 1.7, True
        while t < 2.75:
            flips.append({"time": round(t, 2), "name": "mouth_open" if open_ else None})
            t += 0.13 if open_ else 0.1
            open_ = not open_
        flips.append({"time": 2.8, "name": None})
        anim["slots"]["mouth_open"] = {"attachment": flips}
    return anim


main()
