// PostStack.Internal.Fog — 高さの霧（HeightFog）の面。奥行きの絵（目からの距離）と、画素を通る目からの向きから、
// 霧の濃さを高さで指数に減らしながら目から面まで積み、場面の色を霧の色へ寄せる（Unreal の Exponential Height Fog と同じ式）。
// ゲームからは呼ばない（PostStack の中身。入口は PostStack.withHeightFog）。
//
// 目からの向きは画面の 3 つの角の向きを CPU で出して Param で渡し、画素の間は 1 次でつなぐ（透視の向きは像の面の上で 1 次なので正しい）。
// 毎コマ変わる数（カメラ・時刻・色・濃さ・灯りの位置）は全部 Param で、カメラが動いても program は作り直さない。
pub mod PostStack.Internal.Fog {

    use PostStack.{HeightFog, FogNoise}
    use PostStack.Internal.Waves
    use PostStack.Internal.Waves.Wave
    use ShaderDoc.{Axis, BinOp, Field, Out, Shade, TexChan, UnOp}

    /// 霧ににじませる灯りの数の上限。
    pub def maxGlowLights(): Int32 = 12

    /// むらの波（長さは noise.size に掛ける倍率）。
    def noiseWaves(): List[Wave] =
        let pi = Num.pi();
        { angle = 0.13 * pi, length = 1.0, weight = 0.4, phase0 = 0.0 } :: { angle = 0.58 * pi, length = 0.71, weight = 0.3, phase0 = 1.9 }
            :: { angle = 0.86 * pi, length = 0.47, weight = 0.2, phase0 = 3.3 } :: { angle = 0.34 * pi, length = 0.31, weight = 0.1, phase0 = 4.7 } :: Nil

    def noisePhaseNames(): List[String] = List.range(0, 4) |> List.map(i -> "ps_fnph${i}")

    // 同じ Stack・画面サイズの間も、奥行きの出所と灯りの数は変わりうる。
    pub type alias Cached = { key = (String, String, Int32), spec = ShaderDoc.Spec, scatter = Option[ShaderDoc.Spec] }

