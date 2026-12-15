/// ローカルな環境光と反射を ShaderDoc の共有式に展開する。材質は初期化時に作り、視点だけ毎フレーム更新する。
pub mod Surface3d {
    type alias F = ShaderDoc.Field
    type alias V = {x = F, y = F, z = F}
    type alias Bindings = List[(String, F)]

    /// 反射は octahedral map（+Z が中央、+Y が下）。拡散は各軸の半球を余弦加重平均した線形色。
    pub type alias Probe = {texture = String, px = Color, nx = Color, py = Color, ny = Color, pz = Color, nz = Color}

    /// Brushed の axis はワールド空間の加工方向。Glass の distortion は画面幅に対する UV 変位。
    pub enum Layer {
        case Ordinary
        case Brushed({axis = Vec3.Vec3, anisotropy = Float64})
        case Cloth({sheen = Float64})
        case Glass({ior = Float64, distortion = Float64})
    }

    /// albedo と roughness は任意の場。light は面から代表光源への方向。bounce と reflection はプローブの寄与。
    pub type alias Settings = {albedo = {r = F, g = F, b = F}, metallic = F, roughness = F, layer = Layer,
        probe = Probe, bounce = Float64, reflection = Float64, wear = Float64, light = Vec3.Vec3}

    def c(x: Float64): F = ShaderDoc.Field.Const(x)
    def get(s: String): F = ShaderDoc.Field.Ref(s)
    def add(a: F, b: F): F = ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Add, a = a, b = b})
    def sub(a: F, b: F): F = ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Sub, a = a, b = b})
    def mul(a: F, b: F): F = ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Mul, a = a, b = b})
    def div(a: F, b: F): F = ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Div, a = a, b = b})
    def lower(a: F, b: Float64): F = ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Max, a = a, b = c(b)})
    def abs(a: F): F = ShaderDoc.Field.Un({op = ShaderDoc.UnOp.Abs, of = a})
    def sat(a: F): F = ShaderDoc.Field.Un({op = ShaderDoc.UnOp.Sat, of = a})
    def root(a: F): F = ShaderDoc.Field.Un({op = ShaderDoc.UnOp.Sqrt, of = a})
    def sq(a: F): F = mul(a, a)
    def pos(a: F): F = ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Step, a = c(0.0), b = a})
    def sign(a: F): F = sub(mul(c(2.0), pos(a)), c(1.0))
    def mix(a: F, b: F, t: F): F = ShaderDoc.Field.Blend({a = a, b = b, by = t})
    def fresnel(f: F, d: F): F = add(f, mul(sub(c(1.0), f), ShaderDoc.Field.Pow({of = sub(c(1.0), sat(d)), p = 5.0})))
    def vec(x: F, y: F, z: F): V = {x = x, y = y, z = z}
    def fixed(a: Vec3.Vec3): V = vec(c(a#x), c(a#y), c(a#z))
    def dot(a: V, b: V): F = add(add(mul(a#x, b#x), mul(a#y, b#y)), mul(a#z, b#z))
    def scale(a: V, s: F): V = vec(mul(a#x, s), mul(a#y, s), mul(a#z, s))
    def minus(a: V, b: V): V = vec(sub(a#x, b#x), sub(a#y, b#y), sub(a#z, b#z))
    def unit(a: V): V = scale(a, div(c(1.0), root(lower(dot(a, a), 0.00000001))))
    def cross(a: V, b: V): V = vec(sub(mul(a#y, b#z), mul(a#z, b#y)), sub(mul(a#z, b#x), mul(a#x, b#z)), sub(mul(a#x, b#y), mul(a#y, b#x)))
    def read(k: String): V = vec(get(k + "X"), get(k + "Y"), get(k + "Z"))
    def bind(k: String, v: V): Bindings = (k + "X", v#x) :: (k + "Y", v#y) :: (k + "Z", v#z) :: Nil

    // WhyNot: 計算木を各 RGB 成分にそのまま展開するとシェーダの長さと鍵の計算時間が膨らむ。
    def geometry(light: Vec3.Vec3): Bindings =
        let eye = (name, axis) -> sub(ShaderDoc.Field.Param({name = name}), ShaderDoc.Field.World({axis = axis}));
        let normal = axis -> ShaderDoc.Field.Normal({axis = axis});
        let v = read("sv");
        let n = read("sn");
        let l = fixed(Vec3.normalized(light));
        let raw = read("sr");
        let r = read("sf");
        let fold = (x, y) -> mix(mul(sign(x), sub(c(1.0), abs(y))), x, pos(r#z));
        let uv = (x, y) -> add(c(0.5), mul(c(0.498), fold(x, y)));
        List.flatten(
            bind("sv", unit(vec(eye("surfEyeX", ShaderDoc.Axis3.X), eye("surfEyeY", ShaderDoc.Axis3.Y), eye("surfEyeZ", ShaderDoc.Axis3.Z)))) ::
            bind("sg", unit(vec(normal(ShaderDoc.Axis3.X), normal(ShaderDoc.Axis3.Y), normal(ShaderDoc.Axis3.Z)))) ::
            bind("sn", scale(read("sg"), sign(dot(read("sg"), v)))) ::
            bind("sh", unit(minus(v, scale(l, c(-1.0))))) ::
            (("snv", sat(dot(n, v))) :: ("snl", sat(dot(n, l))) :: ("snh", sat(dot(n, read("sh")))) :: Nil) ::
            bind("sr", minus(scale(n, mul(c(2.0), get("snv"))), v)) ::
            bind("sf", scale(raw, div(c(1.0), lower(add(abs(raw#x), add(abs(raw#y), abs(raw#z))), 0.00001)))) ::
            (("su", uv(r#x, r#y)) :: ("sw", uv(r#y, r#x)) :: Nil) :: Nil)

    // 異方性 GGX の分布と高さ相関 Smith の可視性。軸が法線と重なった所だけ補助軸を選ぶ。
    def brushed(axis: Vec3.Vec3, amount: Float64, light: Vec3.Vec3): Bindings =
        let n = read("sn");
        let h = read("sh");
        let v = read("sv");
        let l = fixed(Vec3.normalized(light));
        let a = fixed(Vec3.normalized(axis));
        let t = read("st");
        let b = read("sb");
        let fallback = cross(n, vec(pos(sub(c(0.8), abs(n#x))), pos(sub(abs(n#x), c(0.8))), c(0.0)));
        let raw = cross(n, a);
        let pickAxis = (x, y) -> mix(x, y, pos(sub(dot(raw, raw), c(0.00001))));
        let aspect = Num.sqrt(1.0 - 0.9 * Num.clamp01(amount));
        let ax = get("sax");
        let ay = get("say");
        let slope = (w, cosine) -> root(add(sq(cosine), add(sq(mul(ax, dot(t, w))), sq(mul(ay, dot(b, w))))));
        let d = add(sq(get("snh")), add(sq(div(dot(t, h), ax)), sq(div(dot(b, h), ay))));
        let nv = get("snv");
        let nl = get("snl");
        let vis = div(c(0.5), lower(add(mul(nl, slope(v, nv)), mul(nv, slope(l, nl))), 0.0001));
        let f = fresnel(add(c(0.04), mul(c(0.65), get("smetal"))), dot(v, h));
        let spec = mul(mul(f, nl), mul(get("sd"), vis));
        List.flatten(
            bind("sb", unit(vec(pickAxis(fallback#x, raw#x), pickAxis(fallback#y, raw#y), pickAxis(fallback#z, raw#z)))) ::
            bind("st", cross(b, n)) ::
            (("sax", lower(div(sq(get("srough")), c(aspect)), 0.035)) ::
             ("say", lower(mul(sq(get("srough")), c(aspect)), 0.035)) ::
             ("sd", div(c(1.0 / Num.pi()), lower(mul(mul(ax, ay), sq(d)), 0.00001))) ::
             ("slobe", mul(c(0.42), div(spec, add(c(4.0), spec)))) :: Nil) :: Nil)

    def lobe(s: Settings): Bindings = match s#layer {
        case Layer.Brushed(b) => brushed(b#axis, b#anisotropy, s#light)
        case Layer.Cloth(k) =>
            // ShaderDoc.Field.Pow は指数を定数に限るため、正規化した Charlie 分布を粗さ 0.25、0.5、1.0 の間で補間する。
            let nl = get("snl");
            let nv = get("snv");
            let rough = get("srough");
            let sin2 = get("ssin2");
            let fine = mul(c(3.0 / Num.pi()), sq(sin2));
            let middle = mul(c(2.0 / Num.pi()), sin2);
            let coarse = mul(c(1.5 / Num.pi()), root(sin2));
            let d = mix(mix(fine, middle, sat(sub(mul(c(4.0), rough), c(1.0)))),
                        coarse, sat(sub(mul(c(2.0), rough), c(1.0))));
            let vis = div(c(0.25), lower(sub(add(nv, nl), mul(nv, nl)), 0.001));
            let rim = mul(sq(sub(c(1.0), nv)), add(c(0.12), mul(c(0.38), rough)));
            let strength = c(Num.clamp01(k#sheen));
            ("ssin2", sat(sub(c(1.0), sq(get("snh"))))) ::
            ("sfuzz", mul(strength, rim)) ::
            ("slobe", mul(strength, mul(nl, mul(d, vis)))) :: Nil
        case _ => ("slobe", c(0.0)) :: Nil
    }

    def ambient(p: Probe, channel: Color -> Float64): F =
        let axis = (x, plus, neg) -> mul(sq(x), mix(c(channel(neg)), c(channel(plus)), pos(x)));
        let n = read("sn");
        add(axis(n#x, p#px, p#nx), add(axis(n#y, p#py, p#ny), axis(n#z, p#pz, p#nz)))

    def weather(wear: Float64): F =
        if (wear <= 0.0) c(0.0)
        else {
            let u = ShaderDoc.Field.Uv({axis = ShaderDoc.Axis.U});
            let v = ShaderDoc.Field.Uv({axis = ShaderDoc.Axis.V});
            let grain = ShaderDoc.Field.At({u = mul(u, c(8.0)), v = v, of = ShaderDoc.Field.Fbm({scale = 13.0, seed = 32, octaves = 2})});
            let dirt = ShaderDoc.Field.Fbm({scale = 5.0, seed = 17, octaves = 3});
            mul(c(Num.clamp01(wear)), ShaderDoc.Field.Smoothstep({lo = 0.32, hi = 0.76, of = ShaderDoc.Field.Mix({a = dirt, b = grain, t = 0.29})}))
        }

    def linear(x: F): F =
        let curve = ShaderDoc.Field.Pow({of = mul(add(x, c(0.055)), c(1.0 / 1.055)), p = 2.4});
        mix(lower(mul(x, c(1.0 / 12.92)), 0.0), curve, pos(sub(x, c(0.04045))))

    def srgb(x: F): F =
        let curve = sub(mul(c(1.055), ShaderDoc.Field.Pow({of = x, p = 1.0 / 2.4})), c(0.055));
        mix(lower(mul(x, c(12.92)), 0.0), curve, pos(sub(x, c(0.0031308))))

    /// 正方形タイルの八面体マップを左上から行順に並べる。frame は小数のインデックス、inset はタイル内の片側の余白率。
    pub type alias Atlas = {columns = Int32, rows = Int32, inset = Float64, frame = F}

    def atlasBindings(atlas: Atlas): Bindings =
        let width = Int32.toFloat64(Int32.max(1, atlas#columns));
        let height = Int32.toFloat64(Int32.max(1, atlas#rows));
        let margin = Float64.max(0.0, Float64.min(0.49, atlas#inset));
        let last = c(width * height - 1.0);
        let limit = f -> ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Min, a = last, b = lower(f, 0.0)});
        let tile = (key, index) -> {
            let row = ShaderDoc.Field.Un({op = ShaderDoc.UnOp.Floor, of = div(index, c(width))});
            let col = sub(index, mul(row, c(width)));
            let coord = (cell, value, count) -> div(add(cell, add(c(margin), mul(c(1.0 - 2.0 * margin), value))), c(count));
            (key + "U", coord(col, get("su"), width)) :: (key + "V", coord(row, get("sw"), height)) :: Nil
        };
        ("sframe", limit(atlas#frame)) ::
        ("sfirst", ShaderDoc.Field.Un({op = ShaderDoc.UnOp.Floor, of = get("sframe")})) ::
        ("sblend", sub(get("sframe"), get("sfirst"))) ::
        List.append(tile("sa", get("sfirst")), tile("sc", limit(add(get("sfirst"), c(1.0)))))

    // sRGB のまま補間すると明るい窓の像がタイルの中間で暗くなる。
    def probeLight(atlas: Option[Atlas], texel: F, key: String): (Bindings, F) =
        let filtered = match atlas {
            case None => texel
            case Some(_) => ShaderDoc.Field.Sampler({filter = ShaderDoc.FilterMode.Linear, of = texel})
        };
        let readAt = (u, v) -> ShaderDoc.Field.At({u = get(u), v = get(v), of = filtered});
        match atlas {
            case None => ((key, readAt("su", "sw")) :: Nil, linear(get(key)))
            case Some(_) =>
                let other = key + "Next";
                ((key, readAt("saU", "saV")) :: (other, readAt("scU", "scV")) :: Nil,
                 mix(linear(get(key)), linear(get(other)), get("sblend")))
        }

    def radiance(s: Settings, atlas: Option[Atlas], ch: {name = String, chan = ShaderDoc.TexChan, channel = Color -> Float64}): Bindings =
        let chan = ch#chan;
        let base = get(ch#name);
        let t = ch#name + "Tex";
        let back = ch#name + "Behind";
        let (reads, reflection) = probeLight(atlas, ShaderDoc.Field.Tex({name = s#probe#texture, chan = chan}), t);
        let indirect = ambient(s#probe, ch#channel);
        let diffuse = mul(mul(c(s#bounce), sub(c(1.0), get("smetal"))), mul(indirect, linear(base)));
        // 粗い面で鮮明な鏡像を残さない。高周波を落とす近似として半球の平均へ寄せる。
        let reflected = mul(get("sreflect"), mix(reflection, indirect, sq(get("srough"))));
        let (extra, energy) = match s#layer {
            case Layer.Cloth(_) =>
                let tint = add(c(0.16), mul(c(0.84), base));
                let fiber = mul(tint, add(get("slobe"), mul(get("sfuzz"), indirect)));
                (Nil, add(add(diffuse, reflected), fiber))
            case Layer.Glass(k) =>
                let offset = (seed, size) -> mul(c(size), sub(ShaderDoc.Field.Fbm({scale = 3.0, seed = seed, octaves = 2}), c(0.5)));
                let scene = ShaderDoc.Field.SceneColor({chan = chan, refraction = 0.0, dx = offset(19, k#distortion), dy = offset(9, k#distortion)});
                let transmit = value -> mul(mul(value, linear(base)), sub(c(1.0), get("sreflect")));
                if (k#distortion == 0.0) ((back, scene) :: Nil, add(reflected, transmit(linear(get(back)))))
                else {
                    // 薄いガラスの裏面を別メッシュにすると、先に描いた透明面は画面コピーから読めない。
                    let ghost = back + "Inner";
                    let shift = mul(c(k#distortion), add(c(0.35), sub(c(1.0), get("snv"))));
                    let inner = ShaderDoc.Field.SceneColor({chan = chan, refraction = 0.0,
                        dx = add(offset(19, k#distortion), mul(shift, get("svX"))),
                        dy = add(offset(9, k#distortion), mul(shift, get("svY")))});
                    let film = mul(get("swear"), add(c(0.05), mul(c(0.22), sub(c(1.0), get("snv")))));
                    let clear = mix(linear(get(back)), linear(get(ghost)), add(c(0.045), mul(c(0.1), get("sreflect"))));
                    let through = mix(clear, indirect, film);
                    ((back, scene) :: (ghost, inner) :: Nil, add(reflected, transmit(through)))
                }
            case _ => (Nil, add(add(diffuse, reflected), mul(get("slobe"), add(c(0.28), mul(c(0.72), base)))))
        };
        // emission は描画時に線形化される。霧の後に残らないよう距離で弱める。
        let lit = match s#layer {case Layer.Glass(_) => energy case _ => mul(energy, get("sfade"))};
        List.append(reads, List.append(extra, (ch#name + "Light", lower(lit, 0.0)) :: Nil))

    /// 明示的に選んだ材質だけを組む。法線マップ・上塗りは戻り値に Scene3d の既存 API で足せる。
    pub def material(s: Settings): Scene3d.Material3d = buildMaterial(None, s)

    /// probe.texture の連続する2枚を線形光で補間する。frame に Param を使えば移動時の再コンパイルを避けられる。
    pub def materialWithAtlas(atlas: Atlas, s: Settings): Scene3d.Material3d = buildMaterial(Some(atlas), s)

    def buildMaterial(atlas: Option[Atlas], s: Settings): Scene3d.Material3d =
        let glass = match s#layer { case Layer.Glass(_) => true case _ => false };
        let metal = get("smetal");
        let f0 = match s#layer {
            case Layer.Glass(k) => let i = Float64.max(1.0, k#ior); let r = (i - 1.0) / (i + 1.0); c(r * r)
            case _ => add(c(0.04), mul(c(0.65), metal))
        };
        let fade = axis -> {
            let name = match axis {case ShaderDoc.Axis3.X => "surfEyeX" case ShaderDoc.Axis3.Y => "surfEyeY" case ShaderDoc.Axis3.Z => "surfEyeZ"};
            sq(sub(ShaderDoc.Field.Param({name = name}), ShaderDoc.Field.World({axis = axis})))
        };
        let distance2 = add(fade(ShaderDoc.Axis3.X), add(fade(ShaderDoc.Axis3.Y), fade(ShaderDoc.Axis3.Z)));
        let weight = mul(c(s#reflection), mul(fresnel(f0, get("snv")), sub(c(1.0), sq(get("srough")))));
        let paint = a -> mul(a, sub(c(1.0), mul(c(0.34), get("swear"))));
        let terms = ("smetal", sat(s#metallic)) :: ("swear", weather(s#wear)) ::
            ("srough", sat(add(s#roughness, mul(c(0.25), get("swear"))))) ::
            ("sreflect", sat(weight)) ::
            ("sfade", sub(c(1.0), ShaderDoc.Field.Smoothstep({lo = 400.0, hi = 6400.0, of = distance2}))) ::
            ("sred", paint(s#albedo#r)) :: ("sgreen", paint(s#albedo#g)) :: ("sblue", paint(s#albedo#b)) :: Nil;
        let tiles = match atlas {case None => Nil case Some(a) => atlasBindings(a)};
        let bindings = List.flatten(geometry(s#light) :: tiles :: terms :: lobe(s) ::
            radiance(s, atlas, {name = "sred", chan = ShaderDoc.TexChan.R, channel = col -> col#r}) ::
            radiance(s, atlas, {name = "sgreen", chan = ShaderDoc.TexChan.G, channel = col -> col#g}) ::
            radiance(s, atlas, {name = "sblue", chan = ShaderDoc.TexChan.B, channel = col -> col#b}) :: Nil);
        let color = if (glass) ShaderDoc.Shade.Solid(Color.rgb(0.0, 0.0, 0.0))
            else ShaderDoc.Shade.Rgb({r = get("sred"), g = get("sgreen"), b = get("sblue")});
        let out = ShaderDoc.Out.Fill({shade = color, alpha = if (glass) mul(c(0.65), get("sfade")) else c(1.0)});
        let glow = ShaderDoc.Shade.Rgb({r = srgb(get("sredLight")), g = srgb(get("sgreenLight")), b = srgb(get("sblueLight"))});
        let m = Scene3d.material({name = "fge.Surface3d.v1", bindings = bindings, out = out, cycleRate = 0.0})
            |> Scene3d.withEmission(glow);
        if (glass) Scene3d.withAlphaBlend(true, m)
        else {
            // SSR は同じ粗さを参照するため、磨いた面に一律の下限を設けない。
            let rough = get("srough");
            Scene3d.withMetallicRoughnessShade(ShaderDoc.Shade.Rgb({r = metal, g = rough, b = c(0.0)}), m)
        }

    /// 描画直前にカメラの位置を渡す。他の材質と既存のパラメータには触れない。
    pub def view(eye: Vec3.Vec3, item: Scene3d.Instance3d): Scene3d.Instance3d =
        let i = Scene3d.instanceFieldsOf(item);
        match i#material {
            case Some(m) =>
                let r = Scene3d.materialFieldsOf(m);
                if (r#spec#name != "fge.Surface3d.v1") item
                else {
                    let params = r#params |> Map.insert("surfEyeX", eye#x) |> Map.insert("surfEyeY", eye#y) |> Map.insert("surfEyeZ", eye#z);
                    Scene3d.withMaterial(Scene3d.withParams(params, m), item)
                }
            case None => item
        }

    /// 背景を屈折して映すガラス。透過率は線形 RGB、distortion は UV 単位。
    pub def glass(g: {transmittance = {r = Float64, g = Float64, b = Float64}, distortion = Float64, roughness = Float64}): Scene3d.Material3d =
        let seen = (chan, gain) -> mul(c(Float64.max(0.0, Float64.min(1.0, gain))),
            ShaderDoc.Field.SceneColor({chan = chan, refraction = g#distortion, dx = c(0.0), dy = c(0.0)}));
        let t = g#transmittance;
        Scene3d.solidMaterial(Color.rgb8(0, 0, 0))
            |> Scene3d.withEmission(ShaderDoc.Shade.Rgb({r = seen(ShaderDoc.TexChan.R, t#r), g = seen(ShaderDoc.TexChan.G, t#g), b = seen(ShaderDoc.TexChan.B, t#b)}))
            |> Scene3d.withMetallicRoughness(0.0, g#roughness)
            |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace)
            |> Scene3d.Internal.MaterialFlags.withTransmissionFresnel
}
