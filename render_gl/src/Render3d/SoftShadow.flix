// Render3d.SoftShadow — 太陽の影の PCSS（距離に応じたぼけ: blocker search + 可変半径 PCF）のシェーダー関数。
// 変種 +pcss（Scene3d.DirectionalShadow#softness > 0）の時だけ sunLitAt をこの定義へ差し替え、既定の GLSL / WGSL は 1 字も変えない。
// CPU の描き手（SoftRaster3d.Sun.litAt）と同じ 16 タップ Vogel ディスクと式を使う。
pub mod Render3d.SoftShadow {
    use ShaderAst.{Body, Definition}

    /// 太陽の影の PCSS 版 sunLitAt(p, g, n)。
    pub def pcssSunLitAt(): Definition =
        ShaderAst.externFunction({
            name = "sunLitAt",
            ret = ShaderAst.Ty.F32,
            params = ShaderAst.Ty.Vec3 :: ShaderAst.Ty.Vec3 :: ShaderAst.Ty.Vec3 :: Nil,
            glsl = Body.Generated("pcssSunLitAt", lazy ShaderAst.generatedText(glslSource(), Nil, Render3d.Uniforms.namedRefs())),
            wgsl = Body.Generated("pcssSunLitAt", lazy ShaderAst.generatedText(wgslSource(), Nil, Nil)),
            deps = Nil,
            derivative = false
        })

    def glslSource(): String =
        "float sunLitAt(vec3 p, vec3 g, vec3 n) {\n" +
        "    if (uSunShadowOn == 0 || dot(n, uSunDir) <= 0.0) { return 1.0; }\n" +
        "    float fade = clamp((uSunFade.x - dot(p - uEye, uSunForward)) / uSunFade.y, 0.0, 1.0);\n" +
        "    if (fade <= 0.0) { return 1.0; }\n" +
        "    vec4 c = uSunMatrix * vec4(p + g * uSunNormalShift, 1.0);\n" +
        "    if (c.w <= 0.0) { return 1.0; }\n" +
        "    vec3 ndc = c.xyz / c.w;\n" +
        "    if (ndc.x < -1.0 || ndc.x > 1.0 || ndc.y < -1.0 || ndc.y > 1.0) { return 1.0; }\n" +
        "    float depth = (ndc.z * 0.5 + 0.5) - uSunBias;\n" +
        "    ivec2 size = textureSize(uSunMap, 0);\n" +
        "    ivec2 last = size - ivec2(1);\n" +
        "    ivec2 center = clamp(ivec2(floor((ndc.xy * 0.5 + 0.5) * vec2(size))), ivec2(0), last);\n" +
        "    float angle = fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453) * 6.2831853;\n" +
        "    float searchR = clamp(uSunSoftness * 0.08, 2.0, 20.0);\n" +
        "    float blockerSum = 0.0;\n" +
        "    int blockers = 0;\n" +
        "    for (int i = 0; i < 16; i++) {\n" +
        "        float r = sqrt((float(i) + 0.5) / 16.0) * searchR;\n" +
        "        float theta = float(i) * 2.3999632 + angle;\n" +
        "        ivec2 off = ivec2(floor(vec2(cos(theta), sin(theta)) * r + 0.5));\n" +
        "        ivec2 t = clamp(center + off, ivec2(0), last);\n" +
        "        float d = texelFetch(uSunMap, t, 0).r;\n" +
        "        if (d < depth) { blockerSum += d; blockers++; }\n" +
        "    }\n" +
        "    if (blockers == 0) { return 1.0; }\n" +
        "    float avgBlocker = blockerSum / float(blockers);\n" +
        "    float penumbra = clamp((depth - avgBlocker) * uSunSoftness, 1.0, 28.0);\n" +
        "    int lit = 0;\n" +
        "    for (int i = 0; i < 16; i++) {\n" +
        "        float r = sqrt((float(i) + 0.5) / 16.0) * penumbra;\n" +
        "        float theta = float(i) * 2.3999632 + angle;\n" +
        "        ivec2 off = ivec2(floor(vec2(cos(theta), sin(theta)) * r + 0.5));\n" +
        "        ivec2 t = clamp(center + off, ivec2(0), last);\n" +
        "        if (depth <= texelFetch(uSunMap, t, 0).r) { lit++; }\n" +
        "    }\n" +
        "    return 1.0 - uSunStrength * fade * (1.0 - float(lit) / 16.0);\n" +
        "}\n"

