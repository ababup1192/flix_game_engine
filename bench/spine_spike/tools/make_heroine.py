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
LOCK_CHAIN = (0.4, 0.75)   # 房の中と毛先の骨を置く縦の位置（房の長さの割合）
LOCK_COLS, LOCK_ROWS = 4, 14
SHOULDER = (250, 830)      # 手を振る腕の肩（二の腕が回る中心）
ELBOW = (100, 1150)        # ひじ（前腕と手が回る中心）
ARM_SPLIT = ((100, 1150), (205, 890))   # この線の左が前腕と手・右が二の腕
UNDER_REACH = 70           # 二の腕が前腕の下へはみ出す幅（ひじの近く）
CUFF_Y = 850               # 袖口の白い所の下端（ここより上へは二の腕をはみ出させない）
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
            if a <= 0 or img[i + 3] < 8:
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
    """手を振る版: 腕を消した体・二の腕・前腕と手。前腕を上に重ね、二の腕は前腕の下へはみ出させる。"""
    arm_src, body_wave_src = load("arm_wave.png"), load("body_no_left_arm.png")
    if arm_src is None or body_wave_src is None or body_src is None:
        print("手を振る腕の元（arm_wave.png・body_no_left_arm.png）が無いので、手を振る版は作らない")
        return
    (dx, dy), err = offset_of(body_src, body_wave_src, (300, 1250, 824, 1450))
    print("body_no_left_arm のずれ (%d,%d) 差 %.1f" % (dx, dy, err))
    layers["body_wave"] = crop_layer("body_wave", shifted(body_wave_src, dx, dy), lambda x, y: 1.0)

    # 前腕を上に重ねる。二の腕はひじの近くだけ前腕の側へ不透明のまま広くはみ出させ、前腕が回っても下地が切れないようにする
    # （両方を薄くぼかして重ねると、回した時に両方が薄い所だけが残り、すき間に見える）。
    def fore(x, y):
        return max(0.0, min(1.0, 0.5 - arm_side(x, y) / 4.0))

    def reach_at(y):
        """はみ出す幅。ひじの近くで UNDER_REACH、上へ行くほど細くし、袖口の白い所（CUFF_Y）の手前で 0 にする。"""
        if y >= 950:
            return UNDER_REACH
        if y >= 880:
            return 50 + (UNDER_REACH - 50) * (y - 880) / 70
        if y >= CUFF_Y:
            return 50 * (y - CUFF_Y) / (880 - CUFF_Y)
        return 0

    def upper(x, y):
        return max(0.0, min(1.0, (arm_side(x, y) + reach_at(y)) / 12.0))

    for name in ("arm_raise1", "arm_raise2"):
        src = load(name + ".png")
        if src is not None:
            layers[name] = crop_layer(name, src, lambda x, y: 1.0)
    upper_part, fore_part = load("arm_upper_part.png"), load("arm_fore_part.png")
    if upper_part is not None and fore_part is not None:
        # 関節の重なりまで描き込んだパーツがあればそれを使う（1 枚を線で割ると、前腕を振った時に陰だった所が空く）。
        # WhyNot offset_of: 2 枚はそれぞれ相手の部分を持たないので、周りの帯を比べても位置は決まらない。arm_wave と同じ位置で描かせている。
        for name, part in (("arm_upper", upper_part), ("arm_fore", fore_part)):
            layers[name] = crop_layer(name, part, lambda x, y: 1.0)
        return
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
    chain = []
    for side in ("lock_l", "lock_r"):
        if side not in layers:
            continue
        x0, y0, w, h = layers[side]
        px = bones_world[side][0]
        for k, (suffix, at) in enumerate((("2", LOCK_CHAIN[0]), ("3", LOCK_CHAIN[1]))):
            name = side + suffix
            bones_world[name] = (px, spine((0, y0 + h * at))[1])
            parents[name] = side if k == 0 else side + "2"
            chain.append(name)
    bones = [{"name": "root"}]
    for name in ["body", "neck", "head", "lock_l", "lock_r", "arm_upper", "arm_fore"] + chain:
        px, py = bones_world[parents[name]]
        x, y = bones_world[name]
        bones.append({"name": name, "parent": parents[name], "x": round(x - px, 2), "y": round(y - py, 2)})
    slot_bone = {"body": "body", "head": "head", "lock_l": "lock_l", "lock_r": "lock_r", "eyes_closed": "head", "mouth_open": "head",
                 "arm_upper": "arm_upper", "arm_fore": "arm_fore", "arm_raise1": "body", "body_base": "body"}
    order = ["body_base", "body", "arm_upper", "head", "eyes_closed", "mouth_open", "lock_l", "lock_r", "arm_raise1", "arm_fore"]
    slots, skin = [], {}
    for name in order:
        if name == "body_base" and "body_wave" in layers:
            slots.append({"name": "body_base", "bone": "body"})
            continue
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
    for slot in [s for s in slots if s["name"] == "arm_raise1"]:
        slot["name"] = "arm_pose"
        skin["arm_pose"] = skin.pop("arm_raise1")
        if "arm_raise2" in layers:
            x0, y0, w, h = layers["arm_raise2"]
            cx, cy = spine((x0 + w / 2, y0 + h / 2))
            skin["arm_pose"]["arm_raise2"] = {"x": round(cx, 2), "y": round(cy, 2), "width": w, "height": h}
    if "body_wave" in layers:
        x0, y0, w, h = layers["body_wave"]
        cx, cy = spine((x0 + w / 2, y0 + h / 2))
        skin["body_base"] = {"body_wave": {"x": round(cx, 2), "y": round(cy, 2), "width": w, "height": h}}
    index = {b["name"]: i for i, b in enumerate(bones)}
    for side in ("lock_l", "lock_r"):
        if side in layers:
            skin[side] = {side: lock_mesh(layers[side], [(index[n], bones_world[n]) for n in (side, side + "2", side + "3")])}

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


