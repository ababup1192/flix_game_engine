# layer-split スパイク: 3 案を小さな模型で試した結果（12-06・engine のソースは読むだけ・触っていない）

模型は `~/cmp/layer_spike/`（git 管理外）。同じ中身（7 役・21 ファイル・143 行: math・shading・scene・render_core・backend・app・devtools。
scene→shading の材質の鍵、backend→render_core、app→backend、devtools→app）を 3 通りに置いた。台本は `tools/gen.py`（置き直し）・`apply.py`（同じ直しを 3 案へ当てる）・
`sync.py`（案 A・C' の `.layers/` 束ね。engine の `make sync-layers`＋`bin/link-tree.sh` の写し）・`check.sh`・`lint_b.py`（案 B の向き検査）。
Flix は engine の `bin/flix`（0.80.0）で `check`。

- **A**: 7 package（役ごと。各 package の flix.toml・`.layers/<役>/` に下の閉包のソースを symlink で束ねて check）
- **C'**: 3 package（contract = math・shading・scene・render_core のフォルダ / backend / top = app・devtools のフォルダ）
- **B**: 1 package・`src/<役>/` のフォルダ＋`layers.json`（ファイル→役・役の順・問い→役）＋`lint_b.py`（`Mod.` の参照を見て下→上を止める）

## 1. 3 案 × 5 題

「確かめた範囲」= 直した後に、型検査が通る事を言うために流す必要があった package の数。check の秒は 1 回 1.4〜1.5 秒で**全案同じ**
（模型が小さく JVM の起動で決まる。差は秒でなく範囲と手数で見る。4 節で本物の engine へ当てた）。

| 題 | 案 | 開いたファイル | 触った役 | 確かめた範囲 | check 秒（範囲の合計） | 迷い・手数 |
|---|---|---|---|---|---|---|
| 1 表現: 光の式 rim＋材質に sheen | A | 5 | 2（shading・scene） | 6 / 7 package（shading と上全部） | 1.4×6 = 8.4 s | 「光の式」は shading で一意。**材質の欄は scene・鍵の欄は shading と 2 package にまたがる**（Material と ShaderSpec の 2 つが対）。 |
| | C' | 5 | 1 package（2 フォルダ） | 3 / 3 | 1.4×3 = 4.2 s | contract の中の 2 フォルダ。package を跨がず 1 回で通る。 |
| | B | 5 | 2 フォルダ | 1 / 1（＋lint） | 1.4 s | フォルダ名で shading と分かる。2 フォルダ編集は A と同じ。 |
| 2 性能: draw call をまとめる（render_core の中だけ） | A | 3（Batch 新規） | 1 | 4 / 7（render_core と上 3 つ） | 1.4×4 = 5.6 s | 一意。直しは 1 package で閉じるが、上の 3 つの closure に入るので再 check。 |
| | C' | 3 | 1 | 3 / 3 | 4.2 s | 一意（contract/render_core）。 |
| | B | 4（＋layers.json に新ファイルを登録） | 1 | 1 | 1.4 s | **新ファイルは manifest へ登録しないと lint が止まる**（+1 手）。 |
| 3 開発道具: 止めた画面へ 1 機能 | A | 3 | 1（devtools） | 1 / 7（最上位なので他へ波及しない） | 1.4 s | 一意。最上位の直しが最も安い。 |
| | C' | 3 | 1 | 1 / 3（top） | 1.4 s | top に app と devtools が同居。top の check は app の test も流す。 |
| | B | 3 | 1 | 1 | 1.4 s | 一意。 |
| 4 テスト補助 `Vec2.approxEq` → `Testkit` | A | 5（Testkit 新規・Vec2・test 3） | 3 役＋testkit | 7 / 7（全 package の test の木へ testkit を張るので） | 1.4×7 = 9.8 s | **新しい置き場の決めが要る**: 各役の `.layers/<役>/test/` へ testkit を張る手（sync に 1 行）。testkit は package にせず「test の木へ張る src」とした。 |
| | C' | 5 | 3 フォルダ＋testkit | 3 / 3 | 4.2 s | 同上の張りが 3 package 分。 |
| | B | 6（＋layers.json） | 3 フォルダ＋testkit | 1 | 1.4 s | `test/testkit/` を置くだけで全部の test から見える。 |
| 5a 逆向き: scene→render_core を書く | A | 1 | 1 | scene の check で**コンパイルで止まる**（`Undefined name 'RenderList.build'`）。**ただし上の render_core の check は通る**（render_core の木は scene と自分の両方を持つので解ける）。止めるのは「直した役自身の check」。 | | 直した役を check しない運用だと見逃す。 |
| | C' | 1 | 1 | **止まらない**（同じ contract の中） | | |
| | B | 1 | 1 | **lint で止まる**（`src/scene/Scene.flix(scene) -> RenderList(render_core)`）。コンパイルは通る。 | | lint を門に入れないと止まらない。 |
| 5b 逆向き: app→devtools（engine で一番多い 92 件の型） | A | 1 | 1 | **コンパイルで止まる**（`Undefined type 'Halt.View'`） | | |
| | C' | 1 | 1 | **止まらない**（top の中） | | app と devtools を別 package にすれば止まるが、4 package 目が要る。 |
| | B | 1 | 1 | **lint で止まる** | | |

