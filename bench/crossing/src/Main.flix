use fge::{App, MultiMesh3d, Color, Flow, LwjglLayer, Mat4, Mesh3d, Num, PostStack, Render, Scene3d, ShaderDoc, Vec2, Vec3}
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.lang.System

// Shared interleaved float32 buffer. Position, normal, linear RGB and UV.
def mesh(name: String): Mesh3d.Mesh3d \ Fs.FileRead + IO =
    let b = match Fs.FileRead.readBytes("assets/" + name + ".bin") {
        case Err(_) => bug!("Asset missing: ${name}")
        case Ok(bytes) => ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
    };
    let n = b.getInt(0);
    let k = b.getInt(4);
    let field = (offset, width) -> Vector.range(0,n*width) |> Vector.map(i ->
        Float32.toFloat64(b.getFloat(8 + 4*(11*(i/width) + Int32.modulo(i,width) + offset))));
    let ids = Vector.range(0,k) |> Vector.map(i -> b.getInt(8 + n*44 + i*4));
    let raw = Mesh3d.fromArrays({ positions = field(0,3), normals = field(3,3), colors = field(6,3) |> Vector.map(x -> Num.sqrt(x)), indices = ids, skin = None });
    match raw |> Result.flatMap(m -> Mesh3d.withUvs(field(9,2), m)) {
        case Ok(m) => m
        case Err(reason) => bug!("${name}: ${reason}")
    }

def paint(): Scene3d.Material3d =
    let vc = chan -> ShaderDoc.Field.VertexColor({ chan = chan });
    let rgb = ShaderDoc.Shade.Rgb({r=vc(ShaderDoc.TexChan.R),g=vc(ShaderDoc.TexChan.G),b=vc(ShaderDoc.TexChan.B)});
    Scene3d.material({ name = "crossing", cycleRate = 0.0, bindings = Nil,
        out = ShaderDoc.Out.Fill({ shade = rgb, alpha = ShaderDoc.Field.Const(1.0) }) })

// Only the brightest paint chips (headlamps, brake lights, signals) bloom.
def lamps(): Scene3d.Material3d =
    let square = a -> ShaderDoc.Field.Bin({op=ShaderDoc.BinOp.Mul,a=a,b=a});
    let energy = chan -> square(square(square(ShaderDoc.Field.VertexColor({chan=chan}))));
    let glow = ShaderDoc.Shade.Rgb({r=energy(ShaderDoc.TexChan.R),g=energy(ShaderDoc.TexChan.G),b=energy(ShaderDoc.TexChan.B)});
    paint() |> Scene3d.withEmission(glow) |> Scene3d.withEmissionIntensity(1.44)

def look(): PostStack.Stack =
    PostStack.preset(PostStack.Preset.Neutral)
        |> PostStack.withAmbientOcclusion(Some({ gtao = true, radius = 0.56, intensity = 0.97, taps = 16 | PostStack.ambientOcclusion() }))
        |> PostStack.withBloom(Some({ threshold = 0.52, smoothness = 0.26, size = 0.045, strength = 1.08 | PostStack.bloom() }))
        |> PostStack.withColorGrade(Some({ contrast = 8.0, saturation = 0.93 | PostStack.colorGrade() }))
        |> PostStack.withExposure(0.22)
        |> PostStack.withFxaa(true)
        |> PostStack.withVignette(Some({ strength = 0.26 | PostStack.vignette() }))

type alias Part = Mat4.Mat4 -> Scene3d.Instance3d
def build(name: String, mat: Scene3d.Material3d): Part \ Fs.FileRead + IO =
        let m = mesh(name);
        let material = mat |> Scene3d.withDoubleSided(true);
        transform -> Scene3d.meshInstance(m, transform) |> Scene3d.withMaterial(material)

def surface(name: String): Scene3d.Material3d =
    Scene3d.texturedMaterial(name, ShaderDoc.FilterMode.Linear)
        |> Scene3d.withMaxMipLevels(6)
        |> Scene3d.withWrap(Scene3d.Wrap.Repeat)
        |> Scene3d.withBumpField(ShaderDoc.Field.Tex({ name = name, chan = ShaderDoc.TexChan.G }), 0.26)

type alias Route = { x = Float64, z = Float64, dx = Float64, dz = Float64, yaw = Float64,
    scale = Float64, phase = Float64, start = Float64, duration = Float64 }

type alias Batch = { base = MultiMesh3d.MultiMesh3d, routes = Vector[Route], part = Int32 }
type alias City = { tracks = Vector[Float32], count = Int32, staticItems = List[Scene3d.Instance3d], batches = List[Batch], signals = Vector[List[Scene3d.Instance3d]] }

