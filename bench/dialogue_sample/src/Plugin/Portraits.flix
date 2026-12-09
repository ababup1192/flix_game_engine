// Plugin.Portraits — 立ち絵（と小物）の層: 出す・替える・消す・同じ名前を 2 つ・位置の入れ替え・遅れて消す・話し手を前へ・聞き手を暗く、
// Doc の標準の欄の読み、セーブの Json、<<show>>・<<hide>> の引数の表。
// 描く物も画風も持たない（view が描く元の一覧を返す。シェーダー・息の揺れ・動き（from= x= …）・背景に付く絵はゲーム）。conversation には頼らない（requires なし）。
//
// 例（Plugin.Conversation の hooks から呼ぶ。World の欄 portraits = Portraits.empty()）:
//   command: Portraits.showCueOfArgs(config, args) → Portraits.apply(w#now, cue, w#portraits)（引数 args は YarnCommands.parse した物）
//   line:    Portraits.withSpeaker(w#now, config, speaker, w#portraits)（地の文の speaker は None）
//   描く:    Portraits.view(w#now, config, w#portraits) の行（重ね順の小さい順）を、rectOf で置いてシェーダーで貼る。focus（1 = 絵のまま・小さいほど暗い）と tint をシェーダーへ渡す
//   表:      Portraits.showSpec("../novel.cast.json", ゲームの引数)・Portraits.hideSpec(同)
pub mod Plugin.Portraits {

    use fge::{Clock, Color, Curve, DocJson, JsonCodec, Log, Rect2, Sort}
    use fge::YarnCommands
    use fge::YarnCommands.{DocRef, Param}
    use fge::YarnCommands.Param.Or
    use Util.Json.Json
    use Util.Json.JsonError

    /// 列: Character = 人物、Prop = 小物（既定の重ね順は人物より手前）。
    pub enum Kind with Eq, Order, ToString {
        case Character
        case Prop
    }

    /// 出ている 1 人（か小物 1 つ）の形: 名前・表情・位置の名前。
    pub type alias Figure = { name = String, face = String, slot = String }

    /// 位置 1 つ。x / bottom / height は画面に対する割合（絵の中心の横・足元の縦・絵の高さ）。exclusive = その位置に出せるのは 1 つ。
    pub type alias Slot = { x = Float64, bottom = Float64, height = Float64, exclusive = Bool }

    /// 人物か小物 1 つ。aspect = 絵の横 ÷ 縦、scale = 位置の高さに掛ける倍率、face / slot = 既定の表情と位置、faces = 表情の一覧、layer = 重ね順（大きいほど手前）。
    pub type alias Entry = { label = String, aspect = Float64, scale = Float64, face = String, slot = String, faces = List[String], layer = Int32 }

    /// 地の文の行での話し手の強調。Brighten = 全員を明るく戻す、Keep = 前の話し手のまま。
    pub enum Narration with Eq, ToString {
        case Brighten
        case Keep
    }

    /// dim = 話していない人物を暗くする量（0 = 暗くしない）、seconds = 明るさを替える秒、voices = 立ち絵を持たないが話す間は人物を暗くする話し手、
    /// listenerTint = 暗くする代わりに dim の量だけ寄せる色（黒い影絵のように暗くしても差が見えない絵のため）。
    pub type alias Highlight = { dim = Float64, seconds = Float64, voices = Set[String], narration = Narration, listenerTint = Option[Color] }

    /// Doc の標準の欄。ファイルの名前と置き場はゲームが決める（configOf に Json を渡す）。
    pub type alias Config = { characters = Map[String, Entry], props = Map[String, Entry], slots = Map[String, Slot],
                              fadeSeconds = Float64, fadeEase = Curve.Ease, slideDistance = Float64, highlight = Highlight }

    /// 出入りの向き（<<show … from=>>・<<hide … to=>>）。
    pub enum Edge with Eq, ToString {
        case Left
        case Right
        case Top
        case Bottom
    }

    /// 置き場所からのずれと倍率（x / y は画面の幅・高さに対する割合・scale = 1 がそのまま）。
    pub type alias Pose = { x = Float64, y = Float64, scale = Float64 }

    pub def defaultPose(): Pose = { x = 0.0, y = 0.0, scale = 1.0 }

    /// 下に敷いた形と、その濃さ（敷いた時に見えていた濃さのまま変えない）。
    type alias Under = { figure = Figure, alpha = Float64 }

    type alias Shown[c] = { kind = Kind, now = Figure, before = Option[Under], startedAt = Clock.Time[c], seconds = Float64, ease = Curve.Ease,
                            poseFrom = Pose, poseTo = Pose, poseSince = Clock.Time[c], poseSeconds = Float64, poseEase = Curve.Ease }

    /// startedAt が先の時刻なら、その時刻まではその濃さのまま残る（delay 付きの hide）。
    type alias Leaving[c] = { kind = Kind, figure = Figure, alpha = Float64, startedAt = Clock.Time[c], seconds = Float64, ease = Curve.Ease,
                              poseFrom = Pose, poseTo = Pose }

    /// shown = 出ている物（出した順）、leaving = 消えていく物、speaker = 今の話し手、previous = その前の話し手、speakerSince = 話し手が替わった時刻。
    pub type alias State[c] = { shown = List[Shown[c]], leaving = List[Leaving[c]], speaker = Option[String], previous = Option[String], speakerSince = Clock.Time[c] }

    /// 省いた語。face / slot が真なら、その物がもう出ていれば今の表情 / 位置のまま。
    type alias Keep = { face = Bool, slot = Bool }

    /// 出す時の意味。exclusive = 位置が 1 つしか立てない位置か・enterFrom = 端から滑って出る向き・slideDistance = 滑る距離（画面割合）・pose = 置き場所からのずれと倍率。
    pub type alias ShowCue = { kind = Kind, figure = Figure, keep = Keep, seconds = Float64, exclusive = Bool, ease = Curve.Ease, enterFrom = Option[Edge], slideDistance = Float64, pose = Pose }

    /// 消す時の意味。name が None なら全部、slot が Some ならその位置の物だけ。delay 秒の後から seconds 秒で消す。exitTo = 端へ滑って消える向き・slideDistance = 滑る距離。
    pub type alias HideCue = { name = Option[String], slot = Option[String], seconds = Float64, delay = Float64, ease = Curve.Ease, exitTo = Option[Edge], slideDistance = Float64 }

