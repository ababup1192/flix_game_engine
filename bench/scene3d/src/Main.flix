// 入口。実機の窓で場面を毎コマ描き、区間ごとに 1 行の JSON（BenchRun）を出して閉じる。場面は 2 つ:
//   部屋（既定）… 固定の部屋をカメラを左右へゆっくり振りながら描く
//   物を並べた場面（SCENE=field）… Field のつまみ（Makefile の頭）で物の数・形・材質・動く割合・半透明・影を替える
//   書斎の場面（SCENE=study）… 実写スキャンの家具（Poly Haven の glb。MODELS=<フォルダ>・既定 ../../build/polyhaven-glb・git に入れない）の卓に光る球・燭台・ランタン（src/Study.flix）
//   夜の街灯の場面（SCENE=lamps）… 街灯 8 本・SHADOWS=n で影を落とす灯りの数（0 = 影なし）・MAPSIZE・PCF（src/Lighting.flix）
//   初めての 1 回（FIRST=1 / FIRST=skin / FIRST=preload）… Field の場面で、集まりを初めて載せる・別の値へ替える・骨つきの人物を出すコマの最悪を測る（src/First.flix）
//   光る球の場面（SCENE=orb）… 暗い部屋に強く光る緑の球・ろうそく・赤い瓶・本（src/Orb.flix。view transform の見比べ用）
// PSX=dither|full で部屋を PS1 風の描き方（Scene3d.PsxLook・src/PsxRoom.flix）で描く（Design の解像度・板目の床。PSX=off は同じ場面を切って描く）。
// POST=1 で画面全体の後がけ（App.withPostStackParams の夕方の屋外の preset。POST=doc は同じ見た目を assets/post/dusk.post.json から読む）を掛ける（後がけの重さを前後で比べる・PostStack の手本）。
// 描く道は実機と同じ（App の view → App.Internal.Paint.submitGpuItems → Platform.Draw3d.drawScene3d）。
use fge::LwjglLayer

mod SceneBench {
    use fge::{App, Clock, Color, Gltf, HeadlessLoad, LwjglLayer, Num, PostStack, Render, Scene3d}

    import java.lang.System

    use fge::{Camera3d, Mat4, Mesh3d, Mesh3dShapes, MultiMesh3d, Vec2, Vec3}

    /// 描く場面。
    pub enum Scene {
        case Room(Room.Kit)
        case PsxRoom(PsxRoom.Kit, String)
        case Field(Field.Kit)
        case Factory(Bool, Int32 -> List[Render.PlacedItem])
        case Orb
        case Study(Study.Kit)
        case Lamps(Lighting.Config)
        case First(First.Kit)
    }

    pub type alias World = { t = Float64, now = Clock.Time[Clock.Real], progress = BenchRun.Run, first = First.Run }

    pub def initialWorld(): World = { t = 0.0, now = Clock.zero(), progress = BenchRun.start(), first = First.start() }

    /// 起動直後は JIT とメッシュの初めての上げで dt が荒れるため、各区間の頭を捨てる。
    def warmup(): Int32 = 60

    /// つまみの表の repeat = 同じ条件を続けて測る回数（揺れを見る）。
    pub def planOf(knobs: Map[String, String]): BenchRun.Plan =
        BenchRun.planOf({ warmup = warmup(), frames = 240, segments = BenchRun.intKnob("repeat", 4, knobs) }, knobs)

    /// つまみの表の scene が field かどうか。
    pub def isField(knobs: Map[String, String]): Bool = Map.get("scene", knobs) == Some("field")

    /// カメラの yaw（ラジアン）。正面（北）を中心に ±0.6 を 16 秒ほどで往復する。
    pub def yawAt(t: Float64): Float64 = 0.6 * Num.sin(t * 0.4)

