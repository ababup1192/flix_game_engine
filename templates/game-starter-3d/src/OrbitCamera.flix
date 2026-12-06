// OrbitCamera — 主人公の後ろを回る三人称のカメラ。見る点（target）から yaw・pitch の逆向きへ distance 離れた所に置き、
// 間に当たりの箱があれば箱の手前で止める（壁にめり込まない）。engine の Camera3d の上に載せるだけで、engine に口は足さない。
mod OrbitCamera {
    use fge::{Camera3d, CollisionShape3d, Num, Vec3}

    /// カメラの体の半径（m）。これだけ箱から離れて止まる。
    def radius(): Float64 = 0.25

    /// 目を置く向き（見る向きの逆）へ 0.15 m ずつ進み、最初に箱に食い込む手前の距離を返す（無ければ distance）。
    /// WhyNot: 箱の面との交点を解かない — 傾いた箱（坂）も同じ「球が食い込むか」の 1 つの問いで済み、細かい誤差は 0.15 m 以内。
    def reach(boxes: List[CollisionShape3d.Box3d], target: Vec3.Vec3, away: Vec3.Vec3, distance: Float64): Float64 =
        let n = Float64.tryToInt32(Float64.ceil(distance / 0.15)) |> Option.getWithDefault(1);
        let at = (i: Int32) -> Float64.min(distance, 0.15 * Int32.toFloat64(i));
        let hit = (i: Int32) -> {
            let d = at(i);
            let p = Vec3.v3(target#x + away#x * d, target#y + away#y * d, target#z + away#z * d);
            List.exists(b -> CollisionShape3d.sphereDepth(b, p, radius()) > 0.0, boxes)
        };
        List.find(hit, List.range(1, n + 1)) |> Option.map(i -> Float64.max(0.4, at(i - 1))) |> Option.getWithDefault(distance)

    /// target を yaw・pitch（正で見下ろす）の向きで見るカメラ。
    pub def follow(boxes: List[CollisionShape3d.Box3d], target: Vec3.Vec3, yaw: Float64, pitch: Float64, distance: Float64, fovY: Float64): Camera3d.Camera3d =
        let away = Vec3.v3(0.0 - Num.sin(yaw) * Num.cos(pitch), Num.sin(pitch), 0.0 - Num.cos(yaw) * Num.cos(pitch));
        let d = reach(boxes, target, away, distance);
        Camera3d.camera(Vec3.v3(target#x + away#x * d, target#y + away#y * d, target#z + away#z * d), yaw, pitch, fovY)
}
