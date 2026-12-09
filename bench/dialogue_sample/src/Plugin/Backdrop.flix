// Plugin.Backdrop — 背景の層: 今と前の 2 枚を重ねて切り替える・時間帯の grade・Doc の標準の欄の読み・セーブの Json・<<bg>> の引数の表。
// 描く物も画風も持たない（view が今・前・重ねの進みを返す。2 枚をどう重ねるか・grade の色の掛け方・動く背景はゲーム）。conversation には頼らない（requires なし）。
//
// 例（Plugin.Conversation の hooks から呼ぶ。World の欄 backdrop = Backdrop.empty()）:
//   command: Backdrop.cueOfArgs(config, args) → Backdrop.apply(w#now, cue, w#backdrop)（args は YarnCommands.parse した物。Silent の流し直しは apply の後に settle）
//   描く:    Backdrop.view(w#now, config, w#backdrop) の previous を下・current を alpha = t で重ねる
//   表:      Backdrop.bgSpec("../novel.backdrop.json", ゲームの引数)
pub mod Plugin.Backdrop {

    use fge::{Clock, Curve, DocJson, JsonCodec, Log}
    use fge::YarnCommands
    use fge::YarnCommands.{DocRef, Param}
    use Util.Json.Json
    use Util.Json.JsonError

    /// 切り替えの種類（<<bg … transition=>>）。
    pub enum Transition with Eq, ToString {
        case Fade
        case Black
        case Wipe
        case Slide
        case Cut
    }

    /// 背景 1 枚: name = 背景の名前・grade = 時間帯の名前（空 = 無し）。
    pub type alias Shot = { name = String, grade = String }

    /// Doc の標準の欄。seconds = 切り替えの既定の秒・transition = 切り替えの種類・ease = 重ねの曲線・names / grades = Doc が知っている名前（空 = 照らさない）。
    pub type alias Config = { seconds = Float64, transition = Transition, ease = Curve.Ease, names = Set[String], grades = Set[String] }

    /// 切り替えの意味。grade が None なら今の grade のまま・seconds が 0 以下か Cut なら重ねずその場で替える。
    pub type alias Cue = { name = String, grade = Option[String], seconds = Float64, transition = Transition, ease = Curve.Ease }

    /// current = 今の背景・previous = その下に重なっている前の背景（重ねている間だけ）・startedAt から seconds 秒で重ねる。
    pub type alias State[c] = { current = Option[Shot], previous = Option[Shot], startedAt = Clock.Time[c], seconds = Float64, transition = Transition, ease = Curve.Ease }

    /// 描く元。t は曲線を通した 0 〜 1（0 = previous だけ・1 = current だけ）・transition = 切り替えの種類。重ね終わっていれば previous は None で t は 1。
    pub type alias View = { current = Option[Shot], previous = Option[Shot], t = Float64, transition = Transition }

    pub def empty(): State[c] = { current = None, previous = None, startedAt = Clock.never(), seconds = 0.0, transition = Transition.Fade, ease = Curve.Ease.InOutSine }

    pub def defaultConfig(): Config = { seconds = 1.5, transition = Transition.Fade, ease = Curve.Ease.InOutSine, names = Set.empty(), grades = Set.empty() }

    // ── Doc の標準の欄 ──

