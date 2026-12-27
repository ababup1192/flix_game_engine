// app() をそのまま起動する。ゲームへ足す時は、固定ステップ 1 回ごとに input → drag → updateBodies の順で呼ぶ（app() の addSystem と同じ）。
// 離したら drag を呼ばず、直前の速度をそのまま使う。床などの固定体は掴まない。
mod PhysicsGrab3dExample {
    use Plugin.PhysicsGrab3d
    use fge::{App, Camera3d, Clock, Collider3d, Color, Mat4, Mesh3d, Mesh3dShapes, PhysicsWorld3d, Pointer, PxSpriteAtlas, Quat, Ray3d, Render, RigidBody3d, Scene3d, Ui, Vec2, Vec3}

    pub type alias Grab = { id = Int32, anchor = Vec3.Vec3, distance = Float64 }

    pub type alias State = { ptr = Pointer.State, grab = Option[Grab], hover = Option[Int32], target = Vec3.Vec3,
                             physics = PhysicsWorld3d.PhysicsWorld3d, clock = Clock.Clock[Unit] }

    def step(): Float64 = 1.0 / 60.0

    pub def initial(): State =
        let box = (x, y) -> RigidBody3d.dynamic(Vec3.v3(x, y, 0.0), Collider3d.box(0.5, 0.5, 0.5));
        let physics = PhysicsWorld3d.empty(PhysicsWorld3d.settings(), step())
            |> PhysicsWorld3d.insert(1, RigidBody3d.fixed(Vec3.v3(0.0, -0.5, 0.0), Collider3d.box(8.0, 0.5, 5.0)))
            |> PhysicsWorld3d.insert(2, box(-1.6, 0.5))
            |> PhysicsWorld3d.insert(3, box(0.0, 0.5))
            |> PhysicsWorld3d.insert(4, box(0.0, 1.5))
            |> PhysicsWorld3d.insert(5, box(1.6, 0.5));
        { ptr = Pointer.empty(), grab = None, hover = None, target = Vec3.zero(), physics = physics, clock = Clock.start() }

    pub def camera(): Camera3d.Camera3d = Camera3d.camera(Vec3.v3(0.0, 3.5, -8.0), 0.0, 0.3, 0.8)

