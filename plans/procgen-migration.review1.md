# procgen-migration.md のレビュー 1 回目

2026-12-26。対象は `plans/procgen-migration.md`。コードと計画は書き換えていない。java・go のビルド・make・ゲームは動かしていないので、型の案は「既存のコードと比べて読んだ」だけで、コンパイルはしていない。

## 点

| 項目 | 点 | 満点 | 主な理由 |
|---|---:|---:|---|
| 事実の正しさ | 19 | 25 | 口はほぼ全部実在し、働きも合う。読み込みの並列の口の見落とし、検査の範囲の書きすぎ、出所の無い数字がある |
| 範囲と分け方 | 13 | 20 | 間取りを「作る」計算がどこにも無い。壁の向きの扱いが無い。既存と同じ物に別の名前が付いている |
| AI の使いやすさ | 13 | 20 | 未定義の型が 3 種類、座標の基準が無い。見つけてもらうための欄が計画に無い |
| 段階と測り方 | 13 | 20 | 1 コマの線が測り方と合わない。AI に使わせるのが最後。2 本の結果で採否を決める |
| 読みやすさ | 12 | 15 | 全体に平易。和語への言い換えと、意味の重なる語が残る |
| 合計 | **70** | 100 | |

## 指摘（重い順）

### 1. 間取りを作る計算が、3 個のどれにも入っていない
- 場所: 1 節「移すのは『間取り・部品の組み立て・ばらつきの付け方』の計算」と 4.3
- 悪い所: `grid-plan` の 5 つは、検査・経路・立ち位置・やり直しだけ。間取りを作るのは「`roguelike-kit` を使う」「`example.flix` に洞窟 1 例」で済ませている。
  しかし `roguelike-kit` は形の番号の抽選（`draw`）、部屋の内側の判定（`contains`）、中心どうしを L 字でつなぐ `Corridor.connect` だけで、部屋の位置は決めない。README にも、重なりと到達はゲーム側で確認すると書いてある。
  今の計画だと、AI は一番難しい「部屋をどこに置くか・洞窟をどう彫るか」を毎回自分で書く。
- 直し方: どちらかに決めて 1 節と 4.3 をそろえる。
  - (a) 間取りを作る関数を 1〜2 個入れる（例: 領域を分けて部屋を置く、セルオートマトンの洞窟。どちらも 3D に限らず、ローグライク・タワーディフェンス・2D 横視点の下地にも使える）。返すのは升の集合だけにし、升の意味はゲームが決める。
  - (b) 作る計算は入れないと決め、1 節から「間取り」を外し、「作るのはゲーム、プラグインは検査だけ」と書く。
  - 勧めるのは (a)。段階 0 でどうせ 1 つ書くので、段階 2 でそれを取り出せばよい。
- 根拠: `plugins/roguelike-kit/src/Plugin/RoguelikeKit.flix`・`Corridor.flix`、`plugins/roguelike-kit/README.md`（末尾の段落）

### 2. `shape-grammar` に向きが無く、建物の四面を作れない
- 場所: 4.1 の `Placed`（`center`・`half` だけ）と `build`（大きさだけを受ける）
- 悪い所: 分ける軸は箱の軸だけなので、正面の壁・横の壁・裏の壁で「外側」がどちらかを部品へ伝えられない。ドア、窓、看板、松明は向きが無いと置けない。建築の shape grammar（CGA）では、箱を面に分ける操作がこの役をする。
  座標の基準（`center` が箱の真ん中からか、角からか）も書いていない。
- 直し方: 次のどちらかを型の案に入れる。
  - 面に分ける規則を 1 つ足し、`Placed` に `yaw` を持たせる。
  - 足さずに「壁 1 枚ごとに `build` を呼び、ゲームが `Mat4` で回して置く」と決め、その例を `example.flix` に入れる。口は増えない。
  - どちらでも「座標は箱の真ん中が原点・単位は m」と 1 行書く。
