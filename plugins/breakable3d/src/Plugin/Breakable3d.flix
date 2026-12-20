pub mod Plugin.Breakable3d {
    pub type alias Settings = { limit = Float64, duration = Float64 }
    pub type alias ResultState = { elapsed = Float64, broken = Bool }

    /// 軸力の絶対値 (N) が制限を連続して超えた時間 (秒) を測る。破断後は呼び手がジョイントを外す。
    pub def step(s: Settings, load: Float64, dt: Float64, elapsed: Float64): ResultState =
        if (Float64.abs(load) > Float64.max(0.0, s#limit)) {
            let total = Float64.max(0.0, elapsed) + Float64.max(0.0, dt);
            { elapsed = total, broken = total >= Float64.max(0.0, s#duration) }
        } else { elapsed = 0.0, broken = false }
}
