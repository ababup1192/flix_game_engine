# 最初のサンプル Plugin（軽い物 4 個）と使い捨てゲームの計画（第 2 版・2026-12-07）

状態: 計画のみ（コードは直していない・java・go・make は流していない）。宣言は `bin/fge refactor search|show|outline --cached`（索引 08:59・18 ファイル未反映）で確かめた。
元: plans/plugin.md（第 2 版・§2 の `code: engine|copy`・plugin.json）・plans/engine-skeleton-recipes.md §4・plans/plugin-row-contract.md・plans/templates-out.md §3・§6 段 7・go/internal/scopes/scopes.go の `PluginDecl`。
人の頼み（12-07）: 軽くて扱いやすい Plugin を 3〜5 個、最初のサンプルとして作り、使い捨てのゲームで試す。例は grid（RPG・パズル）と platformer の動き。

## 第 2 版・review1（76 点）への対応表
| 指摘 | 直し | 場所 |
|---|---|---|
| 必ず 1 pub-no-caller と丸ごと写す形 | S3 の頭に「lint の数え方を見る段（S3a）」を足した。駄目なら `src/Plugin/**` を外す案を人への問いに | §1・§6・§8 |
| 必ず 2 `files` 欄 | 消した。plugin.json は plugin.md §2.2 の 6 欄（name・summary・code・uses・requires・engine）。写す物は置き場の決まりで決まる | §2・§4 |
| 必ず 3 テストは骨組みに 1 個だけ足して緑 | 合格線に足した（ゲームの Mod を引かない） | §2・§6 |
| 必ず 4 升の型・push の戻り | pub は `Grid.Cell` にそろえ、tuple は中だけ。push は押した箱の前後を返す | §2.1・§2.2 |
| 必ず 5 §8 の 2 問・guide の行 | 決定済みへ移し、問いは lint の 1 問に差し替え。guide の行は足さず README に「手で写す」だけ | §0・§6・§8 |
| 任意 | flow で確かめる・元はゲーム 1 つ（S5 で 1 回だけ plugins/ へ）・plugins/ の .flix を engine の検査が拾うかは S5 の頭・絵の画素の行を直し画風は担当が決める・vitals の理由 2 点・Settings の単位と dt の上限・口を持たない Plugin | §2.3・§2.4・§4・§5・§6 |

## 0. 結論
- **4 個を選ぶ**。全部 `code: copy`（ゲームへ写す）・純粋な関数と record だけ・engine の pub の追加 0・Mod は `Plugin.<Name>.*`。
- 選んだ 4 個: `grid-move`（升の移動）・`grid-pick`（升の選択と動ける範囲）・`platformer-body`（横スクロールの動き）・`vitals`（体力・無敵時間）。
- engine には升の部品（`Grid`・`Dir4`・`GridSearch`・`GridRay`・`TileState`）がもう揃っている。だから grid の Plugin は「それらを組んだ、ゲームが直す小さな動き」にする。engine を増やさない。
- 2D の骨組み（game-starter）に入れる物だけ。3D は今回入れない（§2）。
- **受け口（段 7）が無いので `bin/fge plugin add` は作らず、手で写す**（§4）。plugin.json は書く（形が合うかは S0 の合成の宣言で見る）。
- 使い捨てのゲームは 3 本（箱押し・小さな戦術・横スクロールの短い面）。
- **決定済み**: 置き場は `/Users/abab/Desktop/plugin-samples/`（git の外）・platformer-body はタイル当たりの純粋関数。