- 根拠: `plans/procgen-migration.md` 4.1 の型の案、`CollisionShape3d.box3d`（中心と半分の長さで受ける。`src/engine/scene3d/CollisionShape3d.flix:30`）

### 3. 1 コマの線「frame_p99 16.6 ms 以下」は、60 fps が出ていても超える
- 場所: 6 節の表
- 悪い所: 垂直同期を待つと 1 コマは約 16.7 ms になる。文書も「ブラウザは rAF に合わせて待つので、比べるのは `cpu_p50`」と書いている。この線のままだと、軽い場面でも不合格になる。
- 直し方: ブラウザは `cpu_p50`（例: 8 ms 以下）と「16.7 ms を超えたコマの割合」、デスクトップは `FLIX_GE_NO_VSYNC=1` で測った `frame_p99` にする。測る手順（`bin/fge web-perf`、診断を付けない回で比べる）も表の下に書く。
- 根拠: `docs/performance.md:536`・`:547`・`:615`・`:626`、`docs/web-export.md:562`

### 4. 「画面を止めずに作る口」は、起動時の分がもうある
- 場所: 5 節の 2 行目
- 悪い所: 「今の口でできること」に `LoadProgress.parMapWithProgress` が無い。これは部品ごとの計算を並列に回し、待つ間もウィンドウが応答する。結果の並びも元のまま。メッシュ作りのように部品ごとに分けられる計算に合う。
  遊んでいる途中に少しずつ進める `App.withBackgroundLoad` もある（素材を解くための物なので、生成に使えるかは確かめが要る）。
  このままだと、無い口の相談を持ち込むことになる。
- 直し方: この行に 2 つを足す。段階 0 の測る物に「`parMapWithProgress` で部品ごとに作った時の時間」を足す。相談する条件は「遊んでいる途中に次の階を作る時に、数コマに分けても足りない」に絞る。
  ブラウザで並列になるかは、この調べでは確かめていない。段階 0 で一緒に測る。
- 根拠: `src/engine/platform/LoadProgress.flix:166`、`docs/startup.md:31`・`:37`・`:174`、`src/engine_world/App.flix:666`

### 5. `Scene3dCheck.check` で見つかる範囲を広く書きすぎている
- 場所: 7 節「見える壁に当たり、見えない壁が無い」
- 悪い所: この検査には次の制限がある。
  - 抜け穴は `start` の高さの 1 階分だけを見る。段や坂のある間取りでは、階ごとに呼び直す必要がある。
  - `MultiMesh3d` で置いた物は見ない（渡すのは `List[Instance3d]`）。小物をまとめて置くほど、検査から外れる。
  - 屋外の端に置く見えない壁は必ず `InvisibleWall` に出る。
- 直し方: 表に「階ごとに `start` を変えて呼ぶ」「まとめて描く小物は、検査の時だけ `instances` の形でも作って渡す」「外周の箱は結果から外す」を足す。
- 根拠: `src/engine_world/Scene3dCheck.flix:18-24`、`docs/scene3d.md:705`・`:1488` からの節

### 6. AI に使わせて確かめるのが最後（段階 4）で、直しが高くつく
- 場所: 6 節
- 悪い所: 口の形が合っているかは、AI に使わせないと分からない。今の順では、3 個を作り、2 本のゲームに組み込んだ後に初めて分かる。
  採る線も「2 本とも成功・時間が延びない」で、`plugins/README.md` の「少数の試行で効果を断定しない」と合わない。2 本の時間の差は、ほとんどがばらつき。
- 直し方: 段階 1 の終わりに小さい試しを入れる。新しい会話に、完成したプラグイン 1 個だけがある状態で小さい題（例: 棚 1 つと小物の配置）を渡し、型の誤りの回数と最初につまずいた所だけを見る。
  段階 4 の線は「入れられたか・歩けたか」の合否だけにし、時間は記録して傾向を見るだけにする。
- 根拠: `plugins/README.md`「接続例を設計・検証する」の 2〜4

