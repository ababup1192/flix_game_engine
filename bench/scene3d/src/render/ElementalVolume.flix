// Elemental Atlas II と同じ時刻のカーブを通常の Scene3d に渡す比較用の作例。
mod ElementalVolume {
    use fge::{Camera3d, Color, HeadlessRender, Mat4, Mesh3d, Num, PostStack, ProcessEnv, Render, ShaderJson, Scene3d, Vec2, Vec3, Vfx3d, Vfx3dDoc, VideoOut}
    pub enum Extra { case None case Meshes(Float64 -> List[Scene3d.Instance3d]) case Field(ElementalFields.Scene) }
    pub type alias Scene = { extra = Extra, players = List[Vfx3d.Player], vapor = Bool, occluder = Scene3d.Instance3d, floorMesh = Scene3d.Instance3d,
                         material = String }
    type alias Pose = { reach = Float64, front = Float64, lift = Float64, fade = Float64, exhaust = Float64 }

    def ease(lo: Float64, hi: Float64, t: Float64): Float64 =
        let x = Num.clamp01((t-lo)/(hi-lo));
        x*x*(3.0-2.0*x)

    def bell(t: Float64, center: Float64, width: Float64): Float64 =
        let d = (t-center)/width;
        Float64.exp(0.0-d*d)

    def key(vapor: Bool, t: Float64): Pose =
        let onset = (if (vapor) 0.17 else 0.105) + 0.024;
        let attack = if (vapor) 0.31 else 0.39;
        let end = onset + attack;
        { reach = 0.07+0.93*ease(onset,end,t)+0.13*bell(t,end,0.14)+0.075*bell(t,end+0.19,0.071),
          front = ease(onset-0.035,0.82,t), lift = ease(onset+0.015,end+0.115,t),
          fade = ease(onset-0.07,onset+0.055,t)*(1.0-ease(if (vapor) 0.60 else 0.59,0.975,t)),
          exhaust = ease(onset+0.12,onset+0.38,t)*(1.0-ease(0.77,1.0,t)) }

    def parameters(vapor: Bool, seconds: Float64): Vector[Float64] =
        let at = Num.clamp01(seconds/3.6)*32.0;
        let i = Float64.floor(at);
        let a = key(vapor,i/32.0);
        let b = key(vapor,(i+1.0)/32.0);
        let mix = (x,y) -> x+(y-x)*(at-i);
        Vector#{mix(a#reach,b#reach), mix(a#front,b#front), mix(a#lift,b#lift), mix(a#fade,b#fade),
                mix(a#exhaust,b#exhaust), if (vapor) 1.0 else 0.0, if (vapor) 1.1766 else 1.04,
                if (vapor) 0.705 else 1.1978}

    def floorInstance(): Scene3d.Instance3d =
        let point = (x,z) -> Vec3.v3(x,0.0,z);
        let points = point(-25.0,-25.0) :: point(-25.0,25.0) :: point(25.0,25.0) :: point(25.0,-25.0) :: Nil;
        Scene3d.meshInstance(Mesh3d.fromPolygons({points = points, color = Color.rgb8(34,43,51)} :: Nil), Mat4.identity())

    pub def load(tag: String, multiple: Bool): Result[String,Scene] \ Fs.FileRead =
        let floorMesh = floorInstance();
        let empty: Scene = { extra = Extra.None, players = Nil, occluder = VfxVolumeDepthCheck.wall(), floorMesh = floorMesh, vapor = false, material = "" };
        if (List.exists(name -> name == tag,"wind" :: "dark" :: "light" :: Nil))
            ElementalFields.load(tag,floorMesh) |> Result.map(field -> {extra = Extra.Field(field) | empty})
        else if (tag == "lightning") Ok({extra = Extra.Meshes(ElementalLightning.prepare()) | empty})
        else if (List.exists(name -> name == tag,"water" :: "ice" :: "earth" :: Nil))
            Ok({extra = Extra.Meshes(ElementalSurfaces.prepare(tag)) | empty})
        else loadMedium(tag,multiple,floorMesh)

