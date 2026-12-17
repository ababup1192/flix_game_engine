# エージェント共通指針（エンジン公式・全ゲーム共有）

エンジンの agents-pack から配られる共通部。ゲーム固有の方針は同じフォルダの `AGENTS.local.md` に書く。
共通部（skills・rules・AGENTS.md）は版上げで上書きされる。ゲーム用の変更は AGENTS.local.md か別の名前のスキルへ書く。
lint・フック・make の口で止まる決まりはここに書かない（止まった所で hint が代わりの道具を示す）。

## .flix を開く前に（読む・探す・直す所を数える、全部を道具で）

| したいこと | 打ちそうになる形 | 代わりに打つ |
|---|---|---|
| 関数・型の本文だけを読む | `cat X.flix`・Read（範囲なし）・`sed -n 120,180p X.flix`・`head -n 200 X.flix` | `bin/fge refactor show <Mod.名前>` |
| ファイルの宣言の一覧（目次）を見る | `cat X.flix`・`grep -n "def " X.flix` | `bin/fge refactor outline <ファイル>` |
| record の欄を読む・書く所 | `grep -rn "press ="`・`grep -rn "#press"` | `bin/fge refactor usages --label <欄> [--receiver <型>] [--read\|--write]` |

## 文書の引き方（開く前に）

- **文書を丸ごと読まない**。早見表は語で引く: `bin/fge guide <語>`（全部の節から語を含む行・語は空白で区切れる）・節ごとは `bin/fge guide <節>`（節の一覧は `bin/fge guide`）。
- モジュールは `bin/fge module <語>`・型と引数は `bin/fge api <名前>`・ゲームの定義は `bin/fge src <名前>`。
- 大きな文書（AGENTS.md・engine の docs/）は `grep -n '^#' <ファイル>` で見出しの行を見て、Read の offset/limit で必要な節だけ読む。

## 判断の向き（機械では止められない物）

- **エンジンにある物（メニュー・スクロール・文字折り・当たり判定・地形・音のバス・長押し…）を自前で書かない**。
  ゲームに自前の物があってもエンジンの物を選ぶ。早見表で道具が決まればそのまま使い、表に無い時だけ `bin/fge module` / `bin/fge api` で引く。
  使い方はモジュール冒頭の doc と `templates/` が正。「一番高い API で書けたか」を疑う。
  Plugin はお題に合うものだけ使う。全候補は `bin/fge plugin list`。
- **言葉は業界の語**（カタカナか英語）で、説明は平易に。造語・比喩・このリポだけの意味を作らない。
  名前は業界の語 → 他のエンジン（迷ったら Bevy）の順に探す。動詞は `load`/`fetch` 外から取る（失敗しうる）・
  `build`/`compute` 計算して作る・`with` 新しい値を返す・`to` 作り直す / `as` 見方だけ変える（`is`/`get` は lint が見る）。
- **取り違えは型で止める**。外から作らせない値は pub mod の中の非 pub の enum + `pub type alias`、音の名前は
  `Sfx[Shot]` / `Loop[Hum]`（`/flix-docs`）。新しく作る型と、直すついでの所から使う（一度に全部は替えない）。
- **データは Doc・振る舞いはコード**。調整する数値・rows・色・**プレイヤーの目に入る文言**は Doc（コードには既定値だけ）。
  描き方・演出の形・ルールはコード。ロジックを JSON に書き始めたら設計の匂い。
- **テストはルール・進行・収支と、JSON とコードの橋渡しだけ**。期待値は Doc の既定値から導く（`/quality-assurance`）。
- 生成したコードは初学者が読める形に（読む順の README・毎フレームの流れの doc は `templates/` にある形を保つ）。
- 区切りごとに `NOTES.md` の先頭へ「今どこまで・次やること」を 3 行書く。広い探索はサブエージェントに任せ、結論だけ返させる。
- 絵を描く前に `.claude/rules/drawing.md` を読む。入口はドット絵 `/pixel-art`・格子に乗らない 2D の絵 `/smooth-render`・3D の場面 `/scene3d-look`。
  絵を委ねる親は prompt に「N 周まで」と文で書かず、drawing.md の「絵の周回」を指す（周を任せる時は snap の `--max N`）。
  **敵を図形と乱数で作らない・commit 前に別の担当が批評**（`/pixel-art`）。
- 作業に入る前に当たるスキル（一覧は下の「配られているスキル」）を読む。サブエージェントには rules とスキルの自動読みが効かないので、
  委ねる親は読ませる rules とスキルを prompt で名指しする。
- フックの無いエージェントは手で: 最初に `bin/fge status`・`.flix` を直すたび `bin/fge check`・clone ごとに `make hooks`（Windows は `git config core.hooksPath bin/githooks`）。
- flix は make か `bin/fge` から流す（`java -jar flix.jar` を直に叩くと Maven Central が 429 を返す）。
  `bin/fge status` に mvn の行が出たら `make mvn-cache-share`。スキルの実体は `.claude/skills/<名前>/SKILL.md`（Codex は `.agents/skills/`・`.codex/hooks.json` は project trust の後に効く）。
