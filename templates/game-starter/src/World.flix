// World — 遊びの状態そのものと、次の状態を作る規則（すべて純粋）。
// Doc と Doc から作る物（仕上げたドット絵・アトラス）は Res が持ち、World は持たない。
// 画面は Screen の enum で分け、その画面だけが持つ値は payload に入れる。表紙・クリアなどを足すときは case を足す。
mod World {

    use fge::{Num, PxSprite, Vec2}

    /// このフレームの入力（横・縦の軸値。-1 / 0 / +1）。
    pub type alias Axis = { x = Float64, y = Float64 }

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

    /// 遊んでいる間の中身（主人公の中心の位置）。
    pub type alias SessionRec = {
        x = Float64,
        y = Float64
    }

    enum SessionOf(SessionRec)

    pub type alias Session = SessionOf

    /// 遊びの状態。t は積み上げた秒（空の流れ・塵・待ち姿の揺れがこれを見る）。
    /// t と quit はどの画面でも使うので、Screen の外に置く。
    pub type alias World = {
        t = Float64,
        screen = Screen,
        quit = Quit
    }

    // 盤の寸法（project.json の designWidth・designHeight と同じ値）。
    pub def designWidth(): Int32 = 480
    pub def designHeight(): Int32 = 300
    pub def width(): Float64 = Int32.toFloat64(designWidth())
    pub def height(): Float64 = Int32.toFloat64(designHeight())

    /// ドット絵を何倍の大きさで描くか（1 セル = 何 px か）。
    pub def spriteScale(): Int32 = 2

    /// 主人公の速さ（px/秒）。
    def heroSpeed(): Float64 = 120.0

    /// 主人公の大きさ = 絵の大きさ。
    /// WhyNot: 固定値にしない。絵だけ大きくして当たりが古いまま、という食い違いが出る。絵がまだ読めていないときだけ 16×16。
    pub def heroBox(res: Res.Res): Vec2.Vec2 =
        PxSprite.sizeOf(res#sprites, "hero", "idle", spriteScale())
            |> Option.getWithDefault({ x = 16.0, y = 16.0 })

    pub def spritePath(): String = "assets/mygame.sprite.json"

    pub def shaderPath(): String = "assets/mygame.shader.json"

    /// ゲーム開始時の状態（表紙）。
    pub def initial(): World =
        { t = 0.0, screen = Screen.Title, quit = Quit.Playing }

    /// 表紙から遊びへ進む（主人公は画面の真ん中）。表紙以外ではそのまま。
    pub def begin(w: World): World = match w#screen {
        case Screen.Title   => { screen = Screen.Play(SessionOf.SessionOf({ x = width() / 2.0, y = height() / 2.0 })) | w }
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

    def sessionRec(session: Session): SessionRec = match session {
        case SessionOf.SessionOf(rec) => rec
    }

    def mapSessionRec(f: SessionRec -> SessionRec, session: Session): Session = SessionOf.SessionOf(f(sessionRec(session)))

    /// 遊んでいる間の中身を f で替える（Play の外はそのまま）。
    def mapSession(f: SessionRec -> SessionRec, w: World): World = match w#screen {
        case Screen.Title         => w
        case Screen.Play(session) => { screen = Screen.Play(mapSessionRec(f, session)) | w }
    }

    /// 主人公の中心（主人公が出ていない画面では None）。
    pub def heroAt(w: World): Option[Vec2.Vec2] = match w#screen {
        case Screen.Title         => None
        case Screen.Play(session) => Some({ x = sessionRec(session)#x, y = sessionRec(session)#y })
    }

    /// 中心を p に置く（盤の外は内へ寄せる）。
    def place(box: Vec2.Vec2, p: Vec2.Vec2): SessionRec =
        { x = Num.clamp(box#x / 2.0, width() - box#x / 2.0, p#x),
          y = Num.clamp(box#y / 2.0, height() - box#y / 2.0, p#y) }

    /// 主人公の中心を p に置いて遊びを始める（盤の外は内へ寄せる）。
    pub def placeHero(res: Res.Res, p: Vec2.Vec2, w: World): World =
        let q = place(heroBox(res), p);
        mapSession(_ -> q, begin(w))

    /// 入力と経過時間から次の状態を作る。
    /// 終了の確認の窓が出ている間は動かない（時刻だけ進むので空や塵は流れ続ける）。
    pub def step(res: Res.Res, input: Axis, dt: Float64, w: World): World =
        let advanced = { t = w#t + dt | w };
        if (w#quit != Quit.Playing) advanced
        else mapSession(rec -> place(heroBox(res), { x = rec#x + input#x * heroSpeed() * dt, y = rec#y + input#y * heroSpeed() * dt }), advanced)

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