    def loadMedium(tag: String, multiple: Bool, floorMesh: Scene3d.Instance3d): Result[String,Scene] \ Fs.FileRead =
        let file = "assets/vfx/elemental-" + tag + ".vfx.json";
        forM (
            text <- Fs.FileRead.read(file) |> Result.mapErr(e -> "${file}: ${e}");
            spec <- Vfx3dDoc.parse(text);
            _ <- Vfx3d.validateWebGpuVolumes(spec,Set.singleton("elemental-medium"));
            shader <- Fs.FileRead.read("assets/vfx/elemental-volume.wgsl") |> Result.mapErr(e -> "${e}")
        ) yield {
            let player = (x,seed) -> Vfx3d.prepare(spec,
                {id = "${tag}-${seed}", position = Vec3.v3(x,0.0,0.0), rotation = Vec3.zero(), seed = seed},floorMesh :: Nil);
            { extra = Extra.None, players = if (multiple) player(-0.86,73) :: player(0.86,17) :: Nil else player(0.0,73) :: Nil,
              occluder = VfxVolumeDepthCheck.wall(), floorMesh = floorMesh, vapor = tag == "poison", material = shader }
        }

    def camera(stage: String): Camera3d.Camera3d =
        let yaw = 0.0-Num.atan2(0.36,1.0);
        let pitch = Num.atan2(0.32,Num.sqrt(1.0+0.36*0.36));
        if (stage == "inside") Camera3d.camera(Vec3.v3(0.0,0.38,-0.13),yaw,0.06,0.95)
        else {
            // 遠い透視カメラで、中央平面の縦幅を元の直交カメラの2.8に揃える。
            let distance = 32.0;
            let offset = distance/Num.sqrt(1.0+0.36*0.36+0.32*0.32);
            Camera3d.camera(Vec3.v3(0.36*offset,0.86+0.32*offset,0.0-offset),yaw,pitch,2.0*Num.atan2(1.4,distance))
        }