    /// 出ている物を動かす意味（<<move>>）。省いた x / y / scale は今の値のまま。
    pub type alias MoveCue = { name = String, slot = Option[String], x = Option[Float64], y = Option[Float64], scale = Option[Float64], seconds = Float64, ease = Curve.Ease }

    pub enum Cue {
        case Show(ShowCue)
        case Hide(HideCue)
        case Move(MoveCue)
    }

    /// 描く元の 1 つ（重ね順の小さい順に並ぶ）。focus = 1 で絵のまま・1 - dim で聞き手。tint は人物にだけ付く。pose = 置き場所からのずれと倍率。
    /// 表情を替えている間は、下に敷いた前の形も 1 つ（leaving = 偽・同じ order）。
    pub type alias Placed = { kind = Kind, figure = Figure, alpha = Float64, focus = Float64, tint = Option[Color], pose = Pose, order = (Int32, Int32), leaving = Bool }

    pub def empty(): State[c] = { shown = Nil, leaving = Nil, speaker = None, previous = None, speakerSince = Clock.never() }

    pub def defaultConfig(): Config =
        { characters = Map.empty(), props = Map.empty(), fadeSeconds = 0.4, fadeEase = Curve.Ease.InOutSine, slideDistance = 0.35,
          highlight = { dim = 0.35, seconds = 0.25, voices = Set.empty(), narration = Narration.Brighten, listenerTint = None },
          slots = Map#{ "left" => { x = 0.25, bottom = 1.0, height = 0.9, exclusive = true }, "center" => { x = 0.5, bottom = 1.0, height = 0.9, exclusive = true },
                        "right" => { x = 0.75, bottom = 1.0, height = 0.9, exclusive = true }, "item" => { x = 0.5, bottom = 0.62, height = 0.36, exclusive = true } } }

    // ── Doc の標準の欄 ──

    def bad(message: String): JsonError = DocJson.jsonError(DocJson.PathTag.Root, Set#{message})

    /// 標準の欄（cast・props・slots・fadeSeconds・fadeEase・highlight）を読む。欠けた欄は既定・形の違う欄は Err（ゲームだけの欄は読まない）。
    /// 既定の表情・位置が Doc に無い名前なら faces・slots の先頭へ直す（直した物は namesFixedBy が言う）。
    pub def configOf(json: Json): Result[JsonError, Config] = rawConfigOf(json) |> Result.map(withKnownNames)

    def rawConfigOf(json: Json): Result[JsonError, Config] =
        let d = defaultConfig();
        forM (obj <- JsonCodec.requireObject("portraits の設定", json);
              fadeSeconds <- JsonCodec.requireFloatOr("fadeSeconds", d#fadeSeconds, obj);
              fadeEase <- easeOf("fadeEase", d#fadeEase, obj);
              slideDistance <- JsonCodec.requireFloatOr("slideDistance", d#slideDistance, obj);
              slots <- catalogOf("slots", slotOf, d#slots, obj);
              characters <- catalogOf("cast", entryFromJson(Kind.Character, "center"), d#characters, obj);
              props <- catalogOf("props", entryFromJson(Kind.Prop, "item"), d#props, obj);
              highlight <- highlightOf(d#highlight, obj))
        yield { characters = characters, props = props, slots = slots, fadeSeconds = fadeSeconds, fadeEase = fadeEase, slideDistance = Float64.max(0.0, slideDistance), highlight = highlight }

    /// configOf が黙って直す既定の表情・位置の 1 行ずつ（直す物が無ければ空）。形が違って読めない Doc も空。
    pub def namesFixedBy(json: Json): List[String] = rawConfigOf(json) |> Result.map(unknownNamesOf) |> Result.getWithDefault(Nil)

    /// configOf を読み、読めなければ fallback で 1 行知らせて続ける。直した既定の名前があればそれも 1 行言う。
    pub def configOr(fallback: Config, json: Json): Config = match rawConfigOf(json) {
        case Ok(raw)  =>
            let config = withKnownNames(raw);
            match unknownNamesOf(raw) {
                case Nil   => config
                case notes => Log.fellBackThen("portraits", "立ち絵の Doc", "faces・slots の先頭", String.intercalate(" / ", notes), config)
            }
        case Err(e)   => Log.fellBackThen("portraits", "立ち絵の Doc", "既定の設定", DocJson.describe(e), fallback)
    }

    def catalogOf(key: String, decode: Json -> Result[JsonError, t], fallback: Map[String, t], obj: Map[String, Json]): Result[JsonError, Map[String, t]] =
        match Map.get(key, obj) {
            case None                     => Ok(fallback)
            case Some(Json.JObject(rows)) =>
                Map.foldLeftWithKey((acc, name, row) ->
                    acc |> Result.flatMap(found -> decode(row) |> Result.mapErr(e -> bad("${key}.${name}: ${DocJson.describe(e)}")) |> Result.map(v -> Map.insert(name, v, found))),
                    Ok(Map.empty()), rows)
            case Some(_)                  => Err(bad("'${key}' は名前を鍵にした object で書く"))
        }

    def slotOf(json: Json): Result[JsonError, Slot] =
        forM (o <- JsonCodec.requireObject("位置", json);
              x <- JsonCodec.requireFloatOr("x", 0.5, o);
              bottom <- JsonCodec.requireFloatOr("bottom", 1.0, o);
              height <- JsonCodec.requireFloatOr("height", 0.9, o);
              exclusive <- boolOr("exclusive", true, o))
        yield { x = x, bottom = bottom, height = height, exclusive = exclusive }

    def entryFromJson(kind: Kind, slot: String, json: Json): Result[JsonError, Entry] =
        forM (o <- JsonCodec.requireObject("人物か小物", json);
              faces <- stringsOr("faces", Nil, o);
              face <- stringOr("face", List.head(faces) |> Option.getWithDefault(""), o);
              label <- stringOr("label", "", o);
              aspect <- JsonCodec.requireFloatOr("aspect", 0.5, o);
              scale <- JsonCodec.requireFloatOr("scale", 1.0, o);
              slotName <- stringOr("slot", slot, o);
              layer <- intOr("layer", defaultLayerOf(kind), o))
        yield { label = label, aspect = aspect, scale = scale, face = face, slot = slotName, faces = faces, layer = layer }

    /// 重ね順の既定（人物 500・小物 600）。
    def defaultLayerOf(kind: Kind): Int32 = match kind {
        case Kind.Character => 500
        case Kind.Prop      => 600
    }

    def highlightOf(fallback: Highlight, obj: Map[String, Json]): Result[JsonError, Highlight] =
        match Map.get("highlight", obj) {
            case None       => Ok(fallback)
            case Some(json) =>
                forM (h <- JsonCodec.requireObject("highlight", json);
                      dim <- JsonCodec.requireFloatOr("dim", fallback#dim, h);
                      seconds <- JsonCodec.requireFloatOr("seconds", fallback#seconds, h);
                      voices <- stringsOr("voices", Set.toList(fallback#voices), h);
                      narration <- narrationOf(fallback#narration, h);
                      tint <- tintOf(fallback#listenerTint, h))
                yield { dim = dim, seconds = seconds, voices = List.toSet(voices), narration = narration, listenerTint = tint }
        }

    def narrationOf(fallback: Narration, obj: Map[String, Json]): Result[JsonError, Narration] =
        match Map.get("narration", obj) {
            case None    => Ok(fallback)
            case Some(v) => match JsonCodec.expectString(v) {
                case Some("brighten") => Ok(Narration.Brighten)
                case Some("keep")     => Ok(Narration.Keep)
                case _                => Err(bad("'narration' は brighten か keep"))
            }
        }

    def tintOf(fallback: Option[Color], obj: Map[String, Json]): Result[JsonError, Option[Color]] =
        match Map.get("listenerTint", obj) {
            case None    => Ok(fallback)
            case Some(v) => JsonCodec.expectString(v) |> Option.flatMap(Color.hex) |> Option.map(Some) |> Option.toOk(bad("'listenerTint' は #rrggbb"))
        }

    def easeOf(key: String, fallback: Curve.Ease, obj: Map[String, Json]): Result[JsonError, Curve.Ease] =
        match Map.get(key, obj) {
            case None    => Ok(fallback)
            case Some(v) => JsonCodec.expectString(v) |> Option.flatMap(easeNamed) |> Option.toOk(bad("'${key}' は Curve の曲線の名前"))
        }

    def easeNamed(name: String): Option[Curve.Ease] = Curve.easeTable() |> List.find(row -> fst(row) == name) |> Option.map(snd)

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

    def stringsOr(key: String, fallback: List[String], obj: Map[String, Json]): Result[JsonError, List[String]] =
        match Map.get(key, obj) {
            case None    => Ok(fallback)
            case Some(v) => JsonCodec.decodeList(JsonCodec.expectString, v) |> Option.toOk(bad("'${key}' は字の並び"))
        }

    def firstSlotOf(config: Config): String = Map.keysOf(config#slots) |> Set.toList |> List.head |> Option.getWithDefault("")

    def isKnownFace(e: Entry): Bool = List.isEmpty(e#faces) or List.memberOf(e#face, e#faces)

    // WhyNot: 書き損じの名前のまま残さない — 既定の表情から導いた絵は未登録で、出した人が見えなくなる。
    def withKnownNames(config: Config): Config =
        let known = (e: Entry) ->
            { face = if (isKnownFace(e)) e#face else List.head(e#faces) |> Option.getWithDefault(e#face),
              slot = if (Map.memberOf(e#slot, config#slots)) e#slot else firstSlotOf(config) | e };
        { characters = Map.map(known, config#characters), props = Map.map(known, config#props) | config }

    def unknownNamesOf(config: Config): List[String] =
        let notesOf = (key: String, rows: Map[String, Entry]) -> Map.toList(rows) |> List.flatMap(pair -> {
            let (name, e) = pair;
            let face = if (isKnownFace(e)) Nil else "${key}.${name}.face '${e#face}' は faces に無い" :: Nil;
            let slot = if (Map.memberOf(e#slot, config#slots)) Nil else "${key}.${name}.slot '${e#slot}' は slots に無い" :: Nil;
            List.append(face, slot)
        });
        List.append(notesOf("cast", config#characters), notesOf("props", config#props))

    // ── 名前から Doc の項目を引く ──

    def kindOf(config: Config, name: String): Option[Kind] =
        if (Map.memberOf(name, config#characters)) Some(Kind.Character)
        else if (Map.memberOf(name, config#props)) Some(Kind.Prop)
        else None

    /// 名前の項目（kind の列から）。rectOf に渡す Entry を引く。
    pub def entryOf(config: Config, kind: Kind, name: String): Option[Entry] = match kind {
        case Kind.Character => Map.get(name, config#characters)
        case Kind.Prop      => Map.get(name, config#props)
    }

    def secondsOr(config: Config, seconds: Option[Float64]): Float64 = Float64.max(0.0, Option.getWithDefault(config#fadeSeconds, seconds))

    // ── コードから Cue を作る ──

    /// 出す・表情や位置を替える。face / slot / seconds を省くと、出ている形のまま（出ていなければ Doc の face・slot）・Doc の fadeSeconds。
    /// 名前・表情・位置が Doc に無ければ Err（無い名前で舞台を消さない）。
    pub def showCue(config: Config, name: String, face: Option[String], slot: Option[String], seconds: Option[Float64]): Result[String, Cue] =
        match kindOf(config, name) |> Option.flatMap(kind -> entryOf(config, kind, name) |> Option.map(entry -> (kind, entry))) {
            case None                => Err("知らない人物か小物 '${name}'")
            case Some((kind, entry)) =>
                if (face |> Option.exists(f -> not List.memberOf(f, entry#faces))) Err("'${name}' に無い表情 '${Option.getWithDefault("", face)}'")
                else if (slot |> Option.exists(s -> not Map.memberOf(s, config#slots))) Err("知らない位置 '${Option.getWithDefault("", slot)}'")
                else {
                    let figure = { name = name, face = Option.getWithDefault(entry#face, face), slot = Option.getWithDefault(entry#slot, slot) };
                    Ok(Cue.Show({ kind = kind, figure = figure, keep = { face = Option.isEmpty(face), slot = Option.isEmpty(slot) },
                                  seconds = secondsOr(config, seconds), exclusive = Map.get(figure#slot, config#slots) |> Option.exists(s -> s#exclusive),
                                  ease = config#fadeEase, enterFrom = None, slideDistance = config#slideDistance, pose = defaultPose() }))
                }
        }

    /// 消す。name = None で全部・slot だけでその位置に出ている物・両方でその位置のその名前の 1 人・name だけで同じ名前を全員。delay 秒の後から消す。
    /// 知らない名前・位置は Err。
    pub def hideCues(config: Config, name: Option[String], slot: Option[String], seconds: Option[Float64], delay: Float64): Result[String, List[Cue]] =
        if (name |> Option.exists(n -> Option.isEmpty(kindOf(config, n)))) Err("知らない人物か小物 '${Option.getWithDefault("", name)}'")
        else if (slot |> Option.exists(s -> not Map.memberOf(s, config#slots))) Err("知らない位置 '${Option.getWithDefault("", slot)}'")
        else Ok(Cue.Hide({ name = name, slot = slot, seconds = secondsOr(config, seconds), delay = delay, ease = config#fadeEase, exitTo = None, slideDistance = config#slideDistance }) :: Nil)

    /// 出ている物を動かす（<<move>>）。知らない名前・位置は Err。
    pub def moveCue(config: Config, name: String, slot: Option[String], x: Option[Float64], y: Option[Float64], scale: Option[Float64], seconds: Option[Float64]): Result[String, Cue] =
        if (Option.isEmpty(kindOf(config, name))) Err("知らない人物か小物 '${name}'")
        else if (slot |> Option.exists(s -> not Map.memberOf(s, config#slots))) Err("知らない位置 '${Option.getWithDefault("", slot)}'")
        else Ok(Cue.Move({ name = name, slot = slot, x = x, y = y, scale = scale, seconds = secondsOr(config, seconds), ease = config#fadeEase }))

    /// 出し入れ・動きの曲線を替えた意味（Doc の fadeEase の代わりに、命令の ease= を使う）。
    pub def withEase(ease: Curve.Ease, cue: Cue): Cue = match cue {
        case Cue.Show(c) => Cue.Show({ ease = ease | c })
        case Cue.Hide(c) => Cue.Hide({ ease = ease | c })
        case Cue.Move(c) => Cue.Move({ ease = ease | c })
    }

    // ── <<show>>・<<hide>>・<<move>> の引数の表 ──

    def edgeTable(): List[(String, Edge)] =
        ("left", Edge.Left) :: ("right", Edge.Right) :: ("top", Edge.Top) :: ("bottom", Edge.Bottom) :: Nil

    def edgeNamed(name: String): Option[Edge] = edgeTable() |> List.find(row -> fst(row) == name) |> Option.map(snd)

    def edgeOffset(distance: Float64, edge: Edge): (Float64, Float64) = match edge {
        case Edge.Left   => (0.0 - distance, 0.0)
        case Edge.Right  => (distance, 0.0)
        case Edge.Top    => (0.0, 0.0 - distance)
        case Edge.Bottom => (0.0, distance)
    }

    def fromParam(): Param.Opt[String] = Param.choice("from", edgeTable() |> List.map(fst))

    def toParam(): Param.Opt[String] = Param.choice("to", edgeTable() |> List.map(fst))

    def xParam(): Param.Opt[Float64] = Param.num("x", -2.0, 2.0)

    def yParam(): Param.Opt[Float64] = Param.num("y", -2.0, 2.0)

    def scaleParam(): Param.Opt[Float64] = Param.num("scale", 0.1, 4.0)

    def castRefs(docPath: String): List[DocRef] = DocRef.Keys(docPath, "cast") :: DocRef.Keys(docPath, "props") :: Nil

    def faceRefs(docPath: String): List[DocRef] = DocRef.Path(docPath, "cast.*.faces[]") :: DocRef.Path(docPath, "props.*.faces[]") :: Nil

    def slotRefs(docPath: String): List[DocRef] = DocRef.Keys(docPath, "slots") :: Nil

    def timeParam(): Param.Opt[Float64] = Param.num("time", 0.0, 10.0)

    // WhyNot: Param.ease を使わない — 既定を表に持つので書いたかが分からず、Doc の fadeEase へ落とせない。
    def easeParam(): Param.Opt[String] = Param.choice("ease", Curve.easeTable() |> List.map(fst))

    def easeOfArgs(args: YarnCommands.Args): Option[Curve.Ease] = Param.getOpt(easeParam(), args) |> Option.flatMap(easeNamed)

    def withEaseOfArgs(args: YarnCommands.Args, cue: Cue): Cue = match easeOfArgs(args) {
        case Some(e) => withEase(e, cue)
        case None    => cue
    }

    // WhyNot: 読む側は Doc の場所を渡さない — 値の読みは引数の名前だけで決まり、場所は表を vocab.json へ出す時にだけ使う。
    def showWho(docPath: String): Param.Req[String] = Param.name("name", castRefs(docPath)) |> Param.at(1) |> Param.required

    def showFace(docPath: String): Param.Opt[String] = Param.name("face", faceRefs(docPath)) |> Param.scopedBy("name") |> Param.at(2)

    def showSlot(docPath: String): Param.Opt[String] = Param.name("at", slotRefs(docPath))

    /// <<show 名前 [表情] [at=位置] [time=秒] [ease=曲線] [from=向き] [x=横] [y=縦] [scale=倍率]>> の引数の表。docPath = vocab.json から見た Doc の場所（"../novel.cast.json" など）。
    pub def showParams(docPath: String): List[Param.Erased] =
        Param.erase(showWho(docPath)) :: Param.erase(showFace(docPath)) :: Param.erase(showSlot(docPath)) ::
        Param.erase(timeParam()) :: Param.erase(easeParam()) :: Param.erase(fromParam()) ::
        Param.erase(xParam()) :: Param.erase(yParam()) :: Param.erase(scaleParam()) :: Nil

    /// <<show>> の表（extra = ゲームだけの引数）。
    pub def showSpec(docPath: String, extra: List[Param.Erased]): YarnCommands.Spec =
        YarnCommands.spec("show", "立ち絵か小物を出す（名前・表情・at = 位置・time = 秒・ease = 曲線・from = 滑って出る向き・x/y/scale = ずれと倍率）", List.append(showParams(docPath), extra))

    /// 読んだ引数から出す Cue。知らない名前・表情・位置は Err（直し方の 1 行）。
    pub def showCueOfArgs(config: Config, args: YarnCommands.Args): Result[String, Cue] =
        showCue(config, Param.get(showWho(""), args), Param.getOpt(showFace(""), args), Param.getOpt(showSlot(""), args), Param.getOpt(timeParam(), args))
            |> Result.map(cue -> {
                let enterFrom = Param.getOpt(fromParam(), args) |> Option.flatMap(edgeNamed);
                let pose = { x = Param.getOpt(xParam(), args) |> Option.getWithDefault(0.0),
                             y = Param.getOpt(yParam(), args) |> Option.getWithDefault(0.0),
                             scale = Param.getOpt(scaleParam(), args) |> Option.getWithDefault(1.0) };
                let withMotion = match cue {
                    case Cue.Show(c) => Cue.Show({ enterFrom = enterFrom, pose = pose | c })
                    case other       => other
                };
                withEaseOfArgs(args, withMotion)
            })

    def hideWho(docPath: String): Param.Opt[Or[String]] =
        Param.name("name", castRefs(docPath)) |> Param.orWords("all" :: Nil) |> Param.at(1) |> Param.oneOf("target")

    def hideSlot(docPath: String): Param.Opt[String] = Param.name("at", slotRefs(docPath)) |> Param.oneOf("target")

    /// <<hide 名前|all [at=位置] [time=秒] [ease=曲線] [to=向き]>> の引数の表（at= だけでもよい）。
    pub def hideParams(docPath: String): List[Param.Erased] =
        Param.erase(hideWho(docPath)) :: Param.erase(hideSlot(docPath)) :: Param.erase(timeParam()) ::
        Param.erase(easeParam()) :: Param.erase(toParam()) :: Nil

    /// <<hide>> の表（extra = ゲームだけの引数）。
    pub def hideSpec(docPath: String, extra: List[Param.Erased]): YarnCommands.Spec =
        YarnCommands.spec("hide", "立ち絵か小物を消す（名前か all・at = 位置・time = 秒・ease = 曲線・to = 滑って消える向き）", List.append(hideParams(docPath), extra))

    /// 読んだ引数から消す Cue（all = 全部・名前 = 同じ名前を全員・名前と at= = その位置の 1 人・at= だけ = その位置の物）。delay は <<move to=>> のように後から消す時の秒。
    pub def hideCuesOfArgs(config: Config, args: YarnCommands.Args, delay: Float64): Result[String, List[Cue]] =
        let seconds = Param.getOpt(timeParam(), args);
        let slot = Param.getOpt(hideSlot(""), args);
        let exitTo = Param.getOpt(toParam(), args) |> Option.flatMap(edgeNamed);
        let cues = match Param.getOpt(hideWho(""), args) {
            case Some(Or.Value(name)) => hideCues(config, Some(name), slot, seconds, delay)
            case Some(Or.Word(_))     => if (Option.isEmpty(slot)) hideCues(config, None, None, seconds, delay) else Err("all と at= は一緒に書けない（その位置だけ消すなら at= だけ）")
            case None                 => if (Option.isEmpty(slot)) Ok(Nil) else hideCues(config, None, slot, seconds, delay)
        };
        let attachTo = cue -> match cue {
            case Cue.Hide(h) => Cue.Hide({ exitTo = exitTo | h })
            case other       => other
        };
        cues |> Result.map(List.map(cue -> withEaseOfArgs(args, attachTo(cue))))

    /// <<move 名前 [at=位置] [x=横] [y=縦] [scale=倍率] [time=秒] [ease=曲線]>> の引数の表。
    pub def moveParams(docPath: String): List[Param.Erased] =
        Param.erase(showWho(docPath)) :: Param.erase(showSlot(docPath)) :: Param.erase(xParam()) ::
        Param.erase(yParam()) :: Param.erase(scaleParam()) :: Param.erase(timeParam()) :: Param.erase(easeParam()) :: Nil

    /// <<move>> の表（extra = ゲームだけの引数）。
    pub def moveSpec(docPath: String, extra: List[Param.Erased]): YarnCommands.Spec =
        YarnCommands.spec("move", "出ている立ち絵か小物を動かす（名前・at = 位置・x/y/scale = ずれと倍率・time = 秒・ease = 曲線）", List.append(moveParams(docPath), extra))

    /// 読んだ引数から動かす Cue。
    pub def moveCueOfArgs(config: Config, args: YarnCommands.Args): Result[String, Cue] =
        moveCue(config, Param.get(showWho(""), args), Param.getOpt(showSlot(""), args),
                Param.getOpt(xParam(), args), Param.getOpt(yParam(), args), Param.getOpt(scaleParam(), args), Param.getOpt(timeParam(), args))
            |> Result.map(cue -> withEaseOfArgs(args, cue))

    // ── 層に反映する ──

    /// 出ている名前の物のうち、cue が出す物（Hide は None）。位置を省いて複数出ていれば先頭の 1 人から表情と位置を引く（素材を先に待つ時に使う）。
    pub def targetOf(cue: Cue, st: State[c]): Option[(Kind, Figure)] = match cue {
        case Cue.Show(c) => Some((c#kind, targetFigure(c, st)))
        case Cue.Hide(_) => None
        case Cue.Move(_) => None
    }

    /// この show が、同じ名前の 1 人目を残したまま 2 人目を足すか（Hide / Move は偽）。2 人目には動き（from= など）を書かない判断に使う。
    pub def isTwinShow(cue: Cue, st: State[c]): Bool = match cue {
        case Cue.Show(c) => List.isEmpty(matching(c, st)) and isShown(c#figure#name, st)
        case Cue.Hide(_) => false
        case Cue.Move(_) => false
    }

    /// cues が消す物の名前（今出ている物のうち。同じ名前は 1 度だけ）。
    pub def hiddenNamesOf(cues: List[Cue], st: State[c]): List[String] =
        let hiding = cues |> List.filterMap(cue -> match cue {
            case Cue.Hide(h) => Some(h)
            case Cue.Show(_) => None
            case Cue.Move(_) => None
        });
        hiding |> List.flatMap(h -> st#shown |> List.filter(s -> hides(h, s)) |> List.map(s -> s#now#name)) |> List.toSet |> Set.toList

    def hides(h: HideCue, s: Shown[c]): Bool =
        h#name |> Option.forAll(n -> s#now#name == n) and h#slot |> Option.forAll(p -> s#now#slot == p)

    /// 名前の物が 1 人でも出ているか（消えていく途中の物は出ていない）。
    pub def isShown(name: String, st: State[c]): Bool = st#shown |> List.exists(s -> s#now#name == name)

    /// 同じ名前の今の 1 人: 位置を省いたなら誰でも・位置を書いたならその位置の 1 人。
    def matching(c: ShowCue, st: State[c]): List[Shown[c]] =
        st#shown |> List.filter(s -> s#now#name == c#figure#name and (c#keep#slot or s#now#slot == c#figure#slot))

    def currentOf(name: String, st: State[c]): Option[Figure] =
        st#shown |> List.find(s -> s#now#name == name) |> Option.map(s -> s#now)

    /// 省いた語を、出ている形（current）から埋めた形。
    def resolve(current: Option[Figure], figure: Figure, keep: Keep): Figure =
        let kept = (wanted, pick) -> if (wanted) current |> Option.map(pick) else None;
        { face = kept(keep#face, f -> f#face) |> Option.getWithDefault(figure#face),
          slot = kept(keep#slot, f -> f#slot) |> Option.getWithDefault(figure#slot) | figure }

    // WhyNot: 位置を書いて新しく足す時の表情は、ほかの位置に出ている同じ名前から引く — 表情を省いた 2 人目が既定の表情に戻ると、1 人目と違う顔になる。
    def targetFigure(c: ShowCue, st: State[c]): Figure =
        match List.head(matching(c, st)) {
            case Some(s) => resolve(Some(s#now), c#figure, c#keep)
            case None    => resolve(currentOf(c#figure#name, st), c#figure, { slot = false | c#keep })
        }

    /// cue を層に反映する（now = 今の時刻）。そのついでに、消え終わった物と重ね終わった前の形を落とす。
    pub def apply(now: Clock.Time[c], cue: Cue, st: State[c]): State[c] =
        let pruned = prune(now, st);
        match cue {
            case Cue.Show(c) => showFigure(now, c, pruned)
            case Cue.Hide(h) => hideWhere(now, h, pruned)
            case Cue.Move(m) => moveWhere(now, m, pruned)
        }

    /// 出す: 位置を省けば、出ている同じ名前を全員替える。位置を書けば、その位置の同じ名前の 1 人を替える。
    /// 該当が居なければ、ほかの位置の同じ名前は残したまま 1 人足す（1 つしか立てない位置なら、そこに出ている物は消す）。
    def showFigure(now: Clock.Time[c], c: ShowCue, st: State[c]): State[c] =
        if (List.isEmpty(matching(c, st))) {
            let target = targetFigure(c, st);
            let (out, kept) = List.partition(s -> c#exclusive and s#now#slot == target#slot, st#shown);
            { shown = List.append(kept, entering(c#kind, now, target, c#seconds, c#ease, c#enterFrom, c#slideDistance, c#pose) :: Nil),
              leaving = List.append(st#leaving, out |> List.flatMap(leave(now, c#seconds, 0.0, c#ease, None, c#slideDistance))) | st }
        } else {
            let isTarget = (s: Shown[c]) -> s#now#name == c#figure#name and (c#keep#slot or s#now#slot == c#figure#slot);
            { shown = st#shown |> List.map(s -> if (isTarget(s)) recast(now, resolve(Some(s#now), c#figure, c#keep), c#seconds, c#ease, s) else s) | st }
        }

    def hideWhere(now: Clock.Time[c], h: HideCue, st: State[c]): State[c] =
        let (out, kept) = List.partition(s -> hides(h, s), st#shown);
        { shown = kept, leaving = List.append(st#leaving, out |> List.flatMap(leave(now, h#seconds, h#delay, h#ease, h#exitTo, h#slideDistance))) | st }

    def moveWhere(now: Clock.Time[c], m: MoveCue, st: State[c]): State[c] =
        let isTarget = (s: Shown[c]) -> s#now#name == m#name and (m#slot |> Option.forAll(p -> s#now#slot == p));
        let moveOne = (s: Shown[c]) -> {
            let cur = poseAt(now, s);
            let dst = { x = Option.getWithDefault(cur#x, m#x), y = Option.getWithDefault(cur#y, m#y), scale = Option.getWithDefault(cur#scale, m#scale) };
            { poseFrom = cur, poseTo = dst, poseSince = now, poseSeconds = m#seconds, poseEase = m#ease | s }
        };
        { shown = st#shown |> List.map(s -> if (isTarget(s)) moveOne(s) else s) | st }

    def entering(kind: Kind, now: Clock.Time[c], figure: Figure, seconds: Float64, ease: Curve.Ease, enterFrom: Option[Edge], slideDistance: Float64, pose: Pose): Shown[c] =
        let startPose = match enterFrom {
            case Some(edge) =>
                let (dx, dy) = edgeOffset(slideDistance, edge);
                { x = pose#x + dx, y = pose#y + dy, scale = pose#scale }
            case None => pose
        };
        { kind = kind, now = figure, before = None, startedAt = now, seconds = seconds, ease = ease,
          poseFrom = startPose, poseTo = pose, poseSince = now, poseSeconds = if (Option.nonEmpty(enterFrom)) seconds else 0.0, poseEase = ease }

    def lerpPose(startPose: Pose, endPose: Pose, t: Float64): Pose =
        { x = startPose#x + (endPose#x - startPose#x) * t, y = startPose#y + (endPose#y - startPose#y) * t, scale = startPose#scale + (endPose#scale - startPose#scale) * t }

    def poseAt(now: Clock.Time[c], s: Shown[c]): Pose =
        lerpPose(s#poseFrom, s#poseTo, Curve.ease(s#poseEase, progressOf(now, s#poseSince, s#poseSeconds)))

    def leavingPoseAt(now: Clock.Time[c], l: Leaving[c]): Pose =
        lerpPose(l#poseFrom, l#poseTo, Curve.ease(l#ease, progressOf(now, l#startedAt, l#seconds)))

    /// 重ねの進み（0〜1。始まる前は 0・始まっていて秒が 0 なら 1）。
    def progressOf(now: Clock.Time[c], startedAt: Clock.Time[c], seconds: Float64): Float64 =
        let since = Clock.since(startedAt, now);
        if (since < 0.0) 0.0 else if (seconds <= 0.0) 1.0 else Float64.min(1.0, since / seconds)

    def nowAlphaOf(now: Clock.Time[c], s: Shown[c]): Float64 = Curve.ease(s#ease, progressOf(now, s#startedAt, s#seconds))

    def leavingAlphaOf(now: Clock.Time[c], l: Leaving[c]): Float64 = l#alpha * (1.0 - Curve.ease(l#ease, progressOf(now, l#startedAt, l#seconds)))

    /// いちばん濃く見えている形とその濃さ（表情を替えている途中なら、まだ下の形の方が濃いことがある）。
    def visibleOf(now: Clock.Time[c], s: Shown[c]): Under =
        let top = { figure = s#now, alpha = nowAlphaOf(now, s) };
        match s#before {
            case Some(under) if under#alpha > top#alpha => under
            case _                                      => top
        }

    /// 消えていく物にする。見えている濃さから 0 へ消す（出てくる途中で消しても一度濃くしない）。
    /// 表情を替えている途中なら、下に敷いた形もその濃さから消す。秒も delay も 0 ならその場で消すので残さない。
    def leave(now: Clock.Time[c], seconds: Float64, delay: Float64, ease: Curve.Ease, to: Option[Edge], slideDistance: Float64, s: Shown[c]): List[Leaving[c]] =
        let startsAt = Clock.after(Float64.max(0.0, delay), now);
        let cur = poseAt(now, s);
        let endPose = match to {
            case Some(edge) =>
                let (dx, dy) = edgeOffset(slideDistance, edge);
                { x = cur#x + dx, y = cur#y + dy, scale = cur#scale }
            case None => cur
        };
        let going = (under: Under) -> { kind = s#kind, figure = under#figure, alpha = under#alpha, startedAt = startsAt, seconds = seconds, ease = ease, poseFrom = cur, poseTo = endPose };
        let top = { figure = s#now, alpha = nowAlphaOf(now, s) };
        if (seconds <= 0.0 and delay <= 0.0) Nil
        else List.map(going, (s#before |> Option.toList) ::: (top :: Nil)) |> List.filter(l -> l#alpha > 0.0)

    /// 同じ位置で表情を替える: 見えている形を、見えている濃さのまま下に敷き、新しい形を上から重ねる
    /// （前の形を濃さ 1 で敷くと、出てくる途中に替えた時に急に濃くなる）。形が同じなら何もしない。
    def recast(now: Clock.Time[c], figure: Figure, seconds: Float64, ease: Curve.Ease, s: Shown[c]): Shown[c] =
        if (s#now#name == figure#name and s#now#face == figure#face and s#now#slot == figure#slot) s
        else { now = figure, before = Some(visibleOf(now, s)), startedAt = now, seconds = seconds, ease = ease | s }

    /// 消え終わった物と、重ね終わった前の形を落とす。
    def prune(now: Clock.Time[c], st: State[c]): State[c] =
        let settledBefore = (s: Shown[c]) -> if (progressOf(now, s#startedAt, s#seconds) >= 1.0) { before = None | s } else s;
        { shown = st#shown |> List.map(settledBefore),
          leaving = st#leaving |> List.filter(l -> progressOf(now, l#startedAt, l#seconds) < 1.0) | st }

    /// 重ねの途中を終わりの形にする（セーブから戻った時）。
    pub def settle(st: State[c]): State[c] =
        { shown = st#shown |> List.map(s -> { before = None, startedAt = Clock.never(), poseFrom = s#poseTo, poseSince = Clock.never(), poseSeconds = 0.0 | s }), leaving = Nil | st }

    // ── 話し手 ──

    /// 台詞の行で話し手を now から替える。同じ話し手なら何もしない。地の文（speaker = None）は、Doc の narration が keep なら前の話し手のまま。
    // WhyNot: 同じ話し手を書き直さない — 替わった時刻が新しくなり、明るさのつなぎが台詞ごとにやり直しになる。
    pub def withSpeaker(now: Clock.Time[c], config: Config, speaker: Option[String], st: State[c]): State[c] =
        if (Option.isEmpty(speaker) and config#highlight#narration == Narration.Keep) st
        else if (speaker == st#speaker) st
        else { speaker = speaker, previous = st#speaker, speakerSince = now | st }

    /// 名前の物の今の明るさ（1 = 絵のまま）。話し手が出ている（か voices にいる）間、ほかの人物を dim だけ暗くし、替わった時は seconds で前の明るさからつなぐ。小物は暗くしない。
    def brightnessOf(now: Clock.Time[c], config: Config, st: State[c], kind: Kind, name: String): Float64 =
        let h = config#highlight;
        let dimFor = (speaker: Option[String]) ->
            if (speaker |> Option.exists(s -> s != name and (isShown(s, st) or Set.memberOf(s, h#voices)))) h#dim else 0.0;
        if (kind != Kind.Character or h#dim <= 0.0) 1.0
        else {
            let since = Clock.since(st#speakerSince, now);
            let p = if (h#seconds <= 0.0) 1.0 else Float64.min(1.0, Float64.max(0.0, since / h#seconds));
            let before = dimFor(st#previous);
            let current = dimFor(st#speaker);
            1.0 - Float64.min(1.0, before + (current - before) * p)
        }

    // ── 描く元 ──

    /// 描く元の一覧（重ね順の小さい順。同じ重ね順なら消えていく物 → 出ている物 → 今の話し手、それぞれ出した順）。Doc に無い名前は返さない。
    /// 話し手を上に重ねるのは、隣の人物と重なった時に話している方の輪郭を隠さないため。
    pub def view(now: Clock.Time[c], config: Config, st: State[c]): List[Placed] =
        let tintOf = (kind: Kind) -> if (kind == Kind.Character) config#highlight#listenerTint else None;
        let going = st#leaving |> List.filter(l -> progressOf(now, l#startedAt, l#seconds) < 1.0) |> List.filterMap(l ->
            entryOf(config, l#kind, l#figure#name) |> Option.map(e ->
                ((e#layer, 0), { kind = l#kind, figure = l#figure, alpha = leavingAlphaOf(now, l), focus = brightnessOf(now, config, st, l#kind, l#figure#name),
                                 tint = tintOf(l#kind), pose = leavingPoseAt(now, l), order = (e#layer, 0), leaving = true } :: Nil)));
        let shown = st#shown |> List.filterMap(s ->
            entryOf(config, s#kind, s#now#name) |> Option.map(e -> {
                let order = (e#layer, if (st#speaker == Some(s#now#name)) 2 else 1);
                let focus = brightnessOf(now, config, st, s#kind, s#now#name);
                let pose = poseAt(now, s);
                let placed = (figure, alpha) -> { kind = s#kind, figure = figure, alpha = alpha, focus = focus, tint = tintOf(s#kind), pose = pose, order = order, leaving = false };
                let under = s#before |> Option.filter(_ -> progressOf(now, s#startedAt, s#seconds) < 1.0) |> Option.map(b -> placed(b#figure, b#alpha)) |> Option.toList;
                (order, List.append(under, placed(s#now, nowAlphaOf(now, s)) :: Nil))
            }));
        List.append(going, shown) |> Sort.sortStableBy(fst) |> List.flatMap(snd)

    /// 置き場の矩形: 足元を bottom、中心を x に合わせ、高さは画面の高さ × height × scale。画面からはみ出す分は縮める。
    pub def rectOf(screen: { w = Float64, h = Float64 }, slot: Slot, entry: Entry): Rect2.Rect2 =
        let h = Float64.max(0.0, slot#height * screen#h * entry#scale);
        let w = h * Float64.max(0.0, entry#aspect);
        let cx = Float64.max(0.0, Float64.min(screen#w, slot#x * screen#w));
        let foot = Float64.max(0.0, Float64.min(screen#h, slot#bottom * screen#h));
        let fits = (room, need) -> if (need <= 0.0) 1.0 else room / need;
        let k = Float64.min(1.0, Float64.min(fits(foot, h), Float64.min(fits(2.0 * cx, w), fits(2.0 * (screen#w - cx), w))));
        { position = { x = cx - w * k / 2.0, y = foot - h * k }, size = { x = w * k, y = h * k } }

    /// rectOf に Pose（<<show>> の from=/x/y/scale・<<move>>）を足した矩形（足元基準で拡大縮小し、画面割合でずらす）。
    pub def rectWithPose(screen: { w = Float64, h = Float64 }, slot: Slot, entry: Entry, pose: Pose): Rect2.Rect2 =
        let base = rectOf(screen, slot, entry);
        let s = Float64.max(0.0, pose#scale);
        let nw = base#size#x * s;
        let nh = base#size#y * s;
        let cx = base#position#x + base#size#x / 2.0 + pose#x * screen#w;
        let foot = base#position#y + base#size#y + pose#y * screen#h;
        { position = { x = cx - nw / 2.0, y = foot - nh }, size = { x = nw, y = nh } }

    // ── セーブの Json ──

    def isDefaultPose(p: Pose): Bool =
        Float64.abs(p#x) < 0.000001 and Float64.abs(p#y) < 0.000001 and Float64.abs(p#scale - 1.0) < 0.000001

    def poseToJson(p: Pose): Json =
        JsonCodec.encodeObject(("x", JsonCodec.encodeFloat(p#x)) :: ("y", JsonCodec.encodeFloat(p#y)) :: ("scale", JsonCodec.encodeFloat(p#scale)) :: Nil)

    def poseOf(json: Json): Result[JsonError, Pose] =
        forM (o <- JsonCodec.requireObject("立ち絵のずれ", json);
              x <- JsonCodec.requireFloatOr("x", 0.0, o);
              y <- JsonCodec.requireFloatOr("y", 0.0, o);
              scale <- JsonCodec.requireFloatOr("scale", 1.0, o))
        yield { x = x, y = y, scale = scale }

    def shownToJson(s: Shown[c]): Json =
        let f = s#now;
        let base = ("name", JsonCodec.encodeString(f#name)) :: ("face", JsonCodec.encodeString(f#face)) :: ("slot", JsonCodec.encodeString(f#slot)) :: Nil;
        let fields = if (isDefaultPose(s#poseTo)) base else List.append(base, ("pose", poseToJson(s#poseTo)) :: Nil);
        JsonCodec.encodeObject(fields)

    def figurePoseOf(json: Json): Result[JsonError, (Figure, Pose)] =
        forM (o <- JsonCodec.requireObject("立ち絵の形", json);
              name <- JsonCodec.requireString("name", o);
              face <- JsonCodec.requireString("face", o);
              slot <- JsonCodec.requireString("slot", o);
              pose <- match Map.get("pose", o) {
                  case None             => Ok(defaultPose())
                  case Some(Json.JNull) => Ok(defaultPose())
                  case Some(p)          => poseOf(p)
              })
        yield ({ name = name, face = face, slot = slot }, pose)

    /// セーブに残す形: { "characters": [形…], "props": [形…] }（出した順。重ねの途中は持たず、終わりの形とずれだけ）。
    pub def markToJson(st: State[c]): Json =
        let of = (kind: Kind) -> st#shown |> List.filter(s -> s#kind == kind) |> List.map(shownToJson);
        JsonCodec.encodeObject(("characters", Json.JArray(of(Kind.Character) |> List.toVector)) :: ("props", Json.JArray(of(Kind.Prop) |> List.toVector)) :: Nil)

    /// 残した形から、重ね終わった層を作る。小物が 1 つだけの旧形 "prop"（形か null）も読む。形の違う Json は Err（黙って空にしない）。
    pub def markFromJson(json: Json): Result[JsonError, State[c]] =
        forM (o <- JsonCodec.requireObject("立ち絵のセーブ", json);
              characters <- figurePosesOf("characters", o);
              props <- propsOf(o))
        yield {
            let shown = (kind, fp) -> {
                let (figure, pose) = fp;
                { kind = kind, now = figure, before = None, startedAt = Clock.never(), seconds = 0.0, ease = Curve.Ease.InOutSine,
                  poseFrom = pose, poseTo = pose, poseSince = Clock.never(), poseSeconds = 0.0, poseEase = Curve.Ease.InOutSine }
            };
            { shown = List.append(characters |> List.map(fp -> shown(Kind.Character, fp)), props |> List.map(fp -> shown(Kind.Prop, fp))) | empty() }
        }

    def figurePosesOf(key: String, o: Map[String, Json]): Result[JsonError, List[(Figure, Pose)]] = match Map.get(key, o) {
        case None                    => Ok(Nil)
        case Some(Json.JArray(rows)) => Vector.toList(rows) |> List.foldRight(row -> acc -> acc |> Result.flatMap(rest -> figurePoseOf(row) |> Result.map(fp -> fp :: rest)), Ok(Nil))
        case Some(_)                 => Err(bad("'${key}' は形の並び"))
    }

    def propsOf(o: Map[String, Json]): Result[JsonError, List[(Figure, Pose)]] = match Map.get("props", o) {
        case Some(_) => figurePosesOf("props", o)
        case None    => match Map.get("prop", o) {
            case None             => Ok(Nil)
            case Some(Json.JNull) => Ok(Nil)
            case Some(one)        => figurePoseOf(one) |> Result.map(fp -> fp :: Nil)
        }
    }

    /// markFromJson の、読めなければ 1 行言って fallback を返す口。
    pub def markOr(fallback: State[c], json: Json): State[c] = match markFromJson(json) {
        case Ok(st) => st
        case Err(e) => Log.fellBackThen("portraits", "立ち絵のセーブ", "前の状態", DocJson.describe(e), fallback)
    }
}
