// 当たり判定と影の投影を必要としない装飾用。位置と色の関数は初期化時にだけ呼ぶ。
pub mod Plugin.Population {
    use fge::{Mat4, Color, Mesh3d, MultiMesh3d, Scene3d, Vec3}

    /// Drift は毎秒の速度。Loop は始点から終点までの変位と毎秒の周回数。
    /// Shuttle は同じ区間を往復する。折り返しで向きは変えない。Loop は終点で始点へ戻る。
    pub enum Motion {
        case Drift(Vec3.Vec3)
        case Loop(Vec3.Vec3, Float64)
        case Shuttle(Vec3.Vec3, Float64)
    }

    /// 回転はラジアン、scale は等倍を1とする。phase と bobPhase は1周を1とする。
    pub type alias Placement = { position = Vec3.Vec3, rotation = Vec3.Vec3, scale = Float64,
                                 phase = Float64, bobPhase = Float64 }

    /// 同時に動き始める。ずらすときは { phase = ... | at(position) }。
    pub def at(position: Vec3.Vec3): Placement =
        {position = position, rotation = Vec3.zero(), scale = 1.0, phase = 0.0, bobPhase = 0.0}

    /// 始点から終点まで等間隔で流す。seconds は片道の秒数。正の有限値以外では初期位置に留まる。
    pub def loopBetween(start: Vec3.Vec3, finish: Vec3.Vec3, count: Int32, seconds: Float64):
        {count = Int32, place = Int32 -> Placement, motion = Motion, bob = Option[{amplitude = Float64, frequency = Float64}]} =
        let n = Int32.max(0, count);
        let rate = if (seconds > 0.0 and Float64.isFinite(seconds)) 1.0 / seconds else 0.0;
        let place = i -> {phase = Int32.toFloat64(i) / Int32.toFloat64(Int32.max(1, n)) | at(start)};
        {count = n, place = place, motion = Motion.Loop(Vec3.sub(finish, start), rate), bob = None}

    /// 任意の経路を等間隔で周回。pose は 0 以上 1 未満の進捗から姿勢を計算する。
    /// CPU で姿勢を更新する。直線には loopBetween と animate を使う。
    pub def loopAlong(config: {mesh = Mesh3d.Mesh3d, material = Scene3d.Material3d, count = Int32,
                               color = Int32 -> Color, pose = Float64 -> Mat4.Mat4, seconds = Float64}):
            Float64 -> MultiMesh3d.MultiMesh3d =
        let n = Int32.max(0, config#count);
        let spacing = 1.0 / Int32.toFloat64(Int32.max(1, n));
        let pose = (offset, i) -> {
            let phase = offset + Int32.toFloat64(i) * spacing;
            config#pose(phase - Float64.floor(phase))
        };
        let base = MultiMesh3d.build(config#mesh, n, i -> pose(0.0, i))
            |> MultiMesh3d.withColors(config#color)
            |> MultiMesh3d.withMaterial(config#material)
            |> MultiMesh3d.withCastShadows(false);
        t -> {
            let turns = if (config#seconds > 0.0 and Float64.isFinite(config#seconds)) t / config#seconds else 0.0;
            let offset = if (Float64.isFinite(turns)) turns - Float64.floor(turns) else 0.0;
            if (offset == 0.0) base else MultiMesh3d.withTransforms(i -> pose(offset, i), base)
        }

    /// 初期化で一度作り、ゲームの経過秒を渡す。bob は上下動の振幅と周波数（Hz）。
    pub def animate(config: { mesh = Mesh3d.Mesh3d, material = Scene3d.Material3d,
            count = Int32, place = Int32 -> Placement, color = Int32 -> Color,
            motion = Motion, bob = Option[{amplitude = Float64, frequency = Float64}] }): MultiMesh3d.Animation[Float64] = region rc {
        let make = MultiMesh3d.animated(rc, {
            mesh = config#mesh, material = config#material, count = config#count, color = config#color,
            seed = i -> {
                let p = config#place(i);
                // GPUのf32へ渡す前に1周に収める。
                {phase = p#phase - Float64.floor(p#phase), bobPhase = p#bobPhase - Float64.floor(p#bobPhase) | p}
            }
        }, (item, frame) -> {
            let x = item(s -> s#position#x);
            let y = item(s -> s#position#y);
            let z = item(s -> s#position#z);
            let rotation = (item(s -> s#rotation#x), item(s -> s#rotation#y), item(s -> s#rotation#z));
            let scale = item(s -> s#scale);
            let offset = item(s -> s#phase);
            let t = frame(seconds -> seconds);
            let f = v -> MultiMesh3d.Signal.F(v);
            let bob = match config#bob {
                case None => f(0.0)
                case Some(b) => f(b#amplitude) * MultiMesh3d.Signal.Sin(f(6.283185307179586) * (t * f(b#frequency) + item(s -> s#bobPhase)))
            };
            let cycle = rate -> MultiMesh3d.Signal.Fract(t * f(rate) + offset);
            let (delta, u) = match config#motion {
                case Motion.Drift(velocity) => (velocity, t)
                case Motion.Loop(span, rate) => (span, cycle(rate))
                case Motion.Shuttle(span, rate) => (span, f(1.0) - MultiMesh3d.Signal.Abs(f(2.0) * cycle(rate) - f(1.0)))
            };
            _ -> {position = (x + f(delta#x) * u, y + f(delta#y) * u + bob, z + f(delta#z) * u),
                  rotation = rotation, scale = (scale, scale, scale)}
        });
        make(())
    }
}
