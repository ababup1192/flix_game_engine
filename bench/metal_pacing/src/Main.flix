import java.lang.Thread
use fge::{App, Camera3d, Color, Flow, LwjglLayer, Mat4, Mesh3d, MultiMesh3d, Num, Platform, Render, Scene3d, ShaderDoc, Vec2, Vec3, WarnSink}
import java.lang.System
import java.util.concurrent.locks.LockSupport
import java.nio.ByteBuffer
import java.nio.ByteOrder

type alias Seed = {x = Float64, y = Float64, z = Float64, size = Float64, phase = Float64, speed = Float64, tint = Color}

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
        {x=get(0),y=get(1),z=get(2),size=get(3),phase=get(4),speed=get(5),tint=Color.rgb(get(6),get(7),get(8))}
    })

def step(t: Float64, a: Float64, b: Float64): Float64 =
    let u = Float64.min(1.0,Float64.max(0.0,(t-a)/(b-a)));
    u*u*(3.0 - 2.0*u)

def camera(): Camera3d.Camera3d =
    { eye = Vec3.v3(0.0, 2.1, -49.0), pitch = -0.105, yaw = 0.0, roll = 0.0,
      near = 0.06, far = 1150.0, fovY = 0.862, lensShift = Vec2.zero() }

def position(s: Seed,t: Float64): Vec3.Vec3 =
    let age = t*s#speed;
    Vec3.v3(s#x + 0.24*age + 0.39*Num.sin(s#phase + 0.54*t), s#y + age + 0.12*Num.sin(t*1.23+s#phase), s#z + 0.19*age)

def world(s: Seed,t: Float64): Mat4.Mat4 =
    let v = position(s,t);
    let scale = s#size * (if (s#speed == 0.0) 1.0 else Float64.max(0.0001,step(v#y,0.0,1.5)));
    let spin = s#phase + 0.12*t;
    let tilt = 0.073*Num.sin(t*1.2 + s#phase);
    Mat4.trs(v, Vec3.v3(0.0, spin, tilt), Vec3.v3(scale,scale,scale))

def paper(): Scene3d.Material3d =
    let vc = (chan: ShaderDoc.TexChan) -> ShaderDoc.Field.VertexColor({ chan = chan });
    let rgb = ShaderDoc.Shade.Rgb({r=vc(ShaderDoc.TexChan.R),g=vc(ShaderDoc.TexChan.G),b=vc(ShaderDoc.TexChan.B)});
    Scene3d.material({ name = "tomori", cycleRate = 0.0, bindings = Nil,
        out = ShaderDoc.Out.Fill({ shade = rgb, alpha = ShaderDoc.Field.Const(1.0) }) }) |> Scene3d.withDoubleSided(true)

def group(mesh: Mesh3d.Mesh3d, seeds: Vector[Seed], matrix: Seed -> Mat4.Mat4): MultiMesh3d.MultiMesh3d =
    MultiMesh3d.build(mesh,Vector.length(seeds),i -> matrix(Vector.get(i,seeds)))
        |> MultiMesh3d.withColors(i -> Vector.get(i,seeds)#tint)
        |> MultiMesh3d.withMaterial(paper())

def main(): Unit \ IO =
    if (Flow.Cli.envOr("TOMORI_PACING", "") != "guarded") println("Use python3 run.py")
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

def loop(draw: Int32 -> Unit \ ef, paced: Bool, i: Int32): Unit \ ef + IO + Platform.Window =
    if (i == 60) println("finished") else {
        let start = System.nanoTime();
        Platform.Window.pollEvents();
        if (Platform.Window.shouldClose()) () else {
            draw(i);
            let dt = System.nanoTime() - start;
            println("frame ${i} ${dt} ${start}");
            if (dt > 250000000i64) println("timeout") else {
                if (paced) pace(start) else ();
                loop(draw, paced, i + 1)
            }
        }
    }

def render(): Unit \ IO =
    run {
        let size = { x = 1920.0, y = 1080.0 };
        let mesh = meshOf("lantern");
        let seeds = readSeeds("lights");
        let fixed = group(mesh, seeds, s -> world(s, 0.0));
        println("instances ${Vector.length(seeds)}");
        let draw = (i: Int32) -> {
            let t = Int32.toFloat64(i) / 60.0;
            let mm = fixed |> MultiMesh3d.withTransforms(j -> world(Vector.get(j, seeds), t));
            let scene = { multiMeshes = mm :: Nil, time = t | Scene3d.scene(camera(), size) };
            App.Internal.Paint.submitGpuItems(WarnSink.quiet(), Render.scene3d(Vec2.zero(), scene) :: Nil, Nil, Nil);
            Platform.Window.presentFrame()
        };
        let paced = Flow.Cli.envOr("TOMORI_RATE", "60") == "60";
        println("paced ${paced}");
        loop(draw, paced, 0)
    } with LwjglLayer.withProject(".") with Fs.FileRead.runWithIO
