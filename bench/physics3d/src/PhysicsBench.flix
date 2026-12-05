// PhysicsBench — 3D の剛体の物理（スパイク）の重さと指紋を測る場面。PC（Main）とブラウザ（web/WebMain）が同じコードを流す。
// 場面: 幅 32 m の床（Fixed の箱）・散らした Fixed の箱 50・動く箱 2,000（半辺 0.16〜0.24 m の立方体）。60 Hz・720 刻み。
//   α = 400 個ずつ 5 回に分けて 30 刻みおきに降らす / β = 最初に 5 層へ並べて全部一度に落とす。
// 区間ごと（0〜1 s・1〜4 s・4 s 以降）の 1 刻みの p50・p95・最大（ms）を出す。plans/physics3d.md の 3 節。
mod PhysicsBench {
    use fge::{PortableMath, Sort}
    use PhysicsSpike3d.Internal.Data
    use PhysicsSpike3d.Internal.Data.Data
    use PhysicsSpike3d.Internal.Step

    /// 外から来る物。now = 今の時刻（ms）・emit = 結果の行の出し先。
    pub type alias Host = { now = Unit -> Float64 \ IO, emit = String -> Unit \ IO }

    def dt(): Float64 = 1.0 / 60.0

    def rand01(k: Int32, salt: Int32): Float64 =
        let a = k * 1664525 + salt * 1013904223 + 12345;
        let b = Int32.bitwiseXor(a, Int32.rightShift(a, 13));
        let c = b * 1274126177;
        let e = Int32.bitwiseXor(c, Int32.rightShift(c, 16));
        Int32.toFloat64(Int32.bitwiseAnd(e, 65535)) / 65536.0

    /// 向き = y 回りの yaw に x 回りの tilt を後ろから掛けた物（x y z w）。
    def quatOf(yaw: Float64, tilt: Float64): (Float64, Float64, Float64, Float64) =
        let sy = PortableMath.sin(yaw * 0.5);
        let cy = PortableMath.cos(yaw * 0.5);
        let st = PortableMath.sin(tilt * 0.5);
        let ct = PortableMath.cos(tilt * 0.5);
        (cy * st, ct * sy, -sy * st, cy * ct)

    /// 障害物の傾きの倍率（0 で水平）。
    def obstacleTilt(): Float64 = 1.0

    def withStatics(d: Data): Data =
        let floor = Data.insertBox(1, false, (16.0, 1.0, 16.0), (0.0, -1.0, 0.0), (0.0, 0.0, 0.0, 1.0), d);
        List.range(0, 50) |> List.foldLeft((acc, k) ->
            Data.insertBox(2 + k, false, (0.5, 0.25, 0.5),
                           (-12.0 + 24.0 * rand01(k, 1), 0.3, -12.0 + 24.0 * rand01(k, 2)),
                           quatOf(6.28 * rand01(k, 3), obstacleTilt() * (0.3 * rand01(k, 4) - 0.15)), acc), floor)

    def boxAt(k: Int32, y: Float64, d: Data): Data =
        let c = Int32.modulo(k, 400);
        let s = 0.16 + 0.08 * rand01(k, 5);
        Data.insertBox(100 + k, true, (s, s, s),
                       (-9.5 + Int32.toFloat64(Int32.modulo(c, 20)) + 0.2 * rand01(k, 6) - 0.1, y,
                        -9.5 + Int32.toFloat64(c / 20) + 0.2 * rand01(k, 7) - 0.1),
                       quatOf(6.28 * rand01(k, 8), 0.8 * rand01(k, 9)), d)

    def base(): Data = withStatics(Data.empty(Data.settings(), dt()))

    /// β: 5 層を高さ 3 + 1.0 × 層 に並べて全部一度に落とす。
    def sceneBeta(): Data =
        List.range(0, 2000) |> List.foldLeft((acc, k) -> boxAt(k, 3.0 + Int32.toFloat64(k / 400), acc), base())

    /// α: 400 個の層を足す（高さ 5）。
    def addWave(w: Int32, d: Data): Data =
        List.range(w * 400, w * 400 + 400) |> List.foldLeft((acc, k) -> boxAt(k, 5.0, acc), d)

