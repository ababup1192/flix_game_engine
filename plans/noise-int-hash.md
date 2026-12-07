# シェーダーのノイズの hash を整数 hash（PCG）へ替える計画（第 2.1 版）

第 2.1 版: plans/noise-int-hash.review2.md（86 点）の必須 M1〜M3 と S1〜S3 を入れた（各所の「R2」印）。第 2 版: plans/noise-int-hash.review1.md（74 点）の必須 M1〜M5 を全部入れ、任意 S1〜S10 は末尾の「S の取り込み」で 1 行ずつ決めた。人の決めた事は 6 番。

目的: CPU の ShaderEval（Float64）と GPU の WGSL（f32）・GLSL で、**格子点の乱数をビットまで同じ**にする。
render-all を GPU で撮って CPU の絵と許容幅つきで比べられるようにする（今は game-starter の雲がノイズの位相ごと違う。調べは plans/gpu-cpu-content-diff.notes.md の 2 番）。
engine 拡張として人が承認済み。この文書は計画だけ（コードは直していない）。

## 1. 今の形の棚卸し（sin-hash の全部）

hash の本体は 1 つの式 `fract(sin(dot(p,(127.1,311.7)) + seed*0.017) * 43758.5453123)`。3 か所に同じ式が複製されている。

| 場所 | 中身 |
|---|---|
| CPU `ShaderEval.hash1(px,py,seed)`（ShaderEval.flix:1063） | Float64。下の全部がこれを呼ぶ |
| GLSL `ShaderGen.preludeSource` の `sg_hash1`・`sg_hash2`（ShaderGen.flix:28-32）・`#version 330 core` | |
| WGSL `Wgsl.prelude` の `sg_hash1`・`sg_hash2`（Wgsl.flix:255-259） | `ShaderGen.preludeSource` と 1 行ずつ同じ式 |

hash を呼ぶ所（CPU の関数 / GLSL・WGSL の関数）と、hash に渡る入力:

| 呼び手 | 入力 | 整数の格子点か |
|---|---|---|
| valueNoise / `sg_valueNoise`（fbm の 1 枚） | `floor(p)`・`+1` | 整数（float に入った整数） |
| fbm / `sg_fbm` | seed + i*13（i = 枚の番号） | 整数 |
| valueNoiseTile・fbmTile / `sg_valueNoiseTile`・`sg_fbmTile` | `gmod(floor(p)+k, period)` | period が整数なら整数。period は Vec2（Float64）なので**非整数の period は有りうる** |
| worleyF1F2 / `sg_worleyF1F2` | 格子点 `ip+g` と `hash2`（= `p + (19.19, 7.31)` の 2 回目） | 格子点は整数・**2 成分目は連続のずらし 19.19 / 7.31 を足した座標**で、整数ではない |
| Glints / `sg_glints` | `floor(p)`・seed・seed+7 | 整数 |
| Sparkle / `sg_sparkle`（sparkleAt） | `ip`・`ip + cyc`（cyc = floor(t/2π)）・seed+3・+11・hash2（+19.19/7.31） | 整数（cyc も整数）。hash2 の 2 成分目だけ連続のずらし |
| `Node.Hash1`（kind "hash1"） | `floor(uv*scale)` + **bucket（任意の Field の値）を両成分へ足す** | cell は整数・**bucket は連続の値になりうる**（テストの例は `floor(uTime*0.5)` の整数） |
| `Node.Hash2`（kind "hash2"・comp u/v） | 同上。v 成分は `+ (19.19, 7.31)` | 同上 |
| Warp（seed を持つ） | fbm 経由（要確認: 実装者が Warp の seed の使い方を `show` で確かめる） | 整数 |
| その他 | `Scales` は hash を使わない（cell の中心の距離だけ）。`Ripples` の seed は sin の位相で hash ではない | — |

hash の外で sin-hash に似た物（今回は触らない）: engine/test/TestFoliageSample.flix の `hash01`・bench/gl_parity/src/Scenes.flix:1970・templates/sound-novel-starter/src/ViewStage.flix:430（ゲーム側の CPU だけの乱数で、シェーダーと無関係）。

