### 重なり・UI・字の窓
summary: 重なり順・UI の当たり・字の窓・レターボックス
keywords: ZStack, y ソート, hit, modal, UiFocus, UiTooltip, Flex.wrappedText, レターボックス
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| ボタン（押せる物・決定。画面の UI の入口） | `App.withUi({ view = view, update = update }, app)`・view は `Ui.button("始める", start)` などの部品の木・押した msg は update が受ける（当たり・選び・キーとパッドはエンジン） |
| 確認の窓（はい・いいえ・終了しますか） | `App.withUi` の view で `Ui.confirm({ question = "やめますか", yes = ("やめる", quit), no = ("もどる", back) })`（出すかは World が持つ。画面全体を覆い後ろは押せない） |
| 一覧（持ち物・店・セーブの並び） | `App.withUi` の view で `Ui.list("items", 件数, i -> Ui.text(Ui.Role.Body, 名前(i)) \|> Ui.onPress(pick(i)))`（送りと選びはエンジン。画面ごとの Msg は `Ui.map` でまとめる） |
| HUD のカードを横に並べて高さをそろえる | `Ui.row(カードの列) \|> Ui.align(Ui.Align.Stretch)`（書かないと中身の高さのまま中央に並び、上下がそろわない） |
| 確認の窓を遊びの画面に重ねる | 画面の `Ui.column` の子に `Ui.confirm(..)` を足す（出さない時は `Ui.none()`）。`Ui.stack` で包むなら `\|> Ui.fill` を付ける（無いと画面が中身の大きさに縮んでずれる） |
| 自分で描いた絵を画面の UI に入れる | `App.withGeneratedTextures` で作って `Ui.image`。面の飾りは `UiTheme.withFrame`、部品の無い所は `App.withHudView`（`Ui.canvas` は `App.withUi` の画面では描かない） |
| 絵と字のカード（店の品・持ち物・ステータス） | `Ui.card("item", 子)`。余白と中の空きはテーマの `UiTheme.withBox("item", UiTheme.box(), theme)`（名前は withBox に必ず書く。後から `Ui.variant` を付けると名前が消える）。下の見本 |
| 画面の UI にアイコン・絵を 1 枚置く | `Ui.image("coin", { x = 28.0, y = 28.0 })`（テクスチャ名。縦横の比を保って収める。`Ui.width` を広げても絵は大きさのまま。ドット絵は絵の整数倍の大きさに） |
| 中の字をまとめて左右の中央にそろえる | `Ui.textAlign(Ui.TextAlign.Center, node)`（内側の指定と字の `Label.align` が勝つ。幅が字ぴったりの row の中では動かない） |
| 画面の UI のテーマ（書体・色・面）を差し替える | `App.withUiTheme(_ -> theme, app)`。テーマは 1 回だけ組む（`let theme = …` を外で作って渡す。渡す関数の中で組むと毎コマ組み直す） |
| 書体（フォント・font）を選んで取る（画面を書く前に） | `bin/fge font search <雰囲気>` → `preview <id> <id>` → `plan --role Body=<id> --role Display=<id>` → 表を人に見せて聞く → `add --plan <ID> --reason "…"`。手元にある書体は `add <id> --role Body --reason "…"`（ライセンス文とテーマの目印の行も書く） |
| 書体の選び方（役ごとの大きさ・太さ・行間） | 1 画面 2 書体まで（本文と題名。太字は本文の系統の Bold）。題名は本文の 2.5〜3 倍、注釈も読める下限を割らない。行間は本文 1.5・見出し 1.2（`UiTheme.withText` の `lineHeight`）。台詞に筆・飾り書体を使わない。ドット絵の書体は元の大きさの整数倍 |
| 世界の絵を必ず手前に出す（演出の幕・ポーズの暗転） | `ZStack.topLayer(層, 木)`・層は `SortingLayer` の enum |
| 役割の字に色・影・縁・色の段（グラデーション）を付ける | `UiTheme.withInk(f, theme)`（色）・`UiTheme.withTextLayers(role, LayerStyle, theme)`（影・縁・色の段。面の上でも付く。層は字の枠の外へ描くので、字の位置も大きさも変わらない。枠の線のある面と押せる面だけ、字と線（選択の印）の間を層の広がりぶん以上空ける。`Label.rich(Off)` は全部切る）。勝ち負け: 使えない ＞ spans の色 ＞ 層の色の段 ＞ `withInk` ＞ `TextStyle.ink` |
| 2D の重なり順を足元の y 座標で決める（見下ろしの y ソート） | `ZStack.zIndex(Depth.orderAt(足元のy), leaf(人))` |
| 画面ごと動かす・縮める・薄める | `ZStack.mapItems(Render.scaledAllAround(..))` |
| 押す物を手前から選ぶ | 描く木に `ZStack.hit` / `modal` → `SortingLayer.pickFrom` |
| UI のクリックを描いた所で当てる | `UiFocus.hitTestUiWith(atlasOf, ..)`・`UiFocusNav.targetsOfUiWith`（atlasOf は描く時と同じ） |
| 説明の窓をはみ出さず置く | `UiTooltip` + `ZStack.topLayer` |
| 会話の窓・通知の高さを文章の行数に合わせる | `Flex.box` の子に `Flex.wrappedText(look, 文)`（固定の px で書かない） |
| 文字送りの途中でも窓の高さを変えない・寸法だけ欲しい | `Flex.wrappedTextShowing(look, 全文, 見せる分)`・`TextDraw.wrappedSize(文, atlas, fontSize, wrapWidth)` |
| ドット絵の字がにじむ・ぼやける・くっきり描きたい（アンチエイリアスを切る） | project.json の `fonts[]` に `"antialias": false`（省くと true。縁とぼかし無しの影も二値・光とぼかしはそのまま） |
| レターボックスを黒でなく背景で塗る | `App.withLetterboxView((ctx, w) -> 絵)` |

