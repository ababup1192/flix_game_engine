// WhyNot: 向きの決まりを engine のカメラと変えない。yaw・heading は 0 で +Z・増えると +X へ回る。pitch は正で見下ろす。
mod World {

    use fge::{CharacterBody3d, Num, Vec2, Vec3}

    pub type alias Input = { forward = Float64, strafe = Float64, turn = Float64, look = Vec2.Vec2 }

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

    pub type alias Session = {
        body = CharacterBody3d.Body,
        yaw = Float64,
        pitch = Float64,
        heading = Float64,
        steps = Float64,
        walking = Bool,
        captured = Bool
    }

    // WhyNot: t と quit を Screen の payload に入れない。どの画面でも使う。
    /// 遊びの状態。t は積み上げた秒。
    pub type alias World = {
        t = Float64,
        screen = Screen,
        quit = Quit
    }

    pub type alias Pov = { feet = Vec3.Vec3, heading = Float64, yaw = Float64, pitch = Float64, steps = Float64, walking = Bool }

    // WhyNot: 片方だけ変えない。project.json の designWidth・designHeight と同じ値でないと、盤と窓がずれる。
    def designWidth(): Int32 = 480
    def designHeight(): Int32 = 300
    pub def width(): Float64 = Int32.toFloat64(designWidth())
    pub def height(): Float64 = Int32.toFloat64(designHeight())

    def rad(): Float64 = Num.pi() / 180.0

    pub def initial(): World = { t = 0.0, screen = Screen.Title, quit = Quit.Playing }

    // WhyNot: 場所が読めない時も動く既定の点を持つ — 無いと落ちる所に立って、Doc を直すまで何も見えない。
    def spawnOf(res: Res.Res): Vec3.Vec3 =
        Map.get("start", PlacesDoc.placesOf(res#places)) |> Option.map(p -> p#at) |> Option.getWithDefault(Vec3.v3(0.0, res#level#startY, -2.6))

    def standing(res: Res.Res, feet: Vec3.Vec3, yaw: Float64): Session =
        { body = CharacterBody3d.bodyAt(feet), yaw = yaw, pitch = Res.walkOf(res)#pitchStartDeg * rad(), heading = yaw,
          steps = 0.0, walking = false, captured = false }

    pub def begin(res: Res.Res, w: World): World = match w#screen {
        case Screen.Title   => { screen = Screen.Play(standing(res, spawnOf(res), Res.walkOf(res)#yawStartDeg * rad())) | w }
        case Screen.Play(_) => w
    }

    pub def placeAt(res: Res.Res, feet: Vec3.Vec3, yaw: Float64, w: World): World =
        { screen = Screen.Play(standing(res, feet, yaw)) | w }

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

    def recOr(res: Res.Res, w: World): Session =
        sessionOf(w) |> Option.getWithDefault({ yaw = Stage.titleYaw(w#t), heading = 0.12 * w#t + 2.2 | standing(res, spawnOf(res), 0.0) })

    pub def povOf(res: Res.Res, w: World): Pov =
        let s = recOr(res, w);
        { feet = s#body#feet, heading = s#heading, yaw = s#yaw, pitch = s#pitch, steps = s#steps, walking = s#walking }

    pub def feetOf(w: World): Option[Vec3.Vec3] = sessionOf(w) |> Option.map(s -> s#body#feet)

    pub def isOnFloor(w: World): Bool =
        sessionOf(w) |> Option.map(s -> CharacterBody3d.isOnFloor(s#body)) |> Option.getWithDefault(false)

    pub def yawOf(w: World): Float64 = sessionOf(w) |> Option.map(s -> s#yaw) |> Option.getWithDefault(0.0)

    pub def captureMouse(w: World): World = mapSession(s -> { captured = true | s }, w)

    pub def releaseMouse(w: World): World = mapSession(s -> { captured = false | s }, w)

    pub def isCaptured(w: World): Bool = sessionOf(w) |> Option.map(s -> s#captured) |> Option.getWithDefault(false)

    pub def wantsMouseCapture(w: World): Bool = isCaptured(w) and w#quit == Quit.Playing

    def bodySettings(wk: WalkDoc.Rec): CharacterBody3d.Settings = CharacterBody3d.settings(wk#radius, wk#height)

    def wrapPi(a: Float64): Float64 = a - Num.tau() * Float64.floor((a + Num.pi()) / Num.tau())

    // WhyNot: 壁・段・坂の当たりをここで解かない。engine の体（moveAndSlide）が受け持つ。
    def walked(res: Res.Res, input: Input, dt: Float64, s: Session): Session =
        let wk = Res.walkOf(res);
        let yaw = s#yaw + input#turn * wk#turnDegPerSec * rad() * dt + input#look#x * wk#mouseDegPerPx * rad();
        let pitch = Num.clamp(wk#pitchMinDeg * rad(), wk#pitchMaxDeg * rad(), s#pitch + input#look#y * wk#mouseDegPerPx * rad());
        let wishX = input#forward * Num.sin(yaw) + input#strafe * Num.cos(yaw);
        let wishZ = input#forward * Num.cos(yaw) - input#strafe * Num.sin(yaw);
        let len = Num.sqrt(wishX * wishX + wishZ * wishZ);
        let scale = if (len > 1.0) wk#speed / len else wk#speed;
        let body = CharacterBody3d.moveAndSlide(res#level#world, Nil, bodySettings(wk), Vec3.v3(wishX * scale, 0.0, wishZ * scale), dt, s#body);
        let moved = Num.sqrt(Float64.pow(base = body#feet#x - s#body#feet#x, 2.0) + Float64.pow(base = body#feet#z - s#body#feet#z, 2.0));
        let turn = wk#turnRate * dt;
        let heading = if (len < 0.01) s#heading else s#heading + Num.clamp(0.0 - turn, turn, wrapPi(Num.atan2(wishX, wishZ) - s#heading));
        { body = body, yaw = yaw, pitch = pitch, heading = heading, steps = s#steps + moved / wk#stride, walking = len >= 0.01 | s }

    /// 入力と経過時間から次の状態を作る（純粋）。
    pub def step(res: Res.Res, input: Input, dt: Float64, w: World): World =
        let advanced = { t = w#t + dt | w };
        if (w#quit != Quit.Playing) advanced
        else mapSession(s -> walked(res, input, dt, s), advanced)

    pub def askQuit(w: World): World =
        if (w#quit == Quit.Playing) { quit = Quit.Asking | w } else w

    pub def answerQuit(yes: Bool, w: World): World =
        if (w#quit != Quit.Asking) w
        else if (yes) { quit = Quit.Confirmed | w }
        else { quit = Quit.Playing | w }

    pub def isAskingQuit(w: World): Bool = w#quit == Quit.Asking

    pub def isQuitting(w: World): Bool = w#quit == Quit.Confirmed
}
