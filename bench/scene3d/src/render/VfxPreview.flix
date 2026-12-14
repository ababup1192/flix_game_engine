mod VfxPreview {
    use fge::{App, Camera3d, Color, GameEngine, HeadlessRender, LwjglLayer, Mat4, Mesh3d, Num,
              ProcessEnv, RawDraw, Render, Scene3d, Timeline, Curve, VideoOut, GpuShot, Vec2, Vec3, Vfx3d, Vfx3dDoc}

    type alias Choice = { id = Option[String], label = String }
    type alias Asset = { path = String, duration = Float64, choices = List[Choice], groups = List[String], player = Vfx3d.Player,
                         rayMaterials = Map[String,{source = String, steps = Int32}] }
    type alias Stage = { occluder = Scene3d.Instance3d, ground = Scene3d.Instance3d, leftWall = Scene3d.Instance3d, rightWall = Scene3d.Instance3d, backWall = Scene3d.Instance3d }
    enum Shading with Eq { case Default case SliceField case LocalRay }
    type alias World = { asset = Asset, other = String, floorMesh = Scene3d.Instance3d, stage = Stage,
                         playing = Bool, time = Float64, yawOffset = Float64, solo = Choice,
                         dragging = Bool, shot = String, stageName = String, error = Option[String], raySteps = Int32, shading = Shading, rayShader = String, volumeDivisor = Int32,
                         emissionClip = Option[(String, Timeline.Timeline[String])] }

    def all(): Choice = { id = None, label = "All" }

    def choices(spec: Vfx3dDoc.Spec): List[Choice] =
        all() :: List.flatMap(group ->
            { id = Some(group#id), label = "Group / ${group#id}" } ::
            List.map(layer -> { id = Some(layer#id), label = "Layer / ${layer#id}" }, group#layers),
            spec#groups)

    def load(path: String, floorMesh: Scene3d.Instance3d, useVortexFields: Bool, raySteps: Int32, rayShader: String, localShading: Bool): Result[String, Asset] \ Fs.FileRead =
        forM (
            text <- Fs.FileRead.read(path) |> Result.mapErr(e -> "${path}: ${e}");
            spec <- Vfx3dDoc.parse(text) |> Result.mapErr(e -> "${path}: ${e}");
            rayMaterials <- if (raySteps > 0 and List.exists(layer -> layer#id == "funnel", List.flatMap(group -> group#layers,spec#groups)))
                Fs.FileRead.read(rayShader)
                    |> Result.mapErr(e -> "${rayShader}: ${e}")
                    |> Result.map(source -> Map.singleton("funnel",{source = if (localShading) "#define FGE_VORTEX_LOCAL_SHADING 1\n" + source else source, steps = raySteps}))
                else Ok(Map.empty())
        ) yield {
            let placement = { id = "preview", position = Vec3.zero(), rotation = Vec3.zero(), seed = 42 };
            let fields = List.foldLeft((acc, group) -> List.foldLeft((materials,layer) -> match layer#kind {
                case Vfx3dDoc.Kind.Volume(cfg) if useVortexFields and layer#id == "funnel" =>
                    Map.insert(layer#id,VortexField.unityFunnel(cfg,layer#life),materials)
                case Vfx3dDoc.Kind.Volume(cfg) if useVortexFields and layer#id == "footprint" =>
                    Map.insert(layer#id,VortexField.ground(cfg,layer#life),materials)
                case _ => materials
            },acc,group#layers),Map.empty(),spec#groups);
            { path = path, duration = spec#duration, choices = choices(spec), rayMaterials = rayMaterials,
              groups = List.map(group -> group#id,spec#groups),
              player = Vfx3d.prepareWithVolumes(spec, placement, floorMesh :: Nil,fields) }
        }

    def ground(): Scene3d.Instance3d =
        let point = (x,z) -> Vec3.v3(x, 0.0, z);
        let points = point(-6.0,-6.0) :: point(-6.0,6.0) :: point(6.0,6.0) :: point(6.0,-6.0) :: Nil;
        let floorMesh = Mesh3d.fromPolygons({ points = points, color = Color.rgb8(212,219,225) } :: Nil);
        Scene3d.meshInstance(floorMesh, Mat4.identity())

    /// 周回カメラの手前に来る壁だけ外せるように、比較用の白い部屋を面ごとに分ける。
    def room(): Stage =
        let polygons = VfxRoom.room();
        let left = polygon -> not List.exists(p -> p#x != -5.0, polygon#points);
        let right = polygon -> not List.exists(p -> p#x != 5.0, polygon#points);
        let back = polygon -> not List.exists(p -> p#z != 5.0, polygon#points);
        let part = pick -> Scene3d.meshInstance(Mesh3d.fromPolygons(List.filter(pick,polygons)),Mat4.identity());
        { occluder = VfxVolumeDepthCheck.wall(), ground = part(p -> not (left(p) or right(p) or back(p))),
          leftWall = part(left), rightWall = part(right), backWall = part(back) }

    def visibleRoom(stage: Stage, eye: Vec3.Vec3): List[Scene3d.Instance3d] =
        let left = if (eye#x >= -5.0) Some(stage#leftWall) else None;
        let right = if (eye#x <= 5.0) Some(stage#rightWall) else None;
        let back = if (eye#z <= 5.0) Some(stage#backWall) else None;
        stage#ground :: List.filterMap(wall -> wall, left :: right :: back :: Nil)

    pub def number(env: Map[String,String], key: String, fallback: Float64): Result[String, Float64] =
        match Map.get(key, env) {
            case None => Ok(fallback)
            case Some(text) => match Float64.fromString(text) {
                case Some(v) if not Float64.isNan(v) and not Float64.isInfinite(v) => Ok(v)
                case _ => Err("${key}: 有限の数を指定してください")
            }
        }

    pub def integer(env: Map[String,String], key: String, fallback: Int32, max: Int32): Result[String, Int32] =
        match Map.get(key, env) {
            case None => Ok(fallback)
            case Some(text) => match Int32.fromString(text) {
                case Some(v) if v > 0 and v <= max => Ok(v)
                case _ => Err("${key}: 1〜${max}の整数を指定してください")
            }
        }

    def selectSolo(id: Option[String], asset: Asset): Result[String, Choice] =
        match List.find(c -> c#id == id, asset#choices) {
            case Some(choice) => Ok(choice)
            case None => Err("VFX_SOLO: ${asset#path} に該当するグループ・レイヤーIDがありません: ${id}")
        }

    def usesRayMaterial(mode: Option[String]): Bool =
        mode == Some("realtime") or mode == Some("fast") or mode == Some("raymarch")

    def loadWorld(env: Map[String, String]): Result[String, World] \ Fs.FileRead =
        let floorMesh = ground();
        let mode = Map.get("VFX_MATERIAL",env);
        let fast = mode == Some("fast");
        let realtime = mode == Some("realtime");
        let useRay = usesRayMaterial(mode);
        let shader = if (fast) "assets/vfx/fire-vortex-fast.glsl" else "assets/vfx/fire-vortex.glsl";
        let vortexPath = if (useRay) "assets/vfx/fire-vortex-ray.vfx.json"
            else if (mode == Some("vortex")) "assets/vfx/fire-vortex-volume.vfx.json" else "assets/vfx/vortex.vfx.json";
        let impactPath = "assets/vfx/impact.vfx.json";
        let path = Map.getWithDefault("VFX_FILE", vortexPath, env);
        let other = Map.getWithDefault("VFX_ALT", if (path == impactPath) vortexPath else impactPath, env);
        forM (
            steps <- if (useRay) integer(env,"VFX_RAY_STEPS",if (fast) 32 else if (realtime) 40 else 192,192) else Ok(0);
            divisor <- integer(env,"VFX_VOLUME_DIVISOR",if (realtime) 0 else if (fast) 3 else 1,8);
            asset <- load(path, floorMesh, mode == Some("vortex"),steps,shader,realtime);
            choice <- selectSolo(Map.get("VFX_SOLO",env), asset);
            time <- number(env, "VFX_TIME", 0.0);
            yawOffset <- number(env, "VFX_YAW", 0.0);
            clip <- emissionTimeline(env)
        ) yield {
            asset = asset, other = other, floorMesh = floorMesh,
            stage = room(),
            solo = choice, time = time, yawOffset = yawOffset,
            playing = Map.get("VFX_TIME",env) == None, dragging = false,
            shot = Map.getWithDefault("VFX_CAMERA",if (useRay) "reference" else "static",env),
            stageName = Map.getWithDefault("VFX_STAGE","room",env), error = None,
             raySteps = steps, rayShader = shader, shading = if (realtime) Shading.LocalRay else if (mode == Some("vortex")) Shading.SliceField else Shading.Default, volumeDivisor = divisor, emissionClip = clip
        }

    def emissionTimeline(env: Map[String, String]): Result[String, Option[(String, Timeline.Timeline[String])]] =
        match Map.get("VFX_EMISSION_LAYER",env) {
            case None => Ok(None)
            case Some(layer) => forM (
                start <- number(env,"VFX_IGNITION_TIME",2.54);
                life <- number(env,"VFX_EMISSION_DURATION",3.2);
                _ <- if (start >= 0.0 and life > 0.0) Ok(()) else Err("発光クリップの開始秒は0以上、長さは正の値にしてください");
                track <- Timeline.build(Timeline.noTempo(),
                    Timeline.insert(Timeline.Duration.Seconds(start),layer,Timeline.Duration.Seconds(life)) :: Nil)
                    |> Result.mapErr(_ -> "発光クリップを作れません")
            ) yield Some((layer,track))
        }

    def nextChoice(id: Option[String], items: List[Choice]): Choice = match items {
        case first :: second :: rest =>
            if (first#id == id) second else nextChoice(id, second :: rest)
        case _ => all()
    }

    def reload(switchFile: Bool, w: World): World \ IO =
        let path = if (switchFile) w#other else w#asset#path;
        match (run { load(path, w#floorMesh,w#shading == Shading.SliceField,w#raySteps,w#rayShader,w#shading == Shading.LocalRay) } with Fs.FileRead.runWithIO) {
            case Err(msg) => { error = Some(msg), playing = false | w }
            case Ok(asset) =>
                let choice = if (switchFile) all() else
                    List.find(c -> c#id == w#solo#id, asset#choices) |> Option.getWithDefault(all());
                { asset = asset, other = if (switchFile) w#asset#path else w#other,
                  solo = choice, dragging = false, error = None,
                  time = if (switchFile) 0.0 else Num.clamp(0.0,asset#duration,w#time) | w }
        }

    def step(frame: App.Frame, w: World): World \ IO =
        let press = key -> App.justPressed(key, frame);
        let hold = key -> App.isDown(key, frame);
        if (press(GameEngine.Key.Tab) or press(GameEngine.Key.R)) reload(press(GameEngine.Key.Tab),w) else {
            let duration = w#asset#duration;
            let drag = frame#mouseDown and (w#dragging or (frame#mouseClicked and frame#cursor#y >= frame#viewport#y-12.0));
            let scrubbing = drag or hold(GameEngine.Key.Left) or hold(GameEngine.Key.Right) or press(GameEngine.Key.Home);
            let playing = if (scrubbing) false else if (press(GameEngine.Key.Space)) not w#playing else w#playing;
            let start = if (playing and w#time >= duration) 0.0 else w#time;
            let time = if (drag) duration*Num.clamp01(frame#cursor#x / Float64.max(1.0,frame#viewport#x))
                       else if (press(GameEngine.Key.Home)) 0.0
                       else if (hold(GameEngine.Key.Left)) start - frame#dt
                       else if (hold(GameEngine.Key.Right)) start + frame#dt
                       else if (playing) start + frame#dt else start;
            let turn = if (hold(GameEngine.Key.A)) -1.0 else if (hold(GameEngine.Key.D)) 1.0 else 0.0;
            let solo = if (press(GameEngine.Key.Digit0)) all()
                       else if (press(GameEngine.Key.S)) nextChoice(w#solo#id,w#asset#choices) else w#solo;
            { playing = playing and time < duration, time = Num.clamp(0.0,duration,time), solo = solo,
              dragging = drag, yawOffset = w#yawOffset + frame#dt*turn | w }
        }

    /// 基準カメラは専用ベンチと画角・注視点をそろえる。
    def cameraOf(w: World): Camera3d.Camera3d =
        let u = if (w#shot == "study") Num.clamp01((w#time-0.76)/1.65) else 1.0;
        let rise = u*u*(3.0-2.0*u);
        let yaw = (if (w#shot == "study") -0.16 + w#time*0.058 else 0.0) + w#yawOffset;
        let radius = 7.45 + 1.9*rise;
        let eye = Vec3.v3(radius*Num.sin(yaw),2.58+0.56*rise,0.0-radius*Num.cos(yaw));
        if (w#shot == "reference") {
            let radiusXZ = Num.sqrt(0.13*0.13 + 9.2*9.2);
            let angle = Num.atan2(0.13,9.2) + w#yawOffset;
            let pos = Vec3.v3(0.2-radiusXZ*Num.sin(angle),1.58,0.0-radiusXZ*Num.cos(angle));
            { far = 1000.0 | Camera3d.camera(pos,angle,0.0-Num.atan2(0.14,radiusXZ),Num.tau()*0.1) }
        } else if (w#shot == "inside") Camera3d.camera(Vec3.v3(0.0,1.58,0.0),w#yawOffset,0.0,Num.tau()*0.1)
        else Camera3d.camera(eye,0.0-yaw,Num.atan2(eye#y-(1.22+1.13*rise),radius),0.6806784)

    def volumeDivisor(pixelHeight: Float64, w: World): Int32 =
        if (w#volumeDivisor > 0) w#volumeDivisor else
            Float64.tryToInt32(Float64.floor(pixelHeight / 135.0 + 0.5)) |> Option.getWithDefault(1) |> Int32.max(1) |> Int32.min(8)

    def items(size: Vec2.Vec2, w: World): List[Render.PlacedItem] =
        let camera = cameraOf(w);
        let base = Scene3d.scene(camera,size);
        let stage = match w#stageName {
            case "empty" => Nil
            case stage if stage == "occluder" or stage == "occluder-edge" =>
                let x = if (stage == "occluder-edge") 2.0 else 0.0;
                Scene3d.withParent(Mat4.translate(Vec3.v3(x,0.0,-5.5)),w#stage#occluder) :: Nil
            case _ => visibleRoom(w#stage,camera#eye)
        };
        let background = if (w#stageName == "room") Color.rgb8(236,240,245) else Color.rgb8(0,0,0);
        let environment = { ambient = Color.rgb8(255,255,255), hemisphere = 0.0, background = Some(background) | base#environment };
        let scene = { volumeDivisor = volumeDivisor(size#y,w), instances = stage, environment = environment | base };
        let sample = Vfx3d.sampleAt(w#asset#player, w#time, w#solo#id);
        let keyed = match w#emissionClip {
            case None => sample
            case Some((layer,track)) =>
                let progress = Timeline.progressOf(layer, Timeline.playheadAt(w#time), track);
                let emission = Curve.piecewiseLinear((0.0,0.0) :: (0.12,1.0) :: (0.60,1.0) :: (1.0,0.0) :: Nil,progress);
                Vfx3d.withVolumeEmission(layer,emission,sample)
        };
        Render.scene3d(Vec2.zero(), Vfx3d.applyToWithRayVolumes(keyed, scene,w#asset#rayMaterials)) :: Nil

    def hud(ctx: App.ViewCtx, w: World): List[Render.PlacedItem] =
        let size = ctx#visible#size;
        let bar = (y,h,width,color) -> RawDraw.box({x=width,y=h},color,0) |> Render.at({x=0.0,y=y});
        let label = (y,msg) -> Render.text(msg, ctx#atlas, 8.0, 1) |> Render.at({x=4.0,y=y});
        let panel = Color.rgb8(25,34,46);
        let status = if (w#playing) "Playing" else "Paused";
        let frameNo = Num.floorInt(w#time*30.0);
        let title = match w#error {
            case Some(_) => "Read failed / see terminal"
            case None => "${status}   ${frameNo}f @ 30fps   ${w#solo#label}"
        };
        bar(0.0,29.0,size#x,panel) :: label(1.0,w#asset#path) :: label(10.0,title) ::
        label(19.0,"Space play   < > seek   A/D orbit   S solo   0 all   Tab file   R reload") ::
        bar(size#y-8.0,8.0,size#x,panel) ::
        (RawDraw.box({x=size#x*Num.clamp01(w#time/w#asset#duration),y=4.0},Color.rgb8(65,199,220),1)
            |> Render.at({x=0.0,y=size#y-6.0})) :: Nil

    def runApp(w: World): Unit \ IO =
        run {
            App.make(w)
                |> App.addSystem((frame,state) -> {
                    let next = step(frame,state);
                    if (next#error != state#error) match next#error {
                        case Some(msg) => println(msg)
                        case None => ()
                    } else ();
                    next
                })
                |> App.withView((ctx,state) -> {
                    let size = ctx#visible#size;
                    let pixelHeight = size#y * ctx#display#designScale * ctx#display#scaleFactor;
                    checked_ecast(items(size,{volumeDivisor = volumeDivisor(pixelHeight,state) | state}))
                })
                |> App.withHudView((ctx,state) -> checked_ecast(hud(ctx,state)))
                |> App.launchForBench
        } with LwjglLayer.withProject(".")
          with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO
          with Fs.Glob.runWithIO with Fs.ModificationTime.runWithFileTime with Fs.FileTime.runWithIO

    def fail(msg: String): Unit \ IO = { println("[vfx-preview] ${msg}"); ProcessEnv.exitWith(1) }

    pub def launch(): Unit \ IO =
        let env = ProcessEnv.snapshot();
        let usesGl = match Map.get("FLIX_GE_BACKEND",env) {
            case Some(backend) => String.toLowerCase(String.trim(backend)) == "gl"
            case None => Map.memberOf("FLIX_GE_GL_LOG",env)
        };
        match (run { loadWorld(if (usesGl) env else sliceEnv(env)) } with Fs.FileRead.runWithIO) {
            case Err(msg) => fail(msg)
            case Ok(w) => runApp(w)
        }

    type alias Sequence = { count = Int32, fps = Int32, orbit = Bool }

    def writeFrames(cfg: HeadlessRender.RenderConfig, w: World, sequence: Sequence, prefix: String): Unit \ IO =
        foreach (i <- List.range(0,sequence#count)) {
            let state = if (sequence#orbit)
                { yawOffset = w#yawOffset + 6.283185307179586*Int32.toFloat64(i)/Int32.toFloat64(sequence#count) | w }
                else { time = w#time + Int32.toFloat64(i)/Int32.toFloat64(sequence#fps) | w };
            let scene = Render.softSceneOf(_ -> None,items(cfg#design,state));
            HeadlessRender.renderPngSoft(cfg,scene,"${prefix}${i}")
        }

    /// IDがパス区切りを含む場合も出力先を一定に保つため、JSON順の番号をファイル名に使う。
    def writeGroups(cfg: HeadlessRender.RenderConfig, w: World, sequence: Sequence, index: Int32, ids: List[String]): Unit \ IO =
        match ids {
            case Nil => ()
            case id :: rest =>
                let prefix = "group-${index}-";
                println("[vfx-preview] ${id} -> ${cfg#outDir}/${prefix}0.png");
                writeFrames(cfg,{ solo = { id = Some(id), label = id } | w },sequence,prefix);
                writeGroups(cfg,w,sequence,index+1,rest)
        }

    def outputConfig(w: World, outDir: String): HeadlessRender.RenderConfig =
        let cfg = { scale = 1, outDir = outDir, fontTtf = "assets/Xolonium-Regular.ttf" | HeadlessRender.defaults() };
        if (w#shot == "reference" or w#shot == "inside")
            {design = Vec2.v2(648.0,400.0), frameW = 648, frameH = 400 | cfg}
        else cfg

    def sliceEnv(env: Map[String,String]): Map[String,String] =
        if (usesRayMaterial(Map.get("VFX_MATERIAL",env))) {
            let adjusted = Map.insert("VFX_CAMERA",Map.getWithDefault("VFX_CAMERA","reference",env),env)
                |> Map.insert("VFX_MATERIAL","vortex");
            if (Map.get("VFX_FILE",env) == Some("assets/vfx/fire-vortex-ray.vfx.json"))
                Map.insert("VFX_FILE","assets/vfx/fire-vortex-volume.vfx.json",adjusted)
            else adjusted
        } else env

    pub def timing(): Unit \ IO =
        let supplied = ProcessEnv.snapshot();
        let env = Map.insert("VFX_MATERIAL",Map.getWithDefault("VFX_MATERIAL","raymarch",supplied),supplied);
        match (run { loadWorld(env) } with Fs.FileRead.runWithIO) {
            case Err(why) => fail(why)
            case Ok(w) =>
                let cfg = outputConfig(w,"");
                match (integer(env,"VFX_BENCH_WIDTH",cfg#frameW,8192),integer(env,"VFX_BENCH_HEIGHT",cfg#frameH,8192)) {
                    case (Err(why),_) => fail(why)
                    case (_,Err(why)) => fail(why)
                    case (Ok(width),Ok(height)) =>
                        let size = Vec2.v2(Int32.toFloat64(width),Int32.toFloat64(height));
                        let profile = Map.get("VFX_BENCH_PROFILE",env);
                        if (profile == Some("1") or profile == Some("noise")) {
                            if (Map.get("VFX_MATERIAL",env) != Some("raymarch") or w#asset#path != "assets/vfx/fire-vortex-ray.vfx.json" or w#solo#id != None)
                                fail("VFX_BENCH_PROFILE uses the complete raymarch vortex scene")
                            else {
                                let t = if (Map.memberOf("VFX_TIME",env)) w#time else 4.25;
                                if (t <= 0.0 or t >= 7.8) fail("VFX_TIME must be inside the funnel lifetime")
                                else VfxRayTiming.profile(width,height,t,profile == Some("noise"),Render.drawScenes3d(items(size,{time = t | w})))
                            }
                        } else if (Map.get("VFX_BENCH_SEQUENCE",env) == Some("1")) {
                            let frame = {viewport = size | App.emptyFrame()};
                            VfxRayTiming.sequence(width,height,w#asset#duration,{time = 0.0, playing = true | w},
                                (dt,state) -> step({dt = dt | frame},state),
                                state -> Render.drawScenes3d(items(size,state)))
                        } else VfxRayTiming.measure(width,height,if (Map.memberOf("VFX_TIME",env)) w#time :: Nil else 1.0 :: 4.25 :: 7.0 :: Nil,t ->
                            Render.drawScenes3d(items(size,{time = t | w})))
                }
        }

    /// 実機と同じ描画経路で、指定したローカル秒の連番を保存する。
    pub def video(): Unit \ IO =
        let env = ProcessEnv.snapshot();
        let outputEnv = if (usesRayMaterial(Map.get("VFX_MATERIAL",env)) and Map.get("FGE_GPU",env) == None)
            Map.insert("FGE_GPU","on",env) else env;
        let settings = VideoOut.settingsOf(outputEnv);
        match (forM (
            w <- run { loadWorld(if (settings#gpu != GpuShot.Mode.On or settings#paint != VideoOut.PaintRange.All) sliceEnv(env) else env) } with Fs.FileRead.runWithIO;
            baseCfg <- Ok(outputConfig(w,Map.getWithDefault("VFX_OUT","debug/vfx-video",env)));
            width <- integer(env,"VFX_VIDEO_WIDTH",baseCfg#frameW,8192);
            height <- integer(env,"VFX_VIDEO_HEIGHT",baseCfg#frameH,8192);
            count <- integer(env,"VFX_FRAMES",214,36000);
            fps <- integer(env,"VFX_FPS",24,240)
        ) yield (w,count,fps,width,height)) {
            case Err(why) => fail(why)
            case Ok((w,count,fps,width,height)) =>
                let outDir = Map.getWithDefault("VFX_OUT","debug/vfx-video",env);
                let cfg = { design = Vec2.v2(Int32.toFloat64(width),Int32.toFloat64(height)), frameW = width, frameH = height | outputConfig(w,outDir) };
                let video = { outDir = outDir, fps = fps, soft = cfg, softFonts = _ -> cfg#fontAtlas,
                              extraFonts = Map.empty(), images = Nil, wanted = _ -> true, bakeSurfaces = false, encoders = Nil,
                              scene = _ -> i -> items(cfg#design,{time = w#time + Int32.toFloat64(i)/Int32.toFloat64(fps) | w}) };
                let painter = VideoOut.writeFrames(settings,video,List.range(0,count));
                println("[vfx-video] ${painter}: ${outDir}")
        }

    pub def capture(): Unit \ IO =
        let env = ProcessEnv.snapshot();
        let params = forM (
            world <- run { loadWorld(sliceEnv(env)) } with Fs.FileRead.runWithIO;
            count <- integer(env,"VFX_FRAMES",1,36000);
            fps <- integer(env,"VFX_FPS",30,240)
        ) yield (world,count,fps);
        match params {
            case Err(msg) => fail(msg)
            case Ok((w,count,fps)) =>
                let cfg = outputConfig(w,Map.getWithDefault("VFX_OUT","debug/vfx-preview",env));
                let sequence = { count = count, fps = fps, orbit = Map.get("VFX_ORBIT",env) == Some("1") };
                if (Map.get("VFX_GROUPS",env) == Some("1"))
                    writeGroups(cfg,w,sequence,1,w#asset#groups)
                else writeFrames(cfg,w,sequence,"")
        }
}
