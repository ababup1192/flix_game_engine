// RenderFont — フォントアトラスベイク (STBTruetype SDF + OpenGL R8 テクスチャ)
//
// 各グリフを stb_truetype の単チャンネル SDF (符号付き距離場) としてベイクし、
// シェルフパッキングで 1 枚のアトラスに敷き詰める。描画側 (Shader.flix) は距離場を
// smoothstep で再構成するため、16px ベイクのアトラスでも任意サイズで輪郭がくっきりする。
//
// 出力フォーマット:
//   - 単一チャンネルアトラス (GL_R8)。辺長は必要面積から 4096/8192 を自動選択（Tight は収まる最小の 4 の倍数）。
//   - Swizzle で R=1, G=1, B=1, A=red にして「白色 + 距離場を alpha」テクスチャ化
//   - LINEAR フィルタ (距離場を滑らかに補間 → SDF のエッジが綺麗に出る)

mod RenderFont {
    import java.util.Objects
    import fge.gl.GlContext
    import org.lwjgl.stb.STBTruetype
    import org.lwjgl.stb.STBTTFontinfo
    import org.lwjgl.BufferUtils
    import org.lwjgl.system.MemoryStack
    import org.lwjgl.system.MemoryUtil
    import java.nio.ByteBuffer
    import java.lang.ref.Reference
    import java.lang.System
    import java.lang.Exception
    import java.io.File
    import java.nio.file.Files

    /// 用意する字。フォントが持っている字のうち、用意すると決めた物だけ。
    ///
    /// `wanted` が None なら、そのフォントが持つ BMP の字を全部用意する。日本語フォントでは
    /// 数千〜2万字になり、1 字あたり約 2 ミリ秒かかるので起動が数十秒止まる。
    /// `wanted` を渡すと（project.json の `fonts[].charset`）その中の字だけになり、
    /// 見た目を 1 画素も変えずに 1 桁以上速くなる。
    ///
    /// 欲しい字をフォントが持っていなくても黙って落とす — 画面からその字が消えるが、
    /// 起動は止めない。持っているかどうかの見張りは書き出しの門（`fge font-bake` の字の漏れ）の仕事。
    def fontCodepoints(fontInfo: STBTTFontinfo, wanted: Option[Set[Int32]]): List[Int32] \ IO =
        let candidates = match wanted {
            case Some(cps) => Set.toList(cps)
            case None      => List.range(0x20, 0x10000)
        };
        candidates |> List.filter(cp -> STBTruetype.stbtt_FindGlyphIndex(fontInfo, cp) != 0)

    /// project.json の `glyphs`（起動時に用意する字の選び方）。
    pub enum GlyphMode {
        /// 起動時は用意せず、出た字から順に足す。
        case Auto,
        /// ソースとアセットにある字（loadUsedGlyphs）を起動時に用意する。
        case Used,
        /// フォントが持つ字を全部用意する。
        case All
    }

    /// project.json の `glyphs` の字を GlyphMode にする。環境変数 FLIX_GE_GLYPHS があればそちらが勝つ（作り替えずに試せるように）。
    pub def glyphModeOf(mode: String): GlyphMode \ IO =
        let env = System.getenv("FLIX_GE_GLYPHS");
        let chosen = if (Objects.isNull(env)) mode else env;
        match chosen {
            case "all"  => GlyphMode.All
            case "auto" => GlyphMode.Auto
            case "used" => GlyphMode.Used
            case other  =>
                println("[RenderFont] glyphs に知らない値 '${other}' が指定されたので "
                    + "'auto'（出た字から順に用意する）として扱います");
                GlyphMode.Auto
        }

    /// 起動時に用意する字を決める。None を返すと「フォントが持つ字を全部」の意味になる。
    pub def startupGlyphs(rootDir: String, mode: GlyphMode): Option[Set[Int32]] \ IO =
        match mode {
            case GlyphMode.All  => None
            case GlyphMode.Auto =>
                println("[RenderFont] 起動時は用意せず、出た字から順に用意します");
                Some(Set.empty())
            case GlyphMode.Used => loadUsedGlyphs(rootDir)
        }

