pub mod Plugin.SpringBone {
    use fge::{Quat, Vec3, Num}

    pub type alias Settings = { stiffness = Float64, damping = Float64, gravity = Vec3.Vec3 }
    pub type alias State = { root = Vec3.Vec3, tip = Vec3.Vec3, velocity = Vec3.Vec3 }

    pub def defaults(): Settings = { stiffness = 140.0, damping = 12.0, gravity = Vec3.zero() }

    pub def start(root: Vec3.Vec3, offset: Vec3.Vec3): State =
        { root = root, tip = Vec3.add(root, offset), velocity = Vec3.zero() }

    /// offset はアニメーション後の根元から先端へのベクトル。全て同じ座標系で渡す。
    pub def step(cfg: Settings, dt: Float64, root: Vec3.Vec3, offset: Vec3.Vec3, state: State): State =
        let len = Vec3.length(offset);
        if (dt <= 0.0) state
        else if (len < 1.0e-9 or dt > 0.25) start(root, offset)
        else {
            let k = Num.clamp(0.0, 3600.0, cfg#stiffness);
            let drag = Float64.max(0.0, cfg#damping);
            def advance(s: State, left: Float64): State = {
                let h = Float64.min(left, 1.0 / 120.0);
                let p = Vec3.add(s#root, Vec3.mul(Vec3.sub(root, s#root), h / left));
                let acc = Vec3.add(cfg#gravity, Vec3.mul(Vec3.sub(Vec3.add(p, offset), s#tip), k));
                let v = Vec3.mul(Vec3.add(s#velocity, Vec3.mul(acc, h)), 1.0 / (1.0 + drag * h));
                let d = Vec3.sub(Vec3.add(s#tip, Vec3.mul(v, h)), p);
                let dir = Vec3.normalized(if (Vec3.length(d) < 1.0e-9) offset else d);
                let tip = Vec3.add(p, Vec3.mul(dir, len));
                let next = { root = p, tip = tip, velocity = Vec3.mul(Vec3.sub(tip, s#tip), 1.0 / h) };
                if (left - h < 1.0e-9) next else advance(next, left - h)
            };
            advance(state, dt)
        }

    /// 元の向きから揺れた向きへの回転。真逆なら直交する軸を選ぶ。
    pub def rotation(offset: Vec3.Vec3, s: State): Quat.Quat =
        let a = Vec3.normalized(offset);
        let b = Vec3.normalized(Vec3.sub(s#tip, s#root));
        let w = 1.0 + Vec3.dot(a, b);
        let c = Vec3.cross(a, b);
        if (w < 1.0e-8) {
            let axis = if (Float64.abs(a#x) < 0.9) Vec3.v3(1.0, 0.0, 0.0) else Vec3.v3(0.0, 1.0, 0.0);
            Quat.fromAxisAngle(Vec3.normalized(Vec3.cross(a, axis)), 3.141592653589793)
        } else Quat.normalized({ x = c#x, y = c#y, z = c#z, w = w })
}
