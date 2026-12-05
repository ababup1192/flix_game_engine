// PhysicsBench — 3D の剛体の物理（PhysicsWorld3d）の重さと指紋を測る場面。PC（Main）とブラウザ（web/WebMain）が同じコードを流す。
// 場面: 幅 32 m の床（Fixed の箱）・散らした Fixed の箱 50・動く箱 2,000（半辺 0.16〜0.24 m の立方体）。60 Hz・720 刻み。
//   α = 400 個ずつ 5 回に分けて 30 刻みおきに降らす / β = 最初に 5 層へ並べて全部一度に落とす。
// 区間ごと（0〜1 s・1〜4 s・4 s 以降）の 1 刻みの p50・p95・最大（ms）を出す。plans/physics3d.md の 3 節。
// 体の中身（静かな時間・点の数）は PhysicsWorld3d.Internal.Data から直に読む（ベンチは engine の外なので lint の外）。
mod PhysicsBench {
    use fge::{Collider3d, PhysicsWorld3d, PortableMath, Quat, RigidBody3d, Sort, Vec3}
    use fge::PhysicsWorld3d.Internal.Data
    use fge::PhysicsWorld3d.Internal.Data.Data
    type alias World = PhysicsWorld3d.PhysicsWorld3d

    /// 外から来る物。now = 今の時刻（ms）・emit = 結果の行の出し先。
    pub type alias Host = { now = Unit -> Float64 \ IO, emit = String -> Unit \ IO }

    def dt(): Float64 = 1.0 / 60.0

    def dataOf(w: World): Data = match w { case Data.WorldOf.WorldOf(d) => d }

    def rand01(k: Int32, salt: Int32): Float64 =
        let a = k * 1664525 + salt * 1013904223 + 12345;
        let b = Int32.bitwiseXor(a, Int32.rightShift(a, 13));
        let c = b * 1274126177;
        let e = Int32.bitwiseXor(c, Int32.rightShift(c, 16));
        Int32.toFloat64(Int32.bitwiseAnd(e, 65535)) / 65536.0

    /// 向き = y 回りの yaw に x 回りの tilt を後ろから掛けた物（x y z w）。
    def quatOf(yaw: Float64, tilt: Float64): Quat.Quat =
        let sy = PortableMath.sin(yaw * 0.5);
        let cy = PortableMath.cos(yaw * 0.5);
        let st = PortableMath.sin(tilt * 0.5);
        let ct = PortableMath.cos(tilt * 0.5);
        { x = cy * st, y = ct * sy, z = -sy * st, w = cy * ct }

    /// 障害物の傾きの倍率（0 で水平）。
    def obstacleTilt(): Float64 = 1.0

    def withStatics(w: World): World =
        let floor = PhysicsWorld3d.insert(1, RigidBody3d.fixed(Vec3.v3(0.0, -1.0, 0.0), Collider3d.box(16.0, 1.0, 16.0)), w);
        List.range(0, 50) |> List.foldLeft((acc, k) ->
            PhysicsWorld3d.insert(2 + k,
                                  RigidBody3d.withRotation(quatOf(6.28 * rand01(k, 3), obstacleTilt() * (0.3 * rand01(k, 4) - 0.15)),
                                                           RigidBody3d.fixed(Vec3.v3(-12.0 + 24.0 * rand01(k, 1), 0.3, -12.0 + 24.0 * rand01(k, 2)), Collider3d.box(0.5, 0.25, 0.5))),
                                  acc), floor)

    def boxAt(k: Int32, y: Float64, w: World): World =
        let c = Int32.modulo(k, 400);
        let s = 0.16 + 0.08 * rand01(k, 5);
        let pos = Vec3.v3(-9.5 + Int32.toFloat64(Int32.modulo(c, 20)) + 0.2 * rand01(k, 6) - 0.1, y, -9.5 + Int32.toFloat64(c / 20) + 0.2 * rand01(k, 7) - 0.1);
        PhysicsWorld3d.insert(100 + k, RigidBody3d.withRotation(quatOf(6.28 * rand01(k, 8), 0.8 * rand01(k, 9)), RigidBody3d.dynamic(pos, Collider3d.box(s, s, s))), w)

    def base(): World = withStatics(PhysicsWorld3d.empty(PhysicsWorld3d.settings(), dt()))

