// テストだけは名前で一部のフラグを差し替えられるよう、レコードとの変換をここにまとめる。
pub mod Render3d.TestKind {
    use Render3d.ProgramKey.{SkinnedFlag, UvFlag, NormalMapFlag, LightmapFlag, BlendFlag}
    use Render3d.ProgramKey.{DoubleSidedFlag, CoverageFlag, MetallicRoughnessFlag, ScreenAoOnBlendFlag, MaterialOcclusionFlag}
    use Render3d.ProgramKey.{WindFlag, NormalLayersFlag, OpaqueCopyFlag, ScreenReflectionsFlag, ThinSheetFlag}
    use Render3d.ProgramKey.{TransmissionFresnelFlag, ClearcoatFlag, BumpFieldFlag, VertexTintFlag}
    pub type alias Fields = { skinned = Bool, uv = Bool, normalMap = Bool, lightmap = Bool, blend = Bool, doubleSided = Bool, coverage = Bool,
                                   metallicRoughness = Bool, screenAoOnBlend = Bool, materialOcclusion = Bool, wind = Bool, normalLayers = Bool, opaqueCopy = Bool, screenReflections = Bool, thinSheet = Bool, transmissionFresnel = Bool, clearcoat = Bool, bumpField = Bool, vertexTint = Bool, variant = Render3d.ProgramKey.ShaderVariant }