## 1. engine の今ある口（`--cached` で確かめた物）
| Mod | 使う口（pub） | 備考 |
|---|---|---|
| `Grid`（src/engine_world/Grid.flix・129 行） | `cellCenterOf(tileSize, cell)`・`cellAt(tileSize, pos)`・`neighborOf(cell, Dir4)`・`inRectOf(cell, cols, rows)`・`cellsOfRows(rows)`・`dimsOfRows`・`cellsIn(…)`（見えている升だけ並べる） | `Cell = { x = Int32, y = Int32 }` |
| `Dir4`（67 行） | `delta`・`opposite`・`fromDelta`・`all`・`rotateCw`・`mirrorX` | enum Up/Down/Left/Right |
| `GridSearch`（98 行） | `reachable(canEnter, start, maxSteps)`（幅優先の訪問順）・`distances(canEnter, sources, maxSteps)`（距離場）・`manhattanDistance`・`manhattanRing` | canEnter が壁などの注入点。引数は tuple `(Int32, Int32)` |
| `GridRay`（TestGridRay あり） | `blocked(solid, ignore, from, to)` | 見通し。今回は使わない |
| `TileState`（108 行） | `Table[v] = Map[(Int32,Int32), v]`・`get`・`put`・`remove`・`has`・`toJson`・`fromJson` | 升ごとの値（箱の位置など） |
| `Curve` | `ease(e, progress)`（`Ease` の enum） | 升の間のなめらかな移動 |
| `Vec2`・`Rect2`・`Num.clamp01` | 基本の型 | |
| `PhysicsWorld2d`・`RigidBody2d`・`Collider2d` | 剛体の物理（`App.addPhysics2d` で固定刻みに回す・`docs/physics.md`） | **platformer では使わない**（下の理由） |
- **2D の「キャラクターを動かす」口は engine に無い**（`CharacterBody3d` は 3D だけ・`moveAndSlide`・`Footing`）。`Platformer`・`oneWay`・`grounded` を探して 0 件。だから platformer-body は engine に足りない物を、ゲームへ写す Plugin で埋める最初の例になる。
- platformer を `PhysicsWorld2d` で作らない理由: 剛体は m・kg・眠り・跳ね返りの世界で、ジャンプの手触り（コヨーテ時間・入力の先行・ジャンプの高さの切り替え）は「速度を直接決める」形が要る。`addPhysics2d` の配線（EntityId・固定刻み・`withFixedStep`）も軽くない。タイル当たりの純粋な関数なら 1 ファイル・テストも JVM だけで済み、決定的。
- 前提の注意: **ゲーム側の lint（`pub-no-caller`・`module-cycle`・`test-calc`・`test-branch`・forbid）が写した Plugin にも当たる**。Plugin は丸ごと写すので、そのゲームが呼ばない pub（例: crate-push は `Vitals.heal` を呼ばない）が `pub-no-caller` で止まる恐れがある。呼ばれない pub を担当が消すと、Plugin の元が欠ける。**S3a で数え方を先に見る**（§6）。駄目なら §8 の問い。
- **Plugin のテストはゲームの Mod（World・Res・Doc）を引かない**。写したての game-starter に Plugin を 1 個だけ足して緑になる形にする（skeleton §4.3 の門「1 つずつ」が来ても、そのまま通る）。
- 口（hooks）を持たない「呼ばれるだけの Plugin」も 1 種類として受け口が扱う（step などの口を必須にしない）。この 4 個はどれも口を持たない。

## 2. 選んだ 4 個と、捨てた候補

### 2.1 `grid-move` — 升から升へ 1 歩ずつ進むキャラ・箱押し
- 何に使う: RPG の歩き・パズルの 1 歩ずつの移動・箱押し（Sokoban）。
- 中身（`Plugin.GridMove`）:
  - 升の型は pub を全部 `Grid.Cell`（record）にそろえる。tuple（`GridSearch`・`TileState`・`Dir4.delta`）との行き来は Plugin の中だけで済ませ、ゲームに書かせない。
  - `Mover = { cell, from, dir, progress, moving }`・`init(cell)`・`tryStep(canEnter: Grid.Cell -> Bool, dir, m)`（止まっている時だけ始まる・入れなければ向きだけ変える）・`advance(dt, stepSeconds, m)`・`posOf(tileSize, ease, m)`（`Grid.cellCenterOf` 2 点を `Curve.ease` でつなぐ）。
  - 箱押し: `push(solid: Grid.Cell -> Bool, boxes: Set[Grid.Cell], dir, m): (Mover, Set[Grid.Cell], Option[{ from = Grid.Cell, to = Grid.Cell }])`（押せるなら箱を 1 升動かし、押した箱の前後の升を第 3 の値で返す。押せなければ動かず None）。ゲームはその前後の升で箱を少し遅れて動かして描く（「少し遅れて動く」はこの形で書く）。中では `TileState` の tuple に変えて持つ。