### 7. 見つけてもらうための欄が計画に無い
- 場所: 3 節・7 節（`plugin check` だけに触れている）
- 悪い所: AI は `bin/fge plugin list brief` の短い説明で候補を選ぶ。`brief`・`usage`・`categories.json`・`related.json`・`bin/fge guide` の行が無いと、作っても見つからない。段階 4 で「見つけたか」を測るのに、見つかるための作業が計画に無い。
- 直し方: 段階 1・2 の成果物に次を足す。
  - `plugin.json` の `brief` と `usage`（例: `brief` は「建物・棚・武器を規則で部品に分ける」）
  - `categories.json`（Core）と `related.json`（例: `roguelike-kit` から `grid-plan` へ「部屋の行き止まりと立ち位置を調べる」）
  - 早見表（`bin/fge guide`）の 1 行。中身の説明は書かず、入れ方だけにする
- 根拠: `plugins/README.md`「制作開始時の候補」「関連する部品」、`plugins/categories.json`、`plugins/related.json`

### 8. 同じ物に、既存と違う名前が付いている
- 場所: 4.3 と 4.2 の関数名
- 悪い所: `docs/engine-dev.md` の「同じ物に別の名前を付けない」に当たる。
  - `stepsFrom` は、コアでは `GridSearch.distances`
  - `route` は、`grid-pick` では `pathTo`
  - `problems` は、コアでは `Scene3dCheck.check`（返すのが `List[Problem]`）
  - `points`・`irregularRows` は動詞が無く、何をするか分からない
  - `grid-plan` は、業界では建築の用語に読める。中身は経路と到達の検査なので `grid-nav` が近い
- 直し方の案: `distancesFrom`・`pathTo`・`check`・`samplePoints`・`buildRows`・`grid-nav`。`viewpoints` は `findViewpoints`。
  あわせて、`grid-pick` の `pathTo` との使い分けを 1 行書く（段差や一方通行がある時は `grid-nav`、無い時は `grid-pick`）。
- 根拠: `src/engine_world/GridSearch.flix:49`、`plugins/grid-pick/src/Plugin/GridPick.flix`（`pathTo`）、`src/engine_world/Scene3dCheck.flix:18`

### 9. 型の案に未定義の型が 3 種類ある（`Axis`・`Problem`・`Rect`）
- 場所: 4.1〜4.3
- 悪い所:
  - `Axis` と、2 か所の `Problem` が定義されていない。`Problem` は中身が決まらないと、AI が何を直せばよいか分からない。
  - `List[Rect]` の `Rect` は、このエンジンでは描く物の enum。四角の値は `Rect2.Rect2`（`position` と `size`）。
  - `mod Plugin.…` は `pub mod Plugin.…` にする。既存のプラグインは全部 `pub mod`。
  - `Vec2`・`Vec3` には `use fge::{Vec2, Vec3}` が要る。
- 良い所: 型引数、制約の位置（戻り値の型の後の `with Eq[a]`）、関数を持つ record、enum の型引数は、既存の書き方と同じで成り立つ見込み。予約語も踏んでいない（`Choose` は大文字なので問題ない。関数名に小文字の `choose` は使えない）。
- 直し方: `enum Axis { case X case Y case Z }`、`enum Problem with Eq, Order, ToString` の case を書き出す。
  なお、このリポジトリの Flix は 0.82.2。0.78 を前提にしない。
- 根拠: `src/engine/render2d/Rect.flix:1`、`src/engine/core/Rect2.flix:15`、`plugins/influence-map/src/Plugin/InfluenceMap.flix`、`bin/lint-rules/flix-reserved.json`、`flix.toml:3`

### 10. 「1 か所の規則を変えても、ほかの場所の見た目は変わらない」は、そのままでは成り立たない
- 場所: 4.1 の 2 つ目の箇条書き
- 悪い所: 枝の番号から seed を作ると、`Split` の途中に 1 つ足しただけで後ろの番号がずれ、後ろの部品が全部変わる。`Repeat` の数が変わった時も同じ。
- 直し方: seed を「規則の名前と、同じ名前の中で何番目か」から作る、と書く。約束は「違う名前の枝には影響しない」までにする。これをテストに 1 本入れる。

