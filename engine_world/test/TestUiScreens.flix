// 段 1 の部品だけで書いた 3 画面（設定・店・ポーズ）。間隔は既定のままで、UiCheck の知らせが 0。

mod TestUiScreens {

    use Ui.{Node, Key, Role, Size, Align, Surface, Track}

    def names(i: Int32, all: List[String]): String = List.nth(i, all) |> Option.getWithDefault("")

    def art(name: String, w: Float64, h: Float64): Node[String] = Ui.canvas(Key.Name(name), { x = w, y = h })

    def itemRow(chosen: Bool, cells: List[Node[String]]): Node[String] =
        Ui.panel(Surface.Item, Ui.row(cells)) |> Ui.selected(chosen)

    def chip(label: String, chosen: Bool): Node[String] =
        Ui.panel(Surface.Button, Ui.text(Role.Button, label)) |> Ui.selected(chosen)

    def hints(all: List[String]): Node[String] = Ui.row(List.map(s -> Ui.text(Role.Caption, s), all))

    // ── 設定 ──

    pub def settings(): Node[String] =
        let tabs = "文字" :: "色" :: "音" :: "操作" :: Nil;
        let items = "文字の大きさ" :: "字幕の背景" :: "高コントラスト" :: "動きの軽減" :: "難易度" :: Nil;
        let values = "大" :: "濃い" :: "入" :: "切" :: "ふつう" :: Nil;
        let settingRow = i ->
            itemRow(i == 0, Ui.text(Role.Button, names(i, items)) :: Ui.spacer() :: Ui.text(Role.Button, "＜ ${names(i, values)} ＞") :: Nil);
        let details = Ui.panel(Surface.Card, Ui.column(
            Ui.text(Role.Heading, names(0, items)) ::
            Ui.text(Role.Body, "文字や人物、拾える物を見つけやすくします。大きくすると一覧の行も高くなります。") ::
            art("preview", 480.0, 240.0) :: Nil));
        Ui.screen({
            header = Ui.row(Ui.text(Role.Heading, "アクセシビリティ") :: Ui.spacer() ::
                            List.mapWithIndex((i, t) -> chip(t, i == 0), tabs)),
            body = Ui.row(
                Ui.rowHeight(64.0, Ui.list("items", 5, settingRow)) |> Ui.width(Size.Px(480.0)) ::
                details |> Ui.width(Size.Grow(1.0)) :: Nil) |> Ui.align(Align.Stretch),
            footer = hints("R 項目を初期化" :: "Enter 決定" :: "Esc 戻る" :: Nil)
        })

    // ── 店 ──

    def goodsName(i: Int32): String = names(Int32.modulo(i, 3), "小さな薬瓶" :: "銀の耳飾り" :: "夜道のランタン" :: Nil)

    def goodsRow(i: Int32): Node[String] =
        itemRow(i == 0,
            art("icon", 32.0, 32.0) ::
            Ui.oneLine(Role.Button, goodsName(i)) ::
            Ui.text(Role.Caption, "在庫 ${Int32.modulo(i * 3, 10)}") ::
            Ui.text(Role.Numeric, "${80 + 40 * Int32.modulo(i, 8)}") :: Nil)

    pub def shop(gold: Int32, count: Int32): Node[String] =
        let side = Ui.column(
            art("merchant", 320.0, 200.0) ::
            Ui.panel(Surface.Card, Ui.text(Role.Body, "いらっしゃい。今夜は硝子の瓶が安いよ。")) ::
            Ui.panel(Surface.Card, Ui.column(
                Ui.text(Role.Button, goodsName(0)) ::
                Ui.text(Role.Caption, "硝子の中に夜の光を閉じ込めた品。暗い道でも足元が見える。") :: Nil)) :: Nil);
        Ui.screen({
            header = Ui.row(Ui.text(Role.Heading, "硝子の店") :: Ui.spacer() ::
                            Ui.text(Role.Button, "所持金") :: Ui.text(Role.Numeric, "${gold}") :: art("coin", 24.0, 24.0) :: Nil),
            body = Ui.row(
                side |> Ui.width(Size.Px(340.0)) ::
                Ui.panel(Surface.Window,
                    Ui.rowHeight(64.0, Ui.list("goods", count, goodsRow))
                        |> Ui.columns(Track.Px(32.0) :: Track.Grow(1.0) :: Track.Digits(5) :: Track.Digits(4) :: Nil))
                    |> Ui.width(Size.Grow(1.0)) :: Nil) |> Ui.align(Align.Stretch),
            footer = hints("↑↓ 選ぶ" :: "←→ 個数" :: "Enter 買う" :: Nil)
        })

    // ── ポーズ ──

    pub def pause(): Node[String] =
        let menu = "再開" :: "持ち物" :: "装備" :: "記録" :: "設定" :: "タイトルへ" :: Nil;
        let members = "剣士" :: "弓使い" :: "魔法使い" :: Nil;
        let gauge = (label, value) -> Ui.row(
            Ui.text(Role.Caption, label) :: Ui.progressBar(value) :: Nil);
        let member = i -> Ui.panel(Surface.Card, Ui.column(
            Ui.row(Ui.text(Role.Body, names(i, members)) :: Ui.spacer() :: Ui.text(Role.Caption, "Lv ${12 - i}") :: Nil) ::
            (Ui.column(gauge("HP", 0.8) :: gauge("MP", 0.45) :: Nil)
                |> Ui.columns(Track.Digits(3) :: Track.Grow(1.0) :: Nil)) :: Nil));
        Ui.screen({
            header = Ui.row(Ui.text(Role.Heading, "ポーズ") :: Ui.spacer() :: Ui.text(Role.Numeric, "プレイ時間 02:36:17") :: Nil),
            body = Ui.row(
                Ui.column(List.mapWithIndex((i, m) -> chip(m, i == 0), menu)) |> Ui.width(Size.Px(260.0)) ::
                art("figure", 320.0, 420.0) ::
                Ui.column(List.map(member, List.range(0, 3))) |> Ui.width(Size.Grow(1.0)) :: Nil) |> Ui.align(Align.Stretch),
            footer = hints("↑↓ 選ぶ" :: "Enter 決定" :: "Esc 戻る" :: Nil)
        })

    pub def theme(): UiTheme.Theme =
        UiTheme.custom("mincho", 20.0, TestUiKit.palette())

    pub def fonts(): UiFonts.Fonts \ IO =
        run {
            UiFonts.loadOrBug(theme() :: Nil, ("mincho", "../../render_gl/test/assets/fonts/KaiseiTokumin-Regular.ttf") :: Nil)
        } with Fs.FileRead.runWithIO

    pub def configOf(fonts: UiFonts.Fonts, w: Float64, h: Float64): Ui.Config =
        Ui.config(theme() |> UiTheme.scaledTo(h), fonts, { size = { x = w, y = h }, sizeClass = Display.SizeClass.Large })

    def issuesOfAll(w: Float64, h: Float64): List[(String, List[UiCheck.UiIssue])] \ IO =
        let cfg = configOf(fonts(), w, h);
        (("設定", settings()) :: ("店", shop(480, 20)) :: ("ポーズ", pause()) :: Nil)
            |> List.map(s -> (fst(s), UiCheck.issuesOf(cfg, snd(s))))

    @Test
    def testScreensHaveNoIssues(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = ("設定", Nil) :: ("店", Nil) :: ("ポーズ", Nil) :: Nil, issuesOfAll(1280.0, 720.0))
}
