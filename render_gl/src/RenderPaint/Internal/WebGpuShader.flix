// RenderPaint.Internal.WebGpuShader — WebGPU の 2D の道の WGSL（スプライト・字・箱を 1 本、多角形を 1 本、絵つきの多角形を 1 本、タイルの層を 1 本、中間の texture を画面へ写す 1 本）。
// 対の GLSL は RenderShader の同じ種類の物で、式は 1 行ずつ同じに書く。
// スプライトの頂点の属性（location 1〜10・stride 152 バイト）は RenderFrame.writeInstAt の並びのまま instance の頂点バッファから読む。
pub mod RenderPaint.Internal.WebGpuShader {

    /// スプライト・字・箱の WGSL。入口は vs_main・fs_main・fs_multiply（Multiply の blend の時の rgb × a）。
    /// group 0 = 射影の行列（uniform）と層の値の表（RenderFrame.Internal.LayerTable）・group 1 = 絵の view と sampler。字の絵（R8_UNORM）は .r を距離場として読む。
    // WhyNot: 標本と微分を分岐の中で取らない — WGSL は値で分かれる分岐の中で textureSample と fwidth を呼べない（式の値は GLSL と同じ）。
    // WhyNot: % で縞と市松を取らない — WGSL の % は 0 の向きに切り、負の値で GLSL の mod と答えが違う。
    pub def spriteWgsl(): String =
        "struct Frame { projection: mat4x4f };\n" +
        "@group(0) @binding(0) var<uniform> frame: Frame;\n" +
        "@group(0) @binding(1) var layerTable: texture_2d<f32>;\n" +
        "@group(1) @binding(0) var image: texture_2d<f32>;\n" +
        "@group(1) @binding(1) var imageSampler: sampler;\n" +
        "struct VsOut {\n" +
        "    @builtin(position) position: vec4f,\n" +
        "    @location(0) texCoords: vec2f,\n" +
        "    @location(1) color: vec4f,\n" +
        "    @location(2) flags: vec4f,\n" +
        "    @location(3) rect: vec4f,\n" +
        "    @location(4) border: vec4f,\n" +
        "    @location(5) hatch: vec4f,\n" +
        "    @location(6) hatchDim: vec4f,\n" +
        "    @location(7) checker: vec4f,\n" +
        "};\n" +
        "@vertex fn vs_main(@builtin(vertex_index) vi: u32,\n" +
        "                   @location(1) inst1: vec4f, @location(2) inst2: vec2f, @location(3) inst3: vec4f,\n" +
        "                   @location(4) inst4: vec4f, @location(5) inst5: vec4f, @location(6) inst6: vec4f,\n" +
        "                   @location(7) inst7: vec4f, @location(8) inst8: vec4f, @location(9) inst9: vec4f,\n" +
        "                   @location(10) inst10: vec4f) -> VsOut {\n" +
        "    var quad = array<vec4f, 6>(vec4f(0.0, 1.0, 0.0, 1.0), vec4f(1.0, 0.0, 1.0, 0.0), vec4f(0.0, 0.0, 0.0, 0.0),\n" +
        "                               vec4f(0.0, 1.0, 0.0, 1.0), vec4f(1.0, 1.0, 1.0, 1.0), vec4f(1.0, 0.0, 1.0, 0.0));\n" +
        "    var vertex = quad[vi];\n" +
        "    var tilted = false;\n" +
        "    if (inst5.z > 0.5 && inst5.x < 0.5 && inst6.x > 0.0 && inst6.y > 0.0) {\n" +
        "        tilted = min(abs(inst1.x), abs(inst1.y)) > 0.0001 * max(abs(inst1.x), abs(inst1.y));\n" +
        "    }\n" +
        "    if (tilted) {\n" +
        "        let grow = (vertex.xy * 2.0 - 1.0) * (vec2f(2.0) / inst6.xy);\n" +
        "        vertex = vec4f(vertex.xy + grow, vertex.zw + grow);\n" +
        "    }\n" +
        "    var o: VsOut;\n" +
        "    let world = mat2x2f(inst1.xy, inst1.zw) * vertex.xy + inst2;\n" +
        "    o.position = frame.projection * vec4f(world, 0.0, 1.0);\n" +
        "    o.texCoords = vertex.zw * inst3.zw + inst3.xy;\n" +
        "    o.color = inst4;\n" +
        "    o.flags = inst5;\n" +
        "    if (tilted) { o.flags.z = 2.0; }\n" +
        "    o.rect = inst6;\n" +
        "    o.border = inst7;\n" +
        "    o.hatch = inst8;\n" +
        "    o.hatchDim = inst9;\n" +
        "    o.checker = inst10;\n" +
        "    return o;\n" +
        "}\n" +
        "fn roundedBox(p: vec2f, hsz: vec2f, r: f32) -> f32 {\n" +
        "    let q = abs(p) - hsz + r;\n" +
        "    return min(max(q.x, q.y), 0.0) + length(max(q, vec2f(0.0))) - r;\n" +
        "}\n" +
        "fn glslMod(x: f32, y: f32) -> f32 { return x - y * floor(x / y); }\n" +
        // 層を掛けた字（GLSL の layeredGlyph と 1 行ずつ同じ式）。
        "fn layerTexel(row: i32, x: i32) -> vec4f { return textureLoad(layerTable, vec2i(x, row), 0); }\n" +
        "fn layerStop(row: i32, at: i32, i: i32) -> f32 {\n" +
        "    let four = layerTexel(row, at + 2 + i / 4);\n" +
        "    return four[i - i / 4 * 4];\n" +
        "}\n" +
        "fn layerRamp(i: VsOut, row: i32, at: i32, p: vec2f) -> vec4f {\n" +
        "    let head = layerTexel(row, at);\n" +
        "    var area = layerTexel(row, at + 1);\n" +
        "    if (head.z < 0.5) { area = i.hatch; }\n" +
        "    else if (head.z < 1.5) { area = vec4f(i.hatch.x, i.hatchDim.x, i.hatch.z, i.hatchDim.y - i.hatchDim.x); }\n" +
        "    else if (head.z < 2.5) { area = i.checker; }\n" +
        "    let span = max(dot(abs(head.xy), area.zw), 0.0001);\n" +
        "    let u = clamp(0.5 + dot(p - area.xy - area.zw * 0.5, head.xy) / span, 0.0, 1.0);\n" +
        "    var c = layerTexel(row, at + 4);\n" +
        "    let n = i32(head.w + 0.5);\n" +
        "    for (var k = 1; k < n; k++) {\n" +
        "        let a = layerStop(row, at, k - 1);\n" +
        "        let b = layerStop(row, at, k);\n" +
        "        c = mix(c, layerTexel(row, at + 4 + k), clamp((u - a) / max(b - a, 0.00001), 0.0, 1.0));\n" +
        "    }\n" +
        "    return c;\n" +
        "}\n" +
        "fn layerDistance(d: f32, range: f32) -> f32 { return (d - 127.0 / 255.0) * (255.0 / 127.0) * range; }\n" +
        "fn layeredGlyph(i: VsOut, uvX: vec2f, uvY: vec2f) -> vec4f {\n" +
        "    let row = i32(i.flags.w - 0.5);\n" +
        "    let shape = layerTexel(row, 0);\n" +
        "    let extra = layerTexel(row, 1);\n" +
        "    let range = i.rect.y;\n" +
        "    let pxS = max(0.5 * (length(uvX * i.rect.x) + length(uvY * i.rect.x)), 0.0001);\n" +
        "    let w = pxS * 0.25;\n" +
        "    let lo = max(shape.y, -0.96 * range);\n" +
        "    let cut = max(extra.x, -0.96 * range);\n" +
        "    let hi = max(shape.z, lo);\n" +
        "    let wLo = min(w, max(lo + 0.99 * range, 0.0001));\n" +
        "    let wF = min(w, 0.99 * range);\n" +
        // ならさない書体（atlas の (1, 0) が 0 でない）は、固い層を中心の 1 点で二値にする。光とぼかしはそのまま。
        "    let hard = textureLoad(image, vec2i(1, 0), 0).r > 0.0 && (shape.x <= 0.5 || (shape.w <= 0.5 && hi - lo <= 0.001));\n" +
        "    let bias = 0.28 * range / max(textureLoad(image, vec2i(0, 0), 0).r * 255.0, 1.0);\n" +
        "    var sum = 0.0;\n" +
        "    for (var k = 0; k < 4; k++) {\n" +
        "        let o = vec2f(select(-0.25, 0.25, (k & 1) == 1), select(-0.25, 0.25, k > 1)) * select(1.0, 0.0, hard);\n" +
        "        let uv = i.texCoords + uvX * o.x + uvY * o.y;\n" +
        "        let s = layerDistance(textureSampleLevel(image, imageSampler, uv, 0.0).r, range);\n" +
        "        var ak = clamp(s / max(2.0 * wF, 0.0001) + 0.5, 0.0, 1.0);\n" +
        "        if (shape.x > 0.5) {\n" +
        "            let g = clamp((s - lo) / max(hi - lo, 0.0001), 0.0, 1.0);\n" +
        "            if (shape.w > 0.5) { ak = g * g; } else if (hi - lo > 0.001) { ak = smoothstep(lo - wLo, hi + wLo, s); } else { ak = clamp((s - lo) / max(2.0 * wLo, 0.0001) + 0.5, 0.0, 1.0); }\n" +
        "            let cutUv = uv + i.hatchDim.zw;\n" +
        "            let cutS = layerDistance(textureSampleLevel(image, imageSampler, cutUv, 0.0).r, range);\n" +
        "            let inCell = all(cutUv >= i.border.xy) && all(cutUv <= i.border.zw);\n" +
        "            let wc = pxS * 0.5;\n" +
        "            if (inCell) { ak *= 1.0 - smoothstep(cut + wc, cut + 2.0 * wc, cutS); }\n" +
        "            if (hard) { ak = select(0.0, 1.0, s >= lo - bias && !(inCell && cutS >= cut - bias)); }\n" +
        "        } else if (hard) { ak = select(0.0, 1.0, s >= -bias); }\n" +
        "        sum += ak;\n" +
        "    }\n" +
        "    let a = sum * 0.25;\n" +
        "    var ink = i.color;\n" +
        "    if (extra.y > 0.5) { ink *= layerRamp(i, row, i32(extra.y + 0.5), i.texCoords * i.rect.x + i.rect.zw); }\n" +
        "    return vec4f(ink.rgb, ink.a * a);\n" +
        "}\n" +
        "fn shade(i: VsOut) -> vec4f {\n" +
        "    let t = textureSample(image, imageSampler, i.texCoords);\n" +
        "    let d = t.r;\n" +
        "    let uvX = dpdx(i.texCoords);\n" +
        "    let uvY = dpdy(i.texCoords);\n" +
        "    let aaText = fwidth(d);\n" +
        "    let hsz = i.rect.xy * 0.5;\n" +
        "    let p = i.texCoords * i.rect.xy - hsz;\n" +
        "    let cr = clamp(i.rect.z, 0.0, min(hsz.x, hsz.y));\n" +
        "    let pdx = dpdx(p);\n" +
        "    let pdy = dpdy(p);\n" +
        "    let pxLen = max(0.5 * (length(pdx) + length(pdy)), 0.0001);\n" +
        "    let dOuter = roundedBox(p, hsz, cr);\n" +
        "    let aaO = max(fwidth(dOuter), 0.0001);\n" +
        "    let ri = max(cr - i.rect.w, 0.0);\n" +
        "    let hi = max(hsz - vec2f(i.rect.w), vec2f(0.0));\n" +
        "    let dInner = roundedBox(p, hi, ri);\n" +
        "    let aaI = max(fwidth(dInner), 0.0001);\n" +
        "    let hv = select(select(p.x - p.y, p.y, i.hatchDim.z > 0.5), p.x, i.hatchDim.z > 1.5);\n" +
        "    let hvAa = max(fwidth(hv), 0.0001);\n" +
        "    if (i.flags.x > 0.5) {\n" +
        "        if (i.flags.y > 0.5) {\n" +
        "            if (i.flags.w > 0.5) {\n" +
        "                let c = layeredGlyph(i, uvX, uvY);\n" +
        "                if (c.a < 0.004) { discard; }\n" +
        "                return c;\n" +
        "            }\n" +
        "            var a = smoothstep(0.5 - aaText, 0.5 + aaText, d);\n" +
        "            let pad = textureLoad(image, vec2i(0, 0), 0).r * 255.0;\n" +
        "            if (pad > 0.5) {\n" +
        "                let texSize = vec2f(textureDimensions(image));\n" +
        "                let tpp = 0.5 * (length(uvX * texSize) + length(uvY * texSize));\n" +
        "                let g = clamp(tpp * (127.0 / 255.0) / pad * 0.5, 0.0001, 0.99);\n" +
        "                var sum = 0.0;\n" +
        "                for (var k = 0; k < 4; k++) {\n" +
        "                    let o = vec2f(select(-0.25, 0.25, (k & 1) == 1), select(-0.25, 0.25, k > 1));\n" +
        "                    let s = textureSampleLevel(image, imageSampler, i.texCoords + uvX * o.x + uvY * o.y, 0.0).r;\n" +
        "                    sum += clamp((s - 127.0 / 255.0) / g + 0.5, 0.0, 1.0);\n" +
        "                }\n" +
        "                a = sum * 0.25;\n" +
        "            }\n" +
        // 0.14 / pad = 字の縁から外へ 0.28 bake px。1.5 倍で画素の中心がちょうど縁に乗っても線が欠けない。
        "            if (textureLoad(image, vec2i(1, 0), 0).r > 0.0) { a = select(0.0, 1.0, d >= 127.0 / 255.0 - 0.14 / max(pad, 1.0)); }\n" +
        "            if (a < 0.004) { discard; }\n" +
        "            return vec4f(i.color.rgb, i.color.a * a);\n" +
        "        }\n" +
        "        let ta = clamp(t.a, 0.0, 1.0);\n" +
        "        return i.color * vec4f(t.rgb, ta);\n" +
        "    }\n" +
        "    if (i.flags.z > 0.5) {\n" +
        "        let outerCov = 1.0 - smoothstep(0.0, aaO, dOuter);\n" +
        "        let fillCov = 1.0 - smoothstep(0.0, aaI, dInner);\n" +
        "        var fillRgb = i.color.rgb;\n" +
        "        var fillA = i.color.a;\n" +
        "        if (i.flags.w > 0.5) {\n" +
        "            let m = glslMod(hv, i.hatchDim.y);\n" +
        "            let haa = select(hvAa, 0.0001, i.hatchDim.z > 0.5);\n" +
        "            let sOn = smoothstep(0.0, haa, m) - smoothstep(i.hatchDim.x, i.hatchDim.x + haa, m);\n" +
        "            let sa = i.hatch.a * clamp(sOn, 0.0, 1.0);\n" +
        "            let outA = sa + fillA * (1.0 - sa);\n" +
        "            fillRgb = select(fillRgb, (i.hatch.rgb * sa + fillRgb * fillA * (1.0 - sa)) / outA, outA > 0.0001);\n" +
        "            fillA = outA;\n" +
        "        }\n" +
        "        if (i.hatchDim.w > 0.0 && i.checker.a > 0.0) {\n" +
        "            let on = glslMod(floor(p.x / i.hatchDim.w) + floor(p.y / i.hatchDim.w), 2.0) < 0.5;\n" +
        "            let ca = select(0.0, i.checker.a, on);\n" +
        "            let outA = ca + fillA * (1.0 - ca);\n" +
        "            fillRgb = select(fillRgb, (i.checker.rgb * ca + fillRgb * fillA * (1.0 - ca)) / outA, outA > 0.0001);\n" +
        "            fillA = outA;\n" +
        "        }\n" +
        "        var rgb = mix(i.border.rgb, fillRgb, fillCov);\n" +
        "        var a = mix(i.border.a, fillA, fillCov) * outerCov;\n" +
        "        if (i.flags.z > 1.5) {\n" +
        "            rgb = fillRgb;\n" +
        "            a = fillA * clamp(0.5 - dOuter / pxLen, 0.0, 1.0);\n" +
        "        }\n" +
        "        if (i.rect.w > 0.0) {\n" +
        "            let onTilt = i.flags.z > 1.5;\n" +
        "            let onCorner = cr > 0.0 && all(abs(p) > hsz - vec2f(cr));\n" +
        "            var inner = clamp(0.5 - dInner / pxLen, 0.0, 1.0);\n" +
        "            if (!onTilt && !onCorner) { inner = clamp(floor(-dOuter / pxLen + 0.001) + 1.0 - i.rect.w / pxLen, 0.0, 1.0); }\n" +
        "            inner = min(inner, clamp(2.0 * min(hi.x, hi.y) / pxLen, 0.0, 1.0));\n" +
        "            var outer = outerCov;\n" +
        "            if (onTilt) { outer = clamp(0.5 - dOuter / pxLen, 0.0, 1.0); }\n" +
        "            let fa = fillA * inner;\n" +
        "            let ba = i.border.a * (1.0 - inner);\n" +
        "            rgb = (fillRgb * fa + i.border.rgb * ba) / max(fa + ba, 0.0001);\n" +
        "            a = (fa + ba) * outer;\n" +
        "        }\n" +
        "        if (a < 0.004) { discard; }\n" +
        "        return vec4f(rgb, a);\n" +
        "    }\n" +
        "    return i.color;\n" +
        "}\n" +
        "@fragment fn fs_main(i: VsOut) -> @location(0) vec4f { return shade(i); }\n" +
        "@fragment fn fs_multiply(i: VsOut) -> @location(0) vec4f {\n" +
        "    let c = shade(i);\n" +
        "    return vec4f(c.rgb * c.a, c.a);\n" +
        "}\n"

