# noise-int-hash レビュー 2（opus・読むだけ）

対象: plans/noise-int-hash.md 第 2 版。ShaderGen.flix（fSeed・fieldExpr の 728〜817 行）・Wgsl.flix・WgslRows.flix・templates・bench の bucket と period の実使用をソースで確かめた。

## 点数: 86 / 100 — 下の M1〜M3 を計画へ入れれば実装に進めてよい（どれも計画の数行の直しで、段の切り方と見積もりは変えなくてよい）

## レビュー 1 の M が直ったか

| | 判定 | 根拠 |
|---|---|---|
| M1 tile の整数の折り返し | 方向は直った・**式に新しい穴**（下 M1） | GLSL の `%` は負の数で未定義 |
| M2 `* 2^-24` | 直った | WGSL・GLSL の式とも掛け算。numbersIn は `5.9604644775390625e-8` の指数を読む（testNumbersSkipNamesAndReadExponents の形） |
| M3 期待値の表・字の比べ・常設の行 | 表と常設の行は良い・**字の比べは書いた形では作れない**（下 M3） | |
| M4 物差し 2 本立て | 直った | N・P は段 3 の実測で決める、で足りる |
| M5 棚卸し | 直った | Waves の WhyNot・gl_parity の bucket 0.5・preset・Water3d・bench・migrations が入った |

## 必須（M）

**M1. 整数の折り返しの `((i % pr) + pr) % pr` は GLSL で負の i の時に未定義。**
GLSL 330 core・ES 3.00 とも `%` は「片方でも負なら結果は未定義」（WGSL は 0 向きで定義済み）。fbmTile は負の格子（uv の負側・scroll）で必ず通るので、GL・WebGL2 だけ継ぎ目が出うる。
直し: 負の値に `%` を掛けない形にし、GLSL・WGSL とも同じ形で書く（M3 の字の比べにも効く）:
`uint a = uint(abs(i)) % uint(pr); int r = (i < 0 && a != 0u) ? pr - int(a) : int(a);`（WGSL は `select`）。
`uint % uint` は両方で定義済み。CPU は Int32.modulo のまま（同じ値）。段 3 の常設の行に「負の格子の tile」を 1 点入れる。

**M2. seed を int にすると、Ripples と GLSL ES が壊れる。int にする呼び手を名前で決める。**
- `fSeed` は Ripples（ShaderGen.flix:792 → `sg_ripples(..., float seed)`・seed は `sin(... + seed)` の位相）にも使われている。fSeed を整数のリテラルにすると、**GLSL ES 3.00（WebGL2）は暗黙の int→float を許さないのでコンパイルが落ちる**（desktop の 330 と WGSL の abstract int は通るので、GL と WebGPU の試験では気づかない）。
- 直し: `fSeed`（float のリテラル）は Ripples に残し、hash を使う 7 つ（worley・fbm・fbmTile・warp・glints・sparkle・hash1/hash2）にだけ新しい `iSeed` を使う。計画 §1 の seed の項と §4 のコードの行にこの区別を書く。
- Warp の `fSeed(wp#seed) + " + 91.0"`（ShaderGen.flix:749）は字の足し算。int にした時、`" + 91"` の字を残すと WGSL では `seed + 91` がリテラルどうしの const-expression になり、seed が i32 の上端の近くだと**シェーダーの作成が失敗する**（実行時の折り返しにならない）。`+ 91` は Flix の Int32 で足してから 1 つのリテラルにする（CPU の Int32 と同じ折り返し）。prelude の中の `seed + i*13`・`+3`・`+7`・`+11` は実行時の値なので折り返しで良い。
- `-2147483648`（Int32.min）は GLSL では `2147483648` が int に入らずコンパイルエラーになる。`iSeed` は Int32.min だけ `(-2147483647 - 1)` と出す。

**M3. 「型の名前だけ置き換えて字ごと同じ」は、今の書き方の差では作れない。比べる物を決める。**
WGSL は `fn sg_pcg(v: u32) -> u32`・`let s =`・`bitcast<u32>(i32(floor(f)))`・`f32(...)`・`select(...)`、GLSL は `uint sg_pcg(uint v)`・`uint s =`・`uint(int(floor(f)))`・`float(...)`・`?:` で、名前の置き換えでは頭の行・変換・選びがそろわない。実装者が正規化の仕組みを作り込むか、比べを緩めて黙って落とす事になる。
直し（どちらか 1 つに決めて計画へ）: (a) hash の部分から**演算子と数の並び**（`*` `+` `>>` `^` `%` `<` とリテラル）だけを抜いて比べる（numbersIn の隣に `operatorsIn` を足す・型と関数の頭は見ない）。(b) hash の部分の GLSL と WGSL を、Flix の小さな表（1 行ずつの式の組）から 2 つの言語へ書き出し、prelude はそれを差し込む（2 回書きが無くなる）。おすすめは (a)（小さい・prelude の今の 2 回書きの形を崩さない）。

## 任意（S）

- **S1. period の floor と「1 以上」は読み込み（ShaderJson）だけでなく使う所でも。** bench/gl_parity（WgslRows.flix:42）・bench/hd2d_town（TownScene.flix:518）・Water3d・preset は ShaderDoc を Flix で直に組み、ShaderJson を通らない。CPU の `Int32.modulo(x, 0)` は 0 で割って止まる（GPU は未定義の値）。ShaderEval と ShaderGen の fbmTile で `max(1, floor(period))` を通す（言うのは読み込みの 1 行のまま）。
- **S2.** 字の比べ（M3）の範囲は hash だけでなく、整数の折り返し（M1）の行も入れる。
- **S3.** 段 0 の表に `fbmTile` の負の格子の 1 点（M1）と、Warp の `seed + 91` の 1 点を入れる。

## 未確認 5 つのうち潰した物

| 項目 | 結果 |
|---|---|
| Warp の seed | **潰した**: CPU（ShaderEval.evalNode の Node.Warp）・GPU（ShaderGen.flix:748-749）とも `fbm(.., 3, seed)` と `fbm(.., 3, seed + 91)`。hash に入るのは整数。計画 §1 の「要確認」を消してよい（M2 の `+ 91` の字の直しだけ残る） |
| bucket の実使用 | **潰した**: templates・bench・engine_world・agents-pack の .flix / .json で bucket を書いているのは bench/gl_parity/src/WgslRows.flix:58（0.5）だけ（retro3d-horror の layout.json の "bucket-1" は小物の名前）。engine/test/TestShader.flix の例は `floor(uTime*0.5)` の整数。`usages --label bucket` での洗いは不要 |
| GLSL 整数 mod の実機 | **実装前に潰した**: 実機を待たず仕様で未定義（M1）。`uint % uint` の形にすれば実機の確かめは段 3 の常設の行の 1 点で足りる |
| WebGL2 の負の格子 | 仕様上は `uint(int)` がビットを保ち highp int も宣言済み。残りは実機（段 3）のみ。ただし M2 の暗黙の変換は仕様で落ちるので先に直す |
| S3 の値段・M4 の N と P | 測る物なので実装後（段 2・段 3）で良い |

## 段と見積もり

段 0〜4 の順番・束の切り方は良い。見積もり 3.5 日は妥当。M1〜M3 の分（iSeed の分け・operatorsIn）は段 2 の 1 日に収まる。段 3 では WebGL2 で「Ripples を含む場面」が通る事も 1 回見る（M2 の回帰）。

## 実装に進めるか

M1〜M3 を計画へ書き足せば進めてよい。人に聞く新しい決め事は無い（M3 の (a)/(b) は実装の形なので計画の担当が決めてよい）。