- **注記が嘘になる所（M5）**: engine_world/src/PostStack/Internal/Waves.flix:3 の WhyNot（「Fbm は sin-hash なので GPU と CPU で模様がまるごと違う」）は段 4 で直す（Waves を Fbm へ替えるかは別の話・今回はしない）。

文書: docs/shader-doc.md:54（`hash1`/`hash2` の説明）・:213・:242（bucket）。ShaderEval.flix:5 と :1059 の「byte 一致は狙わない」の注記・Noise.flix 冒頭の WhyNot 2 行（「GPU と同じ値は求めない」）は、狙いが変わるので書き直す。

### 連続の座標に hash を掛けている所の扱い（決め・人が了承済み）
- **hash2 の 2 成分目（+19.19, +7.31）**: 連続のずらしを止め、**seed を別系統にする**（`seed ^ 0x5bd1e995`。Noise.worley と同じ形）。`hash2(cell, seed) = (hash1(cell, seed), hash1(cell, seed ^ 0x5bd1e995))`。worley・sparkle の位置も同じ。
- **bucket**: 意味は今の「模様を bucket マスずらす」のまま（振り直しにはしない・S6）。`cell + bucket` を `floor` して整数にして hash へ渡す。整数の bucket は今と同じ動き。**bench/gl_parity/src/WgslRows.flix:58 の `hash1` の行は bucket = 0.5（非整数）なので、整数（3.0）か時刻の段（`floor(time)`）へ替える**（floor すると 0.5 の行は bucket の道を見なくなる）。templates・bench の bucket の実使用は確認済み（R2）: templates・bench・engine_world・agents-pack で bucket を書いているのは WgslRows.flix:58 の 0.5 だけ（TestShader の例は `floor(uTime*0.5)` の整数）で、洗いは不要。docs/shader-doc.md の bucket の説明へ「整数に丸めて足す」と 1 行。
- **fbmTile の period が非整数**: 読み込む所（ShaderJson）で `floor`・0 以下は 1 に直し、直したら `Log.fellBack` で 1 行言う。**R2-S1: 直す処理は使う所にも置く** — bench/gl_parity（WgslRows.flix:42）・bench/hd2d_town（TownScene.flix:518）・Water3d・preset は ShaderDoc を Flix で直に組み ShaderJson を通らず、CPU の `Int32.modulo(x, 0)` は 0 で割って止まる（GPU は未定義の値）。そこで ShaderEval と ShaderGen の fbmTile でも `max(1, floor(period))` を通す（言うのは読み込みの 1 行のまま・使う所は黙って直す）。格子の折り返しは**整数で**やる（下の M1）。
- **seed**: Doc の seed は全ノイズで Int32 で、GLSL へは `fSeed` でリテラルとして入る（uniform の道は無い）。**hash を使う 7 つ（worley・fbm・fbmTile・warp・glints・sparkle・hash1/hash2）の prelude の seed だけを `float` から `int`（WGSL は `i32`）へ替え、新しい `iSeed`（整数のリテラル）で渡す**（S1）。**R2-M2: `fSeed`（float のリテラル）は Ripples（`sg_ripples(..., float seed)`・sin の位相。ShaderGen.flix:792）にそのまま残す** — 全部を整数にすると GLSL ES 3.00（WebGL2）は暗黙の int→float を許さずコンパイルが落ちる（desktop 330 と WGSL では通るので GL・WebGPU の試験では気づかない）。`iSeed` は Int32.min だけ `(-2147483647 - 1)` と出す（GLSL で `2147483648` が int に入らない）。**Warp の `fSeed(seed) + " + 91.0"`（ShaderGen.flix:748-749）は字の足しをやめ、Flix の Int32 で `seed + 91` を足して 1 つのリテラルにする**（`+ 91` の字を残すと WGSL でリテラルどうしの const-expression になり、seed が i32 の上端近くでシェーダー作成が失敗する。CPU の Int32 と同じ折り返しになる）。prelude の中の `seed + i*13`・`+3`・`+7`・`+11` は実行時の値なので折り返しで良い。Warp の seed は確認済み: CPU・GPU とも `fbm(.., 3, seed)` と `fbm(.., 3, seed + 91)`。2^24 の上限・`seed + float(i)*13.0` の f32 の足し算・`i32(seed)` の変換が消え、fbm の `seed + i*13`・Warp の `+ 91`・Sparkle の `+ 3`・`+ 11` も i32 の足し算（CPU の Int32 と同じ折り返し）になる。呼び出しの本文は `sg_hash1(..., 5.0)` → `sg_hash1(..., 5)` へ変わる（TestShader のスナップは全部この 1 回で更新）。

