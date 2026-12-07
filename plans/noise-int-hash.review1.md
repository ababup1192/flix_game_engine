# noise-int-hash レビュー 1（opus・読むだけ）

対象: plans/noise-int-hash.md。ソース（ShaderEval・ShaderGen・ShaderGen/Wgsl・Noise・ShaderDoc・engine_web/js/fge-web.js・bench/gl_parity）で確かめた。

## 点数: 74 / 100

方向（Noise.hash2Unit を CPU の 1 本にし、GPU は同じ pcg を u32 で書く・(h>>8)/2^24 で値を丸め無しにそろえる）は正しい。
hash そのもののビット一致の主張は、下の M2・M3 を直せば成り立つ。足りないのは「格子の番号を GPU で整数として正しく作る所（tile の mod）」と「一致を守り続ける確かめ方」と「比べの物差し」。

## 確かめて正しかった所

- Noise.hash2Unit(x, y, s) = pcg(y + pcg(x + pcg(s))) の上位 24 bit / 2^24。計画の WGSL の並びと同じ。Noise.worley の 2 本目は `pcg(seed ^ 0x5bd1e995)` で、hash2 の (a) と同じ形。
- Noise.pcg の算術シフト + mask は logical shift と同じビット（shift は 4〜19 なので `leftShift(1, 32 - shift)` も安全）。
- WGSL の i32→u32 はビットの読み替え・u32 の `*` `+` は実行時に 2^32 で折り返す・`f32→i32` は飽和。GLSL 330 / ES 3.00 の `uint(int)` もビットを保つ（計画の段落は二重否定で読みにくいが結論は合っている）。
- engine_web/js/fge-web.js:149 が `precision highp int;` を既に入れている（ES 3.00 の highp int は 32 bit）。WebGL2 の最大のリスクとされた所は手当て済み。
- seed は ShaderDoc の全ノイズで `Int32`、GLSL へは `fSeed` で**リテラル**として入る。uniform の seed の道は無い。
- SpecKey（今は ShaderDoc/Internal/SpecKey.flix）に prelude の字は入らない。web/shader-variants.json は `materialShapes` の旗の一覧で、prelude の変更では動かない。
- TestShaderGenWgslPairs.numbersIn は `747796405u` を `747796405` と数える（`u` で止まる）ので、両側に `u` が付けば対応テストは通る。16 進は `0` としか数えない（下 S5）。
- 3D 材質も ShaderGen の prelude を通る（render_gl に別の noise の字は無い）。棚卸しの「3 か所の複製」は正しい。

## 必須（M）

**M1. fbmTile の `mod` は GPU で整数を返す保証が無い。整数の mod にする。**
GLSL の `mod(ip + k, period)` と WGSL の `sg_mod2` は `x - y * floor(x / y)`。GPU の `/` は IEEE の割り算ではない（GLSL・WGSL とも 2.5 ULP まで許す・多くは `x * rcp(y)`）。`6.0 / 3.0` が `1.9999999` になると floor が 1 になり、mod が 0 ではなく `3` を返す（period の上端）。
格子の番号が `period` になると hash が別の点の値になり、**GPU だけ継ぎ目が出て CPU とも食い違う**。計画の「gmod の後に floor」はこれを直さない（3.0 の floor は 3）。
直し: 格子を先に整数へ変えてから整数で折り返す。GPU は `i = i32(ip) ; p = i32(period) ; ((i % p) + p) % p`（WGSL・GLSL とも `%` は 0 向きなので 2 回の `%`）、CPU は `Int32.modulo`（Noise.valueWrapped と同じ形にそろえる）。period は `floor` して整数に（0 以下は 1 に）。CPU の Noise.valueTile が Int32 の period を取るのと揃う。

**M2. `(h >> 8) / 16777216.0` の割り算も GPU では正確と限らない。掛け算にする。**
f32 の掛け算は GLSL 4.x・ES 3.00 highp・WGSL とも正しく丸めると決まっているが、割り算は 2.5 ULP。2^-24 を掛ける（`* 5.9604644775390625e-8`）と、24 bit の整数 × 2 のべきで厳密。CPU（Noise.cornerUnit の `/ 16777216.0`）は Float64 の正確な割り算なので値は同じ。

