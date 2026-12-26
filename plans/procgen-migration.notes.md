# 生成の仕組みを FlixGE へ移す計画の下調べ

2026-12-26。宣言の索引は 2026-12-23 の物（その後に直した .flix は 0 本）。実装はまだしていない。

## 今ある口（refactor で引いて確かめた物）

| 見本でしていること | 今ある口 | 場所 |
|---|---|---|
| 頂点の列からメッシュを作る（崖・石積み・丘・立方体の地形） | `Mesh3d.fromArrays`・`fromPolygons`・`fromTexturedPolygons`・`withUvs`・`mapVertexColors` | src/engine/scene3d/Mesh3d.flix |
| 計算で塗った模様を貼る | `App.withGeneratedTextures`（key が同じ間は GPU へ上げ直さない） | src/engine_world/App.flix:326 |
| 草・葉・小物を大量に置く | `MultiMesh3d.build`・`withColors`・`buildParts` | src/engine/scene3d/MultiMesh3d.flix |
| 草と葉の揺れ・抜き・裏から透ける光 | `Scene3d.withWind`・`withAlphaCutoff`・`withThinSheet` | src/engine/scene3d/Scene3d.flix |
| 立つ板のドット絵 | `Scene3d.billboard` | 同上 |
| PS1 風（色の丸め・ディザ・頂点の揺れ・uv のゆがみ） | `Scene3d.PsxLook`・`psxPreset` | 同上 |
| 粗い画素で描いて広げる | `Scene3d.Resolution.Design` | 同上 |
| 塗り分けの影 | `LightModel3d…Toon`・`ToonSteps` | src/engine/scene3d/LightModel3d.flix |
| にじみ・色の仕上げ・ぼかし・霧・光の筋・AO・CRT | `PostStack.with*` | src/engine_world/PostStack.flix |
| 上に無い画面の仕上げ（色数の丸め・輪郭線） | `PostStack.withCustom`（自分の Spec を挟む） | 同上 |
| 2D の壁や水のつなぎ目 | `DualGrid`・`Terrain.fromRows`（docs/dual-grid.md） | src/engine_world/ |
| ノイズと格子の hash | `Noise.fbm`・`hash2`・`hash2Unit` | src/engine/core/Noise.flix |
| 歩く体と壁の当たり | `CharacterBody3d.moveAndSlide`・`CollisionWorld3d.build`（箱の列） | src/engine_world・src/engine/scene3d |
| 部屋の配置と通路 | プラグイン `roguelike-kit`（`Plugin.RoguelikeKit`・`Plugin.Corridor`） | plugins/ |
| 回転体・曲がる管 | プラグイン `profile-mesh`・`spline-sweep` | plugins/ |
| 水面 | プラグイン `water-surface`・`water-kit`、コアの `Water3d` | plugins/・src/engine_world |

## 無い物（検索で 0 件か、文書に無いと書いてある物）

- 当たり判定の三角形・高さ場（`CollisionShape3d` は箱・球・カプセルだけ。歩く体の壁は箱だけ）
- 1 つの材質で絵の枚数を多く持つテクスチャ配列（未確認。atlas なら今の口で足りる）
- 生成した間取り（Plan）を扱う型、到達できるかの確認、立ち位置選び
- 骨組みからドット絵を作る口（絵は `ImageData` を作れば `withGeneratedTextures` で渡せる）

## 前の返答の訂正

以前「ボクセル・高さ→メッシュ・粗いドット仕上げ・エルデンリング風の草や光は本体の拡張が要りそう」と答えた。
口の一覧を見る限り、**見た目の側は拡張なしで組める見込み**。

さらに「坂の当たり判定は拡張の相談が要る」も誤り。`CharacterBody3d.moveAndSlide` は傾けた箱を坂として歩ける
（既定 45° まで・段差も上る。docs/scene3d.md「一人称で歩く」）。三角形の当たりは無いが、丘は升ごとに傾けた箱で近づけられる見込みで、継ぎ目を歩けるかは未確認。

速さと Web 版での動作は、まだ測っていない。

## 追加で引いた物（2026-12-26）

