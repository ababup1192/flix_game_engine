# plugin-samples 第 1 レビュー（opus・2026-12-07）

対象: plans/plugin-samples.md（第 1 版）。読むだけ（java・go・make は流していない）。
確かめ: engine の索引（08:59）と game-starter の索引（09:09）を `bin/fge refactor search|show|outline --cached` で 約 30 回。.flix に grep は 0 回。

## 点数: 76 点（80 点未満。下の「必ず直す」5 点を直して第 2 レビューへ）

## 1. 選んだ 4 個は妥当か
- **選びは良い**。grid の 2 個は engine の升の部品（`Grid`・`Dir4`・`GridSearch`・`TileState`・`Curve`）の上に薄く乗り、engine を増やさない。platformer-body は engine に 2D のキャラクターの動きが無い（search: `CharacterBody` は 3D だけ・`Collision.detectCollisions` は物どうしの重なりで、タイルに押し戻す口は無い）所を埋めるので、4 個の中で一番値打ちが高い。vitals は engine を使わない例として置く理由が書いてあり、軽さも合う。
- 抜き取りで確かめた口（全部合っていた）: `Grid.cellCenterOf(tileSize, cell)`・`Grid.cellAt(tileSize, pos)`・`Grid.neighborOf(cell, Dir4)`・`Grid.inRectOf(cell, cols, rows)`・`Grid.Cell = { x, y }`・`Dir4.delta: (Int32, Int32)`・`GridSearch.reachable(canEnter, start, maxSteps): List[(Int32, Int32)]`・`GridSearch.distances(…): Map[(Int32, Int32), Int32]`・`TileState.Table[v] = Map[(Int32, Int32), v]`・`Curve.ease(e, progress)`（中で `Num.clamp01`）・`Rect2.Rect2`。
- 気になる点:
  - **升の型が 2 つある**。`Grid` は record の `Cell`、`GridSearch`・`TileState`・`Dir4.delta` は tuple。計画の口は `tryStep(canEnter: Grid.Cell -> Bool …)`（Cell）と `push(… boxes: TileState.Table[Unit] …)`（tuple）が混ざる。**Plugin の pub は `Grid.Cell` にそろえ、tuple との行き来は Plugin の中だけで済ませる**と書く（ゲームが毎回変換を書かないため）。
  - grid-move の `push` は `(Mover, boxes)` を返すだけで、どの箱がどこからどこへ動いたかを返さない。crate-push の「押す時に箱も少し遅れて動く」を描くには、箱の移る前後の升が要る。`push` の戻りに `Option[(Cell, Cell)]`（押した箱の前後）を足すか、手触りの行を消す。
  - vitals は「コイン拾いは 10 行で値打ちが薄い」と捨てた理由と近い所にいる。残すなら「engine を使わない Plugin の形の見本」と「3 本中 2 本で使う」の 2 点を理由として §2.4 に書く（今は 1 点）。

## 2. 後で `bin/fge plugin add` と受け口ができた時に作り直しにならないか
- 置き場（`plugins/<名前>/src/Plugin/<Pascal>.flix`・`test/TestPlugin<Pascal>.flix`）・Mod 名（`pub mod Plugin.<Name>`）・親のファイル `src/Plugin.flix`・project.json に名前を書く事は、engine-skeleton-recipes §4.1〜§4.2（Addon の名前を Plugin に替えた物）と合う。素直な純粋関数にして口の形 `(ctx, res, s, x)` に縛らない判断も良い（口が決まったら、ゲーム側の薄い包みで合わせられる）。
- 作り直しの元になりうる所:
  - **plugin.json の `files` は新しい欄**で、plans/plugin.md §2.2 の欄（name・summary・code・uses・requires・engine）に無い。skeleton §4.2 は「置き場の決まり」で写す物を決める（一覧を持たない）。`files` を残すと、受け口の loader と二重の元になる。**`files` は消し、写す物は置き場の決まり（src/Plugin/・test/・assets/）で決まると README に書く**。また 4 個の例で `engine` の欄があったり無かったりするので、plugin.md §2.2 の 6 欄にそろえる。
  - skeleton §4.3 の門「1 つずつ」（骨組みの一時コピーにその Plugin だけ差して `flix test`）が来た時に、今のテストがそのまま通る形にしておく必要がある。**各 Plugin のテストはゲームの Mod（World・Res・Doc）を引かず、写したての game-starter に Plugin 1 個だけを足して緑になる**事を合格線に入れる（使い捨てゲームの中だけで緑だと、ゲームの物に寄りかかったテストが紛れる）。
  - 受け口が来た時、この 4 個は口（hooks）を持たない「呼ばれるだけの Plugin」になる。plugin.md の欄に hooks は無いので矛盾ではないが、「口を持たない Plugin も 1 種類として受け口が扱う」と §4 に 1 行書いておく（受け口の作り手が step などの口を必須にしないため）。