## 2. 整数 hash の形

Noise.pcg と同じ PCG hash。係数は標準の `pcg_hash`（747796405・2891336453 = 0xAC564B05 = Int32 の −1403630843・277803737・シフト 28 と 22）で、**u32 の演算と Int32 の折り返しはビットが同じ**（レビューで確認済み）。GLSL 330 core・ES 3.00 とも `uint(int)` はビットを保つ。WebGL2 は engine_web/js/fge-web.js:149 が `precision highp int;` を既に入れているので int は 32 bit。

```
// WGSL（seed は i32・格子は floor 済みの f32 から作る）
fn sg_pcg(v: u32) -> u32 {
    let s = v * 747796405u + 2891336453u;
    let w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u;
    return (w >> 22u) ^ w;
}
fn sg_cell(f: f32) -> u32 { return bitcast<u32>(i32(floor(f))); }       // S2: floor を通す。floor 済みなら値は変わらない
fn sg_hash1(p: vec2f, seed: i32) -> f32 {
    let h = sg_pcg(sg_cell(p.y) + sg_pcg(sg_cell(p.x) + sg_pcg(bitcast<u32>(seed))));
    return f32(h >> 8u) * 5.9604644775390625e-8;                          // M2: 2^-24 を掛ける（24 bit × 2 のべきで厳密。割り算は GPU で 2.5 ULP の幅）
}
```
GLSL（330 core・ES 3.00）は同じ式を `uint`・`int seed`・`uint(int(floor(f)))`・`float(h >> 8u) * 5.9604644775390625e-8` で書く。

- **CPU**: ShaderEval.hash1 を **`Noise.hash2Unit(x, y, seed)`（pub 済み）を呼ぶ形**にする。新しい hash の実装は作らない（S8: pcg の公開は不要）。格子 → Int32 は Noise.value と同じ（範囲外は 0）。Noise.hash2Unit の `cornerUnit` は `/ 16777216.0`（Float64 の正確な割り算）で、GPU の `* 2^-24`（厳密）と同じ数になる。
- **u32 → [0,1)**: `(h >> 8) * 2^-24`。24 bit は f32 に厳密に入り、2 のべきの掛け算は丸めが入らない。**GPU と CPU の値は同じ数**（Float32 へ丸める工夫は要らない）。
- **M1: fbmTile の折り返しは整数で**。`mod(ip + k, period)`（`x - y*floor(x/y)`）は GPU の `/` が IEEE の割り算でなく、`6.0/3.0` が `1.9999999` になると結果が `period` の値になり格子の番号が 1 ずれる。GPU: `i = i32(floor(ip + k))`・`pr = i32(period)`（整数・1 以上に直した値）。**R2-M1: `((i % pr) + pr) % pr` は使わない** — GLSL 330・ES 3.00 の `%` は片方でも負だと結果が未定義（WGSL は定義済み）で、fbmTile は負の格子（uv の負側・scroll）を必ず通るので GL・WebGL2 だけ継ぎ目が出うる。負の値に `%` を掛けない形を GLSL・WGSL 同形で書く: `uint a = uint(abs(i)) % uint(pr); int r = (i < 0 && a != 0u) ? pr - int(a) : int(a);`（WGSL は `select`。`uint % uint` は両方で定義済み）。CPU: `Int32.modulo`（Noise.valueWrapped と同じ形）。期待: tile は `period` マスで継ぎ目なく閉じ、CPU と GPU が同じ格子を引く。これで `sg_mod2` の fbmTile での使用は無くなる（Scales の `sg_mod` は hash と無関係でそのまま）。
- **S3: 値段**。素直に書くと hash 1 回 = pcg 3 回・valueNoise 1 枚 = 12 回（fbm 8 枚で 96 回）。Noise.value と同じに `pcg(seed)` を 1 回・`pcg(ix + s)`・`pcg(ix+1 + s)` を行で分けると 7 回（値はビットまで同じ）。**段 2 では素直な形（hash1 を 4 隅で呼ぶ）で正しさを先に入れ**、docs/performance.md の測り方で CPU（render-all の時間）と GPU（GL・WebGL2）を前後 1 回測って、効くなら分ける（分けるために Noise へ `hashRow` のような口を足すなら engine の口が増えるので別途相談・この計画では足さない）。
- **S9**: 格子が 2^24 を超えると f32 の floor が整数を表せず GPU で格子がつぶれる（`scroll * time` の長い流れ）。§3 に書く。

