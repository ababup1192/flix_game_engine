# 作画練習用。起動画面には使わない。左上から光を受ける金属と炎を別々に描く。
# cp .claude/skills/pixel-art/study.px.star art/
# bin/fge px gen art/study.px.star
# bin/fge px check art/atelier/study.sprite.json
shell = [
    "........kkk.........",
    ".......khlmk........",
    "......klk.kmk.......",
    "......kmk.kkk.......",
    ".....kkllllmkk......",
    "....khlhllmmmdk.....",
    "...khllllmmmmmddk...",
    "..khlmmmmdddddddk...",
    "...kkdddddddddkk....",
    "....klk......kmk....",
    "....klk......kmk....",
    "....kmk......kdk....",
    "....kmk......kdk....",
    "....kmk......kdk....",
    "....kmk......kdk....",
    "....klk......kmk....",
    "...khllllllllmmmk...",
    "..khllmmmmmmmdddk...",
    "..kmmdddddddddddk...",
    "...kkkkkkkkkkkkk....",
]
# 輪郭と芯の位置を変える。支柱の反射も火に合わせる。
frames = {}
for name, flame in [
    ("lean",   ["..r...", "..or..", ".ryo..", ".oyo.r", "royyor", ".ryyr."]),
    ("rise",   ["...or.", "..ro..", "..oyr.", "royyo.", ".oyyor", ".ryyr."]),
    ("settle", ["......", "....r.", ".r.or.", ".royo.", "royyor", ".ryyr."]),
]:
    rows = list(shell)
    for i, row in enumerate(flame):
        left = "h" if "y" in row else "m"
        rows[9+i] = "....k"+left+"k"+row+"kmk...."
    frames[name] = rows
px.write_json("atelier/study.palette.json", {
    "version": 1, "title": "灯り",
    "metal0": "#171826", "metal1": "#36394e", "iron": "#686c82", "rim": "#a8b0bd",
    "shine": "#e7eced", "ember": "#b43b39", "gold": "#ffad46", "core": "#fff1a1",
})
px.write_json("atelier/study.sprite.json", {
    "version": 1, "title": "手提げ灯", "entityId": "study.sprites",
    "paletteFile": "art/atelier/study.palette.json",
    "legend": {"k":"metal0","d":"metal1","m":"iron","l":"rim","h":"shine","r":"ember","o":"gold","y":"core"},
    "sprites": {"lantern": {
        "kind": "icon", "anchor": {"x": 10, "y": 19}, "frames": frames,
        "clips": {"idle": {"frames":["lean","rise","lean","settle"], "fps": 7}},
    }},
})
