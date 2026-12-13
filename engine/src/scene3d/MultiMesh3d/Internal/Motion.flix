/// MultiMesh の式のコンパイルと CPU の描き出し。
pub mod MultiMesh3d.Internal.Motion {
    use MultiMesh3d.{Signal, Motion}

    enum Compiled { case Compiled(Motion, String, String) }

    /// seed と時刻以外は全体で共有する。式の中にシェーダーの字を直接入れる口は持たない。
    pub type alias Frame = { program = Compiled, time = Float64, control = Vec3.Vec3 }

    pub def compile(motion: Motion): Compiled =
        Compiled.Compiled(motion,source(motion,false),source(motion,true))

    /// GL と WebGPU の式は同じ木と同じ順で作る。プログラムの鍵には時刻や操作を含めない。
    pub def sourceOf(wgsl: Bool, frame: Frame): String =
        let Compiled.Compiled(_,gl,web) = frame#program;
        if (wgsl) web else gl

    /// CPU の描き出し・行列の取り出しにだけ使う。
    pub def matrixAt(frame: Frame, rows: Vector[Float64], start: Int32): Mat4.Mat4 =
        let Compiled.Compiled(motion,_,_) = frame#program;
        def eval(e) = match e {
            case Signal.Ax => Vector.get(start,rows)
            case Signal.Ay => Vector.get(start+1,rows)
            case Signal.Az => Vector.get(start+2,rows)
            case Signal.Bx => Vector.get(start+4,rows)
            case Signal.By => Vector.get(start+5,rows)
            case Signal.Bz => Vector.get(start+6,rows)
            case Signal.Cx => Vector.get(start+8,rows)
            case Signal.Cy => Vector.get(start+9,rows)
            case Signal.Cz => Vector.get(start+10,rows)
            case Signal.Time => frame#time
            case Signal.ControlX => frame#control#x
            case Signal.ControlY => frame#control#y
            case Signal.ControlZ => frame#control#z
            case Signal.F(x) => x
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
                    case Signal.Ax => "model[0].x"
                    case Signal.Ay => "model[1].x"
                    case Signal.Az => "model[2].x"
                    case Signal.Bx => "model[0].y"
                    case Signal.By => "model[1].y"
                    case Signal.Bz => "model[2].y"
                    case Signal.Cx => "model[0].z"
                    case Signal.Cy => "model[1].z"
                    case Signal.Cz => "model[2].z"
                    case Signal.Time => uniform + ".x"
                    case Signal.ControlX => uniform + ".y"
                    case Signal.ControlY => uniform + ".z"
                    case Signal.ControlZ => uniform + ".w"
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
