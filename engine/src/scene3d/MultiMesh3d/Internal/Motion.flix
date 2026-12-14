/// MultiMesh の式のコンパイルと CPU の描き出し。
pub mod MultiMesh3d.Internal.Motion {
    use MultiMesh3d.{Signal, Motion, Slot}

    enum Compiled { case Compiled(Motion, String, String) }

    /// seed と時刻以外は全体で共有する。式の中にシェーダーの字を直接入れる口は持たない。
    pub type alias Frame = { program = Compiled, time = Float64, control = Vec3.Vec3 }

    type alias Prepared = { base = MultiMesh3d.MultiMesh3d, reason = Option[String], extra = Vector[Vector[Float64]] }

    /// 個体ごとの固定値はモード間で共有する。頂点入力と uniform の幅に収まらなくても値は捨てない。
    // WhyNot: 初期化ラムダへ共有・個別の両方をインライン化すると JVM のメソッドサイズ上限を超える。
    @DontInline
    pub def prepare(setup: { mesh = Mesh3d.Mesh3d, count = Int32, seed = Int32 -> s, color = Int32 -> Color,
                            material = Scene3d.Material3d }, fixed: Vector[s -> Float64], changing: Vector[f -> Float64]): Prepared =
        let reason = if (Option.nonEmpty(Scene3d.materialFieldsOf(setup#material)#worldPositionOffset))
                Some("風・波と頂点処理を併用")
            else if (not fits(fixed, changing))
                Some("入力数が上限を超過（個体 " + Int32.toString(Vector.length(fixed)) + "/9、フレーム " +
                    Int32.toString(Vector.length(changing)) + "/4）。同じ入力は let で共有できます")
            else None;
        let gpu = Option.isEmpty(reason);
        let packed = i -> {
            let value = setup#seed(i);
            let at = k -> if (k < Vector.length(fixed)) Vector.get(k, fixed)(value) else 0.0;
            let row = j -> Vec3.v3(at(j), at(j+1), at(j+2));
            Mat4.ofLinearRows(row(0), row(3), row(6))
        };
        let base = MultiMesh3d.build(setup#mesh, setup#count, if (gpu) packed else (_ -> Mat4.identity()))
            |> MultiMesh3d.withColors(setup#color)
            |> MultiMesh3d.withMaterial(setup#material)
            |> MultiMesh3d.withCastShadows(false);
        let extra = if (gpu) Vector#{} else Vector.range(0, MultiMesh3d.countOf(base)) |> Vector.map(i -> {
            let value = setup#seed(i);
            Vector.map(read -> read(value), fixed)
        });
        { base = base, reason = reason, extra = extra }

    /// 入力の順序は登録時と同じ。固定値は読み直さない。
    pub def uniforms(readers: Vector[f -> Float64], frame: f, program: Compiled): Frame =
        let at = i -> if (i < Vector.length(readers)) Vector.get(i, readers)(frame) else 0.0;
        { program = program, time = at(0), control = Vec3.v3(at(1),at(2),at(3)) }

    /// 共有できる個体データは全モードで同じ順に置く。上限を超えた場合は使う入力だけで判定する。
    pub def fits(fixed: Vector[s -> Float64], changing: Vector[f -> Float64]): Bool =
        Vector.length(fixed) <= 9 and Vector.length(changing) <= 4

    pub def layout(motion: Motion, fixed: Vector[s -> Float64], changing: Vector[f -> Float64]):
            { expr = Motion, fixed = Vector[s -> Float64], changing = Vector[f -> Float64] } = region rc {
        let shared = fits(fixed, changing);
        let particles = Ref.fresh(rc, Nil);
        let frames = Ref.fresh(rc, Nil);
        // WhyNot: 式を再帰で展開するだけでは、同じ入力を参照するたびに別々のスロットを消費する。
        let seen = Ref.fresh(rc, Map.empty());
        def visit(e) = match Map.get(e,Ref.get(seen)) {
            case Some(result) => result
            case None =>
                let result = match e {
                    case Signal.Input(Slot.Particle(i)) =>
                        if (shared) e else {
                            let prev = Ref.get(particles);
                            Ref.put(Vector.get(i,fixed) :: prev, particles);
                            Signal.Input(Slot.Particle(List.length(prev)))
                        }
                    case Signal.Input(Slot.Frame(i)) =>
                        let prev = Ref.get(frames);
                        Ref.put(Vector.get(i,changing) :: prev, frames);
                        Signal.Input(Slot.Frame(List.length(prev)))
                    case Signal.F(_) => e
                    case Signal.Add(a,b) => visit(a) + visit(b)
                    case Signal.Sub(a,b) => visit(a) - visit(b)
                    case Signal.Mul(a,b) => visit(a) * visit(b)
                    case Signal.Sin(a) => Signal.Sin(visit(a))
                    case Signal.Cos(a) => Signal.Cos(visit(a))
                    case Signal.Abs(a) => Signal.Abs(visit(a))
                    case Signal.Fract(a) => Signal.Fract(visit(a))
                    case Signal.Min(a,b) => Signal.Min(visit(a),visit(b))
                    case Signal.Max(a,b) => Signal.Max(visit(a),visit(b))
                    case Signal.Mix(a,b,k) => Signal.Mix(visit(a),visit(b),visit(k))
                };
                Ref.put(Map.insert(e,result,Ref.get(seen)),seen);
                result
        };
        let vec = v -> { let (x,y,z) = v; (visit(x),visit(y),visit(z)) };
        let expr = {position=vec(motion#position), rotation=vec(motion#rotation), scale=vec(motion#scale)};
        {expr=expr, fixed=if (shared) fixed else List.toVector(List.reverse(Ref.get(particles))),
         changing=List.toVector(List.reverse(Ref.get(frames)))}
    }

    /// 固定のモードと CPU で動かすモードで共通の TRS 評価。
    pub def evaluate(p: Prepared, motion: Motion, frame: Int32 -> Float64): MultiMesh3d.MultiMesh3d = region rc {
        let packed = Option.isEmpty(p#reason);
        let rows = Ref.get(Ref.fresh(rc, if (packed) MultiMesh3d.fieldsOf(p#base)#transforms else Vector#{}));
        let transform = i -> {
            let seed = k -> if (packed) packedAt(rows,12*i,k) else Vector.get(k,Vector.get(i,p#extra));
            matrix(motion, seed, frame)
        };
        MultiMesh3d.withTransforms(transform, p#base)
    }

    def packedAt(rows: Vector[Float64], start: Int32, i: Int32): Float64 =
        Vector.get(start + i + i/3, rows)

    pub def compile(motion: Motion): Compiled =
        Compiled.Compiled(motion,source(motion,false),source(motion,true))

    /// GL と WebGPU の式は同じ木と同じ順で作る。プログラムの鍵には時刻や操作を含めない。
    pub def sourceOf(wgsl: Bool, frame: Frame): String =
        let Compiled.Compiled(_,gl,web) = frame#program;
        if (wgsl) web else gl

    /// CPU の描き出し・行列の取り出しにだけ使う。
    pub def matrixAt(frame: Frame, rows: Vector[Float64], start: Int32): Mat4.Mat4 =
        let Compiled.Compiled(motion,_,_) = frame#program;
        let value = i -> match i {
            case 0 => frame#time
            case 1 => frame#control#x
            case 2 => frame#control#y
            case _ => frame#control#z
        };
        matrix(motion, i -> packedAt(rows,start,i), value)

    def matrix(motion: Motion, seed: Int32 -> Float64, frame: Int32 -> Float64): Mat4.Mat4 =
        def eval(e) = match e {
            case Signal.Input(Slot.Particle(i)) => seed(i)
            case Signal.Input(Slot.Frame(i)) => frame(i)
            case Signal.F(x) => if (Float64.isFinite(x)) x else 0.0
            case Signal.Add(a,b) => eval(a)+eval(b)
            case Signal.Sub(a,b) => eval(a)-eval(b)
            case Signal.Mul(a,b) => eval(a)*eval(b)
            case Signal.Sin(a) => Num.sin(eval(a))
            case Signal.Cos(a) => Num.cos(eval(a))
            case Signal.Abs(a) => Float64.abs(eval(a))
            case Signal.Fract(a) => let v = eval(a); v - Float64.floor(v)
            case Signal.Min(a,b) => Float64.min(eval(a),eval(b))
            case Signal.Max(a,b) => Float64.max(eval(a),eval(b))
            case Signal.Mix(a,b,k) => let x = eval(a); x + (eval(b)-x)*eval(k)
        };
        let vec = v -> {let (x,y,z) = v; Vec3.v3(eval(x),eval(y),eval(z))};
        Mat4.trs(vec(motion#position),vec(motion#rotation),vec(motion#scale))

    // WhyNot: 木を式の字へそのまま展開しない。同じ位相・半径を何度も使うとシェーダーの長さが指数的に増える。
    def source(motion: Motion, wgsl: Bool): String = region rc {
        let names = Ref.fresh(rc,Map.empty());
        let lines = Ref.fresh(rc,Nil);
        let uniform = if (wgsl) "r3dDraw.uWindWave" else "uWindWave";
        let decl = if (wgsl) "let " else "float ";
        let vec3 = if (wgsl) "vec3f" else "vec3";
        def term(e) = match Map.get(e,Ref.get(names)) {
            case Some(name) => name
            case None =>
                let expr = match e {
                    case Signal.Input(Slot.Particle(i)) =>
                        "model[" + Int32.toString(Int32.modulo(i,3)) + "]." + Vector.get(i/3,Vector#{"x","y","z"})
                    case Signal.Input(Slot.Frame(i)) => uniform + "." + Vector.get(i,Vector#{"x","y","z","w"})
                    case Signal.F(x) => if (Float64.isFinite(x)) Float64.toString(x) else "0.0"
                    case Signal.Add(a,b) => term(a) + " + " + term(b)
                    case Signal.Sub(a,b) => term(a) + " - " + term(b)
                    case Signal.Mul(a,b) => term(a) + " * " + term(b)
                    case Signal.Sin(a) => "sin(" + term(a) + ")"
                    case Signal.Cos(a) => "cos(" + term(a) + ")"
                    case Signal.Abs(a) => "abs(" + term(a) + ")"
                    case Signal.Fract(a) => "fract(" + term(a) + ")"
                    case Signal.Min(a,b) => "min(" + term(a) + ", " + term(b) + ")"
                    case Signal.Max(a,b) => "max(" + term(a) + ", " + term(b) + ")"
                    case Signal.Mix(a,b,k) => "mix(" + term(a) + ", " + term(b) + ", " + term(k) + ")"
                };
                let name = "r3d_m" + Int32.toString(Map.size(Ref.get(names)));
                Ref.put(Map.insert(e,name,Ref.get(names)),names);
                Ref.put(("    " + decl + name + " = " + expr + ";\n") :: Ref.get(lines),lines);
                name
        };
        let vector = (label,v) -> {
            let (x,y,z) = v;
            "    " + (if (wgsl) "let" else "vec3") + " " + label + " = " + vec3 + "(" + term(x) + ", " + term(y) + ", " + term(z) + ");\n"
        };
        let result = vector("r3d_position",motion#position) + vector("r3d_rotation",motion#rotation) + vector("r3d_scale",motion#scale);
        String.flatten(List.reverse(Ref.get(lines))) + result
    }
}
