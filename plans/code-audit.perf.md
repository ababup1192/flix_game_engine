# 性能の余地の洗い出し（audit-perf・2026-12-06・main 4436b7a28）

読むだけ・コードは変えていない。測った数は測るたびに下の「測った記録」へ足す。「疑い」は測れていない物。

## 測った記録

### A. 遊んでいる時（bench/ の PC 窓・WebGPU・FLIX_GE_NO_VSYNC=1・音なし・M 系 Mac）
台本: scratchpad/perf/bench1.sh（lock の中・trap で返す・3 本合わせて 44 秒）。

| 本 | コマンド | 結果 |
|---|---|---|
| crowd2d | `cd bench/crowd2d && make run COUNTS=6000,10000 SEARCH=grid FRAMES=200` | 6000 体 frame p50 6.33 ms（規則 3.53・submit 0.62）／10000 体 p50 12.27・p99 15.76（規則 7.66・submit 1.00）。draw call 1 |
| sprite-stress | `cd bench/sprite_stress && make run TEX=16 COUNTS=5000,20000 FRAMES=200` | 5000 個 p50 3.53 ms（submit 1.31）／20000 個 p50 13.19・p99 16.68（submit 5.34）。draw2d_calls = 個数と同じ（texture 切れ 19999・絵が 1 個ごとに替わる最悪の並び） |
| scene3d field | `cd bench/scene3d && make run SCENE=field COUNT=12000 SHAPES=16 MATS=16 MOVING=10 SHADOW=1 FRAMES=200 REPEAT=1` | p50 12.35 ms・p99 15.45（submit 10.54）。cpuPhases: split 6.71 ms・draw 3.58 ms。draw call 274（mesh 241・shadowPass 17・material 16）。staticGroup 無し（GROUP=0）の最悪形 |

### B. 起動・読み込み
台本: scratchpad/perf/start1.sh（lock の中・隠し窓 FLIX_GE_HIDDEN=1・音なし・PID を木ごと止めて ps で消えたのを確認）。
- `cd templates/<名前> && ../../bin/flix run` を打ってから最初の `FPS` 行（= ループが回って 1 秒）までの実時間: rpg-starter 12 s・13 s / hd2d-starter 13 s・12 s（2 回ずつ・build 済みの 2 回目以降）。1 秒は FPS 行を待つ分なので、起動〜最初のコマは約 11〜12 s（型検査の通り直し＋ java 起動を含む。ゲームの init 区間だけの数ではない）。
- 起動後の定常: rpg-starter は隠し窓・vsync 切りで 1500 fps（間隔 avg 0.4〜0.9 ms）・hd2d-starter は 130〜300 fps（間隔 avg 4.43 ms・p99 16.8 ms）。1 コマの重さは余裕あり。
- `flix run` ごとに Maven 依存の解決（`Resolving Maven dependencies... Running Maven dependency resolver`）と fge-gl jar の Cached 確認が毎回走る（ログ冒頭）。この区間の時間は未測（疑い）。

### C. 型検査とテストの時間（lock の中・`/usr/bin/time -l make <t>`・台本 scratchpad/perf/test1.sh）
| 対象 | 実時間 | user CPU | 最大メモリ | テスト本文の合計 |
|---|---|---|---|---|
| make check（ルート） | 5.79 s | 25.0 s | 7.13 GB | — |
| test-engine | 10.57 s | 65.5 s | 3.62 GB | 1731 本・遅い順 310 ms（TestLoadProgress の polling）・169 ms |
| test-engine_world | 18.59 s | 90.7 s | 7.93 GB | 2162 本・遅い順 300 ms・219 ms（TestPostStack の CPU 歪み） |
| test-engine_tools | 13.41 s | 54.7 s | 3.48 GB | 438 本・遅い順 309 ms・116 ms |
| test-render_gl | 42.99 s | 155.7 s | 8.47 GB | 1276 本・合計 7.9 s（遅い順 348 ms GpuOffscreen・310 ms） |
前の測り（10.6 s/4.07 GB・19.2 s/7.52 GB・12.8 s/3.72 GB・43.0 s/8.73 GB・check 5.8 s）と一致。**テストの中身はどれも 1 本 350 ms 以下で、実時間の大半はテスト本体ではなく型検査と codegen**（render_gl は本体の合計 7.9 s／実時間 43 s）。
- ルート `bin/flix check --top`（台本 top1.sh）: 全体 elapsed 約 2.8 s。重い def の最上位は Flix 標準の `Fixpoint3.Solver.runWithStratification` 244 ms・次いで `LwjglLayer.withGl` 187 ms（Typer・44 MB）・`Render3d.fresh` 114 ms・`litProgramOfVariant` 112 ms。100 ms 超は 6 本だけで、§14 の型の直しで効く形の大物（1 本 秒単位）は今は無い。

