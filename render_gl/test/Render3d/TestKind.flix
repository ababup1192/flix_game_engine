// テストだけは名前で一部のフラグを差し替えられるよう、レコードとの変換をここにまとめる。
pub mod Render3d.TestKind {
    pub type alias Fields = { skinned = Bool, uv = Bool, normalMap = Bool, lightmap = Bool, blend = Bool, doubleSided = Bool, coverage = Bool,
                                   metallicRoughness = Bool, screenAoOnBlend = Bool, materialOcclusion = Bool, wind = Bool, normalLayers = Bool, opaqueCopy = Bool, screenReflections = Bool, thinSheet = Bool, transmissionFresnel = Bool, clearcoat = Bool, bumpField = Bool, vertexTint = Bool, variant = Render3d.ProgramKey.ShaderVariant }

    pub def pack(m: Fields): Render3d.ProgramKey.ProgramKind =
        Render3d.ProgramKey.makeKind(m#skinned, m#uv, m#normalMap,
                                     m#lightmap, m#blend, m#doubleSided,
                                     m#coverage, m#metallicRoughness, m#screenAoOnBlend,
                                     m#materialOcclusion, m#wind, m#normalLayers,
                                     m#opaqueCopy, m#screenReflections, m#thinSheet,
                                     m#transmissionFresnel, m#clearcoat, m#bumpField,
                                     m#vertexTint, m#variant)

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
                    524288 :: 4194304 :: 8388608 :: 1048576 :: Nil;
        List.forEach(mask -> {
            let input = { skinned = mask == 1, uv = mask == 2, normalMap = mask == 4,
                          lightmap = mask == 8, blend = mask == 16, doubleSided = mask == 32,
                          coverage = mask == 64, metallicRoughness = mask == 128, screenAoOnBlend = mask == 8192,
                          materialOcclusion = mask == 16384, wind = mask == 32768, normalLayers = mask == 65536,
                          opaqueCopy = mask == 131072, screenReflections = mask == 262144, thinSheet = mask == 16777216,
                          transmissionFresnel = mask == 524288, clearcoat = mask == 4194304, bumpField = mask == 8388608,
                          vertexTint = mask == 1048576, variant = variant };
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
}
