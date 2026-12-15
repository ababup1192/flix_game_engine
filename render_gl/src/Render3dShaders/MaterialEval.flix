mod Render3dShaders.MaterialEval {
    // Height in normal alpha. Derivatives are taken before any per-pixel branches.
    pub def parallaxUv(): String =
        "var pomUv = vUv;\n" +
        "var pomBlocked = 0.0; var pomIndex = -1;\n" +
        "if (r3dDraw.uHeightDepth > 0.0) {\n" +
        "    let dx = dpdx(vUv);\n" +
        "    let dy = dpdy(vUv);\n" +
        "    let px = dpdx(vWorld);\n" +
        "    let py = dpdy(vWorld);\n" +
        "    let n0 = normalize(vNormal);\n" +
        "    let vx = r3d.uEye.xyz - vWorld;\n" +
        "    let viewDir = vx / max(length(vx), 0.0001);\n" +
        "    let facing = dot(n0, viewDir);\n" +
        "    let fade = (1.0 - smoothstep(12.0, 24.0, length(vx))) * smoothstep(0.025, 0.115, facing);\n" +
        "    let det = dot(px, cross(py, n0));\n" +
        "    if (fade > 0.0 && abs(det) > 1e-12) {\n" +
        "        let du = cross(py,n0) / det;\n" +
        "        let dv = cross(n0,px) / det;\n" +
        "        let slope = (dx * dot(du,viewDir) + dy * dot(dv,viewDir)) / max(facing,0.10);\n" +
        "        let ray = slope * (fade * r3dDraw.uHeightDepth);\n" +
        "        let count = i32(8.0 + fade * 24.0);\n" +
        "        let stepZ = 1.0 / f32(count);\n" +
        "        var last = 1.0 - textureSampleGrad(uNormalMap,uNormalMapSampler,vUv,dx,dy).a;\n" +
        "        var hit = 1.0;\n" +
        "        for (var j = 1; j <= count; j++) {\n" +
        "            let z = f32(j) * stepZ;\n" +
        "            let gap = 1.0 - textureSampleGrad(uNormalMap,uNormalMapSampler,vUv - ray*z,dx,dy).a - z;\n" +
        "            if (gap <= 0.0) {\n" +
        "                hit = z - stepZ * clamp(-gap / max(last-gap,0.00001),0.0,1.0);\n" +
        "                break;\n" +
        "            }\n" +
        "            last = gap;\n" +
        "        }\n" +
        "        pomUv = vUv - ray*hit;\n" +
        "        // Approximate local occlusion using the dominant front-facing light.\n" +
        "        let nearFade = fade * (1.0 - smoothstep(6.0,14.0,length(vx)));\n" +
        "        if (nearFade > 0.0 && hit > 0.02) {\n" +
        LightModel3d.Codegen.wgslPomLightSelection() +
        "            let nl = dot(l,n0);\n" +
        "            if (nl > 0.0) {\n" +
        "                let lr = (dx * dot(du,l) + dy * dot(dv,l)) * fade * r3dDraw.uHeightDepth / max(nl,0.1);\n" +
        "                var occ = 0.0;\n" +
        "                for (var k=1; k<=12; k++) {\n" +
        "                    let rise = hit*f32(k)/12.0;\n" +
        "                    let h = textureSampleGrad(uNormalMap,uNormalMapSampler,pomUv + lr*rise,dx,dy).a;\n" +
        "                    occ = max(occ, smoothstep(0.025,0.15,h + hit - rise - 1.0));\n" +
        "                }\n" +
        "                pomBlocked = occ * nearFade * smoothstep(0.0,0.13,nl);\n" +
        "            }\n" +
        "        }\n" +
        "    }\n" +
        "}"

    /// 材質の部品の materialEval を呼び、albedo・emission（metallicRoughness なら metalRough も）を局所の値に置く文（GLSL は out の引数・WGSL は struct を返す）。
    /// metalRough の成分の数は ShaderGen.metalRoughWidth（materialOcclusion なら 3 = z が材質の AO）。
    // WhyNot: 木の call で書かない — ShaderGen の部品の materialEval は GLSL では out の引数で返し、WGSL では struct を返すので、1 つの呼び方の形にならない。
    /// opaqueCopy = 写しを読む材質（materialEval の引数に sg_frag・sg_bend・sg_view が増える。copyArgumentStatements が先に置く）。
    pub def materialEval(pom: Bool, metallicRoughness: Bool, materialOcclusion: Bool, opaqueCopy: Bool, bumpField: Bool): ShaderAst.Statement =
        let head = "vec4 albedo;\nvec3 emission;\n" + (if (bumpField) "float bumpHeight;\n" else "");
        let extra = (if (opaqueCopy) ", sg_frag, sg_bend, sg_view" else "");
        let args = (if (bumpField) ", bumpHeight" else "") + extra;
        let wgslHead = "let material = materialEval(" + (if(pom) "pomUv" else "vUv") + ", vWorld, vNormal, vColor" + extra + ");\nlet albedo = material.albedo;\nlet emission = material.emission;" + (if (bumpField) "\nlet bumpHeight = material.bumpHeight;" else "");
        if (metallicRoughness) ShaderAst.rawStatement(head + "vec${ShaderGen.metalRoughWidth(materialOcclusion)} metalRough;\nmaterialEval(albedo, emission, metalRough" + args + ");", wgslHead + "\nlet metalRough = material.metalRough;")
        else ShaderAst.rawStatement(head + "materialEval(albedo, emission" + args + ");", wgslHead)
}
