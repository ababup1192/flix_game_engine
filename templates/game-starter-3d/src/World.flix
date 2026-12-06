// World — 遊びの状態そのものと、次の状態を作る規則（すべて純粋）。
// Doc と、Doc・コードから作る物（広場の形と当たり・主人公の部品・後がけ）は Res が持ち、World は持たない。
// 画面は Screen の enum で分け、その画面だけが持つ値は payload に入れる。クリア・ポーズなどを足すときは case を足す。
// 向きの決まり: yaw・heading は 0 で +Z・増えると +X へ回る。pitch は正で見下ろす（engine のカメラと同じ）。
mod World {

    use fge::{CharacterBody3d, Num, Vec2, Vec3}

    /// このフレームの入力。forward・strafe・turn は -1 / 0 / +1、look は取り込み中のマウスの動き（px）。
    pub type alias Input = { forward = Float64, strafe = Float64, turn = Float64, look = Vec2.Vec2 }

    /// 終了の確認。Esc か窓の閉じるボタンで Asking、はいで Confirmed（Main の App.quitWhen がこれを見て閉じる）。
    pub enum Quit with Eq, ToString {
        case Playing
        case Asking
        case Confirmed
    }

    /// マウスで押せる物（View が描く木に ZStack.hit で積み、Controls が SortingLayer.pickFrom で引く）。
    pub enum Press with Eq, ToString {
        case QuitYes
        case QuitNo
    }

    /// どの画面か。
    pub enum Screen {
        case Title
        case Play(Session)
    }

    /// 遊んでいる間の中身。body = 足元と床の状態・yaw・pitch = カメラの向き・heading = 主人公の向き・
    /// steps = 歩いた歩数（手足の振りの位相）・captured = マウスを窓に取り込んでいるか。
    pub type alias SessionRec = {
        body = CharacterBody3d.Body,
        yaw = Float64,
        pitch = Float64,
        heading = Float64,
        steps = Float64,
        walking = Bool,
        captured = Bool
    }

    enum SessionOf(SessionRec)

    pub type alias Session = SessionOf

    /// 遊びの状態。t は積み上げた秒（瞬き・表紙のカメラの回りがこれを見る）。t と quit はどの画面でも使うので、Screen の外に置く。
    pub type alias World = {
        t = Float64,
        screen = Screen,
        quit = Quit
    }

    /// 描くのに要る見た目の姿（表紙では広場を回るカメラと立つ主人公）。
    pub type alias Pov = { feet = Vec3.Vec3, heading = Float64, yaw = Float64, pitch = Float64, steps = Float64, walking = Bool }

    // 盤の寸法（project.json の designWidth・designHeight と同じ値）。
    pub def designWidth(): Int32 = 480
    pub def designHeight(): Int32 = 300
    pub def width(): Float64 = Int32.toFloat64(designWidth())
    pub def height(): Float64 = Int32.toFloat64(designHeight())

    def rad(): Float64 = Num.pi() / 180.0

    /// ゲーム開始時の状態（表紙）。
    pub def initial(): World = { t = 0.0, screen = Screen.Title, quit = Quit.Playing }

    /// 立つ所（Doc の場所 start）。
    /// WhyNot: 場所が読めない時も動く既定の点を持つ — 無いと落ちる所に立って、Doc を直すまで何も見えない。
    def spawnOf(res: Res.Res): Vec3.Vec3 =
        Map.get("start", PlacesDoc.placesOf(res#places)) |> Option.map(p -> p#at) |> Option.getWithDefault(Vec3.v3(0.0, 0.6, -2.6))

    def standing(res: Res.Res, feet: Vec3.Vec3, yaw: Float64): SessionRec =
        { body = CharacterBody3d.bodyAt(feet), yaw = yaw, pitch = Res.walkOf(res)#pitchStartDeg * rad(), heading = yaw,
          steps = 0.0, walking = false, captured = false }

    /// 表紙から遊びへ進む（Doc の場所 start に立つ）。表紙以外ではそのまま。
    pub def begin(res: Res.Res, w: World): World = match w#screen {
        case Screen.Title   => { screen = Screen.Play(SessionOf.SessionOf(standing(res, spawnOf(res), 0.0))) | w }
        case Screen.Play(_) => w
    }

    /// 足元 feet に立って遊びを始める（yaw はカメラと主人公の向き）。
    pub def placeAt(res: Res.Res, feet: Vec3.Vec3, yaw: Float64, w: World): World =
        { screen = Screen.Play(SessionOf.SessionOf(standing(res, feet, yaw))) | w }

    pub def isTitle(w: World): Bool = match w#screen {
        case Screen.Title   => true
        case Screen.Play(_) => false
    }

