import java.lang.Thread
use fge::{App, Camera3d, Color, Flow, GpuOffscreen, LwjglLayer, Mat4, Mesh3d, MultiMesh3d, Num, Platform, ProjectLoader, Render, Scene3d, ShaderDoc, Vec2, Vec3, WarnSink}
import java.lang.System
import java.util.concurrent.locks.LockSupport
import java.nio.ByteBuffer
import java.nio.ByteOrder

// WhyNot: WASM では灯籠ごとにレコードの各フィールドを名前で検索する費用が残る。
type alias Seed = (Float64, Float64, Float64, Float64, Float64, Float64, Color)

def data(name: String): ByteBuffer \ Fs.FileRead + IO =
    match Fs.FileRead.readBytes("assets/" + name + ".bin") {
        case Err(_) => bug!("Asset missing: ${name}")
        case Ok(bytes) => ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
    }

def meshOf(name: String): Mesh3d.Mesh3d \ Fs.FileRead + IO =
    let b = data(name);
    let n = b.getInt(0);
    let k = b.getInt(4);
    let coords = Vector.range(0,n*3);
    let pos = coords |> Vector.map(i -> Float32.toFloat64(b.getFloat(8 + i*4)));
    let rgb = coords |> Vector.map(i -> Float32.toFloat64(b.getFloat(8 + 12*n + i*4)));
    let normal = coords |> Vector.map(i -> if (Int32.modulo(i,3) == 1) 1.0 else 0.0);
    let ids = Vector.range(0,k) |> Vector.map(i -> b.getInt(8 + n*24 + i*4));
    match Mesh3d.fromArrays({ positions = pos, colors = rgb, normals = normal, indices = ids, skin = None }) {
        case Ok(mesh) => mesh
        case Err(why) => bug!("${name} ${why}")
    }

def readSeeds(name: String): Vector[Seed] \ Fs.FileRead + IO =
    let b = data(name);
    Vector.range(0, b.capacity() / 36) |> Vector.map(i -> {
        let get = (k: Int32) -> Float32.toFloat64(b.getFloat(36*i + k*4));
        (get(0), get(1), get(2), get(3), get(4), get(5), Color.rgb(get(6), get(7), get(8)))
    })

def step(t: Float64, a: Float64, b: Float64): Float64 =
    let u = Float64.min(1.0,Float64.max(0.0,(t-a)/(b-a)));
    u*u*(3.0 - 2.0*u)

def camera(): Camera3d.Camera3d =
    { eye = Vec3.v3(0.0, 2.1, -49.0), pitch = -0.105, yaw = 0.0, roll = 0.0,
      near = 0.06, far = 1150.0, fovY = 0.862, lensShift = Vec2.zero() }

def world(seed: Seed, t: Float64): Mat4.Mat4 =
    let (x, y, z, size, phase, speed, _) = seed;
    let age = t * speed;
    let height = y + age + 0.12 * Num.sin(t * 1.23 + phase);
    let at = Vec3.v3(x + 0.24 * age + 0.39 * Num.sin(phase + 0.54 * t), height, z + 0.19 * age);
    let scale = size * (if (speed == 0.0) 1.0 else Float64.max(0.0001, step(height, 0.0, 1.5)));
    let spin = phase + 0.12 * t;
    let tilt = 0.073 * Num.sin(t * 1.2 + phase);
    Mat4.trs(at, Vec3.v3(0.0, spin, tilt), Vec3.v3(scale, scale, scale))

def paper(): Scene3d.Material3d =
    let vc = (chan: ShaderDoc.TexChan) -> ShaderDoc.Field.VertexColor({ chan = chan });
    let rgb = ShaderDoc.Shade.Rgb({r=vc(ShaderDoc.TexChan.R),g=vc(ShaderDoc.TexChan.G),b=vc(ShaderDoc.TexChan.B)});
    Scene3d.material({ name = "tomori", cycleRate = 0.0, bindings = Nil,
        out = ShaderDoc.Out.Fill({ shade = rgb, alpha = ShaderDoc.Field.Const(1.0) }) }) |> Scene3d.withDoubleSided(true)

def group(mesh: Mesh3d.Mesh3d, seeds: Vector[Seed], matrix: Seed -> Mat4.Mat4): MultiMesh3d.MultiMesh3d =
    MultiMesh3d.build(mesh,Vector.length(seeds),i -> matrix(Vector.get(i,seeds)))
        |> MultiMesh3d.withColors(i -> { let (_, _, _, _, _, _, tint) = Vector.get(i, seeds); tint })
        |> MultiMesh3d.withMaterial(paper())

def main(): Unit \ IO =
    if (Flow.Cli.envOr("TOMORI_PACING", "") != "guarded") println("Use python3 run.py")
    else if (Flow.Cli.envOr("TOMORI_RATE", "") == "offscreen") run { offscreen() } with Fs.FileRead.runWithIO
    else if (LwjglLayer.ensureMainThread()) () else render()

// WhyNot: 固定で 1.3 ms 早く起きる設定は、長い park の遅れがそれを超えると 60 fps に届かない。
// 起床ごとに残りを測り直す。遅いフレームの直後も、追いつくための連続描画はしない。
def pace(start: Int64): Unit \ IO =
    let left = 16666667i64 - (System.nanoTime() - start);
    if (left <= 0i64) () else {
        if (left > 100000i64) LockSupport.parkNanos(left * 3i64 / 4i64)
        else Thread.onSpinWait();
        pace(start)
    }

