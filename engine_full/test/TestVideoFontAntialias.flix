// CPU の動画が project.json の `antialias` を読む事（字の二値・Pass の中の字・コマの鍵）。
mod TestVideoFontAntialias {
    import java.awt.image.BufferedImage
    import java.lang.System
    import java.io.File
    import java.nio.file.Files
    import java.nio.file.Paths
    import javax.imageio.ImageIO

    def ttf(): String = "../render_gl/test/assets/fonts/KaiseiTokumin-Regular.ttf"

    def writeProject(antialias: Bool): Unit \ IO =
        let font = "{\"name\": \"default\", \"path\": \"${ttf()}\", \"fontSize\": 32.0, \"antialias\": ${antialias}}";
        discard Files.writeString(Paths.get("project.json"),
            "{\"title\": \"t\", \"designWidth\": 64, \"designHeight\": 48, \"windowWidth\": 64, \"windowHeight\": 48,"
            + " \"clearColor\": {\"r\": 0.0, \"g\": 0.0, \"b\": 0.0}, \"maxDeltaTime\": 0.1,"
            + " \"textures\": [], \"fonts\": [${font}], \"sounds\": []}")

    /// 白い "Ag" を CPU で 1 コマ撮り、書き出し先を返す。inPass = 字を Pass に描いて本編へ貼る。
    def shoot(name: String, antialias: Bool, inPass: Bool, paint: VideoOut.PaintRange): String \ IO =
        writeProject(antialias);
        let atlas = HeadlessFont.buildUiAtlas(ttf(), ttf());
        let out = "build/test/video-antialias/${name}";
        let cfg = { design = { x = 64.0, y = 48.0 }, scale = 1, background = { r = 0.0, g = 0.0, b = 0.0 },
                    fontTtf = ttf(), fontAtlas = atlas, outDir = out, frameW = 64, frameH = 48 | HeadlessRender.defaults() };
        let ink = { at = { x = 4.0, y = 4.0 }, item = Render.textTinted("Ag", atlas, 23.0, { r = 1.0, g = 1.0, b = 1.0 }, 0) };
        let shown = if (inPass) { at = { x = 32.0, y = 24.0 }, item = Render.sprite("words", 0) } else ink;
        let video = { outDir = out, fps = 30, soft = cfg, softFonts = _ -> atlas, extraFonts = Map.empty(), images = Nil,
                      scene = _ -> _ -> shown :: Nil, wanted = _ -> true, bakeSurfaces = false, encoders = Nil };
        let settings = { gpu = GpuShot.Mode.Off, paint = paint, ffmpeg = "ffmpeg", gl = None, png = VideoOut.PngPainter.Soft };
        let words = { name = "words", clear = RenderTarget.LoadOp.Clear({ r = 0.0, g = 0.0, b = 0.0 }), items = ink :: Nil };
        discard if (inPass) VideoOut.writeFramesWithPasses(settings, video, _ -> _ -> Render.passPlan(words :: Nil), 0 :: Nil)
                else VideoOut.writeFrames(settings, video, 0 :: Nil);
        discard new File("project.json").delete();
        out

    def colorsOf(out: String): Int32 \ IO =
        let img: BufferedImage = ImageIO.read(new File("${out}/f0000.png"));
        List.range(0, 48) |> List.flatMap(y -> List.range(0, 64) |> List.map(x -> img.getRGB(x, y))) |> List.toSet |> Set.size

    /// 塗らずにコマの鍵だけを作る。
    // WhyNot: エンジンの指紋を差し込まないと鍵は作れない（試験の作業場には指紋の元が無く、鍵の行が `-` になる）。塗らないので描画キャッシュには何も入らない。
    def keyOf(antialias: Bool): String \ IO =
        discard System.setProperty("fge.renderCache.engine", "test");
        let out = shoot("key", antialias, false, VideoOut.PaintRange.Nothing);
        discard System.clearProperty("fge.renderCache.engine");
        String.trim(Files.readString(Paths.get("${out}/drawhash.txt")))

    @Test
    def testHardFontVideoFrameIsBinary(): Unit \ {Assert, IO} =
        let smooth = colorsOf(shoot("smooth", true, false, VideoOut.PaintRange.All));
        let hard = colorsOf(shoot("hard", false, false, VideoOut.PaintRange.All));
        Assert.assertEq(expected = (true, 2), (smooth > 2, hard))

    /// ならす指定から false に変えると鍵が変わり、前に塗った PNG を使い回さない。
    @Test
    def testAntialiasSettingChangesTheFrameKey(): Unit \ {Assert, IO} =
        let smooth = keyOf(true);
        let hard = keyOf(false);
        Assert.assertEq(expected = (false, false), (smooth == hard, String.endsWith({ suffix = "-" }, hard)))

    /// Pass の中の字も同じ指定で塗る。
    @Test
    def testHardFontInsideAPassIsBinary(): Unit \ {Assert, IO} =
        let smooth = colorsOf(shoot("pass-smooth", true, true, VideoOut.PaintRange.All));
        let hard = colorsOf(shoot("pass-hard", false, true, VideoOut.PaintRange.All));
        Assert.assertEq(expected = (true, 2), (smooth > 2, hard))
}