- 「engine の `docs/…`」はゲームの `Makefile` の `ENGINE` が指す所にある。

## ライブエディタ連携（起動・AIメモ・flow）

- 一覧の「ライブエディタを開く」で Web ビルドし、Stop フックで更新。フックが無効なら作業後に「Web ビルドを更新」。並行ビルド禁止。ユーザーが停止したら再起動しない。
- ダッシュボードを使わない場合だけ、`bin/fge export-web . --telemetry --no-browser-check --reuse` のあと `bin/fge live --status` を確認し、未起動なら `bin/fge live .` をバックグラウンドで起動する。別のゲームが起動中なら `--new-port` を使う。単独起動のエディタはダッシュボードの管理外。
- 画像や区間の操作記録は `bin/fge guide AIメモ` を参照。
- **「AIメモを見て」**：`debug/ai-memos/inbox.json` を読み、読込時に `activity.json` 先頭へ `kind:"read"` を記録 → 修正＆テスト通過 → 済んだメモを `archive.json` 先頭へ（`archivedAt` / `summary` 付き）移し、`activity.json` 先頭へ `kind:"applied"` を追記する。
- **flow 作成**：指示されたら `flows/<id>.flow.json`（`id`, `name`, `description`, `seekFrame`, `expect.events`, `steps`）へ保存する。

## やりたいこと → 道具（早見表。まずここを引く）

表に無ければ `bin/fge module <やりたいことの語>`、型と引数は `bin/fge api <名前>`。ゲーム固有は `AGENTS.local.md`。

### 共通

| やりたいこと | 使う道具 |
|---|---|
| 早見表に載っていない分野の行を引く・語で全部の節から探す | `bin/fge guide <節>`（節の一覧は `bin/fge guide`）/ `bin/fge guide <語>` |
| 作るゲームの分野（3D・ドット絵・ノベル・ブラウザ版）を決める・変える | project.json の `agentDocs.topics` を直して `make sync-agents`・産む時は `fge new <名前> --topics 3d,web` |
| 動きと音のタイミングを合わせる | 同じ演出の進捗と SE は `Timeline`、更新中のイベントは `Emit`。手書きする前に `bin/fge guide time-audio` |
| 物を重ねる・手前と奥を決める | `ZStack.of` / `leaf` の木を根で `SortingLayer.compose` |
| 隠れてはいけない表示（スコア・案内）・押せるボタンと板 | `App.withHudView`・ボタンと板は `UiButton`（`make` は描いて押されたかを返す・入力を World で読む作りは `isHovered` と `panel`） |
| 画面（表紙・遊ぶ・クリア）を足す・その画面だけの値を持つ | World の `screen` の enum に case と payload（手本 game-starter・tidepool-starter） |
| Doc・アトラス・シェーダーを World に平らに持たず外に出す | App の w を `Resources.With[res, w]`・`Resources.system` / `view` / `read`・読み直しは `Resources.reloadRow`（game-starter は `Res.docRows` の行から作る） |
| Doc が壊れたら既定値で続けて知らせる | `DocJson.loadOr` + `Log.fellBackThen` / `warnThen` |
| 直した後に絵を確かめる（見る 1 枚） | `bin/fge render <場面>`（`make render SHOT="a b"`・GPU が既定で `debug/<場面>.png`・CPU に固定は `FGE_GPU=off`）。動きはその場面の動画かテープ → 仕上げ `bin/fge reference check` |
| 直す前と後で絵が変わったかを確かめる（PNG を何度も読まない） | 先に `bin/fge digest <前.png> <後.png>`（フォルダどうしも可）で差の画素数を出し、差が無い・狙い通りの所だけなら目で見ない。目で見るのは 1 場面につき直す前と後の 1 回ずつで、同じ PNG を読み直さない（読んだ絵は以後の返答ごとに読み直され、トークンを食う） |
| 退行を止める比べる全場面（人は見ない） | `make render-all`（CPU・決定的・`build/shots/`）→ `reference-check` / `reference-update`（engine の `docs/headless-render-recipe.md`） |
| 描き出した絵がリファレンスと違った（画素の差が出た）時のコミット | 狙っていない差なら入れずに止めて報告。意図した差は `bin/fge reference update` で直した `reference/SHA256SUMS.txt` を同じコミットに（無いと pre-commit が止める） |
| 起動して確かめるだけ（数十秒で自分で止め、ウィンドウを残さない） | `make run RUN_SECONDS=40`（macOS か Linux で。プロセスの組ごと止め、時間で止めた時は成功で返る） |
| ゲームの定義を引く | `bin/fge src <名前>` |
| 3D の形（小物・建物・地形）を作る（Blender の Python を書かない） | コードなら `Mesh3dShapes`（box・cylinder・cone・plane・transformed）・Blender があれば `assets/shapes/<名前>.shape.json` → `bin/fge shape`（`bin/fge guide 3d-shape`） |
