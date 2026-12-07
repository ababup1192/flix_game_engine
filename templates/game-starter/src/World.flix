mod World {

    use fge::{PxSprite, PxSpriteDoc, Vec2}

    pub type alias Axis = { x = Float64, y = Float64 }

    pub enum Quit with Eq, ToString {
        case Playing
        case Asking
        case Confirmed
    }

    pub enum Press with Eq, ToString {
        case QuitYes
        case QuitNo
    }

    pub enum Screen {
        case Title
        case Play(Session)
    }

    // WhyNot: Left 用の絵を描かない。sprite.json の絵は右向きだけで、左向きは反転して貼る。
    pub enum Facing with Eq {
        case Left
        case Right
    }

    pub type alias Session = {
        x = Float64,
        y = Float64,
        facing = Facing,
        walking = Bool
    }

    // WhyNot: t と quit を Screen の payload に入れない。どの画面でも使う。
    /// 遊びの状態。t は積み上げた秒。
    pub type alias World = {
        t = Float64,
        screen = Screen,
        quit = Quit
    }

    // WhyNot: 片方だけ変えない。project.json の designWidth・designHeight と同じ値でないと、盤と窓がずれる。
    def designWidth(): Int32 = 480
    def designHeight(): Int32 = 300
    pub def width(): Float64 = Int32.toFloat64(designWidth())
    pub def height(): Float64 = Int32.toFloat64(designHeight())

    pub def spriteScale(): Int32 = 2

    pub def groundTop(): Float64 = 120.0

    // WhyNot: 固定値にしない。草を描き替えたとき、右端の隙間や足が草に埋まる高さが静かにずれる。絵が読めていないときだけ 0。
    pub def grassSize(sprites: PxSpriteDoc.Doc): Vec2.Vec2 =
        PxSprite.sizeOf(sprites, "grass", "f0", spriteScale()) |> Option.getWithDefault(Vec2.zero())

    pub def minCenterY(res: Res.Res, box: Vec2.Vec2): Float64 = groundTop() + grassSize(res#sprites)#y - box#y / 2.0

    // WhyNot: sprite.json の絵の名前と別にしない。差し替える時はこの 1 項目と sprite.json の名前をそろえる（コマは clips が決める）。
    pub def heroSprite(): String = "hero"

    // WhyNot: 固定値にしない。絵だけ大きくして当たりが古いまま、という食い違いが出る。絵がまだ読めていないときだけ 16×16。
    pub def heroBox(res: Res.Res): Vec2.Vec2 =
        PxSprite.sizeOf(res#sprites, heroSprite(), "idle", spriteScale())
            |> Option.getWithDefault({ x = 16.0, y = 16.0 })

    pub def initial(): World =
        { t = 0.0, screen = Screen.Title, quit = Quit.Playing }

    pub def begin(w: World): World = match w#screen {
        case Screen.Title   => { screen = Screen.Play(
            { x = width() / 2.0, y = height() * 0.7, facing = Facing.Right, walking = false }) | w }
        case Screen.Play(_) => w
    }

    pub def isTitle(w: World): Bool = match w#screen {
        case Screen.Title   => true
        case Screen.Play(_) => false
    }

    pub def screenName(w: World): String = match w#screen {
        case Screen.Title   => "Title"
        case Screen.Play(_) => "Play"
    }

    def sessionOf(w: World): Option[Session] = match w#screen {
        case Screen.Title         => None
        case Screen.Play(session) => Some(session)
    }

    def mapSession(f: Session -> Session, w: World): World = match w#screen {
        case Screen.Title         => w
        case Screen.Play(session) => { screen = Screen.Play(f(session)) | w }
    }

    pub def heroAt(w: World): Option[Vec2.Vec2] = sessionOf(w) |> Option.map(s -> { x = s#x, y = s#y })

    pub def heroClip(w: World): String =
        sessionOf(w) |> Option.map(s -> if (s#walking) "walk" else "idle") |> Option.getWithDefault("idle")

    pub def heroFlipped(w: World): Bool =
        sessionOf(w) |> Option.map(s -> s#facing == Facing.Left) |> Option.getWithDefault(false)

    def place(res: Res.Res, p: Vec2.Vec2): Vec2.Vec2 =
        let box = heroBox(res);
        Vec2.clamp(p, { x = box#x / 2.0, y = minCenterY(res, box) }, { x = width() - box#x / 2.0, y = height() - box#y / 2.0 })

    def walked(res: Res.Res, input: Axis, dt: Float64, rec: Session): Session =
        let speed = GameDoc.rec(res#game)#heroSpeed;
        let p = place(res, { x = rec#x + input#x * speed * dt, y = rec#y + input#y * speed * dt });
        let facing = if (input#x < 0.0) Facing.Left else if (input#x > 0.0) Facing.Right else rec#facing;
        { x = p#x, y = p#y, facing = facing, walking = input#x != 0.0 or input#y != 0.0 }

    pub def placeHero(res: Res.Res, p: Vec2.Vec2, w: World): World =
        let q = place(res, p);
        mapSession(rec -> { x = q#x, y = q#y | rec }, begin(w))

    /// 入力と経過時間から次の状態を作る（純粋）。
    pub def step(res: Res.Res, input: Axis, dt: Float64, w: World): World =
        let advanced = { t = w#t + dt | w };
        if (w#quit != Quit.Playing) advanced
        else mapSession(rec -> walked(res, input, dt, rec), advanced)

    pub def askQuit(w: World): World =
        if (w#quit == Quit.Playing) { quit = Quit.Asking | w } else w

    pub def answerQuit(yes: Bool, w: World): World =
        if (w#quit != Quit.Asking) w
        else if (yes) { quit = Quit.Confirmed | w }
        else { quit = Quit.Playing | w }

    pub def isAskingQuit(w: World): Bool = w#quit == Quit.Asking

    pub def isQuitting(w: World): Bool = w#quit == Quit.Confirmed
}
