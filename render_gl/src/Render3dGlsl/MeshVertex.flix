// Render3dGlsl.MeshVertex — 置いた物（深度だけ・材質・lit）の頂点シェーダーの GLSL の字。Render3dWgsl.MeshVertex と式を 1 行ずつそろえる。
// WhyNot: ShaderAst の木で書かない — 木の組み立てを足すと wasm の brotli の大きさが上限に届く（docs/performance.md の 8 節）。木にする時は varying の表の書き手として VertexEntry に載せる。
mod Render3dGlsl.MeshVertex {
    use Render3d.Uniforms.R3dUniform

    /// 骨の無い・uv の無い版。psx なら頂点を丸める。
    pub def meshSource(psx: Bool): String =
        meshSourceOf({ declarations = "", prelude = "", position = "vec4(aPos, 1.0)", normal = "aNormal", tangent = None, uv2 = false,
                       vertexColorToLinear = false, psx = psx, wind = false, vertexTint = false })

    /// 頂点の色のプログラム（lit）の版。頂点の色を線形の量へ戻してから渡す。
    pub def litSource(skinned: Bool, psx: Bool): String =
        if (skinned)
            meshSourceOf({ declarations = skinDeclarations() + Render3dGlsl.colorSpaceSource(), prelude = skinPrelude(), position = "skin * vec4(aPos, 1.0)",
                           normal = "mat3(skin) * aNormal", tangent = None, uv2 = false, vertexColorToLinear = true, psx = psx, wind = false, vertexTint = false })
        else
            meshSourceOf({ declarations = Render3dGlsl.colorSpaceSource(), prelude = "", position = "vec4(aPos, 1.0)", normal = "aNormal",
                           tangent = None, uv2 = false, vertexColorToLinear = true, psx = psx, wind = false, vertexTint = false })

    /// 骨つきの・uv の無い版。
    pub def skinnedSource(psx: Bool): String =
        meshSourceOf({
            declarations = skinDeclarations(),
            prelude = skinPrelude(),
            position = "skin * vec4(aPos, 1.0)",
            normal = "mat3(skin) * aNormal",
            tangent = None,
            uv2 = false,
            vertexColorToLinear = false,
            psx = psx,
            wind = false, vertexTint = false })

    /// 材質のプログラムの版。wind なら world の頂点を動かす（Scene3d.withWind は r3d_windOffset・withWaves は r3d_waveOffset と r3d_waveNormal。uWindShape.w で選ぶ）。
    pub def materialSource(kind: { skinned = Bool, uv = Bool, lightmap = Bool }, psx: Bool, wind: Bool): String = materialSourceTinted(kind, psx, wind, false)

    /// tint なら頂点ごとの線形の tint（location 8）を 1 体ごとの tint に掛ける版の materialSource（Scene3d.StaticBatch が tint の違う物を繋いだ形）。
    /// 偽の版は materialSource と 1 字も同じ。
    pub def materialSourceTinted(kind: { skinned = Bool, uv = Bool, lightmap = Bool }, psx: Bool, wind: Bool, tint: Bool): String =
        let plain = { declarations = "", prelude = "", position = "vec4(aPos, 1.0)", normal = "aNormal", tangent = None, uv2 = false,
                      vertexColorToLinear = false, psx = psx, wind = wind, vertexTint = tint };
        let skinned = { declarations = skinDeclarations(), prelude = skinPrelude(), position = "skin * vec4(aPos, 1.0)", normal = "mat3(skin) * aNormal" | plain };
        match (kind#skinned, kind#uv, kind#lightmap) {
            case (false, false, false) => meshSourceOf(plain)
            case (true, false, _)      => meshSourceOf(skinned)
            case (false, false, true)  => meshSourceOf({ declarations = uv2Declarations(), uv2 = true | plain })
            case (false, true, lm)     =>
                meshSourceOf({ declarations = surfaceDeclarations(psx) + (if (lm) uv2Declarations() else ""), tangent = Some("aTangent.xyz"), uv2 = lm | plain })
            case (true, true, _)       =>
                meshSourceOf({ declarations = skinDeclarations() + surfaceDeclarations(psx), tangent = Some("mat3(skin) * aTangent.xyz") | skinned })
        }