    /// 多角形（動く物と static layer）の WGSL。入口は vs_main・fs_main・fs_multiply。対の GLSL は RenderShader.polyBatchVertexShaderSource と
    /// polyBatchFragmentShaderSource。頂点の属性: location 0〜1 = 頂点（位置・色。1 頂点 24 バイト）・
    /// location 2〜4 = view（viewOffset・viewScale・halfDesign。stride 0 の instance の buffer で、draw ごとに offset を替える）。
    // WhyNot: view を uniform で受けない — draw ごとの uniform は bind group を offset ごとに作るか dynamic offset が要る。
    //   stride 0 の頂点の buffer なら setVertexBuffer の offset だけで替えられる（4 バイト刻みでよい）。
    pub def polyWgsl(): String =
        "struct Frame { projection: mat4x4f };\n" +
        "@group(0) @binding(0) var<uniform> frame: Frame;\n" +
        "struct VsOut {\n" +
        "    @builtin(position) position: vec4f,\n" +
        "    @location(0) color: vec4f,\n" +
        "};\n" +
        "@vertex fn vs_main(@location(0) vertex: vec2f, @location(1) vColor: vec4f,\n" +
        "                   @location(2) viewOffset: vec2f, @location(3) viewScale: vec2f, @location(4) halfDesign: vec2f) -> VsOut {\n" +
        "    var o: VsOut;\n" +
        "    let screenPos = (vertex - viewOffset) * viewScale + halfDesign;\n" +
        "    o.position = frame.projection * vec4f(screenPos, 0.0, 1.0);\n" +
        "    o.color = vColor;\n" +
        "    return o;\n" +
        "}\n" +
        "@fragment fn fs_main(i: VsOut) -> @location(0) vec4f { return i.color; }\n" +
        "@fragment fn fs_multiply(i: VsOut) -> @location(0) vec4f {\n" +
        "    return vec4f(i.color.rgb * i.color.a, i.color.a);\n" +
        "}\n"