## 3. 合格線・段・見積もり・絵の決まり
- 段の順（vitals → crate-push → tiny-tactics → hop-run・1 個書いたらすぐ使う）と見積もり 16〜20 h は妥当。platformer の手触りが上振れの元という見立ても合う。
- **合格線の「実際に遊べて目標まで行ける（flow か手で確認）」は flow に決める**。担当は手で遊べないので、各ゲームに目標まで行く `e2e/*.flow` を 1 本ずつ書かせる（game-starter に `e2e/walk.flow` の形がある）。
- **S3 の「plugins/ に書く → ゲームへ写す → S5 で戻す」は元が 2 つになる**。作っている間はゲームの中だけを元にし、S5 で 1 回だけ `plugins/` へ写す、に変える（途中の `plugins/` は空でよい）。
- **engine の中に `plugins/**/*.flix` を置いた時に、engine の検査が拾うか**（maxlines・forbid・jargon・refactor の索引・check-refs・stage-engine）が未確認。S5 の頭で 1 回確かめる行を足す。拾って赤になるなら、置き方を人へ出す。
- 絵の決まり: 5 性質を書き、visual-dict を先に読ませ、`TileScene`・`PxSprite` を挙げた所は良い。直す所 2 つ:
  - 「画素の差が出たら入れる前に止めて報告（使い捨てなので入れる先は無いが…）」は意味が通らない。使い捨てのゲームにはスナップショットが無い。代わりに「engine の差分は `plugins/` だけで、engine の `reference/` の PNG には触れない」と書く。
  - 画風を人に 1〜2 問ずつ聞くと 3 本で人を 3 回止める。使い捨てなので、担当が画風を 1 つ決めて `AGENTS.local.md` に書き、報告で見せる（人は後から差し替えを言える）方が軽い。
- 見積もり外: `pub-no-caller` で直す手間（下の必ず直す 1）。

## 4. 必ず直す（5 点）
1. **`pub-no-caller` と「使い回す Plugin」がぶつかる**。§1 は「Plugin の pub はゲームが呼ぶ物だけにする」と書くが、Plugin は全部写すので、3 本のどれも呼ばない pub（例: vitals の `heal`・grid-move の `push` は crate-push 以外で呼ばれない）がゲームの lint で止まる。担当が呼ばれない pub を消すと、Plugin の元がゲームごとに割れる。決め方を 1 つ書く。推し: S3 の頭で game-starter の lint の `pub-no-caller` が (a) テストからの呼び出しを数えるか (b) `src/Plugin/` を外せるかを見る。どちらも駄目なら、game-starter の lint 設定に `src/Plugin/**` を外す 1 行を足す案を人へ出す（game-starter の変更になるため）。
2. **plugin.json の `files` を消し、欄を plans/plugin.md §2.2 の 6 欄にそろえる**（§2 の 1 つ目）。
3. **Plugin のテストはゲームの Mod を引かず、写したての game-starter に 1 個だけ足して緑**を合格線に足す（§2 の 2 つ目）。
4. **pub の升の型を `Grid.Cell` にそろえ、tuple の行き来は Plugin の中に閉じる**。あわせて `push` が押した箱の前後を返すか、手触りの行を消す（§1）。
5. **§8 の 2 問は決定済み**（置き場は `/Users/abab/Desktop/plugin-samples/`・platformer はタイル当たりの純粋関数）。「決めた事」に移し、問いを空にするか、上の 1 の lint の問いに差し替える。あわせて S5 の「各 Plugin の guide の 1 行」は、人の決定（guide の行に `bin/fge plugin add <名>` の案内を付ける）に従うと**まだ無いコマンドを指す**。受け口ができるまでは guide に足さず `plugins/README.md` に「手で写す」と書くだけにする。

## 5. 直すと良い（任意）
- 合格線を flow に決める・S3 の元を 1 つにする・`plugins/**/*.flix` を engine の検査が拾うか・絵の画素の行の書き直し・画風は担当が決める（§3）。
- vitals を残す理由を 2 点に（§1）。
- platformer-body の `Settings` の単位（px と秒）と、`maxDeltaTime` 0.05（project.json）より長い dt を割る上限を同じ所に書く。
- 「口を持たない Plugin」を受け口が扱う事を §4 に 1 行（§2 の 3 つ目）。

## 6. plans/plugin.md・plugin.notes.md（人の決定）との照合
- 食い違いは無い: `code: copy`・Mod は `Plugin.<Name>`・engine の pub 0・受け口を作らず手で写す・使い捨ては git の外。
- 1 か所だけ注意: 人の決定の「guide の行に `bin/fge plugin add <名>` の案内」は、plugin add が無い今は当てはまらない（必ず直す 5）。
