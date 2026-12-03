// Render3d.OpaqueCopyPass — 不透明の写し（葉 ShaderDoc.Field.SceneColor・SceneDepthDifference の元になる RGBA16F の 1 枚）を作る全部の画面の三角形の pass の frag の AST。
// rgb = 場面の色・a = 目からの直線の距離（場面の長さのまま・割らない）。奥に何も無い画素（奥行き 1）の a は half の最大 65504。
// GL と WebGPU は同じこの木から GLSL と WGSL を出す（その前の写し方は描き手ごとに違う: GL は blit で 1 標本の絵へまとめ、WebGPU は場面の絵をそのまま読む）。
//
// uniform（GLSL は vec4 の uniform・WGSL は group 0 の binding 0 の `cp: CopyValues`）:
//   params = (射影の行列の [0][0]・[1][1]・[2][2]・[3][2])・frame = 読む絵の中の場面の矩形 (x, 下からの y, 幅, 高さ)。
// 絵: uCopyColor（色・RGBA16F か場面の色の形式）・uCopyDepth（奥行き。標本つきは WGSL だけ）。どちらも GL の行の数え方（行 0 が下）で読む。
pub mod Render3d.OpaqueCopyPass {
    use ShaderAst.{Expr, Definition, Float, Vec3, Vec4, IVec2, Tex, DepthTex, DepthTexMs}
    use ShaderAst.{f, add, sub, mul, div, ge, neg, ternary, x, y, z, w, rgb, vec3Of, ivec2Of, length, let_, uniform, toFloat, toInt}

    /// 射影の行列から取る値の GLSL の名前と、矩形の名前。
    pub def paramsName(): String = "uCopyParams"
    pub def frameName(): String = "uCopyFrame"
    pub def colorName(): String = "uCopyColor"
    pub def depthName(): String = "uCopyDepth"

    /// 奥に何も無い画素の距離（half の最大。SceneDepthDifference は読む所で 1000 に丸める）。
    pub def emptyDistance(): Float64 = Scene3d.Internal.OpaqueCopy.emptyDistance()

    def vec4Ref(name: String, field: String): ShaderAst.UniformRef =
        { name = name, ty = ShaderAst.Ty.Vec4, glsl = Some({ base = name, swizzle = "" }), wgsl = Some({ base = "cp." + field, swizzle = "" }),
          glslType = "vec4", length = None }

    def texRef(name: String, ty: ShaderAst.Ty): ShaderAst.UniformRef =
        { name = name, ty = ty, glsl = Some({ base = name, swizzle = "" }), wgsl = Some({ base = name, swizzle = "" }), glslType = "sampler2D", length = None }

    def params(): Expr[Vec4] = uniform(Vec4.Vec4, vec4Ref(paramsName(), "params"))
    def frameRef(): ShaderAst.UniformRef = vec4Ref(frameName(), "frame")
    def frame(): Expr[Vec4] = uniform(Vec4.Vec4, frameRef())

    /// uniform の GLSL の名前（GL の描き手が location を引く）。
    pub def uniformNames(): List[String] = paramsName() :: frameName() :: Nil

    /// WGSL の group 0 の宣言（binding 0 = 値・1 = 色の絵・2 = 奥行きの絵。multisampled なら標本つきの型）。
    pub def wgslBindings(multisampled: Bool): Definition =
        let depthTy = if (multisampled) "texture_depth_multisampled_2d" else "texture_depth_2d";
        Render3dShaders.wgslDeclarations("copy_bindings",
            "struct CopyValues { params: vec4f, frame: vec4f };\n" +
            "@group(0) @binding(0) var<uniform> cp: CopyValues;\n" +
            "@group(0) @binding(1) var uCopyColor: texture_2d<f32>;\n" +
            "@group(0) @binding(2) var uCopyDepth: ${depthTy};\n")

    /// CopyValues のバイト数（vec4 が 2 つ）。
    pub def valueBytes(): Int32 = 2 * 16

