// RootMotion — 3D の場面（Scene3d）の部品。座標の約束は scene3d/Scene3d.flix の頭。

/// クリップが体を運ぶ道のり（前転・踏み込み・歩きの前進）。床の上の移動と、+Y の回りの向きだけを持つ。
/// 体を動かすのはゲーム: between で 1 コマぶんの移動を取り、worldOffset を dt で割った速さを体へ渡し、向きに yaw を足す。壁に当たれば体だけが止まる。
// WhyNot: 高さを持たない — CharacterBody3d.moveAndSlide は motion の y を使わないので、姿勢から抜くと跳ぶ高さが消える。
pub mod RootMotion {

    /// 移動の差。side = 右（m）・forward = 前（m）は区間の始めに向いていた方から見た長さ。yaw = 向きの変化（ラジアン。heading と同じ回り）。
    pub type alias Delta = { side = Float64, forward = Float64, yaw = Float64 }

    /// 道のりの 1 点。クリップの始めの向きから見た位置（m）と向き。yaw は折り返さず続きの値。
    pub type alias Key = { time = Float64, side = Float64, forward = Float64, yaw = Float64 }

    type alias MotionRec = { duration = Float64, keys = Vector[Key] }

    enum MotionData { case MotionData(MotionRec) }

    pub type alias RootMotion = MotionData

    /// 最後のキーがクリップの長さを超えていても許す幅（秒）。
    // WhyNot: 0 にしない — glb の時刻は float32 なので、同じ長さでも倍精度のキーと食い違う。
    def slack(): Float64 = 0.001

