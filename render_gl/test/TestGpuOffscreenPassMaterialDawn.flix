// 3D の材質が Pass（レンダーターゲット）の絵を名前で読む時、コマごとの中身と上下の向きがそのまま面に出る事を PC の Dawn で固定する。
// 組まずに通すのは、Dawn のネイティブを配っていない機種と adapter が無い機械だけ（GL へ落ちた時。`[pass-in-material-dawn] SKIP:` の行を出す）。
// WhyNot: mod TestGpuOffscreenPassMaterialDawn にしない — どちらの描き手で開いたかを、GpuOffscreen の中の pub でない enum で見る。
mod GpuOffscreen.TestGpuOffscreenPassMaterialDawn {
    import java.io.ByteArrayOutputStream
    import java.io.PrintStream
    import java.lang.System
    use GpuOffscreen.SessionData
    use ShaderDoc.{Axis, Field, FilterMode, Out, Shade, TexChan}

    def side(): Int32 = 16

    def config(): GameEngine.EngineConfig =
        { rootDir = ".", glyphs = "auto", designWidth = side(), designHeight = side(), windowWidth = side(), windowHeight = side(), title = "pass-in-material",
          textureManifest = Nil, fontManifest = Nil, soundManifest = Nil, clearColor = Color.rgb(0.0, 0.0, 0.0), maxDeltaTime = 0.1,
          scene3dTextureBudgetMB = GameEngine.defaultScene3dTextureBudgetMB(),
          scene3dTextureBudgetCount = GameEngine.defaultScene3dTextureBudgetCount() }

    /// WebGPU の session を開いて f に渡す。開けなければ None。
    def onWebGpu(f: GpuOffscreen.Session -> a \ IO): Option[a] \ IO =
        match GpuOffscreen.open(LwjglEnv.Backend.WebGpu, { config = config(), scale = 1 }) {
            case Ok(SessionData.WebGpu(w)) =>
                let session = SessionData.WebGpu(w);
                let answer = f(session);
                GpuOffscreen.close(session);
                Some(answer)
            case Ok(other) =>
                GpuOffscreen.close(other);
                None
            case Err(_) => None
        }

    def camera(): Camera3d.Camera3d =
        { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 1.0, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 }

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
        let quad = Scene3d.meshInstance(board(), Mat4.identity()) |> Scene3d.withMaterial(material(name));
        let scene = { instances = quad :: Nil | Scene3d.scene(camera(), { x = 16.0, y = 16.0 }) };
        RenderTarget.Target.beginTarget({ name = name, width = passSide, height = passSide, format = RenderTarget.Format.Rgba8Unorm,
                                          clear = RenderTarget.LoadOp.ClearTransparent, samples = 1 });
        Platform.Draw2d.renderCommands(half(0.0, top) :: half(8.0, bottom) :: Nil, Nil, Nil, Nil);
        RenderTarget.Target.endTarget();
        Platform.Draw3d.drawScene3d({ at = Vec2.zero(), clip = None, scene = scene });
        Platform.Draw2d.renderCommands(Nil, Nil, Nil, Nil)

    /// 赤・青のコマ → 緑・白のコマ → Pass の大きさを倍にした青・赤のコマの順に描き、コマごとの (上の画素, 下の画素) を読む。WebGPU で開けなければ None。
    def shownIn(name: String): Option[List[(String, String)]] \ IO =
        onWebGpu(session -> {
            let shoot = (passSide, top, bottom) -> {
                GpuOffscreen.handle(session, () -> drawFrame(name, passSide, top, bottom));
                let image = GpuOffscreen.readImage(session);
                (rgbOf(image.getRGB(8, 4)), rgbOf(image.getRGB(8, 12)))
            };
            let first = shoot(side(), Color.rgb(1.0, 0.0, 0.0), Color.rgb(0.0, 0.0, 1.0));
            let second = shoot(side(), Color.rgb(0.0, 1.0, 0.0), Color.rgb(1.0, 1.0, 1.0));
            let resized = shoot(2 * side(), Color.rgb(0.0, 0.0, 1.0), Color.rgb(1.0, 0.0, 0.0));
            first :: second :: resized :: Nil
        })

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

