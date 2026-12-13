use fge::{App, Camera3d, Color, Flow, FrameDiagnostics, LoadProgress, Mat4, Mesh3d, Num, PostStack, Render, Scene3d, ShaderDoc, Texture3d, Vec2, Vec3}
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.lang.System

// This cut loads its own textures so normal benchmark runs need no Cycles assets.
def noonData(file: String): Vector[Int8] \ Fs.FileRead =
    match Fs.FileRead.readBytes("assets/noon" + file) {
        case Err(_) => bug!("Run ./prepare-noon.sh first. Missing noon${file}")
        case Ok(bytes) => bytes
    }

def noonTexture(file: String): Texture3d.Texture3d \ Fs.FileRead + LoadProgress + IO =
    let bytes = noonData(file);
    let decoded = if (String.endsWith({suffix=".hdr"},file)) Texture3d.decodeHdr(bytes)
        else Texture3d.decodeUsing(LoadProgress.imageDecoder(),bytes);
    match decoded {
        case Ok(tex) => tex
        case Err(reason) => bug!("noon${file}: ${reason}")
    }

def noonShell(atlas: String, irradiance: String): Scene3d.Instance3d \ Fs.FileRead + IO =
    let b = ByteBuffer.wrap(noonData("-shell.uv2")).order(ByteOrder.LITTLE_ENDIAN);
    let uv2 = Vector.range(0,b.capacity()/4) |> Vector.map(i -> Float32.toFloat64(b.getFloat(i*4)));
    let m = match Mesh3d.withUvs2(uv2, mesh("noon-shell")) {
        case Ok(x) => x
        case Err(reason) => bug!("Lightmap: ${reason}")
    };
    let mat = Scene3d.texturedMaterial(atlas, ShaderDoc.FilterMode.Linear)
        |> Scene3d.withMaxMipLevels(4) |> Scene3d.withDoubleSided(true);
    Scene3d.meshInstance(m, Mat4.identity()) |> Scene3d.withMaterial(mat)
        |> Scene3d.withLightmap({intensity=1.36, maxLevels=3 | Scene3d.lightmap(irradiance)})

def noonStack(movie: Bool): PostStack.Stack =
    PostStack.preset(PostStack.Preset.SunnyCity)
        |> PostStack.withQuality(PostStack.Quality.Fixed({bloomScale=if (movie) 0.25 else 0.5,blurTaps=if (movie) 32 else 48}))
        |> PostStack.withExposure(0.39)
        |> PostStack.withAmbientOcclusion(if (movie) None else Some({gtao=true,radius=0.29,intensity=1.07,taps=16 | PostStack.ambientOcclusion()}))
        |> PostStack.withBloom(Some({threshold=0.88,size=0.029,smoothness=0.22,strength=0.48 | PostStack.bloom()}))
        |> PostStack.withColorGrade(Some({contrast=21.0,temperature= -6.0,lift=Color.rgb(0.982,0.994,1.003),gamma=Color.rgb(0.975,0.99,1.02),saturation=1.02 | PostStack.colorGrade()}))
        |> PostStack.withFxaa(false)
        |> PostStack.withVignette(Some({strength=0.36 | PostStack.vignette()}))

type alias NoonFrame = {camera=Camera3d.Camera3d, shot=Int32, time=Float64, focus=Float64, aperture=Float64, frame=Int32}

// Each capture batch includes its own preroll. frame is the index within the cut,
// so temporal jitter stays in phase across batches and history resets on a cut.
def noonTake(file: String): Vector[NoonFrame] \ Fs.FileRead + IO =
    let b = match Fs.FileRead.readBytes("debug/noon-film/" + file) {
        case Ok(bytes) => ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        case Err(_) => bug!("Missing camera track. Run python3 noon/record.py")
    };
    Vector.range(0,b.capacity()/44) |> Vector.map(i -> {
        let at = (k: Int32) -> Float32.toFloat64(b.getFloat(44*i + 4*k));
        let c = Camera3d.camera(Vec3.v3(at(0),at(1),at(2)),at(3),at(4),at(6));
        { camera={roll=at(5),near=0.043,far=60.0 | c}, focus=at(7), aperture=at(8),
          shot=Num.floorInt(at(9)),frame=Num.floorInt(at(10)),time=at(10)/60.0 }
    })