def lock_mesh(box, chain):
    """房の絵を縦 LOCK_ROWS・横 LOCK_COLS の格子の mesh にし、頂点を骨 3 本（根元・中・毛先）へ縦の位置で重みづけする。
    骨を根元から少しずつ遅らせて回すと、1 枚の絵が根元から毛先へしなる。"""
    x0, y0, w, h = box
    cols, rows = LOCK_COLS, LOCK_ROWS
    uvs, vertices, triangles = [], [], []
    for j in range(rows):
        for i in range(cols):
            u, v = i / (cols - 1), j / (rows - 1)
            uvs += [round(u, 5), round(v, 5)]
            sx, sy = spine((x0 + u * w, y0 + v * h))
            weights = chain_weights(v)
            vertices.append(len(weights))
            for bone, weight in weights:
                index, (bx, by) = chain[bone]
                vertices += [index, round(sx - bx, 3), round(sy - by, 3), round(weight, 4)]
    for j in range(rows - 1):
        for i in range(cols - 1):
            a = j * cols + i
            triangles += [a, a + 1, a + cols, a + 1, a + cols + 1, a + cols]
    return {"type": "mesh", "uvs": uvs, "triangles": triangles, "vertices": vertices, "hull": 2 * (cols + rows) - 4, "width": w, "height": h}


def chain_weights(v):
    """縦の位置 v（根元 0・毛先 1）での骨 0・1・2 の重み。骨の効く中心は 0・LOCK_CHAIN[0]・LOCK_CHAIN[1] で、間はなめらかにつなぐ。"""
    centers = [0.0, LOCK_CHAIN[0], LOCK_CHAIN[1]]
    if v >= centers[2]:
        return [(2, 1.0)]
    k = 0 if v < centers[1] else 1
    t = (v - centers[k]) / (centers[k + 1] - centers[k])
    t = t * t * (3 - 2 * t)
    return [(k, 1.0 - t), (k + 1, t)]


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


def fade(points):
    """(時刻, 透明度) の列を、ゆっくり出てゆっくり止まる alpha のキーにする。"""
    return eased(points)


