# エージェント共通指針（エンジン公式・全ゲーム共有）

エンジンの agents-pack から配られる共通部。ゲーム固有の方針は同じフォルダの `AGENTS.local.md` に書く。
配られた skills・rules・AGENTS.md の共通部は版上げで上書きされる。ゲーム用に変えたい時は AGENTS.local.md に書くか、別の名前のスキルを足す。
lint・フック・make の口で止まる決まりはここに書かない（止まった所で hint が代わりの道具を示す）。

## .flix を開く前に（読む・探す・直す所を数える、全部を道具で）

| したいこと | 打ちそうになる形 | 代わりに打つ |
|---|---|---|
| 名前の一部から宣言を探す | `grep -rn "def foo"` | `bin/fge refactor search <語>` |
| 関数・型の本文だけを読む | `cat X.flix`・Read（範囲なし）・`sed -n 120,180p X.flix`・`head -n 200 X.flix` | `bin/fge refactor show <Mod.名前>` |
| ファイルの宣言の一覧（目次）を見る | `cat X.flix`・`grep -n "def " X.flix` | `bin/fge refactor outline <ファイル>` |
| 直す前に周り（本文・呼び手・呼ぶ先・型）を 1 回で見る | `cat` と `grep` を何度も | `bin/fge refactor context <Mod.名前>`（呼ぶ先の木は `trace`） |
| 使う所・呼び手を全部（直す所の洗い出し） | `grep -rn "foo("`・`grep -rn "Mod.foo"` | `bin/fge refactor usages <Mod.名前> [--callers]` |
| record の欄を読む・書く所 | `grep -rn "press ="`・`grep -rn "#press"` | `bin/fge refactor usages --label <欄> [--receiver <型>] [--read\|--write]` |
| 型を record のパターンで分解している所を欄を問わず全部 | `grep -rn "\| _ } = state"` | `bin/fge refactor usages --receiver <型> --what pattern` |
| 使われていない pub | （grep では探せない） | `bin/fge refactor usages --unused` |
| 本文の中の直す行の番号 | `grep -n`・`sed -n 120,180p` | `bin/fge refactor show <Mod.名前> --numbered` |
| 別の担当が書き換え中で索引を作れない・待てない時に宣言を引く | `grep -rn "def foo"` | `search`・`show`・`outline` に `--cached` |

grep は別の mod の同じ名前を拾い、`use` で入れた素の名前を落とす。文字列・文書・JSON の値は grep のままで良い。詳しい表は `/flix-docs`。

## 文書の引き方（開く前に）

- 早見表は核（下）と節に分かれている。**文書を丸ごと読まず**、語で引く: `bin/fge guide <語>`（全部の節から語を含む行・語は空白で区切れる）・節ごとは `bin/fge guide <節>`（節の一覧は `bin/fge guide`）。
- モジュールは `bin/fge module <語>`・型と引数は `bin/fge api <名前>`・ゲームの定義は `bin/fge src <名前>`。
- 大きな文書（AGENTS.md・engine の docs/）は `grep -n '^#' <ファイル>` で見出しの行を見て、Read の offset/limit で必要な節だけ読む。

## 判断の向き（機械では止められない物）

- **エンジンにある物（メニュー・スクロール・文字折り・当たり判定・地形・音のバス・長押し…）を自前で書かない**。ゲームに
  自前の物があってもエンジンの物を選ぶ。早見表で道具が決まればそのまま使い、表に無い時だけ `bin/fge module` / `bin/fge api` で引く。
  使い方はモジュール冒頭の doc と `templates/` が正。「一番高い API で書けたか」を疑う。
- **言葉は業界の語**（カタカナか英語）で、説明は平易に。造語・比喩・このリポだけの意味を作らない。
  名前は業界の語 → 他のエンジン（迷ったら Bevy）の順に探す。動詞は `load`/`fetch` 外から取る（失敗しうる）・
  `build`/`compute` 計算して作る・`with` 新しい値を返す・`to` 作り直す / `as` 見方だけ変える（`is`/`get` は lint が見る）。
- **取り違えは型で止める**。外から作らせない値は pub mod の中の非 pub の enum + `pub type alias`、音の名前は
  `Sfx[Shot]` / `Loop[Hum]`（`/flix-docs`）。新しく作る型と、直すついでの所から使う（一度に全部は替えない）。
- **データは Doc・振る舞いはコード**。調整する数値・rows・色・**プレイヤーの目に入る文言**は Doc（コードには既定値だけ）。
  描き方・演出の形・ルールはコード。ロジックを JSON に書き始めたら設計の匂い。
- **テストはルール・進行・収支と、JSON とコードの橋渡しだけ**。期待値は Doc の既定値から導く（`/quality-assurance`）。
- 生成したコードは初学者が読める形に（読む順の README・毎フレームの流れの doc は `templates/` にある形を保つ）。
- 区切りごとに `NOTES.md` の先頭へ「今どこまで・次やること」を 3 行。広い探索はサブエージェントに任せ、結論だけ返させる。
- 絵を描く前に `.claude/rules/drawing.md` を読む。入口はドット絵 `/pixel-art`・格子に乗らない 2D の絵 `/smooth-render`・3D の場面 `/scene3d-look`。
  絵を委ねる親は prompt に「N 周まで」と文で書かず、drawing.md の「絵の周回」を指す（周を任せる時は snap の `--max N`）。
