// Plugin.MessagePage — メッセージウィンドウの頁（ADV の 1 行・NVL の積み重ね）と、行ごとの字の倍率・<<text>> の引数の表。
// 描く物も字送りも持たない（見えている字の数は呼ぶ側が持つ）。Plugin.Conversation にも他の Plugin にも頼らない純粋な関数だけ。
//
// 例（conversation の hooks から）:
//   World:  { conversation = Conversation.empty(), page = MessagePage.empty(), ... }
//   hooks:  { line = (_, l, w) -> MessagePage.recordLine(config, fits, l, w), ... }
//   fits:   MessagePage.makeFits(maxRows, line -> MessagePage.computeRows(size * line#scale, rubySize * line#scale, width, line))
// 例（自前の読み進めから）:
//   let entry = MessagePage.lineOf(config, 話し手の表示名, yarnLine, w#page);
//   { page = MessagePage.show(fits, entry, w#page) | w }
//   既読: MessagePage.withRead(Backlog.lastWasRead(w), entry) を show へ（Backlog に頼らない。Bool を渡すだけ）
//   <<window off>>: MessagePage.withMode(Mode.Off, w#page)・描く時は isVisible
//   <<text>>: YarnCommands.spec に MessagePage.textParams("../kind.json") を並べ、apply で MessagePage.styleOfArgs(config, args, w#page) → withStyle
pub mod Plugin.MessagePage {

    use fge::{DocJson, JsonCodec, Log, Rect2, RichText, Yarn, YarnCommands}
    use fge::YarnCommands.{DocRef, Param}
    use Util.Json.{Json, JsonError}

    /// ADV = 今の行を窓に出す（古い行は入り切る範囲だけ残す）・NVL = 行を頁に積み、入り切らなくなったらめくる・
    /// Off = 窓を隠す（行は ADV と同じに受けて持つ。描くかどうかはゲームが isVisible で決める）。
    pub enum Mode with Eq, ToString {
        case Adv
        case Nvl
        case Off
    }

    /// 次の行を出す時に今の行を頁に積むか。Append = 積む・NewPage = 積まずに新しい頁から始める（turn の後）。
    pub enum NextLine with Eq, ToString {
        case Append
        case NewPage
    }

    /// 1 行。speaker = 表示名（地の文は空）・speakerId = 台本の話し手の id・text = 出す字（quotes なら台詞は「」込み）。
    /// source = 台本の行（選んだ選択肢のログ行などは None）・scale = 出した時の字の倍率（後で size を戻しても出ている行は変わらない）・
    /// wasRead = 出す前から既読だったか（withRead で入れる。既読の色を変えるゲームが描く時に読む）。
    pub type alias Line = { speaker = String, speakerId = String, text = String, rubies = List[RichText.Ruby], source = Option[Yarn.Source], scale = Float64, wasRead = Bool }

    /// <<text>> で決めた字の置き方。size = Config#textSizes の名前（空 = 倍率 1）・align / place は書いた時だけ・speed = 字送りの速さの倍率。
    pub type alias TextStyle = { size = String, align = Option[String], place = Option[String], speed = Float64 }

    /// 窓の薄さ（フェード中: alpha が target へ seconds 秒で動く）。
    pub type alias WindowFade = { alpha = Float64, target = Float64, seconds = Float64 }

    /// lines = 頁に積んだ読み終えた行（古い順）・current = 今の行・next = 次の行を積むか・mode・style・fade。
    pub type alias Page = { lines = List[Line], current = Option[Line], next = NextLine, mode = Mode, style = TextStyle, fade = WindowFade }

    /// textSizes = 大きさの名前 → 倍率・quotes = 台詞（話し手のある行）を「」で包むか。
    pub type alias Config = { textSizes = Map[String, Float64], quotes = Bool }

    pub def defaultStyle(): TextStyle = { size = "", align = None, place = None, speed = 1.0 }