- 使う engine: `Grid`・`Dir4`・`TileState`・`Curve.ease`・`Vec2`。
- 写す物と行数の見込み: `src/Plugin/GridMove.flix` 約 140 行（pub は 6 本）・`test/TestPluginGridMove.flix` 約 90 行（歩く・壁で止まる・押せる・押せない・途中の補間・向きだけ変える）。
- plugin.json（6 欄）:
```json
{ "name": "grid-move", "summary": "升から升へ 1 歩ずつ進む移動と箱押し", "code": "copy", "uses": ["core"], "requires": [], "engine": "" }
```
- ゲームへ足す 1 行（受け口が無い間）: World の step の中で `Plugin.GridMove.tryStep(World.canEnter(level), dir, m)` を呼ぶ。`project.json` に `"plugins": ["grid-move"]`（§4）。
- 単体テスト: 上の 6 本。期待値は升の座標と `progress`（Doc は要らない）。

### 2.2 `grid-pick` — 選択カーソルと動ける範囲
- 何に使う: 戦術・パズル・RPG のメニューで「どの升か」を選ぶ・動ける範囲を塗る・マウスの升。
- 中身（`Plugin.GridPick`）: `Cursor = { cell }`・`move(dir, cols, rows, c)`（盤の外へ出ない）・`cellUnder(tileSize, origin, mouse): Option[Cell]`（盤の外は None）・`range(canEnter: Grid.Cell -> Bool, start: Grid.Cell, steps): Set[Grid.Cell]`（`GridSearch.reachable` を Set にする）・`pathTo(canEnter: Grid.Cell -> Bool, from, to, steps): List[Grid.Cell]`（`GridSearch.distances` の距離場を、`to` から距離の小さい隣へ下って経路にする）・`inRange(c, range)`。
- 使う engine: `Grid.cellAt`・`Grid.inRectOf`・`GridSearch.reachable`・`distances`・`Dir4`・`Vec2`。
- 写す物と行数: `src/Plugin/GridPick.flix` 約 110 行（pub は 5 本）・`test/TestPluginGridPick.flix` 約 80 行。
- plugin.json: `{ "name": "grid-pick", "summary": "升の選択カーソル・動ける範囲・経路", "code": "copy", "uses": ["core"], "requires": [], "engine": "" }`（grid-move に依存しない）。
- ゲームへ足す 1 行: Controls の `update` で `Plugin.GridPick.move`（矢印）と `cellUnder`（クリック）を呼び、View が `range` の升を塗る。
- 単体テスト: 範囲が壁を避ける・歩数で切れる・経路が最短・盤の外で止まる・クリックの升。