### C 続き. テストの実時間の内訳（lock の中・台本 phase.sh・pair.sh・pair3.sh・top2.sh・top3.sh）
- 層の中で直に `bin/flix <c>`: render_gl は check 3.18 s・build 5.91 s（12.7 GB）・test 36.1 s ／ engine_world は check 2.35 s・build 4.61 s・test 11.9 s ／ engine_tools は test 6.7 s。
- **`make test-<層>` は `flix test` 直より約 6.5 s 遅い**: engine_tools は make 13.0 / 13.3 s・同じ `with-sample-tests . flix test` を直に流すと 6.50〜6.72 s（最小の Makefile 越しでも 6.67 s なので make や環境のせいではない）。`ps` を 1 秒ごとに見ると、最初の約 6 s は `sync-layers`（`test-%` の前提。`bin/link-tree.sh` が 3 層 × engine/src などのファイルごとに find・sed・ln を回して `.layers/` を `rm -rf` から張り直す）で、その後に flix が起きる。変わっていなくても毎回払う。
- **render_gl の `flix test` の実行区間 27.2 s のうち 4 本で 19.1 s**: `Render3d.TestGlslEsKeywords.testNoShaderUsesWordsReservedInGlslEs300` 8.3 s・`TestShaderLibrary.testMaterialPartInTemplateEqualsDirectPrint` 4.1 s・`TestShaderDump.testEveryGlslUniformIsInTheHandleTable` 3.7 s・`TestWgslDawn.testEveryGeneratedWgslCompilesOnDawn` 3.0 s（他の 1272 本は合計 約 8 s）。前の 3 本は全部の版の GLSL（`TestGlslEsKeywords.sources`: 版 × 5 本 + material の 16 通り + 版ごとの fragment）を各自で組み直して舐める。同じ字を共有していない（疑い: 組み直しが大半。共有後の数は未測）。
- engine の実行区間 4.4 s のうち `TestFrameAllocBits.testPenetrationBits` が 1.7 s（他は 1 本 0.31 s 以下）。engine_world は実行 3.4 s・engine_tools は 1.5 s で、テスト本文はどちらも軽い。
- `build --top`（render_gl・engine_world・`flix test --top` も）で重い物の上位は Flix 標準（`RedBlackTree.balanceBlack` 425 ms・`Assert.assertEq` 380 ms・`parMapWithKey`・`Fixpoint3` 258 ms）。engine 側の def は `drawColorRows` 181 ms・`withGl` 178 ms・`buildSceneList` 166 ms・`stepsOf` 155 ms が最大で、§14 の「秒単位」の大物は残っていない。`assertEq` の Monomorph 380 ms は呼び先の型が多いテスト側の形（疑い・未調査）。

### D. §7（残っている二乗）の今（`bin/fge refactor usages --callers` を lock の中で）
- `UiHierarchy.childrenOf`: すでに `Sort.sortStableBy`（キーを 1 回だけ作る・安定）に替わっている。§7 の「`List.sortBy` で最悪二乗・要相談」は古い。呼び手は `UiMenu.itemIds` の 1 か所だけ。ただし 1 回の呼び出しが `parents` 全体の `foldLeftWithKey` なので、親の数 × 全 entity は残る（UI の行数が数百を超えるなら）。実測なし（疑い）。
- `TileLayer.sourceIdAt`: 呼び手は `isWall` 1 つ（「呼び出し元ゼロ」は古い）。`isWall` の外の呼び手は未確認。
- `UiExtract.measureTexts`: 呼び手 2（`UiFocus.layoutRectsWith`・`UiRender.itemsWith`）。毎コマの全文計測の疑いは実測していない。
- `Shadow.rimBlocked`: 呼び手は `Shadow.rimOfEdge` だけ（§7 の通りテストだけの経路か未確認）。
- ループの中の `memberOf`/`nth` の約 16 件は数え直していない（機械で数える物が無い）。

## 表（効く順・測った物を先・疑いは最後）