1 画面ぶんの見本（表紙・HUD・確認の窓）:

```flix
// let theme = UiTheme.custom("default", 22.0, UiTheme.palette({ ground = Color.rgb8(24, 30, 42),
//     surface = Color.rgb8(48, 59, 80), ink = Color.rgb8(238, 241, 246), accent = Color.rgb8(232, 180, 90) }));
// app |> App.withUi({ view = view, update = update }) |> App.withUiTheme(_ -> theme)
// 色と書体はゲームに合わせて決め直す。ドット絵の書体は UiTheme.customPixel("default", 書体の元の大きさ, 色)
def view(w: World): Ui.Node[Msg] = match w#screen {
    case Screen.Title =>
        Ui.column(Ui.text(Ui.Role.Display, "題") :: (Ui.button("始める", Msg.Start) |> Ui.initialFocus) :: Nil)
            |> Ui.gap(Ui.Gap.Large) |> Ui.align(Ui.Align.Center) |> Ui.justify(Ui.Justify.Center) |> Ui.fill
    case Screen.Play  => hud(w)
}
def hud(w: World): Ui.Node[Msg] =
    let card = (label, v) -> Ui.panel(Ui.Surface.Window, Ui.column(Ui.oneLine(Ui.Role.Caption, label) :: v :: Nil));
    let top = Ui.row(
            (card("体力", Ui.progressBar(w#hp)) |> Ui.width(Ui.Size.Px(240.0))) ::
            card("時間", Ui.oneLine(Ui.Role.Heading, w#time)) :: Nil)
        |> Ui.align(Ui.Align.Stretch);
    let quit = Ui.button("やめる", Msg.AskQuit) |> Ui.alignSelf(Ui.Align.Start);
    let ask = if (not w#isAsking) Ui.none()
        else Ui.confirm({ question = "やめますか", yes = ("やめる", Msg.Quit), no = ("もどる", Msg.Back) });
    Ui.column(top :: Ui.spacer() :: quit :: ask :: Nil) |> Ui.padding(Ui.Gap.Px(16.0)) |> Ui.fill
```

絵つきのカードの見本:

```flix
def item(art: String, name: String, price: String): Ui.Node[msg] =
    Ui.card("item",
        Ui.column(
            Ui.image(art, { x = 120.0, y = 120.0 }) ::
            Ui.text(Ui.Role.Body, name) ::
            (Ui.row(Ui.image("coin", { x = 28.0, y = 28.0 }) :: Ui.text(Ui.Role.Body, price) :: Nil)
                |> Ui.justify(Ui.Justify.Center)) :: Nil))
        |> Ui.textAlign(Ui.TextAlign.Center)
        |> Ui.width(Ui.Size.Grow(1.0))

// テーマ側: UiTheme.withBox("item", UiTheme.box(), theme)
```
