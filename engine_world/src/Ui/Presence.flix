// 出る・消える時の動き。濃さは常に 0 と 1 の間を動く。

pub mod Ui.Presence {

    use Ui.{Motion, MotionValue, Presence, PresenceSpec, PresenceValue}

    /// m の長さと曲がり方で、濃さだけを変える出方。
    pub def of(m: Motion): Presence =
        let MotionValue.MotionValue(motion) = m;
        PresenceValue.PresenceValue({ motion = motion, slide = { x = 0.0, y = 0.0 }, scaleFrom = 1.0, isReveal = false,
                                      delay = 0.0, stagger = None, isFromLast = false })

    /// Ui.Motion.standard() の濃さだけの出方。
    pub def standard(): Presence = of(Ui.Motion.standard())

    def mapped(f: PresenceSpec -> PresenceSpec, p: Presence): Presence =
        let PresenceValue.PresenceValue(spec) = p;
        PresenceValue.PresenceValue(f(spec))

    /// 出る時は最後の場所から v だけずれた所から来る。
    pub def withSlide(v: Vec2.Vec2, p: Presence): Presence = mapped(s -> {slide = v | s}, p)

    /// start 倍の大きさから、元の大きさへ。
    pub def withScale(start: Float64, p: Presence): Presence = mapped(s -> {scaleFrom = start | s}, p)

    /// 最後の大きさで並べて、上から切り開く。
    pub def withReveal(p: Presence): Presence = mapped(s -> {isReveal = true | s}, p)

    /// seconds 秒待ってから始める。
    pub def withDelay(seconds: Float64, p: Presence): Presence = mapped(s -> {delay = seconds | s}, p)

    /// 部品そのものは動かさず、直下の子を step 秒ずつ遅らせて出す。
    pub def withStagger(step: Float64, p: Presence): Presence = mapped(s -> {stagger = Some(step) | s}, p)

    /// withStagger の順を、最後の子からにする。
    pub def withStaggerFromLast(p: Presence): Presence = mapped(s -> {isFromLast = true | s}, p)
}
