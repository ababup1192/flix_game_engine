# noise-int-hash 引き継ぎメモ（計画の段の終わり）

- 計画の本文: plans/noise-int-hash.md（コードは未変更・java 等は未実行）。
- 調べて分かった事: Noise.pcg は標準の pcg_hash（747796405・0xAC564B05・277803737・>>22）と同じ式。u32 → [0,1) は (h>>8)/2^24 で f32 に厳密に入るので、hash の値は CPU/GPU で丸め無しに一致する。
- 次の段（レビュー・opus）が見る所: GLSL の `uint(int(f))`（負の格子）・ES 3.00 の `precision highp int`（engine_web/js/fge-web.js）・SpecKey が prelude の字を鍵に混ぜるか（shader-variants.json が動くか）・Warp の seed の使い方・bucket の実使用（非整数が無いか）・TestShaderGenWgslPairs が `u` 付き整数リテラルを数えるか。
- 引いた名前: Noise.hash2 / hash2Unit / value / fbmTile / pcg / cornerUnit（refactor show --cached）。

## レビュー 1（opus・読むだけ）

- 本文: plans/noise-int-hash.review1.md。点数 74/100。
- 必須: M1 fbmTile の float の mod は GPU の割り算の誤差で period を返しうる → 整数の mod へ / M2 `(h>>8)/2^24` は割り算でなく 2^-24 の掛け算に / M3 一致の守りを「Noise.hash2Unit から導いた期待値の表」1 つに寄せ、GLSL↔WGSL の hash の字の比べと gl_parity の常設の行（24 bit を r・g・b に出す）で縛る / M4 CPU↔GPU の比べは「最大差」でなく「超えた画素の割合 + 最大差」 / M5 棚卸しの漏れ（engine_world PostStack/Internal/Waves.flix の WhyNot・gl_parity の hash1 行の bucket=0.5・preset と Water3d と bench 2 つの reference・docs/migrations）。
- 確かめた事: seed は全部 Doc の Int32 リテラル（uniform の道は無い）→ 人の決め事 3 は「prelude の seed を int にする」(c) を推す。fge-web.js は highp int 済み。SpecKey・shader-variants.json は prelude で動かない。
- 次の段（直す）: 計画へ M1〜M5 を入れ、人の決め事 3・6・7・8 を人へ聞く。

## 第 2 版（review1 の 74 点を受けて）
- 計画 plans/noise-int-hash.md を第 2 版へ。M1（fbmTile の折り返しを整数の `%` で・CPU は Int32.modulo）・M2（`* 2^-24`）・M3（期待値の表・GLSL/WGSL の字の比べ・gl_parity の常設行）・M4（比べの物差しを 2 本立てに）・M5（Waves.flix の注記・bucket 0.5 の行・preset と bench の名前・docs/migrations）を全部入れた。S1〜S10 は計画末尾に 1 行ずつ。見積もり 3.5 日。段は 0（表）→1→2→3→4 で、0〜2 は同じ束。
- 決まった事 1〜8 は計画の 6 番に書いた。
- 残る未確認: GLSL の整数の mod の書き方の実機（段 3）・WebGL2 の負の格子・S3 の値段の実測・M4 の N と P の実測値・Warp の seed の足し算の実際（show で見る）・bucket の実使用（usages --label bucket）。

## レビュー 2（opus・読むだけ）

- 本文: plans/noise-int-hash.review2.md。点数 86/100。レビュー 1 の M2・M4・M5 は直った。M1・M3 は方向は直ったが式に穴。
- 必須: M1 GLSL の `%` は負の数で未定義 → `uint(abs(i)) % uint(pr)` と符号の戻しで両言語同じ形 / M2 fSeed は Ripples にも使われ、整数リテラルにすると WebGL2（GLSL ES は暗黙の int→float 無し）で落ちる → hash 系だけ新しい iSeed・Warp の `+ 91` は Flix の Int32 で足して 1 リテラル・Int32.min は `(-2147483647 - 1)` / M3 「型の名前だけ置き換えて字ごと同じ」は作れない → 演算子と数の並びの比べ（operatorsIn）を推す。
- 潰した未確認: Warp の seed（CPU・GPU とも fbm(seed) と fbm(seed+91)）・bucket の実使用（gl_parity の 0.5 だけ）・GLSL 整数 mod（仕様で未定義と判明）。残りは実機と測り（段 2・3）。
- 次の段: 計画へ M1〜M3 を書き足せば実装へ。人に聞く新しい決め事は無い。

