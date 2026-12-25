// Ik3d.solveTwoBone と、根からの向きで姿勢を直す Skin3d の口
mod TestIk3d {

    def near(p: Vec3.Vec3, q: Vec3.Vec3): Bool = Vec3.length(Vec3.sub(p, q)) < 1.0e-9

    def leg(target: Vec3.Vec3): Ik3d.TwoBone =
        { root = Vec3.v3(0.2, 1.0, -0.1), target = target, upper = 0.5, lower = 0.4, bend = Vec3.v3(0.0, 0.0, 3.0), maxExtension = 1.0 }

    /// 骨の長さが、渡した長さのまま
    def keepsLengths(i: Ik3d.TwoBone): Bool =
        let r = Ik3d.solveTwoBone(i);
        Float64.abs(Vec3.length(Vec3.sub(r#mid, i#root)) - Float64.max(0.0, i#upper)) < 1.0e-9
            and Float64.abs(Vec3.length(Vec3.sub(r#tip, r#mid)) - Float64.max(0.0, i#lower)) < 1.0e-9

    @Test
    def testReachesTheTarget(): Unit \ Assert =
        let i = leg(Vec3.v3(0.3, 0.4, 0.1));
        Assert.assertTrue(near(Ik3d.solveTwoBone(i)#tip, i#target) and keepsLengths(i))

    /// 膝は bend の側へ出る
    @Test
    def testBendsTowardTheGivenSide(): Unit \ Assert =
        let front = leg(Vec3.v3(0.2, 0.4, -0.1));
        let back = { bend = Vec3.v3(0.0, 0.0, -1.0) | front };
        Assert.assertTrue(Ik3d.solveTwoBone(front)#mid#z > -0.1 and Ik3d.solveTwoBone(back)#mid#z < -0.1)

    /// 遠すぎる時は、その方向へまっすぐ伸ばす
    @Test
    def testTooFarStretchesTowardTheTarget(): Unit \ Assert =
        let i = leg(Vec3.v3(0.2, -5.0, -0.1));
        Assert.assertTrue(near(Ik3d.solveTwoBone(i)#tip, Vec3.v3(0.2, 0.1, -0.1)) and keepsLengths(i))

    /// 近すぎる時は、その方向の届く一番近い所（長さの差の 0.1）
    @Test
    def testTooNearStopsAtTheShortestReach(): Unit \ Assert =
        let i = leg(Vec3.v3(0.2, 0.96, -0.1));
        Assert.assertTrue(near(Ik3d.solveTwoBone(i)#tip, Vec3.v3(0.2, 0.9, -0.1)) and keepsLengths(i))

    /// maxExtension は伸ばす長さの割合。1 より大きければ 1・0 以下でも骨の長さは変わらない
    @Test
    def testMaxExtensionLimitsTheReach(): Unit \ Assert =
        let far = k -> { maxExtension = k | leg(Vec3.v3(0.2, -5.0, -0.1)) };
        let reach = k -> 1.0 - Ik3d.solveTwoBone(far(k))#tip#y;
        Assert.assertTrue(Float64.abs(reach(0.9) - 0.81) < 1.0e-9 and Float64.abs(reach(2.0) - 0.9) < 1.0e-9 and keepsLengths(far(0.0)) and keepsLengths(far(-1.0)))

    /// 向きが決まらない入力でも、骨の長さを保つ（NaN にならない）
    @Test
    def testDegenerateInputsKeepLengths(): Unit \ Assert =
        let base = leg(Vec3.v3(0.2, 0.4, -0.1));
        let cases =
            { target = base#root | base } :: { target = base#root, upper = 0.4 | base } :: { target = base#root, bend = Vec3.zero() | base } ::
            { bend = Vec3.zero() | base } :: { bend = Vec3.v3(0.0, -1.0, 0.0) | base } :: { bend = Vec3.v3(1.0e-9, 1.0, 0.0) | base } ::
            { upper = 0.0 | base } :: { lower = 0.0 | base } :: { upper = -1.0, lower = 0.0 | base } :: Nil;
        Assert.assertEq(expected = 0, cases |> List.count(i -> not keepsLengths(i)))

    /// 上か下の骨の長さが 0 なら、もう片方が target の方を向く
    @Test
    def testZeroLengthBonePointsAtTheTarget(): Unit \ Assert =
        let base = leg(Vec3.v3(0.2, 0.4, -0.1));
        let noUpper = Ik3d.solveTwoBone({ upper = 0.0 | base });
        let noLower = Ik3d.solveTwoBone({ lower = 0.0 | base });
        Assert.assertTrue(near(noUpper#mid, base#root) and near(noUpper#tip, Vec3.v3(0.2, 0.6, -0.1))
            and near(noLower#mid, Vec3.v3(0.2, 0.5, -0.1)) and near(noLower#tip, noLower#mid))

    /// target が根元と重なる時、先は bend に垂直な方へ出る。bend も 0 なら真下（−Y）
    @Test
    def testTargetAtTheRootPicksADirection(): Unit \ Assert =
        let base = leg(leg(Vec3.zero())#root);
        let tip = Vec3.sub(Ik3d.solveTwoBone(base)#tip, base#root);
        let down = Ik3d.solveTwoBone({ bend = Vec3.zero() | base });
        Assert.assertTrue(Float64.abs(Vec3.dot(tip, base#bend)) < 1.0e-9 and near(down#tip, Vec3.v3(0.2, 0.9, -0.1)))

    /// 大きさを変えても同じ形
    @Test
    def testScalesWithTheBones(): Unit \ Assert =
        let i = leg(Vec3.v3(0.3, 0.4, 0.1));
        let big = { root = Vec3.mul(i#root, 100.0), target = Vec3.mul(i#target, 100.0), upper = 50.0, lower = 40.0 | i };
        Assert.assertTrue(Vec3.length(Vec3.sub(Vec3.mul(Ik3d.solveTwoBone(i)#mid, 100.0), Ik3d.solveTwoBone(big)#mid)) < 1.0e-9)

    // ── Skin3d ──

    /// 腰 → 腿 → すね → 足首 → つま先。どの骨も少し回っている。
    def parents(): Vector[Int32] = Vector#{ -1, 0, 1, 2, 3 }

    def pose(t: Vec3.Vec3, axis: Vec3.Vec3, angle: Float64): Skin3d.JointPose =
        { translation = t, rotation = Quat.fromAxisAngle(axis, angle), scale = Vec3.one() }

    def local(): Vector[Skin3d.JointPose] = Vector#{
        pose(Vec3.v3(0.0, 1.0, 0.0), Vec3.v3(0.0, 1.0, 0.0), 0.7), pose(Vec3.v3(0.1, -0.05, 0.0), Vec3.v3(1.0, 0.2, 0.0), -0.4),
        pose(Vec3.v3(0.0, -0.45, 0.02), Vec3.v3(1.0, 0.0, 0.3), 0.6), pose(Vec3.v3(0.0, -0.4, 0.0), Vec3.v3(0.0, 0.0, 1.0), 0.2),
        pose(Vec3.v3(0.0, 0.0, 0.1), Vec3.v3(1.0, 0.0, 0.0), 0.1) }

    def turnNear(a: Quat.Quat, b: Quat.Quat): Bool =
        List#{Vec3.v3(1.0, 0.0, 0.0), Vec3.v3(0.0, 1.0, 0.0)} |> List.forAll(v -> near(Quat.rotate(a, v), Quat.rotate(b, v)))

    def poseNear(a: Vector[Skin3d.JointPose], b: Vector[Skin3d.JointPose]): Bool =
        Vector.length(a) == Vector.length(b) and (Vector.zip(a, b) |> Vector.forAll(p -> turnNear(fst(p)#rotation, snd(p)#rotation)
            and near(fst(p)#translation, snd(p)#translation) and near(fst(p)#scale, snd(p)#scale)))

    /// 番号 joint の骨だけに向き q
    def only(joint: Int32, q: Quat.Quat): Int32 -> Option[Quat.Quat] = i -> if (i == joint) Some(q) else None

    /// 向きを取り出して全部戻すと、元の姿勢
    @Test
    def testWorldRotationsRoundTrip(): Unit \ Assert =
        let turns = Skin3d.jointWorldRotations(parents(), local());
        Assert.assertTrue(poseNear(Skin3d.withWorldRotations(parents(), i -> Vector.nth(i, turns), local()), local()))

    /// 何も指定しなければ、元の姿勢
    @Test
    def testNoRotationsKeepsThePose(): Unit \ Assert =
        Assert.assertTrue(poseNear(Skin3d.withWorldRotations(parents(), _ -> None, local()), local()))

    /// 指定した骨はその向きになり、子は局所の回転のまま付いて回る（長さ 1 でない指定も向きとして読む）
    @Test
    def testGivenJointTurnsAndChildrenFollow(): Unit \ Assert =
        let q = Quat.fromAxisAngle(Vec3.v3(0.3, 1.0, 0.2), 1.1);
        let twice = { x = 2.0 * q#x, y = 2.0 * q#y, z = 2.0 * q#z, w = 2.0 * q#w };
        let done = Skin3d.withWorldRotations(parents(), only(2, twice), local());
        let turns = Skin3d.jointWorldRotations(parents(), done);
        Assert.assertTrue(turnNear(Vector.get(2, turns), q) and turnNear(Vector.get(3, turns), Quat.mul(q, Vector.get(3, local())#rotation)))

    /// 祖先に縦横同じ倍率があっても、jointWorlds の行列はその向き
    @Test
    def testMatchesJointWorldsUnderUniformScale(): Unit \ Assert =
        let big = local() |> Vector.map(p -> { scale = Vec3.v3(2.0, 2.0, 2.0) | p });
        let q = Quat.fromAxisAngle(Vec3.v3(0.3, 1.0, 0.2), 1.1);
        let m = Vector.get(3, Skin3d.jointWorlds(parents(), Skin3d.withWorldRotations(parents(), only(3, q), big)));
        let dir = Vec3.normalized(Vec3.sub(Mat4.apply(m, Vec3.v3(0.0, 0.0, 1.0)), Mat4.apply(m, Vec3.zero())));
        Assert.assertTrue(near(dir, Quat.rotate(q, Vec3.v3(0.0, 0.0, 1.0))))

    /// 姿勢の数が足りなくても、骨の数だけ返す
    @Test
    def testShortPoseIsFilled(): Unit \ Assert =
        let short = Vector.take(2, local());
        Assert.assertEq(expected = (5, 5), (Vector.length(Skin3d.withWorldRotations(parents(), _ -> None, short)), Vector.length(Skin3d.jointWorldRotations(parents(), short))))

    /// 回転のある姿勢の脚に IK をかけると、描く時の足首が目標に着き、足首の向きは変わらない（rootTransform に回転と倍率がある）
    @Test
    def testIkOverAnAnimatedPoseReachesTheTarget(): Unit \ Assert =
        let root = Mat4.mul(Mat4.rotateY(0.9), Mat4.scale(Vec3.v3(0.01, 0.01, 0.01)));
        let skin = match Skin3d.make({ names = Vector#{ "hip", "thigh", "shin", "ankle", "toe" }, parents = parents(), rest = local(), inverseBinds = None, rootTransform = root }) { case Ok(s) => s case Err(e) => bug!(e) };
        let goal = Vec3.v3(0.25, 0.45, 0.2);
        let world = Skin3d.jointWorlds(parents(), local());
        let turns = Skin3d.jointWorldRotations(parents(), local());
        let at = i -> Mat4.apply(Vector.get(i, world), Vec3.zero());
        let r = Ik3d.solveTwoBone({ root = at(1), target = goal, upper = Vec3.length(Vec3.sub(at(2), at(1))), lower = Vec3.length(Vec3.sub(at(3), at(2))), bend = Vec3.v3(0.0, 0.0, 1.0), maxExtension = 0.998 });
        let q1 = Quat.mul(Quat.rotationArc(Vec3.sub(at(2), at(1)), Vec3.sub(r#mid, at(1))), Vector.get(1, turns));
        let q2 = Quat.mul(Quat.rotationArc(Vec3.sub(at(3), at(2)), Vec3.sub(r#tip, r#mid)), Vector.get(2, turns));
        let done = Skin3d.withWorldRotations(parents(), i -> if (i == 1) Some(q1) else if (i == 2) Some(q2) else if (i == 3) Vector.nth(3, turns) else None, local());
        let ankle = Mat4.apply(Pose3d.jointTransform(Pose3d.compute(skin, done), 3), Vec3.zero());
        Assert.assertTrue(near(ankle, Mat4.apply(root, goal)) and turnNear(Vector.get(3, Skin3d.jointWorldRotations(parents(), done)), Vector.get(3, turns)))
}
