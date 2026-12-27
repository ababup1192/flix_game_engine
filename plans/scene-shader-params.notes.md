# 場面の共通の値の口: 調べた事と測り方の控え

2026-12-27。案は [scene-shader-params.md](scene-shader-params.md)。ここの調べと見積もりの測定は、実装の前に行った。

## 値が今どう届くか（refactor で引いて読んだ物）

| 描き手 | 値を引く所 | いつ引くか |
|---|---|---|
| WebGPU | `Render3d.MaterialValues.put`（src/render_gl/Render3d/MaterialValues.flix:85） | 材質の行ごとに毎コマ。`Map.getWithDefault(name, 0.0, m#params)` |
| WebGPU（持ち越し） | 同じ `put` で作った時に 1 回。以後は `StaticRows.setTime` が時刻だけ書き直し、`WebGpuStatic.stage` が 4 バイトずつ上げる | 集まりを作った時 |
| GL | `Render3d.GlMaterial.bindMaterial`（GlMaterial.flix:63） | 行を描く時。`flagSameBinding` の行は飛ばす。持ち越した行も同じ `drawRows` を通る |
| CPU | `SoftRaster3d.matOf`（src/engine_tools/SoftRaster3d.flix:389）→ `ShaderEval.compileMaterialUnchecked` → `ShaderDoc.bindParams` | 置いた物ごと |

- 影の地図の行は `SceneList.buildShadowList` の形だけの行で、材質の値を読まない。
- 場面の欄を並べて写す所は `PostStack.Internal.Passes.depthItemOf`（Passes.flix:541）の 1 か所。`SceneCapture3d.bakeProbe` は `{ … | scene }` なので欄が残る。
- 3D には「渡していない名前」の知らせが無い（2D には `Render.missingShaderParams` がある）。
- プラグイン `OcclusionOutline` の `vx`・`vy`・`vz` は対象のキャラへの向きで、場面で共通ではない。移さない。

## 測り方

- 相手: ゲーム `procgen-styles` の写し。1280x800、歩く動画 3 か所 × 60 コマ、1 本ずつ、2 周。各か所の頭も含む 40 コマ目以降の、コマの間隔の中央値と p95。
- 間隔には GPU の描画・画像の読み戻し・動画の圧縮も入る。
- 3 つの版:
  1. **今**: 毎コマ、材質へ値を入れる（板は材質 1 つにつき 1 回に直した後のコード）。
  2. **材質を変えない**: 同じ数の値を読み込みで 1 回だけ入れる。値の一覧と Map は毎コマ 1 回作る（案でも要る分）。値を引く仕事と GPU の計算は残る。
  3. **2 ＋ `staticGroup`**: 動かない地形を集まりにする。
- 2 と 3 は値が止まるので、絵は正しくない。重さを見積もるためだけの版。
- 案の実装で 2・3 に足される分: 材質に無い名前をもう 1 回 Map で引く分と、持ち越した行への書き直しと buffer 1 回の上げ直し。
