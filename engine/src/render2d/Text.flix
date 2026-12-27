/// Text — テキストを 1 文字ずつグリフに分けて描画する描画物。
/// 文字描画を一箇所にまとめるので、HUD やメニューのどこでも同じ字体で文字を出せる。
/// 利用例: スコア表示、セリフ、メニューの項目名。
/// 注意: アライメントの Fill は Left/Top と同じ扱い（両端揃えは未対応）。

/// 横方向アライメント
pub enum HorizontalAlignment with Eq, Order, ToString {
    case Left
    case Center
    case Right
    case Fill
}

/// 縦方向アライメント
pub enum VerticalAlignment with Eq, Order, ToString {
    case Top
    case Center
    case Bottom
    case Fill
}

pub enum Text {
    case Text({
        text = String,
        fontAtlas = FontAtlas,
        fontSize = Float64,
        horizontalAlignment = HorizontalAlignment,
        verticalAlignment = VerticalAlignment,
        wrapWidth = Option[Float64],
        transform = Transform,
        visual = Visual
    })
}

pub mod Text {
    /// テキストとフォントアトラスから Text を生成する。
    /// 既定は horizontalAlignment = Left, verticalAlignment = Top, 折り返しなし。
    pub def make(text: String, fontAtlas: FontAtlas, fontSize: Float64): Text =
        Text.Text({
            text = text,
            fontAtlas = fontAtlas,
            fontSize = fontSize,
            horizontalAlignment = HorizontalAlignment.Left,
            verticalAlignment = VerticalAlignment.Top,
            wrapWidth = None,
            transform = Transform.identity(),
            visual = Visual.default()
        })

    /// 折り返し幅（表示 px）を設定する。この幅を超える字は次の行へ送られる。
    /// None は折り返さない（既定）— measure・描画とも折り返し無しの従来どおりの結果になる。
    pub def setWrapWidth(wrapWidth: Option[Float64], label: Text): Text =
        let Text.Text(r) = label;
        Text.Text({ wrapWidth = wrapWidth | r })

    /// 埋め込んだ Transform 部品を取り出す
    pub def transform(label: Text): Transform =
        let Text.Text(r) = label;
        r#transform