    /// このゲームが画面に出しうる字を、プロジェクト配下のソースとアセットから集める。
    ///
    /// 画面に出る字は、必ずソースの文字列かアセットのどこかに書いてある。だから機械的に
    /// 全部集めれば、実際に出る字を必ず含む。多めに拾っても 1 字 1 ミリ秒弱なので損は小さく、
    /// 取りこぼして字が消える方がずっと痛い — だからコメントの字まで区別せずに拾う。
    ///
    /// ASCII は常に入れる。得点や残り時間のように、文字列として書かれていなくても
    /// 実行中に組み立てられて画面に出る字があるため。
    ///
    /// 1 字も拾えなければ None を返す（＝フォントの字を全部用意する）。走査に失敗しても
    /// 用意し直しが遅いだけで、字が消えることはない。
    pub def loadUsedGlyphs(rootDir: String): Option[Set[Int32]] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        try {
            let found = Ref.fresh(Global, Set.empty());
            walkText(new File(rootDir), 0, found);
            let ascii = List.range(0x20, 0x7F) |> List.toSet;
            let cps = Set.union(ascii, Ref.get(found));
            if (Set.size(cps) <= Set.size(ascii)) None else Some(cps)
        } catch {
            case _: Exception => None
        }
    }

    /// 中身を読む相手。実行ファイルや画像を読んでも字は出てこない。
    /// 説明書（.md）は読まない — 人に読ませる文で、ゲームが画面に出す物ではない。
    def textSuffixes(): List[String] = ".flix" :: ".json" :: ".txt" :: ".csv" :: Nil

    /// 入らない場所。取り込んだライブラリ・ビルド成果物・生成した絵・説明書には、
    /// このゲームが画面に出さない字が大量に入っている（拾うと用意する量が跳ね上がる）。
    /// `web` はブラウザ版の入口で、デスクトップでは走らない。拾うと入口のコメントの字で
    /// デスクトップのアトラスの並びが変わり、同じゲームの絵が入口を置いただけで変わる。
    /// `bin` は道具と、配られた lint の規則（JSON の説明文）で、画面に出ない字を数百足す。
    def skipDirs(): List[String] =
        "lib" :: "build" :: "target" :: ".git" :: ".devbox" :: "node_modules"
            :: "docs" :: "debug" :: "gallery" :: "reference" :: "web" :: "bin" :: Nil

    /// 配布用に固めた物（dist / dist-win / ...）はゲーム本体の複製なので、
    /// 読むと同じ字を二度拾ったうえ、古い置き土産まで一緒に拾ってしまう。
    def skipPrefixes(): List[String] = "dist" :: Nil

    /// 深追いしすぎないための上限。ゲームの木はこれより浅い。
    def maxDepth(): Int32 = 8

    def walkText(dir: File, depth: Int32, found: Ref[Set[Int32], Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (depth > maxDepth()) ()
        else {
            let entries = dir.listFiles();
            if (Objects.isNull(entries)) ()
            else Array.forEach(f -> {
                let name = f.getName();
                if (f.isDirectory())
                    (if (List.memberOf(name, skipDirs())
                            or String.startsWith({ prefix = "." }, name)
                            or List.exists(pre -> String.startsWith({ prefix = pre }, name), skipPrefixes())) ()
                     else walkText(f, depth + 1, found))
                else if (List.exists(sfx -> String.endsWith({ suffix = sfx }, name), textSuffixes()))
                    collectFrom(f, found)
                else ()
            }, entries)
        }
    }

    def collectFrom(file: File, found: Ref[Set[Int32], Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        try {
            let raw = Files.readString(file.toPath());
            // まるごと注釈の行は読まない。画面に出す文が「// で始まる行そのもの」に
            // なることはないので、落としても字は消えない。日本語で説明を書く流儀だと
            // 注釈の字の方が多く、拾うと用意する量が倍増する。
            let text = if (String.endsWith({ suffix = ".flix" }, file.getName()))
                           TextSplit.lines(raw)
                               |> List.filter(line -> not String.startsWith({ prefix = "//" }, String.trimLeft(line)))
                               |> List.join("\n")
                       else raw;
            let cps = text |> String.toList |> List.filterMap(ch -> {
                let cp = Char.toBmpCodePoint(ch);
                // 空白と制御文字は用意する意味が無い。ASCII は後でまとめて足す。
                if (cp <= 0x7F) None else Some(Int32.bitwiseAnd(cp, 0xFFFF))
            });
            Ref.put(Set.union(Ref.get(found), List.toSet(cps)), found)
        } catch {
            case _: Exception => ()
        }
    }

    /// アトラス辺長の候補。R8 単チャンネルなので 8192² でも 64MB。
    /// それ以上は CPU 側の直接バッファが巨大になるため候補に入れない。
    /// 最大の候補でも収まらない焼きサイズは fitBakeSize が事前に縮めるので、
    /// 実ベイクの溢れ検査まで届いたら engine 側の詰め方の不具合。
    def atlasSizeCandidates(): List[Int32] = 4096 :: 8192 :: Nil

    def maxAtlasSize(): Int32 = 8192

    /// 焼きサイズの下限。これ以下に縮めても読める字にならないので、
    /// ここで止めて（収まらないまま）実ベイクの検査に委ねる。
    def minBakeSize(): Float64 = 6.0

    /// 収まる最大の焼きサイズを選ぶ。要求どおりで収まるならそのまま返し、
    /// 収まらないときだけ 8192 に入る大きさまで縮める。
    ///
    /// 焼きサイズは「絵の細かさ」だけを決めるつまみで、文字の並びには効かない
    /// （描画時に 出したい大きさ / 焼きサイズ で拡縮するため）。だから勝手に縮めても
    /// レイアウトは 1px も動かない — 少しぼやけるだけで、ゲームは必ず起動する。
    ///
    /// 探し方は二分探索。必要面積の下見（矩形の計算だけ）はラスタライズより桁違いに軽い。
    /// onProbe は 1 回の下見ごとに呼ぶ。下見は全字を走査するので日本語フォントでは数秒かかり、
    /// ここで何も知らせないと起動画面が止まって見える。
    def fitBakeSize(fontInfo: STBTTFontinfo, requested: Float64, effectRange: Option[Float64],
                    oversample: Float64, cps: List[Int32],
                    onProbe: Unit -> Unit \ IO): Float64 \ IO =
        let fitsAt = size -> {
            onProbe();
            neededArea(fontInfo, scaleOf(fontInfo, size, oversample), paddingFor(effectRange, size), cps)
                <= atlasCapacity()
        };
        // 要求が下限より小さいなら縮める余地は無い（縮めるつまみなので、要求より
        // 大きい値を返してはいけない — 大きく返すと収まらないまま実ベイクへ落ちる）。
        if (requested <= minBakeSize() or fitsAt(requested)) requested
        else narrow(fitsAt, minBakeSize(), requested, 8)

    /// lo（収まる）と hi（収まらない）の間を詰めて、収まる最大を返す。
    def narrow(fitsAt: Float64 -> Bool \ IO, lo: Float64, hi: Float64, steps: Int32): Float64 \ IO =
        if (steps <= 0 or hi - lo < 0.5) lo
        else {
            let mid = (lo + hi) / 2.0;
            if (fitsAt(mid)) narrow(fitsAt, mid, hi, steps - 1)
            else narrow(fitsAt, lo, mid, steps - 1)
        }

    /// 最大アトラスに敷ける面積（シェルフ詰めの取りこぼし余裕を差し引いた実効値）。
    def atlasCapacity(): Int32 =
        let side = maxAtlasSize();
        side * side - (side * side) / 8

    def scaleOf(fontInfo: STBTTFontinfo, bakeSize: Float64, oversample: Float64): Float32 \ IO =
        RenderUtil.f32(
            Float32.toFloat64(STBTruetype.stbtt_ScaleForMappingEmToPixels(
                fontInfo, RenderUtil.f32(bakeSize))) * oversample)

    /// 全グリフの SDF セル（bitmap box + 両側 padding + 詰めの 1px）の合計面積。
    def neededArea(fontInfo: STBTTFontinfo, scale: Float32, padding: Int32,
                   cps: List[Int32]): Int32 \ IO =
        let cellArea = cp -> {
            let stack = MemoryStack.stackPush();
            let x0Buf = stack.mallocInt(1);
            let y0Buf = stack.mallocInt(1);
            let x1Buf = stack.mallocInt(1);
            let y1Buf = stack.mallocInt(1);
            STBTruetype.stbtt_GetCodepointBitmapBox(fontInfo, cp, scale, scale, x0Buf, y0Buf, x1Buf, y1Buf);
            let w = x1Buf.get(0) - x0Buf.get(0) + 2 * padding + 1;
            let h = y1Buf.get(0) - y0Buf.get(0) + 2 * padding + 1;
            discard MemoryStack.stackPop();
            w * h
        };
        List.foldLeft((acc, cp) -> acc + cellArea(cp), 0, cps)

    /// 下見: 各グリフの SDF セル寸法（bitmap box + 両側 padding + 詰めの 1px）を合計し、
    /// シェルフパッキングの取りこぼし余裕 (+約14%) を上乗せして、収まる最小の辺長を選ぶ。
    /// SDF 本体の生成より桁違いに軽い（矩形の計算だけでラスタライズしない）。
    /// どの候補にも収まらない見積もりでも最大候補を返し、実ベイクの溢れ検査に委ねる。
    def chooseAtlasSize(fontInfo: STBTTFontinfo, scale: Float32, padding: Int32, cps: List[Int32]): Int32 \ IO =
        growableAtlasSide(neededArea(fontInfo, scale, padding, cps), () -> sdfCellsOf(fontInfo, scale, padding, cps))

    /// Growable の辺。needed は字の面積の見積もり、cells は字ごとのセル（要る時だけ呼ぶ）。
    pub def growableAtlasSide(needed: Int32, cells: Unit -> List[(Int32, Int32)] \ ef): Int32 \ ef =
        // WhyNot: 面積の見積もりだけで 4096 を選ばない — 行の高さの隙間が余裕を超えると詰め切れず、起動が落ちる。
        let fits = size -> needed + needed / 7 <= size * size and (size >= maxAtlasSize() or shelfFits(size, cells()));
        match List.find(fits, atlasSizeCandidates()) {
            case Some(size) => size
            case None       => maxAtlasSize()
        }

    /// シェルフパッキングのカーソル。ここから tightAtlasSide までは、アトラスの詰め方の決め事（ゲームからは使わない）。
    ///   cx/cy = 次に置く左上 (px)
    ///   rowH  = 現在の行の最大グリフ高 (px)
    pub type alias Shelf = { cx = Int32, cy = Int32, rowH = Int32 }

    /// 空のアトラスの左上から詰め始めるカーソル。
    // WhyNot: 上の 2 行に置かない — 0 行目の左上 2 画素は余白の値と、ならさない書体の印（RenderFontCache.markHard）の置き場。
    // 1 行目も空けないと、LINEAR で読んだ上端の字に 0 行目の余白が半分混ざる。
    pub def emptyShelf(): Shelf = { cx = 0, cy = 2, rowH = 0 }

    /// gw × gh の 1 字を辺 side のアトラスへ置く。行に収まらなければ次の行へ折り返す。
    /// 置けたら (左上 x, 左上 y, 次のカーソル)、アトラスの外へ出るなら None。
    // WhyNot: 実際の焼きと Tight の辺選びで別々に書かない — 片方だけ直すと、選んだ辺に焼きが収まらず溢れる。
    pub def shelfPlace(side: Int32, shelf: Shelf, gw: Int32, gh: Int32): Option[(Int32, Int32, Shelf)] =
        let (cx0, cy0, rowH0) =
            if (shelf#cx + gw > side) (0, shelf#cy + shelf#rowH + 1, 0)
            else (shelf#cx, shelf#cy, shelf#rowH);
        if (cx0 + gw > side or cy0 + gh > side) None
        else Some((cx0, cy0, { cx = cx0 + gw + 1, cy = cy0, rowH = Int32.max(rowH0, gh) }))

    /// 字のセル（gw × gh）を cps の順に詰めて、辺 side に全部収まるか。
    pub def shelfFits(side: Int32, cells: List[(Int32, Int32)]): Bool =
        let step = (acc, cell) -> {
            let (gw, gh) = cell;
            Option.flatMap(shelf -> shelfPlace(side, shelf, gw, gh) |> Option.map(placed -> { let (_, _, next) = placed; next }), acc)
        };
        List.foldLeft(step, Some(emptyShelf()), cells) |> Option.nonEmpty

    /// セルが全部収まる最小の正方形の辺（4 の倍数・4 以上）。8192 でも収まらなければ 8192。
    /// 辺を 4 の倍数にするのは、1 画素 1 バイトの行を UNPACK_ALIGNMENT の既定（4）のまま上げられるようにするため。
    pub def tightAtlasSide(cells: List[(Int32, Int32)]): Int32 =
        let area = List.foldLeft((acc, cell) -> { let (gw, gh) = cell; acc + Int32.toInt64((gw + 1) * (gh + 1)) }, 0i64, cells);
        let widest = List.foldLeft((acc, cell) -> Int32.max(acc, fst(cell)), 0, cells);
        let start = roundUpTo4(Int32.max(4, Int32.max(sqrtCeil(area, 0, maxAtlasSize()), widest)));
        firstFittingSide(start, cells)

    def roundUpTo4(n: Int32): Int32 = ((n + 3) / 4) * 4

    /// lo 以上 hi 以下で s × s ≥ n になる最小の s（無ければ hi）。
    def sqrtCeil(n: Int64, lo: Int32, hi: Int32): Int32 =
        if (lo >= hi) hi
        else {
            let mid = (lo + hi) / 2;
            if (Int32.toInt64(mid) * Int32.toInt64(mid) >= n) sqrtCeil(n, lo, mid) else sqrtCeil(n, mid + 1, hi)
        }

    def firstFittingSide(side: Int32, cells: List[(Int32, Int32)]): Int32 =
        if (side >= maxAtlasSize() or shelfFits(side, cells)) Int32.min(side, maxAtlasSize())
        else firstFittingSide(side + 4, cells)

    /// 字ごとの距離場のセルの寸法（stb の GetGlyphSDF と同じ: 箱 + 両側 padding）。箱が空の字は場所を取らないので含めない。
    def sdfCellsOf(fontInfo: STBTTFontinfo, scale: Float32, padding: Int32, cps: List[Int32]): List[(Int32, Int32)] \ IO =
        let cellOf = cp -> {
            let stack = MemoryStack.stackPush();
            let x0Buf = stack.mallocInt(1);
            let y0Buf = stack.mallocInt(1);
            let x1Buf = stack.mallocInt(1);
            let y1Buf = stack.mallocInt(1);
            STBTruetype.stbtt_GetCodepointBitmapBox(fontInfo, cp, scale, scale, x0Buf, y0Buf, x1Buf, y1Buf);
            let w = x1Buf.get(0) - x0Buf.get(0);
            let h = y1Buf.get(0) - y0Buf.get(0);
            discard MemoryStack.stackPop();
            if (w == 0 or h == 0) None else Some((w + 2 * padding, h + 2 * padding))
        };
        List.filterMap(cellOf, cps)

    /// アトラスの辺の選び方。
    pub enum AtlasSizing {
        /// 4096 か 8192。実行中に字を足す（RenderGlyphGrow）空きを残す。
        case Growable,
        /// 用意した字だけが収まる最小の辺。字を足せない機種（ブラウザ）へ配る物。
        case Tight
    }

    /// シェルフパッキングの進行状態。
    ///   glyphs   = 確定したグリフメトリクス (cp → GlyphMetrics)
    ///   shelf    = 次に置く場所
    ///   overflow = アトラスに収まらず空白（advance のみ）になった字数
    type alias PackState = {
        glyphs   = Map[Int32, TextLayout.GlyphMetrics],
        shelf    = Shelf,
        overflow = Int32
    }

    /// advance のみ持つ（矩形を持たない）グリフメトリクスを作る。スペースや溢れ字用。
    pub def advanceOnlyGlyph(advance: Float64): TextLayout.GlyphMetrics =
        { xOff = 0.0, yOff = 0.0, glyphW = 0.0, glyphH = 0.0,
          advance = advance, s0 = 0.0, t0 = 0.0, s1 = 0.0, t1 = 0.0 }

    /// 作り方のバージョン。SDF の詰め方・padding・oversample・用意する字の選び方を変えたら 1 つ上げる。
    /// 上げないと、前の作り方で取っておいた物をそのまま読んでしまう。
    pub def bakeVersion(): Int32 = 3

    /// 距離場の作り方。起動時にまとめて用意する道と、あとから 1 字ずつ足す道
    /// （RenderGlyphGrow）が同じ見た目になるよう、決め事はここ 1 か所だけに置く。
    ///
    /// oversample: 距離場を焼きサイズの倍率ぶん高い解像度でラスタ化する。集 のように横線が
    /// 密な漢字は等倍だと線の隙間が距離場で潰れるため。幾何の寸法は 1/oversample して
    /// 論理サイズへ戻すので、文字の並びも表示サイズも変わらない。
    /// onedge=127 を境界(≈0.5)とし、1px あたりの距離値を onedge/padding で正規化する。
    pub def oversample(): Float64 = 3.0
    pub def padding(): Int32 = 5
    pub def onedge(): Int8 = 127i8
    pub def pixDistOf(padding: Int32): Float32 = RenderUtil.f32(127.0 / Int32.toFloat64(padding))

    /// 字の外側に取る幅（生成する絵の px）。effectRange を書いた書体だけ広がり、書かない書体は既定の padding のまま。
    /// 字の大きさに対する割合で受けるのは、縁や光の太さが字と一緒に伸びるため。bakeSize は縮めた後の値を渡す。
    pub def paddingFor(effectRange: Option[Float64], bakeSize: Float64): Int32 = match effectRange {
        case None    => padding()
        case Some(r) => Int32.max(padding(), Float64.ceil(r * bakeSize * oversample()) |> Float64.tryToInt32 |> Option.getWithDefault(padding()))
    }

    /// 字の外側に実際に取れた幅を、字の大きさに対する割合で返す。
    pub def effectRangeOf(effectRange: Option[Float64], bakeSize: Float64): Float64 =
        Int32.toFloat64(paddingFor(effectRange, bakeSize)) / (oversample() * bakeSize)

    /// 1 字ぶんの寸法と切り出し位置。距離場を作った結果（画素の大きさ・はみ出し量・送り幅）と
    /// 置いた場所から組む。**起動時に用意するときと後から足すときで同じ式を使う** — ずれると、
    /// あとから足した字だけ位置がおかしい、という気付きにくい壊れ方をする。
    pub def glyphMetricsOf(place: { px = Int32, py = Int32, gw = Int32, gh = Int32 },
                           shape: { xoff = Int32, yoff = Int32, advance = Float64 },
                           sideF: Float64): TextLayout.GlyphMetrics =
        let inv = 1.0 / oversample();
        let pxF = Int32.toFloat64(place#px);
        let pyF = Int32.toFloat64(place#py);
        let gwF = Int32.toFloat64(place#gw);
        let ghF = Int32.toFloat64(place#gh);
        { xOff = Int32.toFloat64(shape#xoff) * inv, yOff = Int32.toFloat64(shape#yoff) * inv,
          glyphW = gwF * inv, glyphH = ghF * inv,
          advance = shape#advance,
          s0 = pxF / sideF, t0 = pyF / sideF,
          s1 = (pxF + gwF) / sideF, t1 = (pyF + ghF) / sideF }

    /// CPU 側だけで焼き上がったアトラス。GL へ上げる前の姿で、
    /// ディスクに取っておく（RenderFontCache）のもこの形。
    pub type alias BakedFont = { atlas = FontAtlas, side = Int32, pixels = ByteBuffer }

    /// Tight の辺 side のアトラスを、実行中に字を足せる辺（4096 か 8192）へ移す時の辺。
    /// 置いた字の下に max(512, 新しい辺/8) 行残る最小を選ぶ。どちらでも残らなければ None。
    // WhyNot: 右の空きを数えない — RenderGlyphGrow は置いた字の一番下より下の行しか使わない。
    pub def growableSideFor(side: Int32): Option[Int32] =
        atlasSizeCandidates() |> List.find(n -> n - side >= Int32.max(512, n / 8))

    /// Tight で生成したアトラスを growableSideFor の辺の左上へ写し、字の UV を新しい辺で計算し直す。
    /// atlas#textureSize・side・pixels を一緒に替える（どれか 1 つだけ替えると字の切り出しがずれる）。
    pub def growableCopy(baked: BakedFont): Option[BakedFont] \ IO =
        growableSideFor(baked#side) |> Option.map(next -> {
            let old = baked#side;
            let pixels = BufferUtils.createByteBuffer(next * next);
            let srcAddr = MemoryUtil.memAddress(baked#pixels);
            let dstAddr = MemoryUtil.memAddress(pixels);
            List.forEach(y ->
                MemoryUtil.memCopy(srcAddr + Int32.toInt64(y * old), dstAddr + Int32.toInt64(y * next), Int32.toInt64(old)),
                List.range(0, old));
            let rescale = (uv: Float64) -> {
                let px = Float64.round(uv * Int32.toFloat64(old));
                px / Int32.toFloat64(next)
            };
            let glyphs = baked#atlas#glyphs |> Map.map(gm ->
                { s0 = rescale(gm#s0), t0 = rescale(gm#t0), s1 = rescale(gm#s1), t1 = rescale(gm#t1) | gm });
            { atlas = { glyphs = glyphs, textureSize = Int32.toFloat64(next) | baked#atlas },
              side = next, pixels = pixels }
        })

    /// 1 つの FontEntry をアトラスにして GPU へ載せる。load は起動時の読み方（RenderFontCache.startupLoader）。
    /// 戻り値: (FontAtlas, TextureInfo) — TextureInfo は registry に登録する用。
    /// onGlyph には「焼き終えた字数 / 全字数」を渡す。日本語フォントは 1 本で数千字あり
    /// 起動時間の大半を占めるので、起動画面はここまで細かく進み具合を見せる。
    pub def bakeFontAtlas(gl: GlContext, entry: RenderAsset.FontEntry,
                          load: (RenderAsset.FontEntry, (Int32, Int32) -> Unit \ IO) -> BakedFont \ IO,
                          onGlyph: (Int32, Int32) -> Unit \ IO): (FontAtlas, RenderAsset.TextureInfo) \ IO =
        let baked = load(entry, onGlyph);
        (baked#atlas, RenderTexture.uploadAlphaMask(gl, baked#side, baked#pixels))

    /// 全グリフを SDF にして 1 枚へ敷き詰める（GL には一切触らない）。
    /// fontBytes は TTF の中身 — 呼び手が既に読んでいる物を渡す（見分けの印を作るのに要るので二度読みしない）。
    pub def bakeFontCpu(entry: RenderAsset.FontEntry, fontBytes: Array[Int8, Global],
                        wanted: Option[Set[Int32]],
                        onGlyph: (Int32, Int32) -> Unit \ IO): BakedFont \ IO =
        bakeFontCpuSized(AtlasSizing.Growable, entry, fontBytes, wanted, onGlyph)

    /// bakeFontCpu の辺の選び方を名指しする版。
    pub def bakeFontCpuSized(sizing: AtlasSizing, entry: RenderAsset.FontEntry, fontBytes: Array[Int8, Global],
                            wanted: Option[Set[Int32]],
                            onGlyph: (Int32, Int32) -> Unit \ IO): BakedFont \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let f32 = RenderUtil.f32;
        let startNanos = System.nanoTime();

        let fontBuffer = BufferUtils.createByteBuffer(Array.length(fontBytes));
        discard fontBuffer.put(fontBytes);
        discard fontBuffer.flip();

        let fontInfo = STBTTFontinfo.malloc();
        discard STBTruetype.stbtt_InitFont(fontInfo, fontBuffer);

        // 作り方の決め事は共有（後から足すときと同じ見た目にするため）。
        let oversample = oversample();
        let cff = RenderGlyphSdf.isCff(fontBuffer);

        // このフォントが持つ字を全部数え、要求された焼きサイズが最大アトラスに収まるか下見する。
        // 収まらなければ収まる大きさまで自動で縮める（少しぼやけるだけで、文字の並びは変わらない）。
        let cps = fontCodepoints(fontInfo, wanted);
        let glyphCount = List.length(cps);
        // 下見（収まる焼きサイズ探し・アトラス辺長選び）も全字を 2 度走査するので体感に出る。
        // まだ何割かは言えないので、本数不明（0）として知らせる — 起動画面は
        // 溜まる棒でなく流れるバーになり、進み具合が出せない間も止まって見えない。
        onGlyph(0, 0);
        let bakeSize = fitBakeSize(fontInfo, entry#fontSize, entry#effectRange, oversample, cps,
            () -> onGlyph(0, 0));
        let padding = paddingFor(entry#effectRange, bakeSize);
        if (bakeSize < entry#fontSize)
            println("[RenderFont] '${entry#name}': ${List.length(cps)} 字は焼きサイズ "
                + "${entry#fontSize} では最大アトラスに入らないので ${bakeSize} に縮めました"
                + "（文字の並びは変わりません。くっきりさせたいなら字数の少ないフォントにするか、"
                + "project.json の fontSize を下げて意図した値を明示してください"
                + (if (Option.isEmpty(entry#effectRange)) "" else "。effectRange を小さくすると 1 字の場所が減ります") + "）")
        else ();

        // em ベースの補正サイズ。SDF/advance のスケールはこの emScale を使う（従来の
        // PackFontRanges が内部で使う ScaleForPixelHeight(bakeSize) と数学的に一致する）。
        let emScale = Float32.toFloat64(
            STBTruetype.stbtt_ScaleForMappingEmToPixels(fontInfo, f32(bakeSize)));

        // フォントの正式メトリクスを取得
        let metricStack = MemoryStack.stackPush();
        let ascentBuf = metricStack.mallocInt(1);
        let descentBuf = metricStack.mallocInt(1);
        let lineGapBuf = metricStack.mallocInt(1);
        STBTruetype.stbtt_GetFontVMetrics(fontInfo, ascentBuf, descentBuf, lineGapBuf);
        let ascent = Int32.toFloat64(ascentBuf.get(0)) * emScale;
        let descent = -1.0 * Int32.toFloat64(descentBuf.get(0)) * emScale;
        let lineGap = Int32.toFloat64(lineGapBuf.get(0)) * emScale;
        discard MemoryStack.stackPop();

        let scale = f32(emScale * oversample);

        // 焼きサイズが決まったので、それが収まる最小のアトラス辺長を選ぶ。
        // 日本語フルフォントでも自動で 8192 に広がり、それでも足りなければ上で縮んでいるので、
        // ゲーム側は fontSize を品質だけで選べばよい（容量の心配をしない）。
        let bitmapSize = match sizing {
            case AtlasSizing.Growable => chooseAtlasSize(fontInfo, scale, padding, cps)
            case AtlasSizing.Tight    => tightAtlasSide(sdfCellsOf(fontInfo, scale, padding, cps))
        };
        let bitmapSizeF = Int32.toFloat64(bitmapSize);
        println("[RenderFont] '${entry#name}': ${List.length(cps)} グリフ → ${bitmapSize}x${bitmapSize} アトラス");

        // 全グリフを SDF 化してアトラスに敷き詰める（シェルフパッキング）。
        // bitmap は破壊的に書き込む。1 グリフ生成→blit→メトリクス確定をクロージャで回す。
        let bitmap = BufferUtils.createByteBuffer(bitmapSize * bitmapSize);
        let bakeGlyph = (st: PackState, cp: Int32) -> {
                let stack = MemoryStack.stackPush();
                let advBuf = stack.mallocInt(1);
                let lsbBuf = stack.mallocInt(1);
                STBTruetype.stbtt_GetCodepointHMetrics(fontInfo, cp, advBuf, lsbBuf);
                let advance = Int32.toFloat64(advBuf.get(0)) * emScale;
                let field = RenderGlyphSdf.ofCodepoint(fontInfo, cff, { scale = scale, codepoint = cp, padding = padding });
                let sdf = field#pixels;
                let next =
                    if (Objects.isNull(sdf))
                        // グリフ無し（スペース等）。advance だけ記録し矩形は 0。
                        { glyphs = Map.insert(cp, advanceOnlyGlyph(advance), st#glyphs) | st }
                    else {
                        let gw = field#w;
                        let gh = field#h;
                        match shelfPlace(bitmapSize, st#shelf, gw, gh) {
                        case None =>
                            // アトラス溢れ。描けないが advance は活かし、末尾で警告を出す。
                            (field#release)();
                            { glyphs = Map.insert(cp, advanceOnlyGlyph(advance), st#glyphs),
                              shelf = st#shelf, overflow = st#overflow + 1 }
                        case Some((cx0, cy0, nextShelf)) =>
                            // SDF ビットマップ (gw×gh) をアトラスの (cx0,cy0) に書き込む。
                            // 行ごとにまとめて写す。1 画素ずつ運ぶ書き方と焼き時間は変わらない
                            // （実測で差は出ない — 時間は距離場を作る側に入っている）。
                            let srcAddr = MemoryUtil.memAddress(sdf);
                            let dstAddr = MemoryUtil.memAddress(bitmap);
                            let rowBytes = Int32.toInt64(gw);
                            List.forEach(y ->
                                MemoryUtil.memCopy(
                                    srcAddr + Int32.toInt64(y * gw),
                                    dstAddr + Int32.toInt64((cy0 + y) * bitmapSize + cx0),
                                    rowBytes),
                                List.range(0, gh));
                            (field#release)();
                            let gm = glyphMetricsOf(
                                { px = cx0, py = cy0, gw = gw, gh = gh },
                                { xoff = field#xoff, yoff = field#yoff, advance = advance },
                                bitmapSizeF);
                            { glyphs = Map.insert(cp, gm, st#glyphs),
                              shelf = nextShelf, overflow = st#overflow }
                        }
                    };
                discard MemoryStack.stackPop();
                next
        };
        let initSt: PackState = { glyphs = Map.empty(), shelf = emptyShelf(), overflow = 0 };
        // 焼けた字数の数え上げは PackState に載せず、報告のためだけの数として外に置く
        // （詰め方の状態と、進み具合の見せ方を混ぜない）。
        let bakedCount = Array#{0} @ Global;
        let finalSt = List.foldLeft((st, cp) -> {
            let next = bakeGlyph(st, cp);
            let done = Array.get(0, bakedCount) + 1;
            Array.put(done, 0, bakedCount);
            onGlyph(done, glyphCount);
            next
        }, initSt, cps);
        // 溢れは起動エラーにする: 空白文字での出荷は「フォントが壊れた」ように見え、
        // 警告 1 行では見逃されるため。焼きサイズは fitBakeSize が収まる大きさまで縮めて
        // あるので、ここへ届くのは詰め方（シェルフパッキング）側の不具合。
        let glyphs =
            if (finalSt#overflow > 0)
                bug!("フォント '${entry#name}' の ${finalSt#overflow} 字が ${bitmapSize}x${bitmapSize} "
                    + "アトラスに収まりません（焼きサイズ ${bakeSize} は下見では収まる見積もりでした "
                    + "— engine の詰め方の不具合）")
            else
                finalSt#glyphs;

        // 左上の 1 画素 = 字の外側の余白（距離場の画素）。シェーダーが画面 1px ぶんの距離の変化を出すのに使う。
        // WhyNot: instance や TextureInfo の欄で渡さない — アトラスごとの値 1 つで、絵と一緒に運べば描き手もキャッシュも同じ物を読む。
        discard bitmap.put(0, Int32.tryToInt8(Int32.min(padding, 127)) |> Option.getWithDefault(127i8));

        // fontInfo は fontBuffer の中身を指すだけ。焼き終わるまで回収させない（回収されると別の中身を読む）。
        Reference.reachabilityFence(fontBuffer);
        fontInfo.free();

        // 焼きに何秒かかったかは起動時間の内訳そのもの。字数と一緒に必ず出す。
        let seconds = Int64.toFloat64(System.nanoTime() - startNanos) / 1000000000.0;
        println("[RenderFont] '${entry#name}': ${List.length(cps)} グリフを ${seconds} 秒で焼きました");

        let atlas: FontAtlas = {
            textureName = "font_${entry#name}",
            fontSize = bakeSize,
            textureSize = bitmapSizeF,
            ascent = ascent,
            descent = descent,
            lineGap = lineGap,
            effectRange = effectRangeOf(entry#effectRange, bakeSize),
            glyphs = glyphs
        };
        { atlas = atlas, side = bitmapSize, pixels = bitmap }
    }

    /// 全 FontEntry をベイクし、(名前→FontAtlas) と更新済み TextureRegistry を返す。
    /// onProgress には「フォント名・焼き終えた字数・全字数」を渡す。
    /// load は起動時の読み方（RenderFontCache.startupLoader）。
    pub def bakeFontAtlases(gl: GlContext, manifest: List[RenderAsset.FontEntry],
                            registry: RenderAsset.TextureRegistry,
                            load: (RenderAsset.FontEntry, (Int32, Int32) -> Unit \ IO) -> BakedFont \ IO,
                            onProgress: (String, Int32, Int32) -> Unit \ IO): (Map[String, FontAtlas], RenderAsset.TextureRegistry) \ IO =
        List.foldLeft((acc, entry) -> {
            let (atlases, reg) = acc;
            // 文言の組み立ては字ごとでなくフォントごとに 1 回。進捗は数千回呼ばれる。
            let report = (done, total) -> onProgress(entry#name, done, total);
            let (atlas, texInfo) = bakeFontAtlas(gl, entry, load, report);
            println("  Font '${entry#name}' baked (${atlas#textureName})");
            let newAtlases = Map.insert(entry#name, atlas, atlases);
            let newReg = Map.insert(atlas#textureName, texInfo, reg);
            (newAtlases, newReg)
        }, (Map.empty(), registry), manifest)

}
