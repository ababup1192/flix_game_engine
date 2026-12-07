// PhysicsWorld3d.Internal.Data — 3D の剛体の World の中身（欄ごとの Vector・体は id の昇順）と、体の作りの中身（BodyOf）。
// 決まり: 回る順は id の順・HashMap を使わない・指紋は Float64 のビット（StateHash）。ゲームからは呼ばない（PhysicsWorld3d が非 pub の enum で包む）。
pub mod PhysicsWorld3d.Internal.Data {
    use PhysicsWorld3d.Internal.Shape.Shape

    /// gravity = 重力（m/s²・y が上向きの座標で既定は (0, -9.8, 0)）・solverSubsteps = 1 刻みを割る回数（soft step）・
    /// sleepLinearThreshold・sleepAngularThreshold = 眠りのしきい（m/s・rad/s）・friction・restitution = 全体で 1 組の摩擦と跳ね返り。
    pub type alias Settings = { gravity = Vec3.Vec3, solverSubsteps = Int32, sleepLinearThreshold = Float64, sleepAngularThreshold = Float64,
                                friction = Float64, restitution = Float64 }

    /// 体の作り（RigidBody3d の中身）。isDynamic = 重力と押し合いで動く（false なら動かない）。
    // WhyNot: RigidBody3d.BodyType で持たない — RigidBody3d → Internal.Data → RigidBody3d の輪になる（2D が Shape2d を分けたのと同じ）。
    pub enum BodyOf {
        case BodyOf({ isDynamic = Bool, position = Vec3.Vec3, rotation = Quat.Quat, shape = Shape })
    }

    pub def bodyOf(isDynamic: Bool, position: Vec3.Vec3, shape: Shape): BodyOf =
        BodyOf.BodyOf({ isDynamic = isDynamic, position = position, rotation = Quat.identity(), shape = shape })

    pub def withRotation(rotation: Quat.Quat, b: BodyOf): BodyOf = match b {
        case BodyOf.BodyOf(r) => BodyOf.BodyOf({ rotation = rotation | r })
    }

    pub def bodyFields(b: BodyOf): { isDynamic = Bool, position = Vec3.Vec3, rotation = Quat.Quat, shape = Shape } = match b {
        case BodyOf.BodyOf(r) => r
    }

    /// 前の刻みの接触の控え: (組の鍵の昇順, 組ごとの 4 枠の特徴, 枠ごとの (法線の衝撃, 接線の衝撃の世界のベクトル 3) の 4 つ組)。
    // WhyNot: Map で持たない — 木への挿し込みと引きが、1 刻みに点の数だけ重さを足す。
    pub type alias Warm = (Vector[Int64], Vector[Int32], Vector[Float64])

    /// 眠った体の控え: (左端の刻みの順に並べた体の番号, 体ごとの AABB(minx maxx miny maxy minz maxz), 一番大きい x の幅)。
    pub type alias Cache = (Vector[Int32], Vector[Float64], Float64)

    pub type alias Data = {
        ids = Vector[Int32], isDynamic = Vector[Bool], isSphere = Vector[Bool], halfs = Vector[Float64],
        state = Vector[Float64], prev = Vector[Float64], asleep = Vector[Bool], group = Vector[Int32], awake = Int32, cache = Cache,
        warm = Warm, settings = Settings, stepSeconds = Float64, steps = Int64, points = Int32, warned = Set[String]
    }

    /// PhysicsWorld3d の中身を包む型。App.Internal.Physics が刻みの秒を読めるよう、PhysicsWorld3d の外でなく Internal に置く（pub の数を増やさない）。
    pub enum WorldOf {
        case WorldOf(Data)
    }

    pub def stepSecondsOfWorld(w: WorldOf): Float64 = match w { case WorldOf.WorldOf(d) => d#stepSeconds }

    /// 位置 3・向き 4（x y z w）・線速度 3・角速度 3・静かな時間 1。
    pub def stateStride(): Int32 = 14
    /// 前の刻みの位置 3・向き 4。
    pub def prevStride(): Int32 = 7
    /// 解き手の体の欄の幅。
    pub def bStride(): Int32 = 36

    /// 既定の設定: 重力 (0, -9.8, 0)・substep 4 回・眠りのしきい 0.08 m/s・0.1 rad/s・摩擦 0.6・跳ね返り 0。
    pub def settings(): Settings =
        { gravity = Vec3.v3(0.0, -9.8, 0.0), solverSubsteps = 4, sleepLinearThreshold = 0.08, sleepAngularThreshold = 0.1,
          friction = 0.6, restitution = 0.0 }

    pub def emptyWarm(): Warm = (Vector.empty(), Vector.empty(), Vector.empty())

    pub def emptyCache(): Cache = (Vector.empty(), Vector.empty(), 0.0)

    pub def empty(s: Settings, stepSeconds: Float64): Data =
        { ids = Vector.empty(), isDynamic = Vector.empty(), isSphere = Vector.empty(), halfs = Vector.empty(), state = Vector.empty(),
          prev = Vector.empty(), asleep = Vector.empty(), group = Vector.empty(), awake = 0, cache = emptyCache(), warm = emptyWarm(),
          settings = s, stepSeconds = stepSeconds, steps = 0i64, points = 0, warned = Set.empty() }

    /// 受けた位置・向き・寸法が NaN・無限大だった時の知らせの文面（テストが先に覚えさせて stderr を黙らせるので pub）。
    pub def nonFiniteLine(): String = "[PhysicsWorld3d] NaN か無限大の位置・向き・寸法を受けた。その体（または値）は捨てて続ける（最初の 1 回だけ言う）"

    /// 同じ文面を 1 回だけ言う（言った文面を warned に覚える）。
    pub def warnOnce(line: String, d: Data): Data =
        if (Set.memberOf(line, d#warned)) d
        else Log.warnThen(line, { warned = Set.insert(line, d#warned) | d })

    /// 各体の id・状態・眠りと、控えの鍵・特徴・衝撃を、Float64 のビットのまま id の順に流した 64 bit の指紋。
    pub def stateHash(d: Data): Int64 =
        let withBodies = Vector.foldLeft((h, x) -> StateHash.combineFloat64(x, h),
                                         Vector.foldLeft((h, id) -> StateHash.combineInt32(id, h), StateHash.start(), d#ids), d#state);
        let withSleep = Vector.foldLeft((h, b) -> StateHash.combineBool(b, h), withBodies, d#asleep);
        let (keys, features, impulses) = d#warm;
        let withWarm = Vector.foldLeft((h, k) -> StateHash.combineInt64(k, h), withSleep, keys)
            |> h0 -> Vector.foldLeft((h, f) -> StateHash.combineInt32(f, h), h0, features)
            |> h1 -> Vector.foldLeft((h, x) -> StateHash.combineFloat64(x, h), h1, impulses);
        StateHash.toInt64(withWarm)
}
