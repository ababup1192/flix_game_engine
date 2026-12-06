// Hero — 主人公（flix くん）を低ポリの多角形で組む。形は足元を原点・+Z 向きの局所座標で 1 度だけ作り（Res が持つ）、
// 毎コマは部品ごとの行列だけを替えて歩きと瞬きを出す。色は 2D の骨組みの絵（帽子・顔・体・手足）と同じ配り。
mod Hero {
    use fge::{Mat4, Mesh3d, Num, Scene3d, Vec3}
    use Shapes.{Rgb, v}

    /// 部品が何を動かすか（Body は動かない・Eyes は瞬き・Arm と Leg は左右で逆に振る）。
    pub enum Role with Eq { case Body, Eyes, ArmL, ArmR, LegL, LegR }

    /// 部品 1 つ。pivot = 回す・縮める中心（関節の位置）。
    pub type alias Part = { name = String, role = Role, pivot = Vec3.Vec3, mesh = Mesh3d.Mesh3d }

    /// 今の姿勢。phase = 歩いた歩数（1 歩で半周）・t = 時刻（瞬きの周期）。
    pub type alias Pose = { feet = Vec3.Vec3, heading = Float64, phase = Float64, walking = Bool, t = Float64 }

    def cream(): Rgb = (0.88, 0.97, 0.82)
    def green(): Rgb = (0.53, 0.75, 0.44)
    def teal(): Rgb = (0.20, 0.41, 0.34)
    def ink(): Rgb = (0.03, 0.09, 0.12)

    def part(name: String, role: Role, pivot: Vec3.Vec3, polys: List[Mesh3d.Polygon]): Part =
        { name = name, role = role, pivot = pivot, mesh = Mesh3d.fromPolygons(polys) }

    /// 部品の一覧（身長 1 m・肩幅 0.6 m）。
    pub def parts(): List[Part] =
        let flatFront = Num.pi() / 8.0;
        let side = (sign: Float64) -> {
            let x = sign * 0.27;
            let lx = sign * 0.1;
            let arm = if (sign < 0.0) Role.ArmL else Role.ArmR;
            let leg = if (sign < 0.0) Role.LegL else Role.LegR;
            let eye = if (sign < 0.0) "eyeL" else "eyeR";
            part(if (sign < 0.0) "armL" else "armR", arm, v(x, 0.62, 0.0),
                List.append(Shapes.box(x, 0.0, 0.38, 0.24, 0.1, 0.0, green()), Shapes.box(x, 0.0, 0.31, 0.08, 0.11, 0.0, cream())))
                :: part(if (sign < 0.0) "legL" else "legR", leg, v(lx, 0.36, 0.0),
                    List.append(Shapes.box(lx, 0.0, 0.1, 0.26, 0.14, 0.0, teal()), Shapes.box(lx, 0.03, 0.0, 0.1, 0.17, 0.0, cream())))
                :: part(eye, Role.Eyes, v(sign * 0.09, 0.785, 0.22), Shapes.slab(sign * 0.09 - 0.035, sign * 0.09 + 0.035, 0.755, 0.815, 0.205, 0.228, ink())) :: Nil
        };
        part("body", Role.Body, Vec3.zero(),
            List.flatten(Shapes.frustum(6, 0.0, 0.0, 0.34, 0.3, 0.24, 0.2, 0.0, green()) :: Shapes.frustum(6, 0.0, 0.0, 0.3, 0.06, 0.2, 0.24, 0.0, teal())
                :: Shapes.frustum(8, 0.0, 0.0, 0.62, 0.24, 0.23, 0.23, flatFront, green())
                :: Shapes.frustum(8, 0.0, 0.0, 0.86, 0.1, 0.25, 0.18, flatFront, cream())
                :: Shapes.slab(-0.2, 0.2, 0.86, 0.9, 0.2, 0.36, cream()) :: Nil))
            :: List.append(side(-1.0), side(1.0))

    /// 部品の姿勢。歩く間は腕と脚を逆に振り（脚は腕より大きく）、頭が 1 歩ごとに沈む。立つ間は 3 秒ごとに瞬きする。
    def swing(role: Role, p: Pose): Float64 =
        let a = if (p#walking) Num.sin(p#phase * Num.pi()) else 0.0;
        match role {
            case Role.ArmL => 0.7 * a
            case Role.ArmR => -0.7 * a
            case Role.LegL => -0.9 * a
            case Role.LegR => 0.9 * a
            case _         => 0.0
        }

    /// 目の縦の倍率（閉じた間は 0.1）。
    def blink(p: Pose): Float64 = if (p#t - 3.0 * Float64.floor(p#t / 3.0) < 0.12) 0.1 else 1.0

    def poseOf(pt: Part, p: Pose): Mat4.Mat4 =
        let bob = if (p#walking) 0.03 * Float64.abs(Num.sin(p#phase * Num.pi())) else 0.0;
        let root = Mat4.mul(Mat4.translate(v(p#feet#x, p#feet#y + bob, p#feet#z)), Mat4.rotateY(p#heading));
        let local = if (pt#role == Role.Eyes) Mat4.scale(v(1.0, blink(p), 1.0)) else Mat4.rotateX(swing(pt#role, p));
        Mat4.mul(root, Mat4.mul(Mat4.translate(pt#pivot), Mat4.mul(local, Mat4.translate(Vec3.mul(pt#pivot, -1.0)))))

    /// 描く物（毎コマ呼ぶ。形は作り直さず、行列だけ替える）。
    pub def instances(ps: List[Part], p: Pose): List[Scene3d.Instance3d] =
        ps |> List.map(pt -> Scene3d.meshInstance(pt#mesh, poseOf(pt, p)) |> Scene3d.withName("hero_${pt#name}"))
}