    pub def app(): App.App[State, {}] =
        let art = pictures();
        App.make(initial())
            |> App.withFixedStep(step())
            |> App.addClock({ clockOf = s -> s#clock, withClock = (c, s) -> { clock = c | s }, paceOf = _ -> Clock.paceOf(Clock.Run.Running) })
            |> App.addSystem((f, s) -> {
                let next = input(f, s);
                let forces = match next#grab {
                    case Some(g) => drag({ stiffness = 80.0, damping = 12.0, maxForce = 100.0 }, next#target, g#anchor, g#id, next#physics)
                    case None => Nil
                };
                { physics = PhysicsWorld3d.updateBodies(forces, next#physics) | next }
            })
            |> App.addPhysics3d({ physicsOf = s -> s#physics, withPhysics = (p, s) -> { physics = p | s }, clockOf = s -> s#clock })
            |> App.withView((ctx, s) -> Render.scene3d(Vec2.zero(), scene(ctx#visible#size, s)) :: Nil)
            |> App.withUi({ view = view, update = (_, s) -> s })
            |> App.withGeneratedTextures(_ -> art)

    pub def input(f: App.Frame, s: State): State =
        let (ptr, gestures) = Pointer.step(Pointer.defaults(), f, s#ptr);
        let ray = Camera3d.screenPointToRay(camera(), f#viewport, f#cursor);
        let start = (acc, g) -> match g {
            case Pointer.Gesture.Down(_) => match PhysicsWorld3d.raycast(ray, 100.0, s#physics) {
                case Some(r) => match PhysicsWorld3d.bodyOf(r#id, s#physics) {
                    case Some(b) if b#bodyType != RigidBody3d.BodyType.Fixed => { grab = Some({ id = r#id, anchor = begin(r#hit#point, b), distance = r#hit#distance }) | acc }
                    case _ => acc
                }
                case None => acc
            }
            case _ => acc
        };
        let pointed = PhysicsWorld3d.raycast(ray, 100.0, s#physics)
            |> Option.map(r -> r#id)
            |> Option.filter(id -> Option.exists(b -> b#bodyType != RigidBody3d.BodyType.Fixed, PhysicsWorld3d.bodyOf(id, s#physics)));
        let next = List.foldLeft(start, { ptr = ptr, hover = pointed | s }, gestures);
        // WhyNot: 離したことを出来事で見ない — 長押しの後の離しは Tap も DragEnd も出ず、掴んだままになる。
        if (Option.isEmpty(Pointer.pressOf(ptr))) { grab = None | next }
        else match next#grab {
            case Some(g) => { target = Ray3d.pointAt(ray, g#distance) | next }
            case None => next
        }

    pub def begin(point: Vec3.Vec3, body: PhysicsWorld3d.BodyState): Vec3.Vec3 =
        PhysicsGrab3d.localPoint(point, body)

    pub def drag(s: PhysicsGrab3d.Settings, target: Vec3.Vec3, anchor: Vec3.Vec3,
                 id: Int32, w: PhysicsWorld3d.PhysicsWorld3d): List[PhysicsWorld3d.BodyUpdate] =
        match PhysicsWorld3d.bodyOf(id, w) {
            case None => Nil
            case Some(body) => PhysicsGrab3d.pull(s, target, anchor, body) :: Nil
        }

    pub def scene(size: Vec2.Vec2, s: State): Scene3d.Scene3dCmd =
        let cube = (w, h, d, color) -> Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(w, h, d), color));
        let floor = cube(16.0, 1.0, 10.0, Color.rgb8(72, 82, 104));
        let block = cube(1.0, 1.0, 1.0, Color.rgb8(214, 150, 70));
        let lit = cube(1.0, 1.0, 1.0, Color.rgb8(255, 236, 160));
        let held = match s#grab {
            case Some(g) => Some(g#id)
            case None => s#hover
        };
        let bodies = PhysicsWorld3d.bodies(s#physics) |> Vector.toList |> List.map(b ->
            let mesh = if (b#bodyType == RigidBody3d.BodyType.Fixed) floor else if (held == Some(b#id)) lit else block;
            Scene3d.meshInstance(mesh, Mat4.mul(Mat4.translate(b#position), Quat.toMat4(b#rotation))));
        { instances = bodies ::: pullLine(s),
          directionalLight = Some(Scene3d.directionalLight(Vec3.v3(0.4, -1.0, 0.5))),
          environment = { ambient = Color.rgb8(120, 120, 130), background = Some(Color.rgb8(28, 34, 50)) | Scene3d.scene(camera(), size)#environment }
          | Scene3d.scene(camera(), size) }

    /// 掴んだ点から指の先までの線と、両端の丸。
    def pullLine(s: State): List[Scene3d.Instance3d] =
        match s#grab {
            case None => Nil
            case Some(g) => match PhysicsWorld3d.bodyOf(g#id, s#physics) {
                case None => Nil
                case Some(b) =>
                    let at = Vec3.add(b#position, Quat.rotate(b#rotation, g#anchor));
                    let way = Vec3.sub(s#target, at);
                    let color = Color.rgb8(255, 244, 210);
                    let line = Mesh3d.fromPolygons(Mesh3dShapes.cylinder(0.025, 0.025, Vec3.length(way), 8, color));
                    let turn = Quat.rotationArc(Vec3.v3(0.0, 1.0, 0.0), Vec3.normalized(way));
                    // 丸は薄い円柱を手前へ向けた物。
                    let facing = Quat.toMat4(Quat.rotationArc(Vec3.v3(0.0, 1.0, 0.0), Vec3.v3(0.0, 0.0, -1.0)));
                    let dot = (radius, center) -> Scene3d.meshInstance(
                        Mesh3d.fromPolygons(Mesh3dShapes.cylinder(radius, radius, 0.02, 24, color)),
                        Mat4.mul(Mat4.translate(center), facing));
                    Scene3d.meshInstance(line, Mat4.mul(Mat4.translate(Vec3.add(at, Vec3.mul(way, 0.5))), Quat.toMat4(turn))) ::
                        dot(0.09, at) :: dot(0.16, s#target) :: Nil
            }
        }

    pub def view(_s: State): Ui.Node[Unit] =
        let badge = Ui.panel(Ui.Surface.Window, Ui.row(
            Ui.image("grab_hand", { x = 32.0, y = 32.0 }) :: Ui.text(Ui.Role.Body, "ドラッグ") :: Nil));
        Ui.column(badge :: Nil) |> Ui.align(Ui.Align.Center) |> Ui.justify(Ui.Justify.End) |> Ui.padding(Ui.Gap.Large) |> Ui.fill

    // ── ドット絵。自分のテクスチャ名に替えれば、ここから下と app() の withGeneratedTextures は消せる ──

    def pictures(): List[App.GeneratedTexture] =
        picture("grab_hand",
            "....kk......" ::
            "...kwwk....." ::
            "...kwwk....." ::
            "...kwwkkk..." ::
            "...kwwkwwkk." ::
            "kk.kwwwwwwwk" ::
            "kwkkwwwwwwwk" ::
            "kwwkwwwwwwwk" ::
            ".kwwwwwwwwwk" ::
            "..kwwwwwwwk." ::
            "...kwwwwwwk." ::
            "...kkkkkkkk." :: Nil) :: Nil

    /// 1 文字 = 1 画素の小さな絵。同じ名前で Ui.image から引く。
    def picture(name: String, rows: List[String]): App.GeneratedTexture =
        let width = List.head(rows) |> Option.map(String.length) |> Option.getWithDefault(0);
        let argb = rows |> List.flatMap(String.toList) |> List.map(ink) |> List.toVector;
        { name = name, key = name, image = { width = width, height = List.length(rows), argb = argb } }

    def ink(c: Char): Int32 =
        let of = (r, g, b) -> PxSpriteAtlas.argbOf(Color.rgb8(r, g, b));
        match c {
            case 'k' => of(30, 24, 32)
            case 'w' => of(244, 240, 232)
            case _ => 0
        }
}
