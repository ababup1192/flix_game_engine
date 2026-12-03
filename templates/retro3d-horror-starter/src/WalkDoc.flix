// WalkDoc — walk.kind.json（歩きの手触り）の宣言ドキュメント層。
// 歩く速さと走る速さ・向きを変える速さ・見上げ見下ろしの速さと限り・目の高さ・体の大きさ・頭の揺れ・部屋の名前の字幕の決まり・終了の確認の文言・しばらく操作しないと出る操作方法の表示。
// 歩き方の規則（壁で滑る・坂を上る）はコード（World と engine の CharacterBody3d）。
// 欄の鍵・JSON の形・範囲・見出しは spec() の 1 行ずつ。assets/walk.schema.json は spec() から書く（TestDocs が照らす）。
// fail-open — 読めない・壊れているときは既定値へ落とす。
mod WalkDoc {
    use fge::{DocField, DocSpec}

    /// 操作方法の表示を置く画面の隅。
    pub enum Corner with Eq {
        case TopLeft
        case TopRight
        case BottomLeft
        case BottomRight
    }

    /// 操作方法の表示。wait = 何も操作しない秒がこれだけ続いたら出す・fade = 出る・消える秒・alpha = 濃さ（「話す」の印の濃さに掛ける）・
    /// corner = 置く隅・margin = 画面の縁からの間（design px）・touchLines = 指の端末で出す行（仮想パッドの説明）。
    pub type alias Hint = { wait = Float64, fade = Float64, alpha = Float64, corner = Corner, margin = Float64, touchLines = List[String] }