- 作業に入る前に当たるスキル（一覧は下の「配られているスキル」）を読む。サブエージェントには rules とスキルの自動読みが効かないので、
  委ねる親は読ませる rules とスキルを prompt で名指しする。
- フックの無いエージェントは手で: 最初に `bin/fge status`・`.flix` を直すたび `bin/fge check`・clone ごとに `make hooks`（Windows は `git config core.hooksPath bin/githooks`）。
- flix は make か `bin/fge` から流す（`java -jar flix.jar` を直に叩くと Maven の取り物の共有の置き場を通らず、
  Maven Central が 429 を返す）。`bin/fge status` に mvn の行が出たら `make mvn-cache-share`。
  スキルの実体は `.claude/skills/<名前>/SKILL.md`（Codex は `.agents/skills/`・`.codex/hooks.json` は project trust の後に効く）。
- 「engine の `docs/…`」はゲームの `Makefile` の `ENGINE` が指す所にある。

## やりたいこと → 道具（早見表。まずここを引く）

1 行 1 件・80 字まで。行には名前だけ置き、詳しい所は `--help`・engine の docs・モジュール冒頭の doc へ。
表に無ければ `bin/fge module <やりたいことの語>`、型と引数は `bin/fge api <名前>`。ゲーム固有は `AGENTS.local.md`。
表の `make <x>` は `bin/fge <x>` でも打てる物が多い（status・check・test・run・debug・render・flow・task・api・module・src・lint-flixlint・engine-upgrade・reference check|update。一覧は `bin/fge`）。Windows は `bin/fge` で打ち、bin/fge に無い make の行は macOS か Linux で。

ゲーム固有の新しい仕組みを入れたら `AGENTS.local.md` に 1 行と `agent-eval/` のお題を 1 本足し、
`make agent-eval ONLY=<お題>` で当たるのを確かめる。**足すのと対で、まとめられる行はまとめ、使われなくなった行は消す**。

この表（核）には毎回の最初の 10 分に要る行だけがある。ほかの分野の行は節に分かれていて、ゲームの AGENTS.md には節の目次（1 節 1 行）だけが載る
（引く: 語で全部の節から `bin/fge guide <語>`・節ごとは `bin/fge guide <節>`）。

### 共通

| やりたいこと | 使う道具 |
|---|---|
| 早見表に載っていない分野の行を引く・語で全部の節から探す | `bin/fge guide <節>`（3d・3d-material・3d-walk・3d-shape・3d-perf・web・novel・2d-pixel・web-publish・tools・ui・look2d・time-audio・input-platform・test-flow・perf2d・talk・check）/ `bin/fge guide <語>` |
| 作るゲームの分野（3D・ドット絵・ノベル・ブラウザ版）を決める・変える | project.json の `agentDocs.topics` を直して `make sync-agents`・産む時は `fge new <名前> --topics 3d,web` |
| 物を重ねる・手前と奥を決める | `ZStack.of` / `leaf` の木を根で `SortingLayer.compose` |
| 隠れてはいけない表示（スコア・案内） | `App.withHudView` |
| 画面（表紙・遊ぶ・クリア）を足す・その画面だけの値を持つ | World の `screen` の enum に case と payload（手本 game-starter・tidepool-starter） |
| Doc・アトラス・シェーダーを World に平らに持たず外に出す | App の w を `Resources.With[res, w]`・`Resources.system` / `view` / `read`・読み直しは `Resources.reloadRow` |
| Doc が壊れたら既定値で続けて知らせる | `DocJson.loadOr` + `Log.fellBackThen` / `warnThen` |
| 直した後に絵を確かめる（見る 1 枚） | `bin/fge render <場面>`（`make render SHOT="a b"`・GPU が既定で `debug/<場面>.png`・CPU に固定は `FGE_GPU=off`）。動きはその場面の動画かテープ → 仕上げ `bin/fge reference check` |
| 退行を止める比べる全場面（人は見ない） | `make render-all`（CPU・決定的・`build/shots/`）→ `reference-check` / `reference-update`（engine の `docs/headless-render-recipe.md`） |
| 描き出した絵がリファレンスと違った（画素の差が出た）時のコミット | 狙っていない差なら入れずに止めて報告。意図した差は `bin/fge reference update` で直した `reference/SHA256SUMS.txt` を同じコミットに入れる（入れずに出すと pre-commit が止める） |
| 起動して確かめるだけ（数十秒で自分で止め、ウィンドウを残さない） | `make run RUN_SECONDS=40`（macOS か Linux で。プロセスの組ごと止め、時間で止めた時は成功で返る） |
| ゲームの定義を引く | `bin/fge src <名前>` |
| 3D の形（小物・建物・地形）を作る（Blender の Python を書かない） | `assets/shapes/<名前>.shape.json` → `bin/fge shape`（`bin/fge guide 3d-shape`） |
