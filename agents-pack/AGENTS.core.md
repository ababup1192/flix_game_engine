# エージェント共通指針（エンジン公式・全ゲーム共有）

## ゲームの機能を選ぶ

1. 新規制作は `bin/fge plugin list brief` で Kit → Feature → Core の全概要を一度読む。依頼を責務に分け、各責務に合う候補を分類をまたいで選ぶ。Kit と重複する機能や、ジャンルから推測しただけの機能は選定に含めない。
2. 初回と選定変更時のみ、編集前に一覧末尾のIDで `bin/fge plugin plan <ID> 名前=役割 ...` を実行。追加なしなら `none=理由`。初期装備と自動依存を除き、以前の選定も含める。IDがない旧版では省略。
3. 設計だけならここまで。実装時は候補だけ `bin/fge plugin info <名前>`。関連は条件に合うものを1段だけ確認。型は `bin/fge plugin api <名前> [語]`。必要なものだけ `bin/fge plugin add <名前>`（依存は自動）。接続後に `bin/fge plugin audit` で参照を確認。
4. 足りない機能は `bin/fge guide <語>` → `bin/fge module <語>` → `bin/fge api <名前>`。公開情報で挙動が分からない時だけエンジンの該当定義を読む。既存機能と重なる実装を増やさない。

ゲームや選んだ部品の .flix は `bin/fge refactor search <語>` / `outline <ファイル>` で絞り、`show <Mod.名前>` で必要な定義だけ読む。参照元は `usages <Mod.名前>`、record 欄は `usages --label <欄>`。

## 遊びの検証

ステージを作るときは、プレイヤーが何を見てどう判断するかを区間ごとに変える。クリア入力を flow に残し、主役の操作を抜いた場合、同じ手順の反復、失敗からの再挑戦を比較する。測り方は `/quality-assurance` の「遊びの検証」。

## BGM はこのゲームのために作る

- **BGM は必ずゲームごとに新しく作る。** テンプレート・見本・ほかのゲームの曲を、そのままでも、速さや音色だけ変えても使わない。スターターには曲が入っていない。
- 絵の画風が決まったら、完成前に作る: 使う場面ごとに「場所・気分・速さ・楽器・主題になる短い動機」を決める → 作曲する → project.json の `sounds` と ゲームの `Sound` に足す → `bin/fge bgm plan 曲名="使う場面とイメージ"`。手順は `bin/fge guide BGM`。
- 作曲の方法は選んでよい（台本 `*.snd.star`・音楽を作れる別のエージェントや道具）。外の素材曲は、人が指定した時だけ使う。
- BGM を使わない作品は `bin/fge bgm plan none="理由"`。計画も曲も無い、またはスターターの曲のままなら `bin/fge lint` とコミットが止まる。後回しにするために `none` を使わない。

## カタログはどのゲームにも作る

- 部品・ルール・敵・武器・道具の名前と絵と値の一覧。スターターの見本（`src/dev/catalog/`）へ足す。書き方は `docs/game-catalog.md`。
- **作ったその時に足す**: 名前の enum に case → 絵と説明 → 使う Doc の値を `docFact` で指す。描く物は `NamedItems.named`（背景は `unnamed`）へ、`Ui` の部品は `|> NamedItems.withUiName(名前)`。
- 敵・武器・道具の 1 枚目は**その物が大きく写る絵**（2D は `onScreen()`・`drawing`、3D は `model`・`glbNode`）。動きは `withPictures` で 2 枚目に。
- 仕上げは、ほかの直しを済ませてから `bin/fge catalog build` を 1 回 → `bin/fge lint`。
- 入口や名前が無い・「スターターの見本」の説明のままならコミットが、絵や値の載せ忘れは lint が止める。Doc にも enum にも無い物は見つからないので、完成前に遊びに出る物と照らす。

## 実装と確認

作業に関係するスキルだけ `.claude/skills/<名前>/SKILL.md` から読む。

- **画面を書く前に本文と題名の書体を選ぶ**: `bin/fge font search`→`preview`→`add`（`guide 書体`）。
- **言葉は業界の語**（カタカナか英語）で、説明は平易に。造語・比喩・このリポだけの意味を作らない。
  名前は業界の語 → 他のエンジン（迷ったら Bevy）の順に探す。動詞は `load`/`fetch` 外から取る（失敗しうる）・
  `build`/`compute` 計算して作る・`with` 新しい値を返す・`to` 作り直す / `as` 見方だけ変える（`is`/`get` は lint が見る）。
- **取り違えは型で止める**。外から作らせない値は pub mod の中の非 pub の enum + `pub type alias`、音の名前は
  `Sfx[Shot]` / `Loop[Hum]`（`/flix-docs`）。新しく作る型と、直すついでの所から使う（一度に全部は替えない）。
- **データは Doc・振る舞いはコード**。調整する数値・rows・色・**プレイヤーの目に入る文言**は Doc（コードには既定値だけ）。
  描き方・演出の形・ルールはコード。ロジックを JSON に書き始めたら設計の匂い。
