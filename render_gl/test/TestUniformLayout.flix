// TestUniformLayout — WGSL の uniform の struct の欄の表から求めたバイト位置と、表から作った struct の字を固定する。

mod Render3d.TestUniformLayout {
    use Render3d.UniformLayout.{bytesOf, lightFields, lightOffsets, offsetOf, sceneFields, sceneOffsets, structSource}

    /// R3dScene の全部の欄の位置（WGSL の並びの決まり: vec3f の後ろに 4 バイトの欄・pad で 272 まで埋め・mat4 は 64・光の配列は 16 バイト × 点光源 8 本・スポット 2 本）。
    @Test
    def testSceneFieldOffsets(): Unit \ Assert =
        Assert.assertEq(expected =
            ("uAmbient", 0) :: ("uHemisphere", 12) :: ("uEye", 16) :: ("uToonSteps", 28) :: ("uFogColor", 32) :: ("uFogOn", 44) ::
            ("uFogRange", 48) :: ("uPointCount", 56) :: ("uSpotCount", 60) :: ("uSunDir", 64) :: ("uSunShadowOn", 76) :: ("uSunColor", 80) ::
            ("uSunNormalShift", 92) :: ("uSunForward", 96) :: ("uSunBias", 108) :: ("uSunFade", 112) :: ("uSunPcf", 120) :: ("uSunStrength", 124) ::
            ("uZenith", 128) :: ("uCurve", 140) :: ("uHorizon", 144) :: ("uEnvOn", 156) :: ("uGround", 160) :: ("uEnvBoxOn", 172) ::
            ("uEnvBoxMin", 176) :: ("uEnvLevels", 188) :: ("uEnvBoxMax", 192) :: ("uEnvIntensity", 204) :: ("uEnvBoxCenter", 208) :: ("uShadowOn", 220) ::
            ("uDepthRange", 224) :: ("uShadowSpot", 232) :: ("uShadowPcf", 236) :: ("uShadowBias", 240) :: ("uShadowStrength", 244) :: ("uDepthOut", 248) ::
            ("uEnvSrgb", 252) :: ("pad1", 256) :: ("pad2", 260) :: ("pad3", 264) :: ("pad4", 268) :: ("uShadowMatrix", 272) :: ("uSunMatrix", 336) ::
            ("uPointPos", 400) :: ("uPointColor", 528) :: ("uPointRange", 656) :: ("uSpotPos", 784) :: ("uSpotDir", 816) :: ("uSpotColor", 848) ::
            ("uSpotRange", 880) :: ("uSpotCone", 912) :: ("uSkyForward", 944) :: ("uSkyRight", 960) :: ("uSkyUp", 976) ::
            ("uSkySunDir", 992) :: ("uSkySunDisk", 1008) :: ("uSkySunGlow", 1024) :: Nil,
            namedOffsets(sceneFields(), sceneOffsets()))

    /// 表の (WGSL の欄の名前, 位置) の並び。
    def namedOffsets(fields: List[Render3d.UniformLayout.Field[f]], offsets: Map[f, Int32]): List[(String, Int32)] with Order[f], ToString[f] =
        fields |> List.map(field -> { let (key, name, _) = field; (name, offsetOf(offsets, key)) })

    /// R3dScene は 1040 バイト（空の太陽の欄を除くと 992）・R3dLight は 464 バイト（どれも 16 の倍数）。
    @Test
    def testStructBytes(): Unit \ Assert =
        Assert.assertEq(expected = (1040, 992, 464), (bytesOf(sceneFields()), bytesOf(Render3d.UniformLayout.sceneFieldsWithoutSkySun()), bytesOf(lightFields())))

    /// R3dLight の欄の位置: 点光源 8 本の値の後に atlas（128）・bias（144）・1 / unitsPerMeter²（152）・uSunSoftness（156）・PS1 風の値（160）・
    /// 景色の拡散の光の係数（176）・割合（320）・点光源ごとのベイクの値 uBaked（336。array<vec4f, 8> なので 16 バイトの区切りへ寄る）。
    @Test
    def testLightFieldOffsets(): Unit \ Assert =
        Assert.assertEq(expected = ("uPointShadow", 0) :: ("uPointShadowAtlas", 128) :: ("uPointShadowBias", 144) :: ("uInverseUnitsPerMeterSquared", 152) :: ("uSunSoftness", 156) :: ("uPsx", 160) ::
                                   ("uSh", 176) :: ("uSkyContribution", 320) :: ("uBaked", 336) :: Nil,
                        namedOffsets(lightFields(), lightOffsets()))

    /// struct の字は 16 バイトの区切りで改行する（R3dLight の 3 行目は vec2f・f32・f32 が 1 行）。
    @Test
    def testStructSourceBreaksEvery16Bytes(): Unit \ Assert =
        Assert.assertEq(expected = "struct R3dLight {\n    uPointShadow: array<vec4f, 8>,\n    uPointShadowAtlas: vec4f,\n" +
                                   "    uPointShadowBias: vec2f, uInverseUnitsPerMeterSquared: f32, uSunSoftness: f32,\n    uPsx: vec4f,\n    uSh: array<vec4f, 9>,\n    uSkyContribution: f32, uBaked: array<vec4f, 8>,\n};\n",
                        structSource("R3dLight", lightFields()))
}
