// moveAndSlide の毎コマの体（足元の 3 つと足の着き方）が、割り当てを減らす前（8adbfcc78）とビットまで同じかの比べ（plans の move-slide）。
// 場面ごとに毎コマの値を 1 本の Int64 の指紋に畳み、8adbfcc78 の上で流して取った指紋を字で持つ。
// 指紋の取り方: 期待値を 0 にして 8adbfcc78 で `make test PKGS=engine_world JOBS=1` を流し、赤の行に出た実際の値を写した（2026-12-03）。後から取り直さない。
// 値の比べは NaN でなければ生のビット（−0.0 と +0.0 を分ける）、NaN なら NaN であることだけ（payload は JIT の前後でずれうる）。
mod TestMoveSlideBits {
    import java.lang.Double

    def bitsOf(x: Float64): Int64 =
        if (Float64.isNan(x)) Double.doubleToLongBits(x) else Double.doubleToRawLongBits(x)

    def mix(acc: Int64, v: Int64): Int64 = acc * 1099511628211i64 + v

    /// 体 1 つの値（足元の x・y・z と、床に立つなら 1・床の y・法線・坂か、宙なら 2・縦の速さ）を指紋へ足す。
    def addBody(acc: Int64, b: CharacterBody3d.Body): Int64 =
        let a = mix(mix(mix(acc, bitsOf(b#feet#x)), bitsOf(b#feet#y)), bitsOf(b#feet#z));
        match b#footing {
            case CharacterBody3d.Footing.OnFloor(f) =>
                mix(mix(mix(mix(mix(mix(a, 1i64), bitsOf(f#y)), bitsOf(f#normal#x)), bitsOf(f#normal#y)), bitsOf(f#normal#z)), if (f#sloped) 1i64 else 0i64)
            case CharacterBody3d.Footing.Airborne(vy) => mix(mix(a, 2i64), bitsOf(vy))
        }

    def fingerprint(path: List[CharacterBody3d.Body]): Int64 = List.foldLeft(addBody, 17i64, path)

    def s(): CharacterBody3d.Settings = CharacterBody3d.settings(0.25, 1.6)

    def floor(): CollisionShape3d.Box3d = CollisionShape3d.box3d(Vec3.v3(0.0, -0.5, 0.0), Vec3.v3(50.0, 0.5, 50.0))

    def box(cx: Float64, cy: Float64, cz: Float64, hx: Float64, hy: Float64, hz: Float64): CollisionShape3d.Box3d =
        CollisionShape3d.box3d(Vec3.v3(cx, cy, cz), Vec3.v3(hx, hy, hz))

    def turned(deg: Float64, b: CollisionShape3d.Box3d): CollisionShape3d.Box3d =
        CollisionShape3d.transformBox(Mat4.rotateY(deg * Num.pi() / 180.0), b)

    def worldOf(boxes: List[CollisionShape3d.Box3d]): CollisionWorld3d.CollisionWorld3d = CollisionWorld3d.build(2.0, floor() :: boxes)

    def standAt(w: CollisionWorld3d.CollisionWorld3d, x: Float64, y: Float64, z: Float64): CharacterBody3d.Body =
        CharacterBody3d.snapToFloor(w, Nil, s(), CharacterBody3d.bodyAt(Vec3.v3(x, y, z)))

    /// +x へ上がる坂（TestCharacterBody3d.ramp と同じ形）。
    def ramp(deg: Float64): CollisionShape3d.Box3d =
        let a = deg * Num.pi() / 180.0;
        let center = Vec3.v3(3.0 * Num.cos(a) + 0.1 * Num.sin(a), 3.0 * Num.sin(a) - 0.1 * Num.cos(a), 0.0);
        CollisionShape3d.transformBox(Mat4.mul(Mat4.translate(center), Mat4.rotateZ(a)), box(0.0, 0.0, 0.0, 3.0, 0.1, 2.0))

    /// 速さを 60 コマごとに替えながら n コマ歩いた体の列（向きを替えると壁の当たり方が替わる）。
    def wander(w: CollisionWorld3d.CollisionWorld3d, st: CharacterBody3d.Settings, speeds: List[(Float64, Float64)], dt: Float64, n: Int32, b: CharacterBody3d.Body): List[CharacterBody3d.Body] =
        let sv = List.toVector(speeds);
        List.range(0, n) |> List.foldLeft((acc, k) -> {
            let (cur, out) = acc;
            let (vx, vz) = Vector.get(Int32.remainder(k / 60, Vector.length(sv)), sv);
            let next = CharacterBody3d.moveAndSlide(w, Nil, st, Vec3.v3(vx, 0.0, vz), dt, cur);
            (next, next :: out)
        }, (b, Nil)) |> snd |> List.reverse

    /// 廊下（z = ±1 の壁・継ぎ目あり）をまっすぐと少し斜めに歩く。
    @Test
    def testCorridorKeepsBits(): Unit \ Assert =
        let w = worldOf(box(0.0, 1.0, 1.5, 6.0, 1.0, 0.5) :: box(-3.0, 1.0, -1.5, 3.0, 1.0, 0.5) :: box(3.0, 1.0, -1.5, 3.0, 1.0, 0.5) :: Nil);
        let path = wander(w, s(), (2.0, 0.0) :: (2.0, 0.6) :: (-2.0, -0.6) :: (-1.3, 0.0) :: (0.0, 2.0) :: Nil, 1.0 / 60.0, 300, standAt(w, -4.0, 0.0, 0.0));
        Assert.assertEq(expected = 2297648372073507628i64, fingerprint(path))

    /// 回した壁と直角の壁の角へ斜めに押し付け、角に沿って滑らせる。
    @Test
    def testCornerKeepsBits(): Unit \ Assert =
        let w = worldOf(turned(25.0, box(2.5, 1.0, 0.0, 0.5, 1.0, 3.0)) :: box(0.0, 1.0, 2.5, 4.0, 1.0, 0.5) :: turned(-40.0, box(-2.0, 0.6, -2.0, 0.3, 0.6, 0.3)) :: Nil);
        let path = wander(w, s(), (2.0, 2.0) :: (2.0, -0.5) :: (-2.0, -2.0) :: (-0.5, 2.0) :: (1.5, 1.5) :: Nil, 1.0 / 60.0, 300, standAt(w, 0.0, 0.0, 0.0));
        Assert.assertEq(expected = -7996883413590388267i64, fingerprint(path))

    /// 1 コマ 0.05 秒・40 m/秒で厚さ 2 cm の壁へ走り、向きを替えて薄い柱の並びへも走る。
    @Test
    def testFastRunKeepsBits(): Unit \ Assert =
        let w = worldOf(box(2.0, 1.0, 0.0, 0.01, 1.0, 2.0) :: turned(30.0, box(-2.0, 1.0, 2.0, 0.01, 1.0, 1.0)) :: box(0.0, 1.0, -3.0, 0.05, 1.0, 0.05) :: Nil);
        let path = wander(w, s(), (40.0, 0.0) :: (-40.0, 40.0) :: (0.0, -40.0) :: (-30.0, 0.0) :: (25.0, 25.0) :: Nil, 0.05, 300, standAt(w, 0.0, 0.0, 0.0));
        Assert.assertEq(expected = -3931964479676298944i64, fingerprint(path))

    /// 30° の坂と 0.2 の段と 0.5 の段を上り下りする。
    @Test
    def testStepsAndSlopeKeepBits(): Unit \ Assert =
        let w = worldOf(ramp(30.0) :: box(-2.0, 0.1, 0.0, 0.5, 0.1, 2.0) :: box(-2.0, 0.25, 2.5, 0.5, 0.25, 0.5) :: CollisionShape3d.transformBox(Mat4.translate(Vec3.v3(0.0, 0.0, -5.0)), ramp(46.0)) :: Nil);
        let path = wander(w, s(), (2.0, 0.0) :: (-2.0, 0.0) :: (-2.0, 1.0) :: (2.0, -2.0) :: (1.0, -1.0) :: Nil, 1.0 / 60.0, 300, standAt(w, -1.0, 0.0, 0.0));
        Assert.assertEq(expected = 3012868696873484524i64, fingerprint(path))

    /// 高さ 1 の台の縁から歩いて落ち、下の床に立ってから台の側面へ歩く。
    @Test
    def testLedgeFallKeepsBits(): Unit \ Assert =
        let w = worldOf(box(0.0, 0.5, 0.0, 1.0, 0.5, 1.0) :: turned(15.0, box(3.0, 1.5, 0.0, 0.5, 0.2, 0.5)) :: Nil);
        let path = wander(w, s(), (2.0, 0.0) :: (-2.0, 0.3) :: (0.0, 0.0) :: (2.0, 0.0) :: (-1.0, 0.0) :: Nil, 1.0 / 60.0, 300, standAt(w, 0.0, 1.0, 0.0));
        Assert.assertEq(expected = -3287315165834885041i64, fingerprint(path))

    /// 動く箱（毎コマ −x へ寄ってくる板と、蝶番で回る扉）に押され、後ろの壁との間で挟まれる。
    @Test
    def testMovingBoxesKeepBits(): Unit \ Assert =
        let w = worldOf(box(-1.5, 1.0, 0.0, 0.2, 1.0, 2.0) :: Nil);
        let start = standAt(w, 0.0, 0.0, 0.0);
        let path = List.range(0, 300) |> List.foldLeft((acc, k) -> {
            let (cur, out) = acc;
            let t = Int32.toFloat64(k);
            let pusher = box(1.0 - 0.01 * t, 1.0, 0.3 * Num.sin(t * 0.05), 0.2, 1.0, 0.6);
            let door = CollisionShape3d.transformBox(Mat4.mul(Mat4.translate(Vec3.v3(0.0, 0.0, 1.0)), Mat4.rotateY(0.0 - t * 0.02)), box(0.5, 1.0, 0.0, 0.5, 1.0, 0.03));
            let motion = if (k >= 150 and k < 220) Vec3.v3(0.0, 0.0, 1.0) else Vec3.zero();
            let next = CharacterBody3d.moveAndSlide(w, pusher :: door :: Nil, s(), motion, 1.0 / 60.0, cur);
            (next, next :: out)
        }, (start, Nil)) |> snd |> List.reverse;
        Assert.assertEq(expected = 7562798626904380773i64, fingerprint(path))

    /// 落ちている（宙の）体を、背の高い動く箱が横から押す（pushedBy の宙のままの道）。
    @Test
    def testMovingBoxPushesFallingBodyKeepsBits(): Unit \ Assert =
        let w = worldOf(Nil);
        let path = List.range(0, 90) |> List.foldLeft((acc, k) -> {
            let (cur, out) = acc;
            let t = Int32.toFloat64(k);
            let pusher = box(0.4 - 0.01 * t, 2.0, 0.0, 0.2, 2.0, 1.0);
            let next = CharacterBody3d.moveAndSlide(w, pusher :: Nil, s(), Vec3.zero(), 1.0 / 60.0, cur);
            (next, next :: out)
        }, (CharacterBody3d.bodyAt(Vec3.v3(0.0, 2.5, 0.0)), Nil)) |> snd |> List.reverse;
        Assert.assertEq(expected = -3790144105056529661i64, fingerprint(path))

    /// 落ちている体を、背の高い壁と寄ってくる背の高い動く箱の間で挟む（押し出しても動く箱に食い込んだまま宙にいる、pushedBy の宙の道）。
    // WhyNot: 上の場面だけで宙の道を通すとしない — 動く箱は near にも入るので、区切りの resolve で外へ出され、pushedBy は食い込みを見ない。
    @Test
    def testPinchedWhileFallingKeepsBits(): Unit \ Assert =
        let w = worldOf(box(-0.6, 5.0, 0.0, 0.2, 5.0, 2.0) :: Nil);
        let path = List.range(0, 120) |> List.foldLeft((acc, k) -> {
            let (cur, out) = acc;
            let t = Int32.toFloat64(k);
            let pusher = box(0.6 - 0.01 * t, 5.0, 0.0, 0.2, 5.0, 1.0);
            let next = CharacterBody3d.moveAndSlide(w, pusher :: Nil, s(), Vec3.zero(), 1.0 / 60.0, cur);
            (next, next :: out)
        }, (CharacterBody3d.bodyAt(Vec3.v3(0.0, 6.0, 0.0)), Nil)) |> snd |> List.reverse;
        Assert.assertEq(expected = 3942935089171913671i64, fingerprint(path))

    /// 箱の中に埋まった所から出る（真ん中が箱の中・真上）と、背の低い体（球 1 つ）で歩く。
    @Test
    def testInsideAndShortBodyKeepBits(): Unit \ Assert =
        let w = worldOf(box(0.0, 1.0, 0.0, 0.6, 1.0, 0.6) :: turned(45.0, box(3.0, 0.3, 0.0, 0.4, 0.3, 0.4)) :: Nil);
        let inside = wander(w, s(), (0.0, 0.0) :: (0.5, 0.0) :: Nil, 1.0 / 60.0, 120, CharacterBody3d.bodyAt(Vec3.v3(0.0, 0.0, 0.0)));
        let short = CharacterBody3d.settings(0.25, 0.7);
        let low = wander(w, short, (2.0, 0.0) :: (-2.0, 1.0) :: (0.0, -2.0) :: Nil, 1.0 / 60.0, 180,
                         CharacterBody3d.snapToFloor(w, Nil, short, CharacterBody3d.bodyAt(Vec3.v3(1.5, 0.0, 0.0))));
        Assert.assertEq(expected = -6751782703088562883i64, fingerprint(List.append(inside, low)))

    def odd(w: CollisionWorld3d.CollisionWorld3d, motion: Vec3.Vec3, dt: Float64, b: CharacterBody3d.Body): List[CharacterBody3d.Body] =
        CharacterBody3d.simulate(w, Nil, s(), motion, dt, 20, b)

    /// 変な入力: motion に NaN・無限大、dt に 0・NaN・負・大きな値（0.25 に収まる）。
    @Test
    def testOddInputsKeepBits(): Unit \ Assert =
        let w = worldOf(box(2.0, 1.0, 0.0, 0.5, 1.0, 2.0) :: Nil);
        let nan = 0.0 / 0.0;
        let b0 = standAt(w, 0.0, 0.0, 0.0);
        let path = List.flatten(
            odd(w, Vec3.v3(nan, 0.0, 1.0), 1.0 / 60.0, b0) :: odd(w, Vec3.v3(1.0 / 0.0, 0.0, 0.0), 1.0 / 60.0, b0) ::
            odd(w, Vec3.v3(2.0, 0.0, 0.0), 0.0, b0) :: odd(w, Vec3.v3(2.0, 0.0, 0.0), nan, b0) :: odd(w, Vec3.v3(2.0, 0.0, 0.0), -0.1, b0) ::
            odd(w, Vec3.v3(3.0, 0.0, 0.5), 1.0, b0) :: odd(w, Vec3.v3(1.0, nan, 1.0), 1.0 / 60.0, CharacterBody3d.bodyAt(Vec3.v3(0.0, 3.0, 0.0))) :: Nil);
        Assert.assertEq(expected = 6111992217361567162i64, fingerprint(path))
}