## 第 2.1 版（review2 の 86 点を受けて）
- 入れた: R2-M1（GLSL の負の `%` が未定義 → `uint(abs(i)) % uint(pr)` の形）・R2-M2（`iSeed` は hash の 7 つだけ・Ripples は `fSeed` のまま・Warp の `+91` は Flix で足す・Int32.min の出し方）・R2-M3（字の比べは (a) の `operatorsIn`）・R2-S1（period の `max(1, floor)` を ShaderEval・ShaderGen の fbmTile にも）・R2-S2/S3（折り返しも字の比べへ・表に tile の負と Warp の +91）。
- 未確認から消した: Warp の seed・bucket の実使用（0.5 の 1 行だけ）。
- 残る未確認: 実機の負の格子（WebGL2・GL）・S3（値段）の実測・M4 の N と P・WebGL2 で Ripples が通る事（段 3）。

## 段 3・4（12-06）
- 枝 worktree-agent-a9143156419fb007a。段 3 のコミット 4c62c9c5c（gl_parity の hashBits の行）。段 4 の文書は次のコミット。
- 段 3: bench/gl_parity の wgsl-rows に `hashBits` 6 行（seed 0・7・-90・2147483647・hash2 の v 成分・fbmTile の負の格子）を足した。r・g・b に hash の 24 bit を 8 bit ずつ出し、Noise.hash2Unit から導いた期待値と GL・WebGPU の両方を比べる。
  結果: 6 行とも GL・WebGPU の差 0・期待値と全成分一致（負の格子 -128..127 を含む）。WGSL の i32→u32 は `u32(x)` で負の値のビットが保たれる（GLSL の uint() と同じ値）。
  wgsl-rows 全体の差の最大は caustics の 6e-6 なので limit を 1e-4 から 3e-5 に縮めた。webgpu-tolerance.tsv に hash 関係の行は無い（3D の丸めの差だけ）。hash1 の bucket 0.5 は 3.0 へ。
  bench/gl_parity は flix.toml が GitHub の 0.127.0 を指すので、`make sync-engine-full` を先に流さないと古い sin-hash の prelude を見る（最初それで赤くなった）。
- WebGL2: 未確認（web 書き出しに TeaVM と sync-engine-full-web が要り、生の float の行を読む道具が無い）。負の `%` を避けた整数の折り返し（R2-M1）と `fSeed` を Ripples に残した事（R2-M2）は GL（desktop 330）と WebGPU でしか確かめていない。main へ入れる前に WebGL2 で 1 回通す。
- game-starter（CPU render-all・前 = 6bc00aee3 の engine）: 前後の差 title 2747 px・main/walk/quit 6213 px（雲の帯だけ）。GPU（make render）の CPU との差は main/walk で 8804 から 20 px（>1/255 の割合 1.5% から 0.003%）。title 7442 から 3961 px・quit 11853 から 3069 px（残りは雲以外の GPU と CPU の差）。
  game-starter-3d は全 5 場面 0 px（shader.json を持たない）。前の 3D は同じ template の src（HUD の直し 65f76e9ed）に揃えて撮り直した。
- 比べの絵: debug/noise-hash/game-starter-<場面>-before-after.png（左が前・右が後）。雲は 2 色の帯のまま形だけ替わり、悪化と見なさない。seed の振り直しはしない。
- 文書: docs/shader-doc.md に「ノイズの乱数（hash）・bucket・seed」の節・docs/migrations/0.128.0.md を新規。api-digest は pub が変わらないので触らない（今の生成は他の担当の差分を拾う）。Noise.flix・ShaderEval.flix・Waves.flix の注記は段 0〜2 で直済み。
- 絵が変わる他のテンプレ・bench（測っていない）: tidepool-starter（rock・water・caustics の shader.json）・hd2d-starter（Water3d の波・TileMap3d）・bench/hd2d_town・bench/scene3d（Study の plaster・planks）・bench/gl_parity。reference・SHA・snapshot は更新していない。
