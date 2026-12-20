// PhysicsWorld3d — 3D の剛体の物理の World（Rapier の PhysicsPipeline・Avian の物理に当たる不変の値）。
// ゲームの World の欄に 1 つ置き、App.addPhysics3d が遊びの時計で貯めた固定刻みで step する（ゲームは step を呼ばない）。
// 体の id はゲームの EntityId。形は箱と球。ヒンジ・凸包・mesh・CCD・カプセル・kinematic・sensor・cast は無い（最小版）。
// 単位は m・秒・kg で、y が上（Scene3d と同じ右手系）。既定の質量は形の体積 × 密度 1。
// 決まり（docs/physics.md）: 同じ入力の World は JVM と wasm で同じビット・足す順によらない・巻き戻しても同じ。
// 位置の持ち主はここだけ。ゲームの store に位置を写して 2 か所に持たない（読むのは bodyOf・bodies）。
pub mod PhysicsWorld3d {
    use PhysicsWorld3d.Internal.Data.Data

    /// 物理の World。作るのは empty、変えるのは insert・remove・updateBodies・insertJoint・removeJoint・step（どれも新しい World を返す）。
    pub type alias PhysicsWorld3d = PhysicsWorld3d.Internal.Data.WorldOf

    /// gravity = 重力（m/s²）・solverSubsteps = 1 刻みを割る回数（soft step）・sleepLinearThreshold・sleepAngularThreshold = 眠りのしきい（m/s・rad/s）・
    /// friction・restitution = 全体で 1 組の摩擦係数と跳ね返り係数（材質の表は後の段）。
    pub type alias Settings = PhysicsWorld3d.Internal.Data.Settings

    /// 読む口が返す体 1 つ（bodyOf・bodies）。向きは長さ 1 の四元数・角速度は rad/s（世界の軸）。
    pub type alias BodyState = { id = EntityId, bodyType = RigidBody3d.BodyType, position = Vec3.Vec3, rotation = Quat.Quat,
                                 linearVelocity = Vec3.Vec3, angularVelocity = Vec3.Vec3, isSleeping = Bool }

    /// 既定の設定: 重力 (0, -9.8, 0)・substep 4 回・眠りのしきい 0.08 m/s・0.1 rad/s・摩擦 0.6・跳ね返り 0。
    pub def settings(): Settings = PhysicsWorld3d.Internal.Data.settings()

    def data(w: PhysicsWorld3d): Data = match w { case PhysicsWorld3d.Internal.Data.WorldOf.WorldOf(d) => d }

    def worldOf(d: Data): PhysicsWorld3d = PhysicsWorld3d.Internal.Data.WorldOf.WorldOf(d)

    /// 空の World。stepSeconds は 1 刻みの秒（App.withFixedStep と同じ値。App.addPhysics3d がこの値と合っているか確かめる）。
    /// 刻みを World が持つので、step は dt を受けない（可変の dt で物理を進められない）。
    pub def empty(s: Settings, stepSeconds: Float64): PhysicsWorld3d =
        let step = if (stepSeconds > 0.0 and Physics.Internal.Keys.isFinite(stepSeconds)) stepSeconds
                   else Log.fellBackThen("PhysicsWorld3d", "empty", "1/60 秒", "刻みが 0 以下か NaN・無限大（${stepSeconds}）", 1.0 / 60.0);
        worldOf(PhysicsWorld3d.Internal.Data.empty(validSettings(s), step))