- `GridSearch.reachable`・`distances` は `canEnter`（入れる升か）だけを受ける。段差のような「どこから来たか」は扱えない
- `Scene3dCheck.check`（見えない壁・通り抜ける柵・抜け穴）は `show Scene3dCheck.check` で引ける（`search Scene3dCheck` は 0 件）。1 階分だけを見て、`MultiMesh3d` は対象外
- 経路探索（A*・NavGrid）・Voxel は検索で 0 件
- `LoadProgress.parMapWithProgress`（src/engine/platform/LoadProgress.flix:166）は起動時に並列で作り、ウィンドウも応答する。ブラウザで並列になるかは未確認
- 1 回目のレビューは 70 点（procgen-migration.review1.md）。指摘 13 件を 2 版に反映
- 2 回目のレビューは 81 点（procgen-migration.review2.md）。残った指摘を 3 版に反映。3 版の採点と、型の案のコンパイルはしていない

## 段階 0 の引き継ぎ（2026-12-26）

- ゲームは `~/flix-games/ruins-bench`（未コミット）。結果の表は procgen-migration.md の段階 0。
- 起動時の 1 行 `[ruins] … layoutMs= placeMs= meshMs= … hash=` が測定値。ブラウザでも `println` と `System.nanoTime` が動く。
- 純粋な式はコンパイラが測る区間の外へ動かし、0.0 ms になる。`Stopwatch.timed` に IO の関数として渡す（`Level.opaque`）。
- 起動時間は、前面の頁かヘッドレスの Chrome で測る。隠れたタブの値は使わない。
- 石は「大きい順に置き、重み付きの境目で切る」計算（`src/Masonry.flix`）1 つで、壁・床・壁の上・奥の岩を全部作れた。プラグインの型を考える時の材料になる。
- 残り: デスクトップの 1 コマ、e2e の flow（テンプレートの場所名のまま・流していない）、`AGENTS.local.md` の画風、BGM の宣言。

## ブラウザの軽量化と scatter の引き継ぎ（2026-12-26）

- ブラウザの内訳は `bin/fge web-perf … --settle 0.1 --sample 5 --profile <file>` で起動の区間を取り、`classes.names`（wasm の name section）で番号を名前に直すと読める。
- 画素や頂点ごとに noise・Option・List を作らない。先に表を作って引く。
- 手元のプラグインをゲームへ入れるには `<engine>/bin/fge plugin add <名前> --example --engine <engine>`。
- エンジンの `Mesh3d.computeTangents` は書き直し済み（`engine/test/TestMesh3dTangents.flix` が式どおりの計算とビットで比べる）。遺跡のゲームは 0.151.0 に固定なので、次のリリースに上げるまで効かない。
- 1 つの関数だけを替えて測るには、`~/.flix_ge/engines/<版>` を写し、中の fpkg（デスクトップ用とブラウザ用の 2 つ）を差し替えて `bin/fge export-web . --engine <写し>`。デスクトップはゲームの写しの `packages.lock` の fpkg の値も合わせる。

## grid-level の引き継ぎ（2026-12-26）

- 遺跡のゲームの洞窟は `src/CaveLayout.flix`（間取りと高さ）と `src/CaveLevel.flix`（メッシュ・小物・当たり）。`assets/ruins_bench.ruins.json` の `place` を `cave` にすると洞窟になる。
- 公開版 0.151.0 には `scatter` と `grid-level` が無いので、遺跡のゲームでは `bin/fge check` が「プラグイン一覧が変わりました」で止まる。リリースまでは `<engine>/bin/flix check`・`test` を流す。
- `web-perf --cpu 4` は `--settle 12` で測る。3 秒では起動の続きが混ざり、1 コマが 55 ms と出た。
- Flix の予約語に当たった名前: `from`・`run`。
- AI での試しのゲームは `~/flix-games/cave-trial-a`（1 回目）と `cave-trial-b`（2 回目）。`local.mk` が一時フォルダのエンジンを指すので、再起動の後は `local.mk` の `ENGINE` を直すか、`scatter`・`grid-level` の入った版へ上げる。
