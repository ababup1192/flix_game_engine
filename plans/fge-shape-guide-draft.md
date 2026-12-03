# 3D の形を JSON で作る（`bin/fge guide 3d-shape` の下書き・H3 で agents-pack/guide/3d-shape.md へ移す）

欄・型・既定値・範囲の正は `docs/shape.schema.json`（description に意味を書いてある）。この下書きは使い方の順だけを書く。

## 最初の 1 手

1. `assets/shapes/<名前>.shape.json` を書く（Blender の Python は書かない）。
2. `bin/fge shape --check assets/shapes/<名前>.shape.json` で欄の誤りを見る（Blender なしで通る。誤りは `parts[3].radius` のように場所付き）。
3. `bin/fge shape assets/shapes/<名前>.shape.json` で組む。出る物:
   - `assets/models/<名前>.glb`（見える形）・`<名前>.col.glb`（当たり。当たりがある時だけ）
   - `build/shapes/<名前>.png`（4 方向の確かめの絵）・`build/shapes/<名前>.report.json`（ノード・頂点の数・境界の箱・誤り・注意・`fgeShape` のハッシュ）
4. 絵を見て直す。glb はゲームの git に入れる（遊ぶ人・CI は Blender を持たない）。

## ファイルの形

```json
{
  "version": 1,
  "title": "人が読む短い名前",
  "materials": { "plaster": { "color": "#f3e7d9", "roughness": 0.8 } },
  "defs": { "post": { "type": "cylinder", "radius": 0.1, "height": 2 } },
  "parts": [
    { "type": "tower", "radius": 2, "height": 6, "at": [4, 0, 0] },
    { "type": "box", "size": [1, 1, 1], "at": [0, 0.5, 0], "material": "plaster", "collider": "box" }
  ]
}
```

- 座標は engine と同じ Y が上・x 右・z 手前・m。方位角は 0 = +z（正面）・90 = +x。
- 材質は名前で引く。書かない名前は既定色（plaster・roof・stone・planks・leaf・metal・glass など）。知らない名前はマゼンタで塗って注意を出す。`alpha` を 1 より小さくすると透ける。
- `note` はどこに書いてもよい。

## 部品の選び方

| 段 | type | 使う所 |
|---|---|---|
| 中くらい（先に使う） | `tower` `roof` `arch_window` `plank_deck` `post_row` `rope` `tree` `rock` | 建物・桟橋・吊り橋・木と岩 |
| 細かい（足りない所に混ぜる） | `box` `cylinder` `sphere` `torus` `lathe` `extrude` `sweep` `loft` `quad` `group` `use` | 小物・機械・形の作り込み |
| 地形 | `heightfield` | 島・丘・川・平らにする所。物を載せるのは `repeat.scatter.on` |

どの部品にも `name`・`at`・`rot`・`yaw`・`scale`・`axis`・`material`・`repeat`（並べる）・`vary`（seed で揺らす）・`mirror`・`collider` が書ける。

## 名前の決まり（engine が引く）

- 当たり: `collider: "box"` で `COL_<ノード名>_NNN` の箱が `.col.glb` へ出る。`name` を `COL_` で始めた部品はそのまま当たりの側へ行く。ゲームは `Model3d.nodesWithPrefix("COL_", m)` で引く。
- 差し替える面（テレビの画面など）は `name` を付けた `quad`（uv 0〜1）。

## 足りない時

- 中くらいの部品の形を少しだけ変えたい: `bin/fge shape --expand <file>` で細かい部品へ開いた JSON（`build/shapes/<名前>.expanded.json`）を出し、要る所だけ写して直す。
- 部品で書けない形（毛並み・布の物理・文字など）: 外で作った glb を `assets/models/ext/` に置き、出どころを `CREDITS.md` に 1 行。
- 「この形を作る部品が無い」は engine への報告にする（部品の名前の案と、細かい部品で書いた JSON を添える）。ゲームに Blender の Python を足さない（forbid で止まる）。

## Blender

- 組む時だけ要る。版は 5.2.x に固定（違う版は止まる。`FGE_BLENDER_ANY=1` で通す）。
- 探す順: `FGE_BLENDER` → PATH → ゲームの `.devbox`。入れるなら `devbox add blender@5.2.3`。