## 3. hash 以外で残る差（「揺れ」の見込み）

hash がそろうと残りは f32 / f64 の差:
1. `floor(uv*scale)` の境で f32 の掛け算が 1 ulp 違うと隣の格子へ入る。**値が跳ぶのは hash1・hash2 のモザイクと sparkle の点だけ**（S4）: worley は距離の最小なので境でも連続・glints は dash がセルの縁で 0 なので連続・value noise は連続・sparkle の `cyc` の境は `sin(tt)≈0` なので明るさの差が出にくい。跳ぶ所は境の 1 画素が別の値（最大 255 の差）になる。
2. fade・mix・fbm の足し合わせの丸め: 相対 1e-6 程度。fbm 8 枚でも 1/255 を超えない見込み（実測は段 3）。
3. sin の差（Glints・Sparkle・Ripples の `sin`）: f32 の sin は大きい引数で誤差が出る（hash は替わっても残る）。
4. uv が f32 になる分。
5. 範囲外: |格子| ≥ 2^31 は CPU が 0・WGSL の `i32()` は飽和。2^24 超の格子は f32 でつぶれる（S9）。使わない範囲として docs に 1 行。

見込み: **雲（fbm）は位相が合い、差は ±1〜2/255**。

### M4: CPU の絵と GPU の絵を比べる物差し
「成分の差の最大」1 本では、モザイクの境の画素（最大 255）のせいで許す幅が 255 になり何も見なくなる。比べは **2 本立て**: ①差が N/255 を超える画素の割合が P 以下 ②最大差。場面ごとの N・P を tsv に持つ（連続の場面は N=2・P=0.1% 程度から実測で決め、hash1/hash2/sparkle の場面は P を大きく・最大差は見ない）。比べの道具そのもの（CPU と GPU の render-all の自動比較）は後の別計画。この計画の段 3 は**この物差しで game-starter の雲 1 場面を判定する**ところまで。

## 4. 影響範囲