    /// 1 刻みの時間（ms）と進めた World。
    // WhyNot: let で step を直に束ねない — 純粋な束ねは使う所（時計を読んだ後）まで下げて組まれ、0 ms と出る。時計の間で Ref へ書いて順を止める。
    def timedStep(host: Host, d: Data): (Float64, Data) \ IO = region rc {
        let cell = Ref.fresh(rc, d);
        let start = host#now();
        Ref.put(Step.step(d), cell);
        let after = Ref.get(cell);
        let count = after#steps;
        let ms = host#now() - start;
        (ms + 0.0 * Int64.toFloat64(count), Ref.get(cell))
    }

    /// i 刻み目から total 刻み目まで進め、刻みごとの ms と起きている数を逆順で返す。
    def runSteps(host: Host, alpha: Bool, i: Int32, total: Int32, d: Data, times: List[Float64], awake: List[Int32]): (Data, List[Float64], List[Int32]) \ IO =
        if (i >= total) (d, times, awake)
        else {
            let d1 = if (alpha and Int32.modulo(i, 30) == 0 and i / 30 < 5) addWave(i / 30, d) else d;
            let (ms, d2) = timedStep(host, d1);
            runSteps(host, alpha, i + 1, total, d2, ms :: times, Data.awakeCount(d2) :: awake)
        }

    def percentile(sorted: Vector[Float64], p: Float64): Float64 =
        let n = Vector.length(sorted);
        Vector.get(Int32.min(n - 1, Float64.tryToInt32(Float64.floor(p * Int32.toFloat64(n - 1))) |> Option.getWithDefault(0)), sorted)

    def interval(host: Host, scene: String, rep: Int32, label: String, xs: Vector[Float64], from0: Int32, to0: Int32): Unit \ IO =
        let part = Vector.range(from0, to0) |> Vector.map(i -> Vector.get(i, xs)) |> Vector.toList |> Sort.sortStable |> List.toVector;
        host#emit("[bench] interval {\"scene\":\"${scene}\",\"rep\":${rep},\"range\":\"${label}\",\"p50_ms\":${percentile(part, 0.5)},\"p95_ms\":${percentile(part, 0.95)},\"max_ms\":${percentile(part, 1.0)}}")

    def firstAsleep(awake: Vector[Int32], i: Int32): Int32 =
        if (i >= Vector.length(awake)) -1 else if (Vector.get(i, awake) == 0) i else firstAsleep(awake, i + 1)