**M3. 一致を守るテストが「字」を見ていない。表 1 つで CPU・GLSL・WGSL を縛る。**
計画の ①（WGSL の式を Int32 で写した評価 vs Noise.hash2Unit）は、写しが Noise.pcg と同じなので同語反復。②（数のリテラルの並び）は `>>` と `<<`・`^` と `+`・`u32` の取り違えを見ない。
- 期待値の表を 1 つ作る: 16〜32 点（負の格子・2^20 付近・seed 負・seed ^ K・fbm の seed + i*13）の 24 bit の値を、`Noise.hash2Unit` から導いてテストに置く（/quality-assurance の「期待値を Doc から導く」）。
- GPU 無しの守り: GLSL と WGSL の prelude の **hash の部分の字を、型の名前（uint↔u32・vec2↔vec2f・`uint x =`↔`let x =`）だけ置き換えて字ごと同じ**と比べるテストを足す（演算子の取り違えが片方だけに入るのを止める）。
- GPU での守り: 段 3 の bench の行を**一回きりでなく gl_parity の常設の行**にし、同じ表と比べる。8 bit の色では上位 8 bit しか見えないので、r・g・b に 24 bit を 8 bit ずつ出す（`floor(h * 256)`・`fract(h * 256)` は 2 のべきの掛け算なので f32 で厳密）。WebGL2 も 1 回は実機で通す。

**M4. CPU と GPU の絵の比べの物差しを決める。「最大差の許容幅」では通らない。**
hash1・hash2 のモザイク（と sparkle の点）は格子の境で値が跳ぶので、境の画素は差が最大 255 まで出る。gl_parity の tsv のような「成分の差の最大」1 本では、許す幅を 255 にするしかなく何も見なくなる。
「差が N/255 を超える画素の割合が P 以下」と「最大差」の 2 本立て（場面ごとに N・P を tsv に）にする事を計画に書く。比べ自体は後の別計画でもよいが、この計画の段 3 の「±1/255 以内」は物差しが無いと判定できない。

**M5. 棚卸しの漏れを足す。**
- engine_world/src/PostStack/Internal/Waves.flix:3 の WhyNot（「Fbm は sin-hash なので GPU と CPU で模様がまるごと違う」）が嘘になる。段 4 の注記の直しに入れる（Waves を Fbm へ替えるかは別の話・今回はしない）。
- bench/gl_parity/src/WgslRows.flix:58 の `hash1` の行は **bucket = 0.5（非整数）**。floor すると bucket が消え、行が bucket の道を見なくなる。整数（例 3.0）か時刻の段（`floor(time)`）へ替える。「非整数の bucket は無い」は bench では成り立たない。
- 絵が変わる所に、engine の preset（ShaderDoc.waterVeins・lavaVeins・demoSurface）・engine_world/src/Water3d/Internal/Spec.flix（Fbm）・bench/hd2d_town（TownScene・StageFx）・bench/scene3d（Study）を名前で挙げる。それぞれの reference・golden の更新が段 4 に要る。
- docs/migrations（次の版の）に「ノイズの模様が変わる・bucket は整数に丸める・hash2 の 2 成分目は別の seed」を 1 節。外のゲームはこれを読む。

## 任意（S）