- ルール、操作の受付時間、衝突、データとの接続は `/quality-assurance` を参照。変更単位で `bin/fge check` と関連テストを実行する。
- 絵を描くときは `.claude/rules/drawing.md` と該当スキル（`/pixel-art`、`/smooth-render`、`/scene3d-look`）を使い、見た目を変えたら `bin/fge render --all` で確認。
- ゲーム固有の方針は `AGENTS.local.md` に書く。共通部は同期で更新。

## ライブエディタ連携（起動・AIメモ・flow）

- 一覧の「ライブエディタを開く」で Web ビルドし、Stop フックで更新。フックが無効なら作業後に「Web ビルドを更新」。並行ビルド禁止。ユーザーが停止したら再起動しない。
- ダッシュボードを使わない場合だけ、`bin/fge export-web . --telemetry --no-browser-check --reuse` のあと `bin/fge live --status` を確認し、未起動なら `bin/fge live .` をバックグラウンドで起動する。別のゲームが起動中なら `--new-port` を使う。単独起動のエディタはダッシュボードの管理外。
- 画像や区間の操作記録は `bin/fge guide AIメモ` を参照。
- **「AIメモを見て」**：`debug/ai-memos/inbox.json` を読み、読込時に `activity.json` 先頭へ `kind:"read"` を記録 → 修正＆テスト通過 → 済んだメモを `archive.json` 先頭へ（`archivedAt` / `summary` 付き）移し、`activity.json` 先頭へ `kind:"applied"` を追記する。
- **flow 作成**：指示されたら `flows/<id>.flow.json`（`id`, `name`, `description`, `seekFrame`, `expect.events`, `steps`）へ保存する。

## やりたいこと → 道具

### 共通

| やりたいこと | 使う道具 |
|---|---|
| 早見表に載っていない分野の行を引く・語で全部の節から探す | `bin/fge guide <節>`（節の一覧は `bin/fge guide`）/ `bin/fge guide <語>` |
| 作るゲームの分野（3D・ドット絵・ノベル・ブラウザ版）を決める・変える | project.json の `agentDocs.topics` を直して `make sync-agents`・産む時は `fge new <名前> --topics 3d,web` |
| 動きと音のタイミングを合わせる | 同じ演出の進捗と SE は `Timeline`、更新中のイベントは `Emit`。手書きする前に `bin/fge guide time-audio` |
| 物を重ねる・手前と奥を決める | `ZStack.of` / `leaf` の木を根で `SortingLayer.compose` |
| 画面の UI（ボタン・確認の窓・一覧・HUD） | `App.withUi({ view = view, update = update }, app)` と `Ui.button` / `Ui.confirm` / `Ui.list`（`bin/fge guide ボタン`）。世界の絵に重ねるだけの表示は `App.withHudView` |
| 画面（表紙・遊ぶ・クリア）を足す・その画面だけの値を持つ | World の `screen` の enum に case と payload（手本 game-starter） |
| Doc・アトラス・シェーダーを World に平らに持たず外に出す | App の w を `Resources.With[res, w]`・`Resources.system` / `view` / `read`・読み直しは `Resources.reloadRow`（game-starter は `Res.docRows` の行から作る） |
| Doc が壊れたら既定値で続けて知らせる | `DocJson.loadOr` + `Log.fellBackThen` / `warnThen` |
| 直した後に絵を確かめる（見る 1 枚） | `bin/fge render <場面>`（`make render SHOT="a b"`・GPU が既定で `debug/<場面>.png`・CPU に固定は `FGE_GPU=off`）。動きは動画かテープ → 仕上げ `bin/fge reference check` |
| 直す前後で絵が変わったか確かめる（PNG を何度も読まない） | 先に `bin/fge digest <前.png> <後.png>`（フォルダどうしも可）で差の画素数を出し、差が無い・狙い通りなら見ない。見るのは 1 場面で前後 1 回ずつ・読み直さない（読んだ絵は毎返答トークンを食う） |
| 退行を止める比べる全場面（人は見ない） | `make render-all`（GPU が既定・`build/shots/`・登録した時と同じ機械で比べる）→ `reference-check` / `reference-update`（engine の `docs/headless-render-recipe.md`） |
| 描き出した絵がリファレンスと違った（画素の差が出た）時のコミット | 狙っていない差なら入れずに止めて報告。意図した差は `bin/fge reference update` で直した `reference/SHA256SUMS.txt` を同じコミットに（無いと pre-commit が止める） |
| 起動して確かめるだけ（数十秒で自分で止め、ウィンドウを残さない） | `bin/fge run --seconds 40`（プロセスの組ごと止め、時間で止めた時は成功で返る） |
| ゲームの定義を引く | `bin/fge src <名前>` |
| 地形・ダンジョン・町など、毎回変わる物の自動生成 | 先に `bin/fge guide procgen` |
| 3D の形（小物・建物・地形）を作る（Blender の Python を書かない） | コードなら `Mesh3dShapes`（box・cylinder・cone・plane・transformed）・Blender があれば `assets/shapes/<名前>.shape.json` → `bin/fge shape`（`bin/fge guide 3d-shape`） |