    /// 絵つきの多角形の WGSL。入口は vs_main・fs_main・fs_multiply。対の GLSL は RenderShader.texPolyVertexShaderSource と
    /// texPolyFragmentShaderSource。group 0 = 射影の行列・group 1 = 絵の view と sampler（双線形・端の外は端の色）。
    /// 頂点の属性: location 0・1・5 = 頂点（位置・色・uv。1 頂点 48 バイト = 多角形の頂点の 2 枠）・location 2〜4 = view（polyWgsl と同じ stride 0 の buffer）。
    pub def texPolyWgsl(): String =
        "struct Frame { projection: mat4x4f };\n" +
        "@group(0) @binding(0) var<uniform> frame: Frame;\n" +
        "@group(1) @binding(0) var image: texture_2d<f32>;\n" +
        "@group(1) @binding(1) var imageSampler: sampler;\n" +
        "struct VsOut {\n" +
        "    @builtin(position) position: vec4f,\n" +
        "    @location(0) color: vec4f,\n" +
        "    @location(1) texCoords: vec2f,\n" +
        "    @location(2) extra: vec4f,\n" +
        "};\n" +
        "@vertex fn vs_main(@location(0) vertex: vec2f, @location(1) vColor: vec4f, @location(5) vUv: vec2f, @location(6) vExtra: vec4f,\n" +
        "                   @location(2) viewOffset: vec2f, @location(3) viewScale: vec2f, @location(4) halfDesign: vec2f) -> VsOut {\n" +
        "    var o: VsOut;\n" +
        "    let screenPos = (vertex - viewOffset) * viewScale + halfDesign;\n" +
        "    o.position = frame.projection * vec4f(screenPos, 0.0, 1.0);\n" +
        "    o.color = vColor;\n" +
        "    o.texCoords = vUv;\n" +
        "    o.extra = vExtra;\n" +
        "    return o;\n" +
        "}\n" +
        "fn shade(i: VsOut) -> vec4f {\n" +
        "    let t = textureSample(image, imageSampler, i.texCoords);\n" +
        "    let a = clamp(t.a, 0.0, 1.0);\n" +
        "    if (i.extra.z > 0.5) { return vec4f(i.color.rgb, i.color.a * a); }\n" +
        "    return i.color * vec4f(t.rgb, a);\n" +
        "}\n" +
        "@fragment fn fs_main(i: VsOut) -> @location(0) vec4f { return shade(i); }\n" +
        "@fragment fn fs_multiply(i: VsOut) -> @location(0) vec4f {\n" +
        "    let c = shade(i);\n" +
        "    return vec4f(c.rgb * c.a, c.a);\n" +
        "}\n"