// The binary meshes discard object names. Split at a fresh quad after roughly
// one rounded box (96 vertices), never inside a shared vertex strip.
def noonParts(m: Mesh3d.Mesh3d): List[Mesh3d.Mesh3d] =
    let ids = Mesh3d.indices(m);
    let uv = Option.getWithDefault(Vector.empty(), Mesh3d.uvs(m));
    let part = (base, limit, first, last) -> {
        let rows = (width, v) -> Vector.range(base*width, limit*width) |> Vector.map(i -> Vector.get(i,v));
        let indices = Vector.range(first,last) |> Vector.map(i -> Vector.get(i,ids)-base);
        let raw = Mesh3d.fromArrays({positions=rows(3,Mesh3d.positions(m)), normals=rows(3,Mesh3d.normals(m)),
            colors=rows(3,Mesh3d.colors(m)), indices=indices, skin=None});
        match raw |> Result.flatMap(p -> Mesh3d.withUvs(rows(2,uv),p)) {
            case Ok(p) => p
            case Err(reason) => bug!("Noon mesh at index ${first}: ${reason}")
        }
    };
    let state = Vector.foldLeft((s,v) -> {
        let limit = Int32.max(s#limit,v+1);
        if (v==s#limit and s#limit-s#base>=96 and Int32.modulo(s#i,6)==0)
            {base=v,limit=limit,first=s#i,i=s#i+1,parts=part(s#base,v,s#first,s#i)::s#parts}
        else {limit=limit,i=s#i+1 | s}
    },{base=0,limit=0,first=0,i=0,parts=Nil},ids);
    List.reverse(part(state#base,state#limit,state#first,state#i)::state#parts)

def noonSet(prefix: String, solid: Scene3d.Material3d, mr: String, name: String,
            lettering: String, split: Bool): List[Scene3d.Instance3d] \ Fs.FileRead + IO =
    let id = Mat4.identity();
    let load = (file,mat) -> {
        let m = mesh(prefix + file);
        let material = mat |> Scene3d.withDoubleSided(true);
        let parts = if (split) noonParts(m) else m :: Nil;
        List.map(p -> Scene3d.meshInstance(p,id) |> Scene3d.withMaterial(material),parts)
    };
    let pbr = (m,r) -> solid |> Scene3d.withMetallicRoughness(m,r)
        |> Scene3d.withMetallicRoughnessTexture(mr);
    List.flatten(load("matte",pbr(0.0,1.0)) ::
        load("metal",pbr(0.81,0.31)) ::
        load("enamel",pbr(0.09,0.45)) ::
        load("tile",Scene3d.texturedMaterial(name,ShaderDoc.FilterMode.Linear)
            |> Scene3d.withMaxMipLevels(4) |> Scene3d.withMetallicRoughness(0.02,0.57)) ::
        load("rooms",litPanel(name,0.46)) ::
        load("signs",litPanel(lettering,0.86)) ::
        load("lamps",lamps() |> Scene3d.withEmissionIntensity(2.15)) :: Nil)

def noon(mode: String): App.App[Int32, IO] \ Fs.FileRead + LoadProgress + IO =
    let atlas = noonTexture(".png");
    let lettering = noonTexture("-type.png");
    let measure = mode == "noon-run";
    let movie = mode == "noon-film" or measure;
    let layout = Flow.Cli.envOr("NOON_LAYOUT","instances");
    let manual = movie and layout=="manual";
    let mixed = movie and layout=="mixed";
    let hybrid = movie and layout=="hybrid";
    let fog = noonTexture(if (movie) "-market-air.png" else "-fog.png");
    let lm = noonTexture("-light.hdr");
    let probe = noonTexture("-probe.hdr");
    let name = Texture3d.name(atlas);
    let id = Mat4.identity();
    let wear = noonTexture("-wear.png");
    let mr = noonTexture("-mr.png");
    let solid = Scene3d.texturedMaterial(Texture3d.name(wear),ShaderDoc.FilterMode.Linear)
        |> Scene3d.withWrap(Scene3d.Wrap.Repeat) |> Scene3d.withMaxMipLevels(6);
    let shell = noonShell(name,Texture3d.name(lm));
    let wide = mode == "noon-wide";
    let layer = tex -> litPanel(Texture3d.name(tex),1.04)
        |> Scene3d.withMaxMipLevels(1) |> Scene3d.withAlphaBlend(true);
    let air = build(if (movie) "noon-market-air" else "noon-fog",layer(fog))(id);
    let setOf = prefix -> noonSet(prefix,solid,Texture3d.name(mr),name,Texture3d.name(lettering),movie and not manual);
    let market = shell :: setOf(if (movie) "noon-market-" else "noon-");
    let passage = if (movie) shell :: setOf("noon-passage-") else Nil;
    if (measure) println("background market=${List.length(market)} passage=${List.length(passage)}") else ();
    let split = (label,items) -> if (manual or hybrid) {
        // WhyNot: 明示グループは先に描く。途中の面を抜き出すと同じ深度での順序まで変わる。
        let n = if (manual) List.length(items) else 1;
        let keyed = List.mapWithIndex((i,item) -> (Int32.toString(i),item), List.take(n,items));
        (List.drop(n,items), Scene3d.staticGroup(label, keyed) :: Nil)
    } else (items, Nil);
    let shops = split("market",market);
    let lane = split("passage",passage);
    let sideFog = if (movie) {
        let tex = noonTexture("-passage-air.png");
        Some((tex,build("noon-passage-air",layer(tex))(id)))
    } else None;
    let steam = if (movie) {
        let tex = noonTexture("-steam.png");
        Some((tex,build("noon-steam",layer(tex))))
    } else None;
    let eye = if (wide) Vec3.v3(0.0,1.26,3.34) else Vec3.v3(0.0,1.34,0.0);
    let pitch = if (wide) -0.057 else -0.026;
    let fov = if (wide) 0.973 else 0.54;
    let camera = {near=0.09, far=52.0 | Camera3d.camera(eye,0.0,pitch,fov)};
    let scene = Scene3d.scene(camera,Vec2.v2(1920.0,1080.0));
    let sun = {intensity=4.4,color=Color.rgb(1.0,0.94,0.82),
        shadow=Some({distance=31.0,casterReach=30.0,bias=0.006,normalBias=0.36,softness=if (movie) 0.0 else 0.008,snapCells=if (movie) 4 else 0,strength=1.0 | Scene3d.directionalShadow()})
        | Scene3d.directionalLight(Vec3.v3(-0.19,-1.0,-0.45))};
    let sky = {ambient=Color.rgb(0.228,0.294,0.368),hemisphere=0.18,background=Some(Color.rgb(0.81,0.85,0.92)) | scene#environment};
    let spec = Scene3d.environmentMap(probe)
        |> Scene3d.withEnvironmentIntensity(0.47)
        |> Scene3d.withEnvironmentBox({center=Vec3.v3(0.0,1.65,7.0),min=Vec3.v3(-2.3,0.0,0.0),max=Vec3.v3(2.3,9.0,22.0)});
    let lamp = (x,y,z,p) -> {color=Color.rgb(1.0,0.75,0.49),intensity=p | Scene3d.pointLight(Vec3.v3(x,y,z),2.36)};
    let lights = lamp(1.24,2.075,7.12,2.17) :: lamp(1.32,2.17,9.16,1.42) ::
        lamp(-1.99,2.14,5.88,0.92) :: lamp(-0.1,2.33,19.7,2.2) ::
        lamp(0.73,1.39,5.6,0.51) :: lamp(-0.8,1.38,2.95,0.27) :: Nil;
    let passageSky = Scene3d.gradientSky(Color.rgb(0.25,0.58,0.90),Color.rgb(0.99,0.96,0.91),Color.rgb(0.48,0.45,0.46))
        |> Scene3d.withSkyCurve(3.5)
        |> Scene3d.withSkySun({angularDiameter=0.55, glow=0.68, glowSpread=19.0,
            color=Color.rgb(1.0,0.97,0.90) | Scene3d.skySun(sun#direction)});
    let bounce = {background=None,ambient=Color.rgb(0.34,0.387,0.438),hemisphere=0.13 | sky};
    let lanterns = lamp(1.11,2.08,12.24,3.65) :: lamp(-1.40,2.35,9.12,1.12) ::
        lamp(-0.36,2.37,16.11,1.76) :: Nil;
    let maps = wear :: mr :: atlas :: lettering :: fog :: lm :: probe :: Nil;
    let cmd = {directionalLight=Some(sun),environment=sky,pointLights=lights,
        environmentMap=Some(spec),textures=maps | scene};
    let take = if (movie) noonTake(if (measure) "run.bin" else "take.bin") else Vector.range(0,8) |> Vector.map(i ->
        {camera=camera,shot=0,frame=i,focus=9.85,aperture=0.98,time=0.0});
    let view = (f: NoonFrame) -> {
        let side = f#shot >= 3 and f#shot <= 5;
        let (street,backdrop) = if (side) lane else shops;
        let (extras,textures) = match steam {
            case Some((tex,emit)) if f#shot == 1 =>
                let t = f#time;
                let a = emit(Mat4.trs(Vec3.v3(1.536,1.53,7.61),Vec3.v3(0.14*Num.sin(4.7*t),0.0,0.0),Vec3.v3(1.0,0.89+t*0.42,1.0)));
                let b = emit(Mat4.trs(Vec3.v3(1.535,1.53,7.588),Vec3.v3(0.13*Num.cos(t*5.7),0.0,0.0),Vec3.v3(0.85,0.65+0.4*t,0.78)));
                (a :: b :: Nil, tex :: maps)
            case _ => match sideFog {
                case Some((tex,mist)) if side => (mist :: Nil,tex :: maps)
                case _ => (air :: Nil,maps)
            }
        };
        let env = if (side) bounce else sky;
        let lighting = if (side) lanterns else lights;
        let items = if (mixed) {
            // WhyNot: Do not reuse the instance or the list spine in this benchmark.
            let fresh = List.map(i -> Scene3d.withTint(Scene3d.instanceFieldsOf(i)#tint, i), street);
            let mid = List.length(fresh) / 2;
            List.append(List.take(mid, fresh), List.append(extras, List.drop(mid, fresh)))
        } else if (movie) List.append(extras, street)
        else List.append(street, extras);
        let sceneAt = {camera=f#camera,instances=items,
            groups=backdrop,environment=env,
            sky=if (side) Some(passageSky) else None,pointLights=lighting,textures=textures | cmd};
        Render.scene3d(Vec2.zero(),sceneAt) :: Nil
    };
    let app = noonRun(take,view,measure,movie);
    if (measure and Flow.Cli.envOr("NOON_DIAG","0")=="1") App.withDiagnostics(app) else app

def noonRun(take: Vector[NoonFrame], view: NoonFrame -> List[Render.PlacedItem], measure: Bool, movie: Bool): App.App[Int32, IO] =
    let key = i -> Vector.get(Int32.max(0,i),take);
    App.make(-1)
        |> App.addSystem((_,i) -> {
            if (measure) println("frame ${i+1} ${System.nanoTime()}") else ();
            i+1
        })
        |> App.quitWhen((_,i) -> checked_ecast(i>=Vector.length(take)-1))
        |> App.withView((ctx,i) -> {
            Option.forEach((d: FrameDiagnostics.Diagnostics) -> {
                let c = d#scene3dCounts;
                let cpu = List.foldLeft((total,p) -> total+snd(p),0i64,c#cpuPhases);
                println("diag ${i-1} ${c#drawCalls} ${d#submitNs} ${d#swapNs} ${cpu}")
            },ctx#diagnostics);
            view(key(i))
        })
        |> App.withPostStack(i -> checked_ecast({
            let f = key(i);
            noonStack(movie)
                |> PostStack.withDepthOfField(Some(PostStack.DepthOfField.Physical({focusDistance=f#focus,fStop=f#aperture})))
                |> PostStack.withTemporal({frame=PostStack.TemporalFrame.Index(f#frame),historyWeight=0.73 | PostStack.temporal()})
        }))