### 2.3 `platformer-body` — 横スクロールの動き（タイル当たり）
- 何に使う: platformer の重力・接地・ジャンプ・すり抜け床。
- 中身（`Plugin.PlatformerBody`）:
  - `Settings = { gravity, runSpeed, accel, jumpSpeed, maxFall, coyoteSeconds, jumpBufferSeconds, cutJumpFactor, size }`（値は**ゲームの Doc から渡す**。Plugin は型と `defaults()` だけ持つ。Doc は /doc-design の形でゲームが持つ）。単位は px と秒。`step` は dt を `maxDeltaTime`（project.json の 0.05）以下の刻みに割って回し、長い dt でも壁を抜けない。割る上限は Settings と同じ所に書く。
  - `Body = { pos, vel, onGround, coyoteLeft, bufferLeft, facing }`・`Input = { move: Float64, jumpPressed: Bool, jumpHeld: Bool, down: Bool }`。
  - `step(s, solid: Cell -> Bool, oneWay: Cell -> Bool, tileSize, input, dt, body): Body`。軸ごとに動かして（横 → 縦）タイルの AABB で止める。すり抜け床は「落ちている途中で足が床の上端より上にある時だけ」乗る・下キーで落ちる。
  - `Event`（`Landed`・`Jumped`）を返す口は付けない（音は World の差分で出す・過剰を避ける）。
- 使う engine: `Grid.cellAt`（Cell への変換）・`Vec2`・`Rect2`・`Num`。物理（`PhysicsWorld2d`）は使わない（§1）。
- 写す物と行数: `src/Plugin/PlatformerBody.flix` 約 230 行（pub は `Settings`・`Body`・`Input`・`defaults`・`init`・`step`）・`test/TestPluginPlatformerBody.flix` 約 150 行。**一番大きい**。300 行を超えそうなら一方通行の床を別ファイルへ切る。
- plugin.json: `{ "name": "platformer-body", "summary": "横スクロールの重力・接地・ジャンプ・すり抜け床", "code": "copy", "uses": ["core"], "requires": [], "engine": "" }`。
- ゲームへ足す 1 行: World の step の中で `Plugin.PlatformerBody.step(settings, solid, oneWay, tileSize, input, dt, body)`。
- 単体テスト: 落ちて床に止まる・壁で止まる・ジャンプの高さ（押しっぱなしと離した時の違い）・コヨーテ時間（縁を出て数コマはまだ跳べる）・先行入力（着地の少し前の押しで跳ぶ）・すり抜け床（下からは通る・上に乗る・下キーで落ちる）・長い dt で壁を抜けない（1 歩の上限で割る）。

### 2.4 `vitals` — 体力・無敵時間・のけぞり
- 何に使う: RPG・platformer・アクション全般。
- 中身（`Plugin.Vitals`）: `Vitals = { hp, maxHp, invulnLeft, knock: Vec2 }`・`init(maxHp)`・`hurt(amount, from, invulnSeconds, v): (Vitals, Bool)`（無敵中は変えず false）・`heal`・`tick(dt, v)`・`isDead`・`isBlinking(t, v)`（無敵中の点滅）。
- 使う engine: `Vec2` だけ（`uses: ["core"]`・実質依存なし）。残す理由は 2 点: ① engine を使わない Plugin の形の見本（依存ゼロで写せる）② 3 本中 2 本（tiny-tactics・hop-run）で使う。
- 写す物と行数: `src/Plugin/Vitals.flix` 約 70 行（pub は 6 本）・`test/TestPluginVitals.flix` 約 60 行。
- plugin.json: `{ "name": "vitals", "summary": "体力・無敵時間・のけぞり", "code": "copy", "uses": ["core"], "requires": [], "engine": "" }`。
- ゲームへ足す 1 行: 敵や針に触れた時に `Plugin.Vitals.hurt(1, from, 1.0, v)`。
- 単体テスト: 減る・0 で死ぬ・無敵中は減らない・時間で無敵が切れる・上限を超えて回復しない。

