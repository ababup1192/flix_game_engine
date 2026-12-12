/// 平行光を開口のマスクに通し、視線上で単一散乱を積分する。
pub mod LightVolume3d {
    type alias F = ShaderDoc.Field

    /// right と up は開口の中心を通る直交軸。外向きは right × up。towardLight は光源を向く方向。
    /// width、height は開口の寸法、depth は内側の厚さ、range は視線の長さの上限。
    /// mask は上が V=0、R が透過率、外周が黒のテクスチャ。steps は 2〜32。
    pub type alias Settings = {right = Vec3.Vec3, up = Vec3.Vec3, towardLight = Vec3.Vec3,
        width = Float64, height = Float64, depth = Float64, range = Float64,
        mask = String, tint = Color, steps = Int32}

    /// eye は視点、center は開口の中心。density は単位長さあたりの散乱係数。
    pub type alias Frame = {eye = Vec3.Vec3, center = Vec3.Vec3, density = Float64}

    def c(x: Float64): F = ShaderDoc.Field.Const(x)
    def get(name: String): F = ShaderDoc.Field.Ref(name)
    def param(name: String): F = ShaderDoc.Field.Param({name = name})
    def mul(a: F, b: F): F = ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Mul, a = a, b = b})
    def add(a: F, b: F): F = ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Add, a = a, b = b})
    def sub(a: F, b: F): F = ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Sub, a = a, b = b})
    def sat(f: F): F = ShaderDoc.Field.Un({op = ShaderDoc.UnOp.Sat, of = f})
    def dot(v: Vec3.Vec3): F =
        add(mul(get("lx"), c(v#x)), add(mul(get("ly"), c(v#y)), mul(get("lz"), c(v#z))))

    // 視線方向と開口座標を先に束縛しないと、各サンプルに同じ正規化の式が複製される。
    def material(s: Settings, cuts: List[(Int32,Float64)], basis: {u = Vec3.Vec3, v = Vec3.Vec3, n = Vec3.Vec3}): Scene3d.Material3d =
        let steps = Int32.max(2, Int32.min(32, s#steps));
        let inv = 1.0 / Int32.toFloat64(steps);
        let delta = (axis, name) -> sub(ShaderDoc.Field.World({axis = axis}), param(name));
        let sq = x -> mul(x, x);
        let bindings =
            ("lx", delta(ShaderDoc.Axis3.X, "lvX")) ::
            ("ly", delta(ShaderDoc.Axis3.Y, "lvY")) ::
            ("lz", delta(ShaderDoc.Axis3.Z, "lvZ")) ::
            ("lr", ShaderDoc.Field.Un({op = ShaderDoc.UnOp.Sqrt, of = add(sq(get("lx")), add(sq(get("ly")), sq(get("lz"))))})) ::
            ("ld", ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Min, a = c(Float64.max(0.0, s#range)),
                b = add(get("lr"), ShaderDoc.Field.SceneDepthDifference({vertical = false}))})) ::
            ("lk", ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Div, a = get("ld"), b = get("lr")})) ::
            ("lu", mul(get("lk"), dot(basis#u))) :: ("lv", mul(get("lk"), dot(basis#v))) ::
            ("ln", mul(get("lk"), dot(basis#n))) ::
            ("lf", sat(ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Div, a = dot(Vec3.normalized(s#towardLight)), b = get("lr")}))) :: Nil;
        let sample = i -> {
            let t = c((Int32.toFloat64(i) + 0.5) * inv);
            let at = (base, slope) -> add(param(base), mul(t, get(slope)));
            let mask = ShaderDoc.Field.At({u = sat(at("lvU","lu")), v = sat(at("lvV","lv")),
                of = ShaderDoc.Field.Sampler({filter = ShaderDoc.FilterMode.Linear, of = ShaderDoc.Field.Tex({name = s#mask, chan = ShaderDoc.TexChan.R})})});
            let z = at("lvN","ln");
            let weight = sat(mul(c(12.0), sub(c(1.0), ShaderDoc.Field.Un({op = ShaderDoc.UnOp.Abs, of = sub(mul(c(2.0),z), c(1.0))}))));
            let trans = List.foldLeft((acc, pair) -> {
                let (k, edge) = pair;
                let right = ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Step, a = c(edge), b = at("lvU","lu")});
                add(acc, mul(param("lvDelta${k}"), right))
            }, if (List.isEmpty(cuts)) c(1.0) else param("lvBase"), cuts);
            mul(weight, mul(mask, sat(trans)))
        };
        let sum = List.range(0, steps) |> List.map(sample) |> List.foldLeft(add, c(0.0));
        let optical = mul(mul(get("ld"), c(inv)), mul(param("lvDensity"), sum));
        let phase = add(c(0.52), mul(c(1.75), sq(get("lf"))));
        let alpha = ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Div, a = get("lt"), b = add(c(1.0), get("lt"))});
        let out = ShaderDoc.Out.Fill({shade = ShaderDoc.Shade.Solid(Color.rgb(0.0, 0.0, 0.0)), alpha = alpha});
        Scene3d.material({name = "fge.LightVolume3d", cycleRate = 0.0, out = out,
            bindings = List.append(bindings, ("lt", mul(optical, phase)) :: Nil)})
            |> Scene3d.withEmission(ShaderDoc.Shade.Solid(s#tint))
            |> Scene3d.withAlphaBlend(true)
            |> Scene3d.withDoubleSided(true)

    /// ロード時に一度組み、返した関数へ毎フレーム視点と開口の位置を渡す。near は 0.1 未満を想定。
    pub def projector(s: Settings): Frame -> Scene3d.Instance3d =
        region rc {
            // Flix 0.78 が純粋な初期化をフレームごとのラムダへ移すのを防ぐ。
            let build = Ref.get(Ref.fresh(rc, projectorWithBands(s, Vector#{})));
            frame -> build(frame, Vector#{})
        }

    /// 開口の横方向を最大8区間に分ける。境界はマスク上の U（0〜1、昇順）。
    /// 呼び出し時に各区間の透過率を左から渡す。未指定の区間は等倍。
    pub def projectorWithBands(s: Settings, boundaries: Vector[Float64]): (Frame, Vector[Float64]) -> Scene3d.Instance3d =
        let count = Int32.min(7,Vector.length(boundaries));
        let cuts = List.range(0,count) |> List.map(k -> (k,Float64.max(0.0,Float64.min(1.0,Vector.get(k,boundaries)))));
        let right = Vec3.normalized(s#right);
        let normal = Vec3.normalized(Vec3.cross(right, s#up));
        let up = Vec3.cross(normal, right);
        let sun = Vec3.normalized(s#towardLight);
        let cosine = Vec3.dot(normal, sun);
        let axis = (v, span) -> Vec3.mul(Vec3.sub(v, Vec3.mul(normal, Vec3.dot(sun, v) / Float64.max(0.001, cosine))),
            1.0 / Float64.max(0.001, span));
        let u = axis(right, s#width);
        let v = axis(Vec3.mul(up, -1.0), s#height);
        let n = Vec3.mul(normal, -1.0 / Float64.max(0.001,s#depth));
        // 純粋な let だけでは Flix 0.78 がシェーダーとメッシュの構築をラムダ内へ移す。
        region rc {
            let m = Ref.get(Ref.fresh(rc, material(s, cuts, {u = u, v = v, n = n})));
            // 光柱の内側に入っても積分区間を失わないよう視点を包む。
            let mesh = Ref.get(Ref.fresh(rc, Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(0.42,0.42,0.42), Color.rgb(1.0,1.0,1.0)))));
            (frame, transmission) -> {
                let eye = frame#eye;
                let d = Vec3.sub(eye, frame#center);
                let density = if (cosine > 0.001 and s#width > 0.0 and s#height > 0.0 and s#depth > 0.0)
                    Float64.max(0.0, frame#density) else 0.0;
                let p = Map.empty() |> Map.insert("lvX", eye#x) |> Map.insert("lvY", eye#y) |> Map.insert("lvZ", eye#z)
                    |> Map.insert("lvU", 0.5 + Vec3.dot(d, u)) |> Map.insert("lvV", 0.5 + Vec3.dot(d, v))
                    |> Map.insert("lvN", Vec3.dot(d, n)) |> Map.insert("lvDensity", density);
                let gain = i -> if (i < Vector.length(transmission)) Float64.max(0.0,Float64.min(1.0,Vector.get(i,transmission))) else 1.0;
                let values = if (count == 0) p else List.foldLeft((a, pair) -> {
                    let (k, _) = pair;
                    Map.insert("lvDelta${k}", gain(k+1) - gain(k), a)
                }, Map.insert("lvBase", gain(0), p), cuts);
                Scene3d.meshInstance(mesh, Mat4.translate(eye)) |> Scene3d.withMaterial(Scene3d.withParams(values, m))
            }
        }
}