def wave_animation(layers):
    """腕を下ろした立ち姿から、上げた腕へクロスフェードで差し替え、顔の横でゆっくり手を振り、またクロスフェードで戻す 5 秒。
    腕を消した体（body_base）を下に敷き、腕のある体（body）を上で薄くしていくので、変わるのは腕の所だけになる。
    WhyNot 途中の姿勢の絵を差し込む: 別々に生成した絵は袖や手の形がそろわず、差し替えた瞬間の段差が大きい。"""
    fade_in, fade_out, span = 0.3, 3.7, 0.6
    fore = [(0.0, 26), (fade_in, 26), (fade_in + span, -5), (fade_in + span + 0.18, 1)]
    t, i = fade_in + span + 0.45, 0
    while t < fade_out - 0.2:
        fore.append((round(t, 3), 6 if i % 2 == 0 else -8))
        t += 0.55
        i += 1
    fore += [(fade_out, 0), (fade_out + span, 26), (5.0, 26)]
    upper = [(0.0, 8), (fade_in, 8), (fade_in + span, -1), (2.2, 1.0), (3.2, -0.8), (fade_out, 0), (fade_out + span, 8), (5.0, 8)]
    anim = idle_animation(layers)
    anim["bones"]["arm_fore"] = {"rotate": eased(fore)}
    anim["bones"]["arm_upper"] = {"rotate": eased(upper)}
    anim["bones"]["head"]["rotate"] = eased([(0, 0), (0.7, -1.0), (1.6, -3.0), (3.2, -2.0), (4.3, 0.5), (5.0, 0)])
    anim["slots"]["body_base"] = {"attachment": [{"time": 0, "name": "body_wave"}]}
    anim["slots"]["body"] = {"alpha": fade([(0, 1), (fade_in, 1), (fade_in + span, 0), (fade_out, 0), (fade_out + span, 1), (5.0, 1)])}
    # 二の腕は前腕と重なるので先に不透明にする（両方が半透明だと重なった所だけ濃く見える）。
    early = span * 0.35
    anim["slots"]["arm_upper"] = {"attachment": [{"time": 0, "name": "arm_upper"}],
                                  "alpha": fade([(0, 0), (fade_in, 0), (fade_in + early, 1), (fade_out + span - early, 1), (fade_out + span, 0), (5.0, 0)])}
    anim["slots"]["arm_fore"] = {"attachment": [{"time": 0, "name": "arm_fore"}],
                                 "alpha": fade([(0, 0), (fade_in, 0), (fade_in + span, 1), (fade_out, 1), (fade_out + span, 0), (5.0, 0)])}
    if "eyes_closed" in layers:
        anim["slots"]["eyes_closed"] = {"attachment": [{"time": 0, "name": None}, {"time": 3.3, "name": "eyes_closed"}, {"time": 3.43, "name": None}]}
    if "mouth_open" in layers:
        anim["slots"]["mouth_open"] = {"attachment": [{"time": 0, "name": None}, {"time": 1.0, "name": "mouth_open"}, {"time": 1.8, "name": None},
                                                      {"time": 2.3, "name": "mouth_open"}, {"time": 2.7, "name": None}]}
    return anim


def idle_animation(layers):
    head = [(0, 0), (1.2, 2.2), (2.8, -1.6), (4.0, 0)]
    lag = 0.45
    def sway(delay, scale, base):
        return [(0, base * scale), (1.2 + lag + delay, -2.4 * scale), (2.8 + lag + delay, 1.8 * scale), (4.0, base * scale)]
    lock_l, lock_r = sway(0, 1.0, 0.6), sway(0.1, 0.85, 0.4)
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
            # 中と毛先の骨は親より遅れて、さらに曲がる（角度は親からの足し）
            "lock_l2": {"rotate": eased(sway(0.2, 1.7, 0.6))},
            "lock_l3": {"rotate": eased(sway(0.4, 2.8, 0.6))},
            "lock_r2": {"rotate": eased(sway(0.3, 1.5, 0.4))},
            "lock_r3": {"rotate": eased(sway(0.5, 2.5, 0.4))},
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