    pub type alias Rec = {
        speed = Float64,
        backSpeed = Float64,
        dashSpeed = Float64,
        dashStride = Float64,
        turnDegPerSec = Float64,
        mouseDegPerPx = Float64,
        pitchDegPerSec = Float64,
        pitchLimitDeg = Float64,
        eyeHeight = Float64,
        radius = Float64,
        height = Float64,
        bob = Float64,
        stride = Float64,
        signReach = Float64,
        captionAngleDeg = Float64,
        captionDelay = Float64,
        captionFade = Float64,
        captionSize = Float64,
        captionOn = Bool,
        quitPrompt = String,
        hint = Hint
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    pub def path(): String = "assets/walk.kind.json"

    /// コード側の既定値（assets/walk.kind.json と同じ値から出発する）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        ({ speed = 1.3, backSpeed = 0.8, dashSpeed = 2.4, dashStride = 0.9, turnDegPerSec = 80.0, mouseDegPerPx = 0.15, pitchDegPerSec = 60.0, pitchLimitDeg = 60.0,
                  eyeHeight = 1.5, radius = 0.25, height = 1.6, bob = 0.025, stride = 0.7, signReach = 4.0, captionAngleDeg = 35.0, captionDelay = 0.25, captionFade = 0.3, captionSize = 20.0, captionOn = false,
                  quitPrompt = "やめますか  Enter: はい / Esc: いいえ",
                  hint = { wait = 7.0, fade = 0.4, alpha = 0.8, corner = Corner.BottomLeft, margin = 6.0,
                           touchLines = "移動・向き　十字キー" :: "走る　「走る」を押したまま" :: "調べる　「調べる」" :: "持ち物　「持ち物」" :: "地図　「地図」" :: Nil } })

    /// 欄の宣言（schema の並びもこの順）。
    pub def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("walk", List#{
            DocField.float("speed", r -> r#speed, (v, r) -> { speed = v | r }) |> DocField.range(0.3, 4.0) |> DocField.label("前へ歩く速さ（m/秒）"),
            DocField.float("backSpeed", r -> r#backSpeed, (v, r) -> { backSpeed = v | r }) |> DocField.range(0.2, 3.0) |> DocField.label("後ろへ下がる速さ（m/秒）"),
            DocField.float("dashSpeed", r -> r#dashSpeed, (v, r) -> { dashSpeed = v | r }) |> DocField.range(0.5, 6.0) |> DocField.label("走る速さ（m/秒・前へ進む間だけ）"),
            DocField.float("dashStride", r -> r#dashStride, (v, r) -> { dashStride = v | r }) |> DocField.range(0.3, 2.0) |> DocField.label("走る時の 1 歩の長さ（m・足音の間隔）"),
            DocField.float("turnDegPerSec", r -> r#turnDegPerSec, (v, r) -> { turnDegPerSec = v | r }) |> DocField.range(20.0, 240.0) |> DocField.label("キーで向きを変える速さ（度/秒）"),
            DocField.float("mouseDegPerPx", r -> r#mouseDegPerPx, (v, r) -> { mouseDegPerPx = v | r }) |> DocField.range(0.02, 1.0) |> DocField.label("マウス 1 px で回る角（度）"),
            DocField.float("pitchDegPerSec", r -> r#pitchDegPerSec, (v, r) -> { pitchDegPerSec = v | r }) |> DocField.range(10.0, 240.0) |> DocField.label("キーで見上げ見下ろす速さ（度/秒）"),
            DocField.float("pitchLimitDeg", r -> r#pitchLimitDeg, (v, r) -> { pitchLimitDeg = v | r }) |> DocField.range(10.0, 85.0) |> DocField.label("見上げ見下ろしの限り（度）"),
            DocField.float("eyeHeight", r -> r#eyeHeight, (v, r) -> { eyeHeight = v | r }) |> DocField.range(1.0, 1.8) |> DocField.label("目の高さ（m）"),
            DocField.float("radius", r -> r#radius, (v, r) -> { radius = v | r }) |> DocField.range(0.1, 0.5) |> DocField.label("体の半径（m）"),
            DocField.float("height", r -> r#height, (v, r) -> { height = v | r }) |> DocField.range(1.0, 1.9) |> DocField.label("体の高さ（m）"),
            DocField.float("bob", r -> r#bob, (v, r) -> { bob = v | r }) |> DocField.range(0.0, 0.1) |> DocField.label("歩く時の頭の上下（m）"),
            DocField.float("stride", r -> r#stride, (v, r) -> { stride = v | r }) |> DocField.range(0.3, 1.5) |> DocField.label("1 歩の長さ（m）"),
            DocField.float("signReach", r -> r#signReach, (v, r) -> { signReach = v | r }) |> DocField.range(0.5, 10.0) |> DocField.label("廊下から部屋の名前を出すプレートまでの距離（m）"),
            DocField.float("captionAngleDeg", r -> r#captionAngleDeg, (v, r) -> { captionAngleDeg = v | r }) |> DocField.range(5.0, 90.0) |> DocField.label("視線の正面から何度以内のプレートを見ていることにするか"),
            DocField.float("captionDelay", r -> r#captionDelay, (v, r) -> { captionDelay = v | r }) |> DocField.range(0.0, 2.0) |> DocField.label("字幕を替えるまでの間（秒）"),
            DocField.float("captionFade", r -> r#captionFade, (v, r) -> { captionFade = v | r }) |> DocField.range(0.05, 2.0) |> DocField.label("字幕が出る・消える秒"),
            DocField.float("captionSize", r -> r#captionSize, (v, r) -> { captionSize = v | r }) |> DocField.range(10.0, 40.0) |> DocField.label("字幕の字の大きさ（px）"),
            DocField.bool("captionOn", r -> r#captionOn, (v, r) -> { captionOn = v | r }) |> DocField.label("部屋の名前の字幕を出す"),
            DocField.text("quitPrompt", r -> r#quitPrompt, (v, r) -> { quitPrompt = v | r }) |> DocField.label("終了の確認の文言"),
            DocField.float("hintWait", r -> r#hint#wait, (v, r) -> { hint = { wait = v | r#hint } | r }) |> DocField.range(1.0, 30.0) |> DocField.label("何も操作しないで操作方法を出すまでの秒") |> DocField.group("操作方法の表示"),
            DocField.float("hintFade", r -> r#hint#fade, (v, r) -> { hint = { fade = v | r#hint } | r }) |> DocField.range(0.05, 2.0) |> DocField.label("操作方法が出る・消える秒") |> DocField.group("操作方法の表示"),
            DocField.float("hintAlpha", r -> r#hint#alpha, (v, r) -> { hint = { alpha = v | r#hint } | r }) |> DocField.range(0.0, 1.0) |> DocField.label("操作方法の濃さ") |> DocField.group("操作方法の表示"),
            DocField.choice("hintCorner", r -> r#hint#corner, (v, r) -> { hint = { corner = v | r#hint } | r }, cornerName, List#{ Corner.TopLeft, Corner.TopRight, Corner.BottomLeft, Corner.BottomRight }) |> DocField.label("操作方法を置く隅") |> DocField.group("操作方法の表示"),
            DocField.float("hintMargin", r -> r#hint#margin, (v, r) -> { hint = { margin = v | r#hint } | r }) |> DocField.range(0.0, 40.0) |> DocField.label("画面の縁からの間（px）") |> DocField.group("操作方法の表示"),
            DocField.textList("hintTouchLines", r -> r#hint#touchLines, (v, r) -> { hint = { touchLines = v | r#hint } | r }) |> DocField.label("スマホで出す行（仮想パッドの説明）") |> DocField.group("操作方法の表示")
        })

    def cornerName(c: Corner): String = match c {
        case Corner.TopLeft     => "TopLeft"
        case Corner.TopRight    => "TopRight"
        case Corner.BottomLeft  => "BottomLeft"
        case Corner.BottomRight => "BottomRight"
    }

    /// path の Doc を読む。無い・壊れているときは既定値で続ける（読めない欄は 1 行言う）。
    pub def load(p: String): Doc \ Fs.FileRead = Doc.Doc(DocSpec.loadOr(spec(), defaultRec(), p))
}