    def bad(message: String): JsonError = DocJson.jsonError(DocJson.PathTag.Root, Set#{message})

    /// 標準の欄（seconds・transition・ease・names・grades）を読む。欠けた欄は既定・形の違う欄は Err（ゲームだけの欄は読まない）。
    pub def configOf(json: Json): Result[JsonError, Config] =
        let d = defaultConfig();
        forM (obj <- JsonCodec.requireObject("backdrop の設定", json);
              seconds <- JsonCodec.requireFloatOr("seconds", d#seconds, obj);
              transition <- transitionOf(d#transition, obj);
              ease <- easeOf(d#ease, obj);
              names <- stringsOr("names", obj);
              grades <- stringsOr("grades", obj))
        yield { seconds = seconds, transition = transition, ease = ease, names = names, grades = grades }

    /// configOf を読み、読めなければ fallback で 1 行言って続ける。
    pub def configOr(fallback: Config, json: Json): Config = match configOf(json) {
        case Ok(config) => config
        case Err(e)     => Log.fellBackThen("backdrop", "背景の Doc", "既定の設定", DocJson.describe(e), fallback)
    }

    def transitionTable(): List[(String, Transition)] =
        ("fade", Transition.Fade) :: ("black", Transition.Black) :: ("wipe", Transition.Wipe) ::
        ("slide", Transition.Slide) :: ("cut", Transition.Cut) :: Nil

    def transitionNamed(name: String): Option[Transition] =
        transitionTable() |> List.find(row -> fst(row) == name) |> Option.map(snd)

    def transitionOf(fallback: Transition, obj: Map[String, Json]): Result[JsonError, Transition] =
        match Map.get("transition", obj) {
            case None    => Ok(fallback)
            case Some(v) => JsonCodec.expectString(v) |> Option.flatMap(transitionNamed) |> Option.toOk(bad("'transition' は fade・black・wipe・slide・cut のどれか"))
        }

    def easeNamed(name: String): Option[Curve.Ease] = Curve.easeTable() |> List.find(row -> fst(row) == name) |> Option.map(snd)

    def easeOf(fallback: Curve.Ease, obj: Map[String, Json]): Result[JsonError, Curve.Ease] =
        match Map.get("ease", obj) {
            case None    => Ok(fallback)
            case Some(v) => JsonCodec.expectString(v) |> Option.flatMap(easeNamed) |> Option.toOk(bad("'ease' は Curve の曲線の名前"))
        }

    def stringsOr(key: String, obj: Map[String, Json]): Result[JsonError, Set[String]] =
        match Map.get(key, obj) {
            case None    => Ok(Set.empty())
            case Some(v) => JsonCodec.decodeList(JsonCodec.expectString, v) |> Option.map(List.toSet) |> Option.toOk(bad("'${key}' は字の並び"))
        }

    def stringOr(key: String, fallback: String, obj: Map[String, Json]): Result[JsonError, String] =
        match Map.get(key, obj) {
            case None    => Ok(fallback)
            case Some(v) => JsonCodec.expectString(v) |> Option.toOk(bad("'${key}' は字で書く"))
        }

    // ── コードから Cue を作る ──

    /// 背景を替える。seconds を省くと Doc の seconds。transition と ease は Doc の既定（替える時は withTransition / withEase）。
    /// Doc に名前があるのに無い name・grade は Err（無い名前で背景を消さない）。
    pub def cue(config: Config, name: String, grade: Option[String], seconds: Option[Float64]): Result[String, Cue] =
        if (not Set.isEmpty(config#names) and not Set.memberOf(name, config#names)) Err("知らない背景 '${name}'")
        else if (grade |> Option.exists(g -> not Set.isEmpty(config#grades) and not Set.memberOf(g, config#grades))) Err("知らない時間帯 '${Option.getWithDefault("", grade)}'")
        else Ok({ name = name, grade = grade, seconds = Float64.max(0.0, Option.getWithDefault(config#seconds, seconds)),
                  transition = config#transition, ease = config#ease })

    /// Cue の切り替えの種類を替える。
    pub def withTransition(transition: Transition, c: Cue): Cue = { transition = transition | c }

    /// Cue の重ねの曲線を替える。
    pub def withEase(ease: Curve.Ease, c: Cue): Cue = { ease = ease | c }

    // ── <<bg>> の引数の表 ──

    // WhyNot: 読む側は Doc の場所を渡さない — 値の読みは引数の名前だけで決まり、場所は表を vocab.json へ出す時にだけ使う。
    def whoParam(docPath: String): Param.Req[String] = Param.name("name", DocRef.Path(docPath, "names[]") :: Nil) |> Param.at(1) |> Param.required

    def gradeParam(docPath: String): Param.Opt[String] = Param.name("grade", DocRef.Path(docPath, "grades[]") :: Nil)

    def timeParam(): Param.Opt[Float64] = Param.num("time", 0.0, 60.0)

    def transitionParam(): Param.Opt[String] = Param.choice("transition", transitionTable() |> List.map(fst))

    def easeParam(): Param.Opt[String] = Param.choice("ease", Curve.easeTable() |> List.map(fst))

    /// <<bg 名前 [grade=時間帯] [time=秒] [transition=種類] [ease=曲線]>> の引数の表。docPath = vocab.json から見た Doc の場所。ゲームの引数を足して YarnCommands.spec へ渡す。
    pub def bgParams(docPath: String): List[Param.Erased] =
        Param.erase(whoParam(docPath)) :: Param.erase(gradeParam(docPath)) :: Param.erase(timeParam()) ::
        Param.erase(transitionParam()) :: Param.erase(easeParam()) :: Nil

    /// <<bg>> の表（extra = ゲームだけの引数）。
    pub def bgSpec(docPath: String, extra: List[Param.Erased]): YarnCommands.Spec =
        YarnCommands.spec("bg", "背景を替える（名前・grade = 時間帯・time = 重ねる秒・transition = 切り替え・ease = 曲線）", List.append(bgParams(docPath), extra))

    /// 読んだ引数から切り替える Cue。知らない名前・時間帯は Err（直し方の 1 行）。
    pub def cueOfArgs(config: Config, args: YarnCommands.Args): Result[String, Cue] =
        cue(config, Param.get(whoParam(""), args), Param.getOpt(gradeParam(""), args), Param.getOpt(timeParam(), args))
            |> Result.map(c -> {
                let tr = Param.getOpt(transitionParam(), args) |> Option.flatMap(transitionNamed) |> Option.getWithDefault(c#transition);
                let ea = Param.getOpt(easeParam(), args) |> Option.flatMap(easeNamed) |> Option.getWithDefault(c#ease);
                { transition = tr, ease = ea | c }
            })

    // ── 層に反映する ──

    /// 重ねの進み（0 〜 1。始まる前は 0・始まっていて秒が 0 なら 1）。
    def progressOf(now: Clock.Time[c], st: State[c]): Float64 =
        let since = Clock.since(st#startedAt, now);
        if (since < 0.0) 0.0 else if (st#seconds <= 0.0) 1.0 else Float64.min(1.0, since / st#seconds)

    /// 重ねている途中か。台詞を重ねの間は出さないゲームが待つのに使う。
    pub def isFading(now: Clock.Time[c], st: State[c]): Bool = Option.nonEmpty(st#previous) and progressOf(now, st) < 1.0

    /// cue を層に反映する（now = 今の時刻）。最初の 1 枚と seconds が 0 以下・transition が Cut は重ねずその場で替える。
    /// 重ねている途中で替えた時は、濃く見えている方（進みが半分以上なら今・未満なら前）を新しい前にする。
    pub def apply(now: Clock.Time[c], cue: Cue, st: State[c]): State[c] =
        let kept = st#current |> Option.map(s -> s#grade) |> Option.getWithDefault("");
        let grade = Option.getWithDefault(kept, cue#grade);
        let shot = { name = cue#name, grade = grade };
        match st#current {
            case Some(shown) if cue#seconds > 0.0 and cue#transition != Transition.Cut =>
                let visible = match st#previous {
                    case Some(under) if progressOf(now, st) < 0.5 => Some(under)
                    case _                                        => Some(shown)
                };
                { current = Some(shot), previous = visible, startedAt = now, seconds = cue#seconds, transition = cue#transition, ease = cue#ease }
            case _ => { current = Some(shot), transition = cue#transition, ease = cue#ease | settle(st) }
        }

    /// 重ねの途中を終わりの形にする（Silent の流し直し・セーブから戻った時）。
    pub def settle(st: State[c]): State[c] = { previous = None, startedAt = Clock.never(), seconds = 0.0 | st }

    // ── 描く元 ──

    // WhyNot: _config 引数を残す — 既存の呼び出し元との互換のため（曲線は Cue ごとに State が持つ）。
    pub def view(now: Clock.Time[c], _config: Config, st: State[c]): View =
        let p = progressOf(now, st);
        if (Option.isEmpty(st#previous) or p >= 1.0) { current = st#current, previous = None, t = 1.0, transition = st#transition }
        else { current = st#current, previous = st#previous, t = Curve.ease(st#ease, p), transition = st#transition }

    /// 1 コマ描くための計算済みの値。
    /// currentAlpha = 今の背景の不透明度 (0..1)、prevAlpha = 前の背景の不透明度 (0..1)、
    /// blackAlpha = 暗転の黒い幕の不透明度 (0..1)、clipRatio = 左から描く幅の割合 (0..1。Wipe 以外は 1.0)、
    /// slideOffsetX = 今の背景の横ずれ（画面幅比 0..1。Slide 以外は 0.0）、prevOffsetX = 前の背景の横ずれ（-1..0）。
    pub type alias Frame = {
        currentAlpha = Float64,
        prevAlpha = Float64,
        blackAlpha = Float64,
        clipRatio = Float64,
        slideOffsetX = Float64,
        prevOffsetX = Float64
    }

    /// view の transition と進み t から、1 コマ描くための不透明度・クリップ比・スライド量を返す。
    pub def frameOf(v: View): Frame =
        let settled = { currentAlpha = 1.0, prevAlpha = 0.0, blackAlpha = 0.0, clipRatio = 1.0, slideOffsetX = 0.0, prevOffsetX = 0.0 };
        if (Option.isEmpty(v#previous) or v#t >= 1.0) settled
        else {
            let t = Float64.max(0.0, Float64.min(1.0, v#t));
            match v#transition {
                case Transition.Fade  => { currentAlpha = t, prevAlpha = 1.0, blackAlpha = 0.0, clipRatio = 1.0, slideOffsetX = 0.0, prevOffsetX = 0.0 }
                case Transition.Black =>
                    if (t < 0.5) { currentAlpha = 0.0, prevAlpha = 1.0, blackAlpha = t * 2.0, clipRatio = 1.0, slideOffsetX = 0.0, prevOffsetX = 0.0 }
                    else { currentAlpha = 1.0, prevAlpha = 0.0, blackAlpha = (1.0 - t) * 2.0, clipRatio = 1.0, slideOffsetX = 0.0, prevOffsetX = 0.0 }
                case Transition.Wipe  => { currentAlpha = 1.0, prevAlpha = 1.0, blackAlpha = 0.0, clipRatio = t, slideOffsetX = 0.0, prevOffsetX = 0.0 }
                case Transition.Slide => { currentAlpha = 1.0, prevAlpha = 1.0, blackAlpha = 0.0, clipRatio = 1.0, slideOffsetX = 1.0 - t, prevOffsetX = 0.0 - t }
                case Transition.Cut   => settled
            }
        }

    // ── セーブの Json ──

    def shotToJson(shot: Shot): Json =
        JsonCodec.encodeObject(("name", JsonCodec.encodeString(shot#name)) :: ("grade", JsonCodec.encodeString(shot#grade)) :: Nil)

    def shotOf(json: Json): Result[JsonError, Shot] =
        forM (o <- JsonCodec.requireObject("背景", json);
              name <- JsonCodec.requireString("name", o);
              grade <- stringOr("grade", "", o))
        yield { name = name, grade = grade }

    /// セーブに残す形: { "current": { "name", "grade" } か null }（重ねの途中は持たず、終わりの形だけ）。
    pub def markToJson(st: State[c]): Json =
        JsonCodec.encodeObject(("current", st#current |> Option.map(shotToJson) |> Option.getWithDefault(Json.JNull)) :: Nil)

    /// 残した形から、重ね終わった層を作る。current が無い・null なら背景なし。形の違う Json は Err（黙って空にしない）。
    pub def markFromJson(json: Json): Result[JsonError, State[c]] =
        forM (o <- JsonCodec.requireObject("背景のセーブ", json);
              current <- match Map.get("current", o) {
                  case None             => Ok(None)
                  case Some(Json.JNull) => Ok(None)
                  case Some(j)          => shotOf(j) |> Result.map(Some)
              })
        yield { current = current | empty() }

    /// markFromJson の、読めなければ 1 行言って fallback を返す口。
    pub def markOr(fallback: State[c], json: Json): State[c] = match markFromJson(json) {
        case Ok(st) => st
        case Err(e) => Log.fellBackThen("backdrop", "背景のセーブ", "前の状態", DocJson.describe(e), fallback)
    }
}
