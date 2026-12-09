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
//   <<text>>: YarnCommands.spec に MessagePage.textParams("../kind.json") を並べ、apply で MessagePage.styleOfArgs(config, args, w#page) → withStyle
pub mod Plugin.MessagePage {

    use fge::{JsonCodec, Log, RichText, Yarn, YarnCommands}
    use fge::YarnCommands.{DocRef, Param}
    use Util.Json.{Json, JsonError}

    /// ADV = 今の行を窓に出す（古い行は入り切る範囲だけ残す）・NVL = 行を頁に積み、入り切らなくなったらめくる。
    pub enum Mode with Eq, ToString {
        case Adv
        case Nvl
    }

    /// 次の行を出す時に今の行を頁に積むか。Append = 積む・NewPage = 積まずに新しい頁から始める（turn の後）。
    pub enum NextLine with Eq, ToString {
        case Append
        case NewPage
    }

    /// 1 行。speaker = 表示名（地の文は空）・speakerId = 台本の話し手の id・text = 出す字（quotes なら台詞は「」込み）。
    /// source = 台本の行（選んだ選択肢のログ行などは None）・scale = 出した時の字の倍率（後で size を戻しても出ている行は変わらない）。
    pub type alias Line = { speaker = String, speakerId = String, text = String, rubies = List[RichText.Ruby], source = Option[Yarn.Source], scale = Float64 }

    /// <<text>> で決めた字の置き方。size = Config#textSizes の名前（空 = 倍率 1）・align / place は書いた時だけ・speed = 字送りの速さの倍率。
    pub type alias TextStyle = { size = String, align = Option[String], place = Option[String], speed = Float64 }

    /// lines = 頁に積んだ読み終えた行（古い順）・current = 今の行・next = 次の行を積むか・mode・style。
    pub type alias Page = { lines = List[Line], current = Option[Line], next = NextLine, mode = Mode, style = TextStyle }

    /// textSizes = 大きさの名前 → 倍率・quotes = 台詞（話し手のある行）を「」で包むか。
    pub type alias Config = { textSizes = Map[String, Float64], quotes = Bool }

    pub def defaultStyle(): TextStyle = { size = "", align = None, place = None, speed = 1.0 }

    pub def empty(): Page = { lines = Nil, current = None, next = NextLine.Append, mode = Mode.Adv, style = defaultStyle() }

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
              source = Some(line#source), scale = scale }
        else
            { speaker = name, speakerId = line#speaker, text = "「${line#text}」", rubies = rubies |> List.map(r -> { start = r#start + 1 | r }),
              source = Some(line#source), scale = scale }

    /// 地の文の 1 行（話し手なし・ルビなし・倍率 1）。
    pub def plainLine(text: String, source: Option[Yarn.Source]): Line =
        { speaker = "", speakerId = "", text = text, rubies = Nil, source = source, scale = 1.0 }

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

    /// ADV / NVL を替える。替わる時は頁をめくる・同じなら何もしない。
    pub def withMode(mode: Mode, page: Page): Page =
        if (mode == page#mode) page else { mode = mode | clear(page) }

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
            :: ("rubies", JsonCodec.encodeList(ruby, line#rubies)) :: ("source", sourceToJson(line#source)) :: ("scale", JsonCodec.encodeFloat(line#scale)) :: Nil)

    def lineFromJson(json: Json): Option[Line] =
        let rubyOf = j -> JsonCodec.expectObject(j) |> Option.map(obj ->
            { start = JsonCodec.intOr("start", 0, obj), length = JsonCodec.intOr("length", 0, obj), text = JsonCodec.stringOr("text", "", obj) });
        JsonCodec.expectObject(json) |> Option.flatMap(obj -> forM (
            text   <- Map.get("text", obj) |> Option.flatMap(JsonCodec.expectString);
            rubies <- Map.get("rubies", obj) |> Option.getWithDefault(Json.JArray(Vector.empty())) |> JsonCodec.decodeList(rubyOf)
        ) yield { speaker = JsonCodec.stringOr("speaker", "", obj), speakerId = JsonCodec.stringOr("speakerId", "", obj), text = text, rubies = rubies,
                  source = Map.get("source", obj) |> Option.flatMap(sourceFromJson), scale = JsonCodec.floatOr("scale", 1.0, obj) })

    def styleToJson(style: TextStyle): Json =
        let opt = (o: Option[String]) -> o |> Option.map(Json.JString) |> Option.getWithDefault(Json.JNull);
        JsonCodec.encodeObject(("size", Json.JString(style#size)) :: ("align", opt(style#align)) :: ("place", opt(style#place)) :: ("speed", JsonCodec.encodeFloat(style#speed)) :: Nil)

    def styleFromJson(json: Json): TextStyle = match JsonCodec.expectObject(json) {
        case None      => defaultStyle()
        case Some(obj) =>
            { size = JsonCodec.stringOr("size", "", obj),
              align = Map.get("align", obj) |> Option.flatMap(JsonCodec.expectString),
              place = Map.get("place", obj) |> Option.flatMap(JsonCodec.expectString),
              speed = JsonCodec.floatOr("speed", 1.0, obj) }
    }

    /// セーブの枠へ書く値。字送りは持たないので、出し終えた形かどうかは呼ぶ側が決める。
    pub def toJson(page: Page): Json =
        JsonCodec.encodeObject(("lines", JsonCodec.encodeList(lineToJson, page#lines))
            :: ("current", page#current |> Option.map(lineToJson) |> Option.getWithDefault(Json.JNull))
            :: ("next", Json.JString("${page#next}")) :: ("mode", Json.JString("${page#mode}")) :: ("style", styleToJson(page#style)) :: Nil)

    /// toJson の形から。行が 1 つでも読めなければ None。mode・style が無い（古い形）なら ADV・既定の style。
    pub def fromJson(json: Json): Option[Page] =
        JsonCodec.expectObject(json) |> Option.flatMap(obj -> forM (
            lines   <- Map.get("lines", obj) |> Option.flatMap(JsonCodec.decodeList(lineFromJson));
            current <- match Map.get("current", obj) {
                case None             => Some(None)
                case Some(Json.JNull) => Some(None)
                case Some(j)          => lineFromJson(j) |> Option.map(Some)
            }
        ) yield
            { lines = lines, current = current,
              next = if (JsonCodec.stringOr("next", "", obj) == "${NextLine.NewPage}") NextLine.NewPage else NextLine.Append,
              mode = if (JsonCodec.stringOr("mode", "", obj) == "${Mode.Nvl}") Mode.Nvl else Mode.Adv,
              style = Map.get("style", obj) |> Option.map(styleFromJson) |> Option.getWithDefault(defaultStyle()) })
}