    /// 霧の面 1 枚（Param つき）。source = 場面の Pass・depth = 目からの距離を range で割った奥行きの絵（camera の far か、SSAO の奥行きの Pass の遠い隅までの距離）・
    /// toLin = 画面の値を線形へ戻してから混ぜるか。
    pub def surface(fog: HeightFog, grid: Option[PostStack.LightGrid], shafts: Bool, size: Vec2.Vec2, time: Float64, scene: (Vec2.Vec2, Scene3d.Scene3dCmd),
                    source: String, depth: String, range: Float64, toLin: Bool, previous: Option[Cached]): (Render.PlacedItem, Option[Render.PlacedItem], Cached) =
        let (_, cmd) = scene;
        let lights = glowLightsOf(fog, cmd);
        let count = List.length(lights);
        let key = (source, depth, count);
        let cached = match previous {
            case Some(c) if c#key == key => c
            case _ =>
                let split = Option.nonEmpty(grid) and size#x >= 1280.0 and size#y >= 720.0;
                let scatter = if (split) Some(specOf(fog, grid, shafts, true, false, source, depth, toLin, count)) else None;
                { key = key, scatter = scatter,
                  spec = specOf(fog, grid, shafts, false, split, source, depth, toLin, count) }
        };
        let params = paramsOf(fog, shafts, size, time, scene, range, lights);
        let item = spec -> Render.withShaderParams(params, Render.shaderFill(spec, { position = Vec2.zero(), size = size }, 0.0, 0));
        (item(cached#spec), Option.map(item, cached#scatter), cached)

    // ── 面に渡す数 ──

    def srgbToLinear(c: Float64): Float64 =
        if (c <= 0.04045) c / 12.92 else Float64.pow(base = (c + 0.055) / 1.055, 2.4)

    /// 高さ y での霧の濃さ（長さ 1 あたり）。
    def densityAt(fog: HeightFog, y: Float64): Float64 =
        fog#density * Float64.exp(Float64.min(80.0, 0.0 - fog#heightFalloff * (y - fog#baseHeight)))

    /// 画面の (u, v) を通る目からの向き（forward との内積が 1 になる長さ）を、u と v の 1 次の式の 3 つの係数で（uv = 0 の向き・u 方向・v 方向）。
    def rayBasis(size: Vec2.Vec2, scene: (Vec2.Vec2, Scene3d.Scene3dCmd)): (Vec3.Vec3, Vec3.Vec3, Vec3.Vec3) =
        let (at, cmd) = scene;
        let cam = cmd#camera;
        let sw = Float64.max(1.0, cmd#size#x);
        let sh = Float64.max(1.0, cmd#size#y);
        let tanHalf = Num.sin(cam#fovY / 2.0) / Num.cos(cam#fovY / 2.0);
        let right = Vec3.mul(Camera3d.right(cam), tanHalf * sw / sh);
        let up = Vec3.mul(Camera3d.up(cam), tanHalf);
        let ndcX = (x: Float64) -> (x - at#x) / sw * 2.0 - 1.0;
        let ndcY = (y: Float64) -> 1.0 - (y - at#y) / sh * 2.0;
        let origin = Vec3.add(Camera3d.forward(cam), Vec3.add(Vec3.mul(right, ndcX(0.0)), Vec3.mul(up, ndcY(0.0))));
        (origin, Vec3.mul(right, 2.0 * size#x / sw), Vec3.mul(up, 0.0 - 2.0 * size#y / sh))

    type alias GlowLight = { dx = Float64, dy = Float64, dz = Float64, dist2 = Float64, range = Float64, r = Float64, g = Float64, b = Float64 }

    /// 霧ににじませる灯り（目の前にある物を先に、目に近い順に maxGlowLights まで）。lightGlow ≤ 0 なら空。
    // WhyNot: 目の後ろの灯りを列から外さない — 列の長さが変わると Spec の形が変わり、歩くたびに描き手が program を作り直す。後ろの灯りは色 0 で枠だけ使う。
    def glowLightsOf(fog: HeightFog, cmd: Scene3d.Scene3dCmd): List[Scene3d.PointLight] =
        if (fog#lightGlow <= 0.0) Nil
        else {
            let fwd = Camera3d.forward(cmd#camera);
            cmd#pointLights
                |> List.map(l -> {
                    let toward = Vec3.sub(l#position, cmd#camera#eye);
                    ((if (Vec3.dot(toward, fwd) > 0.0) 0 else 1, Vec3.length(toward)), l)
                })
                |> Sort.sortStableBy(fst) |> List.map(snd) |> List.take(maxGlowLights())
        }

    // Light position relative to the eye. Approximate density at the lamp.
    def glowOf(fog: HeightFog, _size: Vec2.Vec2, scene: (Vec2.Vec2, Scene3d.Scene3dCmd), l: Scene3d.PointLight): GlowLight =
        let (_, cmd) = scene;
        let delta = Vec3.sub(l#position, cmd#camera#eye);
        let range = Float64.max(0.001, l#range);
        let thick = 1.0 - Float64.exp(0.0 - densityAt(fog, l#position#y) * range);
        let midpoint = (cmd#camera#eye#y+l#position#y)*0.5;
        let transmission = Float64.exp(0.0 - densityAt(fog, midpoint)*Vec3.length(delta));
        let amp = fog#lightGlow * l#intensity * thick * transmission;
        { dx = delta#x, dy = delta#y, dz = delta#z, dist2 = Vec3.dot(delta,delta), range = range,
          r = amp * srgbToLinear(l#color#r), g = amp * srgbToLinear(l#color#g), b = amp * srgbToLinear(l#color#b) }

    def paramsOf(fog: HeightFog, shafts: Bool, size: Vec2.Vec2, time: Float64, scene: (Vec2.Vec2, Scene3d.Scene3dCmd), range: Float64, lights: List[Scene3d.PointLight]): Map[String, Float64] =
        let (at, cmd) = scene;
        let eye = cmd#camera#eye;
        let (r0, ru, rv) = rayBasis(size, scene);
        let base = Map#{
            "ps_fogEye" => densityAt(fog, eye#y), "ps_fogFalloff" => fog#heightFalloff, "ps_fogStart" => fog#startDistance, "ps_fogRange" => range,
            "ps_fogMax" => Float64.max(0.0, Float64.min(1.0, fog#maxOpacity)),
            "ps_fogR" => srgbToLinear(fog#color#r), "ps_fogG" => srgbToLinear(fog#color#g), "ps_fogB" => srgbToLinear(fog#color#b),
            "ps_fr0x" => r0#x, "ps_fr0y" => r0#y, "ps_fr0z" => r0#z, "ps_frux" => ru#x, "ps_fruy" => ru#y, "ps_fruz" => ru#z,
            "ps_frvx" => rv#x, "ps_frvy" => rv#y, "ps_frvz" => rv#z, "ps_fey" => eye#y, "ps_fex" => eye#x, "ps_fez" => eye#z,
            "ps_fsx0" => at#x / size#x, "ps_fsy0" => at#y / size#y,
            "ps_fsx1" => (at#x + cmd#size#x) / size#x, "ps_fsy1" => (at#y + cmd#size#y) / size#y };
        let withSky = if (isSkyNeutral(fog)) base else Map.insert("ps_fogSky", Float64.max(0.0, Float64.min(1.0, fog#skyAffect)), base);
        let withSun = if (fog#sunScatter <= 0.0) withSky else Map.union(sunParamsOf(fog, cmd, size, at, shafts), withSky);
        let withNoise = match fog#noise {
            case Some(n) =>
                List.zip(noiseWaves(), noisePhaseNames())
                    |> List.foldLeft((m, e) -> { let (w, name) = e; Map.insert(name, Waves.phaseAt(n#size, n#speed, time, w), m) },
                                     Map.insert("ps_fnAmt", Float64.max(0.0, Float64.min(1.0, n#amount)), withSun))
            case None => withSun
        };
        lights |> List.zipWithIndex |> List.foldLeft((m, e) -> {
            let (i, l) = e;
            let g = glowOf(fog, size, scene, l);
            m |> Map.insert("ps_fg${i}u", g#dx) |> Map.insert("ps_fg${i}v", g#dy) |> Map.insert("ps_fg${i}k", g#dz)
              |> Map.insert("ps_fg${i}d", g#dist2) |> Map.insert("ps_fg${i}s", g#range)
              |> Map.insert("ps_fg${i}r", g#r) |> Map.insert("ps_fg${i}g", g#g) |> Map.insert("ps_fg${i}b", g#b)
        }, withNoise)

    def isSkyNeutral(fog: HeightFog): Bool = fog#skyAffect >= 1.0

    /// 太陽へ向かう向き（長さ 1）と、sunScatter × 太陽の色（線形）。太陽が無ければ色 0。
    // WhyNot: 太陽の intensity を掛けない — Physical の光では照度（数万）になり、0..1 の霧の色と同じ尺で足せない。
    def sunParamsOf(fog: HeightFog, cmd: Scene3d.Scene3dCmd, size: Vec2.Vec2, at: Vec2.Vec2, shafts: Bool): Map[String, Float64] =
        let (toward, rgb) = match Scene3d.Backend.directionalLightOf(cmd) {
            case Some(l) => (Vec3.mul(l#direction, -1.0), (srgbToLinear(l#color#r), srgbToLinear(l#color#g), srgbToLinear(l#color#b)))
            case None    => (Vec3.v3(0.0, 1.0, 0.0), (0.0, 0.0, 0.0))
        };
        let (r, g, b) = rgb;
        let base = Map#{ "ps_fsunx" => toward#x, "ps_fsuny" => toward#y, "ps_fsunz" => toward#z,
              "ps_fsunr" => fog#sunScatter * r, "ps_fsung" => fog#sunScatter * g, "ps_fsunb" => fog#sunScatter * b };
        if (not shafts) base else {
            let (u, v, fade) = match Camera3d.worldToScreen(cmd#camera, cmd#size, Vec3.add(cmd#camera#eye, toward)) {
                case Some(px) =>
                    let edge = Float64.min(Float64.min(px#x, cmd#size#x-px#x), Float64.min(px#y, cmd#size#y-px#y));
                    ((at#x+px#x)/size#x, (at#y+px#y)/size#y, Num.clamp01(12.0*edge/cmd#size#y))
                case None => (0.5, 0.5, 0.0)
            };
            Map.union(Map#{ "ps_su" => u, "ps_sv" => v, "ps_sfade" => fade }, base)
        }

    // ── 面の式 ──

    def k(v: Float64): Field = Field.Const(v)
    def p(name: String): Field = Field.Param({ name = name })
    def ref(name: String): Field = Field.Ref(name)
    def add(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Add, a = a, b = b })
    def sub(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Sub, a = a, b = b })
    def mul(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Mul, a = a, b = b })
    def div(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Div, a = a, b = b })
    def maxF(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Max, a = a, b = b })
    def minF(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Min, a = a, b = b })
    def sat(a: Field): Field = Field.Un({ op = UnOp.Sat, of = a })

    /// e^(|x|/32) を 3 次までの式で（y = |x|/32 として 1 + y + y²/2 + y³/6）。32 乗すると e^|x| に近づく（|x| = 20 で 1% ほどの差）。
    // WhyNot: Field に e^x の節を足さない — 3 つの描き手の生成器に式を足すのは S2（式の木）の仕事。Pow の定数の指数で足りる。
    def expRoot(x: Field): Field =
        let y = mul(Field.Un({ op = UnOp.Abs, of = x }), k(1.0 / 32.0));
        add(k(1.0), mul(y, add(k(1.0), mul(y, add(k(0.5), mul(y, k(1.0 / 6.0)))))))

    /// e^(−x)（x ≥ 0）。
    def expNeg(x: Field): Field = Field.Pow({ of = expRoot(x), p = -32.0 })

    /// e^(−a)（a の符号はどちらでも）。
    def expSigned(a: Field): Field =
        let m = expRoot(a);
        Field.Blend({ a = Field.Pow({ of = m, p = -32.0 }), b = Field.Pow({ of = m, p = 32.0 }), by = Field.Bin({ op = BinOp.Step, a = a, b = k(0.0) }) })

    /// Uv が 3D の場面の矩形の中なら 1（奥行きの絵は矩形の中にしか無い）。
    def insideScene(): Field =
        let u = Field.Uv({ axis = Axis.U });
        let v = Field.Uv({ axis = Axis.V });
        let step = (lo: Field, x: Field) -> Field.Bin({ op = BinOp.Step, a = lo, b = x });
        mul(mul(step(p("ps_fsx0"), u), step(u, p("ps_fsx1"))), mul(step(p("ps_fsy0"), v), step(v, p("ps_fsy1"))))

    def sceneChan(source: String, toLin: Bool, chan: TexChan): Field =
        let t = Field.Tex({ name = source, chan = chan });
        if (toLin) PostStack.Internal.Passes.toLinear(t) else t

    def backTo(toLin: Bool, x: Field): Field = if (toLin) PostStack.Internal.Passes.toSrgb(x) else x

    def axisRay(c: String): Field =
        add(add(p("ps_fr0${c}"), mul(Field.Uv({ axis = Axis.U }), p("ps_fru${c}"))), mul(Field.Uv({ axis = Axis.V }), p("ps_frv${c}")))

    pub def scatterName(): String = "ps_fog_scatter"

    // 半解像度の画素中心で積分した光を、元の奥行きと近い標本から復元する。
    // 深度差が大きい細い前景には背後の光を加えない。
    def gather(depth: String): List[(String, Field)] =
        let axis = (name, a) -> {
            let n = Field.TexSize({name=scatterName(), axis=a});
            let x = sub(mul(Field.Uv({axis=a}), n), k(0.5));
            let base = Field.Un({op=UnOp.Floor, of=x});
            // 画面端でも低解像度の画素中心と深度の参照点を一致させる。
            let center = offset -> div(maxF(k(0.5),minF(sub(n,k(0.5)),add(base,k(offset)))),n);
            (name+"0", center(0.5)) ::
            (name+"1", center(1.5)) ::
            (name+"f", sub(x,base)) :: Nil
        };
        let taps = List.range(0,4) |> List.map(i -> {
            let ix = Int32.remainder(i,2);
            let iy = i / 2;
            let weight = (j, f) -> if (j == 0) sub(k(1.0),f) else f;
            let d = Field.At({u=ref("ps_gu${ix}"), v=ref("ps_gv${iy}"), of=Field.Tex({name=depth,chan=TexChan.R})});
            let delta = div(sub(mul(d,p("ps_fogRange")),ref("ps_ft")),add(k(0.12),mul(k(0.04),ref("ps_ft"))));
            let w = mul(weight(ix,ref("ps_guf")),weight(iy,ref("ps_gvf")));
            ("ps_gw${i}",div(w,add(k(1.0),mul(delta,delta))))
        });
        let sum = List.range(0,4) |> List.foldLeft((acc,i) -> add(acc,ref("ps_gw${i}")),k(0.0));
        axis("ps_gu",Axis.U) ::: axis("ps_gv",Axis.V) ::: taps ::: (("ps_gsum",maxF(k(0.04),sum)) :: Nil)

    def scattered(c: TexChan): Field =
        let sum = List.range(0,4) |> List.foldLeft((acc,i) -> {
            let ix = Int32.remainder(i,2);
            let iy = i / 2;
            let value = Field.At({u=ref("ps_gu${ix}"), v=ref("ps_gv${iy}"), of=Field.Tex({name=scatterName(),chan=c})});
            add(acc,mul(ref("ps_gw${i}"),value))
        },k(0.0));
        div(sum,ref("ps_gsum"))

    def specOf(fog: HeightFog, grid: Option[PostStack.LightGrid], shafts: Bool, scatter: Bool, resolve: Bool, source: String, depth: String, toLin: Bool, glowCount: Int32): ShaderDoc.Spec =
        let noiseBindings = match fog#noise {
            case Some(n) =>
                let px = add(p("ps_fex"), mul(ref("ps_fdx"), ref("ps_ft")));
                let pz = add(p("ps_fez"), mul(ref("ps_fdz"), ref("ps_ft")));
                // 遠くの細かい波は画素より細くなってちらつくので、粒の 24 倍の距離で消す。
                let fade = sat(sub(k(1.0), mul(ref("ps_ft"), k(1.0 / (24.0 * Float64.max(0.001, n#size))))));
                ("ps_fn", add(k(1.0), mul(mul(p("ps_fnAmt"), fade), Waves.field(px, pz, n#size, noiseWaves(), noisePhaseNames())))) :: Nil
            case None => ("ps_fn", k(1.0)) :: Nil
        };
        let a = mul(mul(p("ps_fogFalloff"), ref("ps_fdy")), ref("ps_fs"));
        let clampedA = maxF(k(-400.0), minF(k(400.0), a));
        let small = Field.Bin({ op = BinOp.Step, a = Field.Un({ op = UnOp.Abs, of = ref("ps_fa") }), b = k(0.01) });
        let integral = Field.Blend({ a = div(sub(k(1.0), expSigned(ref("ps_fa"))), ref("ps_fa")), b = sub(k(1.0), mul(ref("ps_fa"), k(0.5))), by = small });
        // 眼からの距離を格子座標へ変換。隣のスライスを拾わないよう半テクセル内側で止める。
        // 同じ点を RGB の各チャンネルと補間の上下で参照する。座標の式を複製しない。
        let coordinates = (key: String, t: Field) -> match grid {
            case None => Nil
            case Some(g) =>
                let coord = (dim: String, lo, hi) ->
                    mul(sub(add(p("ps_fe"+dim),mul(ref(key+"t"),ref("ps_fd"+dim))),k(lo)),k(1.0/(hi-lo)));
                let clampUv = (u,n) -> {
                    let half = 0.5 / Int32.toFloat64(n);
                    minF(k(1.0-half),maxF(k(half),u))
                };
                let nx = ref(key+"nx"); let ny = ref(key+"ny"); let nz = ref(key+"nz");
                let layers = Int32.toFloat64(g#cells#y);
                let y = ref(key+"y");
                let edge = u -> minF(u,sub(k(1.0),u));
                let weight = Field.Smoothstep({lo=0.0,hi=0.015,of=minF(edge(nx),minF(edge(ny),edge(nz)))});
                (key+"t",t) ::
                (key+"nx",coord("x",g#min#x,g#max#x)) ::
                (key+"ny",coord("y",g#min#y,g#max#y)) ::
                (key+"nz",coord("z",g#min#z,g#max#z)) ::
                (key+"y",sub(mul(clampUv(ny,g#cells#y),k(layers)),k(0.5))) ::
                (key+"row",Field.Un({op=UnOp.Floor,of=y})) ::
                (key+"x",clampUv(nx,g#cells#x)) ::
                (key+"z",clampUv(nz,g#cells#z)) ::
                (key+"mask",weight) :: Nil
        };
        let volume = (key: String, channel: TexChan) -> match grid {
            case None => k(if (channel == TexChan.A) 1.0 else 0.0)
            case Some(g) =>
                let layers = Int32.toFloat64(g#cells#y);
                let row = ref(key+"row");
                let read = j -> Field.At({u=ref(key+"x"),v=mul(add(j,ref(key+"z")),k(1.0/layers)),of=Field.Tex({name=g#texture,chan=channel})});
                let sample = Field.Blend({a=read(row),b=read(minF(k(layers-1.0),add(row,k(1.0)))),by=sub(ref(key+"y"),row)});
                Field.Blend({a=k(if(channel == TexChan.A) 1.0 else 0.0), b=sample, by=ref(key+"mask")})
        };
        let airBindings = match grid {
            case None => Nil
            case Some(g) =>
                ("ps_gridStep",mul(minF(k(g#distance),ref("ps_fs")),k(0.25))) ::
                (List.range(0,4) |> List.flatMap(i -> coordinates("ps_air${i}",add(p("ps_fogStart"),mul(ref("ps_gridStep"),k(Int32.toFloat64(i)+0.5))))))
        };
        let air = chan -> match grid {
            case None => k(0.0)
            case Some(g) =>
                let sum = List.range(0,4) |> List.foldLeft((acc,i) -> add(acc,volume("ps_air${i}",chan)),k(0.0));
                mul(sum,mul(ref("ps_gridStep"),k(g#strength)))
        };
        let glowSum = (c: String) -> List.range(0, glowCount) |> List.map(i -> mul(p("ps_fg${i}${c}"), ref("ps_fgw${i}")))
            |> List.reduceLeft(add) |> Option.getWithDefault(k(0.0));
        // Integrate a softened radial falloff over the visible ray segment.
        // For B = perpendicular distance squared + core squared,
        // integral of (B + x*x)^(-3/2) is x / (B * sqrt(B + x*x)).
        let glowBindings = List.range(0, glowCount) |> List.flatMap(i -> {
            let key = "ps_fg${i}";
            let along = add(add(mul(p(key+"u"),ref("ps_fdx")),mul(p(key+"v"),ref("ps_fdy"))),mul(p(key+"k"),ref("ps_fdz")));
            let sq = (x: Field) -> mul(x,x);
            let root = (x: Field) -> Field.Un({op=UnOp.Sqrt,of=x});
            let start = p("ps_fogStart");
            let axis = ref(key+"along");
            let perp = maxF(k(0.0),sub(p(key+"d"),sq(axis)));
            let core = maxF(k(0.000000001),mul(k(0.0016),sq(p(key+"s"))));
            let den = ref(key+"den");
            let halfChord = root(maxF(k(0.0),sub(sq(p(key+"s")),perp)));
            let chord = ref(key+"chord");
            let primitive = (t: Field) -> div(t,root(add(den,sq(t))));
            let lo = maxF(sub(start,axis),sub(k(0.0),chord));
            let hi = minF(sub(ref("ps_ft"),axis),chord);
            let span = maxF(k(0.0),sub(primitive(hi),primitive(lo)));
            let scale = mul(k(3.45),div(core,den));
            (key+"along",along) :: (key+"den",add(perp,core)) :: (key+"chord",halfChord) ::
            (coordinates(key,minF(ref("ps_ft"),maxF(k(0.0),axis))) :::
              (("ps_fgw${i}",mul(mul(scale,span),add(k(0.17),mul(k(0.83),volume(key,TexChan.A))))) :: Nil))
        });
        // WhyNot: 太陽の円盤を霧の面に描かない — 円盤は空の描き手の物で、ここは霧の色だけを変える。
        let sunBindings = if (fog#sunScatter <= 0.0) Nil else {
            let facing = add(add(mul(ref("ps_fdx"), p("ps_fsunx")), mul(ref("ps_fdy"), p("ps_fsuny"))), mul(ref("ps_fdz"), p("ps_fsunz")));
            let phase = Field.Pow({ of = maxF(k(0.0), facing), p = 8.0 });
            let weight = if (not shafts) phase else {
                // 線分の中点を等間隔にサンプル。投影位置の変化は Param だけで渡す。
                let along = (axis, name, t) -> Field.Blend({a=Field.Uv({axis=axis}), b=p(name), by=k(t)});
                let samples = List.range(0, 12) |> List.foldLeft((acc, i) -> {
                    let t = (Int32.toFloat64(i)+0.5)/12.0;
                    let z = Field.At({u=along(Axis.U,"ps_su",t),v=along(Axis.V,"ps_sv",t),of=Field.Tex({name=depth,chan=TexChan.R})});
                    add(acc, sat(mul(sub(z,k(0.99)),k(100.0))))
                }, k(0.0));
                mul(phase, add(k(1.0), mul(p("ps_sfade"), mul(samples, k(0.8)))))
            };
            ("ps_fsw", weight) :: Nil
        };
        let fogColor = (fogName: String, sunName: String) ->
            if (fog#sunScatter <= 0.0) p(fogName) else add(p(fogName), mul(p(sunName), ref("ps_fsw")));
        let mixChan = (c: TexChan, fogName: String, sunName: String, glowName: String) ->
            if (scatter) add(air(c),glowSum(glowName))
            else backTo(toLin, add(add(mul(sceneChan(source, toLin, c), sub(k(1.0), ref("ps_fo"))), mul(fogColor(fogName, sunName), ref("ps_fo"))), mul(insideScene(), if (resolve) scattered(c) else add(air(c),glowSum(glowName)))));
        // WhyNot: 空の画素を場面の sky の有無で決めない — 霧は奥行きの絵だけを読み、何も描かれない画素はそこで 1（白で消してから描く）。
        let skyWeight = if (isSkyNeutral(fog)) k(1.0)
            else Field.Blend({ a = k(1.0), b = p("ps_fogSky"), by = Field.Bin({ op = BinOp.Step, a = k(0.99999), b = Field.Tex({ name = depth, chan = TexChan.R }) }) });
        let opacity = mul(mul(sub(k(1.0), expNeg(ref("ps_ftau"))), p("ps_fogMax")), insideScene());
        let bindings = List.flatten(
            (("ps_ft", mul(Field.Tex({ name = depth, chan = TexChan.R }), p("ps_fogRange")))
                :: ("ps_frx", axisRay("x")) :: ("ps_fry", axisRay("y")) :: ("ps_frz", axisRay("z"))
                :: ("ps_fl", Field.Un({ op = UnOp.Sqrt, of = add(add(mul(ref("ps_frx"), ref("ps_frx")), mul(ref("ps_fry"), ref("ps_fry"))), mul(ref("ps_frz"), ref("ps_frz"))) }))
                :: ("ps_fdx", div(ref("ps_frx"), ref("ps_fl"))) :: ("ps_fdy", div(ref("ps_fry"), ref("ps_fl"))) :: ("ps_fdz", div(ref("ps_frz"), ref("ps_fl")))
                :: ("ps_fs", maxF(k(0.0), sub(ref("ps_ft"), p("ps_fogStart"))))
                :: Nil)
            :: (if (scatter) Nil else noiseBindings)
            // 積み始めの点（目から startDistance 先）の高さの濃さから積む。tau は float32 で inf にならないよう 1e4 で切る（e^−1e4 は 0 と同じ）。
            :: (if (scatter) Nil else ("ps_fa", clampedA)
                :: ("ps_fstart", expSigned(maxF(k(-400.0), minF(k(400.0), mul(mul(p("ps_fogFalloff"), ref("ps_fdy")), p("ps_fogStart"))))))
                :: ("ps_ftau", minF(k(10000.0), mul(mul(mul(mul(p("ps_fogEye"), ref("ps_fstart")), integral), ref("ps_fs")), maxF(k(0.0), ref("ps_fn")))))
                :: ("ps_fo", if (isSkyNeutral(fog)) opacity else mul(opacity, skyWeight)) :: Nil)
            :: (if (scatter) Nil else sunBindings)
            :: (if (resolve) gather(depth) else airBindings)
            :: (if (resolve) Nil else glowBindings)
            :: Nil);
        { name = if (scatter) scatterName() else "ps_fog", cycleRate = 0.0, bindings = bindings,
          out = Out.Fill({ shade = Shade.Rgb({ r = mixChan(TexChan.R, "ps_fogR", "ps_fsunr", "r"), g = mixChan(TexChan.G, "ps_fogG", "ps_fsung", "g"), b = mixChan(TexChan.B, "ps_fogB", "ps_fsunb", "b") }), alpha = k(1.0) }) }
}
