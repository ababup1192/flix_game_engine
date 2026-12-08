// TextDraw — 文字列を、左端ではなく「中心をここに置きたい」で配置する。
// 幅を測って半分だけ左へずらす手間を一度だけ名付けるので、文字を中央に揃えるたびに
// 同じ計算を書かずに済む。
// 利用例: 盤の上のタイトル / アイコンの下のラベル / 画面中央の見出し。

pub mod TextDraw {

    /// `centered` の引数一式。並べると順序を誤りやすい値を名前で束ねるための入れ物
    /// （centerX に中心を合わせ、y を一行の上端にする）。
    pub type alias Centered = { text = String, atlas = FontAtlas, size = Float64,
                                color = Color, z = Int32, centerX = Float64, y = Float64 }

    /// 与えた atlas 上で `text` を `size` で描いたときの横幅（ピクセル）。プロポーショナル
    /// フォントも字ごとの送り幅で正しく測る。描画までは要らず幅だけ欲しい配置計算に使う。
    pub def width(text: String, atlas: FontAtlas, size: Float64): Float64 =
        Text.measure(Text.make(text, atlas, size))#x

    /// 与えた atlas 上で `text` を `size` で描いたときの幅と高さ（ピクセル、Vec2）。
    /// `width` が横だけ返すのに対し、縦の位置合わせ（中央そろえ・下端そろえ）に要る高さも
    /// まとめて返す。描画までは要らず寸法だけ欲しい配置計算に使う。
    pub def size(text: String, atlas: FontAtlas, size: Float64): Vec2.Vec2 =
        Text.measure(Text.make(text, atlas, size))

    /// `wrapWidth` で折り返して描いたときの寸法（幅 = 一番長い行・高さ = 行数 × 行の高さ）。
    /// 折り方は `Render.textWrapped` が描く時と同じ `Text.measure` に委ねる（規則を 2 か所に書かない）。
    /// 字の改行（`\n`）も行に数える。空の字は何も描かないので高さも 0。
    /// 窓の高さを中の文章に合わせたい時に使う（`Flex.wrappedText` はこれで葉の大きさを決める）。
    pub def wrappedSize(text: String, atlas: FontAtlas, fontSize: Float64, wrapWidth: Float64): Vec2.Vec2 =
        if (text == "") { x = 0.0, y = 0.0 }
        else Text.measure(Text.make(text, atlas, fontSize) |> Text.setWrapWidth(Some(wrapWidth)))

    /// `text` を `centerX` に水平中央で揃えたときの左端 x。中央寄せは「幅の半分だけ左へ
    /// ずらす」だけなので、それを名付けて返す。描画アイテムを作らず座標だけ欲しい宣言 UI
    /// （setAbs 系で位置を渡す）から呼べる。
    pub def centerLeft(text: String, atlas: FontAtlas, size: Float64, centerX: Float64): Float64 =
        centerX - width(text, atlas, size) / 2.0

    /// 一行が `centerX` に水平中央で揃い、上端が `y` になるよう配置したテキスト描画
    /// アイテム。左上の描画位置と tint 済みテキストアイテムの組を返し、そのまま描画
    /// リストへ追加できる。左端 x は `centerLeft`、幅は `width` に一致する。
    pub def centered(a: Centered): Render.PlacedItem =
        { at = { x = centerLeft(a#text, a#atlas, a#size, a#centerX), y = a#y },
          item = Render.textTinted(a#text, a#atlas, a#size, a#color, a#z) }

    /// `left` の引数一式。左端 `x` と上端 `y` に一行を左揃えで置く。
    pub type alias Left = { text = String, atlas = FontAtlas, size = Float64,
                            color = Color, z = Int32, x = Float64, y = Float64 }

    /// 一行を左端 `x`・上端 `y` に左揃えで配置したテキスト描画アイテム。
    /// HUD のラベルやスコアなど左基準で並べたい文字を、幅を測り直さず 1 呼びで置ける。
    pub def left(a: Left): Render.PlacedItem =
        { at = { x = a#x, y = a#y },
          item = Render.textTinted(a#text, a#atlas, a#size, a#color, a#z) }

    /// `centeredAt` の引数一式。`Centered` の centerX/y の代わりに、縦横とも
    /// 中央に置きたい 1 点 `center` を渡す。
    pub type alias CenteredAt = { text = String, atlas = FontAtlas, size = Float64,
                                  color = Color, z = Int32, center = Vec2.Vec2 }

    /// 一行を点 `center` のまわりのど真ん中に置いたテキスト描画アイテム。画面中央の
    /// 見出しやアイコン上のラベルが1呼びで済む。寸法を測って center から半分ずらすだけ。
    pub def centeredAt(a: CenteredAt): Render.PlacedItem =
        let s = size(a#text, a#atlas, a#size);
        { at = { x = a#center#x - s#x / 2.0, y = a#center#y - s#y / 2.0 },
          item = Render.textTinted(a#text, a#atlas, a#size, a#color, a#z) }

}