    /// β: 5 層を高さ 3 + 1.0 × 層 に並べて全部一度に落とす。
    def sceneBeta(): World =
        List.range(0, 2000) |> List.foldLeft((acc, k) -> boxAt(k, 3.0 + Int32.toFloat64(k / 400), acc), base())

    /// α: 400 個の層を足す（高さ 5）。
    def addWave(wave: Int32, w: World): World =
        List.range(wave * 400, wave * 400 + 400) |> List.foldLeft((acc, k) -> boxAt(k, 5.0, acc), w)

    /// 1 刻みの時間（ms）と進めた World。
    // WhyNot: let で step を直に束ねない — 純粋な束ねは使う所（時計を読んだ後）まで下げて組まれ、0 ms と出る。時計の間で Ref へ書いて順を止める。
    def timedStep(host: Host, w: World): (Float64, World) \ IO = region rc {
        let cell = Ref.fresh(rc, w);
        let start = host#now();
        Ref.put(PhysicsWorld3d.step(w), cell);
        let after = Ref.get(cell);
        let count = dataOf(after)#steps;
        let ms = host#now() - start;
        (ms + 0.0 * Int64.toFloat64(count), Ref.get(cell))
    }

    /// i 刻み目から total 刻み目まで進め、刻みごとの ms と起きている数を逆順で返す。
    def runSteps(host: Host, alpha: Bool, i: Int32, total: Int32, w: World, times: List[Float64], awake: List[Int32]): (World, List[Float64], List[Int32]) \ IO =
        if (i >= total) (w, times, awake)
        else {
            let w1 = if (alpha and Int32.modulo(i, 30) == 0 and i / 30 < 5) addWave(i / 30, w) else w;
            let (ms, w2) = timedStep(host, w1);
            runSteps(host, alpha, i + 1, total, w2, ms :: times, dataOf(w2)#awake :: awake)
        }

    def percentile(sorted: Vector[Float64], p: Float64): Float64 =
        let n = Vector.length(sorted);
        Vector.get(Int32.min(n - 1, Float64.tryToInt32(Float64.floor(p * Int32.toFloat64(n - 1))) |> Option.getWithDefault(0)), sorted)

    def interval(host: Host, scene: String, rep: Int32, label: String, xs: Vector[Float64], from0: Int32, to0: Int32): Unit \ IO =
        let part = Vector.range(from0, to0) |> Vector.map(i -> Vector.get(i, xs)) |> Vector.toList |> Sort.sortStable |> List.toVector;
        host#emit("[bench] interval {\"scene\":\"${scene}\",\"rep\":${rep},\"range\":\"${label}\",\"p50_ms\":${percentile(part, 0.5)},\"p95_ms\":${percentile(part, 0.95)},\"max_ms\":${percentile(part, 1.0)}}")

    def firstAsleep(awake: Vector[Int32], i: Int32): Int32 =
        if (i >= Vector.length(awake)) -1 else if (Vector.get(i, awake) == 0) i else firstAsleep(awake, i + 1)

    def dynamicIndices(d: Data): Vector[Int32] =
        Vector.range(0, Vector.length(d#ids)) |> Vector.filter(i -> Vector.get(i, d#isDynamic))

    def minY(d: Data): Float64 =
        dynamicIndices(d) |> Vector.foldLeft((m, i) -> Float64.min(m, Vector.get(i * Data.stateStride() + 1, d#state)), 1.0e9)

    def maxY(d: Data): Float64 =
        dynamicIndices(d) |> Vector.foldLeft((m, i) -> Float64.max(m, Vector.get(i * Data.stateStride() + 1, d#state)), -1.0e9)

    /// 静かな時間が 0.5 秒に届かない動く体の数。
    def movingCount(d: Data): Int32 =
        dynamicIndices(d) |> Vector.filter(i -> Vector.get(i * Data.stateStride() + 13, d#state) < 0.5) |> Vector.length

    def maxSpeed(d: Data): Float64 =
        Vector.range(0, Vector.length(d#ids)) |> Vector.foldLeft((m, i) ->
            let o = i * Data.stateStride();
            Float64.max(m, PortableMath.sqrt(Vector.get(o + 7, d#state) * Vector.get(o + 7, d#state) + Vector.get(o + 8, d#state) * Vector.get(o + 8, d#state) + Vector.get(o + 9, d#state) * Vector.get(o + 9, d#state))), 0.0)

    /// 静かでない体（最初の 6 つ）の id・高さ・速さ・角速さ。
    def moversText(d: Data): String =
        dynamicIndices(d) |> Vector.filter(i -> Vector.get(i * Data.stateStride() + 13, d#state) < 0.5)
            |> Vector.toList |> List.take(6)
            |> List.map(i ->
                let o = i * Data.stateStride();
                let v = PortableMath.sqrt(Vector.get(o + 7, d#state) * Vector.get(o + 7, d#state) + Vector.get(o + 8, d#state) * Vector.get(o + 8, d#state) + Vector.get(o + 9, d#state) * Vector.get(o + 9, d#state));
                let w = PortableMath.sqrt(Vector.get(o + 10, d#state) * Vector.get(o + 10, d#state) + Vector.get(o + 11, d#state) * Vector.get(o + 11, d#state) + Vector.get(o + 12, d#state) * Vector.get(o + 12, d#state));
                "(${Vector.get(i, d#ids)} y=${Vector.get(o + 1, d#state)} v=${v} w=${w})")
            |> List.join(" ")

    def runScene(host: Host, scene: String, rep: Int32): Unit \ IO =
        let alpha = scene == "alpha";
        let start = if (alpha) base() else sceneBeta();
        let (w, timesRev, awakeRev) = runSteps(host, alpha, 0, 720, start, Nil, Nil);
        let d = dataOf(w);
        let times = timesRev |> List.reverse |> List.toVector;
        let awake = awakeRev |> List.reverse |> List.toVector;
        interval(host, scene, rep, "0-1s", times, 0, 60);
        interval(host, scene, rep, "1-4s", times, 60, 240);
        interval(host, scene, rep, "4s-", times, 240, 720);
        host#emit("[bench] result {\"scene\":\"${scene}\",\"rep\":${rep},\"awake60\":${Vector.get(59, awake)},\"awake240\":${Vector.get(239, awake)},\"awake720\":${Vector.get(719, awake)},\"firstAsleepStep\":${firstAsleep(awake, 0)},\"minY\":${minY(d)},\"maxY\":${maxY(d)},\"moving\":${movingCount(d)},\"points\":${d#points},\"maxSpeed\":${maxSpeed(d)},\"hash\":\"${PhysicsWorld3d.stateHash(w)}\"}");
        host#emit("[bench] movers ${scene} ${moversText(d)}")

    // ---- 正しさの目安（1 個が床へ載る・5 段の塔） ----

    def advance(n: Int32, w: World): World = if (n <= 0) w else advance(n - 1, PhysicsWorld3d.step(w))

    def checks(host: Host): Unit \ IO =
        let floor = PhysicsWorld3d.insert(1, RigidBody3d.fixed(Vec3.v3(0.0, -1.0, 0.0), Collider3d.box(16.0, 1.0, 16.0)), PhysicsWorld3d.empty(PhysicsWorld3d.settings(), dt()));
        let one = dataOf(advance(120, PhysicsWorld3d.insert(10, RigidBody3d.withRotation(quatOf(0.5, 0.3), RigidBody3d.dynamic(Vec3.v3(0.0, 1.0, 0.0), Collider3d.box(0.2, 0.2, 0.2))), floor)));
        host#emit("[bench] check {\"name\":\"oneBox\",\"y\":${Vector.get(Data.stateStride() + 1, one#state)},\"expect\":0.2..0.35}");
        let tower = List.range(0, 5) |> List.foldLeft((acc, k) ->
            PhysicsWorld3d.insert(20 + k, RigidBody3d.dynamic(Vec3.v3(0.0, 0.21 + 0.42 * Int32.toFloat64(k), 0.0), Collider3d.box(0.2, 0.2, 0.2)), acc), floor);
        let t = dataOf(advance(300, tower));
        host#emit("[bench] check {\"name\":\"tower5\",\"y0\":${Vector.get(Data.stateStride() + 1, t#state)},\"y4\":${Vector.get(5 * Data.stateStride() + 1, t#state)},\"x4\":${Vector.get(5 * Data.stateStride(), t#state)},\"expectY4\":1.8}")

    // ---- 場面 γ: 眠った山の上で 1 体だけ起きる ----

    /// 全員眠るまで（上限 limit 刻み）進める。
    def settle(i: Int32, limit: Int32, w: World): World =
        if (i >= limit or dataOf(w)#awake == 0) w else settle(i + 1, limit, PhysicsWorld3d.step(w))

    /// 眠った World へ体を 1 つ足して 720 刻み流し、区間ごとの時間を出す（γ1 = 山の外で落ち続ける・γ2 = 山の上へ落ちて乗る）。
    def runGamma(host: Host, label: String, rep: Int32, pos: Vec3.Vec3, world: World): Unit \ IO =
        let start = PhysicsWorld3d.insert(9000, RigidBody3d.dynamic(pos, Collider3d.box(0.2, 0.2, 0.2)), world);
        let (w, timesRev, awakeRev) = runSteps(host, false, 0, 720, start, Nil, Nil);
        let times = timesRev |> List.reverse |> List.toVector;
        let awake = awakeRev |> List.reverse |> List.toVector;
        interval(host, label, rep, "0-1s", times, 0, 60);
        interval(host, label, rep, "1-4s", times, 60, 240);
        interval(host, label, rep, "4s-", times, 240, 720);
        host#emit("[bench] result {\"scene\":\"${label}\",\"rep\":${rep},\"awake60\":${Vector.get(59, awake)},\"awake240\":${Vector.get(239, awake)},\"awake720\":${Vector.get(719, awake)},\"firstAsleepStep\":${firstAsleep(awake, 0)},\"hash\":\"${PhysicsWorld3d.stateHash(w)}\"}")

    def gamma(host: Host, reps: Int32): Unit \ IO =
        let world = settle(0, 3000, sceneBeta());
        host#emit("[bench] settled {\"awake\":${dataOf(world)#awake},\"steps\":${dataOf(world)#steps},\"hash\":\"${PhysicsWorld3d.stateHash(world)}\"}");
        List.range(0, reps) |> List.forEach(rep -> {
            runGamma(host, "gamma1", rep, Vec3.v3(14.0, 1000.0, 14.0), world);
            runGamma(host, "gamma2", rep, Vec3.v3(-4.5, 6.0, -4.5), world)
        })

    // ---- 小さい場面（JVM と wasm の指紋の比べ用・箱 200 と球 20 を 900 刻み。眠りと起こしを通る） ----

    def smallScene(): World =
        let boxes = List.range(0, 200) |> List.foldLeft((acc, k) -> boxAt(k, 3.0, acc), base());
        List.range(0, 20) |> List.foldLeft((acc, k) ->
            PhysicsWorld3d.insert(5000 + k, RigidBody3d.dynamic(Vec3.v3(-9.0 + 0.9 * Int32.toFloat64(k), 5.0 + 0.1 * Int32.toFloat64(Int32.modulo(k, 3)), -9.0 + 0.45 * Int32.toFloat64(k)), Collider3d.sphere(0.18)), acc), boxes)

    /// 小さい場面の 300・600・900 刻み目の指紋と起きている数（wasm の比べでは PC と同じ字になる）。
    pub def runSmall(host: Host): Unit \ IO =
        host#emit("[bench] begin");
        checks(host);
        let w300 = advance(300, smallScene());
        host#emit("[bench] result {\"scene\":\"small\",\"step\":300,\"awake\":${dataOf(w300)#awake},\"hash\":\"${PhysicsWorld3d.stateHash(w300)}\"}");
        let w600 = advance(300, w300);
        host#emit("[bench] result {\"scene\":\"small\",\"step\":600,\"awake\":${dataOf(w600)#awake},\"hash\":\"${PhysicsWorld3d.stateHash(w600)}\"}");
        let w900 = advance(300, w600);
        host#emit("[bench] result {\"scene\":\"small\",\"step\":900,\"awake\":${dataOf(w900)#awake},\"hash\":\"${PhysicsWorld3d.stateHash(w900)}\"}");
        host#emit("[bench] done")

    pub def runAll(host: Host, reps: Int32): Unit \ IO =
        host#emit("[bench] begin");
        checks(host);
        List.range(0, reps) |> List.forEach(rep -> {
            runScene(host, "alpha", rep);
            runScene(host, "beta", rep)
        });
        gamma(host, 2);
        host#emit("[bench] done")
}