    pub def screenName(w: World): String = match w#screen {
        case Screen.Title   => "Title"
        case Screen.Play(_) => "Play"
    }

    def sessionRec(session: Session): SessionRec = match session {
        case SessionOf.SessionOf(rec) => rec
    }

    /// 遊んでいる間の中身を f で替える（Play の外はそのまま）。
    def mapSession(f: SessionRec -> SessionRec, w: World): World = match w#screen {
        case Screen.Title         => w
        case Screen.Play(session) => { screen = Screen.Play(SessionOf.SessionOf(f(sessionRec(session)))) | w }
    }

    def recOr(res: Res.Res, w: World): SessionRec = match w#screen {
        case Screen.Title         => { yaw = 0.12 * w#t - 0.5, heading = 0.12 * w#t + 2.2 | standing(res, spawnOf(res), 0.0) }
        case Screen.Play(session) => sessionRec(session)
    }

    /// 見た目の姿（表紙では広場を回るカメラと立つ主人公）。
    pub def povOf(res: Res.Res, w: World): Pov =
        let s = recOr(res, w);
        { feet = s#body#feet, heading = s#heading, yaw = s#yaw, pitch = s#pitch, steps = s#steps, walking = s#walking }

    /// 主人公の足元（出ていない画面では None）。
    pub def feetOf(w: World): Option[Vec3.Vec3] = match w#screen {
        case Screen.Title         => None
        case Screen.Play(session) => Some(sessionRec(session)#body#feet)
    }

    pub def isOnFloor(w: World): Bool = match w#screen {
        case Screen.Title         => false
        case Screen.Play(session) => CharacterBody3d.isOnFloor(sessionRec(session)#body)
    }

    /// カメラの向き（flow の walk が前へ歩く向きに使う）。
    pub def yawOf(w: World): Float64 = match w#screen {
        case Screen.Title         => 0.0
        case Screen.Play(session) => sessionRec(session)#yaw
    }

    // ── マウスの取り込み（クリックで取り込み・Esc で放す） ──

    pub def captureMouse(w: World): World = mapSession(s -> { captured = true | s }, w)

    pub def releaseMouse(w: World): World = mapSession(s -> { captured = false | s }, w)

    pub def isCaptured(w: World): Bool = match w#screen {
        case Screen.Title         => false
        case Screen.Play(session) => sessionRec(session)#captured
    }

    /// 取り込みたいか（App.withMouseCapture が毎コマ読む）。確認の窓が出ている間は放す。
    pub def wantsMouseCapture(w: World): Bool = isCaptured(w) and w#quit == Quit.Playing

    // ── 歩き ──

    def bodySettings(wk: WalkDoc.Rec): CharacterBody3d.Settings = CharacterBody3d.settings(wk#radius, wk#height)

    /// 角度の差を -π..π へ。
    def wrapPi(a: Float64): Float64 = a - Num.tau() * Float64.floor((a + Num.pi()) / Num.tau())

    /// カメラを回してから、カメラの向きに合わせて歩く。壁と段と坂は engine の体（moveAndSlide）が受け持つ。
    /// 主人公の向きは歩く向きへ turnRate で回る（その場で振り向く）。
    def walked(res: Res.Res, input: Input, dt: Float64, s: SessionRec): SessionRec =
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

    /// 入力と経過時間から次の状態を作る。
    /// 終了の確認の窓が出ている間は動かない（時刻だけ進むので表紙のカメラや瞬きは流れ続ける）。
    pub def step(res: Res.Res, input: Input, dt: Float64, w: World): World =
        let advanced = { t = w#t + dt | w };
        if (w#quit != Quit.Playing) advanced
        else mapSession(s -> walked(res, input, dt, s), advanced)

    /// Esc・閉じるボタン: 確認の窓を出す。
    pub def askQuit(w: World): World =
        if (w#quit == Quit.Playing) { quit = Quit.Asking | w } else w

    /// 確認の窓への答え（yes なら終わる・no なら戻る）。窓が出ていないときは何もしない。
    pub def answerQuit(yes: Bool, w: World): World =
        if (w#quit != Quit.Asking) w
        else if (yes) { quit = Quit.Confirmed | w }
        else { quit = Quit.Playing | w }

    pub def isAskingQuit(w: World): Bool = w#quit == Quit.Asking

    pub def isQuitting(w: World): Bool = w#quit == Quit.Confirmed
}