def routes(name: String): Vector[Route] \ Fs.FileRead + IO =
    let b = match Fs.FileRead.readBytes("assets/" + name + ".route") {
        case Err(_) => bug!("Missing route: ${name}")
        case Ok(bytes) => ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
    };
    Vector.range(0,b.getInt(0)) |> Vector.map(i -> {
        let at = (j: Int32) -> Float32.toFloat64(b.getFloat(4 + 4*(i*9+j)));
        { x = at(0), z = at(1), dx = at(2), dz = at(3), yaw = at(4),
          scale = at(5), phase = at(6), start = at(7), duration = at(8) }
    })

def batch(name: String, part: Int32, paths: Vector[Route]): Batch \ Fs.FileRead + IO =
    let base = MultiMesh3d.build(mesh(name),Vector.length(paths),_ -> Mat4.identity())
        |> MultiMesh3d.withMaterial((if (part == 5) lamps() else paint()) |> Scene3d.withDoubleSided(true));
    { base = base, routes = paths, part = part }

def litPanel(name: String, amount: Float64): Scene3d.Material3d =
    let read = chan -> ShaderDoc.Field.Sampler({ filter = ShaderDoc.FilterMode.Linear,
        of = ShaderDoc.Field.Tex({ name = name, chan = chan }) });
    let light = ShaderDoc.Shade.Rgb({ r=read(ShaderDoc.TexChan.R), g=read(ShaderDoc.TexChan.G), b=read(ShaderDoc.TexChan.B) });
    Scene3d.texturedMaterial(name,ShaderDoc.FilterMode.Linear)
        |> Scene3d.withMaxMipLevels(6) |> Scene3d.withEmission(light) |> Scene3d.withEmissionIntensity(amount)

def load(): City \ Fs.FileRead + IO =
    let blocks = build("blocks",surface("stone"));
    let alloy = build("alloy",surface("alloy"));
    let glow = build("glow",lamps());
    let signs = build("signs",litPanel("atlas",0.7));
    let fascia = build("fascia",litPanel("fascia",0.64));
    let facade = build("facade",litPanel("facade",0.33));
    let ground = build("ground", Scene3d.texturedMaterial("wet",ShaderDoc.FilterMode.Linear)
        |> Scene3d.withWrap(Scene3d.Wrap.Repeat) |> Scene3d.withMaxMipLevels(6) |> Scene3d.withAlphaBlend(true));
    let city = m -> blocks(m) :: alloy(m) :: glow(m) :: signs(m) :: fascia(m) :: facade(m) :: Nil;
    let id = Mat4.identity();
    let mirror = Mat4.scale(Vec3.v3(1.0,-1.0,1.0));
    let fixed = (city(id) ::: city(mirror)) ::: (ground(id) :: Nil);
    let signals = Vector.range(0,4) |> Vector.map(i -> {
        let signal = build("signal${i}",lamps());
        signal(id) :: signal(mirror) :: Nil
    });
    let crowd = routes("walk");
    let bodies = List.range(0,8) |> List.map(i -> batch("p${i}",0,routes("p${i}")));
    let limbs = List.range(1,5) |> List.map(i -> batch("limb${i}",i,crowd));
    let cars = List.range(0,5) |> List.map(i -> batch("car${i}",5,routes("car${i}")));
    let tracks = match Fs.FileRead.readBytes("assets/walk.track") {
        case Err(_) => bug!("Missing crowd simulation")
        case Ok(bytes) =>
            let floats = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer();
            Vector.range(0,floats.limit()) |> Vector.map(i -> floats.get(i))
    };
    { tracks = tracks, count = Vector.length(crowd), staticItems = fixed, batches = bodies ::: limbs ::: cars, signals = signals }

def distance(t: Float64): Float64 =
    let u = Float64.max(0.0,t);
    if (u < 2.0) 2.5*u*u else 10.0*(u-1.0)

