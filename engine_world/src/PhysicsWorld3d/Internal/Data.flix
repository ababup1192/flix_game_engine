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
    pub type alias BodyFields = { isDynamic = Bool, position = Vec3.Vec3, rotation = Quat.Quat, shape = Shape, mass = Option[Float64], material = Option[{friction = Float64, restitution = Float64}], damping = {linear = Float64, angular = Float64} }

    pub enum BodyOf {
        case BodyOf(BodyFields)
    }

    pub def bodyOf(isDynamic: Bool, position: Vec3.Vec3, shape: Shape): BodyOf =
        BodyOf.BodyOf({ isDynamic = isDynamic, position = position, rotation = Quat.identity(), shape = shape, mass = None, material = None, damping = {linear = 0.0, angular = 0.0} })

    pub def withRotation(rotation: Quat.Quat, b: BodyOf): BodyOf = match b {
        case BodyOf.BodyOf(r) => BodyOf.BodyOf({ rotation = rotation | r })
    }

    pub def setMaterial(m: {friction = Float64, restitution = Float64}, b: BodyOf): BodyOf = match b {
        case BodyOf.BodyOf(r) => BodyOf.BodyOf({ material = Some(m) | r })
    }

    pub def setDamping(m: {linear = Float64, angular = Float64}, b: BodyOf): BodyOf = match b {
        case BodyOf.BodyOf(r) => BodyOf.BodyOf({ damping = m | r })
    }

    pub def validProperties(p: Vector[Float64], i: Int32): Bool =
        if (i >= Vector.length(p)) true else {
            let f = Vector.get(i, p);
            let e = Vector.get(i + 1, p);
            ((f == -1.0 and e == -1.0) or (f >= 0.0 and e >= 0.0 and e <= 1.0)) and
            Vector.get(i + 2, p) >= 0.0 and Vector.get(i + 3, p) >= 0.0 and validProperties(p, i + 4)
        }

    pub def custom(p: Vector[Float64], i: Int32): Bool =
        if (i >= Vector.length(p)) false else
            Vector.get(i, p) != -1.0 or Vector.get(i + 2, p) != 0.0 or Vector.get(i + 3, p) != 0.0 or custom(p, i + 4)

    pub def withMass(mass: Float64, b: BodyOf): BodyOf = match b {
        case BodyOf.BodyOf(r) => BodyOf.BodyOf({ mass = Some(mass) | r })
    }

    pub def bodyFields(b: BodyOf): BodyFields = match b {
        case BodyOf.BodyOf(r) => r
    }

    /// 前の刻みの接触の控え: (組の鍵の昇順, 組ごとの 4 枠の特徴, 枠ごとの (法線の衝撃, 接線の衝撃の世界のベクトル 3) の 4 つ組)。
    // WhyNot: Map で持たない — 木への挿し込みと引きが、1 刻みに点の数だけ重さを足す。
    pub type alias Warm = (Vector[Int64], Vector[Int32], Vector[Float64])

    /// 眠った体の控え: (左端の刻みの順に並べた体の番号, 体ごとの AABB(minx maxx miny maxy minz maxz), 一番大きい x の幅)。
    pub type alias Cache = (Vector[Int32], Vector[Float64], Float64)

    /// id は剛体と別の名前空間。配列は id の昇順で保持する。
    pub type alias JointEntry = { id = Int32, joint = Joint3d.Joint3d, reaction = Option[{meanForce = Float64, peak = Float64}] }

    /// massOverrides の 0 は密度 1 の自動計算。固定体は常に 0。
    pub type alias Data = {
        properties = Vector[Float64], massOverrides = Vector[Float64], joints = Vector[JointEntry],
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
        { properties = Vector.empty(), massOverrides = Vector.empty(), joints = Vector.empty(), ids = Vector.empty(), isDynamic = Vector.empty(), isSphere = Vector.empty(), halfs = Vector.empty(), state = Vector.empty(),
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
        let withProps = if (custom(d#properties, 0)) Vector.foldLeft((h, x) -> StateHash.combineFloat64(x, h), withWarm, d#properties) else withWarm;
        let withMass = if (Vector.exists(x -> x != 0.0, d#massOverrides))
            Vector.foldLeft((h, x) -> StateHash.combineFloat64(x, h), withProps, d#massOverrides) else withProps;
        Vector.foldLeft((h, entry) -> {
            let j = entry#joint;
            let (tag, k, c) = jointParts(j#kind);
            let start = if (tag < 3) h else Vector.foldLeft((acc, x) -> StateHash.combineFloat64(x, acc), h, axisValues(j#kind));
            start |> StateHash.combineInt32(entry#id) |> StateHash.combineInt32(j#a) |> StateHash.combineInt32(j#b)
              |> StateHash.combineInt32(tag) |> StateHash.combineFloat64(j#length)
              |> StateHash.combineFloat64(k) |> StateHash.combineFloat64(c)
              |> StateHash.combineFloat64(j#anchorA#x) |> StateHash.combineFloat64(j#anchorA#y) |> StateHash.combineFloat64(j#anchorA#z)
              |> StateHash.combineFloat64(j#anchorB#x) |> StateHash.combineFloat64(j#anchorB#y) |> StateHash.combineFloat64(j#anchorB#z)
        }, withMass, d#joints) |> StateHash.toInt64

    pub def axisOf(kind: Joint3d.Kind): Option[Joint3d.Axis] = match kind {
        case Joint3d.Kind.Hinge(cfg) => Some(cfg)
        case Joint3d.Kind.Slider(cfg) => Some(cfg)
        case _ => None
    }

    pub def axisValues(kind: Joint3d.Kind): Vector[Float64] = match axisOf(kind) {
        case None => Vector.empty()
        case Some(a) => Vector#{a#axis#x, a#axis#y, a#axis#z, a#lower, a#upper, a#speed, a#maxEffort}
    }

    /// ハッシュと保存形式で共通の種別、バネ定数、減衰係数。
    pub def jointParts(kind: Joint3d.Kind): (Int32, Float64, Float64) = match kind {
        case Joint3d.Kind.Hinge(_) => (3, 0.0, 0.0)
        case Joint3d.Kind.Slider(_) => (4, 0.0, 0.0)
        case Joint3d.Kind.Distance => (0, 0.0, 0.0)
        case Joint3d.Kind.Rope => (1, 0.0, 0.0)
        case Joint3d.Kind.Spring(s) => (2, s#stiffness, s#damping)
    }

    /// 不正な値をソルバーに渡さない。固定体同士には自由度がない。
    pub def jointIndices(j: Joint3d.Joint3d, ids: Vector[Int32], dyn: Vector[Bool]): Option[(Int32, Int32)] =
        let finite = Physics.Internal.Keys.isFinite;
        let valid = v -> finite(v#x) and finite(v#y) and finite(v#z);
        let springOk = match j#kind {
            case Joint3d.Kind.Spring(s) => finite(s#stiffness) and s#stiffness > 0.0 and finite(s#damping) and s#damping >= 0.0
            case _ => true
        };
        let lengthOk = match axisOf(j#kind) {
            case None => j#length > 0.0
            case Some(cfg) =>
                let norm = Vec3.dot(cfg#axis, cfg#axis);
                let rangeOk = match j#kind {
                    case Joint3d.Kind.Hinge(_) => cfg#lower >= -1.0 * Num.pi() and cfg#upper <= Num.pi()
                    case _ => true
                };
                j#length == 0.0 and norm > 1.0e-20 and finite(norm) and rangeOk and cfg#lower <= cfg#upper and
                cfg#maxEffort >= 0.0 and not Vector.exists(x -> not finite(x), axisValues(j#kind))
        };
        if (j#a == j#b or not finite(j#length) or not lengthOk or not springOk or not valid(j#anchorA) or not valid(j#anchorB)) None
        else match (Physics.Internal.Keys.indexOf(j#a, ids), Physics.Internal.Keys.indexOf(j#b, ids)) {
            case (Some(a), Some(b)) if Vector.get(a, dyn) or Vector.get(b, dyn) => Some((a, b))
            case _ => None
        }
}