    /// マスク参照つきの絵つき多角形の WGSL。group 2 にマスク Pass の texture と linear clamp sampler を受ける。
    /// location 2..4（values ストリーム）は maskUvMin・maskUvMax・(channel, invert) を受け取る。
    pub def texPolyMaskedWgsl(): String =
        "struct Frame { projection: mat4x4f };\n" +
        "@group(0) @binding(0) var<uniform> frame: Frame;\n" +
        "@group(1) @binding(0) var image: texture_2d<f32>;\n" +
        "@group(1) @binding(1) var imageSampler: sampler;\n" +
        "@group(2) @binding(0) var maskImage: texture_2d<f32>;\n" +
        "@group(2) @binding(1) var maskSampler: sampler;\n" +
        "struct VsOut {\n" +
        "    @builtin(position) position: vec4f,\n" +
        "    @location(0) color: vec4f,\n" +
        "    @location(1) texCoords: vec2f,\n" +
        "    @location(2) extra: vec4f,\n" +
        "    @location(3) maskMin: vec2f,\n" +
        "    @location(4) maskMax: vec2f,\n" +
        "    @location(5) maskChInv: vec2f,\n" +
        "};\n" +
        "@vertex fn vs_main(@location(0) vertex: vec2f, @location(1) vColor: vec4f, @location(5) vUv: vec2f, @location(6) vExtra: vec4f,\n" +
        "                   @location(2) mMin: vec2f, @location(3) mMax: vec2f, @location(4) mChInv: vec2f) -> VsOut {\n" +
        "    var o: VsOut;\n" +
        "    o.position = frame.projection * vec4f(vertex, 0.0, 1.0);\n" +
        "    o.color = vColor;\n" +
        "    o.texCoords = vUv;\n" +
        "    o.extra = vExtra;\n" +
        "    o.maskMin = mMin;\n" +
        "    o.maskMax = mMax;\n" +
        "    o.maskChInv = mChInv;\n" +
        "    return o;\n" +
        "}\n" +
        "fn shade(i: VsOut) -> vec4f {\n" +
        "    let t = textureSample(image, imageSampler, i.texCoords);\n" +
        "    let ta = clamp(t.a, 0.0, 1.0);\n" +
        "    var c = select(i.color * vec4f(t.rgb, ta), vec4f(i.color.rgb, i.color.a * ta), i.extra.z > 0.5);\n" +
        "    let muv = clamp(i.extra.xy, i.maskMin, i.maskMax);\n" +
        "    let ms = textureSample(maskImage, maskSampler, muv);\n" +
        "    var mv = select(select(ms.b, ms.g, i.maskChInv.x < 1.5), ms.r, i.maskChInv.x < 0.5);\n" +
        "    if (i.maskChInv.y > 0.5) { mv = 1.0 - mv; }\n" +
        "    c.a = c.a * clamp(mv, 0.0, 1.0);\n" +
        "    return c;\n" +
        "}\n" +
        "@fragment fn fs_main(i: VsOut) -> @location(0) vec4f { return shade(i); }\n" +
        "@fragment fn fs_multiply(i: VsOut) -> @location(0) vec4f {\n" +
        "    let c = shade(i);\n" +
        "    return vec4f(c.rgb * c.a, c.a);\n" +
        "}\n"