    pub def items(asset: Scene, size: Vec2.Vec2, t: Float64, stage: String, solo: Option[String], steps: Int32, divisor: Int32): List[Render.PlacedItem] =
        let base = Scene3d.scene(camera(stage),size);
        let sceneMeshes = match stage {
            case "empty" => Nil
            case "occluder" => Scene3d.withParent(Mat4.translate(Vec3.v3(0.54,0.0,-1.50)),asset#occluder) :: asset#floorMesh :: Nil
            case "occluder-edge" => Scene3d.withParent(Mat4.translate(Vec3.v3(2.6,0.0,-1.50)),asset#occluder) :: asset#floorMesh :: Nil
            case _ => asset#floorMesh :: Nil
        };
        let scene = { volumeDivisor = divisor, instances = sceneMeshes, environment = { ambient = Color.rgb8(255,255,255), hemisphere = 0.0,
                      background = Some(Color.rgb8(22,30,38)) | base#environment } | base };
        let rendered = match asset#extra {
            case Extra.Field(field) => ElementalFields.apply(field,t,scene,steps)
            case Extra.Meshes(draw) =>
                let fx = draw(t);
                {instances = List.append(fx,scene#instances) | scene}
            case Extra.None => applyMedium(asset,t,solo,steps,scene)
        };
        Render.scene3d(Vec2.zero(),rendered) :: Nil

    def applyMedium(asset: Scene, t: Float64, solo: Option[String], steps: Int32, scene: Scene3d.Scene3dCmd): Scene3d.Scene3dCmd =
        let mat = {source = asset#material, steps = steps, parameters = parameters(asset#vapor,t)};
        let mats = Map.singleton("elemental-medium",mat);
        List.foldLeft((acc,p) ->
            Vfx3d.applyToWithWebGpuVolumes(Vfx3d.sampleAt(p,t,solo),acc,mats), scene, asset#players)

    pub def tags(element: String): Result[String,List[String]] =
        let allTags = "water" :: "ice" :: "poison" :: "fire" :: "wind" :: "earth" :: "lightning" :: "dark" :: "light" :: Nil;
        if (element == "all") Ok(allTags)
        else if (element == "both") Ok("poison" :: "fire" :: Nil)
        else if (List.exists(name -> name == element,allTags)) Ok(element :: Nil)
        else Err("VFX_ELEMENT: all / both / water / ice / poison / fire / wind / earth / lightning / dark / light")

    pub def loadScenes(names: List[String], multiple: Bool): Result[String,List[Scene]] \ Fs.FileRead = match names {
        case Nil => Ok(Nil)
        case tag :: rest => forM (scene <- load(tag,multiple); others <- loadScenes(rest,multiple)) yield scene :: others
    }

    pub def position(seconds: Float64, count: Int32, looping: Bool): (Int32, Float64) =
        let elapsed = Float64.max(seconds,0.0);
        let index = Num.floorInt(elapsed/3.6);
        let n = Int32.max(count,1);
        let localIndex = if (looping) index else Int32.min(index,n-1);
        (Int32.modulo(localIndex,n), elapsed-Int32.toFloat64(localIndex)*3.6)

    pub def video(): Unit \ IO =
        let env = ProcessEnv.snapshot();
        let element = Map.getWithDefault("VFX_ELEMENT","both",env);
        let stage = Map.getWithDefault("VFX_STAGE","room",env);
        let outDir = Map.getWithDefault("VFX_OUT","debug/elemental-volume",env);
        let resources = forM (
            names <- tags(element);
            scenes <- run { loadScenes(names,stage == "multiple") } with Fs.FileRead.runWithIO;
            fps <- VfxPreview.integer(env,"VFX_FPS",30,240);
            count <- VfxPreview.integer(env,"VFX_FRAMES",(List.length(names)*18*fps/5),36000);
            width <- VfxPreview.integer(env,"VFX_VIDEO_WIDTH",960,8192);
            height <- VfxPreview.integer(env,"VFX_VIDEO_HEIGHT",600,8192);
            steps <- VfxPreview.integer(env,"VFX_RAY_STEPS",68,192);
            divisor <- VfxPreview.integer(env,"VFX_VOLUME_DIVISOR",1,4);
            start <- VfxPreview.number(env,"VFX_TIME",0.0);
            stack <- run { loadStudioStack(Map.getWithDefault("VFX_LOOK","reference",env)) } with Fs.FileRead.runWithIO
        ) yield (scenes,fps,count,width,height,steps,divisor,start,stack);
        match resources {
            case Err(e) => { println(e); ProcessEnv.exitWith(1) }
            case Ok((scenes,fps,count,width,height,steps,divisor,start,stack)) =>
                let size = Vec2.v2(Int32.toFloat64(width),Int32.toFloat64(height));
                let clear = Color.rgb8(22,30,38);
                let view = i -> {
                    let t = start+Int32.toFloat64(i)/Int32.toFloat64(fps);
                    let (index,time) = position(t,List.length(scenes),false);
                    let world = match List.nth(index,scenes) {
                        case Some(asset) => items(asset,size,time,stage,Map.get("VFX_SOLO",env),steps,divisor)
                        case None => Nil
                    };
                    PostStack.build({size = size, clear = clear, world = world},stack)
                };
                let cfg = { design = size, scale = 1, outDir = outDir, frameW = width, frameH = height,
                            fontTtf = "assets/Xolonium-Regular.ttf" | HeadlessRender.defaults() };
                let settings = VideoOut.settingsOf(Map.insert("FGE_GPU","off",Map.insert("FGE_PNG_PAINTER","webgpu",env)));
                let video = { outDir = outDir, fps = fps, soft = cfg, softFonts = _ -> cfg#fontAtlas,
                              extraFonts = Map.empty(), images = Nil, wanted = _ -> true, bakeSurfaces = false, encoders = Nil,
                              scene = _ -> i -> view(i)#present :: Nil };
                let painter = VideoOut.writeFramesWithPasses(settings,video,_ -> i -> view(i)#plan,List.range(0,count));
                println("[elemental-volume] ${painter}: ${outDir}");
                if (painter == VideoOut.Painter.WebGpu) () else ProcessEnv.exitWith(1)
        }
    pub def loadStudioStack(look: String): Result[String,PostStack.Stack] \ Fs.FileRead =
        let base = PostStack.preset(PostStack.Preset.Neutral);
        if (look == "agx") Ok(base
            |> PostStack.withViewTransform(PostStack.ViewTransform.AgX)
            |> PostStack.withBloom(Some({threshold = 0.31, strength = 0.36 | PostStack.bloom()})))
        else if (look == "reference") forM (
            high <- ShaderJson.load("assets/vfx/elemental-highlights.shader.json") |> Result.mapErr(e -> "elemental-highlights: ${e}");
            film <- ShaderJson.load("assets/vfx/elemental-film.shader.json") |> Result.mapErr(e -> "elemental-film: ${e}")
        ) yield {
            let bright: PostStack.CustomPass = {name = "elemental_glow", at = PostStack.CustomAt.BeforeBloom,
                spec = high, reads = PostStack.Read.SceneColor :: Nil, scale = 0.25};
            let tone: PostStack.CustomPass = {name = "elemental_film", at = PostStack.CustomAt.BeforeBloom, spec = film,
                reads = PostStack.Read.SceneColor :: PostStack.Read.Pass("elemental_glow") :: Nil, scale = 1.0};
            base |> PostStack.withCustom(bright :: tone :: Nil)
        } else Err("VFX_LOOK: reference / agx")

}
