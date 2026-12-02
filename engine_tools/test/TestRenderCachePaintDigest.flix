// PaintDigest.paintDigestOf: 描き出しのキャッシュの鍵に入るエンジンの指紋は、塗る道（engine と engine_tools のソース）だけで決まる。
mod TestRenderCachePaintDigest {
    use RenderCache.Internal.PaintDigest


    def bytesOf(text: String): Array[Int8, Static] \ IO = text.getBytes("UTF-8")

    def bundle(world: String, raster: String): List[(String, Array[Int8, Static])] \ IO =
        ("src/engine/core/Color.flix", bytesOf("color"))
            :: ("src/engine_tools/SoftRaster.flix", bytesOf(raster))
            :: ("src/engine_world/Scene.flix", bytesOf(world))
            :: ("src/render_gl/Gl.flix", bytesOf("gl"))
            :: Nil

    /// engine_world や render_gl を直しても指紋は変わらない（全場面が塗り直しにならない）。
    @Test
    def testEngineWorldChangeKeepsDigest(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = PaintDigest.paintDigestOf(bundle("a", "r")), PaintDigest.paintDigestOf(bundle("b", "r")))

    /// engine_tools の SoftRaster を直したら指紋が変わる。
    @Test
    def testSoftRasterChangeChangesDigest(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = PaintDigest.paintDigestOf(bundle("a", "r")), PaintDigest.paintDigestOf(bundle("a", "r2")))

    /// engine の中身を直したら指紋が変わる。
    @Test
    def testEngineChangeChangesDigest(): Unit \ {Assert, IO} =
        let changed = ("src/engine/core/Color.flix", bytesOf("color2")) :: List.drop(1, bundle("a", "r"));
        Assert.assertNeq(unexpected = PaintDigest.paintDigestOf(bundle("a", "r")), PaintDigest.paintDigestOf(changed))

    /// 並びが違っても指紋は同じ。
    @Test
    def testOrderDoesNotMatter(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = PaintDigest.paintDigestOf(bundle("a", "r")), PaintDigest.paintDigestOf(List.reverse(bundle("a", "r"))))

    def tomlOf(version: String, gl: String, stb: String): String =
        "[package]\nversion = \"${version}\"\n\n[mvn-dependencies]\n\"org.lwjgl:lwjgl-stb\" = \"${stb}\"\n\n[jar-dependencies]\n\"${gl}\" = \"url:x\"\n"

    def withToml(toml: String): List[(String, Array[Int8, Static])] \ IO =
        ("flix.toml", bytesOf(toml)) :: bundle("a", "r")

    /// 版の字と GL の jar の鍵だけが違う flix.toml では指紋が変わらない。
    @Test
    def testTomlVersionAndGlJarKeepDigest(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = PaintDigest.paintDigestOf(withToml(tomlOf("1", "fge-gl-a.jar", "3.4.1"))),
                        PaintDigest.paintDigestOf(withToml(tomlOf("2", "fge-gl-b.jar", "3.4.1"))))

    /// 画像を読むネイティブ（mvn-dependencies）の版が違えば指紋が変わる。
    @Test
    def testTomlNativeVersionChangesDigest(): Unit \ {Assert, IO} =
        Assert.assertNeq(unexpected = PaintDigest.paintDigestOf(withToml(tomlOf("1", "fge-gl-a.jar", "3.4.1"))),
                         PaintDigest.paintDigestOf(withToml(tomlOf("1", "fge-gl-a.jar", "3.5.0"))))
}