    /// タイルの層の WGSL。入口は vs_main・fs_main。対の GLSL は RenderShader.tileVertexShaderSource と tileFragmentShaderSource。
    /// group 0 = 射影の行列・group 1 = 絵の view と sampler。頂点の属性: location 1〜5 = タイル 1 枚（TileTable.instanceFloats の並び・40 バイト）・
    /// location 6〜9 = 層の値（layerPos・tileSize・tileScale・layerColor。stride 0 の instance の buffer）。四角は spriteWgsl と同じ 6 頂点。
    // WhyNot: 標本を discard の分岐の中で取らない — WGSL は値で分かれる分岐の中で textureSample を呼べない（式の値は GLSL と同じ）。
    pub def tileWgsl(): String =
        "struct Frame { projection: mat4x4f };\n" +
        "@group(0) @binding(0) var<uniform> frame: Frame;\n" +
        "@group(1) @binding(0) var image: texture_2d<f32>;\n" +
        "@group(1) @binding(1) var imageSampler: sampler;\n" +
        "struct VsOut {\n" +
        "    @builtin(position) position: vec4f,\n" +
        "    @location(0) texCoords: vec2f,\n" +
        "    @location(1) alpha: f32,\n" +
        "    @location(2) tint: vec3f,\n" +
        "    @location(3) layerColor: vec3f,\n" +
        "};\n" +
        "@vertex fn vs_main(@builtin(vertex_index) vi: u32,\n" +
        "                   @location(1) instPos: vec2f, @location(2) instUVO: vec2f, @location(3) instUVS: vec2f,\n" +
        "                   @location(4) instA: f32, @location(5) instTint: vec3f,\n" +
        "                   @location(6) layerPos: vec2f, @location(7) tileSize: f32, @location(8) tileScale: vec2f,\n" +
        "                   @location(9) layerColor: vec3f) -> VsOut {\n" +
        "    var quad = array<vec4f, 6>(vec4f(0.0, 1.0, 0.0, 1.0), vec4f(1.0, 0.0, 1.0, 0.0), vec4f(0.0, 0.0, 0.0, 0.0),\n" +
        "                               vec4f(0.0, 1.0, 0.0, 1.0), vec4f(1.0, 1.0, 1.0, 1.0), vec4f(1.0, 0.0, 1.0, 0.0));\n" +
        "    let vertex = quad[vi];\n" +
        "    var o: VsOut;\n" +
        "    let screenPos = layerPos + (instPos + vertex.xy * tileSize) * tileScale;\n" +
        "    o.position = frame.projection * vec4f(screenPos, 0.0, 1.0);\n" +
        "    o.texCoords = instUVO + vertex.zw * instUVS;\n" +
        "    o.alpha = instA;\n" +
        "    o.tint = instTint;\n" +
        "    o.layerColor = layerColor;\n" +
        "    return o;\n" +
        "}\n" +
        "@fragment fn fs_main(i: VsOut) -> @location(0) vec4f {\n" +
        "    let t = textureSample(image, imageSampler, i.texCoords);\n" +
        "    let color = vec4f(i.layerColor * i.tint * t.rgb, t.a * i.alpha);\n" +
        "    if (color.a < 0.01) { discard; }\n" +
        "    return color;\n" +
        "}\n"

