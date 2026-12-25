// Ik3d — 3D の場面（Scene3d）の部品。座標の約束は scene3d/Scene3d.flix の頭。

/// 手足の先を決めた点へ届かせる関節の位置を求める（IK）。
/// 骨の向きは Quat.mul(Quat.rotationArc(今の骨の向き, 新しい骨の向き), 今の根からの向き)、姿勢へ入れるのは Skin3d.withWorldRotations（使用例はそこ）。
pub mod Ik3d {

    /// root = 根元（肩・股）/ target = 先を届かせたい点 / upper・lower = 上と下の骨の長さ（負は 0 と読む）/
    /// bend = 真ん中の関節（肘・膝）を出す向き。長さは問わない /
    /// maxExtension = 伸ばしてよい割合。1 でまっすぐまで。0.998 くらいにすると、伸び切る直前の膝の急な動きを抑える。
    /// 1 未満では、骨の長さの合計 × maxExtension より遠い点には届かない。
    /// 点と向きは全部同じ座標の有限の数で渡す。ジョイントに使う時は rootTransform を掛ける前の座標で、
    /// ワールドの目標は（インスタンスの行列 × rootTransform）の逆行列で写してから渡す。
    pub type alias TwoBone = { root = Vec3.Vec3, target = Vec3.Vec3, upper = Float64, lower = Float64, bend = Vec3.Vec3, maxExtension = Float64 }

    /// 真ん中の関節 mid と先 tip。骨の長さは必ず保つ。
    /// target が遠すぎればそちらへ伸ばせる所まで伸ばし、近すぎればその方向の届く一番近い所に先を置く。
    // WhyNot: しきい値を m の固定値にしない — cm 単位の模型や小さい生き物で形が変わる。
    pub def solveTwoBone(i: TwoBone): { mid = Vec3.Vec3, tip = Vec3.Vec3 } =
        let upper = Float64.max(0.0, i#upper);
        let lower = Float64.max(0.0, i#lower);
        let total = upper + lower;
        let gap = Vec3.sub(i#target, i#root);
        let far = Vec3.length(gap);
        let bend = Vec3.normalized(i#bend);
        let dir =
            if (far > 1.0e-9 * total and far > 0.0) Vec3.mul(gap, 1.0 / far)
            else if (Vec3.length(bend) > 0.5) Vec3.anyPerpendicular(bend)
            else Vec3.v3(0.0, -1.0, 0.0);
        let along = (a: Float64) -> Vec3.add(i#root, Vec3.mul(dir, a));
        if (upper <= 0.0 or lower <= 0.0) { mid = along(upper), tip = along(total) }
        else {
            let nearest = Float64.max(Float64.abs(upper - lower), 1.0e-6 * total);
            let d = Num.clamp(nearest, total * Float64.min(1.0, i#maxExtension), far);
            let c = Num.clamp(-1.0, 1.0, (upper * upper + d * d - lower * lower) / (2.0 * upper * d));
            let across = Vec3.sub(bend, Vec3.mul(dir, Vec3.dot(bend, dir)));
            let side = if (Vec3.length(across) > 1.0e-6) Vec3.normalized(across) else Vec3.anyPerpendicular(dir);
            { mid = Vec3.add(along(upper * c), Vec3.mul(side, upper * Num.sqrt(1.0 - c * c))), tip = along(d) }
        }
}
