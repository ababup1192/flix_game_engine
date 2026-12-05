// PhysicsSpike3d.Internal.Data — 3D の剛体の World の中身（SoA の Vector・体は id の昇順）。段 1 で名前だけ PhysicsWorld3d.Internal へ替えて移す。
// 決まり: 回る順は id の順・HashMap を使わない・指紋は Float64 のビット（StateHash）。ゲームからは呼ばない。
pub mod PhysicsSpike3d.Internal.Data {
    use fge::StateHash

    pub type alias Settings = { gravityY = Float64, solverSubsteps = Int32, sleepLinearThreshold = Float64, sleepAngularThreshold = Float64,
                                friction = Float64, restitution = Float64 }

    /// 前の刻みの接触の控え: (組の鍵の昇順, 組ごとの 4 枠の特徴, 枠ごとの (法線の衝撃, 接線の衝撃の世界のベクトル 3) の 4 つ組)。
    pub type alias Warm = (Vector[Int64], Vector[Int32], Vector[Float64])

    /// 眠った体の控え: (左端の刻みの順に並べた体の番号, 体ごとの AABB(minx maxx miny maxy minz maxz), 一番大きい x の幅)。
    pub type alias Cache = (Vector[Int32], Vector[Float64], Float64)

    pub type alias Data = {
        ids = Vector[Int32], isDynamic = Vector[Bool], halfs = Vector[Float64],
        state = Vector[Float64], prev = Vector[Float64], asleep = Vector[Bool], group = Vector[Int32], awake = Int32, cache = Cache,
        warm = Warm, settings = Settings, stepSeconds = Float64, steps = Int64, points = Int32
    }

    /// 位置 3・向き 4（x y z w）・線速度 3・角速度 3・静かな時間 1。
    pub def stateStride(): Int32 = 14
    /// 前の刻みの位置 3・向き 4。
    pub def prevStride(): Int32 = 7
    /// 解き手の体の欄の幅（Solver が使う）。
    pub def bStride(): Int32 = 36

    pub def settings(): Settings =
        { gravityY = -9.8, solverSubsteps = 4, sleepLinearThreshold = 0.08, sleepAngularThreshold = 0.1, friction = 0.6, restitution = 0.0 }

    pub def emptyWarm(): Warm = (Vector.empty(), Vector.empty(), Vector.empty())

    pub def empty(s: Settings, stepSeconds: Float64): Data =
        { ids = Vector.empty(), isDynamic = Vector.empty(), halfs = Vector.empty(), state = Vector.empty(), prev = Vector.empty(),
          asleep = Vector.empty(), group = Vector.empty(), awake = 0, cache = (Vector.empty(), Vector.empty(), 0.0), warm = emptyWarm(), settings = s, stepSeconds = stepSeconds, steps = 0i64, points = 0 }

    pub def pairKey(a: Int32, b: Int32): Int64 =
        Int64.bitwiseOr(Int64.leftShift(Int32.toInt64(a), 32), Int64.bitwiseAnd(Int32.toInt64(b), 4294967295i64))

    pub def pairA(key: Int64): Int32 = Int64.tryToInt32(Int64.rightShift(key, 32)) |> Option.getWithDefault(0)

    pub def pairB(key: Int64): Int32 =
        let low = Int64.bitwiseAnd(key, 4294967295i64);
        Int64.tryToInt32(if (low > 2147483647i64) low - 4294967296i64 else low) |> Option.getWithDefault(0)

    /// 並んだ keys の lo〜hi から key の位置（無ければ -1）。
    pub def searchKey(key: Int64, keys: Vector[Int64], lo: Int32, hi: Int32): Int32 =
        if (lo > hi) -1
        else {
            let mid = lo + (hi - lo) / 2;
            let k = Vector.get(mid, keys);
            if (k == key) mid else if (k < key) searchKey(key, keys, mid + 1, hi) else searchKey(key, keys, lo, mid - 1)
        }

    /// id の体の位置（無ければ 0）。
    pub def indexOfId(id: Int32, d: Data): Int32 = Vector.findIndexOf(x -> x == id, d#ids) |> Option.getWithDefault(0)

    pub def bodyCount(d: Data): Int32 = Vector.length(d#ids)

    pub def dynamicCount(d: Data): Int32 = Vector.count(x -> x, d#isDynamic)

    /// 起きている動く体の数。
    pub def awakeCount(d: Data): Int32 = d#awake

    /// 体を 1 つ足す（id は今ある物より大きい昇順で足す）。向きは (x, y, z, w)。
    pub def insertBox(id: Int32, dynamic: Bool, half: (Float64, Float64, Float64), pos: (Float64, Float64, Float64),
                      rot: (Float64, Float64, Float64, Float64), d: Data): Data =
        let (hx, hy, hz) = half;
        let (px, py, pz) = pos;
        let (qx, qy, qz, qw) = rot;
        let pose = Vector#{px, py, pz, qx, qy, qz, qw};
        { ids = Vector.append(d#ids, Vector#{id}), isDynamic = Vector.append(d#isDynamic, Vector#{dynamic}),
          halfs = Vector.append(d#halfs, Vector#{hx, hy, hz}),
          state = Vector.append(d#state, Vector#{px, py, pz, qx, qy, qz, qw, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0}),
          prev = Vector.append(d#prev, pose), asleep = Vector.append(d#asleep, Vector#{false}), group = Vector.append(d#group, Vector#{-1}),
          awake = d#awake + (if (dynamic) 1 else 0) | d }

    /// 各体の id・状態・眠りと、控えの鍵・特徴・衝撃を、Float64 のビットのまま id の順に流した 64 bit の指紋。
    pub def stateHash(d: Data): Int64 =
        let withBodies = Vector.foldLeft((h, x) -> StateHash.mixFloat64(x, h),
                                         Vector.foldLeft((h, id) -> StateHash.mixInt32(id, h), StateHash.start(), d#ids), d#state);
        let withSleep = Vector.foldLeft((h, b) -> StateHash.mixBool(b, h), withBodies, d#asleep);
        let (keys, features, impulses) = d#warm;
        let withWarm = Vector.foldLeft((h, k) -> StateHash.mixInt64(k, h), withSleep, keys)
            |> h0 -> Vector.foldLeft((h, f) -> StateHash.mixInt32(f, h), h0, features)
            |> h1 -> Vector.foldLeft((h, x) -> StateHash.mixFloat64(x, h), h1, impulses);
        StateHash.toInt64(withWarm)
}
