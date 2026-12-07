// Grid — 正方タイルの「何列目・何行目」と画面上のピクセル位置を相互に変換する。
// マス目とピクセルの行き来を一箇所にまとめるので、盤面の描画や当たり判定のたびに
// 同じ掛け算・割り算を書かずに済む。
// 利用例: マスの中心にキャラを置く / クリックした点がどのマスかを求める / 隣のマスを取る。
// 注意: 知っているのはタイルの大きさだけで、盤が画面のどこにあるかは扱わない（位置合わせは呼び側）。
// セル座標の規約は 2 つある: 左上原点・tileSize 割りの系（cellAt / cellCenterOf）と、
// セル中心が整数・境界 ±0.5 の系（cellAtCentered — GridRay / WallFaces の疑似 3D 側）。

pub mod Grid {

    /// 浮動小数の除算を、含まれる整数セル添字へ切り下げる。
    def floorDiv(value: Float64, tileSize: Float64): Int32 =
        Num.floorInt(value / tileSize)

    /// セル座標を名前付き成分で持つための record 型。列 = `x`、行 = `y`。
    pub type alias Cell = { x = Int32, y = Int32 }

    /// `cell` の中心のピクセル位置。原点 (0, 0) がセル (0, 0) の左上であるグリッド上で。
    /// セル (c, r) は x が [c*tileSize, (c+1)*tileSize) に広がるので、中心は半タイル分
    /// ずれる。
    pub def cellCenterOf(tileSize: Float64, cell: Cell): Vec2.Vec2 =
        { x = (Int32.toFloat64(cell#x) + 0.5) * tileSize,
          y = (Int32.toFloat64(cell#y) + 0.5) * tileSize }

    /// ピクセル位置がどのセルに入るか。中心に限らずセル内の任意の点について `cellCenterOf`
    /// の逆。floor を使うので、原点の左や上の点は 0 方向へ丸めず負のセルに入る。
    // WhyNot: `cellOf` と名付けない — `Of` が「〜が入るセル」を表す接尾で `cellOfOf` のように二重になるため、
    //   `cellCenterOf` の対は `cellAt` と別綴りにする。
    pub def cellAt(tileSize: Float64, pos: Vec2.Vec2): Cell =
        { x = floorDiv(pos#x, tileSize), y = floorDiv(pos#y, tileSize) }

    /// 「セル中心が整数・境界が ±0.5」の座標系（1 マス = 1.0）で、世界点 `p` が属するセル。
    /// 境界 ±0.5 ちょうどの点は + 側のマスに属する（floor(p + 0.5) — どこから呼んでも
    /// 同じタイブレークになるよう式ごとここに一本化）。
    /// `cellAt` とは座標系が別物: あちらは「原点 (0,0) がセル (0,0) の左上」で tileSize で
    /// 割る系、こちらはセル (0,0) の中心が点 (0,0) に来る系（GridRay / WallFaces が使う）。
    pub def cellAtCentered(p: Vec2.Vec2): Cell =
        { x = Num.floorInt(p#x + 0.5), y = Num.floorInt(p#y + 0.5) }

    /// 文字の並び（rows）の大きさ。`cols` は**一番長い行**の文字数で、短い行は右が
    /// 空いているものとして扱う（末尾の空白を書かなくてよい）。
    /// 盤・面・部屋・ドット絵のコマなど、テキストで書いた格子は全部この形で測る。
    pub def dimsOfRows(rows: List[String]): { cols = Int32, rows = Int32 } =
        { cols = rows |> List.foldLeft((acc, row) -> Int32.max(acc, String.length(row)), 0),
          rows = List.length(rows) }

    /// 地図・盤など文字の行で書いた格子を「(セル, その文字)」の列にほどく（String.toList で自前でほどく前にこれ）。並びは上の行から、行の中は左から
    /// （毎回同じ順なので、畳み込んだ結果が作り直しでもぶれない）。
    /// 短い行はそこで終わる — 空きを埋める文字は呼び側が決める（意味づけはゲームの仕事）。
    pub def cellsOfRows(rows: List[String]): List[(Cell, Char)] =
        rows
            |> List.zipWithIndex
            |> List.flatMap(rowPair -> {
                let (row, text) = rowPair;
                text
                    |> String.toList
                    |> List.zipWithIndex
                    |> List.map(colPair -> {
                        let (col, ch) = colPair;
                        (({ x = col, y = row }: Cell), ch)
                    })
            })

    /// `cell` から方向 `d` へ 1 歩進んだセル。
    pub def neighborOf(cell: Cell, d: Dir4.Dir4): Cell =
        let (dx, dy) = Dir4.delta(d);
        { x = cell#x + dx, y = cell#y + dy }

    /// `cell` が `cols` x `rows` のグリッド内にあるか: 列が [0, cols)、行が [0, rows)。
    /// 列も行も持たないグリッドは何も含まない。
    pub def isInRect(cell: Cell, cols: Int32, rows: Int32): Bool =
        cell#x >= 0 and cell#x < cols and cell#y >= 0 and cell#y < rows

    /// 見えている矩形に重なるマスを並べる（盤の外は含めない）。
    ///
    /// margin は「矩形の外だけれど見るマス」の余分。上へ伸びる木や屋根は、画面の下の外に
    /// 立っていても葉が画面の中へ差し込むので、下側を余分に見ないと縁で消える。
    ///
    /// 並びは上の行から、行の中は左から。1 フレームの仕事を画面ぶんに抑える口なので、
    /// 盤が広くなっても組む量は増えない。
    pub def cellsIn(spec: { tileSize = Float64, area = { position = Vec2.Vec2, size = Vec2.Vec2 },
                            cols = Int32, rows = Int32,
                            margin = { left = Int32, top = Int32,
                                       right = Int32, bottom = Int32 } }): List[Cell] =
        let t = spec#tileSize;
        if (t <= 0.0 or spec#cols <= 0 or spec#rows <= 0) Nil
        else {
            let a = spec#area;
            let m = spec#margin;
            let c0 = Int32.max(0, floorTo(a#position#x / t) - m#left);
            let r0 = Int32.max(0, floorTo(a#position#y / t) - m#top);
            let c1 = Int32.min(spec#cols - 1, floorTo((a#position#x + a#size#x) / t) + m#right);
            let r1 = Int32.min(spec#rows - 1, floorTo((a#position#y + a#size#y) / t) + m#bottom);
            forM (r <- List.range(r0, r1 + 1); c <- List.range(c0, c1 + 1))
                yield ({ x = c, y = r }: Cell)
        }

    /// 余分を見ない margin（見えている矩形にちょうど重なるマスだけ）。
    pub def noMargin(): { left = Int32, top = Int32, right = Int32, bottom = Int32 } =
        { left = 0, top = 0, right = 0, bottom = 0 }

    def floorTo(v: Float64): Int32 =
        if (not Float64.isFinite(v)) 0
        else Num.floorInt(v)
}
