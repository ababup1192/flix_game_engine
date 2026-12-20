/// 2 体のローカルアンカー間の距離を制御する。長さの単位は m。
pub mod Joint3d {
    /// 両方の剛体で同じローカル軸を使う。ヒンジの単位は rad, rad/s, N·m、スライダーは m, m/s, N。
    pub type alias Axis = { axis = Vec3.Vec3, lower = Float64, upper = Float64, speed = Float64, maxEffort = Float64 }

    /// バネ定数は N/m、減衰係数は N·s/m。
    pub enum Kind {
        case Hinge(Axis)
        case Slider(Axis)
        case Distance
        case Rope
        case Spring({ stiffness = Float64, damping = Float64 })
    }

    /// a, b は剛体の id。anchorA, anchorB は各重心を原点とするローカル座標。
    /// length は距離拘束の長さ、ロープの最大長、またはバネの自然長。
    pub type alias Joint3d = { a = EntityId, b = EntityId, anchorA = Vec3.Vec3, anchorB = Vec3.Vec3, length = Float64, kind = Kind }

    /// 2 体の重心間を一定の長さに保つ。
    pub def distance(a: EntityId, b: EntityId, length: Float64): Joint3d =
        { a = a, b = b, anchorA = Vec3.zero(), anchorB = Vec3.zero(), length = length, kind = Kind.Distance }

    /// 最大長を超える方向にだけ制限する。
    pub def rope(a: EntityId, b: EntityId, maxLength: Float64): Joint3d =
        { kind = Kind.Rope | distance(a, b, maxLength) }

    /// 自然長からのずれと、伸縮速度に応じて力を加える。
    pub def spring(a: EntityId, b: EntityId, s: { restLength = Float64, stiffness = Float64, damping = Float64 }): Joint3d =
        { kind = Kind.Spring({ stiffness = s#stiffness, damping = s#damping }) | distance(a, b, s#restLength) }

    /// アンカーを一致させ、指定軸の回転のみ許す。上下限は -π〜π、maxEffort が 0 なら自由回転。
    pub def hinge(a: EntityId, b: EntityId, config: Axis): Joint3d =
        { kind = Kind.Hinge(config) | distance(a, b, 0.0) }

    /// 相対姿勢を固定し、指定軸に沿った移動のみ許す。上下限はアンカーの相対変位。
    pub def slider(a: EntityId, b: EntityId, config: Axis): Joint3d =
        { kind = Kind.Slider(config) | distance(a, b, 0.0) }

    /// 両体の向きとアンカーを一致させる。重心をずらすには withAnchors を使う。
    /// 移動幅ゼロの Slider と同じ拘束なので、保存形式とソルバーも共通。
    pub def fixed(a: EntityId, b: EntityId): Joint3d =
        slider(a, b, { axis = Vec3.v3(1.0, 0.0, 0.0), lower = 0.0, upper = 0.0, speed = 0.0, maxEffort = 0.0 })

    /// 重心以外につなぐ場合は、各剛体のローカル座標で指定する。
    pub def withAnchors(anchors: { a = Vec3.Vec3, b = Vec3.Vec3 }, joint: Joint3d): Joint3d =
        { anchorA = anchors#a, anchorB = anchors#b | joint }
}
