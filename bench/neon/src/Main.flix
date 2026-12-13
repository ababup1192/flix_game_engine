use fge::{App, Color, Flow, LwjglLayer, Mat4, Mesh3d, Num, PostStack, Render, Scene3d, ShaderDoc, Vec2, Vec3}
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
    Scene3d.material({ name = "kirisame", cycleRate = 0.0, bindings = Nil,
        out = ShaderDoc.Out.Fill({ shade = rgb, alpha = ShaderDoc.Field.Const(1.0) }) })

def look(): PostStack.Stack =
    PostStack.preset(PostStack.Preset.Neutral)
        |> PostStack.withBloom(Some({ threshold = 0.27, smoothness = 0.19, size = 0.052, strength = 1.95 | PostStack.bloom() }))
        |> PostStack.withColorGrade(Some({ contrast = 19.0, saturation = 1.105 | PostStack.colorGrade() }))
        |> PostStack.withExposure(0.65)
        |> PostStack.withFxaa(true)
        |> PostStack.withVignette(Some({ strength = 0.26 | PostStack.vignette() }))

type alias Part = Mat4.Mat4 -> Scene3d.Instance3d
type alias City = { cab = Part, shuttle = Part, lantern = Part, ball = Part, train = Part, rain = Part, mirror = Mat4.Mat4, fixed = List[Scene3d.Instance3d] }

def build(name: String, mat: Scene3d.Material3d): Part \ Fs.FileRead + IO =
        let m = mesh(name);
        let material = mat |> Scene3d.withDoubleSided(true);
        transform -> Scene3d.meshInstance(m, transform) |> Scene3d.withMaterial(material)

def surface(name: String): Scene3d.Material3d =
    Scene3d.texturedMaterial(name, ShaderDoc.FilterMode.Linear)
        |> Scene3d.withMaxMipLevels(6)
        |> Scene3d.withWrap(Scene3d.Wrap.Repeat)
        |> Scene3d.withBumpField(ShaderDoc.Field.Tex({ name = name, chan = ShaderDoc.TexChan.G }), 0.26)

def load(): City \ Fs.FileRead + IO =
        let blocks = build("blocks", surface("stone"));
        let timber = build("timber", surface("timber"));
        let alloy = build("alloy", surface("alloy"));
        let glow = build("glow", paint());
        let signs = build("signs", Scene3d.texturedMaterial("atlas", ShaderDoc.FilterMode.Linear) |> Scene3d.withMaxMipLevels(6));
        let ground = build("ground", Scene3d.texturedMaterial("wet", ShaderDoc.FilterMode.Linear)
            |> Scene3d.withWrap(Scene3d.Wrap.Repeat) |> Scene3d.withMaxMipLevels(6)
            |> Scene3d.withAlphaBlend(true));
        let cab = build("cab", paint());
        let shuttle = build("shuttle", paint());
        let lantern = build("lantern", paint());
        let ball = build("ball", paint());
        let rain = build("rain", paint());
        let train = build("train", paint());
        let city = m -> blocks(m) :: timber(m) :: alloy(m) :: glow(m) :: signs(m) :: Nil;
        let mirror = Mat4.scale(Vec3.v3(1.0,-1.0,1.0));
        let fixed = (city(Mat4.identity()) ::: city(mirror)) ::: (ground(Mat4.identity()) :: Nil);
        { cab = cab, shuttle = shuttle, lantern = lantern, ball = ball, train = train, rain = rain, mirror = mirror, fixed = fixed }

def lamps(): List[Scene3d.PointLight] =
        let light = (x,y,z,r,g,b,p) -> { color = Color.rgb(r,g,b), intensity = p | Scene3d.pointLight(Vec3.v3(x,y,z), 8.0) };
        light(-4.4,2.65,6.5,0.05,0.79,1.0,2.5) :: light(4.3,2.8,8.0,1.0,0.055,0.18,2.8) ::
            light(-4.3,2.8,14.0,1.0,0.27,0.04,2.2) :: light(4.1,2.5,16.0,0.04,0.5,1.0,2.7) ::
            light(0.0,5.1,24.0,0.13,0.65,1.0,2.0) :: Nil

type alias Motion = { tick = Int32, angle = Float64, omega = Float64, y = Float64, speed = Float64 }