    /// 目からの直線の距離: 奥行きの値 d（0..1）から view の z（−P32 / (2d − 1 + P22)）を求め、画素の向き（ndc）の x・y を足した長さ。d が 1 以上なら emptyDistance。
    /// ndc = 描き先の画素 (px, py)（左上が 0）の真ん中を frame の幅・高さで割った値。
    // WhyNot: view の z をそのまま返さない — SceneDepthDifference の約束は目からの直線の距離で、画面の端で z と差が出る。
    def distanceOf(p: Expr[IVec2], d: Expr[Float]): Expr[Float] =
        let ndcX = sub(mul(div(add(toFloat(x(p)), f("0.5")), z(frame())), f("2.0")), f("1.0"));
        let ndcY = sub(f("1.0"), mul(div(add(toFloat(y(p)), f("0.5")), w(frame())), f("2.0")));
        let zv = neg(div(w(params()), add(sub(mul(d, f("2.0")), f("1.0")), z(params()))));
        let reach = neg(zv);
        let view = vec3Of(div(mul(ndcX, reach), x(params())), div(mul(ndcY, reach), y(params())), zv);
        ternary(ge(d, f("1.0")), f(Render3d.ScreenPasses.floatText(emptyDistance())), length(view))

    /// distanceOf のレンズシフトつきの版（sx・sy = 射影の行列の [2][0]・[2][1]。シフトの無いカメラは 0 で distanceOf と同じ）。
    def shiftedDistanceOf(p: Expr[IVec2], d: Expr[Float], sx: Expr[Float], sy: Expr[Float]): Expr[Float] =
        let ndcX = add(sub(mul(div(add(toFloat(x(p)), f("0.5")), z(frame())), f("2.0")), f("1.0")), sx);
        let ndcY = add(sub(f("1.0"), mul(div(add(toFloat(y(p)), f("0.5")), w(frame())), f("2.0"))), sy);
        let zv = neg(div(w(params()), add(sub(mul(d, f("2.0")), f("1.0")), z(params()))));
        let reach = neg(zv);
        let view = vec3Of(div(mul(ndcX, reach), x(params())), div(mul(ndcY, reach), y(params())), zv);
        ternary(ge(d, f("1.0")), f(Render3d.ScreenPasses.floatText(emptyDistance())), length(view))

    /// 画素 p の読む絵の画素（GL の行の数え方: 行 0 が下）。
    def texelOf(p: Expr[IVec2]): Expr[IVec2] =
        ivec2Of(add(toInt(x(frame())), x(p)), sub(sub(add(toInt(y(frame())), toInt(w(frame()))), ShaderAst.i(1)), y(p)))

    // ── 色の場面の深度から奥行きの書き出し（Output.Depth）の灰色を作る（WebGPU だけ・Render3d.WebGpuRenderer.depthFromColorAll） ──

    /// 奥行きの書き出しの pass の WGSL の group 0 の宣言（写しと同じ layout・値に range = (near, range, 深度の絵の幅, 高さ) を足す。frame は描く絵の大きさ）。
    pub def depthWgslBindings(multisampled: Bool): Definition =
        let depthTy = if (multisampled) "texture_depth_multisampled_2d" else "texture_depth_2d";
        Render3dShaders.wgslDeclarations("copy_bindings",
            "struct CopyValues { params: vec4f, frame: vec4f, range: vec4f, shift: vec4f };\n" +
            "@group(0) @binding(0) var<uniform> cp: CopyValues;\n" +
            "@group(0) @binding(1) var uCopyColor: texture_2d<f32>;\n" +
            "@group(0) @binding(2) var uCopyDepth: ${depthTy};\n")

    /// depthWgslBindings の値のバイト数（vec4 が 4 つ。shift.xy = 射影の行列の [2][0]・[2][1]（レンズシフト））。
    pub def depthValueBytes(): Int32 = 4 * 16