- **コード**: engine/src/shader/ShaderEval.flix（hash1 と呼び手 ~10 か所・hash2 の 19.19・bucket の floor・fbmTile の整数の折り返し）・ShaderGen.flix（GLSL prelude の sg_hash1/2・worley・valueNoise・glints・sparkle・valueNoiseTile・fbm・Warp の seed の足し算・`fSeed` を整数のリテラルへ・`hashCoord` の bucket の floor）・ShaderGen/Wgsl.flix（同じ）・ShaderJson（fbmTile の period の floor + 1 行言う）・Noise.flix（注記だけ）。
- **注記の直し（M5）**: ShaderEval.flix:5・:1059（「byte 一致は狙わない」）・Noise.flix 冒頭の WhyNot 2 行・engine_world/src/PostStack/Internal/Waves.flix:3。
- **テスト（engine）**: engine/test/TestShader.flix — `testPreludeContent`（Hash 914099489 を新しい値へ）・prelude 抜きの本文のスナップ（seed が `5.0` → `5` に変わる分も含め全部）・⑤ Hash1 の GLSL 片・⑥ eval の範囲・⑦ `sg_hash` の出現数・ShaderEval の期待値。engine/test/TestShaderGenWgslPairs.flix（numbersIn は `747796405u` を `747796405` と数えるので両側に `u` が付けば通る。`0x5bd1e995` は `0` としか数えない（S5）ので、GLSL・WGSL とも 16 進でそろえるのを決まりにし、下の字の比べで拾う）。
- **bench**: bench/gl_parity（WgslRows.flix:58 の bucket を整数へ・hash の行・上限 1e−4 のコメント・webgpu-tolerance.tsv。**GPU の一致の行を常設で足す** — M3）。bench/hd2d_town（TownScene・StageFx）・bench/scene3d（Study）の reference・golden を更新。
- **絵が変わるもの（名前で）**: engine の preset（ShaderDoc.waterVeins・lavaVeins・demoSurface）・engine_world/src/Water3d/Internal/Spec.flix（Fbm）・テンプレートは確実に game-starter（雲）・tidepool-starter（rock.shader.json の hash1・warp した fbm・worley）・ほかは全テンプレの render-all の画素差で洗う（ノイズを使わない場面は 0 のはず）。reference/title.png・snapshot・SHA（add-template の gate）を更新。画素の差が出たら入れる前に止めて見る（`/critique-render`）。
- **shader variants / キャッシュ**: SpecKey に prelude の字は入らず、web/shader-variants.json は `materialShapes` の旗の一覧なので **prelude の変更では動かない**（レビューで確認済み）。
- **外のゲーム（独立リポジトリ）**: 同じ seed でも模様が変わる。Doc の項目は不変。**docs/migrations（次の版）へ 1 節**: 「ノイズの模様が変わる・hash の bucket は floor して整数にして足す（模様のずらしの意味は同じ）・hash2 の 2 成分目は別の seed・fbmTile の整数でない period は floor・古い hash へ戻す口は無い」。リリースノートも同じ。

## 5. 段（段ごとに緑で止める・S10 で 3〜3.5 日）

順番は**表が先**（レビューの勧め）: 段 0（期待値の表とテスト・赤）→ 段 1（CPU）→ 段 2（GPU の字）→ 段 3（実機）→ 段 4。**段 0〜2 は同じ束**（CPU と GPU が違う状態を main へ置かない）。段 3 は束を main へ入れる前に済ませる（WebGL2 の負の格子を実機で見るまで入れない）。java・make・GPU を回す担当は同時に 1 人。

**段 0: 期待値の表（0.25 日）**
- M3: 16〜32 点（負の格子・2^20 付近・seed 負・`seed ^ 0x5bd1e995`・fbm の `seed + i*13`・Sparkle の `+3/+11`）の 24 bit の値を `Noise.hash2Unit` から導いてテストに置く（今の出力の貼り付けではない・S7）。ShaderEval.valueNoise の格子点の上の値 = hash2Unit の assertEq。R2-S3: 表に **fbmTile の負の格子の 1 点**と **Warp の `seed + 91` の 1 点**を入れる。この時点で ShaderEval のテストは赤。

**段 1: CPU（0.5 日）** — ShaderEval.hash1 を hash2Unit へ・hash2 の 2 成分目・bucket の floor・fbmTile の整数の折り返し・period の floor + 1 行。確かめ: `make test-engine` を TestShader へ絞る。

**段 2: GLSL・WGSL の prelude（1 日）**
- 上の式へ書き換え。M1・M2・S1・S2。R2-M2 の `iSeed`（Ripples は `fSeed` のまま）と Warp の `+ 91` の Flix 側の足し算・R2-S1 の period の直しを ShaderEval と ShaderGen の fbmTile に。`testPreludeContent` と本文のスナップを更新。
- **GPU 無しの守り（M3・R2-M3 で形を決めた）**: 「型の名前だけ置き換えて字ごと同じ」は作れない（WGSL の `fn sg_pcg(v: u32) -> u32`・`let`・`bitcast<u32>(i32(..))`・`f32(..)`・`select`、GLSL の `uint sg_pcg(uint v)`・`uint s =`・`uint(int(..))`・`float(..)`・`?:` は置き換えでそろわない）。**(a) を採る**: hash の部分と整数の折り返し（M1 の行・R2-S2）から**演算子と数の並び**（`*` `+` `>>` `^` `%` `<` とリテラル）だけを抜いて GLSL と WGSL で比べる。TestShaderGenWgslPairs の `numbersIn` の隣に `operatorsIn` を足し、型と関数の頭は見ない（prelude の今の 2 回書きの形を崩さない。(b) の表から 2 言語へ書き出す形は大きいので採らない）。演算子の取り違えが片方だけに入るのを止める。S5 の 16 進もここで拾う。段 0 の表は ShaderEval 側を縛る。
- S3: performance.md の測り方で前後を 1 回測る（CPU の render-all・GPU は段 3 で一緒に）。