「どこを開くか一意か」: 3 案とも、**問いが 1 つの役に収まる題（2・3）は一意**。題 1・4 のように役をまたぐ題は A でも B でも同じだけ迷う（またぐ事自体は package の分け方で消えない）。
B は `layers.json` の `questions`（「性能が悪い → render_core」のような 1 行）で、フォルダを開く前に答えを引けた。A は package 名が同じ答え。

## 2. Flix の package で実際にぶつかった制約（模型で再現したもの）

1. **同じ名前の mod を 2 つのファイルに書くと止まる**: `>> Duplicate module: 'Material'.`（0.80。同じ `mod X {` を 2 ファイルに書いたとき）。
   `mod Vec2.Ext` のように**別名（子の mod）なら別ファイルに置ける**。Render3d の 71 ファイルは子の mod だから通っている。
   **→ 計画の「同名 mod の def だけを別の役のファイルへ移す」（Scene3d の 4 def を shading へ）は、別の役どころか同じ package の中でも書けない**。移すなら mod 名が変わる。
2. **下の役の木に、上の役のファイルは無い**: 上の役に置いた `Material.dim` を scene から呼ぶと `Undefined name 'Material.dim'`（A の scene の check）。当たり前だが、1 の理由で逃げ道が無い。
3. **fpkg を lib/ に置いて依存にしても、素の名前で届かない**: `lib/math.fpkg` を置いた shading で `Vec3.V3` が `Undefined type 'Vec3.V3'`（Makefile 36〜38 行の WhyNot の再現）。
   `math::Vec3.V3` は構文として通らず、engine が使う `use flix_engine_core::X` の形でしか届かない。**→ 閉包のソースを毎回組み直すしかない**。
4. flix.toml の `[package]` は `version`・`repository`・`flix` だけ（`name` 等は `not allowed`）。A の package ごとの toml は 3 行で済むが、7 本ある。
5. `@Test` は `Unit \ Assert` を返す（`Bool` を返すと `Unexpected return type 'Bool' for entry point function`）。模型の都合で engine には関係なし。
6. A・C' の逆向きは「直した役自身の check」でしか落ちない（上の役の木には両方が入る）。**全部の役を check しないと逆向きを見逃す**。

## 3. 人の軸に合う案（所見）

- 「性能が悪いならここ・表現を強化するならここ」が**一意に言える事**は 3 案とも同じだった（役がフォルダか package かの違いで、どれも `render_core`・`shading` の 1 語に着く）。
  package にして得るのは「直す役の check が小さい・逆向きがコンパイルで止まる」だけで、A でもその効きは 5a で**直した役を check したときだけ**。
- **「直しやすさ」は B が最も良い**: 5 題すべて check 1 回 1 package。A は題 1・2・4 で 4〜7 package を流す（上の役の閉包に入るため）。
  B の欠点は「新ファイルを manifest へ登録する手」（題 2・4 で +1 ファイル）と、向きを守るのが lint 次第である事。lint は 40 行の台本で書け、`Mod.` の参照だけを見る簡単な物で 5a・5b を止めた。
- **C'** は package の跨ぎが少なく手数は B 並みだが、**境の内側の逆向き（5a・5b）が止まらない**。境を renderer / tools に置くなら、その外の向きは B の lint が要る。
  つまり C' は B の lint を含んだ上で package を足す案で、足した分で得るのは「renderer の check が小さい」ことだけ。