def advance(state: Motion): Motion =
    let dt = 1.0 / 60.0;
    let torque = 2.6*Num.sin(Int32.toFloat64(state#tick)*0.061) - 8.2*Num.sin(state#angle) - 0.58*state#omega;
    let omega = state#omega + torque*dt;
    let speed = state#speed - 9.81*dt;
    let y = state#y + speed*dt;
    { tick = state#tick + 1, angle = state#angle + omega*dt, omega = omega,
      y = Float64.max(0.23, y), speed = if (y > 0.23) speed else if (speed < -0.23) -0.76*speed else 0.0 }

def moving(city: City, t: Float64, w: Motion): List[Scene3d.Instance3d] =
    let pair = (part: Part, at: Vec3.Vec3, rot: Vec3.Vec3) -> {
        let m = Mat4.trs(at, rot, Vec3.v3(1.0,1.0,1.0));
        part(m) :: part(Mat4.mul(city#mirror,m)) :: Nil
    };
    let cab = pair(city#cab,Vec3.v3(-4.7+2.95*t,5.45+0.21*Num.sin(3.0*t),2.1+0.45*t),
        Vec3.v3(0.05,-0.39,0.04*Num.cos(3.0*t)));
    let bus = pair(city#shuttle,Vec3.v3(1.44,3.68+0.17*Num.sin(2.0*t),8.5+7.6*t),Vec3.v3(0.04,-1.57,0.0));
    let lamp = pair(city#lantern, Vec3.v3(3.8,3.65,0.38),Vec3.v3(0.0,0.0,w#angle));
    let ball = pair(city#ball,Vec3.v3(-2.4+0.89*t,w#y,-1.28+0.53*t),Vec3.v3(0.0,0.0,-3.86*t));
    cab ::: bus ::: lamp ::: ball

def frame(city: City, shot: Bool, w: Motion): List[Render.PlacedItem] =
        let train = city#train; let rain = city#rain; let mirror = city#mirror; let fixed = city#fixed;
            let t = if (shot) 0.0 else Int32.toFloat64(w#tick)/60.0;
            let cam = { eye = Vec3.v3(0.0,1.76,-3.9 - 2.0*Num.cos(t*0.8)), pitch = -0.143, yaw = 0.0, roll = 0.0,
                        near = 0.07, far = 260.0, fovY = 1.225, lensShift = Vec2.zero() };
            let scene = Scene3d.scene(cam, Vec2.v2(1920.0,1080.0));
            let drops = rain(Mat4.translate(Vec3.v3(-0.35*(t-Float64.floor(t)), -8.0*(t-Float64.floor(t)), 0.0)));
            let move = Mat4.translate(Vec3.v3(12.0*Num.sin(t*0.65),0.0,0.0));
            let items = drops :: train(move) :: train(Mat4.mul(move,mirror)) :: (moving(city,t,w) ::: fixed);
            Render.scene3d(Vec2.zero(), { instances = items, time = t, pointLights = lamps() | scene }) :: Nil


def skipFrames(state: Motion, n: Int32): Motion =
    if (n == 0) state else skipFrames(advance(state), n - 1)

def app(city: City, shot: Bool, first: Int32, end: Int32): App.App[Motion, IO] =
        let stack = look();
        App.make(skipFrames({ tick = 0, angle = -0.24, omega = 0.08, y = 0.72, speed = 3.8 }, first))
            |> App.addSystem((_, w) -> {
                if (shot) { tick = w#tick+1 | w }
                else { println("frame ${w#tick} ${System.nanoTime()}"); advance(w) }
            })
            |> App.quitWhen((_, w) -> checked_ecast(w#tick >= end))
            |> App.withView((_, i) -> checked_ecast(frame(city, shot, i)))
            |> App.withPostStack(_ -> checked_ecast(stack))


def street(): Unit \ IO =
    run {
        let mode = Flow.Cli.envOr("STREET","shot");
        let first = if (mode == "tail") 128 else 0;
        let end = if (mode == "shot") 4 else if (mode == "film") 128 else 240;
        app(load(), mode == "shot", first, end) |> App.launchForBench
    } with LwjglLayer.withProject(".")
      with Fs.FileRead.runWithIO
      with Fs.FileWrite.runWithIO
      with Fs.Glob.runWithIO
      with Fs.ModificationTime.runWithFileTime
      with Fs.FileTime.runWithIO

def main(): Unit \ IO =
    if (LwjglLayer.ensureMainThread()) () else street()