### 2.5 決めなかった候補（短い一覧）
| 候補 | 決めなかった理由 |
|---|---|
| カメラの追従・画面揺れ | engine に `CameraRig`（`followDelta`・`ShakeSpec`）がもうある。Plugin にすると薄い |
| 升の自動タイル（autotile） | engine に `DualGrid`・rpg-starter に `Autotile`。絵の話で、軽くない |
| 経路探索（A*） | `GridSearch.distances` で足りる。grid-pick の `pathTo` に含めた |
| 敵のスポーンとウェーブ | 軽いが、遊びの規則に近い。ゲームごとに違いすぎる。5 個目の候補（今回は見送り） |
| 物の拾い（コイン・アイテム） | `TileState` で 10 行。Plugin の値打ちが薄い |
| 3D: 見て触る（Ray3d で正面の物を拾う） | `Ray3d.hitBox` はあるが、3D の骨組みの受け口が段 7 で、Plugin の置き場の 3D 側がまだ無い。2D の 4 個で形を固めてから |
| 物理の石積み（`PhysicsWorld2d` の手本） | 手本は docs/physics.md にある。Plugin にするなら `addPhysics2d` の配線が要り、受け口の段 7 を待つ |
| 台詞・メッセージ枠 | talk・novel の計画（plans/plugin.md）が持つ |

## 3. 4 個の合う所・合わない所
- 全部 `uses: ["core"]`。S0 の scope 名（core・3d・2d-pixel・web・tools）の内側で、`PluginDecl`（Name・Uses・Requires）に詰められる。`requires` は全部空。Plugin どうしは呼び合わない（兄弟は呼び合わない）。
- Mod 名は `Plugin.GridMove`・`Plugin.GridPick`・`Plugin.PlatformerBody`・`Plugin.Vitals`。engine に `Plugin` の Mod は無い（search 0 件）。
- 写すと**ゲームの物**になる。engine の Plugin を後で直してもゲームへは届かない（shadcn 流）。サンプルなのでこれで足りる。
- 2D の骨組みにはまだ `src/Plugin.flix`（`pub mod Plugin {}`）が無い。Flix の mod とファイルの決まり（skeleton §4.1 の決め 2）のため、**最初の Plugin を写す時にゲームが 1 ファイル足す**（4 行）。
- engine の internal は呼ばない。使う口は §1 の pub だけ。

## 4. 渡し方: `bin/fge plugin add` は今回作らない・手で写す（推し）
- 受け口（段 7・T2b）は未実装。`plugin add` を go で作ると、`plugins/` の置き場・生成ファイル（`Plugins.flix`）・project.json の `plugins` の検査まで引っ張る（T2b の 6〜10 h）。サンプルを試すだけなら過剰。
- 今回の写し方:
  1. 作っている間の元は**そのゲームの中だけ**（`src/Plugin/<Pascal>.flix`・`test/TestPlugin<Pascal>.flix`）。S5 で 1 回だけ engine の `plugins/<名前>/`（`plugin.json`・`src/Plugin/`・`test/`）へ写す。途中の `plugins/` は空でよい。
  2. 写す物は置き場の決まり（skeleton §4.2: `src/Plugin/`・`test/`・`assets/plugin/<名前>/`）で決まる。一覧の欄は持たない。手順は plugins/README.md に「手で写す」と 5 行書くだけ。
  3. ゲームの `src/Plugin.flix`（`pub mod Plugin {}`）を足し、`project.json` の `plugins` に名前を書く（書いても何も読まない。後で受け口が読む）。**project.schema.json に `plugins` の欄が無ければ、先に schema の検査で止まる**（`additionalProperties` の有無は段 3 の最初に見る）。無ければ書かずに README に残す。
- ゲームへ足す 1 行は、受け口が無いので**ゲームの World・Controls の中の呼び出しそのもの**（生成ファイルは無い）。受け口が入った後は、同じ呼び出しが `Plugins.flix` の口（`step`・`draws`・`hud`）へ移る。サンプルの関数の形は、口の引数順 `(ctx, res, s, x)`（skeleton §4.1）に寄せず、**素直な純粋関数（引数に入力・戻りに新しい状態）**にする。口へ載せる時はゲーム側の薄い包みで合わせる。理由: row-contract §2 の 7 口は 3D 寄りで 2D の口がまだ無い（templates-out §3）。サンプルを口の形に縛ると作り直しになる。
- 検査: `plugin check` が無いので、各 Plugin の**単体テスト（写した先の `make test`）と `bin/fge lint`** が検査になる。plugin.json の go の検査は今回足さない（推し）。plugin.json は plans/plugin.md §2.2 の 6 欄だけで書く。
- **guide の行（`bin/fge guide`）は、受け口と `bin/fge plugin add` ができるまで足さない**。README に「手で写す」と書くだけ。

