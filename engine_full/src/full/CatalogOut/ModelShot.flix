// CatalogOut.ModelShot — 立体 1 つの絵の場面。全体が入る距離から斜めに見る。
pub mod CatalogOut.ModelShot {
    /// 絵の一辺（px）。
    pub def size(): Int32 = 480

    def side(): Float64 = Int32.toFloat64(size())

    pub def farCamera(): Camera3d.Camera3d = Camera3d.camera(Vec3.zero(), 0.0, 0.0, fov())

    def fov(): Float64 = 0.5

    /// node とその子孫だけを、全体が入る距離から斜めに見た場面。形が 1 つも無ければ None。
    pub def sceneOf(node: String, model: Model3d.Model3d): Option[Scene3d.Scene3dCmd] =
        List.find(match (_, n) -> n#name == node, List.zipWithIndex(model#nodes)) |> Option.map(fst) |> Option.flatMap(root ->
            sceneOfParts({ parts = partsUnder(root, model) |> List.map(p -> (p#mesh, p#material)), textures = model#textures, yaw = 0.6, shaderParams = _ -> Map.empty() }))

    /// コードで作った立体の場面。形が 1 つも無ければ None。
    pub def sceneOfParts(m: GameCatalog.ModelParts): Option[Scene3d.Scene3dCmd] =
        boundsOf(m#parts |> List.map(fst)) |> Option.map(bounds -> {
            let (low, high) = bounds;
            let center = Vec3.mul(Vec3.add(low, high), 0.5);
            let radius = Float64.max(0.001, 0.5 * Vec3.length(Vec3.sub(high, low)));
            let distance = radius / Num.sin(0.5 * fov());
            let (yaw, pitch) = (m#yaw, 0.45);
            let forward = Vec3.v3(Num.sin(yaw) * Num.cos(pitch), -Num.sin(pitch), Num.cos(yaw) * Num.cos(pitch));
            let camera = { near = 0.1 * distance, far = 4.0 * distance | Camera3d.camera(Vec3.sub(center, Vec3.mul(forward, distance)), yaw, pitch, fov()) };
            let base = Scene3d.scene(camera, Vec2.v2(side(), side())) |> Scene3d.withShaderParams(m#shaderParams(camera#eye));
            { instances = m#parts |> List.map(instanceOf), textures = m#textures,
              environment = { background = Some(CatalogOut.backColor()), ambient = Color.rgb(0.55, 0.57, 0.62) | base#environment },
              directionalLight = Some({ intensity = 1.1 | Scene3d.directionalLight(Vec3.add(Vec3.mul(forward, 0.8), Vec3.v3(0.3, -0.6, 0.0))) }) | base }
        })

    def instanceOf(part: (Mesh3d.Mesh3d, Option[Scene3d.Material3d])): Scene3d.Instance3d =
        let (mesh, material) = part;
        let i = Scene3d.meshInstance(mesh, Mat4.identity());
        match material {
            case Some(m) => Scene3d.withMaterial(m, i)
            case None    => i
        }

    def partsUnder(root: Int32, model: Model3d.Model3d): List[Model3d.ModelPart] =
        let nodes = List.toVector(model#nodes);
        model#parts |> List.filter(p -> match p#node {
            case Some(n) => isUnder(root, n, nodes)
            case None    => false
        })

    def isUnder(root: Int32, n: Int32, nodes: Vector[Model3d.ModelNode]): Bool =
        if (n == root) true
        else match Vector.nth(n, nodes) |> Option.flatMap(node -> node#parent) {
            case Some(up) => isUnder(root, up, nodes)
            case None     => false
        }

    def boundsOf(meshes: List[Mesh3d.Mesh3d]): Option[(Vec3.Vec3, Vec3.Vec3)] =
        meshes |> List.map(mesh -> { let b = Mesh3d.bounds(mesh); (b#min, b#max) }) |> List.reduceLeft((a, b) -> {
            let (low, high) = a;
            let (l, h) = b;
            (Vec3.v3(Float64.min(low#x, l#x), Float64.min(low#y, l#y), Float64.min(low#z, l#z)),
             Vec3.v3(Float64.max(high#x, h#x), Float64.max(high#y, h#y), Float64.max(high#z, h#z)))
        })
}