def loop(draw: Int32 -> Unit \ ef, paced: Bool, i: Int32, end: Int32): Unit \ ef + IO + Platform.Window =
    if (i == end) println("finished") else {
        let start = System.nanoTime();
        Platform.Window.pollEvents();
        if (Platform.Window.shouldClose()) () else {
            draw(if (i < 0) 0 else i);
            let dt = System.nanoTime() - start;
            println("frame ${i} ${dt} ${start}");
            // Metal HUD can compile its own pipelines on the first warm-up frame.
            let limit = if (i == -90) 500000000i64 else 250000000i64;
            if (dt > limit) println("timeout") else {
                if (paced) pace(start) else ();
                loop(draw, paced, i + 1, end)
            }
        }
    }

def lanterns(seeds: Vector[Seed]): MultiMesh3d.MultiMesh3d \ IO + Fs.FileRead =
    println("instances ${Vector.length(seeds)}");
    group(meshOf("lantern"), seeds, s -> world(s, 0.0))

def submit(fixed: MultiMesh3d.MultiMesh3d, seeds: Vector[Seed], i: Int32): Unit \ Platform.Rendering =
    let t = Int32.toFloat64(i) / 60.0;
    let mm = fixed |> MultiMesh3d.withTransforms(j -> world(Vector.get(j, seeds), t));
    let scene = { multiMeshes = mm :: Nil, time = t | Scene3d.scene(camera(), { x = 1920.0, y = 1080.0 }) };
    App.Internal.Paint.submitGpuItems(WarnSink.quiet(), Render.scene3d(Vec2.zero(), scene) :: Nil, Nil, Nil)

def render(): Unit \ IO =
    run {
        let seeds = readSeeds("lights");
        let fixed = lanterns(seeds);
        let draw = i -> {
            submit(fixed, seeds, i);
            Platform.Window.presentFrame()
        };
        let paced = Flow.Cli.envOr("TOMORI_RATE", "60") == "60";
        println("paced ${paced}");
        if (Flow.Cli.envOr("TOMORI_RATE", "") == "hud") loop(draw, false, -90, 300)
        else loop(draw, paced, 0, 60)
    } with LwjglLayer.withProject(".") with Fs.FileRead.runWithIO

def offscreen(): Unit \ IO + Fs.FileRead =
    let config = match ProjectLoader.loadProject(".") {
        case Ok(c) => c#config
        case Err(e) => bug!(e)
    };
    let session = match GpuOffscreen.openWebGpuOnly({ config = config, scale = 1 }) {
        case Ok(g) => g
        case Err(e) => bug!(e)
    };
    let (width, height) = GpuOffscreen.sizeOf(session);
    println("Framebuffer size: ${width}x${height}");
    let seeds = readSeeds("lights");
    let fixed = lanterns(seeds);
    let count = Flow.Cli.envOr("COUNT", "60") |> Int32.fromString
        |> Option.getWithDefault(60) |> Int32.max(1) |> Int32.min(300);
    let draw = i -> GpuOffscreen.handle(session, () -> submit(fixed, seeds, i));
    let verify = image -> {
        let (errors, msg) = GpuOffscreen.errorsOf(session);
        let lit = Vector.range(0, width) |> Vector.count(j -> {
            let rgb = image.getRGB(j, height / 2);
            Int32.bitwiseAnd(rgb, 0xff0000) > 0x400000
        });
        if (errors > 0) bug!(msg) else if (lit == 0) bug!("empty target") else println("lit ${lit}")
    };
    // WhyNot: submit 直後に時計を止めると GPU に残った仕事が抜ける。毎回読むと CPU と GPU が並行して進めない。
    batch(draw, -30, 0);
    verify(GpuOffscreen.readImage(session));
    let every = Flow.Cli.envOr("TOMORI_READ_EVERY_FRAME", "0") == "1";
    let reads = Ref.fresh(Static, 0);
    let capture = i -> {
        draw(i);
        if (i + 1 < count) {
            discard GpuOffscreen.readImage(session);
            Ref.put(Ref.get(reads) + 1, reads)
        } else ()
    };
    let start = System.nanoTime();
    batch(if (every) capture else draw, 0, count);
    let submitted = System.nanoTime();
    let image = GpuOffscreen.readImage(session);
    let end = System.nanoTime();
    verify(image);
    GpuOffscreen.close(session);
    println("readbacks ${Ref.get(reads) + 1}");
    println("result frames ${count} ns ${end-start} readback_ns ${end-submitted}");
    println("finished")

def batch(draw: Int32 -> Unit \ IO, i: Int32, end: Int32): Unit \ IO =
    if (i >= end) () else {
        let start = System.nanoTime();
        draw(Int32.max(i, 0));
        let dt = System.nanoTime() - start;
        if (dt > 250000000i64) bug!("timeout") else {
            if (Int32.modulo(i, 10) == 0) println("frame ${i} ${dt} ${start}") else ();
            batch(draw, i + 1, end)
        }
    }