- **S1. seed は整数で渡す方が素直。** seed は常に Doc の Int32 リテラルなので、prelude の `float seed` を `int seed`（WGSL `i32`）にし、`fSeed` を整数のリテラルにすれば、2^24 の上限・`seed + float(i) * 13.0` の f32 の足し算・`i32(seed)` の変換が全部消える（fbm の `seed + i * 13`・Warp の `+ 91`・Sparkle の `+ 3`・`+ 11` も i32 の足し算で CPU の Int32 と同じ折り返し）。本文のスナップショット（`sg_hash1(..., 5.0)` → `5`）は変わるが、どうせ全シェーダーの絵が変わる変更なので 1 回で済む。人の決め事 3 の (c) として出す。
- **S2. 格子の番号を作る関数は GPU でも `floor` を通す**（`sg_cell(f) = bitcast<u32>(i32(floor(f)))`）。呼び手は floor 済みを渡す前提だが、整数でない値が来た時に CPU（floor）と GPU（0 向きの切り捨て）で負の側だけ答えが割れるのを型の外で止める。floor 済みの値に floor は値を変えない。
- **S3. 値段。** hash 1 回が pcg 3 回になり、valueNoise は 12 回/枚（fbm 8 枚で 96 回）。Noise.value のように `pcg(seed)` と `pcg(ix + s)`・`pcg(ix + 1 + s)` を 4 隅で分けて使えば 7 回（値はビットまで同じ）。CPU（render-all の時間）と GPU（モバイル・WebGL2 の整数の掛け算）の両方で効く。docs/performance.md の測り方で前後を 1 回測る事を段 2 に。
- **S4. 跳ぶ物の見込みを直す（§3 の 1）。** worley は距離の最小なので格子の境でも連続（3x3 の近傍がずれても一番近い点はほぼ同じ）。glints は dash がセルの縁で 0 なので境で連続。値が跳ぶのは hash1・hash2 のモザイクと sparkle の点（縁でも point が 0 にならない）だけ。sparkle の `cyc` の境は `sin(tt) ≈ 0` の所なので明るさの差は出にくい。比べの許容（M4）を場面ごとに決める時の材料になる。
- **S5.** numbersIn は `0x5bd1e995` を `0` としか数えない。GLSL・WGSL の片方を 10 進で書いても気づかない。両方 16 進でそろえる事を決まりにするか、M3 の字の比べで拾う。
- **S6.** bucket を両成分へ足す今の形は「模様を斜めに bucket マスずらす」であって「振り直す」ではない（sin-hash でも同じ）。整数 hash でもそのまま残る。振り直しにしたいなら bucket を seed 側へ混ぜる（`hash(cell, seed + bucket * 定数)`）が意味の変更。人の決め事に 1 行で出す（下 6）。
- **S7.** 段 1 のテストの期待値は「今の出力を貼る」ではなく Noise.hash2Unit から導く（M3 の表）。ShaderEval.valueNoise の格子点の上の値 = Noise.hash2Unit、の形の assertEq。
- **S8.** 計画 §2 の「pcg を公開して呼ぶ」と「新しい hash は作らず hash2Unit を呼ぶ」が 1 段落の中で食い違う。hash2Unit（pub 済み）だけで足りる。S3 の分け使いをするなら Noise に `pub def hashRow(x, seed)` のような口を 1 つ足すかを決める（engine の口が増えるので相談）。
- **S9.** 2^24 を超える格子（f32 の floor が整数を表せない所）は GPU で格子がつぶれる。`scroll * time` の長時間の流れで起きうる。§3 の 5 に一言。
- **S10.** 見積もり 2〜2.5 日は段 4 が軽い。全テンプレ + preset + Water3d + bench 3 つの reference の見直しと M3 の GPU の常設行で 3〜3.5 日を見る。

## 段の切り方

段 1・2 を同じ束にするのは正しい（CPU と GPU が違う状態を main に置かない）。順番は「M3 の期待値の表とテスト（赤）→ 段 1（CPU）→ 段 2（GPU の字・M1・M2）→ 段 3（実機）」にすると、表が先にあるので段 1・2 の完了の判定がぶれない。段 3 は java を回す担当 1 人で、段 2 の束を main へ入れる前にやる（実機で WebGL2 の負の格子を見る前に入れない）。

## 人が決める事への意見

1. hash2 の 2 成分目: **(a) に賛成**（Noise.worley と同じ・連続のずらしは意味が無い）。
2. bucket の非整数: **(a) に賛成**。ただし bench/gl_parity の 0.5 を整数へ替える（M5）。読み込み時のエラー (b) は外のゲームを壊すので後回しで良い。
3. seed の上限: 前提が違う — uniform の seed の道は無く、seed は全部 Doc の Int32 リテラル。選択肢を **(a) f32 のまま 2^24 未満を文書へ / (c) prelude の seed を int にして整数リテラルで渡す（上限なし・S1）** に置き直し、**(c) をおすすめ**。(a) にするなら ShaderJson の読み込みで |seed| ≥ 2^24（と fbm の +13×枚数・+91 の分）を 1 行言う。
4. 外のゲームの見た目: 了承の取り方に賛成。`hashMode` を持たないのも賛成。docs/migrations へ書く事を足す（M5）。
5. seed の振り直し: テンプレの中だけ・`/critique-render` で悪化と判断した場面だけ・振り直した seed をコミットログに残す、の条件つきで許すのが良い。
6. （足す）bucket の意味を「ずらし」のままにするか「振り直し」へ変えるか（S6）。おすすめは今回はずらしのまま（意味の変更を混ぜない）。
7. （足す）fbmTile の非整数の period: floor して整数にする（M1 の直しと同時）か、読み込みでエラーか。おすすめは floor + 1 行言う。
8. （足す）GPU の一致の行（M3）を gl_parity の常設にするか。おすすめは常設（一度きりだと後の prelude の直しで黙って崩れる）。
