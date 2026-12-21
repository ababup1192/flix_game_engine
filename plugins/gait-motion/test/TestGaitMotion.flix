mod TestGaitMotion {
    use fge::{Mat4, Num, Pose3d, Vec3}
    use Plugin.GaitMotion

    def sole(p: Pose3d.Pose3d, foot: Int32): Int32 =
        let ankle = Pose3d.jointTransform(p, foot);
        let toe = Pose3d.jointTransform(p, foot + 1);
        let heel = Mat4.apply(ankle, Vec3.v3(0.0, -0.09, -0.06));
        let ball = Mat4.apply(toe, Vec3.zero());
        let tip = Mat4.apply(toe, Vec3.v3(0.0, 0.0, 0.08));
        Num.roundInt(10000.0 * Float64.min(heel#y, Float64.min(ball#y, tip#y)))

    def heights(mode: GaitMotion.Mode, frame: Float64): Result[String, (Int32, Int32, Int32)] =
        Result.map(skin -> {
            let p = Pose3d.compute(skin, GaitMotion.sampleAt(mode, frame / 30.0));
            let hip = Mat4.apply(Pose3d.jointTransform(p, 0), Vec3.zero());
            (Num.roundInt(10000.0 * hip#y), sole(p, 17), sole(p, 25))
        }, GaitMotion.makeSkin())

    /// Gait Motion 0.1.0 の腰・左足底・右足底の高さを 0.1 mm に丸める。歩行開始時は両足が接地。
    @Test
    def walkContact(): Unit \ Assert =
        Assert.assertEq(expected = Ok((8169, 0, 0)), heights(GaitMotion.Mode.Walk, 0.0))

    /// 小走りの8フレーム目は両足が浮く。
    @Test
    def runFlight(): Unit \ Assert =
        Assert.assertEq(expected = Ok((8635, 515, 621)), heights(GaitMotion.Mode.Run, 8.0))

    /// 歩行から小走りへ切り替える途中は右足が接地。
    @Test
    def transition(): Unit \ Assert =
        Assert.assertEq(expected = Ok((8274, 456, 0)), heights(GaitMotion.Mode.Mix, 149.0))

    /// 396フレームで開始姿勢に戻る。
    @Test
    def loop(): Unit \ Assert =
        Assert.assertEq(expected = heights(GaitMotion.Mode.Mix, 0.0), heights(GaitMotion.Mode.Mix, 396.0))

    def jointY(p: Pose3d.Pose3d, index: Int32): Int32 =
        Num.roundInt(1000.0 * Mat4.apply(Pose3d.jointTransform(p, index), Vec3.zero())#y)

    /// 全周期で左右の足先と膝・手・肘の支持点が床を抜けない。
    @Test
    def groundClearance(): Unit \ Assert =
        let valid = Result.map(skin ->
            Vector#{(GaitMotion.Mode.CrouchWalk, 44), (GaitMotion.Mode.Crawl, 48), (GaitMotion.Mode.ProneCrawl, 60)}
            |> Vector.forAll(pair -> {
                let (mode, count) = pair;
                Vector.range(0, count) |> Vector.forAll(i -> {
                    let p = Pose3d.compute(skin, GaitMotion.sampleAt(mode, Int32.toFloat64(i) / 30.0));
                    sole(p, 17) >= 0 and sole(p, 25) >= 0 and
                    jointY(p, 16) >= 70 and jointY(p, 24) >= 70 and
                    jointY(p, 14) >= 40 and jointY(p, 22) >= 40 and
                    jointY(p, 13) >= 50 and jointY(p, 21) >= 50
                })
            }), GaitMotion.makeSkin());
        Assert.assertEq(expected = Ok(true), valid)

    /// しゃがみ移動の1/4周期では左足が接地し、右足は遊脚。
    @Test
    def crouchSupport(): Unit \ Assert =
        let state = Result.map(v -> { let (hip, l, r) = v; (hip, l, r > 0) },
            heights(GaitMotion.Mode.CrouchWalk, 11.0));
        Assert.assertEq(expected = Ok((6060, 0, true)), state)

    /// 四つ這いの1/4周期では右手と左膝が接地、反対側を振り出す。
    @Test
    def crawlDiagonal(): Unit \ Assert =
        let state = Result.map(skin -> {
            let p = Pose3d.compute(skin, GaitMotion.sampleAt(GaitMotion.Mode.Crawl, 0.385));
            (jointY(p, 22), jointY(p, 16), jointY(p, 14) > 40, jointY(p, 24) > 70)
        }, GaitMotion.makeSkin());
        Assert.assertEq(expected = Ok((40, 70, true, true)), state)

    /// 匍匐前進の3/4周期では左前腕が水平で右膝が接地。
    @Test
    def proneSupport(): Unit \ Assert =
        let state = Result.map(skin -> {
            let p = Pose3d.compute(skin, GaitMotion.sampleAt(GaitMotion.Mode.ProneCrawl, 1.5));
            (jointY(p, 13), jointY(p, 14), jointY(p, 24), jointY(p, 21) > 50)
        }, GaitMotion.makeSkin());
        Assert.assertEq(expected = Ok((50, 50, 70, true)), state)

    /// 立位から匍匐までを 60 Hz で調べ、足先、膝、肘、手首が床を抜けないことを確認する。
    @Test
    def descentContacts(): Unit \ Assert =
        let valid = Result.map(skin -> Vector.range(0, 289) |> Vector.forAll(i -> {
            let p = Pose3d.compute(skin, GaitMotion.descentAt(Int32.toFloat64(i) / 60.0));
            sole(p, 17) >= 0 and sole(p, 25) >= 0 and
            jointY(p, 16) >= 70 and jointY(p, 24) >= 70 and
            jointY(p, 13) >= 50 and jointY(p, 21) >= 50 and
            jointY(p, 14) >= 40 and jointY(p, 22) >= 40
        }), GaitMotion.makeSkin());
        Assert.assertEq(expected = Ok(true), valid)

    /// 立位、しゃがみ、四つ這い、匍匐の腰の高さを mm で比較する。
    @Test
    def descentStages(): Unit \ Assert =
        let state = Result.map(skin -> {
            let hip = t -> jointY(Pose3d.compute(skin, GaitMotion.descentAt(t)), 0);
            (hip(0.0), hip(1.1), hip(3.3), hip(4.8))
        }, GaitMotion.makeSkin());
        Assert.assertEq(expected = Ok((848, 590, 470, 137)), state)

    /// 匍匐前進への接続で直前と開始時の全関節の変換を比較する。
    @Test
    def proneEntry(): Unit \ Assert =
        let valid = Result.map(skin -> {
            let a = Pose3d.compute(skin, GaitMotion.descentAt(4.799999));
            let b = Pose3d.compute(skin, GaitMotion.sampleAt(GaitMotion.Mode.ProneCrawl, 0.0));
            Vector.range(0, 27) |> Vector.forAll(i -> {
                let rows = p -> Mat4.asRows(Pose3d.jointTransform(p, i));
                Vector.zip(rows(a), rows(b)) |> Vector.forAll(pair -> {
                    let (x, y) = pair;
                    Float64.abs(x - y) < 0.00001
                })
            })
        }, GaitMotion.makeSkin());
        Assert.assertEq(expected = Ok(true), valid)

    /// 左手は半周期ずれている。接地率 64.97% の境界は周期の 14.97%。
    @Test
    def palmRelease(): Unit \ Assert =
        let state = Result.map(skin -> {
            let palm = t -> jointY(Pose3d.compute(skin, GaitMotion.sampleAt(GaitMotion.Mode.Crawl, t)), 14);
            (palm(0.22), palm(0.26) > 40)
        }, GaitMotion.makeSkin());
        Assert.assertEq(expected = Ok((40, true)), state)

    /// 四つ這いの静的な手側支持率は全周期で 0〜1 の範囲にある。
    @Test
    def crawlSupport(): Unit \ Assert =
        let valid = Vector.range(0, 154) |> Vector.forAll(i -> {
            let share = GaitMotion.crawlHandShareAt(Int32.toFloat64(i) / 100.0);
            share > 0.0 and share < 1.0
        });
        Assert.assertEq(expected = true, valid)
}