    /// 頂点を動かす版の宣言（uWindWave・uWindShape・uTime と r3d_windOffset・r3d_waveOffset・r3d_waveNormal）。
    def windDeclarations(): String =
        Render3d.Uniforms.glslDeclarations(R3dUniform.WindWave :: R3dUniform.WindShape :: R3dUniform.Time :: Nil) +
        "out vec3 vOffset;\n" +
        ShaderAst.Glsl.print(Render3dShaders.windOffset() :: Render3dShaders.waveOffset() :: Render3dShaders.waveNormal() :: Nil)

    def uv2Declarations(): String =
        "layout (location = 7) in vec2 aUv2;\n" +
        "out vec2 vUv2;\n"

    def skinDeclarations(): String =
        "layout (location = 3) in ivec4 aJoints;\n" +
        "layout (location = 4) in vec4 aWeights;\n" +
        Render3d.Uniforms.glslDeclarations(R3dUniform.JointTexture :: Nil) +
        "mat4 jointMatrix(int row, int joint) {\n" +
        "    int x = joint * 4;\n" +
        "    return mat4(texelFetch(uJointTexture, ivec2(x, row), 0), texelFetch(uJointTexture, ivec2(x + 1, row), 0),\n" +
        "                texelFetch(uJointTexture, ivec2(x + 2, row), 0), texelFetch(uJointTexture, ivec2(x + 3, row), 0));\n" +
        "}\n"

    def skinPrelude(): String =
        "    int poseRow = int(instanceNormal1.w);\n" +
        "    mat4 skin = aWeights.x * jointMatrix(poseRow, aJoints.x) + aWeights.y * jointMatrix(poseRow, aJoints.y)\n" +
        "              + aWeights.z * jointMatrix(poseRow, aJoints.z) + aWeights.w * jointMatrix(poseRow, aJoints.w);\n"

    def surfaceDeclarations(psx: Bool): String =
        "layout (location = 5) in vec2 aUv;\n" +
        "layout (location = 6) in vec4 aTangent;\n" +
        (if (psx) "out vec2 vUvPerspective;\nout vec3 vUvAffine;\n" else "out vec2 vUv;\n") +
        "out vec4 vTangent;\n"

    /// PS1 風の変種の頂点を丸める式 r3d_vertexSnap(clip の位置)（CPU の描き手は SoftRaster3d.Psx.snapVertex）。uPsxTarget.zw = 場面の描き先の幅と高さ（画素）・
    /// uVertexSnap = 格子の大きさ（画素。0 で丸めない）。x・y を描き先の左上を 0 とする画素へ写して格子の一番近い点へ丸め、clip へ戻す（z と w は変えない）。
    // WhyNot: w が 0 以下（目の後ろ）の頂点を丸めない — 画素へ写せず、GPU が手前の面で切る前の形を壊す。
    def vertexSnapSource(): String = ShaderAst.Glsl.print(Render3dShaders.vertexSnap() :: Nil)

    /// 1 体ごとの値のテクスチャの宣言（並びは Render3d.InstanceValues の頭）。
    def instanceDeclarations(): String =
        Render3d.Uniforms.glslDeclarations(R3dUniform.InstanceTexture :: R3dUniform.InstanceBase :: Nil) +
        "flat out vec3 vTint;\n" +
        "flat out float vEmissionIntensity;\n" +
        "flat out float vDither;\n"