    def settledFade(mode: Mode): WindowFade =
        let a = if (mode == Mode.Off) 0.0 else 1.0;
        { alpha = a, target = a, seconds = 0.0 }

    pub def empty(): Page = { lines = Nil, current = None, next = NextLine.Append, mode = Mode.Adv, style = defaultStyle(), fade = settledFade(Mode.Adv) }

    pub def defaultConfig(): Config = { textSizes = Map.empty(), quotes = false }

    // ── Config ──

    /// { "textSizes": { 名前: 倍率 }, "quotes": 真偽 }。textSizes と quotes は無ければ空と false。形が違えば Err。
    pub def configOf(json: Json): Result[JsonError, Config] =
        forM (
            obj   <- JsonCodec.requireObject("config", json);
            sizes <- match Map.get("textSizes", obj) {
                case None    => Ok(Map.empty())
                case Some(j) => sizesOf(j)
            }
        ) yield { textSizes = sizes, quotes = JsonCodec.boolOr("quotes", false, obj) }

    def sizesOf(json: Json): Result[JsonError, Map[String, Float64]] =
        JsonCodec.requireObject("textSizes", json) |> Result.flatMap(obj ->
            Map.toList(obj) |> List.foldLeft((acc, pair) ->
                Result.flatMap(m -> JsonCodec.requireFloat(fst(pair), obj) |> Result.map(v -> Map.insert(fst(pair), v, m)), acc), Ok(Map.empty())))

    /// configOf を読み、読めなければ fallback で 1 行知らせて続ける。
    pub def configOr(fallback: Config, json: Json): Config = match configOf(json) {
        case Ok(config) => config
        case Err(_)     => Log.fellBackThen("message-page", "config", "fallback", "textSizes は 名前: 倍率（数）のオブジェクト・quotes は真偽", fallback)
    }

    // ── 行 ──