- 推し: **B（package は今のまま・manifest＋lint）を先にやり、package は「効きが数で出た所」だけ後から足す**（C' への道が残る）。根拠: 人の軸（一意に開ける・直しやすい）は B で全部足り、
  A は固定費（4 節）が 2.6 倍になるのに、題 1〜5 で B より良かった所が無い（5b の「コンパイルで止まる」のみ。lint で代わる）。
  足すなら devtools（最上位で閉包が重く、他へ波及しない）か renderer の境だけで、題 3 のように「最上位の直し」は package でも波及が無いので効きが薄い。
- 注意: lint の弱点を 2 つ。(1) `Mod.` で引く参照だけ見る（`use Mod.{a}` の取り込みは別に見る必要。engine 本体は use を多用する）。(2) manifest は mod 名でなくファイル名の鍵なので、1 つの mod を複数ファイルに分けた子の mod（`Render3d.GlRows` 等）は**ファイル単位で役を振る**。

## 4. 外へ広げる見積もり（案 A の固定費 = package の数 × 閉包のソース行）

本物の engine 1 本の実測（lock の下・1 回）: `make test-engine_tools`（閉包 38.2k 行・438 test・成功）= **13.2 秒（wall）・CPU 52.9 秒（user）+ sys 5.6 秒・ピーク RAM 4.0 GB**
（`/usr/bin/time -l`。test の実行は 1.6 秒だけで、残りが型検査とコード生成）。→ 1k 行あたり約 0.35 秒（wall）・1.4 CPU 秒。

| 案 | package 数 | `make test` の型検査の総量（src の行・plan の第 2 版 / 棚卸しの数） | 今との比 | 1 本の最大の閉包 | 直列の wall の見込み（0.35 s/千行） | CPU の見込み（1.4 s/千行） |
|---|---|---|---|---|---|---|
| 今 | 4 | 約 198k | 1.0 | 約 68k（約 24 秒・RAM 4 GB 級） | 約 69 秒 | 約 277 秒 |
| B | 4（変わらない） | 約 198k | 1.0 | 約 68k | 約 69 秒 | 約 277 秒 |
| C' | 4（本体・renderer・cpu・devtools） | 約 250k | 1.26 | 約 79k | 約 88 秒 | 約 350 秒 |
| A'（14 役） | 14 | 約 517k | 2.6 | 約 79k | 約 181 秒 | 約 724 秒 |
| A（17 役） | 17 | 約 678k | 3.4 | 約 79k | 約 237 秒 | 約 949 秒 |

- **JOBS=8 でも CPU の総量は変わらない**: A' は今の 2.6 倍の CPU 秒（約 +450 秒）を食う。1 本 4 GB 級の JVM が 8 本並ぶと 32 GB 級＝「重い処理は同時に 1 人」の決まりに当たり、並列で稼げる秒は RAM が頭打ちにする。
- ディスク: `build/` は閉包に比例（1.2 MB/千行・plan の見込み）。A' で約 +400 MB（今 .layers 3 本で 191 MB）。
- 模型で見えた**手数の固定費**（行数と別）: 案 A は 7 package で `flix.toml` 7 本・`.layers/<役>/` の束ね 7 組・`layers.json` の依存表 1 枚（engine の Makefile 36〜38 行・`sync-layers`・`LAYER_PKGS` の一般化に当たる）。
  題 4 のように **testkit の張り先が全 package に増える**（案 A は 7 本・本物の A' は 14 本）。B は `layers.json` 1 枚＋lint 1 本。
- 模型の check 秒（1.4 秒）が全案同じだったのは、模型が小さく JVM の起動が支配的だから。本物では 1k 行で 0.35 秒かかるので、A で題 1・2 のように「上の役 4〜6 本を再 check」すると
  本物の閉包（約 30〜80k 行）で **1 回の直しの確かめが約 10〜25 秒 × 4〜6 本**になる見込み（B は 1 本・今と同じ）。

## 5. 判断に使うときの制限

- 模型は 143 行。型の複雑さ・effect・Java 呼び出しは無い。**参照の数・逆向きの数**（engine は 13 組以上あると review1 M1）は再現していない。
- 「開いたファイル」は変えた物の数で、探した物の数は数えていない（模型が小さく、どれも最初の 1 回で見つかった）。
- B の lint は `Mod.` の参照だけ。engine の `use` と別名・型の参照を取り込む作りは未検証（段 0 の辺を数える台本と同じ道具で足せる）。