    /// MultiMesh の各体を同次クリップ座標で判定する。w の変化分も足し、完全に外の時だけ全頂点を同じ外側の点へ送る。
    def rejectOutside(): String =
        "    if (instanceNormal2.w > 0.0) {\n" +
        "        mat4 vp = uProj * uView;\n" +
        "        vec4 center = vp * model[3];\n" +
        "        vec4 span = (abs(vp[0]) + abs(vp[1]) + abs(vp[2])) * instanceNormal2.w;\n" +
        "        if (any(greaterThan(abs(center.xyz), center.www + span.xyz + span.www + vec3(0.001)))) {\n" +
        "            gl_Position = vec4(2.0, 2.0, 2.0, 1.0);\n" +
        "            return;\n" +
        "        }\n" +
        "    }\n"

    /// main の頭: 1 体ごとの値を読む。model = world の行列・normalMatrix = 法線の行列。
    def instancePrelude(): String =
        let texel = (i: Int32) -> "texelFetch(uInstanceTexture, instanceAt + ivec2(${i}, 0), 0)";
        let perRow = Render3dGlsl.instancesPerRow();
        let width = Render3dGlsl.texelsPerInstance();
        "    int instanceIndex = uInstanceBase + gl_InstanceID;\n" +
        "    ivec2 instanceAt = ivec2((instanceIndex % ${perRow}) * ${width}, instanceIndex / ${perRow});\n" +
        "    mat4 model = mat4(${texel(0)}, ${texel(1)},\n" +
        "                      ${texel(2)}, ${texel(3)});\n" +
        "    vec4 instanceNormal0 = ${texel(4)};\n" +
        "    vec4 instanceNormal1 = ${texel(5)};\n" +
        "    vec4 instanceNormal2 = ${texel(6)};\n" +
        "    mat4 normalMatrix = mat4(vec4(instanceNormal0.xyz, 0.0), vec4(instanceNormal1.xyz, 0.0), vec4(instanceNormal2.xyz, 0.0), vec4(0.0, 0.0, 0.0, 1.0));\n" +
        "    vec4 instanceTint = ${texel(7)};\n" +
        "    vTint = instanceTint.rgb;\n" +
        "    vDither = instanceTint.a;\n" +
        "    vEmissionIntensity = instanceNormal0.w;\n"

