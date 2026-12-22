pub mod Plugin.FollowCamera {
    use fge::{Camera3d, CollisionShape3d, Num, Vec3}

    pub type alias Settings = { radius = Float64, maxPitch = Float64 }

    pub def settings(): Settings = { radius = 0.25, maxPitch = 1.25 }

    // WhyNot: 箱の面との交点を解かない — 傾いた箱（坂）も同じ「球が食い込むか」の 1 つの問いで済み、細かい誤差は 0.15 m 以内。
    def reach(cfg: Settings, boxes: List[CollisionShape3d.Box3d], target: Vec3.Vec3, away: Vec3.Vec3, distance: Float64): Float64 =
        let n = Float64.tryToInt32(Float64.ceil(distance / 0.15)) |> Option.getWithDefault(1);
        let at = (i: Int32) -> Float64.min(distance, 0.15 * Int32.toFloat64(i));
        let hit = (i: Int32) -> {
            let d = at(i);
            let p = Vec3.v3(target#x + away#x * d, target#y + away#y * d, target#z + away#z * d);
            List.exists(b -> CollisionShape3d.sphereDepth(b, p, cfg#radius) > 0.0, boxes)
        };
        List.find(hit, List.range(1, n + 1)) |> Option.map(i -> at(i - 1)) |> Option.getWithDefault(distance)

    /// target を yaw・pitch（正で見下ろす）の向きで見るカメラ。
    pub def follow(boxes: List[CollisionShape3d.Box3d], target: Vec3.Vec3, yaw: Float64, pitch: Float64, distance: Float64, fovY: Float64): Camera3d.Camera3d =
        followWith(settings(), boxes, target, yaw, pitch, distance, fovY)

    /// 角度は rad。maxPitch を pitch 以下にすると距離だけを調整する。
    pub def followWith(cfg: Settings, boxes: List[CollisionShape3d.Box3d], target: Vec3.Vec3, yaw: Float64, pitch: Float64, distance: Float64, fovY: Float64): Camera3d.Camera3d =
        let candidate = (angle: Float64) -> {
            let away = Vec3.v3(0.0 - Num.sin(yaw) * Num.cos(angle), Num.sin(angle), 0.0 - Num.cos(yaw) * Num.cos(angle));
            let d = reach(cfg, boxes, target, away, Float64.max(0.0, distance));
            { at = Vec3.v3(target#x + away#x * d, target#y + away#y * d, target#z + away#z * d), angle = angle, distance = d }
        };
        let best = List.range(1, 13) |> List.foldLeft((prev, i) -> {
            let angle = pitch + Int32.toFloat64(i) * 0.07854;
            if (prev#distance >= distance * 0.80 or angle > cfg#maxPitch) prev
            else {
                let next = candidate(angle);
                if (next#distance > prev#distance) next else prev
            }
        }, candidate(pitch));
        Camera3d.camera(best#at, yaw, best#angle, fovY)
    /// 自動で上げた角度だけを保存し、マウスの回転には遅延を入れない。
    pub type alias Arm = { distance = Float64, lift = Float64, hold = Float64, delay = Float64, last = Option[(Vec3.Vec3, Vec3.Vec3)] }

    pub def arm(distance: Float64): Arm = { distance = distance, lift = 0.0, hold = 0.0, delay = 0.0, last = None }

    def direction(yaw: Float64, angle: Float64): Vec3.Vec3 =
        Vec3.v3(0.0 - Num.sin(yaw) * Num.cos(angle), Num.sin(angle), 0.0 - Num.cos(yaw) * Num.cos(angle))

    // すぐ脇を通り過ぎる壁は遮蔽物に含めない。実際に球が当たる所だけを二分探索する。
    /// 視線上で対象から障害物まで確保できる距離。カメラの位置は変更しない。
    pub def sightDistance(boxes: List[CollisionShape3d.Box3d], target: Vec3.Vec3, yaw: Float64, pitch: Float64, distance: Float64): Float64 =
        clearance(boxes, target, direction(yaw, pitch), distance, 0.16)

    // WhyNot: 箱の half だけを比べると、回転した壁や傾斜した床の端を通り抜ける。
    def projectedHalf(h: Vec3.Vec3, x: Float64, y: Float64, z: Float64): Float64 =
        Float64.abs(x) * h#x + Float64.abs(y) * h#y + Float64.abs(z) * h#z

    def overlaps(a: Float64, b: Float64, radius: Float64, center: Float64, half: Float64): Bool =
        Float64.min(a, b) - (center + half) <= radius and
        (center - half) - Float64.max(a, b) <= radius

    def clearance(boxes: List[CollisionShape3d.Box3d], target: Vec3.Vec3, axis: Vec3.Vec3, length: Float64, radius: Float64): Float64 =
        let eye = Vec3.add(target, Vec3.mul(axis, length));
        let nearby = List.filter(b -> {
            let c = b#center;
            let h = b#half;
            let ax = b#ax;
            let ay = b#ay;
            let az = b#az;
            overlaps(target#x, eye#x, radius, c#x, projectedHalf(h, ax#x, ay#x, az#x)) and
            overlaps(target#z, eye#z, radius, c#z, projectedHalf(h, ax#z, ay#z, az#z)) and
            overlaps(target#y, eye#y, radius, c#y, projectedHalf(h, ax#y, ay#y, az#y))
        }, boxes);
        if (List.isEmpty(nearby)) length else measure(nearby, target, axis, length, radius)

    def measure(boxes: List[CollisionShape3d.Box3d], target: Vec3.Vec3, axis: Vec3.Vec3, length: Float64, radius: Float64): Float64 =
        let hit = (d: Float64) -> {
            let p = Vec3.add(target, Vec3.mul(axis, d));
            List.exists(b -> CollisionShape3d.sphereDepth(b, p, radius) > 0.0, boxes)
        };
        let count = Float64.tryToInt32(Float64.ceil(length / 0.12)) |> Option.getWithDefault(1);
        let at = (i: Int32) -> Float64.min(length, Int32.toFloat64(i) * 0.12);
        match List.find(i -> hit(at(i)), List.range(1, count + 1)) {
            case None => length
            case Some(i) =>
                let (safe, _) = List.range(0, 7) |> List.foldLeft((bounds, _) -> {
                    let (lo, hi) = bounds;
                    let mid = (lo + hi) * 0.5;
                    if (hit(mid)) (lo, mid) else (mid, hi)
                }, (at(i - 1), at(i)));
                safe
        }

    /// 障害物に近づくと上へ回り、離れると徐々に戻す。状態は物理更新ごとに一度だけ進める。
    pub def step(boxes: List[CollisionShape3d.Box3d], target: Vec3.Vec3, yaw: Float64, pitch: Float64,
                 distance: Float64, dt: Float64, prev: Arm): Arm =
        if (dt <= 0.0) prev else {
            let length = Float64.max(0.01, distance);
            let radius = 0.15;
            let axis = direction(yaw, pitch);
            let base = clearance(boxes, target, axis, length, radius);
            // 視点が柱の縁を横切る前から寄せる。瞬間移動と高速なマウス操作は外挿しない。
            let ahead = match prev#last {
                case None => base
                case Some((point, dir)) =>
                    let delta = Vec3.sub(target, point);
                    let turn = Vec3.sub(axis, dir);
                    let factor = Float64.min(10.0, 0.16 / dt);
                    if (Vec3.length(delta) + Vec3.length(turn) > 12.0 * dt or Vec3.length(delta) + Vec3.length(turn) < 0.00001) base
                    else {
                        let future = Vec3.add(target, Vec3.mul(delta, factor));
                        let vector = Vec3.add(axis, Vec3.mul(turn, factor));
                        let projected = Vec3.mul(vector, 1.0 / Float64.max(0.001, Vec3.length(vector)));
                        clearance(boxes, future, projected, length, radius)
                    }
            };
            let blocked = Num.clamp(0.0, 1.0, (0.92 - Float64.min(base, ahead + 0.5) / length) / 0.80);
            let wanted = Float64.max(0.0, 1.53 - pitch) * blocked * blocked * (3.0 - 2.0 * blocked);
            let hold = if (wanted > 0.0 and wanted >= prev#lift - 0.00001) 0.12 else Float64.max(0.0, prev#hold - dt);
            let gain = if (wanted > prev#lift) 10.0 else if (hold > 0.0) 0.0 else 4.0;
            let lift = Float64.min(Float64.max(0.0, 1.53 - pitch), Num.lerp(prev#lift, wanted, dt * gain / (1.0 + dt * gain)));
            let actual = direction(yaw, pitch + lift);
            let safe = if (lift < 0.00001) base else clearance(boxes, target, actual, length, radius);
            let anticipated = Float64.min(0.0, ahead - prev#distance) * Float64.min(1.0, dt * 7.0);
            // 角の境界で遮蔽が明滅しても、直ちに元の距離まで引き始めない。
            let delay = if (safe <= prev#distance + 0.001 and safe < length - 0.001) 0.09 else Float64.max(0.0, prev#delay - dt);
            let recovery = if (delay > 0.0) 0.0 else Float64.min(4.0 * dt, Float64.max(0.0, safe - prev#distance) * (dt * 5.0 / (1.0 + dt * 5.0)));
            { distance = Float64.min(safe, prev#distance + (if (anticipated < 0.0 and ahead < base - 0.18) anticipated else recovery)), lift = lift, hold = hold, delay = delay, last = Some((target, axis)) }
        }

    pub def camera(target: Vec3.Vec3, yaw: Float64, pitch: Float64, fovY: Float64, state: Arm): Camera3d.Camera3d =
        let angle = pitch + state#lift;
        Camera3d.camera(Vec3.add(target, Vec3.mul(direction(yaw, angle), state#distance)), yaw, angle, fovY)
}
