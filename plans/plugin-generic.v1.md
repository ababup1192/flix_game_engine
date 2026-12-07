# スパイクが毎回自前で書いた汎用の物をプラグインにする（第 1 版）

2026-12-07・計画だけ（未着手）。置き場は `plugins/<名前>/`（`code: copy`・`bin/fge plugin add` で写す）。engine の .flix は触らない。

## なぜ（スパイク 7 本の自作の数え）

RPG のスパイク b・c1・c2・d1・d2・e1・e2 の `src/` を数えた（`src/dev`・`src/doc` は除く）。

| 自前で書いた物 | 本数 | 例 | engine・plugins に今ある物 |
|---|---|---|---|
| 音の名前と配線（Sound.flix） | 7/7 | 13〜57 行 | → `plans/starter-sound.md` でスターターへ（プラグインにしない） |
| メニューのカーソル（上下・決める・戻る・窓の重なり） | 7/7 | Battle・Shop・Talk・View に散らばる | `UiMenu`（UiStore の木が前提。7 本とも使っていない） |
| 種つきの乱数（同じ種から同じ並び） | 7/7（Battle で使う） | e2 Rng.flix 22 行・d2 Dice.flix 18 行・他は World/Battle に埋め込み | `RandomUtil.pick` は `Math.Random`（毎回変わる。flow の再生・セーブで結果がそろわない） |
| 文字の地図（1 字 1 マスの行 → マスの種類・出入り口の位置） | 6/7 | e1 Maps 191 行・e2 Maps 249 行・c1 Maps 144 行 | 無い（grid-move・grid-pick は地図を受け取る側） |
| セーブ | 7/7 | 42〜77 行 | `save` がある（d1・d2・e1・e2 は使った） |
| Pad（1 フレームの入力の形） | 6/7 | 18〜42 行 | ゲームの Controls・KeysDoc と組なので、ゲーム側に残す |
| 台詞の窓 | 4/7 | | talk の計画（plans/plugin.md）が持つ |
| 戦闘・店・仲間・成長 | 7/7 | | RPG だけの物。プラグインにしない |

## 作る 3 個（良きサイズ: 1 個 60〜200 行＋テスト。今の 5 個は 91〜418 行）

### 1. `rng` — 種つきの乱数（小・60〜90 行）

- `Plugin.Rng.Rng`（種の値）・`next(r): (Int32, Rng)`・`range(lo, hi, r)`・`chance(percent, r)`・`pick(list, r)`・`shuffle(list, r)`。純粋（effect なし）。
- World に `Rng` を持たせる。flow の再生とセーブで同じ結果になる（`Math.Random` を使わない理由を WhyNot に 1 行）。
- 先に確かめる: engine に種つきの乱数が無いこと（`bin/fge refactor search Random`・`seed`）。あれば作らず、`guide` の行で案内するだけにする。

### 2. `menu` — 項目の並びのカーソル（中・120〜180 行）

- `Plugin.Menu.Menu`（項目の数・選んでいる位置・巻き戻すか）・`move(delta, m)`・`select(m): Option[Int32]`。
- 窓の重なり（戦闘の「たたかう → どうぐ → 誰に」）: `Plugin.Menu.Stack` に `push`・`pop`（戻る）・`top`。
- 入力はゲームの Pad を知らない: `MenuInput = { move: Int32, confirm: Bool, cancel: Bool }` を受け、`step(input, stack): (Stack, Option[Picked])`。
- 絵は持たない（描くのはゲームの View。行の位置とカーソルの位置だけを返す `rowOf(i)`）。
- `UiMenu` との違いを README に 1 行（UiStore の木を組まないゲーム向け）。

### 3. `text-tilemap` — 文字の行で書く地図（中・100〜160 行）

- Doc の `rows: List[String]` と字の表 `legend: Map[Char, t]` から `Grid`（マスの種類）を作る。
- 行の長さがそろわない・表に無い字は、`Result` で「何行目の何字目」を返す（Doc の誤りを起動時に言う）。
- 特別な字の位置を集める: `positionsOf(ch)`（出入り口・町の人・宝箱）。
- `grid-move` の `canEnter` へ渡せる形（`isSolid(cell)`）を返す。2 つを組む例を `usage` に書く。

## 入れない物

- Pad・音（ゲーム側とスターター側）・talk（別の計画）・戦闘や店（RPG だけの物）。
- 文への値の差し込み（`"{0}が あらわれた！"`）: 1/7・10 行。talk の計画へ回す。
- `plugin add` の仕組みの変更（今の `copy` のままで足りる）。

## 届け方（道具の出力から引ける）

- `bin/fge plugin list` に 3 行が出る（summary に「何を自前で書かずに済むか」）。
- `bin/fge guide plugin` の一覧の行と、`guide time-audio` ではなく各分野の行（乱数・地図）から `plugin add <名前>` へ向ける。
- AGENTS.core.md には足さない。

## 段（1 個ずつ。1 個 1 コミット。java・go を回すのは同時に 1 人）

前提: スパイク e1・e2 が終わってから。`plans/starter-sound.md` と同じ担当なら順番に、別なら worktree を分ける（触るファイルが重ならない）。

1. `rng`（engine に同じ物が無いかを最初に確かめる）。
2. `text-tilemap`（e1・e2 の Maps.flix の形と、grid-move に渡す所を見て型を決める）。
3. `menu`（e1・e2 の Battle・Shop のカーソルの書き方を見て、窓の重なりの要る所を決める）。
- 各段: `plugins/<名前>/`（plugin.json・src/Plugin/<名前>.flix・test/）→ `bin/fge plugin check` → 使い捨てのゲームに `plugin add` して check・test が緑 → 案内の行 → コミット。
- テストは 1 テスト 1 アサート。ゲームの Mod を引かない（README の決まり）。

## 測り

次のスパイクで、3 個に当たる物を自前で書いた行数（今は Maps 144〜249 行・乱数 18〜22 行＋埋め込み・カーソルは散らばり）と、`plugin add` した数。

## 規模

3 個で .flix 280〜430 行＋テスト。engine の .flix・スターターは触らない。
