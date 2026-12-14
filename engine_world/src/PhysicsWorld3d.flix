// PhysicsWorld3d — 3D の剛体の物理の World（Rapier の PhysicsPipeline・Avian の物理に当たる不変の値）。
// ゲームの World の欄に 1 つ置き、App.addPhysics3d が遊びの時計で貯めた固定刻みで step する（ゲームは step を呼ばない）。
// 体の id はゲームの EntityId。形は箱と球。関節・凸包・mesh・CCD・カプセル・kinematic・sensor・cast は無い（最小版）。
// 単位は m・秒・kg で、y が上（Scene3d と同じ右手系）。質量は形の体積 × 密度 1。
// 決まり（docs/physics.md）: 同じ入力の World は JVM と wasm で同じビット・足す順によらない・巻き戻しても同じ。
// 位置の持ち主はここだけ。ゲームの store に位置を写して 2 か所に持たない（読むのは bodies）。
pub mod PhysicsWorld3d {
    use PhysicsWorld3d.Internal.Data.Data

    /// 物理の World。作るのは empty、変えるのは insert・remove・step（どれも新しい World を返す）。
    pub type alias PhysicsWorld3d = PhysicsWorld3d.Internal.Data.WorldOf

    /// gravity = 重力（m/s²）・solverSubsteps = 1 刻みを割る回数（soft step）・sleepLinearThreshold・sleepAngularThreshold = 眠りのしきい（m/s・rad/s）・
    /// friction・restitution = 全体で 1 組の摩擦係数と跳ね返り係数（材質の表は後の段）。
    pub type alias Settings = PhysicsWorld3d.Internal.Data.Settings

    /// 読む口が返す体 1 つ（bodies）。向きは長さ 1 の四元数・角速度は rad/s（世界の軸）。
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

    /// 体を足す。重さは形の体積 × 密度 1。触れて眠っている島は起こす。同じ id がもう居れば置き換える。
    /// 位置が NaN・無限大なら 0 にして、向きが使えなければ回さない向きにして 1 回言う。寸法が 0 以下か NaN・無限大なら足さない。
    /// 1 回で体の数ぶんの写しがかかる（不変の Vector）。数百個を毎フレーム足し引きせず、足すのは起動・面の切り替え・合わさった時に。
    pub def insert(id: EntityId, body: RigidBody3d.RigidBody3d, w: PhysicsWorld3d): PhysicsWorld3d =
        let d = data(w);
        let f = PhysicsWorld3d.Internal.Data.bodyFields(body);
        if (not PhysicsWorld3d.Internal.Shape.isValid(f#shape)) worldOf(PhysicsWorld3d.Internal.Data.warnOnce(PhysicsWorld3d.Internal.Data.nonFiniteLine(), d))
        else {
            let base = Physics.Internal.Keys.indexOf(id, d#ids) |> Option.map(_ -> data(remove(id, w))) |> Option.getWithDefault(d);
            let (pos, q, base1) = cleanPose(f#position, f#rotation, base);
            let (hx, hy, hz) = PhysicsWorld3d.Internal.Shape.halfOf(f#shape);
            worldOf(PhysicsWorld3d.Internal.Step.insertBody(id, f#isDynamic, PhysicsWorld3d.Internal.Shape.isSphere(f#shape), (hx, hy, hz),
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
            Array.put({
                id = Vector.get(i, ids),
                bodyType = if (Vector.get(i, isDyn)) RigidBody3d.BodyType.Dynamic else RigidBody3d.BodyType.Fixed,
                position = Vec3.v3(Vector.get(o, st), Vector.get(o + 1, st), Vector.get(o + 2, st)),
                rotation = { x = Vector.get(o + 3, st), y = Vector.get(o + 4, st), z = Vector.get(o + 5, st), w = Vector.get(o + 6, st) },
                linearVelocity = Vec3.v3(Vector.get(o + 7, st), Vector.get(o + 8, st), Vector.get(o + 9, st)),
                angularVelocity = Vec3.v3(Vector.get(o + 10, st), Vector.get(o + 11, st), Vector.get(o + 12, st)),
                isSleeping = Vector.get(i, asleep)
            }, i, out);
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

    /// 各体の id・位置・向き・速さ・眠りと、warm start の控えを、Float64 のビットのまま id の順に流した 64 bit の指紋（StateHash）。
    pub def stateHash(w: PhysicsWorld3d): Int64 = PhysicsWorld3d.Internal.Data.stateHash(data(w))

    // ── Snapshot の直列化・復元 ──

    /// World 全体（設定・各体の位置/向き/速度/スリープ・warm start 履歴）をバイナリへ直列化する。
    /// ネットワーク同期の途中参加・再接続やチェックポイント保存に使う。
    pub def toBytes(w: PhysicsWorld3d): Vector[Int8] = PhysicsWorld3d.Internal.Snapshot.toBytes(data(w))

    /// toBytes で書き出したバイナリから World を復元する。壊れたデータや未対応バージョンは Err を返す。
    pub def fromBytes(bytes: Vector[Int8]): Result[String, PhysicsWorld3d] =
        Result.map(worldOf, PhysicsWorld3d.Internal.Snapshot.fromBytes(bytes))
}