    /// 台本の台詞を 1 行に。name = 話し手の表示名（地の文は空になる）。今の style の倍率を行の欄 scale へ書き込む。
    pub def lineOf(config: Config, name: String, line: Yarn.Line, page: Page): Line =
        let rubies = Yarn.rubiesOf(line);
        let scale = Map.get(page#style#size, config#textSizes) |> Option.getWithDefault(1.0);
        if (String.isEmpty(line#speaker) or not config#quotes)
            { speaker = if (String.isEmpty(line#speaker)) "" else name, speakerId = line#speaker, text = line#text, rubies = rubies,
              source = Some(line#source), scale = scale, wasRead = false }
        else
            { speaker = name, speakerId = line#speaker, text = "「${line#text}」", rubies = rubies |> List.map(r -> { start = r#start + 1 | r }),
              source = Some(line#source), scale = scale, wasRead = false }

    /// 行の既読を入れる（lineOf は既読を知らない。Backlog と使うなら Backlog.lastWasRead(w) を渡す）。
    pub def withRead(wasRead: Bool, line: Line): Line = { wasRead = wasRead | line }

    /// 地の文の 1 行（話し手なし・ルビなし・倍率 1）。
    pub def plainLine(text: String, source: Option[Yarn.Source]): Line =
        { speaker = "", speakerId = "", text = text, rubies = Nil, source = source, scale = 1.0, wasRead = false }

    /// 選んだ選択肢をログに残す形（「→ 選んだ字」。台本の行ではないので source は無い）。
    pub def choiceLine(text: String): Line = plainLine("→ ${text}", None)

    // ── 頁 ──

    /// 次の行を出す。今の行を頁に積んでから出す（turn の後は積まない）。
    /// 入り切らない時、NVL は頁をめくり（積んだ行を捨て）、ADV は入り切るまで古い行から落とす。
    /// fits = 頁に積んだ行と新しい行が入り切るか（makeFits で作る）。ADV を常に 1 行にするなら lines -> List.length(lines) <= 1。
    pub def show(fits: List[Line] -> Bool, line: Line, page: Page): Page =
        let kept = keptOf(page);
        let lines = match page#mode {
            case Mode.Nvl => if (fits(List.append(kept, line :: Nil))) kept else Nil
            case Mode.Adv => latestFitting(fits, line, kept)
            case Mode.Off => latestFitting(fits, line, kept)
        };
        { lines = lines, current = Some(line), next = NextLine.Append | page }

    /// 次の行を出す時に頁に残る行（今の行を積んだ物。turn の後は空）。
    def keptOf(page: Page): List[Line] = match (page#next, page#current) {
        case (NextLine.Append, Some(prev)) => List.append(page#lines, prev :: Nil)
        case _                             => Nil
    }

    /// line を出すと show が NVL の頁をめくるか（積んだ行があり、新しい行と一緒に入り切らない）。
    pub def isFullFor(fits: List[Line] -> Bool, line: Line, page: Page): Bool =
        let kept = keptOf(page);
        page#mode == Mode.Nvl and not List.isEmpty(kept) and not fits(List.append(kept, line :: Nil))

    def latestFitting(fits: List[Line] -> Bool, line: Line, kept: List[Line]): List[Line] =
        if (List.isEmpty(kept) or fits(List.append(kept, line :: Nil))) kept
        else latestFitting(fits, line, List.drop(1, kept))

    /// 場面が変わった: 次の行から新しい頁にする。今の行は出したまま。
    pub def turn(page: Page): Page = { lines = Nil, next = NextLine.NewPage | page }

    /// 頁をめくる（<<window clear>>）。今の行も消す。mode と style は変えない。
    pub def clear(page: Page): Page = { lines = Nil, current = None, next = NextLine.Append | page }

    /// 窓を出す型か（Off かつフェードも終わっていれば偽）。
    pub def isVisible(page: Page): Bool = page#mode != Mode.Off or page#fade#alpha > 0.0001

    /// 窓の今の濃さ（0 = 隠れている・1 = 見えている。描く時の alpha に掛ける）。
    pub def fadeAlpha(page: Page): Float64 = page#fade#alpha

    /// 窓がフェード中か。
    pub def isFading(page: Page): Bool = Float64.abs(page#fade#alpha - page#fade#target) > 0.0001

    /// ADV / NVL / Off をその場で替える。替わる時は頁をめくる・同じなら何もしない。
    pub def withMode(mode: Mode, page: Page): Page =
        if (mode == page#mode) page else { mode = mode, fade = settledFade(mode) | clear(page) }

    /// 窓を seconds 秒かけて消す（<<window off time=>>）。seconds が 0 以下ならその場で消す。
    pub def fadeOut(seconds: Float64, page: Page): Page =
        let s = Float64.max(0.0, seconds);
        let alpha = if (s <= 0.0) 0.0 else page#fade#alpha;
        { mode = Mode.Off, fade = { alpha = alpha, target = 0.0, seconds = s } | page }

    /// 窓を seconds 秒かけて出す（<<window on time=>>）。mode が Off なら Adv に戻す。seconds が 0 以下ならその場で出す。
    pub def fadeIn(mode: Mode, seconds: Float64, page: Page): Page =
        let targetMode = if (mode == Mode.Off) Mode.Adv else mode;
        let s = Float64.max(0.0, seconds);
        let alpha = if (s <= 0.0) 1.0 else page#fade#alpha;
        let base = if (page#mode != Mode.Off and page#mode != targetMode) clear(page) else page;
        { mode = targetMode, fade = { alpha = alpha, target = 1.0, seconds = s } | base }

    /// 窓のフェードを dt 秒ぶん進める（毎フレーム呼ぶ）。
    pub def stepFade(dt: Float64, page: Page): Page =
        let f = page#fade;
        if (not isFading(page) or dt <= 0.0) page
        else if (f#seconds <= 0.0) { fade = { alpha = f#target, target = f#target, seconds = 0.0 } | page }
        else {
            let step = dt / f#seconds;
            let next = if (f#target > f#alpha) Float64.min(f#target, f#alpha + step) else Float64.max(f#target, f#alpha - step);
            { fade = { alpha = next | f } | page }
        }

    pub def withStyle(style: TextStyle, page: Page): Page = { style = style | page }

    // ── 入るか ──

    /// 行の列が maxRows 行に入るかの述語を作る。rowsOf は 1 行の折り返しの行数（computeRows）。倍率 scale の行は高さが scale 倍。
    pub def makeFits(maxRows: Int32, rowsOf: Line -> Int32): List[Line] -> Bool = lines ->
        let height = lines |> List.foldLeft((sum, line) -> sum + Int32.toFloat64(rowsOf(line)) * line#scale, 0.0);
        height <= Int32.toFloat64(maxRows)

    /// 行が幅 maxWidth で何行に折れるか（字の大きさ size・ルビ rubySize。全角は size・半角は size の半分で数える目安）。
    pub def computeRows(size: Float64, rubySize: Float64, maxWidth: Float64, line: Line): Int32 =
        let charWidth = ch -> if (Char.toBmpCodePoint(ch) < 128) size * 0.5 else size;
        let rubyWidth = text -> Int32.toFloat64(String.length(text)) * rubySize;
        RichText.rubyLineCountBy(charWidth, rubyWidth, rubySize, maxWidth, line#rubies, RichText.plain(line#text) :: Nil)

    // ── 受ける ──

    /// 行を受けて頁に積む 1 行。speaker は台本の id のまま表示名にする（名前を替えるなら lineOf と show を自分で呼ぶ）。
    pub def recordLine(config: Config, fits: List[Line] -> Bool, line: Yarn.Line, w: { page = Page | r }): { page = Page | r } =
        { page = show(fits, lineOf(config, line#speaker, line, w#page), w#page) | w }

    // ── <<text>> ──

    def placeParam(): Param.Opt[String] =
        Param.choice("at", "top" :: "center" :: "bottom" :: Nil) |> Param.oneOf("what")

    def sizeParam(refs: List[DocRef]): Param.Opt[String] =
        Param.name("size", refs) |> Param.oneOf("what")

    def alignParam(): Param.Opt[String] =
        Param.choice("align", "left" :: "center" :: Nil) |> Param.oneOf("what")

    def speedParam(): Param.Opt[Float64] =
        Param.num("speed", 0.05, 10.0) |> Param.oneOf("what")

    /// <<text size= speed= align= at=>> の引数の表（size の名前は docPath の Doc の textSizes から。lock= などはゲームが足す）。
    pub def textParams(docPath: String): List[Param.Erased] =
        Param.erase(placeParam()) :: Param.erase(sizeParam(DocRef.Keys(docPath, "textSizes") :: Nil)) :: Param.erase(alignParam()) :: Param.erase(speedParam()) :: Nil

    /// <<text>> の表（extra = ゲームだけの引数）。
    pub def textSpec(docPath: String, extra: List[Param.Erased]): YarnCommands.Spec =
        YarnCommands.spec("text", "字の置き場（at = NVL の頁の中の top・center・bottom）・大きさ（size）・揃え（align）・文字送りの速さの倍率（speed）",
                          List.append(textParams(docPath), extra))

    /// 引数を今の style へ重ねた新しい style。ADV で at= を書いた・知らない size は Err（直し方の 1 行）。
    pub def styleOfArgs(config: Config, args: YarnCommands.Args, page: Page): Result[String, TextStyle] =
        let place = Param.getOpt(placeParam(), args);
        let sizeName = Param.getOpt(sizeParam(Nil), args);
        let align = Param.getOpt(alignParam(), args);
        let speed = Param.getOpt(speedParam(), args);
        let style = page#style;
        if (Option.nonEmpty(place) and page#mode == Mode.Adv)
            Err("at= は NVL の頁の中の置き場（今の型は ADV）")
        else if (sizeName |> Option.exists(n -> not Map.memberOf(n, config#textSizes)))
            Err("知らない字の大きさ '${Option.getWithDefault("", sizeName)}'（Config の textSizes にある名前: ${String.intercalate(", ", Map.keysOf(config#textSizes) |> Set.toList)}）")
        else
            Ok({ size = sizeName |> Option.getWithDefault(style#size),
                 align = match align { case Some(a) => Some(a) case None => style#align },
                 place = match place { case Some(p) => Some(p) case None => style#place },
                 speed = speed |> Option.getWithDefault(style#speed) })

    // ── <<window>> ──

    def windowModeParam(): Param.Req[String] =
        Param.choice("mode", "adv" :: "nvl" :: "off" :: "on" :: "clear" :: Nil) |> Param.at(1) |> Param.required

    def windowTimeParam(): Param.Opt[Float64] = Param.num("time", 0.0, 10.0)

    /// <<window adv|nvl|off|on|clear [time=秒]>> の引数の表。
    pub def windowParams(): List[Param.Erased] =
        Param.erase(windowModeParam()) :: Param.erase(windowTimeParam()) :: Nil

    /// <<window>> の表（extra = ゲームだけの引数）。
    pub def windowSpec(extra: List[Param.Erased]): YarnCommands.Spec =
        YarnCommands.spec("window", "メッセージ枠の型（adv・nvl）・頁をめくる（clear）・枠を消す/出す（off・on。time = フェード秒）",
                          List.append(windowParams(), extra))

    /// <<window>> の引数を頁へ反映する。defaultFade = time を省いた時のフェード秒・restoreMode = on の時に戻す型。
    pub def applyWindowArgs(defaultFade: Float64, restoreMode: Mode, args: YarnCommands.Args, page: Page): Page =
        let seconds = Param.getOpt(windowTimeParam(), args) |> Option.getWithDefault(defaultFade);
        match Param.get(windowModeParam(), args) {
            case "clear" => clear(page)
            case "off"   => fadeOut(seconds, page)
            case "on"    => fadeIn(restoreMode, seconds, page)
            case "adv"   => fadeIn(Mode.Adv, seconds, page)
            case "nvl"   => fadeIn(Mode.Nvl, seconds, page)
            case _       => page
        }

    // ── 標準レイアウト計算（縦横の枠と選択肢が重ならない配置） ──

    /// 標準の配置結果。window = メッセージ枠・帯の矩形、text = 本文の矩形、choices = 選択肢ごとの矩形（上から順）。
    pub type alias Layout = { window = Rect2.Rect2, text = Rect2.Rect2, choices = List[Rect2.Rect2], isPortrait = Bool }

    def makeRect(x: Float64, y: Float64, w: Float64, h: Float64): Rect2.Rect2 =
        { position = { x = x, y = y }, size = { x = Float64.max(0.0, w), y = Float64.max(0.0, h) } }

    /// 画面サイズ・モード・選択肢数・現在の台詞高さ（px）から、本文と選択肢が絶対に重ならない標準矩形組を返す。
    /// 縦画面（h > w）の ADV は既定で画面下の帯になり、選択肢がある間は textHeight ぶんだけ 1 つ目の選択肢の上まで自動で持ち上げる。
    pub def layout(screen: { w = Float64, h = Float64 }, mode: Mode, choiceCount: Int32, textHeight: Float64): Layout =
        let w = Float64.max(1.0, screen#w);
        let h = Float64.max(1.0, screen#h);
        let isPortrait = h > w;
        let n = Int32.max(0, choiceCount);
        if (isPortrait) portraitLayout(w, h, mode, n, textHeight)
        else landscapeLayout(w, h, mode, n)

    def landscapeLayout(w: Float64, h: Float64, mode: Mode, n: Int32): Layout =
        let marginX = w * 0.06;
        let gap = 12.0;
        let choiceH = Float64.min(48.0, h * 0.085);
        let choiceW = w * 0.56;
        let choiceX = (w - choiceW) / 2.0;
        match mode {
            case Mode.Adv =>
                let winH = h * 0.28;
                let winY = h - winH - h * 0.04;
                let window = makeRect(marginX, winY, w - 2.0 * marginX, winH);
                let text = makeRect(window#position#x + 24.0, window#position#y + 16.0, window#size#x - 48.0, window#size#y - 32.0);
                let total = if (n <= 0) 0.0 else Int32.toFloat64(n) * choiceH + Int32.toFloat64(n - 1) * gap;
                let top = Float64.max(16.0, (winY - total) / 2.0);
                let choices = List.range(0, n) |> List.map(i -> makeRect(choiceX, top + Int32.toFloat64(i) * (choiceH + gap), choiceW, choiceH));
                { window = window, text = text, choices = choices, isPortrait = false }
            case _ =>
                let window = makeRect(0.0, 0.0, w, h);
                let total = if (n <= 0) 0.0 else Int32.toFloat64(n) * choiceH + Int32.toFloat64(n - 1) * gap;
                let choicesTop = h - h * 0.1 - total;
                let choices = List.range(0, n) |> List.map(i -> makeRect(choiceX, choicesTop + Int32.toFloat64(i) * (choiceH + gap), choiceW, choiceH));
                let textTop = h * 0.08;
                let textBottom = if (n > 0) choicesTop - 20.0 else h - h * 0.1;
                let text = makeRect(w * 0.1, textTop, w * 0.8, textBottom - textTop);
                { window = window, text = text, choices = choices, isPortrait = false }
        }

    def portraitLayout(w: Float64, h: Float64, mode: Mode, n: Int32, textHeight: Float64): Layout =
        let marginX = w * 0.07;
        let gap = 12.0;
        let choiceH = Float64.min(72.0, h * 0.08);
        let bottomSafe = h * 0.14;
        let total = if (n <= 0) 0.0 else Int32.toFloat64(n) * choiceH + Int32.toFloat64(n - 1) * gap;
        let choicesTop = h - bottomSafe - total;
        let choices = List.range(0, n) |> List.map(i -> makeRect(marginX, choicesTop + Int32.toFloat64(i) * (choiceH + gap), w - 2.0 * marginX, choiceH));
        let topFloor = h * 0.08;
        match mode {
            case Mode.Adv =>
                let needH = Float64.max(64.0, textHeight);
                if (n > 0) {
                    let textBottom = choicesTop - 18.0;
                    let textTop = Float64.max(topFloor, textBottom - needH);
                    let text = makeRect(marginX, textTop, w - 2.0 * marginX, textBottom - textTop);
                    let winTop = Float64.max(0.0, textTop - 16.0);
                    let window = makeRect(0.0, winTop, w, h - winTop);
                    { window = window, text = text, choices = choices, isPortrait = true }
                } else {
                    let bandH = Float64.max(h * 0.25, needH + 48.0);
                    let winTop = Float64.max(topFloor, h - bandH);
                    let window = makeRect(0.0, winTop, w, h - winTop);
                    let text = makeRect(marginX, winTop + 16.0, w - 2.0 * marginX, h - winTop - 32.0);
                    { window = window, text = text, choices = Nil, isPortrait = true }
                }
            case _ =>
                let window = makeRect(0.0, 0.0, w, h);
                let textBottom = if (n > 0) choicesTop - 20.0 else h - bottomSafe;
                let text = makeRect(marginX, topFloor, w - 2.0 * marginX, textBottom - topFloor);
                { window = window, text = text, choices = choices, isPortrait = true }
        }

    // ── 残す形（セーブ） ──

    def sourceToJson(source: Option[Yarn.Source]): Json = match source {
        case Some(s) => Json.JString(Yarn.sourceText(s))
        case None    => Json.JNull
    }

    /// 「ファイル:行」を最後の : で割って戻す（パスに : が入っていても行は最後の数）。読めなければ None。
    def sourceFromJson(json: Json): Option[Yarn.Source] =
        JsonCodec.expectString(json) |> Option.flatMap(text -> match List.reverse(String.splitOn(substr = ":", text)) {
            case n :: f :: rest => Int32.fromString(n) |> Option.map(line -> { file = String.intercalate(":", List.reverse(f :: rest)), line = line })
            case _              => None
        })

    def lineToJson(line: Line): Json =
        let ruby = (r: RichText.Ruby) -> JsonCodec.encodeObject(("start", JsonCodec.encodeInt(r#start)) :: ("length", JsonCodec.encodeInt(r#length)) :: ("text", Json.JString(r#text)) :: Nil);
        JsonCodec.encodeObject(("speaker", Json.JString(line#speaker)) :: ("speakerId", Json.JString(line#speakerId)) :: ("text", Json.JString(line#text))
            :: ("rubies", JsonCodec.encodeList(ruby, line#rubies)) :: ("source", sourceToJson(line#source)) :: ("scale", JsonCodec.encodeFloat(line#scale)) :: ("wasRead", JsonCodec.encodeBool(line#wasRead)) :: Nil)

    def bad(message: String): JsonError = DocJson.jsonError(DocJson.PathTag.Root, Set#{message})

    // WhyNot: 無い欄は古い形として既定で読み、有るのに形が違う欄は Err にする（黙って既定に替えない）。
    def stringOr(key: String, fallback: String, obj: Map[String, Json]): Result[JsonError, String] =
        match Map.get(key, obj) {
            case None    => Ok(fallback)
            case Some(v) => JsonCodec.expectString(v) |> Option.toOk(bad("'${key}' は字で書く"))
        }

    def boolOr(key: String, fallback: Bool, obj: Map[String, Json]): Result[JsonError, Bool] =
        match Map.get(key, obj) {
            case None    => Ok(fallback)
            case Some(v) => JsonCodec.expectBool(v) |> Option.toOk(bad("'${key}' は true か false"))
        }

    def intOr(key: String, fallback: Int32, obj: Map[String, Json]): Result[JsonError, Int32] =
        match Map.get(key, obj) {
            case None    => Ok(fallback)
            case Some(_) => JsonCodec.requireInt(key, obj)
        }

    def listOf(decode: Json -> Result[JsonError, t], key: String, json: Json): Result[JsonError, List[t]] = match json {
        case Json.JArray(items) =>
            Vector.toList(items) |> List.foldRight((j, acc) -> forM (v <- decode(j); rest <- acc) yield v :: rest, Ok(Nil))
        case _                  => Err(bad("'${key}' は並びで書く"))
    }

    def rubyFromJson(json: Json): Result[JsonError, RichText.Ruby] =
        forM (obj <- JsonCodec.requireObject("rubies の 1 つ", json);
              start <- intOr("start", 0, obj);
              length <- intOr("length", 0, obj);
              text <- stringOr("text", "", obj))
        yield { start = start, length = length, text = text }

    def lineFromJson(json: Json): Result[JsonError, Line] =
        forM (obj <- JsonCodec.requireObject("line", json);
              text <- JsonCodec.requireString("text", obj);
              speaker <- stringOr("speaker", "", obj);
              speakerId <- stringOr("speakerId", "", obj);
              rubies <- match Map.get("rubies", obj) {
                  case None    => Ok(Nil)
                  case Some(j) => listOf(rubyFromJson, "rubies", j)
              };
              source <- sourceOf(obj);
              scale <- JsonCodec.requireFloatOr("scale", 1.0, obj);
              wasRead <- boolOr("wasRead", false, obj))
        yield { speaker = speaker, speakerId = speakerId, text = text, rubies = rubies, source = source, scale = scale, wasRead = wasRead }

    def sourceOf(obj: Map[String, Json]): Result[JsonError, Option[Yarn.Source]] = match Map.get("source", obj) {
        case None             => Ok(None)
        case Some(Json.JNull) => Ok(None)
        case Some(j)          => sourceFromJson(j) |> Option.map(Some) |> Option.toOk(bad("'source' は \"ファイル:行\""))
    }

    def styleToJson(style: TextStyle): Json =
        let opt = (o: Option[String]) -> o |> Option.map(Json.JString) |> Option.getWithDefault(Json.JNull);
        JsonCodec.encodeObject(("size", Json.JString(style#size)) :: ("align", opt(style#align)) :: ("place", opt(style#place)) :: ("speed", JsonCodec.encodeFloat(style#speed)) :: Nil)

    def optStringOf(key: String, obj: Map[String, Json]): Result[JsonError, Option[String]] = match Map.get(key, obj) {
        case None             => Ok(None)
        case Some(Json.JNull) => Ok(None)
        case Some(j)          => JsonCodec.expectString(j) |> Option.map(Some) |> Option.toOk(bad("'${key}' は字か null"))
    }

    def styleFromJson(json: Json): Result[JsonError, TextStyle] =
        forM (obj <- JsonCodec.requireObject("style", json);
              size <- stringOr("size", "", obj);
              align <- optStringOf("align", obj);
              place <- optStringOf("place", obj);
              speed <- JsonCodec.requireFloatOr("speed", 1.0, obj))
        yield { size = size, align = align, place = place, speed = speed }

    /// セーブの枠へ書く値。字送りは持たないので、出し終えた形かどうかは呼ぶ側が決める。
    pub def toJson(page: Page): Json =
        JsonCodec.encodeObject(("lines", JsonCodec.encodeList(lineToJson, page#lines))
            :: ("current", page#current |> Option.map(lineToJson) |> Option.getWithDefault(Json.JNull))
            :: ("next", Json.JString("${page#next}")) :: ("mode", Json.JString("${page#mode}")) :: ("style", styleToJson(page#style)) :: Nil)

    def nextOf(obj: Map[String, Json]): Result[JsonError, NextLine] = match Map.get("next", obj) {
        case None    => Ok(NextLine.Append)
        case Some(v) => match JsonCodec.expectString(v) {
            case Some("Append")  => Ok(NextLine.Append)
            case Some("NewPage") => Ok(NextLine.NewPage)
            case _               => Err(bad("'next' は Append か NewPage"))
        }
    }

    def modeOf(obj: Map[String, Json]): Result[JsonError, Mode] = match Map.get("mode", obj) {
        case None    => Ok(Mode.Adv)
        case Some(v) => match JsonCodec.expectString(v) {
            case Some("Adv") => Ok(Mode.Adv)
            case Some("Nvl") => Ok(Mode.Nvl)
            case Some("Off") => Ok(Mode.Off)
            case _           => Err(bad("'mode' は Adv・Nvl・Off のどれか"))
        }
    }

    /// toJson の形から。lines の無い・行が 1 つでも読めない・欄の形が違えば Err。mode・style が無い（古い形）なら ADV・既定の style。
    pub def fromJson(json: Json): Result[JsonError, Page] =
        forM (obj <- JsonCodec.requireObject("頁", json);
              lines <- JsonCodec.requireKey("lines", obj) |> Result.flatMap(listOf(lineFromJson, "lines"));
              current <- match Map.get("current", obj) {
                  case None             => Ok(None)
                  case Some(Json.JNull) => Ok(None)
                  case Some(j)          => lineFromJson(j) |> Result.map(Some)
              };
              next <- nextOf(obj);
              mode <- modeOf(obj);
              style <- match Map.get("style", obj) {
                  case None    => Ok(defaultStyle())
                  case Some(j) => styleFromJson(j)
              })
        yield { lines = lines, current = current, next = next, mode = mode, style = style, fade = settledFade(mode) }

    /// fromJson を読み、読めなければ fallback で 1 行知らせて続ける。
    pub def pageOr(fallback: Page, json: Json): Page = match fromJson(json) {
        case Ok(page) => page
        case Err(e)   => Log.fellBackThen("message-page", "頁のセーブ", "前の頁", DocJson.describe(e), fallback)
    }
}