    /// 組めなかった面の代わりに塗る単色の WGSL（対の GLSL は RenderShader.fallbackFragmentSource と ShaderGen.vertexSource）。
    /// 入口と bind group の並びは ShaderGen.Wgsl.compile の面と同じ（group 0 = 面の値・group 1 = 射影の行列・入口は vs_main・fs_main）で、絵を読まない。
    // WhyNot: ShaderGen.Wgsl で単色の Spec を組んで代わりにしない — 代わりは ShaderGen の出口が壊れた時に塗る物で、同じ出口を通すと一緒に壊れる。
    pub def surfaceFallbackWgsl(): String =
        "struct SgValues { uRectPosX: f32, uRectPosY: f32, uRectSizeX: f32, uRectSizeY: f32, uTime: f32, uAlpha: f32 };\n" +
        "@group(0) @binding(0) var<uniform> sg: SgValues;\n" +
        "struct SgFrame { projection: mat4x4f };\n" +
        "@group(1) @binding(0) var<uniform> sgFrame: SgFrame;\n" +
        ShaderGen.Wgsl.clipFromGlSource() +
        "@vertex fn vs_main(@builtin(vertex_index) vi: u32) -> @builtin(position) vec4f {\n" +
        "    var quad = array<vec2f, 6>(vec2f(0.0, 1.0), vec2f(1.0, 0.0), vec2f(0.0, 0.0), vec2f(0.0, 1.0), vec2f(1.0, 1.0), vec2f(1.0, 0.0));\n" +
        "    let screenPos = vec2f(sg.uRectPosX, sg.uRectPosY) + quad[vi] * vec2f(sg.uRectSizeX, sg.uRectSizeY);\n" +
        "    return sg_clipFromGl(sgFrame.projection * vec4f(screenPos, 0.0, 1.0));\n" +
        "}\n" +
        "@fragment fn fs_main() -> @location(0) vec4f { return vec4f(0.5, 0.2, 0.2, 1.0); }\n"