    /// 置いた物の頂点シェーダーの組み立て。declarations = 足す属性と uniform・prelude = main の頭・
    /// position = model を掛ける前の形の座標（vec4）・normal = normalMatrix を掛ける前の法線（vec3）・
    /// tangent = model の左上 3×3 を掛ける前のタンジェントの xyz（vec3。uv の無い形は None で vUv・vTangent を出さない）。
    /// タンジェントの w には model の左上 3×3 の行列式の符号を掛ける（鏡写しの置き方で絵の上の向きを保つ）。
    /// vertexColorToLinear = 頂点の色を r3d_srgbToLinear3 に通すか（declarations に Render3dGlsl.colorSpaceSource() を入れる）・
    /// wind = world の頂点を動かすか（uWindShape.w が 0 なら風: r3d_windOffset を足し、法線は動かさない。1 なら波: r3d_waveOffset を足し、
    /// 法線を r3d_waveNormal に置き換え、タンジェントをその法線に垂直へ直す）・
    /// vertexTint = 頂点ごとの線形の tint（location 8 の aTint）を vTint に掛けるか（三角形は 1 つの物の中で閉じ、vTint は flat なので、どの頂点から取っても同じ）。
    // WhyNot: タンジェントを normalMatrix で写さない — 法線の行列は面に垂直な向きを保つための物で、面の上の向きは model のまま写る。
    def meshSourceOf(parts: { declarations = String, prelude = String, position = String, normal = String,
                              tangent = Option[String], uv2 = Bool, vertexColorToLinear = Bool, psx = Bool, wind = Bool, vertexTint = Bool }): String =
        // WhyNot: 画面の上でまっすぐつなぐ uv を noperspective で出さない — GLSL ES 3.00（WebGL2）には無い語で、スマホの GL ES の上の ANGLE ではコンパイルが落ちる。
        // uv と w を掛けて遠近で補正する普通の varying で送り、フラグメントで w で割り戻すと同じ値になる（gl_Position が決まった後に書く）。
        let affineUv = match parts#tangent {
            case Some(_) if parts#psx => "    vUvAffine = vec3(aUv * gl_Position.w, gl_Position.w);\n"
            case _                    => ""
        };
        let surfaceBody = match parts#tangent {
            case None    => ""
            case Some(t) =>
                (if (parts#psx) "    vUvPerspective = aUv;\n" else "    vUv = aUv;\n") +
                "    mat3 modelLinear = mat3(model);\n" +
                (if (parts#wind)
                    "    vec3 r3d_tangent = modelLinear * (" + t + ");\n" +
                    "    if (r3d_waves) r3d_tangent -= r3d_normal * dot(r3d_normal, r3d_tangent);\n" +
                    "    vTangent = vec4(r3d_tangent, aTangent.w * sign(determinant(modelLinear)));\n"
                 else "    vTangent = vec4(modelLinear * (" + t + "), aTangent.w * sign(determinant(modelLinear)));\n")
        };
        "#version 330 core\n" +
        "layout (location = 0) in vec3 aPos;\n" +
        "layout (location = 1) in vec3 aNormal;\n" +
        "layout (location = 2) in vec3 aColor;\n" +
        parts#declarations +
        (if (parts#vertexTint) "layout (location = 8) in vec3 aTint;\n" else "") +
        (if (parts#psx) vertexSnapSource() else "") +
        (if (parts#wind) windDeclarations() else "") +
        instanceDeclarations() +
        Render3d.Uniforms.glslDeclarations(R3dUniform.View :: R3dUniform.Proj :: Nil) +
        "out vec3 vWorld;\n" +
        "out vec3 vNormal;\n" +
        "out vec3 vColor;\n" +
        // WhyNot: 付けずに済ませない — 写しの前と後で別の program が同じ形を描き、深度が 1 ビットでも違うと描き直しが欠ける。
        "invariant gl_Position;\n" +
        "void main() {\n" +
        instancePrelude() +
        (if (parts#wind) Render3d.ShaderLibrary.motionPlaceholder() else "") +
        (if (parts#wind or parts#psx or parts#prelude != "") "" else rejectOutside()) +
        (if (parts#vertexTint) "    vTint = instanceTint.rgb * aTint;\n" else "") +
        parts#prelude +
        (if (parts#wind)
            "    vec4 localPosition = " + parts#position + ";\n" +
            "    vec4 world = model * localPosition;\n" +
            "    vec3 r3d_rest = world.xyz;\n" +
            "    bool r3d_waves = uWindShape.w == 1.0;\n" +
            "    vec3 r3d_offset = uWindShape.w == 2.0 ? vec3(0.0) : r3d_waves ? r3d_waveOffset(r3d_rest, aColor, uTime, uWindWave, uWindShape)\n" +
            "                                : r3d_windOffset(localPosition.xyz, r3d_rest, aColor, uTime, uWindWave, uWindShape);\n" +
            "    world.xyz += r3d_offset;\n" +
            "    vOffset = r3d_offset;\n"
         else "    vec4 world = model * " + parts#position + ";\n") +
        "    vWorld = world.xyz;\n" +
        (if (parts#wind)
            "    vec3 r3d_normal = r3d_waves ? r3d_waveNormal(r3d_rest, aColor, uTime, uWindWave, uWindShape) : (normalMatrix * vec4(" + parts#normal + ", 0.0)).xyz;\n" +
            "    vNormal = r3d_normal;\n"
         else "    vNormal = (normalMatrix * vec4(" + parts#normal + ", 0.0)).xyz;\n") +
        (if (parts#vertexColorToLinear) "    vColor = r3d_srgbToLinear3(aColor);\n" else "    vColor = aColor;\n") +
        surfaceBody +
        (if (parts#uv2) "    vUv2 = aUv2;\n" else "") +
        (if (parts#psx) "    gl_Position = r3d_vertexSnap(uProj * uView * world);\n" else "    gl_Position = uProj * uView * world;\n") +
        affineUv +
        "}\n"
}
