### 2D の絵の道具・後がけ
summary: 2D の絵の道具（切り出し・後がけ・揺らぎ・CRT・ShaderDoc・コードで作る画素）
keywords: PostStack, fieldsOf, bloom, 揺らぎ, CRT, ShaderDoc, spriteRegion, texturedPolygon, ImageData.generate, 灯りのにじみ
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 絵（アトラス・1 枚絵）の一部を切り出して描く | `Render.spriteRegion(絵, 矩形, z)`（scale を絵の寸法で割らない） |
| コードで作った画素（マスク）を名前付きテクスチャにする | `App.withGeneratedTextures`（画素は World か Resources に作り置き）・描き出しは `RenderConfig#generated` に `App.generatedOfAtlases`（PNG を経由しない） |
| 後処理（ブルーム・ぼかし）を半分の解像度で組む | `App.withPassPlan`（`targets` に `RenderTarget.Descriptor` の scale）+ `Render.shaderFill`・なめらかに読むのは ShaderDoc の `sampler`（描き出しは `Render.passSpecsOf`） |
| 灯り・ネオンだけをにじませる（灯りでない明るい物はにじませない） | 光る物の Pass を `App.withPassPlan` で足す（光らない物は `Render.silhouetteAll`）→ `PostStack.withBloom(Some({ strength = .., source = PostStack.BloomSource.Pass({ name = ".." }) \| PostStack.bloom() }))`（threshold は効かない・post.json は `"source": { "kind": "Pass", "name": ".." }`・engine の `docs/modules/render.md`「光る物だけをにじませる」） |
| 後がけを掛けない HUD・会話の窓・メニュー・字幕 | `App.withUi` の view で組む（`bin/fge guide HUD`）。部品でない絵だけ `App.withHudView` |
| 画面を時間で揺らがせる（陽炎・水の中・魔法） | `PostStack.withDistortion(Some({ strength = .., mask = PostStack.DistortionMask.BottomBand({ top, soft }) \| PostStack.distortion() }))` + `PostStack.noParams() \|> PostStack.withParamsTime(遊びの時計)`（Spec を手で組まない） |
| 揺らぎを熱い所だけに掛ける | `mask = PostStack.DistortionMask.Texture(型紙の Pass)`・型紙は `PostStack.withCustom` |
| PS1 の頃のテレビのにじみ（走査線・色のにじみ） | 読み込みで 1 回 `PostStack.preset(PostStack.Preset.Neutral) \|> PostStack.withCrt(Some({ compositeBlur = 1.5, scanlines = 0.3 \| PostStack.crt() }))` を Res に置き `App.withPostStackParams(w -> Stack, _ -> PostStack.noParams())`（Spec で手で組まない・engine の `docs/scene3d.md`「テレビのにじみ」） |
| 明るい所へ入った直後の白飛びにだんだん目が慣れる | `ExposureAdaptation.step`（dt は実時間）→ `computeExposure` → `PostStack.withParamsExposure`（絵は測らない） |
| ポストエフェクトの設定を読む | `PostStack.fieldsOf(stack)#bloom`・`#exposure`・`#fxaa`。全項目は `bin/fge api PostStack.Fields`。変更は Stack に `with*` を使う |
| 後がけ（ぼかし・ブルーム・色調補正）を付ける | `App.withPostStackParams(w -> Stack, w -> PostStack.PostParams)`・Stack は読み込みで 1 回作り Res に置く（`*.post.json` は `PostStack.loadOr`） |
| 後がけの数（露出・ブルームの強さ・ピント）を毎コマ動かす | `PostStack.noParams() \|> PostStack.withParams*` だけで渡す（毎コマ新しい Stack を返す `withPostStack` にしない） |
| bloom・tonemap・被写界深度の途中の Pass を 1 枚見る | `PostStack.withDebugView(PostStack.DebugView.Bloom)`（`Scene`・`Depth`）を `make render` で 1 枚・奥行きは `output = Scene3d.Output.Depth({ near, range })` |
| 手で並べた Pass の絵を 1 枚描き出す | `HeadlessRender.renderPassImage(cfg, p, None)`・前の Pass を読むなら `renderPassImageWith(cfg, 前の Pass の絵, p, None)` → `SoftRaster.toArgbImage` → `Filmstrip.renderFrame` |
| 面に毎コマ変わる数を渡す | ShaderDoc の `param` + `Render.withShaderParams`（Const に入れない） |
| 宣言シェーダーの面で px を数える（同じ粒のディザ・市松・縞） | `ShaderDoc.Field.RectSize({ axis })`（`Bin(Mul, Uv, RectSize)` が左上からの px・3D の材質には置けない）と `ShaderDoc.bayer4(px, py)` / `bayer8` を `Bin(Step, しきい値, 値)` / `Quantize` と組む（隣の面と目をそろえるなら位置を `Param` で足す・手本 docs/modules/light.md） |
| 面の中のなめらかな落ち方（中心 1 → 縁 0） | `Num.smoothFalloff(t)`（`x*x*(3-2x)` を自前で書かない） |
| コードで絵を作る（地形のむら・霧の型紙・ミニマップ） | `ImageData.generate(w, h, (x, y) -> argb)`・`ImageData.fill`・描き足すのは `region rc { PixelBuffer.empty(rc, w, h) → PixelBuffer.fillRect / disk / line / set → PixelBuffer.toImage }` |
| むらのある値・継ぎ目の無いむら | `Noise.value` / `fbm` / `worley`・継ぎ目無しは `Noise.fbmTile(x, y, octaves, {x = 周期, y = 周期}, seed)` / `valueTile`（継ぎ目を消す式・`Math.sin` の hash を自前で書かない） |
| 全画素のむらを速く作る | 画素ごとに `Noise.fbm` を呼ばず `region rc { let xs = Array.init(rc, i -> Int32.toFloat64(x0 + i) / 26.0, w); let ys = …; Noise.buildField(rc, Noise.FieldKind.Fbm(3), xs, ys, seed) }` を 1 回作って `Array.get`（pure から引くなら `Array.toVector`） |
| 少ない色段・palette へ丸める | `Dither.toLevels(v, levels, x, y)`・`Dither.nearest`・しきい値は `Dither.bayer4` / `bayer8`（3D は `Scene3d.Psx.ditherAt` で別） |
| 1 枚の絵を三角形の列で曲げて貼る（髪・布・旗・2D の骨・呼吸） | `Render.texturedPolygon(絵の名前, [{ pos, uv }], Vector#{0,1,2,..}, z)`（頂点を毎コマ動かす・色は `tinted`・静的層には入らない・engine の `docs/backend-parity.md`） |
| 重ねた図形・絵が書いた順にならない（同じ z の描く順） | 同じ z は tiles → sprites → polygons → static → surfaces → 3D の場面の順。前後を決めたい物は z を分ける |