    def validSettings(s: Settings): Settings =
        let finite = Physics.Internal.Keys.isFinite;
        let ok = finite(s#gravity#x) and finite(s#gravity#y) and finite(s#gravity#z) and s#solverSubsteps >= 1 and s#solverSubsteps <= 64
                 and finite(s#sleepLinearThreshold) and finite(s#sleepAngularThreshold)
                 and finite(s#friction) and s#friction >= 0.0 and finite(s#restitution) and s#restitution >= 0.0;
        if (ok) s else Log.fellBackThen("PhysicsWorld3d", "Settings", "PhysicsWorld3d.settings()", "重力が NaN・無限大か、solverSubsteps が 1〜64 の外か、摩擦・跳ね返りが負", settings())

    // ── 足す・消す ──

    /// 体を足す。質量未指定なら密度 1。触れて眠っている島は起こす。同じ id がもう居れば置き換える。
    /// 位置が NaN・無限大なら 0 にして、向きが使えなければ回さない向きにして 1 回言う。寸法が 0 以下か NaN・無限大なら足さない。
    /// 1 回で体の数ぶんの写しがかかる（不変の Vector）。数百個を毎フレーム足し引きせず、足すのは起動・面の切り替え・合わさった時に。
    pub def insert(id: EntityId, body: RigidBody3d.RigidBody3d, w: PhysicsWorld3d): PhysicsWorld3d =
        let d = data(w);
        let f = PhysicsWorld3d.Internal.Data.bodyFields(body);
        let mass = if (f#isDynamic) f#mass else None;
        let kg = Option.getWithDefault(0.0, mass);
        let m = Option.getWithDefault({friction = -1.0, restitution = -1.0}, f#material);
        let props = Vector#{m#friction, m#restitution, f#damping#linear, f#damping#angular};
        if (((match f#material { case Some(_) => true case None => false }) and m#friction < 0.0) or Vector.exists(x -> not Physics.Internal.Keys.isFinite(x), props) or not PhysicsWorld3d.Internal.Data.validProperties(props, 0))
            worldOf(PhysicsWorld3d.Internal.Data.warnOnce("[PhysicsWorld3d] 材質または減衰率が不正です", d))
        else if (mass != None and (not Physics.Internal.Keys.isFinite(kg) or kg <= 0.0 or not Physics.Internal.Keys.isFinite(1.0 / kg)))
            worldOf(PhysicsWorld3d.Internal.Data.warnOnce("[PhysicsWorld3d] 質量が不正なため剛体を追加できません", d))
        else if (not PhysicsWorld3d.Internal.Shape.isValid(f#shape)) worldOf(PhysicsWorld3d.Internal.Data.warnOnce(PhysicsWorld3d.Internal.Data.nonFiniteLine(), d))
        else {
            let base = Physics.Internal.Keys.indexOf(id, d#ids) |> Option.map(_ -> data(remove(id, w))) |> Option.getWithDefault(d);
            let (pos, q, base1) = cleanPose(f#position, f#rotation, base);
            let (hx, hy, hz) = PhysicsWorld3d.Internal.Shape.halfOf(f#shape);
            worldOf(PhysicsWorld3d.Internal.Step.insertBody(id, kg, props, f#isDynamic, PhysicsWorld3d.Internal.Shape.isSphere(f#shape), (hx, hy, hz),
                                                           (pos#x, pos#y, pos#z), (q#x, q#y, q#z, q#w), base1))
        }

    /// 位置（NaN・無限大は 0）と向き（使えなければ回さない・ほぼ長さ 1 ならそのまま・それ以外は長さ 1 へ）。
    // WhyNot: ほぼ長さ 1 の向きを割り直さない — 割ると 1 ビット違うだけの向きで指紋が変わる。長さのずれは毎刻みの積分が長さ 1 へ戻す。
    def cleanPose(p: Vec3.Vec3, q: Quat.Quat, d: Data): (Vec3.Vec3, Quat.Quat, Data) =
        let finite = Physics.Internal.Keys.isFinite;
        let posOk = finite(p#x) and finite(p#y) and finite(p#z);
        let len2 = q#x * q#x + q#y * q#y + q#z * q#z + q#w * q#w;
        let rotOk = finite(len2) and len2 > 1.0e-12;
        let clean = x -> if (finite(x)) x else 0.0;
        let pos = if (posOk) p else Vec3.v3(clean(p#x), clean(p#y), clean(p#z));
        let rot = if (not rotOk) Quat.identity()
                  else if (Float64.abs(len2 - 1.0) < 1.0e-9) q
                  else { let len = PortableMath.sqrt(len2); { x = q#x / len, y = q#y / len, z = q#z / len, w = q#w / len } };
        (pos, rot, if (posOk and rotOk) d else PhysicsWorld3d.Internal.Data.warnOnce(PhysicsWorld3d.Internal.Data.nonFiniteLine(), d))

    /// 体を消す（居なければそのまま）。触れていた眠った島は起こす。
    /// insert と同じく 1 回で体の数ぶんの写しがかかる。
    pub def remove(id: EntityId, w: PhysicsWorld3d): PhysicsWorld3d =
        worldOf(PhysicsWorld3d.Internal.Step.removeBody(id, data(w)))

    /// ジョイントを追加する。同じ id は置換。不正な指定なら変更しない。
    pub def insertJoint(id: Int32, joint: Joint3d.Joint3d, w: PhysicsWorld3d): PhysicsWorld3d =
        worldOf(PhysicsWorld3d.Internal.Step.insertJoint(id, joint, data(w)))

    /// 直近の固定ステップの軸力 (N)。meanForce は引張が正、圧縮が負。peak はサブステップごとの絶対値の最大。
    pub def jointReactionOf(id: Int32, w: PhysicsWorld3d): Option[{meanForce = Float64, peak = Float64}] =
        match Vector.find(e -> e#id == id, data(w)#joints) {
            case None => None
            case Some(entry) if entry#joint#length > 0.0 => entry#reaction
            case Some(_) => None
        }

    /// 距離・ロープ・バネの軸力を id 昇順でまとめて読む。未計測のジョイントも None で含める。
    pub def jointReactions(w: PhysicsWorld3d): Vector[{id = Int32, reaction = Option[{meanForce = Float64, peak = Float64}]}] =
        Vector.filter(entry -> entry#joint#length > 0.0, data(w)#joints)
        |> Vector.map(entry -> { id = entry#id, reaction = entry#reaction })

    /// ヒンジの目標角速度 (rad/s) またはスライダーの目標速度 (m/s) を変える。負値で逆転。
    /// 可動範囲がないジョイント・対象外の id・非有限値は無視する。
    pub def setMotorSpeed(id: Int32, speed: Float64, w: PhysicsWorld3d): PhysicsWorld3d =
        if (not Physics.Internal.Keys.isFinite(speed)) w
        else updateMotor(id, cfg -> { speed = speed | cfg }, w)

    /// ヒンジのトルク上限 (N·m) またはスライダーの力の上限 (N) を変える。0 で駆動を切る。
    /// 負値・非有限値・可動範囲がないジョイント・対象外の id は無視する。
    pub def setMotorMaxEffort(id: Int32, maxEffort: Float64, w: PhysicsWorld3d): PhysicsWorld3d =
        if (maxEffort < 0.0 or not Physics.Internal.Keys.isFinite(maxEffort)) w
        else updateMotor(id, cfg -> { maxEffort = maxEffort | cfg }, w)

    /// 接続中の体はスリープしない。再挿入せず、設定だけをその場の順序で差し替える。
    def updateMotor(id: Int32, edit: Joint3d.Axis -> Joint3d.Axis, w: PhysicsWorld3d): PhysicsWorld3d =
        let axis = jointOf(id, w) |> Option.flatMap(joint -> PhysicsWorld3d.Internal.Data.axisOf(joint#kind));
        match axis {
            case Some(cfg) if cfg#lower < cfg#upper =>
                let next = edit(cfg);
                // キーを押し続けて同じ指令が届く間はジョイントの配列を作り直さない。
                if (cfg#speed == next#speed and cfg#maxEffort == next#maxEffort) w else
                    let d = data(w);
                    let joints = Vector.map(entry -> {
                        if (entry#id != id) entry else
                            let kind = match entry#joint#kind {
                                case Joint3d.Kind.Hinge(_) => Joint3d.Kind.Hinge(next)
                                case Joint3d.Kind.Slider(_) => Joint3d.Kind.Slider(next)
                                case other => other
                            };
                            { joint = { kind = kind | entry#joint } | entry }
                    }, d#joints);
                    worldOf({ joints = joints | d })
            case _ => w
        }

    /// 距離・ロープ・バネの長さを変更する。存在しない id と不正な長さは無視。
    pub def setJointLength(id: Int32, length: Float64, w: PhysicsWorld3d): PhysicsWorld3d =
        let d = data(w);
        if (length <= 0.0 or not Physics.Internal.Keys.isFinite(length)) w else
            worldOf({ joints = Vector.map(e -> if (e#id != id or e#joint#length == 0.0 or e#joint#length == length) e else
                { reaction = None, joint = { length = length | e#joint } | e }, d#joints) | d })

    /// ジョイントを解除する。剛体の削除・置換時は、その剛体につながるジョイントも解除される。
    pub def removeJoint(id: Int32, w: PhysicsWorld3d): PhysicsWorld3d =
        let d = data(w);
        worldOf({ joints = Vector.filter(entry -> entry#id != id, d#joints) | d })

    /// 同時に破断したジョイントをまとめて解除する。重複や未登録の id は無視する。
    pub def removeJoints(ids: List[Int32], w: PhysicsWorld3d): PhysicsWorld3d = match ids {
        case Nil => w
        case id :: Nil => removeJoint(id, w)
        case _ =>
            let d = data(w);
            let sorted = Sort.sortStable(ids) |> List.toVector;
            worldOf({ joints = Vector.filter(entry -> Option.isEmpty(Physics.Internal.Keys.indexOf(entry#id, sorted)), d#joints) | d })
    }

    /// 指定したジョイントの設定を返す。解除済みなら None。
    pub def jointOf(id: Int32, w: PhysicsWorld3d): Option[Joint3d.Joint3d] =
        Vector.find(entry -> entry#id == id, data(w)#joints) |> Option.map(entry -> entry#joint)

    // ── 1 刻み ──

    /// 1 刻み進める（刻みは empty で決めた秒）。ゲームは呼ばない — App.addPhysics3d が遊びの時計で貯めた固定刻みで呼ぶ（lint-forbid の physics-step-direct）。
    /// 中で NaN・無限大になった体は消して 1 回言う。
    pub def step(w: PhysicsWorld3d): PhysicsWorld3d =
        let (stepped, broken) = PhysicsWorld3d.Internal.Step.step(data(w));
        if (List.isEmpty(broken)) worldOf(stepped)
        else {
            let warned = PhysicsWorld3d.Internal.Data.warnOnce("[PhysicsWorld3d] 体の位置か速さが NaN・無限大になったので消した（最初の 1 回だけ言う）", stepped);
            List.foldLeft((acc, id) -> remove(id, acc), worldOf(warned), broken)
        }

    // ── 読む ──

    /// 1 体だけ読む。存在しない id は None。
    pub def bodyOf(id: EntityId, w: PhysicsWorld3d): Option[BodyState] =
        let d = data(w);
        Physics.Internal.Keys.indexOf(id, d#ids) |> Option.map(i ->
            readBody(d#ids, d#isDynamic, d#asleep, d#state, i * PhysicsWorld3d.Internal.Data.stateStride(), i))

    def readBody(ids: Vector[Int32], isDyn: Vector[Bool], asleep: Vector[Bool], st: Vector[Float64], o: Int32, i: Int32): BodyState =
        {
            id = Vector.get(i, ids),
            bodyType = if (Vector.get(i, isDyn)) RigidBody3d.BodyType.Dynamic else RigidBody3d.BodyType.Fixed,
            position = Vec3.v3(Vector.get(o, st), Vector.get(o + 1, st), Vector.get(o + 2, st)),
            rotation = { x = Vector.get(o + 3, st), y = Vector.get(o + 4, st), z = Vector.get(o + 5, st), w = Vector.get(o + 6, st) },
            linearVelocity = Vec3.v3(Vector.get(o + 7, st), Vector.get(o + 8, st), Vector.get(o + 9, st)),
            angularVelocity = Vec3.v3(Vector.get(o + 10, st), Vector.get(o + 11, st), Vector.get(o + 12, st)),
            isSleeping = Vector.get(i, asleep)
        }

    def boundsOf(i: Int32, d: PhysicsWorld3d.Internal.Data.Data): (Vec3.Vec3, Vec3.Vec3, Quat.Quat) =
        let o = i * PhysicsWorld3d.Internal.Data.stateStride();
        let at = k -> Vector.get(o + k, d#state);
        let half = k -> Vector.get(i * 3 + k, d#halfs);
        (Vec3.v3(at(0), at(1), at(2)), Vec3.v3(half(0), half(1), half(2)), {x = at(3), y = at(4), z = at(5), w = at(6)})

    def boxAt(p: Vec3.Vec3, half: Vec3.Vec3, q: Quat.Quat): CollisionShape3d.Box3d =
        { center = p | CollisionShape3d.transformBox(Quat.toMat4(q), CollisionShape3d.box3d(Vec3.zero(), half)) }

    /// 球・回転箱をレイで調べる。同距離では id が小さい方を優先。
    pub def raycast(ray: Ray3d.Ray3d, maxDistance: Float64, w: PhysicsWorld3d): Option[{id = EntityId, hit = Ray3d.RayHit}] =
        let d = data(w);
        Vector.range(0, Vector.length(d#ids)) |> Vector.foldLeft((best, i) -> {
            let (p, half, q) = boundsOf(i, d);
            let found = if (Vector.get(i, d#isSphere)) Ray3d.hitSphere(ray, maxDistance, {center = p, radius = half#x})
                        else Ray3d.hitBox(ray, maxDistance, boxAt(p, half, q));
            match (best, found) {
                case (_, None) => best
                case (Some(prev), Some(hit)) if prev#hit#distance <= hit#distance => best
                case (_, Some(hit)) => Some({id = Vector.get(i, d#ids), hit = hit})
            }
        }, None)

    /// 検索球の内部と重なる剛体の id を昇順で返す。接するだけの物は含めない。
    pub def overlapSphere(center: Vec3.Vec3, radius: Float64, w: PhysicsWorld3d): Vector[EntityId] =
        let d = data(w);
        if (radius <= 0.0 or not Physics.Internal.Keys.isFinite(radius)) Vector.empty() else
            Vector.range(0, Vector.length(d#ids)) |> Vector.filter(i -> {
                let (p, half, q) = boundsOf(i, d);
                if (Vector.get(i, d#isSphere)) Vec3.length(Vec3.sub(center, p)) < radius + half#x
                else CollisionShape3d.sphereDepth(boxAt(p, half, q), center, radius) > 0.0
            }) |> Vector.map(i -> Vector.get(i, d#ids))

    /// 直前の解決で法線方向の力積があったペア。スリープ中の幾何的な接触は対象外。
    pub def impacts(w: PhysicsWorld3d): Vector[{a = EntityId, b = EntityId, impulse = Float64}] =
        let (keys, _, values) = data(w)#warm;
        Vector.range(0, Vector.length(keys)) |> Vector.map(i -> {
            let key = Vector.get(i, keys);
            let o = i * 16;
            {a = Physics.Internal.Keys.pairA(key), b = Physics.Internal.Keys.pairB(key),
             impulse = Vector.get(o, values) + Vector.get(o + 4, values) + Vector.get(o + 8, values) + Vector.get(o + 12, values)}
        }) |> Vector.filter(c -> c#impulse > 0.0)

    /// 前後のステップで力積を受けたペアの変化。
    pub def collisionEvents(before: PhysicsWorld3d, after: PhysicsWorld3d): {started = Vector[{a = EntityId, b = EntityId, impulse = Float64}], stopped = Vector[{a = EntityId, b = EntityId, impulse = Float64}]} =
        let old = impacts(before);
        let now = impacts(after);
        let diff = (xs, ys) -> Vector.filter(c -> not Vector.exists(p -> p#a == c#a and p#b == c#b, ys), xs);
        {started = diff(now, old), stopped = diff(old, now)}

    /// SetVelocity は動体の線速度と角速度。SetPose は位置と向き、Translate は相対移動（固定体にも使える）。
    pub enum BodyUpdate {
        case ApplyForce(EntityId, Vec3.Vec3)
        case ApplyImpulse(EntityId, Vec3.Vec3)
        case ApplyTorque(EntityId, Vec3.Vec3)
        case ApplyAngularImpulse(EntityId, Vec3.Vec3)
        case ApplyForceAt(EntityId, {point = Vec3.Vec3, value = Vec3.Vec3})
        case ApplyImpulseAt(EntityId, {point = Vec3.Vec3, value = Vec3.Vec3})
        case SetVelocity(EntityId, Vec3.Vec3, Vec3.Vec3)
        case SetPose(EntityId, Vec3.Vec3, Quat.Quat)
        case Translate(List[EntityId], Vec3.Vec3)
    }

    /// リスト順にまとめて適用する。存在しない id と固定体への速度指定は無視。姿勢変更は補間の始点も移す。
    pub def updateBodies(changes: List[BodyUpdate], w: PhysicsWorld3d): PhysicsWorld3d =
        if (List.isEmpty(changes)) w else region rc {
            let d = data(w);
            let st = Vector.toArray(rc, d#state);
            let prev = Vector.toArray(rc, d#prev);
            let stride = PhysicsWorld3d.Internal.Data.stateStride();
            let touched = MutList.empty(rc);
            let valid = v -> Physics.Internal.Keys.isFinite(v#x) and Physics.Internal.Keys.isFinite(v#y) and Physics.Internal.Keys.isFinite(v#z);
            let pose = (i, p, q, acc) -> {
                let (pos, rot, next) = cleanPose(p, q, acc);
                let o = i * stride;
                writePose(st, o, pos, rot);
                writePose(prev, i * 7, pos, rot);
                Array.put(0.0, o + 13, st);
                MutList.push(i, touched);
                next
            };
            let scratch = Array.repeat(rc, PhysicsWorld3d.Internal.Data.bStride(), 0.0);
            let push = (id, v, dt, angular, point, acc) -> match Physics.Internal.Keys.indexOf(id, d#ids) {
                case Some(i) if Vector.get(i, d#isDynamic) =>
                    let o = i * stride;
                    let pos = Vec3.v3(Array.get(o, st), Array.get(o + 1, st), Array.get(o + 2, st));
                    let j = Vec3.v3(v#x * dt, v#y * dt, v#z * dt);
                    let t = if (angular) j else Vec3.cross(Vec3.sub(Option.getWithDefault(pos, point), pos), j);
                    Array.put(Array.get(o + 3, st), 3, scratch);
                    Array.put(Array.get(o + 4, st), 4, scratch);
                    Array.put(Array.get(o + 5, st), 5, scratch);
                    Array.put(Array.get(o + 6, st), 6, scratch);
                    Array.put(Array.get(o + 10, st), 10, scratch);
                    Array.put(Array.get(o + 11, st), 11, scratch);
                    Array.put(Array.get(o + 12, st), 12, scratch);
                    PhysicsWorld3d.Internal.Step.loadMass(d, i, scratch, 0);
                    PhysicsWorld3d.Internal.Solver.spin(scratch, 0, 1.0, t#x, t#y, t#z);
                    let inv = if (angular) 0.0 else Array.get(13, scratch);
                    let vel = Vec3.v3(Array.get(o + 7, st) + j#x * inv, Array.get(o + 8, st) + j#y * inv, Array.get(o + 9, st) + j#z * inv);
                    let spin = Vec3.v3(Array.get(10, scratch), Array.get(11, scratch), Array.get(12, scratch));
                    if (not valid(vel) or not valid(spin)) PhysicsWorld3d.Internal.Data.warnOnce(PhysicsWorld3d.Internal.Data.nonFiniteLine(), acc)
                    else {
                        writeVector(st, o + 7, vel);
                        writeVector(st, o + 10, spin);
                        Array.put(0.0, o + 13, st);
                        if (Vector.get(i, d#asleep)) MutList.push(i, touched) else ();
                        acc
                    }
                case _ => acc
            };
            let updated = List.foldLeft((acc, change) -> match change {
                case BodyUpdate.ApplyForce(id, v) => push(id, v, d#stepSeconds, false, None, acc)
                case BodyUpdate.ApplyImpulse(id, v) => push(id, v, 1.0, false, None, acc)
                case BodyUpdate.ApplyTorque(id, v) => push(id, v, d#stepSeconds, true, None, acc)
                case BodyUpdate.ApplyAngularImpulse(id, v) => push(id, v, 1.0, true, None, acc)
                case BodyUpdate.ApplyForceAt(id, v) => push(id, v#value, d#stepSeconds, false, Some(v#point), acc)
                case BodyUpdate.ApplyImpulseAt(id, v) => push(id, v#value, 1.0, false, Some(v#point), acc)
                case BodyUpdate.SetVelocity(id, v, spin) => match Physics.Internal.Keys.indexOf(id, d#ids) {
                    case Some(i) if Vector.get(i, d#isDynamic) =>
                        if (not valid(v) or not valid(spin)) PhysicsWorld3d.Internal.Data.warnOnce(PhysicsWorld3d.Internal.Data.nonFiniteLine(), acc)
                        else {
                            let o = i * stride;
                            writeVector(st, o + 7, v);
                            writeVector(st, o + 10, spin);
                            Array.put(0.0, o + 13, st);
                            if (Vector.get(i, d#asleep)) MutList.push(i, touched) else ();
                            acc
                        }
                    case _ => acc
                }
                case BodyUpdate.SetPose(id, p, q) => match Physics.Internal.Keys.indexOf(id, d#ids) {
                    case Some(i) => pose(i, p, q, acc)
                    case None => acc
                }
                case BodyUpdate.Translate(ids, delta) => List.foldLeft((base, id) -> match Physics.Internal.Keys.indexOf(id, d#ids) {
                    case None => base
                    case Some(i) =>
                        let o = i * stride;
                        let p = Vec3.v3(Array.get(o, st) + delta#x, Array.get(o + 1, st) + delta#y, Array.get(o + 2, st) + delta#z);
                        let q = { x = Array.get(o + 3, st), y = Array.get(o + 4, st), z = Array.get(o + 5, st), w = Array.get(o + 6, st) };
                        pose(i, p, q, base)
                }, acc, ids)
            }, d, changes);
            let next = { state = Array.toVector(st), prev = Array.toVector(prev) | updated };
            worldOf(PhysicsWorld3d.Internal.Step.afterMove(d, next, MutList.toVector(touched)))
        }

    def writeVector(st: Array[Float64, r], o: Int32, v: Vec3.Vec3): Unit \ Write[r] = {
        Array.put(v#x, o, st); Array.put(v#y, o + 1, st); Array.put(v#z, o + 2, st)
    }

    def writePose(st: Array[Float64, r], o: Int32, p: Vec3.Vec3, q: Quat.Quat): Unit \ Write[r] = {
        writeVector(st, o, p);
        Array.put(q#x, o + 3, st); Array.put(q#y, o + 4, st); Array.put(q#z, o + 5, st); Array.put(q#w, o + 6, st)
    }

    /// 全部の体の今の状態（id の順）。Fixed の体も返す。id の集合は消えることがある（NaN の体は消す）ので、毎コマ id で引き直す。
    /// 1 回で体の数ぶんの record を作る。
    pub def bodies(w: PhysicsWorld3d): Vector[BodyState] =
        let d = data(w);
        let n = Vector.length(d#ids);
        let st = d#state;
        let ids = d#ids;
        let isDyn = d#isDynamic;
        let asleep = d#asleep;
        let stride = PhysicsWorld3d.Internal.Data.stateStride();
        region rc {
            let out = Array.repeat(rc, n, {
                id = 0, bodyType = RigidBody3d.BodyType.Fixed,
                position = Vec3.zero(), rotation = Quat.identity(),
                linearVelocity = Vec3.zero(), angularVelocity = Vec3.zero(),
                isSleeping = false
            });
            fillBodies(ids, isDyn, asleep, st, stride, out, 0, n);
            Array.toVector(out)
        }

    def fillBodies(ids: Vector[Int32], isDyn: Vector[Bool], asleep: Vector[Bool], st: Vector[Float64],
                   stride: Int32, out: Array[BodyState, r], i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) ()
        else {
            let o = i * stride;
            Array.put(readBody(ids, isDyn, asleep, st, o, i), i, out);
            fillBodies(ids, isDyn, asleep, st, stride, out, i + 1, n)
        }

    /// 描く用の姿勢: 前の刻みと今の刻みの間（alpha = 0〜1・ViewCtx#physicsAlpha）。位置は線形・向きは nlerp（短い側の弧）。居なければ None。
    // WhyNot: Quat.slerp を呼ばない — 三角関数で JVM と wasm のビットが分かれる（描くだけの値でも、物理のファイルに Num の三角関数を置かない）。
    pub def interpolatedPoseOf(id: EntityId, alpha: Float64, w: PhysicsWorld3d): Option[(Vec3.Vec3, Quat.Quat)] =
        let d = data(w);
        Physics.Internal.Keys.indexOf(id, d#ids) |> Option.map(i -> poseAt(i, Num.clamp01(alpha), d))

    def poseAt(i: Int32, a: Float64, d: Data): (Vec3.Vec3, Quat.Quat) =
        let so = i * PhysicsWorld3d.Internal.Data.stateStride();
        let po = i * PhysicsWorld3d.Internal.Data.prevStride();
        let cur = k -> Vector.get(so + k, d#state);
        let old = k -> Vector.get(po + k, d#prev);
        let current = (Vec3.v3(cur(0), cur(1), cur(2)), { x = cur(3), y = cur(4), z = cur(5), w = cur(6) });
        if (Vector.get(i, d#asleep) or not Vector.get(i, d#isDynamic)) current
        else {
            let lerp = k -> old(k) + (cur(k) - old(k)) * a;
            let dot = old(3) * cur(3) + old(4) * cur(4) + old(5) * cur(5) + old(6) * cur(6);
            let sg = if (dot < 0.0) -1.0 else 1.0;
            let qx = old(3) * (1.0 - a) + cur(3) * sg * a;
            let qy = old(4) * (1.0 - a) + cur(4) * sg * a;
            let qz = old(5) * (1.0 - a) + cur(5) * sg * a;
            let qw = old(6) * (1.0 - a) + cur(6) * sg * a;
            let len = PortableMath.sqrt(qx * qx + qy * qy + qz * qz + qw * qw);
            (Vec3.v3(lerp(0), lerp(1), lerp(2)), if (len > 1.0e-12) { x = qx / len, y = qy / len, z = qz / len, w = qw / len } else snd(current))
        }

    /// 各体の id・位置・向き・速さ・眠り・質量指定、ジョイントと warm start の控えを、Float64 のビットのまま id の順に流した 64 bit の指紋（StateHash）。
    pub def stateHash(w: PhysicsWorld3d): Int64 = PhysicsWorld3d.Internal.Data.stateHash(data(w))

    // ── Snapshot の直列化・復元 ──

    /// World 全体（設定・剛体の状態・質量指定・ジョイント・warm start 履歴）をバイナリへ直列化する。
    /// ネットワーク同期の途中参加・再接続やチェックポイント保存に使う。
    pub def toBytes(w: PhysicsWorld3d): Vector[Int8] = PhysicsWorld3d.Internal.Snapshot.toBytes(data(w))

    /// toBytes で書き出したバイナリから World を復元する。壊れたデータや未対応バージョンは Err を返す。
    pub def fromBytes(bytes: Vector[Int8]): Result[String, PhysicsWorld3d] =
        Result.map(worldOf, PhysicsWorld3d.Internal.Snapshot.fromBytes(bytes))
}