def pose(tracks: Vector[Float32], offset: Int32, t: Float64, part: Int32, a: Route): Mat4.Mat4 =
    let car = part == 5;
    let u = t-a#start;
    let i = offset + 4*Num.floorInt(a#phase);
    let at = j -> Float32.toFloat64(Vector.get(i+j,tracks));
    let stride = if (car) 0.0 else at(3);
    let x = if (car) a#x+a#dx*distance(u) else at(0);
    let z = if (car) a#z+a#dz*distance(u) else at(1);
    let yaw = if (car) a#yaw else at(2);
    let pivot = if (part == 0 or car) 0.0 else if (part <= 2) 0.83 else 1.385;
    let y = (pivot + 0.042*stride*stride)*a#scale;
    let angle = if (part == 1) stride*0.49 else if (part == 2) -stride*0.49
        else if (part == 3) -stride*0.36 else if (part == 4) stride*0.36 else 0.0;
    Mat4.trs(Vec3.v3(x,y,z),Vec3.v3(angle,yaw,0.0),Vec3.v3(a#scale,a#scale,a#scale))

def light(x: Float64,z: Float64,r: Float64,g: Float64,b: Float64): Scene3d.PointLight =
    { color = Color.rgb(r,g,b), intensity = 2.54 | Scene3d.pointLight(Vec3.v3(x,4.5,z),15.0) }

def lighting(t: Float64): List[Scene3d.PointLight] =
    let axis = t >= 46.0;
    let d = -16.0 + distance(t - (if (axis) 46.0 else 32.0));
    let x = if (axis) -1.7 else d;
    let z = if (axis) d else 1.7;
    let beam = (a,b) -> {color = Color.rgb(0.62,0.83,1.0), intensity = 3.64 | Scene3d.pointLight(Vec3.v3(a,0.82,b),8.0)};
    light(-16.0,15.0,0.64,0.79,1.0) :: light(16.0,15.0,1.0,0.77,0.58) ::
    light(-16.0,-15.0,1.0,0.76,0.49) :: light(16.0,-15.0,0.56,0.74,1.0) ::
    light(-4.0,5.0,0.44,0.64,1.0) :: light(4.0,-5.0,1.0,0.77,0.63) ::
    beam(x,z) :: beam(-x,-z) :: Nil

def phase(t: Float64): Int32 =
    if (t < 31.0) 0 else if (t >= 32.0 and t < 45.0) 1 else if (t >= 46.0 and t < 59.0) 2 else 3

def frame(city: City,t: Float64): List[Render.PlacedItem] =
    let cam = { eye = Vec3.v3(-4.0,16.8,-35.0), pitch = 0.317, yaw = 0.105, roll = 0.0,
                near = 0.16, far = 320.0, fovY = 1.09, lensShift = Vec2.zero() };
    let scene = Scene3d.scene(cam,Vec2.v2(1920.0,1080.0));
    let offset = 4*city#count*Int32.max(0,Int32.min(1799,Num.floorInt(30.0*t+0.5)));
    let groups = city#batches |> List.map(b -> {
        let a = b#routes;
        let p = b#part;
        b#base |> MultiMesh3d.withTransforms(j -> pose(city#tracks,offset,t,p,Vector.get(j,a)))
    });
    let items = Vector.get(phase(t),city#signals) ::: city#staticItems;
    let sun = { intensity = 0.47, color = Color.rgb(0.74,0.78,0.91),
        shadow = Some({ distance = 75.0, softness = 0.012, strength = 0.89 | Scene3d.directionalShadow() })
        | Scene3d.directionalLight(Vec3.v3(0.48,-1.0,-0.48)) };
    let env = { ambient = Color.rgb(0.65,0.67,0.72), hemisphere = 0.14,
        fog = Some({color=Color.rgb(0.116,0.157,0.224),near=32.0,far=185.0}) | scene#environment };
    Render.scene3d(Vec2.zero(),{ instances = items, directionalLight = Some(sun), environment = env,
        pointShadows = Some({maxShadowedLights = 2 | Scene3d.pointShadowMap()}), multiMeshes = groups, time = t, pointLights = lighting(t) | scene }) :: Nil

def app(city: City, mode: String, end: Int32): App.App[Int32, IO] =
    let stack = look();
    App.make(-1)
        |> App.addSystem((_, i) -> {
            if (mode == "run") println("frame ${i+1} ${System.nanoTime()}") else ();
            i+1
        })
        |> App.quitWhen((_, i) -> checked_ecast(i >= end-1))
        |> App.withView((_, i) -> checked_ecast(frame(city,clock(mode,i))))
        |> App.withPostStack(_ -> checked_ecast(stack))

def clock(mode: String,i: Int32): Float64 =
    let sec = Int32.toFloat64(i)/30.0;
    if (mode == "run") sec else if (mode == "film") 12.0+sec
    else if (mode == "cars") 34.0+sec else if (mode == "traffic") 36.0 else 14.0

// The interactive preview follows wall time. The comparison advances one tick per update.
def preview(city: City): App.App[Float64, IO] =
    let stack = look();
    App.make(0.0)
        |> App.addSystem((tick,t) -> checked_ecast(t + tick#dt))
        |> App.quitWhen((_,t) -> checked_ecast(t >= 60.0))
        |> App.withView((_,t) -> checked_ecast(frame(city,t)))
        |> App.withPostStack(_ -> checked_ecast(stack))

def street(): Unit \ IO =
    run {
        let mode = Flow.Cli.envOr("STREET","shot");
        let end = if (mode == "run") 1800 else if (mode == "film" or mode == "cars") 120 else 3;
        if (mode == "noon" or mode == "noon-wide" or mode == "noon-film" or mode == "noon-run") noon(mode) |> App.launchForBench else
        if (mode == "alley" or mode == "walk") alley(mode == "walk") |> App.launchForBench else
        if (mode == "play") preview(load()) |> App.launchForBench
        else app(load(),mode,end) |> App.launchForBench
    } with LwjglLayer.withProject(".")
      with Fs.FileRead.runWithIO
      with Fs.FileWrite.runWithIO
      with Fs.Glob.runWithIO
      with Fs.ModificationTime.runWithFileTime
      with Fs.FileTime.runWithIO

def main(): Unit \ IO =
    if (LwjglLayer.ensureMainThread()) () else street()