    def wgslSource(): String =
        "fn sunLitAt(p: vec3f, g: vec3f, n: vec3f) -> f32 {\n" +
        "    if (r3d.uSunShadowOn == 0 || dot(n, r3d.uSunDir) <= 0.0) { return 1.0; }\n" +
        "    let fade = clamp((r3d.uSunFade.x - dot(p - r3d.uEye, r3d.uSunForward)) / r3d.uSunFade.y, 0.0, 1.0);\n" +
        "    if (fade <= 0.0) { return 1.0; }\n" +
        "    let c = r3d.uSunMatrix * vec4f(p + g * r3d.uSunNormalShift, 1.0);\n" +
        "    if (c.w <= 0.0) { return 1.0; }\n" +
        "    let ndc = c.xyz / c.w;\n" +
        "    if (ndc.x < -1.0 || ndc.x > 1.0 || ndc.y < -1.0 || ndc.y > 1.0) { return 1.0; }\n" +
        "    let depth = (ndc.z * 0.5 + 0.5) - r3d.uSunBias;\n" +
        "    let size = vec2i(textureDimensions(uSunMap));\n" +
        "    let last = size - vec2i(1);\n" +
        "    let center = clamp(vec2i(floor((ndc.xy * 0.5 + 0.5) * vec2f(size))), vec2i(0), last);\n" +
        "    let angle = fract(sin(dot(p, vec3f(12.9898, 78.233, 37.719))) * 43758.5453) * 6.2831853;\n" +
        "    let searchR = clamp(r3dLight.uSunSoftness * 0.08, 2.0, 20.0);\n" +
        "    var blockerSum = 0.0;\n" +
        "    var blockers = 0;\n" +
        "    for (var i = 0; i < 16; i++) {\n" +
        "        let r = sqrt((f32(i) + 0.5) / 16.0) * searchR;\n" +
        "        let theta = f32(i) * 2.3999632 + angle;\n" +
        "        let off = vec2i(floor(vec2f(cos(theta), sin(theta)) * r + 0.5));\n" +
        "        let t = clamp(center + off, vec2i(0), last);\n" +
        "        let d = textureLoad(uSunMap, vec2i(t.x, last.y - t.y), 0);\n" +
        "        if (d < depth) { blockerSum += d; blockers++; }\n" +
        "    }\n" +
        "    if (blockers == 0) { return 1.0; }\n" +
        "    let avgBlocker = blockerSum / f32(blockers);\n" +
        "    let penumbra = clamp((depth - avgBlocker) * r3dLight.uSunSoftness, 1.0, 28.0);\n" +
        "    var lit = 0;\n" +
        "    for (var i = 0; i < 16; i++) {\n" +
        "        let r = sqrt((f32(i) + 0.5) / 16.0) * penumbra;\n" +
        "        let theta = f32(i) * 2.3999632 + angle;\n" +
        "        let off = vec2i(floor(vec2f(cos(theta), sin(theta)) * r + 0.5));\n" +
        "        let t = clamp(center + off, vec2i(0), last);\n" +
        "        if (depth <= textureLoad(uSunMap, vec2i(t.x, last.y - t.y), 0)) { lit++; }\n" +
        "    }\n" +
        "    return 1.0 - r3d.uSunStrength * fade * (1.0 - f32(lit) / 16.0);\n" +
        "}\n"
}