    pub def pack(m: Fields): Render3d.ProgramKey.ProgramKind =
        Render3d.ProgramKey.makeKind(
            if (m#skinned) SkinnedFlag.On else SkinnedFlag.Off,
            if (m#uv) UvFlag.On else UvFlag.Off,
            if (m#normalMap) NormalMapFlag.On else NormalMapFlag.Off,
            if (m#lightmap) LightmapFlag.On else LightmapFlag.Off,
            if (m#blend) BlendFlag.On else BlendFlag.Off,
            if (m#doubleSided) DoubleSidedFlag.On else DoubleSidedFlag.Off,
            if (m#coverage) CoverageFlag.On else CoverageFlag.Off,
            if (m#metallicRoughness) MetallicRoughnessFlag.On else MetallicRoughnessFlag.Off,
            if (m#screenAoOnBlend) ScreenAoOnBlendFlag.On else ScreenAoOnBlendFlag.Off,
            if (m#materialOcclusion) MaterialOcclusionFlag.On else MaterialOcclusionFlag.Off,
            if (m#wind) WindFlag.On else WindFlag.Off,
            if (m#normalLayers) NormalLayersFlag.On else NormalLayersFlag.Off,
            if (m#opaqueCopy) OpaqueCopyFlag.On else OpaqueCopyFlag.Off,
            if (m#screenReflections) ScreenReflectionsFlag.On else ScreenReflectionsFlag.Off,
            if (m#thinSheet) ThinSheetFlag.On else ThinSheetFlag.Off,
            if (m#transmissionFresnel) TransmissionFresnelFlag.On else TransmissionFresnelFlag.Off,
            if (m#clearcoat) ClearcoatFlag.On else ClearcoatFlag.Off,
            if (m#bumpField) BumpFieldFlag.On else BumpFieldFlag.Off,
            if (m#vertexTint) VertexTintFlag.On else VertexTintFlag.Off,
            m#variant)

    pub def unpack(k: Render3d.ProgramKey.ProgramKind): Fields =
        { skinned = Render3d.ProgramKey.skinnedOfKind(k), uv = Render3d.ProgramKey.uvOfKind(k),
          normalMap = Render3d.ProgramKey.normalMapOfKind(k), lightmap = Render3d.ProgramKey.lightmapOfKind(k),
          blend = Render3d.ProgramKey.blendOfKind(k), doubleSided = Render3d.ProgramKey.doubleSidedOfKind(k),
          coverage = Render3d.ProgramKey.coverageOfKind(k), metallicRoughness = Render3d.ProgramKey.metallicRoughnessOfKind(k),
          screenAoOnBlend = Render3d.ProgramKey.screenAoOnBlendOfKind(k), materialOcclusion = Render3d.ProgramKey.materialOcclusionOfKind(k),
          wind = Render3d.ProgramKey.windOfKind(k), normalLayers = Render3d.ProgramKey.normalLayersOfKind(k),
          opaqueCopy = Render3d.ProgramKey.opaqueCopyOfKind(k), screenReflections = Render3d.ProgramKey.screenReflectionsOfKind(k),
          thinSheet = Render3d.ProgramKey.thinSheetOfKind(k), transmissionFresnel = Render3d.ProgramKey.transmissionFresnelOfKind(k),
          clearcoat = Render3d.ProgramKey.clearcoatOfKind(k), bumpField = Render3d.ProgramKey.bumpFieldOfKind(k),
          vertexTint = Render3d.ProgramKey.vertexTintOfKind(k), variant = Render3d.ProgramKey.variantOfKind(k) }

    /// 旧キーの各ビットを単独で立て、生成と読み取りの両方で他の欄に混ざらないことを確かめる。
    @Test
    def testKindFlagLayout(): Unit \ Assert =
        let variant = Render3d.ProgramKey.defaultShaderVariant();
        let masks = 0 :: 1 :: 2 :: 4 :: 8 :: 16 :: 32 :: 64 ::
                    128 :: 8192 :: 16384 :: 32768 :: 65536 :: 131072 :: 262144 :: 16777216 ::
                    524288 :: 4194304 :: 8388608 :: 1048576 :: 31449343 :: Nil;
        let allVariantBits = Render3d.ProgramKey.flagRows() |> List.foldLeft((acc, row) -> acc + row#kindCodeBit, 0);
        List.forEach(mask -> {
            Assert.assertEq(expected = 0, Int32.bitwiseAnd(mask, allVariantBits));
            let input = { skinned = Int32.bitwiseAnd(mask, 1) != 0, uv = Int32.bitwiseAnd(mask, 2) != 0, normalMap = Int32.bitwiseAnd(mask, 4) != 0,
                          lightmap = Int32.bitwiseAnd(mask, 8) != 0, blend = Int32.bitwiseAnd(mask, 16) != 0, doubleSided = Int32.bitwiseAnd(mask, 32) != 0,
                          coverage = Int32.bitwiseAnd(mask, 64) != 0, metallicRoughness = Int32.bitwiseAnd(mask, 128) != 0, screenAoOnBlend = Int32.bitwiseAnd(mask, 8192) != 0,
                          materialOcclusion = Int32.bitwiseAnd(mask, 16384) != 0, wind = Int32.bitwiseAnd(mask, 32768) != 0, normalLayers = Int32.bitwiseAnd(mask, 65536) != 0,
                          opaqueCopy = Int32.bitwiseAnd(mask, 131072) != 0, screenReflections = Int32.bitwiseAnd(mask, 262144) != 0, thinSheet = Int32.bitwiseAnd(mask, 16777216) != 0,
                          transmissionFresnel = Int32.bitwiseAnd(mask, 524288) != 0, clearcoat = Int32.bitwiseAnd(mask, 4194304) != 0, bumpField = Int32.bitwiseAnd(mask, 8388608) != 0,
                          vertexTint = Int32.bitwiseAnd(mask, 1048576) != 0, variant = variant };
            let k = pack(input);
            Assert.assertEq(expected = mask, Render3d.ProgramKey.codeOfKind(k));
            let decoded = unpack(k);
            Assert.assertEq(expected = true, decoded#skinned == input#skinned and decoded#uv == input#uv and
                              decoded#normalMap == input#normalMap and decoded#lightmap == input#lightmap and
                              decoded#blend == input#blend and decoded#doubleSided == input#doubleSided and
                              decoded#coverage == input#coverage and decoded#metallicRoughness == input#metallicRoughness and
                              decoded#screenAoOnBlend == input#screenAoOnBlend and decoded#materialOcclusion == input#materialOcclusion and
                              decoded#wind == input#wind and decoded#normalLayers == input#normalLayers and
                              decoded#opaqueCopy == input#opaqueCopy and decoded#screenReflections == input#screenReflections and
                              decoded#thinSheet == input#thinSheet and decoded#transmissionFresnel == input#transmissionFresnel and
                              decoded#clearcoat == input#clearcoat and decoded#bumpField == input#bumpField and
                              decoded#vertexTint == input#vertexTint)
        }, masks)

    @Test
    def testVariantBitLayout(): Unit \ Assert =
        let combinations = Render3d.ProgramKey.flagRows() |> List.foldLeft((sets, row) ->
            List.append(sets, List.map(fs -> Set.insert(row#flag, fs), sets)), Set.empty() :: Nil);
        let codes = combinations |> List.map(fs -> Render3d.ProgramKey.kindCodeBitsOf(Render3d.ProgramKey.variantOf(fs)));
        Assert.assertEq(expected = List.length(combinations), Set.size(List.toSet(codes)));
        List.forEach(fs -> {
            let v = Render3d.ProgramKey.variantOf(fs);
            let expectedBits = Render3d.ProgramKey.rowsOf(v) |> List.foldLeft((acc, row) -> acc + row#kindCodeBit, 0);
            Assert.assertEq(expected = expectedBits, Render3d.ProgramKey.kindCodeBitsOf(v))
        }, combinations)
}
