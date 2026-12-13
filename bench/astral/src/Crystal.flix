mod Crystal {
    use fge::{Color, Mat4, Mesh3d, MultiMesh3d, Num, Scene3d, ShaderDoc, Vec3}

    use fge::MultiMesh3d.Signal.{F, Sin, Cos, Abs, Fract, Min, Max, Mix}

    pub def count(): Int32 = 30000

    def tau(): Float64 = 6.283185307179586

    def fract(x: Float64): Float64 = x - Float64.floor(x)

    def random(i: Int32, salt: Float64): Float64 =
        fract(Num.sin(Int32.toFloat64(i) * 78.233 + salt) * 43758.5453)

    def mesh(pos: Vector[Float64], rgb: Vector[Float64], ids: Vector[Int32]): Mesh3d.Mesh3d =
        let normals = Vector.range(0, Vector.length(pos)) |> Vector.map(i -> if (Int32.modulo(i, 3) == 1) 1.0 else 0.0);
        match Mesh3d.fromArrays({ positions = pos, normals = normals, colors = rgb, indices = ids, skin = None }) {
            case Ok(m) => m
            case Err(why) => bug!(why)
        }

    // WhyNot: 隣り合う面で頂点を共有すると、結晶の稜線まで滑らかになってしまう。
    def shard(): Mesh3d.Mesh3d =
        let vertex = (i: Int32) -> {
            let face = i / 3;
            let corner = Int32.modulo(i, 3);
            let side = Int32.modulo(face, 5);
            let a = Int32.toFloat64(side + corner) * tau() / 5.0;
            let value = Vector.get(side, Vector#{1.0, 0.47, 0.94, 0.28, 0.74});
            let tip = corner == 2;
            let front = face < 5;
            let x = if (tip) (if (front) 0.65 else -1.6) else 0.12;
            let r = if (tip) 0.0 else 0.31;
            let brightness = if (tip) (if (front) 1.0 else 0.075) else (if (front) value else 0.86 * value);
            (x, r * Num.cos(a), r * Num.sin(a), brightness)
        };
        let vs = Vector.range(0, 30) |> Vector.map(vertex);
        let coords = Vector.range(0, 90);
        let pos = coords |> Vector.map(j -> {
            let (x,y,z,_) = Vector.get(j / 3, vs);
            match Int32.modulo(j,3) { case 0 => x case 1 => y case _ => z }
        });
        let color = coords |> Vector.map(j -> { let (_,_,_,v) = Vector.get(j / 3, vs); v });
        mesh(pos, color, Vector.range(0,30))

    def material(): Scene3d.Material3d =
        let vc = chan -> ShaderDoc.Field.VertexColor({ chan = chan });
        let rgb = ShaderDoc.Shade.Rgb({ r = vc(ShaderDoc.TexChan.R), g = vc(ShaderDoc.TexChan.G), b = vc(ShaderDoc.TexChan.B) });
        Scene3d.material({ name = "astral-facets", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = rgb, alpha = ShaderDoc.Field.Const(1.0) }) })
            |> Scene3d.withDoubleSided(true)

    // WhyNot: 各フレームで同じ乱数を計算しない。位相、帯、広がり、高さ、サイズ、速度は固定。
    type alias Seed = { phase = Float64, arm = Float64, spread = Float64, height = Float64,
                        size = Float64, speed = Float64, core = Float64 }
    type alias Frame = { time = Float64, wave = Float64, warpTime = Float64, boost = Float64 }
    pub type alias Field = { galaxy = MultiMesh3d.Animation[Frame], braid = MultiMesh3d.Animation[Frame], warp = MultiMesh3d.Animation[Frame],
                             stars = MultiMesh3d.MultiMesh3d, sky = Scene3d.Instance3d }

    def seed(i: Int32): Seed =
        let arm = Int32.toFloat64(Int32.modulo(i, 6)) * tau() / 6.0;
        let width = if (i >= 26900) 3.8 else 0.18 + 0.91 * random(i, 6.4);
        let size = random(i, 4.23);
        let scale = 0.12 + 0.34 * size * size * size + (if (random(i, 3.2) > 0.981) 0.38 else 0.0);
        { phase = random(i,0.61), arm = arm, spread = width * (random(i,12.8) - 0.5),
          height = width * (random(i,7.1) - 0.5), size = scale, speed = random(i,9.1),
          core = if (i < 2100) 1.0 else 0.0 }

    def tint(i: Int32): Color =
        let p = random(i, 11.1);
        if (p < 0.09) Color.rgb(0.91, 0.99, 1.0)
        else if (i < 2100) (if (p < 0.62) Color.rgb(1.0,0.87,0.51) else Color.rgb(1.0,0.45,0.08))
        else match Int32.modulo(i, 6) {
            case 0 => Color.rgb(0.12, 0.67 + 0.33*p, 1.0)
            case 1 => Color.rgb(0.27 + 0.36*p, 0.24, 1.0)
            case 2 => Color.rgb(1.0, 0.29 + 0.59*p, 0.08)
            case 3 => Color.rgb(0.06, 0.87, 0.78 + 0.22*p)
            case 4 => Color.rgb(0.16, 0.28 + 0.33*p, 1.0)
            case _ => Color.rgb(1.0, 0.23 + 0.32*p, 0.15 + 0.28*p)
        }

    def star(i: Int32): Mat4.Mat4 =
        let a = random(i, 0.34) * tau();
        let y = random(i, 0.83) * 2.0 - 1.0;
        let r = Num.sqrt(1.0 - y*y);
        let k = random(i, 7.9);
        let s = 0.063 + 0.26*k*k*k*k;
        Mat4.trs(Vec3.v3(144.0*r*Num.cos(a), 144.0*y, 144.0*r*Num.sin(a)),
            Vec3.v3(a, y, a), Vec3.v3(s, 3.1*s, 3.1*s))

    def nebula(): Mesh3d.Mesh3d =
        let cols = 192;
        let rows = 96;
        let stride = cols + 1;
        let samples = Vector.range(0, stride * (rows + 1)) |> Vector.map(i -> {
            let a = tau() * Int32.toFloat64(Int32.modulo(i, stride)) / Int32.toFloat64(cols);
            let b = tau() * (0.5 * Int32.toFloat64(i / stride) / Int32.toFloat64(rows) - 0.25);
            let x = Num.cos(b)*Num.cos(a); let z = Num.cos(b)*Num.sin(a); let y = Num.sin(b);
            let mist = 0.5 + 0.24 * Num.sin(7.0*x - 11.0*z + 4.0*Num.sin(13.0*y + z))
                           + 0.16 * Num.cos(23.0*x + 19.0*y + 3.0*Num.cos(17.0*z))
                           + 0.10 * Num.sin(57.0*y + 35.0*z + 14.0*x);
            let lat = y + 0.32*z - 0.25*x + 0.08*Num.sin(7.0*x);
            let v = mist*mist / (1.0 + lat*lat*13.0);
            (166.0*x, 166.0*y, 166.0*z, 0.007 + (0.058-0.04*x)*v, 0.011 + (0.047+0.04*x)*v, 0.045 + 0.19*v)
        });
        let coords = Vector.range(0, Vector.length(samples)*3);
        let channel = (i, x, y, z) -> match Int32.modulo(i,3) { case 0 => x case 1 => y case _ => z };
        let pos = coords |> Vector.map(i -> { let (x,y,z,_,_,_) = Vector.get(i/3,samples); channel(i,x,y,z) });
        let rgb = coords |> Vector.map(i -> { let (_,_,_,r,g,b) = Vector.get(i/3,samples); channel(i,r,g,b) });
        let ids = Vector.range(0, cols*rows*6) |> Vector.map(i -> {
            let cell = i / 6;
            let base = cell + cell / cols;
            base + match Int32.modulo(i,6) {
                case 0 => 0 case 1 => 1 case 2 => stride case 3 => 1 case 4 => stride+1 case _ => stride
            }
        });
        mesh(pos, rgb, ids)

    pub def create(): Field = region rc {
        let m = shard();
        let mat = material();
        let animate = MultiMesh3d.animated(rc, {mesh=m, count=count(), seed=seed, color=tint, material=mat}, motion);
        let stars = MultiMesh3d.build(m, 5200, star)
            |> MultiMesh3d.withColors(i -> Color.rgb(0.5 + 0.5*random(i, 3.0), 0.68, 1.0))
            |> MultiMesh3d.withMaterial(mat);
        let sky = Scene3d.meshInstance(nebula(), Mat4.identity()) |> Scene3d.withMaterial(mat);
        { galaxy = animate(Mode.Galaxy), braid = animate(Mode.Braid), warp = animate(Mode.Warp), stars = stars, sky = sky }
    }

    pub enum Mode with Eq { case Galaxy case Braid case Warp }

    /// 初期値と時刻から各結晶の位置・回転・拡縮を求める。3 モードで同じ初期値を使う。
    def motion(item: MultiMesh3d.Input[Seed, r], frame: MultiMesh3d.Input[Frame, r]): (Mode -> MultiMesh3d.Motion) \ r =
        let phase = item(s -> s#phase);
        let arm = item(s -> s#arm);
        let spread = item(s -> s#spread);
        let height = item(s -> s#height);
        let size = item(s -> s#size);
        let speed = item(s -> s#speed);
        let core = item(s -> s#core);
        let t = frame(w -> w#time);
        let wave = frame(w -> w#wave);
        let warpTime = frame(w -> w#warpTime);
        let boost = frame(w -> w#boost);
        let roll = phase * F(tau()) + t * (F(1.1) + speed);
        let pulse = Max(F(0.0), F(1.0) - Abs(wave - phase * F(0.54)) * F(1.8));
        let burst = pulse * pulse * (F(3.0) - F(2.0)*pulse);
        let kick = F(1.0) + burst * (F(0.55) + speed * F(1.4));
        let width = size * (F(1.0) + burst);
        mode -> match mode {
            case Mode.Galaxy =>
                let u = Fract(phase - t * (F(0.038) + F(0.018)*speed));
                let base = Mix(F(5.0) + F(34.0)*u, F(4.7) + spread*F(1.4), core);
                let a = Mix(arm - base*F(0.161) + F(0.23)*t + spread*F(0.55),
                            (phase + arm)*F(tau()) + t*(F(0.9) + speed), core);
                let r = base*kick;
                let y = Mix(height*(F(2.2) + F(0.11)*r) + (F(0.4)+u)*Sin(a*F(2.0) + t*F(0.54)), F(0.52)*height, core);
                let edge = Mix(Min(F(1.0), F(24.0)*Min(u, F(1.0)-u)), F(0.74), core);
                let q = width * Max(F(0.002),edge);
                { position=(r*Cos(a), y + F(12.0)*burst*height, r*Sin(a)),
                  rotation=(roll, F(-1.5707963) - a, spread*F(0.26)), scale=(q*(F(1.0)+u), q, q) }
            case Mode.Braid =>
                let a = phase*F(tau()) + t*(F(0.33) + speed*F(0.23));
                let b = F(3.0)*a + arm + F(0.72)*t;
                let r = (F(16.5) + F(7.2)*Cos(b) + spread*F(4.0)) * kick;
                let y = F(8.3)*Sin(b) + height*F(4.0) + F(9.0)*height*burst;
                { position=(r*Cos(F(2.0)*a), y, r*Sin(F(2.0)*a)),
                  rotation=(roll, F(-1.5707963) - F(2.0)*a - F(0.56)*Sin(b), F(0.57)*Cos(b)),
                  scale=(width*F(1.52), width, width) }
            case Mode.Warp =>
                let u = Fract(phase - warpTime*(F(0.12) + F(0.09)*speed));
                let length = F(3.2) + F(4.0)*boost;
                let a = arm + F(0.26)*t + F(5.3)*u + spread*F(1.3);
                let r = (F(11.5) + F(2.5)*height + F(3.9)*Sin(F(8.0)*u + arm + F(0.8)*t))*kick;
                let q = width * Max(F(0.002), Min(F(1.0), F(20.0)*(F(1.0)-u)));
                { position=(r*Cos(a), r*Sin(a), u*F(122.0) - F(53.0)),
                  rotation=(roll, F(1.5707963) + F(0.17)*Sin(a), F(-0.17)*Cos(a)), scale=(q*length, q, q) }
        }

    pub def fly(field: Field, mode: Mode, frame: Frame): MultiMesh3d.MultiMesh3d =
        let sample = match mode {
            case Mode.Galaxy => field#galaxy
            case Mode.Braid => field#braid
            case Mode.Warp => field#warp
        };
        sample(frame)
}
