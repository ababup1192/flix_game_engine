// LwjglEnv — LwjglLayer が自分で読む環境変数（窓・撮影・音量・時計）を、withLwjgl の頭で 1 回だけ読んで値にする。
// 2D と 3D のどちらの描き物にも効く。どれも開発の道具（突き合わせ・撮影・測り）のための口で、置いていなければ実機の振る舞いは変わらない。
// 起動画面（FLIX_GE_NO_SPLASH は RenderSplash）と字（FLIX_GE_GLYPHS・FLIX_GE_CACHE_DIR・FLIX_GE_NO_FONT_CACHE は RenderFont / FontCache）の旗は、
// 画面なしの描き手（GlOffscreen）も同じ物を読むので、それぞれの持ち主が読む。
mod LwjglEnv {

    /// 実機の窓の起動を変える環境変数の値。
    /// hidden: FLIX_GE_HIDDEN を置いた（値は問わない）。隠しウィンドウで framebuffer を design の大きさに固定し、垂直同期を待たない。
    /// noVsync: FLIX_GE_NO_VSYNC を置いた（値は問わない）。見える窓のまま垂直同期を待たない（60 fps より上の 1 コマの時間を測る）。
    /// muted: FLIX_GE_MUTE が空でも "0" でもない。全体の音量を 0 にする。
    /// frameStats: FLIX_GE_FRAME_STATS が空でない。1 コマの時間を数える（RenderFrameStats）。
    /// fpsEverySecond: FLIX_GE_FPS_EVERY_SECOND が空でない。毎秒 1 行 `FPS <数>` を標準出力へ出す（RenderFrameStats）。
    /// frameShotDir: FLIX_GE_FRAME_SHOT のフォルダ（空なら無し）。swap の直前の絵を frame-N.png へ書く。
    /// splashShotPath: FLIX_GE_SPLASH_SHOT のパス（空なら無し）。起動画面を数枚書く。
    /// fixedDt: FLIX_GE_FIXED_DT の秒（空なら無し）。毎コマの dt を実時間の代わりにこの値にする（同じ操作で同じ絵になるかを確かめる用）。
    /// portraitView: FLIX_GE_PORTRAIT の画面の大きさ（空・"0" なら無し。"1" は Display.defaultPortraitView・"390x844" はその大きさ）。
    /// 縦の指定（web.portraitDesign）を持つゲームを、縦に持ったスマホの design で起動する（LwjglLayer.withProject）。
    /// hiddenSize: FLIX_GE_HIDDEN と FLIX_GE_WINDOW_SIZE=<幅>x<高さ> を一緒に置いた時の大きさ（片方だけなら None）。WebGPU の隠し窓の描き先をこの大きさにする
    /// （画面へ出さずに、実の解像度の仕事を測る）。
    /// backend: FLIX_GE_BACKEND（無い・空・"webgpu" は WebGpu・"gl" は Gl・ほかは WebGpu で 1 行言う。置かずに FLIX_GE_GL_LOG がある時は Gl）。
    pub type alias Settings = {
        hidden = Bool,
        noVsync = Bool,
        muted = Bool,
        frameStats = Bool,
        fpsEverySecond = Bool,
        frameShotDir = Option[String],
        splashShotPath = Option[String],
        fixedDt = Option[Float64],
        preloadAheadBeforeLoop = Bool,
        preloadAheadInLoop = Bool,
        portraitView = Option[Vec2.Vec2],
        hiddenSize = Option[(Int32, Int32)],
        backend = Backend
    }