## 5. 使い捨てのゲーム 3 本
置き場: **リポジトリの外** `/Users/abab/Desktop/plugin-samples/<ゲーム名>/`（engine の `debug/` は .gitignore に入っておらず、`git status` に出るので使わない）。`make new-game GAME=/Users/abab/Desktop/plugin-samples/<名前> NAME=<名前> TEMPLATE=game-starter` で産む（check → test → render-all まで通る）。終わったら人が消す。engine のコミットには入れない。
| ゲーム | 使う Plugin | 5 分の遊び | 見せたい手触り |
|---|---|---|---|
| `crate-push`（箱押し） | grid-move | 8×8 の 1 面に箱 3 つと的 3 つ。全部の箱を的へ押す・やり直しキー | 升の間をなめらかに歩く・押す時に箱も少し遅れて動く |
| `tiny-tactics`（小さな戦術） | grid-pick・vitals（＋ grid-move は使わず、駒は 1 歩で飛ぶ） | 6×6 の盤。味方 1・敵 2。カーソルで選ぶ→動ける範囲が光る→動く→隣の敵を殴る→敵が反撃。敵を全部倒せばクリア | 範囲の表示・のけぞりと点滅 |
| `hop-run`（横スクロールの短い面） | platformer-body・vitals | 1 画面の面。足場・すり抜け床・針・ゴールの旗。針に 3 回触れると最初から | ジャンプの高さの切り替え・縁でのコヨーテ時間・針に触れた時の点滅 |
- 1 本で Plugin を 1〜2 個。4 個の全部が 1 本以上で使われる。
- 絵の決まり（`RawDraw.box` を並べただけにしない）: 作る担当は **docs/art-ref/visual-dict.md の手順を先に読み**、**画風を担当が 1 つ決めて `AGENTS.local.md` に書き、報告で見せる**（人を 3 回止めない・差し替えは人が後から言える）。5 性質: 面に階調か質感・主役が背景から分離・層が分かれている・時間が流れている・形が物として読める。game-starter の既定の絵（草・空・雲・主人公）を土台にして、タイルを部品（`TileScene`・`PxSprite`）で描く。ドット絵を打つ時は `/pixel-art`。engine の差分は `plugins/` だけで、engine の `reference/` の PNG には触れない（使い捨てのゲームにはスナップショットが無い）。
- 手本の絵・音は engine の `reference/`・音は docs/audio.md の最小（歩き・ジャンプ・着地・被弾の 4 音）。

