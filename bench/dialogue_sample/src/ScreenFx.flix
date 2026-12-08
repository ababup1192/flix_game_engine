// ScreenFx — 背景の入れ替え（2 つの鍵と進み）と画面の揺れ。engine の Transition.Progress と CameraRig の揺れを World の欄 fx へ繋ぐだけ。
// 描くコードは持たない（view が返す値をゲームが色・位置にする）。
mod ScreenFx {

    use fge::{CameraRig, Transition, Vec2}

    pub type alias State = { bg = String, bgFrom = String, fade = Transition.Progress, trauma = Float64, fxClock = Float64 }

    pub def empty(bg: String): State = { bg = bg, bgFrom = bg, fade = Transition.start(0.0), trauma = 0.0, fxClock = 0.0 }

    def shake(): CameraRig.ShakeSpec = { maxOffset = 8.0, freq = 18.0, decayPerSecond = 1.6 }

    /// 背景を入れ替える（seconds が 0 以下なら一瞬）。
    pub def setBg(key: String, seconds: Float64, w: { fx = State | r }): { fx = State | r } =
        { fx = { bgFrom = w#fx#bg, bg = key, fade = Transition.start(seconds) | w#fx } | w }

    pub def tick(dt: Float64, w: { fx = State | r }): { fx = State | r } =
        let s = w#fx;
        let shaken = CameraRig.tick(dt, shake(), s);
        { fx = { fade = Transition.advance(dt, s#fade), trauma = shaken#trauma, fxClock = shaken#fxClock | s } | w }

    pub def addShake(amount: Float64, w: { fx = State | r }): { fx = State | r } =
        { fx = CameraRig.addTrauma(amount, w#fx) | w }

    /// 描く元: 前後の鍵・混ぜ具合 0〜1・揺れの px。
    pub def view(w: { fx = State | r }): { prev = String, next = String, mix = Float64, offset = Vec2.Vec2 } =
        { prev = w#fx#bgFrom, next = w#fx#bg, mix = Transition.tOf(w#fx#fade), offset = CameraRig.shakeOffset(shake(), w#fx) }
}
