# CPU / GPU の描き出しで中身が違う 2 件の調べ（読むだけ・未修正）

## 1. game-starter-3d の操作説明の帯が CPU に無い
- 原因: templates/game-starter-3d/src/render/SceneRender.flix の `SceneRender.sceneOf` が
  `Render.softSceneOf(_ -> None, built#present :: View.hud(ctx, res, w))` と、HUD の z を持ち上げずに世界の present（Shader 面・z=0）と並べる。
  View.controls の帯（RawDraw.box・Layer.Hud の z=0）と present が同じ z=0 になり、
  SoftRaster の並び（SoftRaster.Internal.DrawList.planDraw: drawables → polygons → surfaces → scenes を z で安定ソート）で
  同じ z は面が後 = 手前に描かれ、帯が 3D の絵に隠れる。字は z=3 なので残る。
- docs/z-bands.md 50-52 行の決まり通りの動き（同じ z は面・場面が一番手前）。GPU も mergedByZ で同じ決まり。
- 正しいのは GPU（実機）: 実機は App.composeScene が HUD を ZBand.liftHud で +1e9 の範囲へ持ち上げる（App.flix:981）ので帯は必ず手前。
  GpuShot.renderShots は App.Internal.Paint.paintOnce(Game.app の view) = 実機と同じ道を通る。CPU（render-all）の SceneRender.sceneOf だけが持ち上げを飛ばしている。
- 直し: テンプレ側（engine 変更なし）。`built#present :: View.hud(...)` を
  `App.composeScene(None, 1.0, design(), { world = built#present :: Nil, hud = View.hud(ctx, res, w) })` にする。
  同じ形: templates/hd2d-starter/src/render/SceneRender.flix:202（`built#present :: hud`）・
  retro3d-horror-starter/src/render/SceneRender.flix:124 付近（List.append(frame, View.hud) — present が Nil 側で crt 無しなら frame は 3D の面。要確認）。
  render 出力の画素が変わる（帯が出る）ので、スナップショット更新が要る。
- 確信: 高（コードの辿りのみ・実行はしていない）。

## 2. game-starter の雲の形が CPU と GPU で違う
- 時刻は同じ: Shots.initialWorld の renderTime()=3.0 → View.backdrop の Render.shaderFill(..., w#t, 0) → SurfaceCmd#time。
  CPU は SoftRaster.Internal.Surface が s#time を ShaderEval.evalCompiled へ、GPU は Frame.emitSurface が f32(s#time) を uTime へ。どちらも 3.0。時刻のずれではない。
- 式も同じ（Scaled = uv*factor + scroll*time を CPU の ShaderEval.evalNode と ShaderGen.fieldExpr で同形に出す）。
- 原因: ノイズの hash `fract(sin(dot(p,(127.1,311.7)) + seed*0.017) * 43758.5453123)`。
  CPU は Float64（ShaderEval.hash1）、GPU は WGSL の f32（Wgsl.flix の sg_hash1）。sin の引数が数百・掛ける 43758 で
  f32 の誤差が fract の値の桁を超え、格子点の乱数が別物になる → 雲の形（位相）が変わる。
  engine/src/core/Noise.flix 冒頭にも「GPU のシェーダーと同じ値は求めない」「fbmTile の値は GPU と一致しない」と明記済みの既知の差。
- どちらが正しいかは決まらない: 場面の決めた t は両方同じ。差は精度。GPU（f32）が実機の絵、CPU（f64）が比べる基準。
- 直し案: (a) 受け入れる（雲は揺れ物・既知の差として docs に一言）。(b) engine で hash を整数の PCG（Noise.hash2 と同じ）に揃える —
  ShaderEval と WGSL/GLSL の全 noise（fbm・worley・fbmTile）の式と全シェーダーの絵が変わる大工事で、engine 拡張の相談が要る。
  テンプレだけの手当ては無い。
- 確信: 中〜高（時刻同一は確実。f32 の hash 精度が原因は式からの推定で、実測はしていない）。

## 使った道具
refactor: search/show を --cached で 約 20 回。.flix への grep: 約 10 回（refactor が引けない所: render_gl/engine_full の mod 内の語・
索引に無い GpuShot・ファイル内の行を探す所で、字の探索に使った。--include の glob は zsh で通らず引用した）。


## 直した（12-06）
- game-starter-3d の SceneRender.sceneOf と retro3d-horror-starter の SceneRender.sceneOf が、HUD を ZBand.liftHud で持ち上げず並べていた。
  どちらも App.composeScene(None, 1.0, design(), { world, hud }) を通す形へ（実機と同じ道）。hd2d-starter は別リポジトリへ移すので未着手。
- game-starter-3d main: CPU 前後の差は 33479 px、すべて画面下の帯（y 564-600）。帯より上は差 0。
  帯の色は GPU と同じ (20,43,38)。帯の中の GPU との差は 33851 px → 2119 px（残りは字の縁の揺れ）。帯の上の GPU との差は前後同じ（雲など別件）。
- reference/SHA256SUMS.txt を 5 枚とも更新（帯は全場面に出るため。main 以外は前後の画素差を測っていない）。
- retro3d の reference は title.png と ITEMS.tsv だけ（SHA 一覧なし）のため更新なし。retro3d の描き出しは未撮影。
- 雲の差（件 2）は未対応（受け入れるか engine の hash 変更かの相談待ち）。
- retro3d: render-all 16 枚の SHA は reference と同じ（いつも crt の道で描くので、HUD の持ち上げは crt を切った時だけ効く）。