    /// 3D の場面を描いた texture を 2D の描き先へ貼る WGSL（viewport の全面の三角形 1 枚・貼る矩形は scissor で切る）。入口は vs_main・fs_main。
    /// group 0 = 射影の行列（読まない・2D の行と同じ並びにして付け直さない）・group 1 = 場面の texture と、貼る矩形の左上と大きさ（描き先の画素）。
    /// 出す色は α を掛けた後の値（pipeline の blend が ONE, ONE_MINUS_SRC_ALPHA）。読む texel は GL の Render3d.GlRenderer.blitDesign と同じ選び方（最も近い画素・縦は下から数える）。
    // WhyNot: viewport を貼る矩形にしない — 画面の外へはみ出した場面の矩形は描き先の外の viewport になり、WebGPU はそれを誤りにする。
    // WhyNot: textureSample で読まない — Native の場面は 1 画素ずつ写したいので、sampler の filter を通さず整数の座標で読む。
    // WhyNot: 縦の texel を上から floor で数えない — GL は下の行が先の FBO を下から数えて floor するので、Design の絵を 2:1 に縮めて貼ると
    //   画素の真ん中が texel の境目にちょうど来て、上から数えると 1 つ下の行を読む（後がけの縮んだ奥行きの Pass で絵が 1 行ずれる）。
    pub def sceneWgsl(): String =
        "struct Paste { origin: vec2f, size: vec2f };\n" +
        "@group(1) @binding(0) var sceneImage: texture_2d<f32>;\n" +
        "@group(1) @binding(1) var<uniform> paste: Paste;\n" +
        "@vertex fn vs_main(@builtin(vertex_index) vi: u32) -> @builtin(position) vec4f {\n" +
        "    var corners = array<vec2f, 3>(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));\n" +
        "    return vec4f(corners[vi], 0.0, 1.0);\n" +
        "}\n" +
        "@fragment fn fs_main(@builtin(position) pos: vec4f) -> @location(0) vec4f {\n" +
        "    let dims = vec2f(textureDimensions(sceneImage, 0));\n" +
        "    let rel = pos.xy - paste.origin;\n" +
        "    let fromBottom = vec2i(floor(vec2f(rel.x, paste.size.y - rel.y) * (dims / paste.size)));\n" +
        "    let last = vec2i(dims) - vec2i(1);\n" +
        "    let texel = clamp(vec2i(fromBottom.x, last.y - fromBottom.y), vec2i(0), last);\n" +
        "    return textureLoad(sceneImage, texel, 0);\n" +
        "}\n"

    /// 中間の texture を画面の texture へ写す WGSL（全面の三角形 1 枚）。入口は vs_present・fs_present。group 0 = 中間の texture。
    // WhyNot: textureSample で読まない — 標本と sampler を通すと filter の差が出うる。整数の座標で 1 画素ずつ写す。
    pub def presentWgsl(): String =
        "@group(0) @binding(0) var frameImage: texture_2d<f32>;\n" +
        "@vertex fn vs_present(@builtin(vertex_index) vi: u32) -> @builtin(position) vec4f {\n" +
        "    var corners = array<vec2f, 3>(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));\n" +
        "    return vec4f(corners[vi], 0.0, 1.0);\n" +
        "}\n" +
        "@fragment fn fs_present(@builtin(position) pos: vec4f) -> @location(0) vec4f {\n" +
        "    return textureLoad(frameImage, vec2i(pos.xy), 0);\n" +
        "}\n"
}
