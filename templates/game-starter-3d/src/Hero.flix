// WhyNot: Blockbench のグループ名を勝手に変えない。グループ名 = glb のノード名 = 部品の名前で、ノードの原点が関節（pivot）。直すのは元の assets/flix_kun.bbmodel。
mod Hero {
    use fge::{LoadProgress, Mat4, Model3d, Num, Scene3d, Vec3}
    use Shapes.v

    pub enum Role with Eq { case Body, Eyes, ArmL, ArmR, LegL, LegR }

    pub type alias Part = { name = String, role = Role, pivot = Vec3.Vec3, parts = List[Model3d.ModelPart] }

    pub type alias Pose = { feet = Vec3.Vec3, heading = Float64, phase = Float64, walking = Bool, t = Float64 }

    def path(): String = "assets/flix_kun.glb"

    def roleOf(name: String): Option[Role] = match name {
        case "body" => Some(Role.Body)
        case "eyeL" => Some(Role.Eyes)
        case "eyeR" => Some(Role.Eyes)
        case "armL" => Some(Role.ArmL)
        case "armR" => Some(Role.ArmR)
        case "legL" => Some(Role.LegL)
        case "legR" => Some(Role.LegR)
        case _      => None
    }

    def partsOf(model: Model3d.Model3d): List[Part] =
        model#nodes |> List.filterMap(node ->
            roleOf(node#name) |> Option.map(role ->
                { name = node#name, role = role, pivot = Model3d.nodeOrigin(node), parts = Model3d.partsOfNode(node, model) }))

    pub def missingParts(ps: List[Part]): List[String] =
        let shaped = ps |> List.filter(pt -> not List.isEmpty(pt#parts)) |> List.map(pt -> pt#name) |> List.toSet;
        ("body" :: "eyeL" :: "eyeR" :: "armL" :: "armR" :: "legL" :: "legR" :: Nil) |> List.filter(n -> not Set.memberOf(n, shaped))

    pub def load(): Result[String, List[Part]] \ Fs.FileRead + IO + LoadProgress =
        let ps = Model3d.load(Model3d.loader(), path()) |> Result.map(partsOf);
        match ps {
            case Ok(list) => if (List.exists(pt -> pt#role == Role.Body, list)) Ok(list) else Err("${path()}: body のノードが無い")
            case Err(why) => Err(why)
        }

    // WhyNot: 読めないまま遊ばせない。主人公が出ないので、ここで止める。
    pub def loadOrBug(): List[Part] \ Fs.FileRead + IO + LoadProgress = match load() {
        case Ok(ps)   => ps
        case Err(why) => bug!("[hero] 主人公のモデルを読めない: ${why}")
    }

    def swing(role: Role, p: Pose): Float64 =
        let a = if (p#walking) Num.sin(p#phase * Num.pi()) else 0.0;
        match role {
            case Role.ArmL => 0.7 * a
            case Role.ArmR => -0.7 * a
            case Role.LegL => -0.9 * a
            case Role.LegR => 0.9 * a
            case _         => 0.0
        }

    def blink(p: Pose): Float64 = if (p#t - 3.0 * Float64.floor(p#t / 3.0) < 0.12) 0.1 else 1.0

    def poseOf(pt: Part, p: Pose): Mat4.Mat4 =
        let bob = if (p#walking) 0.03 * Float64.abs(Num.sin(p#phase * Num.pi())) else 0.0;
        let root = Mat4.mul(Mat4.translate(v(p#feet#x, p#feet#y + bob, p#feet#z)), Mat4.rotateY(p#heading));
        let local = if (pt#role == Role.Eyes) Mat4.scale(v(1.0, blink(p), 1.0)) else Mat4.rotateX(swing(pt#role, p));
        Mat4.mul(root, Mat4.mul(Mat4.translate(pt#pivot), Mat4.mul(local, Mat4.translate(Vec3.mul(pt#pivot, -1.0)))))

    /// 描く物（毎コマ呼ぶ。形は作り直さず、行列だけ替える）。
    pub def instances(ps: List[Part], p: Pose): List[Scene3d.Instance3d] =
        ps |> List.flatMap(pt -> pt#parts |> List.map(mp -> {
            let placed = Scene3d.meshInstance(mp#mesh, poseOf(pt, p));
            let lit = match mp#material {
                case Some(m) => Scene3d.withMaterial(m, placed)
                case None    => placed
            };
            Scene3d.withName("hero_${pt#name}", lit)
        }))
}
