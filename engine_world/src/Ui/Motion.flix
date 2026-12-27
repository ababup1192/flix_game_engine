// 動きの長さと曲がり方。

pub mod Ui.Motion {

    use Ui.{Motion, MotionSpec, MotionValue, Timing}

    def of(spec: MotionSpec): Motion = MotionValue.MotionValue(spec)

    def mapped(f: MotionSpec -> MotionSpec, m: Motion): Motion =
        let MotionValue.MotionValue(spec) = m;
        of(f(spec))

    def base(seconds: Float64, timing: Timing): MotionSpec =
        { seconds = seconds, timing = timing, arc = 0.0, swapAt = 0.0, isScaled = true, target = 0, isFixed = false }

    pub def ease(seconds: Float64, curve: Curve.Ease): Motion = of(base(seconds, Timing.Eased(curve)))

    /// (時刻の割合, 進み) の列。最初が (0, 0)・最後が (1, 1) で時刻の順。違えば直して 1 回知らせる。
    pub def keyframes(seconds: Float64, points: List[(Float64, Float64)]): Motion =
        let sorted = Sort.sortStableBy(fst, points) |> List.filter(p -> fst(p) > 0.0 and fst(p) < 1.0);
        let fixed = (0.0, 0.0) :: List.append(sorted, (1.0, 1.0) :: Nil);
        of({ isFixed = not isSamePoints(fixed, points) | base(seconds, Timing.Keys(fixed)) })

    def isSamePoints(a: List[(Float64, Float64)], b: List[(Float64, Float64)]): Bool =
        match (a, b) {
            case (Nil, Nil) => true
            case (x :: xs, y :: ys) => fst(x) == fst(y) and snd(x) == snd(y) and isSamePoints(xs, ys)
            case _ => false
        }

    /// 0.2 秒・OutCubic。
    pub def standard(): Motion = ease(0.2, Curve.Ease.OutCubic)

    /// 途中で height px だけ上へ弧を描く。
    pub def withArc(height: Float64, m: Motion): Motion = mapped(s -> {arc = height | s}, m)

    /// 進みが progress になるまで前の絵を描く。
    pub def withSwapAt(progress: Float64, m: Motion): Motion = mapped(s -> {swapAt = progress | s}, m)

    /// 大きさは変えず、場所だけを動かす（字の部品向け）。
    pub def withoutScale(m: Motion): Motion = mapped(s -> {isScaled = false | s}, m)

    /// 置き場所が同じでも、番号が替われば動く。
    pub def withTarget(id: Int32, m: Motion): Motion = mapped(s -> {target = id | s}, m)
}