| # | 場所 | 何が悪いか | 根拠の数（コマンド） | 直す手間（実時間） | 効き目 |
|---|---|---|---|---|---|
| 1 | Makefile `sync-layers`（`test-render_gl/engine_world/engine_tools`・`make test` の前提）と `bin/link-tree.sh` | 変わっていなくても毎回 `.layers/` を `rm -rf` して、ファイルごとに find・sed・ln で張り直す | `make test-engine_tools` 13.0 / 13.3 s ↔ 同じコマンドを `.layers/engine_tools` で直に 6.50〜6.72 s。`ps` を毎秒見て最初の約 6 s が link-tree（pair.sh・pair2.sh・pair3.sh） | 1〜2 h（`sync-root-src-missing` と同じ「足りない物だけ張る・先の無い物だけ消す」に。変更を見る印は find -newer か本数の比べ） | 層のテスト 1 回ごとに約 6.5 s 減（tools 13→約 7 s・world 18.6→約 12 s・render_gl 43→約 36 s）。`make check`・`make test` の前提にも効く |
| 2 | render_gl/test の GLSL 全版を舐める 4 本（`TestGlslEsKeywords`・`TestShaderLibrary`・`TestShaderDump`・`TestWgslDawn`） | 全版の GLSL/WGSL を各テストが組み直す・正規表現で舐める | `flix test`（render_gl）実行 27.2 s のうち 8.3 + 4.1 + 3.7 + 3.0 = 19.1 s（`flix test --top` 台本 top3.sh と `.test-logs/layers_render_gl.log` の PASS 行） | 2〜3 h（組んだ字を 1 つの def で共有して各テストへ渡す形・ゲートに残す物と速い検査に分ける） | `test-render_gl` 約 43 s → 28〜33 s の見込み（共有後は未測）。render_gl を直すたびに効く |
| 3 | engine/test/TestFrameAllocBits `testPenetrationBits` | 1 本で engine のテスト実行 4.4 s のうち 1.7 s | `.test-logs/engine.log` の PASS 行（他は 0.31 s 以下） | 0.5 h | `test-engine` 約 1.5 s 減 |
| 4 | `bin/flix run`（ゲームの起動） | 毎回 Maven 依存の解決と fge-gl jar の確認が走る | `templates/{rpg,hd2d}-starter` で `flix run` から最初の FPS 行まで 12〜13 s（4 回）。うち依存解決の分は未測 | 測りに 0.5 h（疑い） | 不明（最大でも起動の数秒） |
| 5 | `Scene3d` 動かない物を `instances` に 12,000 個並べた最悪形（ゲーム側の書き方） | 計画（split 6.71 ms）と draw 3.58 ms で 1 コマ 12.35 ms | `cd bench/scene3d && make run SCENE=field COUNT=12000 SHAPES=16 MATS=16 MOVING=10 SHADOW=1 FRAMES=200`（`GROUP=1` との比べは未測） | 0（§12 の `staticGroup` の案内が既にある） | 既知。engine の穴ではない |
| 6 | docs/performance.md §7 | 古い記述が残る（`childrenOf` は sortStableBy に替わり呼び手 1・`sourceIdAt` は呼び手あり） | `bin/fge refactor usages UiHierarchy.childrenOf --callers` ほか | 0.3 h | 次の人が直し済みの所を調べ直さない |
| 7 | `UiExtract.measureTexts`（毎コマ全テキストを再計測・呼び手 `UiRender.itemsWith`・`UiFocus.layoutRectsWith`） | §7 に「二乗でなく係数」と既にある | 実測なし（疑い） | 測り 1 h | UI の行が多いゲームで効く可能性 |

遊んでいる時は、使った 3 本のベンチと 2 本のテンプレートに engine 側の悪い物は出なかった: rpg-starter は隠し窓 vsync 切りで 1500 fps・crowd2d 10,000 体 12.3 ms・sprite 20,000 個 13.2 ms（draw call 20,000 は絵 16 種が交互に来る最悪の並びで設計通り）。

### 表に載せなかった小さい物
- ルート `flix check --top` に 100 ms 超の def が 6 本だけ（`runWithStratification` 244 ms は Flix 標準・`withGl` 187 ms・`Render3d.fresh` 114 ms・`litProgramOfVariant` 112 ms）。直す価値のある型検査の大物は無い。
- hd2d-starter の起動後 600 コマ: 間隔 p99 16.8 ms・2 回以上 submit したコマ 1/602（最大 5 回）。シェーダーの組み立てと見て、既存の hitch の道具（`make debug`）で見る物。
- `testNoShaderUsesWordsReservedInGlslEs300` の 8.3 s は正規表現 `\w+` で全版の字を舐める分も含みそう（未分離）。
- 区画 LOD の島は段 E で済みなので測り直していない。

## refactor で引いた回数と grep
- refactor: search（`--cached`）9 回・show（`--cached`）6 回・usages（lock の中）4 本（1 台本）。grep を .flix に使った所は 0（`grep` は docs・Makefile・ログ・.md だけ）。
