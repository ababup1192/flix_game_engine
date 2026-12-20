// PhysicsWorld3d.Internal.Shape — 当たりの形（箱・球）と、密度 1 の重さ・慣性の逆数。Data と Narrowphase の下の層（輪を避ける）。
// ゲームからは Collider3d を通して作る。
pub mod PhysicsWorld3d.Internal.Shape {

    /// 箱は中心から各軸の面までの長さ（半分の寸法）・球は半径。
    pub enum Shape {
        case Box(Float64, Float64, Float64)
        case Sphere(Float64)
    }

    pub def isSphere(s: Shape): Bool = match s {
        case Shape.Sphere(_) => true
        case Shape.Box(_, _, _) => false
    }

    /// 各軸の半分の寸法（球は半径を 3 つ）。
    pub def halfOf(s: Shape): (Float64, Float64, Float64) = match s {
        case Shape.Box(x, y, z) => (x, y, z)
        case Shape.Sphere(r) => (r, r, r)
    }

    /// 寸法が有限で正か。
    pub def isValid(s: Shape): Bool =
        let (x, y, z) = halfOf(s);
        let ok = v -> Physics.Internal.Keys.isFinite(v) and v > 0.0;
        ok(x) and ok(y) and ok(z)

    /// 密度 1 の重さ（体積）。球は hx が半径。Step が体ごとに形の値を作らずに済むよう、数で受ける口を別に持つ。
    pub def massOfParts(sphere: Bool, hx: Float64, hy: Float64, hz: Float64): Float64 =
        if (sphere) 4.0 / 3.0 * Num.pi() * hx * hx * hx else 8.0 * hx * hy * hz

    /// 局所の軸 k（0〜2）の慣性の逆数（箱は m(h₂² + h₃²)/3 の逆数・球は 2/5·m·r² の逆数）。
    pub def inverseInertiaAxis(sphere: Bool, k: Int32, hx: Float64, hy: Float64, hz: Float64): Float64 =
        inverseInertiaForMass(massOfParts(sphere, hx, hy, hz), sphere, k, (hx, hy, hz))

    /// 指定した質量での主軸ごとの逆慣性。
    pub def inverseInertiaForMass(m: Float64, sphere: Bool, k: Int32, half: (Float64, Float64, Float64)): Float64 =
        let (hx, hy, hz) = half;
        if (sphere) 2.5 / (m * hx * hx)
        else if (k == 0) 3.0 / (m * (hy * hy + hz * hz))
        else if (k == 1) 3.0 / (m * (hx * hx + hz * hz))
        else 3.0 / (m * (hx * hx + hy * hy))
}