    /// 描き手が先に作る宣言（withPreload3d と、View に初めて出た staticGroup）を受けて作るか。dt を固定したウィンドウと FLIX_GE_FRAME_SHOT のウィンドウでは作らない（FLIX_GE_PRELOAD_AHEAD_IN_LOOP=1 なら作る・測りのため）。
    // WhyNot: 撮るウィンドウで先に作らない — 作り終えるコマが描き手の実時間で決まり、engine が出す黒の明けるコマが回ごとに違って、同じ操作の絵が揃わない。
    pub def isPreloadAhead(env: Settings): Bool = (Option.isEmpty(env#fixedDt) and Option.isEmpty(env#frameShotDir)) or env#preloadAheadInLoop

    /// 最初のコマの前の先作り（Platform.Draw3d.preload3dWithin）を受けて作るか。撮る文脈でも FLIX_GE_PRELOAD_AHEAD=1 なら作る（ループの中の先作りは isPreloadAhead のまま）。
    pub def isPreloadAheadBeforeLoop(env: Settings): Bool = isPreloadAhead(env) or env#preloadAheadBeforeLoop

    /// 描く道。WebGpu = Dawn の WebGPU（既定。窓では、使えない機械なら理由を 1 行言って GL で起動する）・Gl = OpenGL 3.3。
    pub enum Backend with Eq, ToString {
        case Gl
        case WebGpu
    }

    /// FLIX_GE_BACKEND の字を道にする（無い・空・"webgpu" は WebGpu・"gl" は Gl・ほかは Err）。大文字と小文字は区別しない。
    def parseBackend(text: Option[String]): Result[String, Backend] =
        match text |> Option.map(t -> String.toLowerCase(String.trim(t))) {
            case None           => Ok(Backend.WebGpu)
            case Some("")       => Ok(Backend.WebGpu)
            case Some("gl")     => Ok(Backend.Gl)
            case Some("webgpu") => Ok(Backend.WebGpu)
            case Some(other)    => Err("gl か webgpu を書く（'${other}' は知らない）")
        }

    /// 今のプロセスの環境変数から読む。FLIX_GE_FIXED_DT が読めない値なら実時間のまま続け、1 行言う。
    // WhyNot: 読めない FLIX_GE_FIXED_DT で起動を止めない — 開発の道具の口なので、遊べる窓を落とすほどではない。
    // 黙って実時間に戻すと「固定したつもりで絵が揺れる」になるので、知らせだけは出す。
    pub def load(): Settings \ IO =
        let env = snapshot();
        let settings = fromMap(env);
        warnUnreadableFixedDt(env, settings);
        warnUnreadablePortrait(env, settings);
        warnUnknownBackend(env);
        if (isGlLogWithoutBackend(env)) println("[backend] FLIX_GE_GL_LOG があるので GL で起動する（WebGPU で起動するなら FLIX_GE_BACKEND=webgpu）") else ();
        settings

    /// 3D の置いた物の描き方。FGE_INSTANCING=off は全部の物を batch にせず、物ごとの材質で来た順に描く（batch の鍵と順の確かめの比べ相手）。
    pub def drawMode(): Render3d.DrawMode \ IO =
        if (Map.get("FGE_INSTANCING", snapshot()) == Some("off")) Render3d.DrawMode.OneByOne else Render3d.DrawMode.Instanced

    /// 今のプロセスの環境変数を丸ごと表にする（render_gl の中で環境変数を読むのはここだけ）。
    /// mod が pub でないので、ゲームからは見えない（ゲームは engine_world の ProcessEnv.snapshot）。
    // WhyNot: engine_world の ProcessEnv.snapshot を呼ばない — 層は engine と自分のソースしか見ないので、render_gl から engine_world は見えない。
    pub def snapshot(): Map[String, String] \ IO =
        run { Sys.Env.getEnv() } with Sys.Env.runWithIO

    /// 環境変数の表から読む（知らせは出さない）。FLIX_GE_FIXED_DT が読めない値なら fixedDt は None。
    pub def fromMap(env: Map[String, String]): Settings =
        let filled = name -> Map.get(name, env) |> Option.filter(value -> value != "");
        { hidden = Map.memberOf("FLIX_GE_HIDDEN", env),
          noVsync = Map.memberOf("FLIX_GE_NO_VSYNC", env),
          muted = filled("FLIX_GE_MUTE") |> Option.exists(value -> value != "0"),
          frameStats = Option.nonEmpty(filled("FLIX_GE_FRAME_STATS")),
          fpsEverySecond = Option.nonEmpty(filled("FLIX_GE_FPS_EVERY_SECOND")),
          frameShotDir = filled("FLIX_GE_FRAME_SHOT"),
          splashShotPath = filled("FLIX_GE_SPLASH_SHOT"),
          fixedDt = filled("FLIX_GE_FIXED_DT") |> Option.flatMap(text -> Result.toOption(parseFixedDt(text))),
          preloadAheadBeforeLoop = filled("FLIX_GE_PRELOAD_AHEAD") |> Option.exists(value -> value != "0"),
          preloadAheadInLoop = filled("FLIX_GE_PRELOAD_AHEAD_IN_LOOP") |> Option.exists(value -> value != "0"),
          portraitView = filled("FLIX_GE_PORTRAIT") |> Option.filter(text -> text != "0") |> Option.flatMap(text -> Result.toOption(parsePortraitView(text))),
          hiddenSize = if (Map.memberOf("FLIX_GE_HIDDEN", env)) filled("FLIX_GE_WINDOW_SIZE") |> Option.flatMap(windowSizeOf) else None,
          backend = backendOf(env) }

    /// 描く道。FLIX_GE_BACKEND を置いていなくて FLIX_GE_GL_LOG がある時は Gl（GL の呼び出しを控える口は GL の backend にしか無い）。
    def backendOf(env: Map[String, String]): Backend =
        if (isGlLogWithoutBackend(env)) Backend.Gl
        else parseBackend(Map.get("FLIX_GE_BACKEND", env)) |> Result.getWithDefault(Backend.WebGpu)

    def isGlLogWithoutBackend(env: Map[String, String]): Bool =
        let filled = name -> Map.get(name, env) |> Option.exists(value -> String.trim(value) != "");
        filled("FLIX_GE_GL_LOG") and not filled("FLIX_GE_BACKEND")

    /// FLIX_GE_PORTRAIT の字を画面の大きさにする。"1" は Display.defaultPortraitView、"<幅>x<高さ>" は縦長（高さ > 幅 > 0）の時だけ受ける。
    pub def parsePortraitView(text: String): Result[String, Vec2.Vec2] =
        let trimmed = String.trim(text);
        if (trimmed == "1") Ok(Display.defaultPortraitView())
        else match String.splitOn({ substr = "x" }, trimmed) {
            case w :: h :: Nil => portraitSizeOf(Float64.fromString(String.trim(w)), Float64.fromString(String.trim(h)))
            case _             => Err("1 か <幅>x<高さ>（例 390x844）を書く")
        }

    def portraitSizeOf(w: Option[Float64], h: Option[Float64]): Result[String, Vec2.Vec2] = match (w, h) {
        case (Some(x), Some(y)) if x > 0.0 and y > x => Ok({ x = x, y = y })
        case (Some(_), Some(_))                       => Err("縦長の大きさを書く（高さ > 幅 > 0）")
        case _                                        => Err("<幅>x<高さ> の数として読めない（例 390x844）")
    }

    /// FLIX_GE_WINDOW_SIZE の字（"<幅>x<高さ>"・ウィンドウの点の数）があれば、config のウィンドウの大きさをそれに替える（design は替えない）。
    /// 描き先の画素の数を変えて GPU の塗りの分を見る試しの旗（docs/performance.md の §11）。読めない字は無視して 1 行言う。
    pub def withWindowSize(text: Option[String], config: GameEngine.EngineConfig): GameEngine.EngineConfig \ IO =
        let wanted = text |> Option.filter(t -> String.trim(t) != "");
        match (wanted, wanted |> Option.flatMap(windowSizeOf)) {
            case (_, Some((w, h))) => { windowWidth = w, windowHeight = h | config }
            case (Some(t), None)   =>
                checked_ecast(Log.fellBack("lwjgl", "FLIX_GE_WINDOW_SIZE=${t}", "project.json のウィンドウの大きさ", "<幅>x<高さ>（例 960x540）を書く"));
                config
            case (None, None)      => config
        }

    /// "<幅>x<高さ>" を正の 2 つの数にする（読めなければ None）。
    pub def windowSizeOf(text: String): Option[(Int32, Int32)] =
        match String.splitOn({ substr = "x" }, String.trim(text)) |> List.map(s -> Int32.fromString(String.trim(s))) {
            case Some(w) :: Some(h) :: Nil if w > 0 and h > 0 => Some((w, h))
            case _ => None
        }

    /// 1 コマの dt（秒）。fixedDt があれば実時間（elapsedNanos）の代わりにそれを使う。どちらも maxDt で切る（Platform.FrameClock.getDeltaTime の約束）。
    // WhyNot: dt の計算を LwjglLayer の handler の中に書かない — 固定と実時間の分かれ目をテストで固定したい。
    pub def frameDt(fixedDt: Option[Float64], maxDt: Float64, elapsedNanos: Int64): Float64 =
        let raw = Option.getWithDefault(Int64.toFloat64(elapsedNanos) / 1000000000.0, fixedDt);
        Float64.min(raw, maxDt)

    /// FLIX_GE_FIXED_DT の字を秒にする。0 より大きい有限の数だけを受ける（"0.016"・"1/60" は分数として読む）。
    pub def parseFixedDt(text: String): Result[String, Float64] =
        let trimmed = String.trim(text);
        let parsed = match String.splitOn({ substr = "/" }, trimmed) {
            case numerator :: denominator :: Nil =>
                Option.flatMap(n -> Float64.fromString(String.trim(denominator)) |> Option.map(d -> n / d),
                               Float64.fromString(String.trim(numerator)))
            case _ => Float64.fromString(trimmed)
        };
        match parsed {
            case Some(seconds) if seconds > 0.0 and Float64.isFinite(seconds) => Ok(seconds)
            case Some(_) => Err("0 より大きい有限の秒を書く（例 0.016・1/60）")
            case None    => Err("数として読めない（例 0.016・1/60）")
        }

    def warnUnreadableFixedDt(env: Map[String, String], settings: Settings): Unit \ IO =
        match (Map.get("FLIX_GE_FIXED_DT", env) |> Option.filter(text -> text != ""), settings#fixedDt) {
            case (Some(text), None) =>
                checked_ecast(Log.fellBack("lwjgl", "FLIX_GE_FIXED_DT=${text}", "実時間の dt", parseFailureOf(text)))
            case _ => ()
        }

    def warnUnreadablePortrait(env: Map[String, String], settings: Settings): Unit \ IO =
        match (Map.get("FLIX_GE_PORTRAIT", env) |> Option.filter(text -> text != "" and text != "0"), settings#portraitView) {
            case (Some(text), None) => checked_ecast(Log.fellBack("lwjgl", "FLIX_GE_PORTRAIT=${text}", "横の design", portraitFailureOf(text)))
            case _ => ()
        }

    def warnUnknownBackend(env: Map[String, String]): Unit \ IO =
        match parseBackend(Map.get("FLIX_GE_BACKEND", env)) {
            case Err(why) => checked_ecast(Log.fellBack("backend", "FLIX_GE_BACKEND", "webgpu", why))
            case Ok(_)    => ()
        }

    /// parsePortraitView が受けなかった理由（受けた字なら空）。
    def portraitFailureOf(text: String): String = match parsePortraitView(text) {
        case Err(why) => why
        case Ok(_)    => ""
    }

    /// parseFixedDt が受けなかった理由（受けた字なら空）。
    def parseFailureOf(text: String): String = match parseFixedDt(text) {
        case Err(why) => why
        case Ok(_)    => ""
    }
}