**段 3: 実機（0.75 日・java と GPU を回す担当 1 人）**
- **常設の行（M3・決め ⑧）**: bench/gl_parity に、格子点の hash の 24 bit を r・g・b へ 8 bit ずつ出す行（`floor(h*256)`・`fract(h*256)` は 2 のべきの掛け算で f32 で厳密）を足し、段 0 の表と比べる。負の格子・seed 違い・**fbmTile の負の格子 1 点（R2-M1）**を含む。GL・WebGPU・**WebGL2（1 回は実機で通す）**。webgpu-tolerance.tsv の hash 関係の許容を縮める。
- **R2-M2 の回帰**: WebGL2 で Ripples を含む場面が 1 回通る（`fSeed` を残した事の確認・int のリテラルを渡すとここで落ちる）。
- M4 の物差しで game-starter の雲（CPU の render と GPU の GpuShot）を 1 場面比べる。

**段 4: 絵・文書（1〜1.25 日）** — 全テンプレ + preset + Water3d + bench 3 つ（gl_parity・hd2d_town・scene3d）の reference・golden の見直し（`/critique-render`）・docs/shader-doc.md（hash・bucket・seed）・docs/migrations の 1 節・Noise.flix / ShaderEval.flix / Waves.flix の注記・docs/api-digest・リリースノート。

見積もり合計 約 3.5 日（0.25 + 0.5 + 1 + 0.75 + 1.25）。レビューは段 2 の式（GLSL の `uint(int(floor))`・整数の mod）と M3 の字の比べに重点。

## 6. 決まった事（人が了承済み・すべてレビューのおすすめどおり）
1. hash2 の 2 成分目は seed を別系統（`seed ^ 0x5bd1e995`）。
2. 整数でない bucket は floor（bench/gl_parity の 0.5 は整数へ）。
3. seed は prelude で int にし、Doc の Int32 を整数リテラルで渡す（上限なし）。
4. 外のゲームの模様が変わるのを了承。古い hash への切り替え（`hashMode`）は持たない。docs/migrations に 1 節。
5. seed の振り直しはテンプレの中で `/critique-render` が悪化と判断した場面だけ。振り直した seed はコミットログに残す。
6. bucket の意味は今の「ずらし」のまま（振り直しにしない・S6）。
7. fbmTile の整数でない period は floor して 1 行言う。
8. GPU の一致の行を gl_parity に常設する。

## S の取り込み（1 行ずつ）
- S1 入れる: seed を int のリテラルへ（決め 3）。上限・f32 の足し算・変換が消える。
- S2 入れる: `sg_cell` に floor を通す。整数でない値が来た時の CPU/GPU の負側の食い違いを型の外で止める。
- S3 一部: まず素直な形で入れて 1 回測り、効く時だけ行で分ける。`hashRow` の口は engine の口が増えるので足さない（相談が要る）。
- S4 入れる: §3 の 1 を直し、M4 の場面ごとの許容の材料にした。
- S5 入れる: 16 進で両側そろえる決まり + 字の比べで拾う。
- S6 入れる: 決め 6（ずらしのまま）。
- S7 入れる: 段 0 の表は hash2Unit から導く。
- S8 入れる: hash2Unit（pub 済み）だけを呼ぶ・pcg は公開しない。
- S9 入れる: §3 の 5 と docs に 1 行。
- S10 入れる: 見積もりを 3.5 日へ。
