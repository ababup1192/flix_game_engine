// PostStack（後がけの値の束）が組む Pass の並びを GL と SoftRaster で突き合わせる場面。どれも B 段階（差の数だけを見る）。
// 1 枚目は HDR の 2D の絵に今の見え方（AcesNarkowicz・ブルーム・ビネット・FXAA）・2 枚目は 3D の場面に奥行きのぼかし（DepthBand）。
mod PostScenes {

    use fge::{Color, Decal3d, DrawCmd, PostStack, RawDraw, Render, RenderTarget, Scene3d, ShaderDoc, Vec2, Vec3}

    def size(): Vec2.Vec2 = { x = Scenes.designW(), y = Scenes.designH() }

    def sceneOf(name: String, world: List[Render.PlacedItem], s: PostStack.Stack): Scenes.Scene =
        let built = PostStack.build({ size = size(), clear = Color.rgb(0.0, 0.0, 0.0), world = world }, s);
        { name = name, via = Scenes.ShotVia.ViaScreen, repeats = 1, targets = built#plan#targets, exact = false,
          passes = built#plan#passes, items = built#present :: Nil }

    /// HDR の 2D の絵（1 を超える色の箱）に、今のゲームの手書きの後がけと同じ組（白の点 4・ブルーム・ビネット・FXAA）。
    pub def postStackLook(): Scenes.Scene =
        sceneOf("postStackLook", Scenes.hdrWorld(),
            PostStack.preset(PostStack.Preset.Neutral)
                |> PostStack.withViewTransform(PostStack.ViewTransform.AcesNarkowicz({ whitePoint = 4.0, saturationAfter = 0.06 }))
                |> PostStack.withExposure(-0.3)
                |> PostStack.withBloom(Some({ threshold = 0.9, smoothness = 0.6, size = 0.04, strength = 0.8 | PostStack.bloom() }))
                |> PostStack.withVignette(Some({ strength = 0.35, inner = 0.35, outer = 1.05, center = { x = 0.5, y = 0.5 } }))
                |> PostStack.withFxaa(true))

    /// PS1 風の箱（Design の解像度・Bayer のディザ）に CRT のにじみ（横のぼかし 1.5 px・色だけのにじみ 2 px・走査線 0.3）。
    /// 窓が design と同じ大きさなので、走査線は行の真ん中だけを読んで効かない（形が組めて GL と CPU で同じ絵になるかを見る）。
    pub def postStackCrt(): Scenes.Scene =
        sceneOf("postStackCrt", Scenes.psxWorld(),
            PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withCrt(Some({ compositeBlur = 1.5, scanlines = 0.3, chromaBleed = 2.0 })))

    /// 部屋の SSAO の値（半径 0.8 m・mask は半分）。
    def roomAo(): PostStack.AmbientOcclusion = { radius = 0.8, intensity = 2.0 | PostStack.ambientOcclusion() }

    /// 部屋（Scenes.roomWorld）の SSAO の mask だけ（DebugView.AmbientOcclusion）。式の差を光の式と分けて見る。
    pub def ambientOcclusionMask3d(): Scenes.Scene =
        sceneOf("ambientOcclusionMask3d", Scenes.roomWorld(),
            PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withAmbientOcclusion(Some(roomAo())) |> PostStack.withDebugView(PostStack.DebugView.AmbientOcclusion))

    /// 部屋の SSAO を掛けた仕上がり（環境の光に mask を掛ける）。
    pub def ambientOcclusion3d(): Scenes.Scene =
        sceneOf("ambientOcclusion3d", Scenes.roomWorld(), PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withAmbientOcclusion(Some(roomAo())))

    /// SSAO と高さの霧（霧は SSAO の奥行きの Pass（ps_depth_far）を読む）。
    pub def ambientOcclusionFog3d(): Scenes.Scene =
        sceneOf("ambientOcclusionFog3d", Scenes.roomWorld(),
            PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withAmbientOcclusion(Some(roomAo()))
                |> PostStack.withHeightFog(Some({ density = 0.06, baseHeight = -2.0, heightFalloff = 0.3 | PostStack.heightFog() })))

    def windowFog(): PostStack.HeightFog = { density = 0.06, baseHeight = -2.0, heightFalloff = 0.3 | PostStack.heightFog() }

    /// 窓（空が見える穴）のある部屋に SSAO と高さの霧。空の奥行きは一番奥の白（ps_depth_far の消しの色）なので、霧が空にも掛かる。
    pub def ambientOcclusionSkyFog3d(): Scenes.Scene =
        sceneOf("ambientOcclusionSkyFog3d", Scenes.roomWindowWorld(true),
            PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withAmbientOcclusion(Some(roomAo())) |> PostStack.withHeightFog(Some(windowFog())))

    /// 空の無い版（窓の向こうは background）。背景も奥行きは一番奥の白でなければ霧が掛からない。
    pub def ambientOcclusionBackgroundFog3d(): Scenes.Scene =
        sceneOf("ambientOcclusionBackgroundFog3d", Scenes.roomWindowWorld(false),
            PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withAmbientOcclusion(Some(roomAo())) |> PostStack.withHeightFog(Some(windowFog())))

    /// 同じ場面の奥行き（DebugView.Depth）。空が白であることを GL と WebGPU の絵で直に比べる。
    pub def ambientOcclusionSkyDepth3d(): Scenes.Scene =
        sceneOf("ambientOcclusionSkyDepth3d", Scenes.roomWindowWorld(true),
            PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withAmbientOcclusion(Some(roomAo())) |> PostStack.withHeightFog(Some(windowFog()))
                |> PostStack.withDebugView(PostStack.DebugView.Depth))

    /// SSAO と Physical の奥行きのぼかし（ぼかしも ps_depth_far を読む）。
    pub def ambientOcclusionFocus3d(): Scenes.Scene =
        sceneOf("ambientOcclusionFocus3d", Scenes.roomWorld(),
            PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withAmbientOcclusion(Some(roomAo()))
                |> PostStack.withDepthOfField(Some(PostStack.DepthOfField.Physical({ focusDistance = 10.0, fStop = 1.4 }))))

    /// SSAO と DepthBand の奥行きのぼかしと高さの霧（ぼかしは帯の自分の絵・霧は ps_depth_far）。
    pub def ambientOcclusionBandFog3d(): Scenes.Scene =
        sceneOf("ambientOcclusionBandFog3d", Scenes.roomWorld(),
            PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withAmbientOcclusion(Some(roomAo()))
                |> PostStack.withHeightFog(Some({ density = 0.06, baseHeight = -2.0, heightFalloff = 0.3 | PostStack.heightFog() }))
                |> PostStack.withDepthOfField(Some(PostStack.DepthOfField.DepthBand({ focusDistance = 11.0, range = 6.0, band = 0.2, soft = 0.4, blur = 0.01 }))))

    /// 部屋の隅・壁と床の境・箱の足元に貼った半透明のデカール（Decal3d）に SSAO を掛けた仕上がり。
    /// 板は奥行きの絵に入らないが、真下の面の mask の暗さを受ける（受けないと暗がりの上の板だけが明るく浮く）。
    pub def decalAmbientOcclusion3d(): Scenes.Scene =
        let room = Scenes.roomScene();
        let stain = Scene3d.material({ name = "parity:decal:stain", cycleRate = 0.0, bindings = Nil,
                                       out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(0.55, 0.08, 0.06)), alpha = ShaderDoc.Field.Const(0.7) }) })
            |> Scene3d.withAlphaBlend(true);
        let v = Vec3.v3;
        let decals = { size = v(3.0, 3.0, 1.0) | Decal3d.decal(stain, v(-5.0, -2.0, 13.0), v(0.0, 1.0, 0.0)) }
            :: { size = v(4.0, 1.6, 1.0) | Decal3d.decal(stain, v(1.0, -1.6, 16.0), v(0.0, 0.0, -1.0)) }
            :: { size = v(2.4, 1.2, 1.0), angleCutoff = 89.0 | Decal3d.decal(stain, v(-6.0, -1.6, 9.0), v(1.0, 0.0, 0.0)) } :: Nil;
        let scene = { instances = room#instances ::: Decal3d.buildInstances(decals, room#instances) | room };
        sceneOf("decalAmbientOcclusion3d", Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil,
            PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withAmbientOcclusion(Some(roomAo())))

    /// 3D の場面（太陽で照らした床と板）に、ピントの奥行きを中心とする帯の外をぼかす。奥行きの絵は PostStack が場面から作る。
    pub def postStackDepthBand(): Scenes.Scene =
        sceneOf("postStackDepthBand", Scenes.sunWorld(),
            PostStack.preset(PostStack.Preset.Neutral)
                |> PostStack.withDepthOfField(Some(PostStack.DepthOfField.DepthBand({ focusDistance = 11.0, range = 6.0, band = 0.2, soft = 0.4, blur = 0.01 }))))

    // ── 光る物だけの Pass をブルームの元にする（BloomSource.Pass）。ゲームの側の書き方の手本 ──

    /// 部屋の物 1 つ。glow = 光る物（光る Pass にそのままの色で描く）。光らない物は Render.silhouette で黒になり、奥の灯りを隠す。
    // WhyNot: 灯りを角丸にしない — 角丸の縁は GL だけが AA を掛け、ブルームが差を広げて GL と CPU の比べが ±89 割れる。
    type alias Prop = { at = Vec2.Vec2, size = Vec2.Vec2, color = Color, glow = Bool, z = Int32 }

    def prop(x: Float64, y: Float64, w: Float64, h: Float64, c: Color, glow: Bool, z: Int32): Prop =
        { at = { x = x, y = y }, size = { x = w, y = h }, color = c, glow = glow, z = z }

    /// 暗い壁と床・灯り 3 つ・灯りの 1 つを半分隠す手前の柱。
    def roomProps(): List[Prop] =
        prop(0.0, 0.0, 320.0, 130.0, c8(26, 23, 33), false, 0)
            :: prop(0.0, 130.0, 320.0, 50.0, c8(41, 31, 26), false, 0)
            :: prop(50.0, 50.0, 20.0, 20.0, c8(255, 191, 89), true, 1)
            :: prop(150.0, 40.0, 20.0, 20.0, c8(115, 217, 255), true, 1)
            :: prop(250.0, 55.0, 20.0, 20.0, c8(255, 115, 153), true, 1)
            :: prop(250.0, 0.0, 14.0, 180.0, c8(13, 13, 15), false, 5)
            :: Nil

    def c8(r: Int32, g: Int32, b: Int32): Color = Color.rgb(Int32.toFloat64(r) / 255.0, Int32.toFloat64(g) / 255.0, Int32.toFloat64(b) / 255.0)

    def drawProp(p: Prop): Render.PlacedItem = { at = p#at, item = RawDraw.box(p#size, p#color, p#z) }

    /// 部屋の物の列。world 用と光る Pass 用は、この 1 つの列から 2 回描く。
    def roomItems(): List[Render.PlacedItem] = roomProps() |> List.map(drawProp)

    /// 光る物はそのまま・光らない物は黒の影絵。
    def glowItems(): List[Render.PlacedItem] =
        let glowing = roomProps() |> List.filter(p -> p#glow) |> List.map(drawProp);
        let shadows = roomProps() |> List.filter(p -> not p#glow) |> List.map(drawProp) |> Render.silhouetteAll;
        List.append(glowing, shadows)

    def glowPlan(items: List[Render.PlacedItem]): Render.PassPlan =
        let pass = { name = "glow", clear = RenderTarget.LoadOp.Clear(Color.rgb(0.0, 0.0, 0.0)), items = items };
        { targets = Map#{ "glow" => { scale = 0.5 | RenderTarget.windowDescriptor() } } | Render.passPlan(pass :: Nil) }

    def glowSource(): PostStack.BloomSource = PostStack.BloomSource.Pass({ name = "glow" })

    def sceneWith(name: String, world: List[Render.PlacedItem], game: Render.PassPlan, b: PostStack.Bloom): Scenes.Scene =
        let built = PostStack.build({ size = size(), clear = Color.rgb(0.0, 0.0, 0.0), world = world },
                                    PostStack.preset(PostStack.Preset.Neutral) |> PostStack.withBloom(Some(b)));
        { name = name, via = Scenes.ShotVia.ViaScreen, repeats = 1, targets = Map.union(game#targets, built#plan#targets), exact = false,
          passes = List.append(game#passes, built#plan#passes), items = built#present :: Nil }

    /// 暗い部屋に灯り 3 つ・手前の柱が右の灯りを半分隠す。ブルームは光る物だけの Pass（glow）から取る。
    pub def postStackGlowPass(): Scenes.Scene =
        sceneWith("postStackGlowPass", roomItems(), glowPlan(glowItems()), { size = 0.05, strength = 2.0, source = glowSource() | PostStack.bloom() })

    // ── 比べの 3 枚: 同じ部屋でブルームの元だけを替える（Luminance 1.0・Luminance を下げた物・Pass） ──

    /// 比べの部屋の物。lamp = 灯り（光る Pass に描く）・hdr = 場面に 2 回足して 1 を超える明るさにする強い灯り。
    type alias CmpProp = { prop = Prop, lamp = Bool, hdr = Bool }

    def cmpProp(x: Float64, y: Float64, w: Float64, h: Float64, c: Color, lamp: Bool, hdr: Bool, z: Int32): CmpProp =
        { prop = prop(x, y, w, h, c, lamp, z), lamp = lamp, hdr = hdr }

    /// 暗い壁と床・強い灯り 2 つ・暗めの青い灯り 1 つ・白い張り紙と明るい窓（灯りではない）・右の灯りを半分隠す柱。
    def cmpProps(): List[CmpProp] =
        cmpProp(0.0, 0.0, 320.0, 130.0, c8(26, 23, 33), false, false, 0)
            :: cmpProp(0.0, 130.0, 320.0, 50.0, c8(41, 31, 26), false, false, 0)
            :: cmpProp(40.0, 50.0, 20.0, 20.0, c8(255, 191, 89), true, true, 1)
            :: cmpProp(140.0, 95.0, 20.0, 20.0, c8(90, 110, 230), true, false, 1)
            :: cmpProp(250.0, 55.0, 20.0, 20.0, c8(255, 115, 153), true, true, 1)
            :: cmpProp(90.0, 30.0, 30.0, 40.0, c8(240, 240, 232), false, false, 1)
            :: cmpProp(180.0, 20.0, 44.0, 32.0, c8(215, 228, 255), false, false, 1)
            :: cmpProp(250.0, 0.0, 14.0, 180.0, c8(13, 13, 15), false, false, 5)
            :: Nil

    def cmpWorldOf(p: CmpProp): List[Render.PlacedItem] =
        let base = drawProp(p#prop);
        if (p#hdr) base :: { item = base#item |> Render.blended(DrawCmd.BlendMode.Add) | base } :: Nil
        else base :: Nil

    def cmpGlowItems(): List[Render.PlacedItem] =
        let lamps = cmpProps() |> List.filter(p -> p#lamp) |> List.map(p -> drawProp(p#prop));
        let others = cmpProps() |> List.filter(p -> not p#lamp) |> List.map(p -> drawProp(p#prop)) |> Render.silhouetteAll;
        List.append(lamps, others)

    def cmpSceneOf(name: String, b: PostStack.Bloom, game: Render.PassPlan): Scenes.Scene =
        sceneWith(name, cmpProps() |> List.flatMap(cmpWorldOf), game, b)

    def cmpBloom(): PostStack.Bloom = { size = 0.05, strength = 1.0 | PostStack.bloom() }

    /// 場面の明るさを threshold 1.0 で切る（強い灯りだけがにじみ、暗めの青い灯りはにじまない）。
    pub def bloomCmpLuminance(): Scenes.Scene =
        cmpSceneOf("bloomCmpLuminance", cmpBloom(), Render.passPlan(Nil))

    /// threshold を暗めの青い灯りがにじむ所まで下げる（張り紙と窓もにじむ）。
    pub def bloomCmpLuminanceLow(): Scenes.Scene =
        cmpSceneOf("bloomCmpLuminanceLow", { threshold = 0.12, smoothness = 0.15 | cmpBloom() }, Render.passPlan(Nil))

    /// 灯りだけを描いた Pass から取る（光らない物は黒の影絵）。強さは Luminance 1.0 の場面と同じくらいのにじみにそろえる。
    pub def bloomCmpPass(): Scenes.Scene =
        cmpSceneOf("bloomCmpPass", { strength = 5.0, source = glowSource() | cmpBloom() }, glowPlan(cmpGlowItems()))
}