### 11. 数字の出所が無い・合わない
- 場所: 2 節と、6 節の参考の行
- 悪い所: 「1 場面を作るのに 0.2〜1.9 秒」は、見本のメモの中に見つからなかった。「1 コマ 3〜10 ms」は、記録では 14 回目が 3.4〜10.8 ms、最終版が 4.0〜8.6 ms。
- 直し方: 作る時間は測った手順を書くか、消す。1 コマは「14 回目の版で 3.4〜10.8 ms」にする。
- 合っている所: 「7 回目から 77〜78 で横ばい」（記録は 76.9〜78.3）、「人物と敵の作り込みが共通の意見」（採点役のメモの多くで 1 位）。
- 根拠: `plans/procgen-gallery/score.notes.md:237`・`:250`・`:253`、`review11a`〜`review15c` の各「優先」

### 12. 抜けている危険と決め事
- **セーブとの関係**: seed だけを保存すると、プラグインを直した後に同じ seed から違う世界が出る。作り方の版を seed と一緒に保存するか、できた間取りを保存するかを決める。
- **ブラウザ版の材質**: 新しい材質の組み合わせは `web/shader-variants.json` に載せないと、書き出した版で足りなくなる。段階 0 の手順に入れる（`docs/web-export.md:42`）。
- **乱数の元**: 「引数の seed からだけ」に加えて、コアの `Noise.hash2Unit` を使うと書く。PC とブラウザで同じ値になると説明に書いてある（`src/engine/core/Noise.flix:8`）。
- **エンジンの版**: 使う口が入った版を `plugin.json` の `engine` に書くかを決める。
- **どこまで進めるか**: 段階ごとの見込みの手間が無い。段階 0 の後に続けるかを決められるよう、段階ごとに「作る物の数」だけでも書く。

### 13. 言葉
- 「計器（HUD）」→ HUD、「窓を開かずに」→ ウィンドウを開かずに、「種（seed）」→ seed。「種」は 2 節の「16 種」「4 種」と意味が重なる。
- 「進む線」「採る線」→ 進む条件・採る条件。4 節の「一番遠い物を許す」は、「一番離れた所にある同じ物で妥協する」のように、何が起きるかを書く。
- 「口」「コマ」はこのリポジトリの文書で広く使われているので、直さなくてよい。

## 90 点に届かせるには

1〜7 を直せば届く見込み。特に 1（間取りを作るかを決める）、2（向き）、3（測る物）、6（AI の試しを段階 1 に前倒し）が効く。8・9 は型の案を書き直す時に一緒に直せる。

## 確かめて、問題なかった所

- `CharacterBody3d.moveAndSlide` は傾けた箱を坂として歩ける（45° まで。段は既定 0.3 m）。`simulate` もある。箱と箱の継ぎ目は文書に無いので、段階 0 で試すという計画は妥当。
- `GridSearch.reachable`・`distances` が受けるのは「入れる升か」だけ。どこから来たかは渡らないので、段差や一方通行には別の探索が要る、という理由は正しい。
- `App.withGeneratedTextures`・`PostStack.withCustom`・`MultiMesh3d.build`・`Scene3d.staticGroup`・`withMaxMipLevels`・`App.withPipelinedRendering` は、書いてある通りの働き。
- `population`（時間で動く飾りの群れ）と `scatter`（位置を決める計算）は重ならない。`scatter` の点を `population` の `place` に渡す例があると良い。
- `profile-mesh`・`grid-ray`・`influence-map`・`assembly-kit` とも重ならない。
- 下調べのメモの「`Scene3dCheck.check` は古い索引には出ない」は違った。`search Scene3dCheck` は 0 件だが、`show Scene3dCheck.check --cached` で引ける（`search` はモジュール名では引っかからないようだ）。