## 6. 段・見積もり・合格線
java・go・make を回す担当は**同時に 1 人**。
| 段 | 中身 | java | 見込み |
|---|---|---|---|
| S1 計画 | 本計画（済み） | なし | — |
| S2 レビュー | 別の担当が 80 点以上まで | なし | 1 h |
| S3a lint の数え方を見る | 1 本目のゲーム（crate-push）を産み、呼ばれない pub を持つ小さな Plugin を 1 つ写して `bin/fge lint` を流す。`pub-no-caller` が test の呼びを数えるか・`src/Plugin/**` に除外の口があるかを見て記録。駄目なら §8 の問いへ | 要 | 0.5 h |
| S3・S4 作る・試す（ゲームの中だけが元） | vitals → crate-push（grid-move）→ tiny-tactics（grid-pick・vitals）→ hop-run（platformer-body・vitals）。各 Plugin を **ゲームの中で**書いて `make test`・`lint`・`render-all`・flow まで通す。1 個書いたらすぐ使う。1 本ずつ順に | 要 | 14〜18 h（Plugin 6〜8 h＋ゲーム 1 本 2.5〜3.5 h×3。S3a の結果次第で 1 h 前後） |
| S5 書き戻し | 頭に **engine の検査が `plugins/**/*.flix` を拾うか**（maxlines・forbid・jargon・refactor の索引・check-refs・stage-engine）を 1 回確かめ、赤なら置き方を人へ出す。拾わないなら、各 Plugin を `plugins/<名前>/` へ 1 回だけ写し、plugin.json（6 欄）・plugins/README.md（「手で写す」）を足す | 要 | 1〜1.5 h |
- 合計 約 16〜21 h（推測。platformer の手触りと絵が上振れの元）。
- **合格線**（1 本ごと）:
  1. ゲームの `bin/fge check`・`make test`・`bin/fge lint`・`make render-all` が緑。
  2. 各ゲームに目標まで行く `e2e/*.flow` を 1 本ずつ書き、**flow で目標（的に入れる・全滅させる・旗に着く）まで行けると確かめる**（担当は手で遊べない・形は game-starter の `e2e/walk.flow`）。
  3. **Plugin のテストはゲームの Mod を引かず、写したての game-starter に Plugin を 1 個だけ足して緑になる**（担当は一時コピーで 1 個ずつ確かめる）。
  4. 5 性質を満たす絵（`critique-render` の目視）。
- engine 側は何も変わらない（S5 の `plugins/` の追加と README だけ）ので、engine の門は S5 で `plugins/` を拾うかだけ見る。
- 作る担当への依頼文に書く 3 つ（engine-dev）: ① 段（lint を見る → 作る・試す → 書き戻す）② 引き継ぎメモ `plans/plugin-samples.notes.md` ③ 親が先に `refactor` で引いた `Mod.名前` とファイル（§1 の表）。.flix の宣言は refactor の表に従う。ゲームの .flix は**そのゲームのフォルダで** `bin/fge refactor …`。

## 7. やらない事
- engine（engine/・engine_world）の pub を足す・直す事。足りないと分かったら止めて人へ出す。
- `bin/fge plugin list/add/check` と受け口（`Plugins.flix`）・Plugin 間の呼び合い・`plugin.json` を読む go の loader。
- 3D の Plugin・hd2d・retro3d・rpg-starter・tidepool の変更。talk・novel（plans/plugin.md の範囲）。
- 使い捨てのゲームを engine のリポジトリへ入れる事・リリースに載せる事。

## 8. 人への問い（推し付き・1 つ。S3a の結果次第で出す）
1. **S3a で、丸ごと写した Plugin の呼ばれない pub がゲームの lint（`pub-no-caller`）で止まると分かったら、`src/Plugin/**` を `pub-no-caller` の対象から外してよいか。** 推し: 外す（Plugin は「部品の棚」で、使わない口があって当然。外す範囲を `src/Plugin/` の下だけにし、ゲームの他のファイルは今のまま）。止まらないなら問いは出さない。代わりの案（採らない）: 呼ばれない口を担当が消す＝Plugin の元が欠ける。ゲームごとに `allowIn` を書く＝写すたびに lint の表が増える。
- 決定済み（問いから外した）: 置き場は `/Users/abab/Desktop/plugin-samples/`・platformer-body はタイル当たりの純粋関数。

## 9. 計画を書くのに引いた物（記録）
- refactor は search・show・outline の `--cached` を約 85 回。.flix に grep は 0 回。
- 守れなかった所: テンプレートの .flix（`templates/game-starter/src/World.flix`・`Controls.flix`・`Game.flix`・`lint/rules.flix`）を、`bin/fge refactor` ではなく `sed`・`cat` で読んだ（templates は engine の索引の外で、そのフォルダでの refactor は java が要るため。依頼の「java を回さない」を優先した）。読んだ内容は 2D の骨組みの形（World.step・Controls.update・Game.app・lint の表）の確認だけで、宣言の検索ではない。