    /// duration = 姿勢のクリップの長さ（AnimationClip3d.duration(clip)）。keys の time は 0 以上で増える順。最後の time が 0.001 秒以内で超える分は duration に丸める。
    /// Err: duration が正でない・keys が空・増える順でない・範囲の外・有限でない値。
    pub def make(spec: { duration = Float64, keys = Vector[Key] }): Result[String, RootMotion] =
        let duration = spec#duration;
        let count = Vector.length(spec#keys);
        let finite = (k: Key) -> Float64.isFinite(k#time) and Float64.isFinite(k#side) and Float64.isFinite(k#forward) and Float64.isFinite(k#yaw);
        let keys = spec#keys |> Vector.map(k -> if (k#time > duration and k#time <= duration + slack()) { time = duration | k } else k);
        if (not (Float64.isFinite(duration) and duration > 0.0)) Err("RootMotion: duration が正の数でない（${duration}）")
        else if (count == 0) Err("RootMotion: keys が空")
        else if (not Vector.forAll(finite, keys)) Err("RootMotion: 有限でない値がある")
        else if (not Vector.forAll(k -> k#time >= 0.0 and k#time <= duration, keys)) Err("RootMotion: time が 0 以上 ${duration} 以下でない")
        else if (not (Vector.range(1, count) |> Vector.forAll(i -> Vector.get(i - 1, keys)#time < Vector.get(i, keys)#time))) Err("RootMotion: time が増える順でない")
        else Ok(MotionData.MotionData({ duration = duration, keys = keys }))

    pub def zero(): Delta = { side = 0.0, forward = 0.0, yaw = 0.0 }

    /// 時刻 t0 から t1 までの移動。loop が真なら、終わりをまたいだ分も何ループでも続けて数える（t1 は折り返さずに渡す）。偽なら範囲の外は端で止まる。
    /// t1 が t0 より前・有限でない時刻は zero。区間を分けて compose しても同じ移動になる。
    pub def between(m: RootMotion, t0: Float64, t1: Float64, loop: Bool): Delta =
        let MotionData.MotionData(r) = m;
        if (not (Float64.isFinite(t0) and Float64.isFinite(t1) and t1 > t0)) zero()
        else if (not loop) difference(poseAt(r, t0), poseAt(r, t1))
        else {
            let loop0 = Float64.floor(t0 / r#duration);
            let loop1 = Float64.floor(t1 / r#duration);
            let start = poseAt(r, t0 - loop0 * r#duration);
            let end = poseAt(r, t1 - loop1 * r#duration);
            if (loop1 <= loop0) difference(start, end)
            else {
                let origin = poseAt(r, 0.0);
                let last = poseAt(r, r#duration);
                let whole = difference(origin, last);
                let loops = Float64.tryToInt32(loop1 - loop0 - 1.0) |> Option.getWithDefault(Int32.maxValue());
                compose(compose(difference(start, last), repeated(loops, whole)), difference(origin, end))
            }
        }

    /// d を count 回続けた移動。
    // WhyNot: 1 回ずつ重ねない — 長く止まっていた後の 1 回で、ループの数だけ回る。
    def repeated(count: Int32, d: Delta): Delta =
        if (count <= 0) zero()
        else {
            let half = repeated(count / 2, d);
            let twice = compose(half, half);
            if (Int32.modulo(count, 2) == 0) twice else compose(twice, d)
        }

    /// クリップの始めから見た t 秒の位置と向き。最初のキーより前・最後のキーより後は端の値。
    def poseAt(r: MotionRec, t: Float64): Delta =
        let last = Vector.length(r#keys) - 1;
        let deltaOf = (k: Key) -> { side = k#side, forward = k#forward, yaw = k#yaw };
        if (t <= Vector.get(0, r#keys)#time) deltaOf(Vector.get(0, r#keys))
        else if (t >= Vector.get(last, r#keys)#time) deltaOf(Vector.get(last, r#keys))
        else {
            let i = searchKey(r#keys, t, 0, last);
            let a = Vector.get(i, r#keys);
            let b = Vector.get(i + 1, r#keys);
            blend(deltaOf(a), deltaOf(b), (t - a#time) / (b#time - a#time))
        }

    // keys[low]#time <= t < keys[high]#time を保ったまま狭める。
    def searchKey(keys: Vector[Key], t: Float64, low: Int32, high: Int32): Int32 =
        if (high - low <= 1) low
        else {
            let mid = (low + high) / 2;
            if (Vector.get(mid, keys)#time <= t) searchKey(keys, t, mid, high) else searchKey(keys, t, low, mid)
        }

    /// a の位置と向きから見た b。
    def difference(a: Delta, b: Delta): Delta =
        let (side, forward) = turned(0.0 - a#yaw, b#side - a#side, b#forward - a#forward);
        { side = side, forward = forward, yaw = b#yaw - a#yaw }

    /// 右 side・前 forward の移動を yaw だけ回した物。
    // WhyNot: Num.sin にしない — 移動は当たり判定へ入るので、JVM と wasm でビットが分かれる。
    def turned(yaw: Float64, side: Float64, forward: Float64): (Float64, Float64) =
        let c = PortableMath.cos(yaw);
        let s = PortableMath.sin(yaw);
        (side * c + forward * s, forward * c - side * s)

    /// first で動いた後に second で動いた移動。
    pub def compose(first: Delta, second: Delta): Delta =
        let (side, forward) = turned(first#yaw, second#side, second#forward);
        { side = first#side + side, forward = first#forward + forward, yaw = first#yaw + second#yaw }

    /// 2 つの移動を混ぜる（t = 0 で a・1 で b）。立ちとの混合は a に zero() を渡す。
    /// t は 0〜1 に収める（NaN は 0）。Pose3d.blend は収めないので、同じ t を使うなら先に収めて両方へ渡す。
    /// 曲がる移動とまっすぐな移動を混ぜた時は、コマの刻みで合計が少し変わる。
    pub def blend(a: Delta, b: Delta, t: Float64): Delta =
        let k = if (Float64.isNan(t)) 0.0 else Num.clamp01(t);
        { side = a#side + (b#side - a#side) * k, forward = a#forward + (b#forward - a#forward) * k, yaw = a#yaw + (b#yaw - a#yaw) * k }

    /// 体の大きさを k 倍にした時の移動（長さだけが k 倍。向きの変化はそのまま）。有限でない k は 0。
    pub def scaled(k: Float64, d: Delta): Delta =
        let size = if (Float64.isFinite(k)) k else 0.0;
        { side = d#side * size, forward = d#forward * size | d }

    /// 向き heading の体が d だけ動く、ワールドの移動（y は 0）。heading は 0 で +Z・π/2 で +X（ラジアン）。動いた後の向きは heading + d#yaw。
    pub def worldOffset(heading: Float64, d: Delta): Vec3.Vec3 =
        let (x, z) = turned(heading, d#side, d#forward);
        Vec3.v3(x, 0.0, z)
}
