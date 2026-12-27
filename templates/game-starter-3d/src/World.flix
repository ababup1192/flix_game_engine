// WhyNot: 向きの決まりを engine のカメラと変えない。yaw・heading は 0 で +Z・増えると +X へ回る。pitch は正で見下ろす。
mod World {

    use Plugin.{ThirdPerson, Occlusion}
    use fge::{CharacterBody3d, Num, Vec2, Vec3}

    pub type alias Input = { jump = Bool, forward = Float64, strafe = Float64, turn = Float64, look = Vec2.Vec2 }

    pub enum Quit with Eq, ToString {
        case Playing
        case Asking
        case Confirmed
    }

    pub enum Press with Eq, ToString {
        case Start
        case QuitYes
        case QuitNo
    }

    pub enum Screen {
        case Title
        case Play(Session)
    }

    pub type alias Session = {
        motion = ThirdPerson.State,
        yaw = Float64,
        pitch = Float64,
        visibility = Occlusion.State,
        captured = Bool
    }

    // WhyNot: t と quit を Screen の payload に入れない。どの画面でも使う。
    /// 遊びの状態。t は積み上げた秒。
    pub type alias World = {
        t = Float64,
        screen = Screen,
        quit = Quit
    }

    pub type alias Pov = { visibility = Occlusion.State, feet = Vec3.Vec3, heading = Float64, yaw = Float64, pitch = Float64, steps = Float64, walking = Bool }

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
        { visibility = Occlusion.initial(), motion = ThirdPerson.stateAt(feet, yaw), yaw = yaw, pitch = Res.walkOf(res)#pitchStartDeg * rad(), captured = false }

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
        sessionOf(w) |> Option.getWithDefault({ yaw = Stage.titleYaw(w#t) | standing(res, spawnOf(res), 0.12 * w#t + 2.2) })

    pub def povOf(res: Res.Res, w: World): Pov =
        let s = recOr(res, w);
        { visibility = s#visibility, feet = s#motion#body#feet, heading = s#motion#heading, yaw = s#yaw, pitch = s#pitch, steps = s#motion#groundDistance / Res.walkOf(res)#stride, walking = s#motion#moving }

    pub def feetOf(w: World): Option[Vec3.Vec3] = sessionOf(w) |> Option.map(s -> s#motion#body#feet)

    pub def isOnFloor(w: World): Bool =
        sessionOf(w) |> Option.map(s -> CharacterBody3d.isOnFloor(s#motion#body)) |> Option.getWithDefault(false)

    pub def yawOf(w: World): Float64 = sessionOf(w) |> Option.map(s -> s#yaw) |> Option.getWithDefault(0.0)

    pub def captureMouse(w: World): World = mapSession(s -> { captured = true | s }, w)

    pub def releaseMouse(w: World): World = mapSession(s -> { captured = false | s }, w)

    pub def isCaptured(w: World): Bool = sessionOf(w) |> Option.map(s -> s#captured) |> Option.getWithDefault(false)

    pub def wantsMouseCapture(w: World): Bool = isCaptured(w) and w#quit == Quit.Playing

    def walked(res: Res.Res, input: Input, dt: Float64, s: Session): Session =
        let wk = Res.walkOf(res);
        let yaw = s#yaw + input#turn * wk#turnDegPerSec * rad() * dt + input#look#x * wk#mouseDegPerPx * rad();
        let pitch = Num.clamp(wk#pitchMinDeg * rad(), wk#pitchMaxDeg * rad(), s#pitch + input#look#y * wk#mouseDegPerPx * rad());
        let axes = { forward = input#forward, strafe = input#strafe, jump = input#jump, yaw = yaw };
        let cfg = { body = CharacterBody3d.settings(wk#radius, wk#height), speed = wk#speed, turnRate = wk#turnRate | ThirdPerson.settings() };
        let motion = ThirdPerson.step(res#level#world, cfg, axes, dt, s#motion);
        let feet = motion#body#feet;
        let target = Vec3.v3(feet#x, feet#y + wk#targetHeight, feet#z);
        let visibility = Occlusion.step(res#level#objects, res#level#walls, target, yaw, pitch, wk#distance, dt, s#visibility);
        { visibility = visibility, motion = motion, yaw = yaw, pitch = pitch | s }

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

    /// 画面の UI（MenuView）で押した物を受ける。
    pub def press(res: Res.Res, p: Press, w: World): World = match p {
        case Press.Start   => captureMouse(begin(res, w))
        case Press.QuitYes => answerQuit(true, w)
        case Press.QuitNo  => answerQuit(false, w)
    }

    pub def isAskingQuit(w: World): Bool = w#quit == Quit.Asking

    pub def isQuitting(w: World): Bool = w#quit == Quit.Confirmed
}