    /// 奥の白い壁を斜めの太陽で照らし、画面の外に立てた板（Pass の絵 "board"・塗りは opaque なら全面、でなければ透明）の影を壁の真ん中に落とす。
    def drawShadowFrame(opaque: Bool): Unit \ {RenderTarget.Target, Platform.Draw2d, Platform.Draw3d} =
        let light = { shadow = Some({ distance = 20.0 | Scene3d.directionalShadow() }) | Scene3d.directionalLight(Vec3.v3(1.0, 0.0, 1.0)) };
        let base = Scene3d.scene(camera(), { x = 16.0, y = 16.0 });
        let caster = Scene3d.billboard("board", { position = Vec2.zero(), size = { x = 16.0, y = 16.0 } }, Vec3.v3(-4.0, -1.5, 6.0), { x = 3.0, y = 3.0 })
            |> Scene3d.withCastShadows(true);
        let scene = { instances = Scene3d.meshInstance(board(), Mat4.identity()) :: Nil, billboards = caster :: Nil, directionalLight = Some(light),
                      environment = { ambient = Color.rgb(0.1, 0.1, 0.1) | base#environment } | base };
        RenderTarget.Target.beginTarget({ name = "board", width = side(), height = side(), format = RenderTarget.Format.Rgba8Unorm,
                                          clear = RenderTarget.LoadOp.ClearTransparent, samples = 1 });
        Platform.Draw2d.renderCommands(if (opaque) Rect.toDrawable(Rect.make({ x = 16.0, y = 16.0 }, Color.rgb(1.0, 1.0, 1.0)), Vec2.zero()) :: Nil else Nil, Nil, Nil, Nil);
        RenderTarget.Target.endTarget();
        Platform.Draw3d.drawScene3d({ at = Vec2.zero(), clip = None, scene = scene });
        Platform.Draw2d.renderCommands(Nil, Nil, Nil, Nil)

    /// 影の控えが当たる数だけ同じコマを続けた後に Pass を透明にすると、そのコマで壁の影が消える。
    @Test
    def testBillboardShadowFollowsThePass(): Unit \ {Assert, IO} =
        let shown = onWebGpu(session -> {
            let shoot = opaque -> {
                GpuOffscreen.handle(session, () -> drawShadowFrame(opaque));
                Int32.bitwiseAnd(GpuOffscreen.readImage(session).getRGB(8, 8), 0xFF)
            };
            let shadowed = List.range(0, 12) |> List.map(_ -> shoot(true)) |> List.last |> Option.getWithDefault(0);
            shoot(false) - shadowed
        });
        match shown {
            case None         => println("[pass-in-material-dawn] SKIP: WebGPU で開かない"); Assert.assertEq(expected = 0, 0)
            case Some(raised) => Assert.assertTrue(raised > 50)
        }

    /// 赤・緑・青を Param "r"・"g"・"own" で決め、青だけ材質に値 1 を持つ四角。
    def paramBoard(): Scene3d.Instance3d =
        let p = (name: String) -> Field.Param({ name = name });
        let m = Scene3d.material({ name = "shared", cycleRate = 0.0, bindings = Nil,
                                   out = Out.Fill({ shade = Shade.Rgb({ r = p("r"), g = p("g"), b = p("own") }), alpha = Field.Const(1.0) }) });
        Scene3d.meshInstance(board(), Mat4.identity()) |> Scene3d.withMaterial(Scene3d.withParams(Map#{ "own" => 1.0 }, m))

    /// place で物を置いた場面を 1 コマに 2 つ（左の半分は赤・右の半分は緑を共通の値で渡す）描き、frames コマ続けてから赤と緑を入れ替えたコマを描く。
    /// 返すのは入れ替える前と後の (左の画素, 右の画素)。
    def sharedColorsOf(frames: Int32, place: Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd): Option[List[(String, String)]] \ IO =
        let half = (x: Float64, r: Float64, g: Float64) ->
            { at = { x = x, y = 0.0 }, clip = None,
              scene = Scene3d.scene(camera(), { x = 8.0, y = 16.0 }) |> place |> Scene3d.withShaderParams(Map#{ "r" => r, "g" => g, "own" => 0.0 }) };
        onWebGpu(session -> {
            let shoot = (r: Float64, g: Float64) -> {
                GpuOffscreen.handle(session, () -> {
                    Platform.Draw3d.drawScene3d(half(0.0, r, g));
                    Platform.Draw3d.drawScene3d(half(8.0, g, r));
                    Platform.Draw2d.renderCommands(Nil, Nil, Nil, Nil)
                });
                let image = GpuOffscreen.readImage(session);
                (rgbOf(image.getRGB(4, 8)), rgbOf(image.getRGB(12, 8)))
            };
            let before = List.range(0, frames) |> List.map(_ -> shoot(1.0, 0.0)) |> List.last |> Option.getWithDefault(("", ""));
            before :: shoot(0.0, 1.0) :: Nil
        })

    def assertEachSceneKeepsItsParams(shown: Option[List[(String, String)]]): Unit \ {Assert, IO} = match shown {
        case None    => println("[pass-in-material-dawn] SKIP: WebGPU で開かない"); Assert.assertEq(expected = 0, 0)
        case Some(s) => Assert.assertEq(expected = ("255,0,255", "0,255,255") :: ("0,255,255", "255,0,255") :: Nil, s)
    }

    /// 1 つの staticGroup を共通の値の違う 2 つの場面で描くと、それぞれ自分の値で描き、値を替えたコマにすぐ変わる。
    @Test
    def testTwoScenesDrawOneStaticGroupWithTheirOwnParams(): Unit \ {Assert, IO} =
        let g = Scene3d.staticGroup("shared", ("a", paramBoard()) :: Nil);
        sharedColorsOf(3, scene -> { groups = g :: Nil | scene }) |> assertEachSceneKeepsItsParams

    /// 1 つの staticGroup を時刻の違う 2 つの場面で描くと、それぞれ自分の時刻で描く（赤 = 場面の時刻）。
    @Test
    def testTwoScenesDrawOneStaticGroupAtTheirOwnTime(): Unit \ {Assert, IO} =
        let zero = Field.Const(0.0);
        let m = Scene3d.material({ name = "timed", cycleRate = 0.0, bindings = Nil,
                                   out = Out.Fill({ shade = Shade.Rgb({ r = Field.Time({ scale = 1.0, offset = zero }), g = zero, b = zero }), alpha = Field.Const(1.0) }) });
        let g = Scene3d.staticGroup("timed", ("a", Scene3d.meshInstance(board(), Mat4.identity()) |> Scene3d.withMaterial(m)) :: Nil);
        let half = (x: Float64, time: Float64) ->
            { at = { x = x, y = 0.0 }, clip = None, scene = { groups = g :: Nil, time = time | Scene3d.scene(camera(), { x = 8.0, y = 16.0 }) } };
        let shown = onWebGpu(session -> {
            GpuOffscreen.handle(session, () -> {
                Platform.Draw3d.drawScene3d(half(0.0, 1.0));
                Platform.Draw3d.drawScene3d(half(8.0, 0.0));
                Platform.Draw2d.renderCommands(Nil, Nil, Nil, Nil)
            });
            let image = GpuOffscreen.readImage(session);
            (rgbOf(image.getRGB(4, 8)), rgbOf(image.getRGB(12, 8)))
        });
        match shown {
            case None    => println("[pass-in-material-dawn] SKIP: WebGPU で開かない"); Assert.assertEq(expected = 0, 0)
            case Some(s) => Assert.assertEq(expected = ("255,0,0", "0,0,0"), s)
        }

    /// 止まった同じ物が多く続いて描き手が自分で作る集まりでも同じ。
    @Test
    def testTwoScenesDrawAutoPlacedItemsWithTheirOwnParams(): Unit \ {Assert, IO} =
        let items = List.repeat(80, paramBoard());
        sharedColorsOf(12, scene -> { instances = items | scene }) |> assertEachSceneKeepsItsParams

    /// staticGroup に入れない物も同じ。
    @Test
    def testTwoScenesDrawOneInstanceWithTheirOwnParams(): Unit \ {Assert, IO} =
        let item = paramBoard();
        sharedColorsOf(1, scene -> { instances = item :: Nil | scene }) |> assertEachSceneKeepsItsParams

    /// R32Float の Pass を貼った材質は黒で描き、理由を 1 回知らせ、同じコマのほかの絵は消さない。
    @Test
    def testUnfilterablePassLeavesTheRestOfTheFrame(): Unit \ {Assert, IO} =
        let drawDepthRead = () -> {
            RenderTarget.Target.beginTarget({ name = "depth", width = side(), height = side(), format = RenderTarget.Format.R32Float,
                                              clear = RenderTarget.LoadOp.ClearTransparent, samples = 1 });
            RenderTarget.Target.endTarget();
            let quad = Scene3d.meshInstance(board(), Mat4.identity()) |> Scene3d.withMaterial(material("depth"));
            Platform.Draw3d.drawScene3d({ at = Vec2.zero(), clip = None, scene = { instances = quad :: Nil | Scene3d.scene(camera(), { x = 16.0, y = 8.0 }) } });
            Platform.Draw2d.renderCommands(Rect.toDrawable(Rect.make({ x = 16.0, y = 8.0 }, Color.rgb(1.0, 0.0, 0.0)), { x = 0.0, y = 8.0 }) :: Nil, Nil, Nil, Nil)
        };
        let saved = System.err;
        let buffer = new ByteArrayOutputStream();
        let shown = onWebGpu(session -> {
            System.setErr(new PrintStream(buffer, true, "UTF-8"));
            GpuOffscreen.handle(session, drawDepthRead);
            GpuOffscreen.handle(session, drawDepthRead);
            System.setErr(saved);
            let image = GpuOffscreen.readImage(session);
            (rgbOf(image.getRGB(8, 4)), rgbOf(image.getRGB(8, 12)), fst(GpuOffscreen.errorsOf(session)))
        });
        match shown {
            case None    => println("[pass-in-material-dawn] SKIP: WebGPU で開かない"); Assert.assertEq(expected = 0, 0)
            case Some(s) =>
                Assert.assertEq(expected = ("0,0,0", "255,0,0", 0), s);
                Assert.assertEq(expected = 2, List.length(String.split(regex = "R32Float の Pass 'depth'", buffer.toString("UTF-8"))))
        }
}
