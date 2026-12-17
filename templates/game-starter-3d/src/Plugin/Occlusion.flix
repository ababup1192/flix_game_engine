pub mod Plugin.Occlusion {
    use Plugin.{FollowCamera, OcclusionOutline}
    use fge::{Camera3d, CollisionShape3d, Num, Ray3d, Scene3d, Vec3}

    pub enum Mode with Eq {
        case Auto, Terrain, Fade, Hide, KeepOpaque, Ignore
    }

    pub type alias Object = { item = Scene3d.Instance3d, mode = Mode, bounds = Option[CollisionShape3d.Box3d] }
    pub type alias FadeState = { elapsed = Float64, amount = Float64 }
    pub type alias State = { fades = Map[Int32, FadeState], pull = Float64, wall = FadeState, outline = Float64 }

    def clear(): FadeState = { elapsed = 0.0, amount = 0.0 }
    pub def initial(): State = { fades = Map.empty(), pull = 0.0, wall = clear(), outline = 0.0 }

    // スキン付きの人物・半透明の効果・既存のLOD遷移には干渉しない。単位はm。
    pub def classify(item: Scene3d.Instance3d, box: CollisionShape3d.Box3d): Mode =
        let f = Scene3d.instanceFieldsOf(item);
        let blend = f#material |> Option.map(m -> Scene3d.materialFieldsOf(m)#blend) |> Option.getWithDefault(false);
        let h = box#half;
        let span = Float64.max(h#x, h#z);
        if (blend or Option.nonEmpty(f#pose) or f#ditherOpacity != 1.0) Mode.Ignore
        else if (span >= 6.0 or (span >= 2.0 and h#y < 0.25)) Mode.Terrain
        else if (Float64.max(span, h#y) < 0.45) Mode.Hide
        else Mode.Fade

    pub def withMode(mode: Mode, item: Scene3d.Instance3d): Object =
        let f = Scene3d.instanceFieldsOf(item);
        let bounds = CollisionShape3d.boxOfMesh(f#mesh, f#world);
        let kind = match (mode, bounds) {
            case (Mode.Auto, Some(b)) => classify(item, b)
            case (Mode.Auto, None) => Mode.Ignore
            case _ => mode
        };
        { item = item, mode = kind, bounds = bounds }

    pub def auto(item: Scene3d.Instance3d): Object = withMode(Mode.Auto, item)
    pub def keepOpaque(item: Scene3d.Instance3d): Object = withMode(Mode.KeepOpaque, item)
    pub def fade(item: Scene3d.Instance3d): Object = withMode(Mode.Fade, item)

    // 短い横切りは無視。解除は遅めにして物の縁で明滅しないようにする。
    pub def advance(blocked: Bool, dt: Float64, prev: FadeState): FadeState =
        let elapsed = if (blocked) Float64.min(0.08, prev#elapsed + dt) else 0.0;
        let rate = if (not blocked) -3.5 else if (elapsed >= 0.08 or prev#amount > 0.0) 6.0 else 0.0;
        { elapsed = elapsed, amount = Num.clamp(0.0, 1.0, prev#amount + rate * dt) }

    def at(i: Int32, s: State): FadeState = Map.get(i, s#fades) |> Option.getWithDefault(clear())

    // 地形単体は外接箱で扱える。室内のように対象を囲うメッシュは個別の壁で判定する。
    def barriers(objects: List[Object], walls: List[CollisionShape3d.Box3d], target: Vec3.Vec3): List[CollisionShape3d.Box3d] =
        objects |> List.foldLeft((bs, obj) -> match (obj#mode, obj#bounds) {
            case (Mode.Terrain, Some(b)) if CollisionShape3d.sphereDepth(b, target, 0.01) <= 0.0 => b :: bs
            case _ => bs
        }, walls)

    // 同じ順序の配置リストを更新と描画で共有する。地形の内側はメッシュの外接箱で判定できないため壁のコライダーを使う。
    pub def step(objects: List[Object], walls: List[CollisionShape3d.Box3d], target: Vec3.Vec3, yaw: Float64, pitch: Float64, distance: Float64, dt: Float64, prev: State): State =
        if (dt <= 0.0) prev else {
            let clearDistance = FollowCamera.sightDistance(barriers(objects, walls, target), target, yaw, pitch, distance);
            let wall = advance(clearDistance < distance, dt, prev#wall);
            let desired = Float64.min(distance * 0.09, distance - clearDistance) * wall#amount;
            let pull = prev#pull + Num.clamp(-0.65 * dt, 1.0 * dt, desired - prev#pull);
            let arm = distance - pull;
            let eye = FollowCamera.camera(target, yaw, pitch, 1.0, FollowCamera.arm(arm))#eye;
            let ray = Ray3d.ray3d(target, Vec3.sub(eye, target));
            let hits = objects |> List.mapWithIndex((i, obj) -> {
                let blocked = match (obj#mode, obj#bounds) {
                    case (Mode.Ignore, _) => false
                    case (Mode.Terrain, _) => false
                    case (_, Some(b)) => Option.nonEmpty(Ray3d.hitBox(ray, arm, b)) or CollisionShape3d.sphereDepth(b, target, 0.01) > 0.0
                    case _ => false
                };
                (i, obj#mode, advance(blocked, dt, at(i, prev)))
            });
            let (fades, rim) = hits |> List.foldLeft((acc, hit) -> {
                let (m, r) = acc;
                let (i, mode, f) = hit;
                let weight = if (mode == Mode.KeepOpaque) 1.0 else if (mode == Mode.Fade) 0.35 else 0.0;
                (if (f#elapsed > 0.0 or f#amount > 0.0) Map.insert(i, f, m) else m, Float64.max(r, weight * f#amount))
            }, (Map.empty(), 0.0));
            { fades = fades, wall = wall, pull = pull, outline = rim }
        }

    pub def camera(objects: List[Object], walls: List[CollisionShape3d.Box3d], target: Vec3.Vec3, yaw: Float64, pitch: Float64, distance: Float64, fov: Float64, s: State): Camera3d.Camera3d =
        let arm = Float64.max(0.1, distance - s#pull);
        let cam = FollowCamera.camera(target, yaw, pitch, fov, FollowCamera.arm(arm));
        let margin = 0.49 + 1.05 * Float64.abs(Num.sin(pitch));
        let free = FollowCamera.sightDistance(barriers(objects, walls, target), target, yaw, pitch, arm);
        { near = Float64.max(0.08, Float64.min(arm - margin, arm - free + 0.04)) | cam }

    pub def instances(objects: List[Object], s: State): List[Scene3d.Instance3d] =
        objects |> List.mapWithIndex((i, obj) -> {
            let amount = at(i, s)#amount;
            let minimum = match obj#mode {
                case Mode.Fade => 0.20
                case Mode.Hide => 0.0
                case _ => 1.0
            };
            if (amount <= 0.0 or minimum >= 1.0) obj#item
            else Scene3d.withDitherOpacity(Scene3d.instanceFieldsOf(obj#item)#ditherOpacity * ((1.0 - amount) + amount * minimum), obj#item)
        })

    pub def draw(objects: List[Object], cam: Camera3d.Camera3d, target: Vec3.Vec3, hero: List[Scene3d.Instance3d], s: State): List[Scene3d.Instance3d] =
        List.append(instances(objects, s), List.append(hero, OcclusionOutline.draw(cam, target, s#outline, hero)))
}
