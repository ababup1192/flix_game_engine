# UI（ui.json・メニュー・スクロール・会話ウィンドウ・フォーカス・ツールチップ）

> [docs/module-index.md](../module-index.md) の分野の 1 つ。1 行 = 1 件で、`make module Q=<語>` が行ごとに引く。
> 型と引数は `make api Q=<名前>`、使い方は `engine_world/src/<名前>.flix` 冒頭の doc。

## やりたいこと → モジュール

| やりたいこと | モジュール |
|---|---|
| メニューを作る（項目列・カーソル・ハイライト） | UiMenu |
| 表示範囲より長い内容をスクロールで覗く（ログ・履歴・一覧） | UiScroll |
| 文章を幅で行に折る（折り返し・wrap）・描く前に行数を数える | RichText（wrapLinesBy） |
| 固定スロットに可変個の項目を流し込む | UiSlots |
| 窓の大きさを中の文章に合わせる（折り返して行が増えても下枠に被らない・文字送り中も窓を伸ばさない） | Flex（wrappedText / wrappedTextShowing）/ TextDraw（wrappedSize） |
| UI を JSON（ui.json）で宣言する | UiDoc / UiSpec |
| 宣言した UI の「名前 → 画面上の矩形」を引く（当たり判定を宣言と共有） | UiDoc（rectsOf / renderWithRects）/ Flex（keyed） |
| UI の箱にドット絵の皮を着せる（九分割スキン。box の skin） | UiExtract（boxPlacedItems）/ UiDoc |
| UI 要素を並べる・整列する | UiLayout / Flex |
| UI の文字欄に実行時の値を差し込む | UiBinding |
| 会話ウィンドウ・文字送りを出す | UiDialog / UiTypewriter（実例: `engine_world/test/TestUiDialog.flix`・`engine_world/test/TestUiTypewriter.flix`） |
| 会話のシナリオを .yarn（Yarn Spinner の部分集合）で書く・台詞と選択肢を順に出す・話し手やタグを語彙で止める | Yarn（`bin/fge yarn build` が書いた木を loadOr・語彙は vocabJson）/ YarnRunner（start・startAt（.yarn の行まで進める）・step・trace）（実例: `engine_world/test/TestYarnNovel.flix`・`engine_world/test/TestYarnCommands.flix`） |
| 台本の変数（`$x`）と訪れた数を持ち越す・ゲームから読む／書く・セーブに入れる | YarnStorage（empty・get・set・visitCountOf・toJson・fromJson）/ YarnRunner（startWith・storageOf・withStorage・valueOf） |
| 台本の行の一覧・「ここから遊ぶ」の始める行・台詞の直し（edit./was./spk.）を当てる・status の `vars=` `talk=` の語・`POST /vars` の handler | YarnLines（rowsOf・startLineOf・sayLineBefore・textHashOf）/ YarnPatch（fromArgs・applyTo・applyLine）/ YarnStorage（statusWordOf・varsHandler）/ YarnRunner（statusWordsOf）/ Yarn（mapLines）。書式は docs/live-device.md |
| ノベルのセーブ・ロード（読んでいる所に栞を挟み、同じ行・同じ変数から読み直す） | YarnRunner（bookmarkOf・resume・bookmarkToJson・bookmarkFromJson）（実例: `engine_world/test/TestYarnRunner.flix`） |
| 台本のコマンドの引数を表で書く（位置は 2 つまで・ほかは key=value・"…"）・型付きで読む・vocab.json に書き出して build で型と Doc の名前を見る | YarnCommands（spec・parse・toJson・fromJson）/ YarnCommands.Param（num・time・ease・choice・name・flag・at・required・default・orWords・orNames・list・oneOf・erase・get・getOpt）（見本: `go/internal/yarn/testdata/command-args.json`・実例: `engine_world/test/TestYarnCommands.flix` の表） |
| 台詞にルビ（ふりがな）を振る（`[ruby=よみ]字[/ruby]`）・ルビつきで折って描く・行数を数える | Yarn（rubiesOf）/ RichText（placeRuby・rubyLineCountBy。句読点は行頭に送らずぶら下げる）（実例: `engine_world/test/TestRichText.flix`） |
| マウスの下の UI 要素を知る | UiFocus。UiDoc の画面の各要素の画面矩形は layoutRects |
| 絵の上に散らばった選べる物を矢印・Tab・ホバーで巡る（キーのフォーカスとホバーを 1 つにする・:focus-visible の枠） | UiFocusNav（Target の列を作るだけ。UiDoc の画面は targetsOfUi。並びの決まったメニューは UiMenu） |
| 説明の窓（ツールチップ）を見ている物の脇の、画面からはみ出さず他の物に重ならない所へ置く | UiTooltip（computePlacement。脇に余地が無い画面は Side.Over で見ている物の上に重ねる。窓の字を折るのは RichText.wrapLinesBy） |
| meta "prefix/N" から番号を読む | UiMeta |
| flexbox・CSS 風・アンカー（Control node・Anchor・レイアウト）で UI を並べる | UiLayout / Flex / Anchor |
| HP バー・体力・プログレスバー・ゲージ・スコアの HUD（ステータスウィンドウ） | `Ui.progressBar`・`Ui.anchor`（見本は `bin/fge guide HUD`） |
| 古い ui.json の画面へ値を結び付ける（UIバインド） | UiWidget / UiBinding |
| 画面の UI の部品が出る・消える・場所が替わる時に動かす（トゥイーン・トランジション） | `Ui.appear` / `Ui.appearEach` / `Ui.animated`（細かくは `Ui.presence`・`Ui.Presence`・`Ui.Motion`。`Ui.key` を付ける） |
| ボタン・確認の窓・一覧・HUD の画面（GUI・メニュー・設定・店） | `App.withUi({ view = view, update = update }, app)` と `Ui.button` / `Ui.confirm` / `Ui.list`（当たり・選び・音はエンジン） |
| 字が枠に入らない時の縮め方・折り返し・省略（数は途中で切らない） | `UiTheme.withFit(role, Fit.Cut / Wrap / Whole, theme)`・1 つの字だけなら `Label.minScale` / `maxLines` |
| 絵と字のカード（店の品・持ち物・ステータス）・面の余白と中の空きをテーマに持つ | `Ui.card(名前, 子)` と `UiTheme.withBox(名前, UiTheme.box(), theme)` |
| 画面の UI にアイコン・絵を 1 枚置く（縦横の比を保つ） | `Ui.image(テクスチャ名, 大きさ)`（描く物だけなら `Render.fitted(箱, Sprite)`） |
| 中の字をまとめて左右の中央・右にそろえる | `Ui.textAlign(v, node)` |
| 役割の字に色・影・縁・色の段（グラデーション）を付ける | `UiTheme.withInk(f, theme)`（色）・`UiTheme.withTextLayers(role, LayerStyle, theme)`（影・縁・色の段。面の上でも付く。層は字の枠の外へ描くので、字の位置も大きさも変わらない。枠の線のある面と押せる面だけ、字と線（選択の印）の間を層の広がりぶん以上空ける。`Label.rich(Off)` は全部切る）。勝ち負け: 使えない ＞ spans の色 ＞ 層の色の段 ＞ `withInk` ＞ `TextStyle.ink` |
| 役割を足す（`Custom`）・読みやすさを確かめる | `UiTheme.withText(Role.Custom(名前), ..)`。字の大きさの段は 6 まで（10% 以内は同じ段）。`UiTheme.check(theme)` が Nil |
| 古い口: 世界の絵の中の clickable box を 1 呼びで描く（GUI.Button・Button ノード） | UiButton（make・panel。新しい画面は `App.withUi`） |
| スクロールビュー（ScrollContainer・ScrollView） | UiScroll |
| リッチテキスト（BBCode・TextMeshPro・色や大きさを文の途中で変える） | RichText |
| 文字を描く（文字描画・draw_string・日本語の字の表） | TextDraw / FontAtlas / JoyoKanji |
| ドット絵の字がにじむ・ぼやけるのをくっきり描く（アンチエイリアスを切る） | project.json の `fonts[]` に `"antialias": false`（書体ごと・字と縁とぼかし無しの影が二値になる） |
| インベントリ・アイテムスロット・ドラッグ&ドロップの UI | UiWidget / UiLayout / UiScroll / TileState |
| メニュー・フォーカス移動（キーとパッドで項目を選ぶ） | UiMenu / UiFocus / UiFocusNav |
| 文字送り・タイプライター（typewriter）・会話イベント・選択肢 | UiTypewriter / UiDialog / Yarn |

