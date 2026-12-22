// 3D の材質が Pass（レンダーターゲット）の絵を名前で読む時、コマごとの中身と上下の向きがそのまま面に出る事を PC の Dawn で固定する。
// 組まずに通すのは、Dawn のネイティブを配っていない機種と adapter が無い機械だけ（GL へ落ちた時。`[pass-in-material-dawn] SKIP:` の行を出す）。
// WhyNot: mod TestGpuOffscreenPassMaterialDawn にしない — どちらの描き手で開いたかを、GpuOffscreen の中の pub でない enum で見る。
mod GpuOffscreen.TestGpuOffscreenPassMaterialDawn {
    use GpuOffscreen.SessionData
    use ShaderDoc.{Axis, Field, FilterMode, Out, Shade, TexChan}

    def side(): Int32 = 16

    def config(): GameEngine.EngineConfig =
        { rootDir = ".", glyphs = "auto", designWidth = side(), designHeight = side(), windowWidth = side(), windowHeight = side(), title = "pass-in-material",
          textureManifest = Nil, fontManifest = Nil, soundManifest = Nil, clearColor = Color.rgb(0.0, 0.0, 0.0), maxDeltaTime = 0.1,
          scene3dTextureBudgetMB = GameEngine.defaultScene3dTextureBudgetMB(),
          scene3dTextureBudgetCount = GameEngine.defaultScene3dTextureBudgetCount() }

    /// 画面を覆う四角。uv は絵の左上が (0, 0)（Mesh3d.withUvs の決まり）で、絵の上が面の上に来る。
    def board(): Mesh3d.Mesh3d =
        let corner = (x, y) -> Vec3.v3(x, y, 10.0);
        let plain = Mesh3d.fromPolygons({ points = corner(-8.0, -8.0) :: corner(-8.0, 8.0) :: corner(8.0, 8.0) :: corner(8.0, -8.0) :: Nil,
                                          color = Color.rgb(1.0, 1.0, 1.0) } :: Nil);
        let positions = Mesh3d.positions(plain);
        let uvs = Vector.range(0, Vector.length(positions) / 3) |> Vector.flatMap(i ->
            Vector#{(Vector.get(3 * i, positions) + 8.0) / 16.0, (8.0 - Vector.get(3 * i + 1, positions)) / 16.0});
        match Mesh3d.withUvs(uvs, plain) {
            case Ok(m)  => m
            case Err(e) => bug!(e)
        }

    /// 光を受けず、Pass の絵 name の色をそのまま出す材質。
    def material(name: String): Scene3d.Material3d =
        let read = chan -> Field.At({ u = Field.Uv({ axis = Axis.U }), v = Field.Uv({ axis = Axis.V }),
                                      of = Field.Sampler({ filter = FilterMode.Nearest, of = Field.Tex({ name = name, chan = chan }) }) });
        Scene3d.material({ name = "screen", cycleRate = 0.0, bindings = Nil,
                           out = Out.Fill({ shade = Shade.Rgb({ r = read(TexChan.R), g = read(TexChan.G), b = read(TexChan.B) }), alpha = Field.Const(1.0) }) })

    /// 上半分 top・下半分 bottom の Pass（一辺 passSide テクセル）を描いてから、それを貼った四角を画面へ描く。
    def drawFrame(name: String, passSide: Int32, top: Color, bottom: Color): Unit \ {RenderTarget.Target, Platform.Draw2d, Platform.Draw3d} =
        let half = (y, color) -> Rect.toDrawable(Rect.make({ x = 16.0, y = 8.0 }, color), { x = 0.0, y = y });
        let camera = { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 1.0, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        let quad = Scene3d.meshInstance(board(), Mat4.identity()) |> Scene3d.withMaterial(material(name));
        let scene = { instances = quad :: Nil | Scene3d.scene(camera, { x = 16.0, y = 16.0 }) };
        RenderTarget.Target.beginTarget({ name = name, width = passSide, height = passSide, format = RenderTarget.Format.Rgba8Unorm,
                                          clear = RenderTarget.LoadOp.ClearTransparent, samples = 1 });
        Platform.Draw2d.renderCommands(half(0.0, top) :: half(8.0, bottom) :: Nil, Nil, Nil, Nil);
        RenderTarget.Target.endTarget();
        Platform.Draw3d.drawScene3d({ at = Vec2.zero(), clip = None, scene = scene });
        Platform.Draw2d.renderCommands(Nil, Nil, Nil, Nil)

    /// 赤・青のコマ → 緑・白のコマ → Pass の大きさを倍にした青・赤のコマの順に描き、コマごとの (上の画素, 下の画素) を読む。WebGPU で開けなければ None。
    def shownIn(name: String): Option[List[(String, String)]] \ IO =
        match GpuOffscreen.open(LwjglEnv.Backend.WebGpu, { config = config(), scale = 1 }) {
            case Ok(SessionData.WebGpu(w)) =>
                let session = SessionData.WebGpu(w);
                let shoot = (passSide, top, bottom) -> {
                    GpuOffscreen.handle(session, () -> drawFrame(name, passSide, top, bottom));
                    let image = GpuOffscreen.readImage(session);
                    (rgbOf(image.getRGB(8, 4)), rgbOf(image.getRGB(8, 12)))
                };
                let first = shoot(side(), Color.rgb(1.0, 0.0, 0.0), Color.rgb(0.0, 0.0, 1.0));
                let second = shoot(side(), Color.rgb(0.0, 1.0, 0.0), Color.rgb(1.0, 1.0, 1.0));
                let resized = shoot(2 * side(), Color.rgb(0.0, 0.0, 1.0), Color.rgb(1.0, 0.0, 0.0));
                GpuOffscreen.close(session);
                Some(first :: second :: resized :: Nil)
            case Ok(other) =>
                GpuOffscreen.close(other);
                None
            case Err(_) => None
        }

    /// 画素の色を "r,g,b"（0〜255）で書く。
    def rgbOf(argb: Int32): String =
        let byte = shift -> Int32.bitwiseAnd(Int32.rightShift(argb, shift), 0xFF);
        "${byte(16)},${byte(8)},${byte(0)}"

    def assertFollowsPass(name: String): Unit \ {Assert, IO} =
        match shownIn(name) {
            case None =>
                println("[pass-in-material-dawn] SKIP: WebGPU で開かない（GL へ落ちたか、どちらも開かない）");
                Assert.assertEq(expected = 0, 0)
            case Some(shown) =>
                Assert.assertEq(expected = ("255,0,0", "0,0,255") :: ("0,255,0", "255,255,255") :: ("0,0,255", "255,0,0") :: Nil, shown)
        }

    @Test
    def testMaterialFollowsAnOrdinaryPass(): Unit \ {Assert, IO} = assertFollowsPass("board")

    @Test
    def testMaterialFollowsAWaterPass(): Unit \ {Assert, IO} = assertFollowsPass("water3d_board")
}