    def minY(d: Data): Float64 =
        Vector.range(0, Data.bodyCount(d)) |> Vector.filter(i -> Vector.get(i, d#isDynamic))
            |> Vector.foldLeft((m, i) -> Float64.min(m, Vector.get(i * Data.stateStride() + 1, d#state)), 1.0e9)

    def maxY(d: Data): Float64 =
        Vector.range(0, Data.bodyCount(d)) |> Vector.filter(i -> Vector.get(i, d#isDynamic))
            |> Vector.foldLeft((m, i) -> Float64.max(m, Vector.get(i * Data.stateStride() + 1, d#state)), -1.0e9)

    /// 静かな時間が 0.5 秒に届かない動く体の数。
    def movingCount(d: Data): Int32 =
        Vector.range(0, Data.bodyCount(d)) |> Vector.filter(i -> Vector.get(i, d#isDynamic) and Vector.get(i * Data.stateStride() + 13, d#state) < 0.5) |> Vector.length

    def maxSpeed(d: Data): Float64 =
        Vector.range(0, Data.bodyCount(d)) |> Vector.foldLeft((m, i) ->
            let o = i * Data.stateStride();
            Float64.max(m, PortableMath.sqrt(Vector.get(o + 7, d#state) * Vector.get(o + 7, d#state) + Vector.get(o + 8, d#state) * Vector.get(o + 8, d#state) + Vector.get(o + 9, d#state) * Vector.get(o + 9, d#state))), 0.0)

    /// 静かでない体（最初の 6 つ）の id・高さ・速さ・角速さ。
    def moversText(d: Data): String =
        Vector.range(0, Data.bodyCount(d)) |> Vector.filter(i -> Vector.get(i, d#isDynamic) and Vector.get(i * Data.stateStride() + 13, d#state) < 0.5)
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
        let (d, timesRev, awakeRev) = runSteps(host, alpha, 0, 720, start, Nil, Nil);
        let times = timesRev |> List.reverse |> List.toVector;
        let awake = awakeRev |> List.reverse |> List.toVector;
        interval(host, scene, rep, "0-1s", times, 0, 60);
        interval(host, scene, rep, "1-4s", times, 60, 240);
        interval(host, scene, rep, "4s-", times, 240, 720);
        host#emit("[bench] result {\"scene\":\"${scene}\",\"rep\":${rep},\"awake60\":${Vector.get(59, awake)},\"awake240\":${Vector.get(239, awake)},\"awake720\":${Vector.get(719, awake)},\"firstAsleepStep\":${firstAsleep(awake, 0)},\"minY\":${minY(d)},\"maxY\":${maxY(d)},\"moving\":${movingCount(d)},\"points\":${d#points},\"maxSpeed\":${maxSpeed(d)},\"hash\":\"${Data.stateHash(d)}\"}");
        host#emit("[bench] movers ${scene} ${moversText(d)}")

    // ---- 正しさの目安（1 個が床へ載る・5 段の塔） ----

    def advance(n: Int32, d: Data): Data = if (n <= 0) d else advance(n - 1, Step.step(d))

    def checks(host: Host): Unit \ IO =
        let floor = Data.insertBox(1, false, (16.0, 1.0, 16.0), (0.0, -1.0, 0.0), (0.0, 0.0, 0.0, 1.0), Data.empty(Data.settings(), dt()));
        let one = advance(120, Data.insertBox(10, true, (0.2, 0.2, 0.2), (0.0, 1.0, 0.0), quatOf(0.5, 0.3), floor));
        host#emit("[bench] check {\"name\":\"oneBox\",\"y\":${Vector.get(Data.stateStride() + 1, one#state)},\"expect\":0.2..0.35}");
        let tower = List.range(0, 5) |> List.foldLeft((acc, k) ->
            Data.insertBox(20 + k, true, (0.2, 0.2, 0.2), (0.0, 0.21 + 0.42 * Int32.toFloat64(k), 0.0), (0.0, 0.0, 0.0, 1.0), acc), floor);
        let t = advance(300, tower);
        host#emit("[bench] check {\"name\":\"tower5\",\"y0\":${Vector.get(Data.stateStride() + 1, t#state)},\"y4\":${Vector.get(5 * Data.stateStride() + 1, t#state)},\"x4\":${Vector.get(5 * Data.stateStride(), t#state)},\"expectY4\":1.8}")

    // ---- 場面 γ: 眠った山の上で 1 体だけ起きる ----

    /// 全員眠るまで（上限 limit 刻み）進める。
    def settle(i: Int32, limit: Int32, d: Data): Data =
        if (i >= limit or Data.awakeCount(d) == 0) d else settle(i + 1, limit, Step.step(d))

    /// 眠った World へ体を 1 つ足して 720 刻み流し、区間ごとの時間を出す（γ1 = 山の外で落ち続ける・γ2 = 山の上へ落ちて乗る）。
    def runGamma(host: Host, label: String, rep: Int32, pos: (Float64, Float64, Float64), world: Data): Unit \ IO =
        let start = Data.insertBox(9000, true, (0.2, 0.2, 0.2), pos, (0.0, 0.0, 0.0, 1.0), world);
        let (d, timesRev, awakeRev) = runSteps(host, false, 0, 720, start, Nil, Nil);
        let times = timesRev |> List.reverse |> List.toVector;
        let awake = awakeRev |> List.reverse |> List.toVector;
        interval(host, label, rep, "0-1s", times, 0, 60);
        interval(host, label, rep, "1-4s", times, 60, 240);
        interval(host, label, rep, "4s-", times, 240, 720);
        host#emit("[bench] result {\"scene\":\"${label}\",\"rep\":${rep},\"awake60\":${Vector.get(59, awake)},\"awake240\":${Vector.get(239, awake)},\"awake720\":${Vector.get(719, awake)},\"firstAsleepStep\":${firstAsleep(awake, 0)},\"hash\":\"${Data.stateHash(d)}\"}")

    def gamma(host: Host, reps: Int32): Unit \ IO =
        let world = settle(0, 3000, sceneBeta());
        host#emit("[bench] settled {\"awake\":${Data.awakeCount(world)},\"steps\":${world#steps},\"hash\":\"${Data.stateHash(world)}\"}");
        List.range(0, reps) |> List.forEach(rep -> {
            runGamma(host, "gamma1", rep, (14.0, 1000.0, 14.0), world);
            runGamma(host, "gamma2", rep, (-4.5, 6.0, -4.5), world)
        })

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
