// Balatro の再現で直す前に外れた行を、枠の矩形と文だけを渡して置き直す。
// 合格: 左右の空きの差 1px 以内（c）・上下の空きの差 1px 以内（v）・空きが元の一番狭い辺以上。

mod TestLabelBalatro {

    use Ui.{Role, TextAlign}
    use TestLabelKit.{fonts, theme, ctx, rect, onFrame, inkOf}

    type alias Row = {
        name = String, box = (Float64, Float64, Float64, Float64), text = String, size = Float64,
        isNumber = Bool, need = Float64, rule = String
    }

    def word(name: String, box: (Float64, Float64, Float64, Float64), text: String, size: Float64, need: Float64): Row =
        { name = name, box = box, text = text, size = size, isNumber = false, need = need, rule = "cv" }

    def number(name: String, box: (Float64, Float64, Float64, Float64), text: String, size: Float64, need: Float64): Row =
        { name = name, box = box, text = text, size = size, isNumber = true, need = need, rule = "cv" }

    def rows(): List[Row] =
        word("5枚で役を出すこと", (57.0, 102.0, 327.0, 148.0), "5枚で役を出すこと", 20.0, 8.0) ::
        {rule = "c" | word("報酬と$", (155.0, 207.0, 315.0, 232.0), "報酬:$$$+", 15.0, 1.0)} ::
        word("×", (176.0, 389.0, 204.0, 441.0), "×", 30.0, 3.0) ::
        word("ラン情報", (62.0, 473.0, 145.0, 568.0), "ラン\n情報", 20.0, 8.0) ::
        word("オプション", (65.0, 582.0, 148.0, 676.0), "設定", 20.0, 8.0) ::
        word("ハンド", (158.0, 465.0, 237.0, 492.0), "ハンド", 15.0, 5.0) ::
        word("ディスカードの見出し", (248.0, 465.0, 327.0, 492.0), "すてふだ", 15.0, 4.0) ::
        word("アンティ", (162.0, 617.0, 241.0, 644.0), "アンティ", 15.0, 6.0) ::
        word("ラウンド", (249.0, 617.0, 327.0, 644.0), "ラウンド", 15.0, 5.0) ::
        number("ハンドの数", (164.0, 492.0, 231.0, 528.0), "4", 35.0, 1.0) ::
        number("捨てる数", (254.0, 492.0, 321.0, 528.0), "4", 35.0, 1.0) ::
        number("アンティの数/8", (168.0, 644.0, 236.0, 676.0), "1/8", 35.0, 1.0) ::
        number("ラウンドの数", (255.0, 644.0, 321.0, 676.0), "1", 35.0, 1.0) ::
        word("ハンドを出す", (486.0, 599.0, 621.0, 675.0), "ハンドを出す", 20.0, 8.0) ::
        word("並べ替えの見出し", (633.0, 604.0, 753.0, 628.0), "ならべかえ", 15.0, 3.0) ::
        word("数字", (635.0, 628.0, 692.0, 665.0), "ランク", 15.0, 6.0) ::
        word("マーク", (695.0, 628.0, 752.0, 665.0), "マーク", 15.0, 8.0) ::
        word("ディスカード", (769.0, 598.0, 905.0, 674.0), "ディスカード", 15.0, 8.0) ::
        word("札の説明 名前", (935.0, 306.0, 1038.0, 325.0), "ハートの3", 15.0, 1.0) ::
        word("札の説明 チップ", (935.0, 330.0, 1038.0, 374.0), "+3チップ", 15.0, 1.0) ::
        number("役の合計", (54.0, 321.0, 328.0, 388.0), "120", 65.0, 1.0) ::
        number("値札$3", (818.0, 227.0, 872.0, 262.0), "$3", 25.0, 1.0) ::
        number("値札$10", (531.0, 472.0, 591.0, 507.0), "$10", 25.0, 7.0) ::
        word("看板 ショップ", (88.0, 101.0, 293.0, 186.0), "ショップ", 45.0, 1.0) ::
        word("看板の下の文", (62.0, 204.0, 318.0, 241.0), "ランを強化！", 20.0, 5.0) ::
        word("店のラウンドスコア見出し", (51.0, 266.0, 135.0, 315.0), "ラウンド\nスコア", 15.0, 5.0) ::
        word("惑星の説明 題", (601.0, 289.0, 808.0, 319.0), "惑星 水星", 20.0, 4.0) :: Nil