    /// Transform 部品に関数を適用して差し替える
    pub def mapTransform(f: Transform -> Transform \ ef, label: Text): Text \ ef =
        let Text.Text(r) = label;
        Text.Text({transform = f(r#transform) | r})

    /// 埋め込んだ Visual 部品を取り出す
    pub def visual(label: Text): Visual =
        let Text.Text(r) = label;
        r#visual

    /// Visual 部品に関数を適用して差し替える
    pub def mapVisual(f: Visual -> Visual \ ef, label: Text): Text \ ef =
        let Text.Text(r) = label;
        Text.Text({visual = f(r#visual) | r})

    /// テキストを設定する
    pub def setText(text: String, label: Text): Text =
        let Text.Text(r) = label;
        Text.Text({ text = text | r })

    /// 横方向アライメントを設定する
    pub def setHorizontalAlignment(alignment: HorizontalAlignment, label: Text): Text =
        let Text.Text(r) = label;
        Text.Text({ horizontalAlignment = alignment | r })

    /// 縦方向アライメントを設定する
    pub def setVerticalAlignment(alignment: VerticalAlignment, label: Text): Text =
        let Text.Text(r) = label;
        Text.Text({ verticalAlignment = alignment | r })

    /// テキストを描画したときに占める表示サイズを返す。
    /// width  = 見た目の行の中で最も幅広い行の advance 合計 (× scale)
    /// height = 見た目の行数 × lineHeight (= (ascent + descent + lineGap) × scale)
    /// wrapWidth があれば折り返し後の行で数える（描画とぴったり同じ寸法になる）。
    /// Layout モジュールが描画物の自然サイズを問い合わせるために使う。
    pub def measure(label: Text): Vec2.Vec2 =
        let Text.Text(r) = label;
        let atlas = r#fontAtlas;
        let scale = r#fontSize / atlas#fontSize;
        let lineHeight = (atlas#ascent + atlas#descent + atlas#lineGap) * scale;
        let rows = visualRows(label);
        let totalHeight = lineHeight * Int32.toFloat64(Int32.max(1, List.length(rows)));
        let maxRowWidth = List.foldLeft((acc, row) ->
            Float64.max(acc, TextLayout.totalAdvance(List.map(snd, row)) * scale), 0.0, rows);
        {x = maxRowWidth, y = totalHeight}

    /// 描画に使う「見た目の行」の列。要素は (文字, 送り幅)。
    /// 改行 (\n) で行を分けたうえで、wrapWidth があれば各行をさらに折り返しで分ける。
    /// 折る位置の判定は TextLayout.layoutPositions の折り返し規則に委譲する —
    /// 判定式をここへ写すと 2 実装になり、片方だけ直る事故を作るため。
    def visualRows(label: Text): List[List[(Char, Float64)]] =
        let Text.Text(r) = label;
        let atlas = r#fontAtlas;
        let scale = r#fontSize / atlas#fontSize;
        let wrapWidth = Option.getWithDefault(0.0, r#wrapWidth);
        TextLayout.splitLines(r#text)
            |> List.flatMap(lineChars -> lineRows(atlas, scale, wrapWidth, lineChars))

    /// 改行区切りの 1 行を、折り返しで見た目の行へ分ける。空行は空の 1 行として残す
    /// （行数が減ると空行の高さが消えるため）。
    def lineRows(atlas: FontAtlas, scale: Float64, wrapWidth: Float64,
                 lineChars: List[Char]): List[List[(Char, Float64)]] =
        if (List.isEmpty(lineChars))
            (Nil: List[(Char, Float64)]) :: Nil
        // 折り返さない行は 1 行のままなので、ペン位置の列と 2 度の zip を毎コマ作らない。
        else if (wrapWidth <= 0.0)
            List.map(ch -> (ch, advanceOf(atlas, ch)), lineChars) :: Nil
        else {
            let advances = advancesOf(atlas, lineChars);
            // lineHeight に 1.0 を渡すのは、y を「何行目か」の番号としてだけ使うため。
            // 実寸の行送りをここで混ぜると、描画側の行送り計算と二重になる。
            let positions = TextLayout.layoutPositions(advances, wrapWidth, scale, 1.0);
            groupRows(List.zip(List.zip(lineChars, advances), List.map(snd, positions)))
        }

    /// 各文字の送り幅（グリフ表に無い文字は 0）。
    def advancesOf(atlas: FontAtlas, chars: List[Char]): List[Float64] =
        List.map(ch -> advanceOf(atlas, ch), chars)

    def advanceOf(atlas: FontAtlas, ch: Char): Float64 =
        match Map.get(TextLayout.charToCodePoint(ch), atlas#glyphs) {
            case Some(gm) => gm#advance
            case None     => 0.0
        }

    /// (文字, 送り幅) と行番号 y の並びを、y が変わる所で行に区切る。
    /// 蓄積はタプルで持つ — レコードは 1 フィールド 1 オブジェクトで、文字ごとに
    /// 作り直す蓄積では確保が文字数ぶん積み上がるため。
    def groupRows(entries: List[((Char, Float64), Float64)]): List[List[(Char, Float64)]] =
        let folded = List.foldLeft((acc, entry) -> {
            let (accRows, current, rowY) = acc;
            let (charAdv, y) = entry;
            if (Float64.abs(y - rowY) < 0.001)
                (accRows, charAdv :: current, rowY)
            else
                (List.reverse(current) :: accRows, charAdv :: Nil, y)
        }, ((Nil: List[List[(Char, Float64)]]),
            (Nil: List[(Char, Float64)]), 0.0), entries);
        let (accRows, current, _) = folded;
        List.reverse(List.reverse(current) :: accRows)

    /// 行内テキスト幅 (lineWidth) と horizontalAlignment から、グリフ列に適用する
    /// 横方向オフセットを返す。Fill は本実装では Left と同じ扱い（justify は未対応）。
    pub def horizontalOffsetFor(alignment: HorizontalAlignment, lineWidth: Float64): Float64 =
        match alignment {
            case HorizontalAlignment.Left   => 0.0
            case HorizontalAlignment.Center => -lineWidth / 2.0
            case HorizontalAlignment.Right  => -lineWidth
            case HorizontalAlignment.Fill   => 0.0
        }

    /// 全行の合計高さ (totalHeight) と verticalAlignment から、テキストブロック全体に
    /// 適用する縦方向オフセットを返す。Fill は本実装では Top と同じ扱い。
    pub def verticalOffsetFor(alignment: VerticalAlignment, totalHeight: Float64): Float64 =
        match alignment {
            case VerticalAlignment.Top    => 0.0
            case VerticalAlignment.Center => -totalHeight / 2.0
            case VerticalAlignment.Bottom => -totalHeight
            case VerticalAlignment.Fill   => 0.0
        }

    /// テキストから Drawable のリストを生成する。
    /// 各グリフに対して 1 つの Drawable を生成する。テキスト中の改行 (\n) と、
    /// wrapWidth の折り返しとで複数行に分割される。
    /// horizontalAlignment は見た目の行ごとに、verticalAlignment はテキストブロック全体に適用される。
    pub def toDrawables(label: Text, globalPos: Vec2.Vec2): List[GameEngine.Drawable] =
        let Text.Text(r) = label;
        let atlas = r#fontAtlas;
        let scale = r#fontSize / atlas#fontSize;
        let lineHeight = (atlas#ascent + atlas#descent + atlas#lineGap) * scale;
        let rows = visualRows(label);
        let totalHeight = lineHeight * Int32.toFloat64(Int32.max(1, List.length(rows)));
        let blockYOffset = verticalOffsetFor(r#verticalAlignment, totalHeight);
        List.reverse(rowsDrawablesRev(label, globalPos, lineHeight, blockYOffset, rows, 0, Nil))

    // 蓄積をタプルで持つ foldLeft にしない — 文字ごとにタプルと箱に入れた Float64 を作り、
    // ブラウザ版では名札の多い場面の GC の大半になる。全行を 1 本の逆順の列へ積み、最後に 1 回だけ並べ直す。
    def rowsDrawablesRev(label: Text, globalPos: Vec2.Vec2, lineHeight: Float64, blockYOffset: Float64,
                         rows: List[List[(Char, Float64)]], lineIdx: Int32,
                         acc: List[GameEngine.Drawable]): List[GameEngine.Drawable] = match rows {
        case Nil => acc
        case row :: rest =>
            let Text.Text(r) = label;
            let atlas = r#fontAtlas;
            let scale = r#fontSize / atlas#fontSize;
            let lineWidth = advanceSum(row, 0.0) * scale;
            let offsetX = horizontalOffsetFor(r#horizontalAlignment, lineWidth);
            let yOff = Int32.toFloat64(lineIdx) * lineHeight + blockYOffset;
            let baseY = globalPos#y + yOff + atlas#ascent * scale;
            let acc1 = glyphsDrawablesRev(label, globalPos#x, baseY, offsetX, row, 0.0, acc);
            rowsDrawablesRev(label, globalPos, lineHeight, blockYOffset, rest, lineIdx + 1, acc1)
    }

    def advanceSum(row: List[(Char, Float64)], sum: Float64): Float64 = match row {
        case Nil => sum
        case (_, adv) :: rest => advanceSum(rest, sum + adv)
    }

    def glyphsDrawablesRev(label: Text, baseX: Float64, baseY: Float64, offsetX: Float64,
                           row: List[(Char, Float64)], penX: Float64,
                           acc: List[GameEngine.Drawable]): List[GameEngine.Drawable] = match row {
        case Nil => acc
        case (ch, adv) :: rest =>
            let acc1 = glyphDrawableOnto(label, baseX, baseY, offsetX, ch, penX, acc);
            glyphsDrawablesRev(label, baseX, baseY, offsetX, rest, penX + adv, acc1)
    }

    // TextLayout.glyphQuadBounds を呼ばない — 文字ごとに四角のレコードとペン位置のタプルを作るため。
    // 式（足す順まで）は glyphQuadBounds と同じに保ち、画素を変えない。
    def glyphDrawableOnto(label: Text, baseX: Float64, baseY: Float64, offsetX: Float64,
                          ch: Char, penX: Float64,
                          acc: List[GameEngine.Drawable]): List[GameEngine.Drawable] =
        let Text.Text(r) = label;
        let atlas = r#fontAtlas;
        let scale = r#fontSize / atlas#fontSize;
        match Map.get(TextLayout.charToCodePoint(ch), atlas#glyphs) {
            case None => acc
            case Some(gm) =>
                let x0 = (penX + gm#xOff) * scale + baseX + offsetX;
                let y0 = (0.0 + gm#yOff) * scale + baseY;
                let w = (x0 + gm#glyphW * scale) - x0;
                let h = (y0 + gm#glyphH * scale) - y0;
                if (w <= 0.0 or h <= 0.0) acc
                else DrawCmd.fromParts(
                    atlas#textureName,
                    {x = x0, y = y0},
                    {x = w / atlas#textureSize, y = h / atlas#textureSize},
                    0.0,
                    r#visual#color,
                    1.0,
                    false,
                    {x = gm#s0, y = gm#t0},
                    {x = gm#s1 - gm#s0, y = gm#t1 - gm#t0},
                    r#visual#zIndex,
                    None,
                    None,
                    DrawCmd.BlendMode.Normal,
                    Nil) :: acc
        }

    /// 1 行の字の並び。box = 行の箱・glyphs = 字の四角（どれも文字列の置き場所からの相対 px）。
    type alias LayeredLine = { box = Rect2.Rect2, glyphs = List[GlyphBox] }

    /// 字 1 つの四角（左上 x・y、幅、高さ）と、アトラスの中の場所。
    enum GlyphBox { case GlyphBox(Float64, Float64, Float64, Float64, TextLayout.GlyphMetrics) }

    /// style の層を下から順に、文字列全体で 1 層ずつ並べた Drawable の列。
    /// rotation（ラジアン）は globalPos を軸に回す。層のずれは画面の向きのまま。
    // WhyNot: 1 字ごとに層を重ねない — 隣の字の縁が、先に描いた字の塗りの上に乗る。
    pub def toLayerDrawables(o: { style = LayerStyle.LayerStyle, alpha = Float64, rotation = Float64 },
                             label: Text, globalPos: Vec2.Vec2): List[GameEngine.Drawable] =
        layersOf(o, label, isDrawable(o#style, label), () -> layeredLines(label), globalPos)

    /// 1 行を切れ端に分けて、行の左端からの位置へ置く版。層は切れ端をまたいで下から順に重なる。
    pub def toSpreadLayerDrawables(o: { style = LayerStyle.LayerStyle, alpha = Float64, rotation = Float64 },
                                   pieces: List[(Text, Float64)], globalPos: Vec2.Vec2): List[GameEngine.Drawable] =
        match pieces {
            case Nil => Nil
            case (first, _) :: _ =>
                let lines = () -> {
                    let shifted = List.flatMap(entry -> {
                        let (label, x) = entry;
                        List.map(line -> shiftedLine(x, line), layeredLines(label))
                    }, pieces);
                    { box = blockOf(shifted), glyphs = List.flatMap(line -> line#glyphs, shifted) } :: Nil
                };
                layersOf(o, first, isDrawable(o#style, first), lines, globalPos)
        }

    // 大きさ 0（0 から伸びる動きの 1 コマ目）は描く物が無く、割り算が NaN になる。
    def isDrawable(style: LayerStyle.LayerStyle, label: Text): Bool =
        let Text.Text(r) = label;
        r#fontSize > 0.0 and LayerStyle.scaleOf(style) > 0.0

    def shiftedLine(x: Float64, line: LayeredLine): LayeredLine =
        { box = { position = { x = line#box#position#x + x, y = line#box#position#y }, size = line#box#size },
          glyphs = List.map(glyph -> {
              let GlyphBox.GlyphBox(gx, y, w, h, gm) = glyph;
              GlyphBox.GlyphBox(gx + x, y, w, h, gm)
          }, line#glyphs) }

    def layersOf(o: { style = LayerStyle.LayerStyle, alpha = Float64, rotation = Float64 }, label: Text, isShown: Bool,
                 linesOf: Unit -> List[LayeredLine], globalPos: Vec2.Vec2): List[GameEngine.Drawable] =
        let Text.Text(r) = label;
        let atlas = r#fontAtlas;
        let lines = if (isShown) linesOf() else Nil;
        // row の長さの単位へ直す（scaledFor で伸ばした分を戻す）。
        let unit = 1.0 / LayerStyle.scaleOf(o#style);
        let block = blockOf(lines);
        let (glyphTop, glyphBottom) = glyphSpan(atlas, r#fontSize);
        let cos = Num.cos(o#rotation);
        let sin = Num.sin(o#rotation);
        // 層で変わらない物は 1 回だけ作る。
        let placed = List.map(line -> {
            box = scaledRect(unit, line#box), pxPerUv = pxPerUvOf(line#glyphs) * unit,
            top = (line#box#position#y + glyphTop) * unit, bottom = (line#box#position#y + glyphBottom) * unit,
            glyphs = List.map(glyph -> {
                let GlyphBox.GlyphBox(x, y, w, h, gm) = glyph;
                let cx = x + w / 2.0;
                let cy = y + h / 2.0;
                // WhyNot: 位置の足し算をここでまとめない — 足す順が変わると末尾の桁が変わり、絵の一致の比較が落ちる。
                { turnX = cos * cx, turnY = sin * cy, riseX = sin * cx, riseY = cos * cy, halfW = w / 2.0, halfH = h / 2.0,
                  size = { x = w / atlas#textureSize, y = h / atlas#textureSize },
                  localX = x * unit, localY = y * unit, metrics = gm }
            }, line#glyphs)
        }, lines);
        let scaledBlock = scaledRect(unit, block);
        let range = atlas#effectRange * r#fontSize * unit;
        LayerStyle.passesOf(o#style) |> List.foldLeft((acc, pass) -> {
            let shift = Vec2.div(pass#offset, unit);
            let (color, alpha) = match pass#ink {
                case LayerStyle.Ink.Base    => (r#visual#color, o#alpha)
                case LayerStyle.Ink.Flat(c) => (c#color, c#alpha * o#alpha)
                case LayerStyle.Ink.Ramp    => ({ r = 1.0, g = 1.0, b = 1.0 }, o#alpha)
            };
            let cut = { x = cos * pass#offset#x + sin * pass#offset#y, y = cos * pass#offset#y - sin * pass#offset#x };
            placed |> List.foldLeft((acc1, line) -> {
                let frame: DrawCmd.GlyphFrame = {
                    row = pass#row, pxPerUv = line#pxPerUv, range = range, line = line#box,
                    glyphTop = line#top, glyphBottom = line#bottom, block = scaledBlock, cut = cut };
                line#glyphs |> List.foldLeft((acc2, glyph) ->
                    DrawCmd.glyphLayer(
                        atlas#textureName,
                        { x = globalPos#x + shift#x + glyph#turnX - glyph#turnY - glyph#halfW,
                          y = globalPos#y + shift#y + glyph#riseX + glyph#riseY - glyph#halfH }, glyph#size,
                        o#rotation, color, alpha, glyph#metrics, r#visual#zIndex, pass#blend,
                        DrawCmd.LayerRef.GlyphLayer(frame, glyph#localX, glyph#localY)) :: acc2,
                    acc1)
            }, acc)
        }, Nil) |> List.reverse

    def pxPerUvOf(glyphs: List[GlyphBox]): Float64 = match glyphs {
        case GlyphBox.GlyphBox(_, _, w, _, gm) :: _ if gm#s1 > gm#s0 => w / (gm#s1 - gm#s0)
        case _                                                       => 1.0
    }

    def scaledRect(k: Float64, r: Rect2.Rect2): Rect2.Rect2 =
        { position = Vec2.mul(r#position, k), size = Vec2.mul(r#size, k) }

    /// 見た目の行ごとの字の四角。
    def layeredLines(label: Text): List[LayeredLine] =
        let Text.Text(r) = label;
        let atlas = r#fontAtlas;
        let k = r#fontSize / atlas#fontSize;
        let lineHeight = (atlas#ascent + atlas#descent + atlas#lineGap) * k;
        let rows = visualRows(label);
        let blockY = verticalOffsetFor(r#verticalAlignment, lineHeight * Int32.toFloat64(Int32.max(1, List.length(rows))));
        rows |> List.mapWithIndex((i, row) -> {
            let width = advanceSum(row, 0.0) * k;
            let left = horizontalOffsetFor(r#horizontalAlignment, width);
            let top = Int32.toFloat64(i) * lineHeight + blockY;
            { box = { position = { x = left, y = top }, size = { x = width, y = (atlas#ascent + atlas#descent) * k } },
              glyphs = glyphBoxes(atlas, k, left, top + atlas#ascent * k, row, 0.0) }
        })

    def glyphBoxes(atlas: FontAtlas, k: Float64, left: Float64, baseY: Float64,
                   row: List[(Char, Float64)], penX: Float64): List[GlyphBox] =
        row |> List.foldLeft((acc, entry) -> {
            let (done, pen) = acc;
            let (ch, adv) = entry;
            match Map.get(TextLayout.charToCodePoint(ch), atlas#glyphs) {
                case Some(gm) if gm#glyphW > 0.0 and gm#glyphH > 0.0 =>
                    (GlyphBox.GlyphBox((pen + gm#xOff) * k + left, gm#yOff * k + baseY, gm#glyphW * k, gm#glyphH * k, gm) :: done, pen + adv)
                case _ => (done, pen + adv)
            }
        }, (Nil, penX)) |> fst |> List.reverse

    /// 全部の行を囲む箱。
    def blockOf(lines: List[LayeredLine]): Rect2.Rect2 = match lines {
        case Nil           => { position = Vec2.zero(), size = Vec2.zero() }
        case first :: rest => rest |> List.foldLeft((acc: Rect2.Rect2, line) -> {
            let x0 = Float64.min(acc#position#x, line#box#position#x);
            let x1 = Float64.max(acc#position#x + acc#size#x, line#box#position#x + line#box#size#x);
            { position = { x = x0, y = acc#position#y },
              size = { x = x1 - x0, y = line#box#position#y + line#box#size#y - acc#position#y } }
        }, first#box)
    }

    /// 数字と大文字の見える上端と下端（行の上端からの px）。
    def glyphSpan(atlas: FontAtlas, fontSize: Float64): (Float64, Float64) =
        let k = fontSize / atlas#fontSize;
        // 字の四角は距離を持つ余白を含むので、その分だけ内側へ入れる。
        let pad = atlas#effectRange * fontSize;
        let ofGlyph = (gm: TextLayout.GlyphMetrics) -> ((atlas#ascent + gm#yOff) * k + pad, (atlas#ascent + gm#yOff + gm#glyphH) * k - pad);
        // 余白の幅が分からない書体（CPU の描き手）は、よくある大文字の高さで代える。
        let fallback = (atlas#ascent * k - 0.72 * fontSize, atlas#ascent * k);
        if (atlas#effectRange <= 0.0) fallback
        else match Map.get(48, atlas#glyphs) {
            case Some(gm) => ofGlyph(gm)
            case None     => Map.get(72, atlas#glyphs) |> Option.map(ofGlyph) |> Option.getWithDefault(fallback)
        }
}

// -- Renderable 実装 --

instance GameEngine.Renderable[Text] {
    pub def toDrawables(label: Text, globalPos: Vec2.Vec2):
                         List[GameEngine.Drawable] \ Platform.GpuResources =
        // 本体は純粋だが trait 側が Platform.GpuResources を要求するため checked_ecast で持ち上げる。
        checked_ecast(Text.toDrawables(label, globalPos))
}