    def knobsOf(scene: Scene, segment: Int32): List[(String, String)] =
        let head = ("bench", BenchRun.quoted("scene3d")) :: ("segment", Int32.toString(segment)) :: Nil;
        match scene {
            case Scene.Room(_)    => List.append(head, ("scene", BenchRun.quoted("room")) :: Nil)
            case Scene.PsxRoom(_, look) => List.append(head, ("scene", BenchRun.quoted("room")) :: ("psx", BenchRun.quoted(look)) :: Nil)
            case Scene.Field(kit) => List.append(head, ("scene", BenchRun.quoted("field")) :: Field.knobFields(kit#config))
            case Scene.Factory(multi, _) =>
                List.append(head, ("scene", BenchRun.quoted("factory")) :: ("n", "1174") :: ("shadow", "1") :: ("multi", if (multi) "1" else "0") :: Nil)
            case Scene.Orb        => List.append(head, ("scene", BenchRun.quoted("orb")) :: Nil)
            case Scene.Study(_)   => List.append(head, ("scene", BenchRun.quoted("study")) :: Nil)
            case Scene.First(kit) => List.append(head, ("scene", BenchRun.quoted("first")) :: Field.knobFields(kit#field#config))
            case Scene.Lamps(cfg) =>
                let shadowed = cfg#shadows |> Option.map(m -> m#maxShadowedLights) |> Option.getWithDefault(0);
                let size = cfg#shadows |> Option.map(m -> m#mapSize) |> Option.getWithDefault(0);
                List.append(head, ("scene", BenchRun.quoted("lamps")) :: ("lamps", Int32.toString(cfg#lamps)) :: ("shadows", Int32.toString(shadowed)) ::
                                  ("mapSize", Int32.toString(size)) :: ("crowd", Int32.toString(cfg#crowd)) :: Nil)
        }

    pub def step(plan: BenchRun.Plan, emit: String -> Unit \ IO, scene: Scene, frame: App.Frame, w: World): World \ IO = match scene {
        case Scene.First(kit) =>
            let (workMs, model) = if (First.isGlbFrame(kit, w#first#frame)) kit#glb() else (0.0, w#first#model);
            let first = { model = model | First.advance(kit, emit, knobsOf(scene, 0), BenchRun.sampleOf(frame, workMs), w#first) };
            { t = w#t + frame#dt, now = frame#realNow, first = first, progress = { done = first#done | w#progress } | w }
        case _ => stepBench(plan, emit, scene, frame, w)
    }

    def stepBench(plan: BenchRun.Plan, emit: String -> Unit \ IO, scene: Scene, frame: App.Frame, w: World): World \ IO =
        if (w#progress#done) w
        else { t = w#t + frame#dt, now = frame#realNow, progress = BenchRun.advance(plan, emit, knobsOf(scene), BenchRun.sampleOf(frame, 0.0), w#progress) | w }

    pub def items(scene: Scene, w: World): List[Render.PlacedItem] = match scene {
        case Scene.Room(kit)  => Room.items(kit, yawAt(w#t))
        case Scene.PsxRoom(kit, look) => PsxRoom.items(kit, PsxRoom.lookOf(look), yawAt(w#t))
        case Scene.Field(kit) => Field.items(kit, w#t)
        case Scene.Factory(_, draw) => draw(w#progress#frameInSegment)
        case Scene.Orb        => Orb.items(0.0)
        case Scene.Study(kit) => Study.items(kit)
        case Scene.Lamps(cfg) => Lighting.lampsItems(cfg, w#t)
        case Scene.First(kit) => First.items(kit, w#first#frame, w#first#model, w#t)
    }

    /// Factory Lab の部品数で描画だけを比較する。共有メッシュと床は起動時に作り、行列と色は毎フレーム同じ手順で用意する。
    def factoryScene(multi: Bool): Scene =
        let white = Color.rgb(1.0, 1.0, 1.0);
        let box = Mesh3dShapes.box(Vec3.v3(1.0, 1.0, 1.0), white) |> Mesh3d.fromPolygons;
        let cylinder = sides -> Mesh3dShapes.cylinder(1.0, 1.0, 1.0, sides, white) |> Mesh3d.fromPolygons;
        let axle = Mat4.rotateZ(1.5707963267948966);
        let batches =
            { mesh = box, first = 152, count = 1021, shape = Mat4.scale(Vec3.v3(1.3, 1.6, 1.1)) } ::
            { mesh = cylinder(16), first = 68, count = 84, shape = Mat4.mul(axle, Mat4.scale(Vec3.v3(0.5, 1.7, 0.5))) } ::
            { mesh = cylinder(24), first = 0, count = 68, shape = Mat4.mul(axle, Mat4.scale(Vec3.v3(0.9, 0.4, 0.9))) } :: Nil;
        let floorMesh = Mesh3dShapes.box(Vec3.v3(72.0, 1.0, 74.0), Color.rgb(0.36, 0.40, 0.43)) |> Mesh3d.fromPolygons;
        let ground = Scene3d.meshInstance(floorMesh, Mat4.translate(Vec3.v3(0.0, -0.5, 0.0)));
        let camera = { far = 180.0 | Camera3d.camera(Vec3.v3(0.0, 57.0, -48.0), 0.0, 0.98, 1.04) };
        let sun = { shadow = Some(Scene3d.directionalShadow()) | Scene3d.directionalLight(Vec3.v3(-0.45, -1.0, 0.35)) };
        let base = { directionalLight = Some(sun),
                     environment = { ambient = Color.rgb(0.38, 0.40, 0.46), hemisphere = 0.3, toonSteps = 0, fog = None, background = None }
                     | Scene3d.scene(camera, Field.design()) };
        // WhyNot: 実時間で動かすと、同じフレーム番号の画素を比較できない。
        Scene.Factory(multi, frame -> {
            let angle = Int32.toFloat64(frame) / 120.0;
            let parts = batches |> List.map(batch -> {
                let rows = Vector.range(batch#first, batch#first + batch#count) |> Vector.map(index -> {
                    let x = Int32.toFloat64(Int32.modulo(index, 34)) * 2.0 - 33.0;
                    let z = Int32.toFloat64(index / 34) * 2.0 - 34.0;
                    let rotation = Mat4.rotateY(angle + Int32.toFloat64(index) * 2.39996);
                    let world = Mat4.mul(Mat4.translate(Vec3.v3(x, 1.0, z)), Mat4.mul(rotation, batch#shape));
                    let tint = if (Int32.modulo(index, 3) == 0) Color.rgb(0.92, 0.52, 0.10) else Color.rgb(0.35, 0.63, 0.77);
                    { world = world, tint = tint }
                });
                { mesh = batch#mesh, rows = rows }
            });
            let scene = if (multi) {
                let meshes = parts |> List.map(part ->
                    MultiMesh3d.build(part#mesh, Vector.length(part#rows), i -> Vector.get(i, part#rows)#world)
                        |> MultiMesh3d.withColors(i -> Vector.get(i, part#rows)#tint));
                { instances = ground :: Nil, multiMeshes = meshes | base }
            } else {
                let instances = parts |> List.flatMap(part -> part#rows |> Vector.toList |> List.map(row ->
                    Scene3d.meshInstance(part#mesh, row#world) |> Scene3d.withTint(row#tint)));
                { instances = ground :: instances | base }
            };
            Render.scene3d(Vec2.zero(), scene) :: Nil
        })

    /// 夜の街灯の場面のつまみ（shadows = 影を落とす灯りの数・0 で影なし・mapsize・pcf）。
    def lampsConfigOf(knobs: Map[String, String]): Lighting.Config =
        let n = BenchRun.intKnob("shadows", 0, knobs);
        let m = { maxShadowedLights = n, mapSize = BenchRun.intKnob("mapsize", 512, knobs), pcfRadius = BenchRun.intKnob("pcf", 1, knobs), bias = 0.04
                | Scene3d.pointShadowMap() };
        { lamps = 8, shadows = if (n > 0) Some(m) else None, crowd = BenchRun.intKnob("crowd", 0, knobs) | Lighting.defaultConfig() }

    /// つまみの表の post（1 = 夕方の屋外の preset・standard / agx / neutral = その view transform だけを替えた同じ後がけ・preset-<名前> = その preset・無し = 掛けない）。
    pub def postOf(knobs: Map[String, String]): Option[PostStack.Stack] = match Map.get("post", knobs) {
        case Some("1")        => Some(PostStack.preset(PostStack.Preset.DuskOutdoor) |> PostStack.withExposure(-0.3))
        case Some("fog")      => Some(PostStack.preset(PostStack.Preset.DuskOutdoor) |> PostStack.withExposure(-0.3) |> PostStack.withHeightFog(Some(fogOf())))
        case Some("haze")     => Some(PostStack.preset(PostStack.Preset.DuskOutdoor) |> PostStack.withExposure(-0.3) |> PostStack.withDistortion(Some(hazeOf())))
        case Some("standard") => Some(lookOf(PostStack.ViewTransform.Standard))
        case Some("agx")      => Some(lookOf(PostStack.ViewTransform.AgX))
        case Some("neutral")  => Some(lookOf(PostStack.ViewTransform.KhronosNeutral))
        case Some(name)       => PostStack.presets() |> List.find(p -> "preset-${p}" == name) |> Option.map(PostStack.preset)
        case None             => None
    }

    /// 床から立つ陽炎（画面の下側の帯）。POST=haze と make haze の見比べで使う。
    pub def hazeOf(): PostStack.Distortion =
        { strength = { x = 3.0, y = 1.5 }, noiseSize = 20.0, speed = { x = 0.0, y = -24.0 },
          mask = PostStack.DistortionMask.BottomBand({ top = 0.45, soft = 0.35 }) }

    /// 床を這う夜の霧（たいまつのまわりがにじむ・むらがゆっくり流れる）。POST=fog と make haze-video LOOK=fog の見比べで使う。
    pub def fogOf(): PostStack.HeightFog =
        { color = Color.rgb(0.42, 0.46, 0.56), density = 0.05, baseHeight = 0.0, heightFalloff = 0.15, startDistance = 0.0, maxOpacity = 0.92,
          noise = Some({ size = 40.0, amount = 0.6, speed = { x = 10.0, y = 4.0 } }), lightGlow = 0.5 | PostStack.heightFog() }

    /// view transform の見比べの後がけ（ブルームと FXAA は同じ・露出 0）。
    def lookOf(vt: PostStack.ViewTransform): PostStack.Stack =
        PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withViewTransform(vt) |> PostStack.withFxaa(true)
            |> PostStack.withBloom(Some({ threshold = 1.0, smoothness = 0.5, size = 0.04, strength = 0.45 | PostStack.bloom() }))

    /// デスクトップとブラウザの入口が同じ App を組む。
    pub def app(plan: BenchRun.Plan, emit: String -> Unit \ IO, scene: Scene): App.App[World, IO] =
        App.make(initialWorld())
            |> App.addSystem(step(plan, emit, scene))
            |> withFirstPreload(scene)
            |> BenchRun.withDiagnostics(plan)
            |> App.withView((_ctx, w) -> checked_ecast(items(scene, w)))

    def withFirstPreload(scene: Scene, app0: App.App[World, IO]): App.App[World, IO] = match scene {
        case Scene.First(kit) => First.withPreload(kit, app0)
        case _                => app0
    }

    /// つまみの表の post の、`*.post.json` から読む形（doc = assets/post/dusk.post.json）。読み込みで 1 回だけ読み、withPost へ渡す。
    pub def postLoadedOf(knobs: Map[String, String]): Option[PostStack.Stack] \ Fs.FileRead = match Map.get("post", knobs) {
        case Some("doc") => Some(PostStack.loadOr(PostStack.preset(PostStack.Preset.Neutral), "assets/post/dusk.post.json"))
        case _           => postOf(knobs)
    }

    /// 後がけの手本: View は場面を返すだけで、トーンマップ・ブルーム・ビネット・FXAA の Pass は PostStack が組む。
    /// Stack は読み込みで 1 回作った物をそのまま返し、毎コマ動かす時刻だけを PostParams で渡す（手順は組み直さない）。
    pub def withPost(post: Option[PostStack.Stack], app0: App.App[World, IO]): App.App[World, IO] = match post {
        case Some(s) => app0 |> App.withPostStackParams(_ -> checked_ecast(s), w -> checked_ecast(PostStack.noParams() |> PostStack.withParamsTime(w#now)))
        case None    => app0
    }

    def loadScene(knobs: Map[String, String]): Result[String, Scene] \ Fs.FileRead + IO =
        if (Option.nonEmpty(First.modeOf(knobs))) firstOf(knobs)
        else if (isField(knobs)) Ok(Scene.Field(Field.kitOf(Field.configOf(knobs))))
        else if (Map.get("scene", knobs) == Some("factory")) Ok(factoryScene(Map.get("multi", knobs) == Some("1")))
        else if (Map.get("scene", knobs) == Some("orb")) Ok(Scene.Orb)
        else if (Map.get("scene", knobs) == Some("lamps")) Ok(Scene.Lamps(lampsConfigOf(knobs)))
        else if (Map.get("scene", knobs) == Some("study")) Study.load(Map.getWithDefault("models", "../../build/polyhaven-glb", knobs)) |> Result.map(Scene.Study)
        else match Map.get("psx", knobs) {
            case Some(look) => Room.loadMeshes() |> Result.map(meshes -> Scene.PsxRoom(PsxRoom.kitOf(Room.kitOf(meshes)), look))
            case None       => Room.loadMeshes() |> Result.map(meshes -> Scene.Room(Room.kitOf(meshes)))
        }

    /// 初めての 1 回の場面（first=skin なら人物の glb を つまみ person の道から読む）。
    def firstOf(knobs: Map[String, String]): Result[String, Scene] \ Fs.FileRead + IO =
        let mode = First.modeOf(knobs) |> Option.getWithDefault(First.Mode.Group);
        if (mode == First.Mode.Skin) {
            let p = Map.getWithDefault("person", "assets/teacher_woman.glb", knobs);
            Fs.FileRead.readBytes(p) |> Result.mapErr(e -> "${p}: 読めない（${e}）") |> Result.flatMap(Gltf.decodeWith(HeadlessLoad.stbDecoder(), Gltf.defaultLoadOptions(), None))
                |> Result.map(model -> Scene.First(First.kitOf(mode, knobs, Some(model))))
        } else Ok(Scene.First(First.kitOf(mode, knobs, None)))

    pub def go(): Unit \ IO =
        let knobs = BenchEnv.knobs(("SCENE", "scene") :: ("COUNT", "n") :: ("SHAPES", "shapes") :: ("MATS", "mats") :: ("MOVING", "moving") :: ("NARROW", "narrow") ::
                                   ("ALPHA", "alpha") :: ("SHADOW", "shadow") :: ("GROUP", "group") :: ("MULTI", "multi") :: ("DITHER", "dither") :: ("CUTOUT", "cutout") :: ("LAMPS", "lamps") :: ("FRAMES", "frames") :: ("REPEAT", "repeat") :: ("DIAG", "diag") :: ("POST", "post") :: ("MODELS", "models") ::
                                   ("SHADOWS", "shadows") :: ("MAPSIZE", "mapsize") :: ("PCF", "pcf") :: ("CROWD", "crowd") :: ("PSX", "psx") ::
                                   ("FIRST", "first") :: ("GROUPS", "groups") :: ("AWAY", "away") :: ("VERTS", "verts") :: ("PERSON", "person") :: ("KEYED", "keyed") :: Nil);
        run {
            match loadScene(knobs) {
                case Err(why) =>
                    println("[scene3d] 家具を読めない: ${why}");
                    System.exit(1)
                case Ok(scene) =>
                    app(planOf(knobs), BenchEnv.emit, scene)
                        |> withPost(postLoadedOf(knobs))
                        |> App.quitWhen((_frame, w) -> checked_ecast(w#progress#done))
                        |> App.launchForBench
            }
        } with LwjglLayer.withProject(".")
          with Fs.FileRead.runWithIO
          with Fs.FileWrite.runWithIO
          with Fs.Glob.runWithIO
          with Fs.ModificationTime.runWithFileTime
          with Fs.FileTime.runWithIO
}

def main(): Unit \ IO =
    if (LwjglLayer.ensureMainThread()) ()
    else SceneBench.go()