    /// 色の場面の深度から、Output.Depth の灰色（目からの距離で near が黒・near + range が白・奥に何も無い画素は白）を出す frag の入口（WGSL だけ）。
    pub def depthFragment(multisampled: Bool, bindings: List[Definition]): ShaderAst.FragmentEntry =
        let p = ShaderAst.pixelFromTopLeft(frameRef());
        let (declP, at) = let_("p", p);
        let range = uniform(Vec4.Vec4, vec4Ref("uCopyRange", "range"));
        // 描く絵（frame の大きさ）の画素の真ん中が当たる、深度の絵（range.zw の大きさ）の画素（大きさが違えば最も近い画素・行 0 が下）。
        let sx = toInt(ShaderAst.floor(div(mul(add(toFloat(x(at)), f("0.5")), z(range)), z(frame()))));
        let sy = toInt(ShaderAst.floor(div(mul(add(toFloat(y(at)), f("0.5")), w(range)), w(frame()))));
        let (declT, texel) = let_("t", ivec2Of(sx, sub(sub(toInt(w(range)), ShaderAst.i(1)), sy)));
        let depth = if (multisampled) ShaderAst.targetDepthTexelMs(uniform(DepthTexMs.DepthTexMs, texRef(depthName(), ShaderAst.Ty.DepthTexture2dMs)), texel)
                    else ShaderAst.targetDepthTexel(uniform(DepthTex.DepthTex, texRef(depthName(), ShaderAst.Ty.DepthTexture2d)), texel);
        let (declD, d) = let_("d", depth);
        let shift = uniform(Vec4.Vec4, vec4Ref("uCopyShift", "shift"));
        // 奥に何も無い画素（d ≥ 1）は 1（いつもの道の消す色の白と同じ）。WhyNot: emptyDistance から (dist − near) / range を測らない —
        //   far が emptyDistance（65504）より遠いカメラでは 1 に届かず、空が灰色になる。
        let gray = ternary(ge(d, f("1.0")), f("1.0"),
                           ShaderAst.clamp(div(sub(shiftedDistanceOf(at, d, x(shift), y(shift)), x(range)), y(range)), f("0.0"), f("1.0")));
        let (declG, g) = let_("g", gray);
        let body = declP :: declT :: declD :: declG :: ShaderAst.emit(ShaderAst.vec4Of(g, g, g, f("1.0"))) :: Nil;
        { inputName = "CopyIn", declarations = bindings, inputs = Nil, body = body, writesColor = true }

    /// 写しの frag の入口（multisampled は標本つきの奥行きの絵を標本 0 で読む。WGSL だけ）。GL は declarations を空・WebGPU は wgslBindings。
    pub def fragment(multisampled: Bool, bindings: List[Definition]): ShaderAst.FragmentEntry =
        let p = ShaderAst.pixelFromTopLeft(frameRef());
        let (declP, at) = let_("p", p);
        let (declT, texel) = let_("t", texelOf(at));
        let colorMap = uniform(Tex.Tex, texRef(colorName(), ShaderAst.Ty.Texture2d));
        let depth = if (multisampled) ShaderAst.targetDepthTexelMs(uniform(DepthTexMs.DepthTexMs, texRef(depthName(), ShaderAst.Ty.DepthTexture2dMs)), texel)
                    else ShaderAst.targetDepthTexel(uniform(DepthTex.DepthTex, texRef(depthName(), ShaderAst.Ty.DepthTexture2d)), texel);
        let (declD, d) = let_("d", depth);
        let color = rgb(ShaderAst.targetColorTexel(colorMap, texel));
        let body = declP :: declT :: declD :: ShaderAst.emit(ShaderAst.vec4FromVec3(color, distanceOf(at, d))) :: Nil;
        { inputName = "CopyIn", declarations = bindings, inputs = Nil, body = body, writesColor = true }
}