## モジュール 1 行紹介

- **UiDoc** — ui.json 方言の唯一のパーサ。JSON のノード木を Spec へ読み取る。
- **UiSpec** — UiDoc の Spec を UiStore 向けに射影し、spawn / リロードを担う宣言層。
- **UiStore** — UI を作る「部品ごとの表」の束と、その足し引きの基本操作。
- **UiLayout** — 縦か横に並べる指定から、各 UI 要素の画面上の矩形を自動で決める。
- **Flex** — 宣言的なノード木を UiLayout でレイアウトし、描画物の列に落とす薄い汎用層。
- **Ui** — `App.withUi` に渡す画面の部品の木（ボタン・確認の窓・一覧・HUD）。
- **UiButton** — 古い口。clickable box と板を矩形 1 つで描く（枠・地・中央の字）。make は押されたかも返す。入力を World で読む作りは、入力側で `isHovered`、描く側で `panel` と字を使う。
- **UiWidget** — UI 要素の「見た目の中身」（箱・文字・スプライト）の属性と操作。
- **UiShape** — 図形 widget の共有語彙（circle / star / line などのパラメトリック図形）。
- **UiExtract** — 配置と表示可否が決まった UI を、描画部が食べられる絵の列に変換する。
- **UiRender** — UI 全体を毎フレーム、そのまま描ける絵の列に変換する入口。
- **UiHierarchy** — UI entity の親子ツリー走査（完全純粋）。
- **UiFocus** — マウス座標の下にある一番手前の UI 要素を見つけて返す。layoutRects で UiDoc の画面の各要素の画面矩形も引ける（hitTestUi と UiFocusNav.targetsOfUi が同じ枠を見る）。
- **UiFocusNav** — 画面の選べる物を名前付きで登録すると、矢印キー・Tab・マウスのホバーでフォーカス（いま見ている物）が巡る。
- **UiTooltip** — 説明の窓（ツールチップ）を、見ている物の脇の「画面からはみ出さず、大事な物に重ならない」所へ置く。
- **UiBinding** — UI のテキスト欄に付けた「差し込み名」を実行時の値に置き換える。
- **UiSlots** — ui.json に用意した固定数のスロットへ、可変個の項目を先頭から流し込む。
- **UiMenu** — 選択メニュー共通の「項目の並べ方」「選択中の見せ方」「カーソルの動かし方」。
- **UiScroll** — 表示範囲より長い内容を位置ひとつで覗く共通の勘定（末尾基準 offset・両端 clamp・▲▼判定）。
- **UiCheck** — 画面の UI の間違い（はみ出し・鍵の重なり・字の欠け）を、描かずに一覧で返す。テストで `UiCheck.issuesOf(cfg, 画面)` が Nil かを見る。
- **UiFonts** — `Ui` が字の幅を測るフォントの表。使う名前は `UiFonts.names(themes)` で `App.withFonts` へ渡す。
- **UiHost** — `App.withUi` の画面を 1 コマ進めて描くエンジンの中の部品。ゲームからは呼ばない。
- **UiMeta** — UI の目印（meta 文字列）の共通の読み方（接頭辞 + 番号）。
- **UiDialog** — 会話ウィンドウの中身（誰が・何を・どこまで見せたか）と、その進め方。
- **UiTypewriter** — 文章を 1 文字ずつ現す「文字送り」の進み具合を持つ小さな値。
- **Yarn** — 会話のシナリオ（.yarn を Go の `bin/fge yarn build` が書いた木の JSON）を読む codec と、check が読む語彙の書き出し。
  分岐の全体と各ノードの演出の流れは `bin/fge yarn graph <シナリオのフォルダ>`（1 ファイルの HTML・`--json` で中身）で見る。
  ライターが読むシナリオ原稿は `bin/fge yarn script <シナリオのフォルダ>`（Markdown）、直した原稿は `--diff <直した.md>` で差分を .yarn の行へ反映する形で出す（〔〕の言葉はフォルダの script-notes.json か .yarn の冒頭のコメントの演出の一覧）。
  台詞の強制の改行は .yarn に `\n` と書く（木の字に改行が入り、RichText・Text がそこで行を変える。字の `\n` は `\\n`）。
- **YarnCommands** — コマンド 1 つの引数の表（Spec）と、表で引数を読む口（parse → Param.get）・vocab.json の commands への書き出し（toJson）。build の検査と実行時の読み方が同じ表から出る。
- **YarnRunner** — シナリオの木を直に辿り、台詞・選択肢・コマンド・終わりの出来事を返す純粋な実行器（`<<wait>>` は型で分けた時計の時刻で待つ）。