    def labelOf(row: Row): Label.Label =
        Label.of(if (row#isNumber) Role.Numeric else Role.Body, row#text) |> Label.align(TextAlign.Center)

    def placeOf(x0: Float64, y0: Float64, x1: Float64, y1: Float64): Label.Place =
        { rect = rect(x0, y0, x1 - x0, y1 - y0), on = onFrame(0.0), z = 0 }

    /// 枠の中の字の絵の、左右の空きの差・上下の空きの差・一番狭い空き。絵が無ければ None。
    def marginsOf(f: UiFonts.Fonts, row: Row): Option[(Float64, Float64, Float64)] \ IO =
        let (x0, y0, x1, y1) = row#box;
        let k = Label.kit(ctx(), theme(row#size), f);
        inkOf(Label.inRect(k, placeOf(x0, y0, x1, y1), Label.rich(Label.Rich.Off, labelOf(row))), TestLabelKit.metrics()) |> Option.map(ink -> {
            let left = ink#position#x - x0;
            let top = ink#position#y - y0;
            let right = x1 - ink#position#x - ink#size#x;
            let bottom = y1 - ink#position#y - ink#size#y;
            (Float64.abs(left - right), Float64.abs(top - bottom),
             Float64.min(Float64.min(left, right), Float64.min(top, bottom)))
        })

    /// 値が変わりうる字は、基準の線と箱が動かない置き方を正とする（1 つの値の見える中央より先）:
    /// 「1/8」の / と値札の $ は大文字の高さの外へ出る分を上下に同じだけ空け、数「1」は 0〜9 共通の箱の中央。
    def isComputedRow(row: Row): Bool =
        List.memberOf(row#name, "アンティの数/8" :: "ラウンドの数" :: "値札$3" :: "値札$10" :: Nil)

    def tenths(v: Float64): Float64 = Float64.floor(v * 10.0 + 0.5) / 10.0

    @Test
    def testEveryOtherRowFitsWithinOnePixel(): Unit \ {Assert, IO} =
        let f = fonts();
        let missed = List.filterMap(row -> match marginsOf(f, row) {
            case None => Some("${row#name} 絵が無い")
            case Some((across, down, narrowest)) =>
                let isDownOk = not String.contains({substr = "v"}, row#rule) or down <= 1.001;
                if (across <= 1.001 and isDownOk and narrowest >= row#need - 0.001) None
                else Some("${row#name} 左右差${across} 上下差${down} 空き${narrowest}")
        }, List.filter(row -> not isComputedRow(row), rows()));
        Assert.assertEq(expected = (Nil: List[String]), missed)

    @Test
    def testRowsThatFollowTheCalculation(): Unit \ {Assert, IO} =
        let f = fonts();
        let diffs = List.filterMap(row -> marginsOf(f, row) |> Option.map(found -> {
            let (across, down, _) = found;
            (row#name, tenths(across), tenths(down))
        }), List.filter(isComputedRow, rows()));
        Assert.assertEq(expected = ("アンティの数/8", 0.4, 3.3) :: ("ラウンドの数", 3.5, 0.5) ::
                                   ("値札$3", 0.5, 2.0) :: ("値札$10", 1.0, 2.0) :: Nil, diffs)

    /// 左そろえの 2 段（目標スコアと目標の数字）は、見える左端がそろう。
    @Test
    def testLeftEdgesAlign(): Unit \ {Assert, IO} =
        let f = fonts();
        let edge = (role, text, size, y0, y1) -> {
            let k = Label.kit(ctx(), theme(size), f);
            let label = Label.of(role, text) |> Label.align(TextAlign.Start) |> Label.rich(Label.Rich.Off);
            Option.map(r -> r#position#x, inkOf(Label.inRect(k, placeOf(478.0, y0, 700.0, y1), label), TestLabelKit.metrics()))
        };
        let isAligned = match (edge(Role.Body, "目標スコア", 15.0, 340.0, 372.0), edge(Role.Numeric, "300", 30.0, 374.0, 410.0)) {
            case (Some(a), Some(b)) => Float64.abs(a - b) <= 1.0
            case _ => false
        };
        Assert.assertEq(expected = true, isAligned)
}
