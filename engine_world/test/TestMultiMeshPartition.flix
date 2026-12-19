// TestMultiMeshPartition — 群れを速い道（列のまま描き手へ）と今の道（1 匹ずつ Drawable）に分ける判定と、描き手へ積む順。
// 判定は「同じ z の後ろに Drawable を作る item が無い群れだけ速い道」。前後は今（item の順）と同じに保つ。
mod TestMultiMeshPartition {

    def noInfo(): String -> Option[GameEngine.TextureInfo] = _ -> None

    def mesh(texture: String): MultiMesh2d.MultiMesh2d =
        MultiMesh2d.build(texture, None, Vector#{10.0, 20.0, 30.0}, Vector#{0.0, 8.0, 16.0})

    def oneMember(texture: String): MultiMesh2d.MultiMesh2d =
        MultiMesh2d.build(texture, None, Vector#{4.0}, Vector#{4.0})

    def groupAt(texture: String, z: Int32): Render.PlacedItem = Render.multiMesh2d(mesh(texture), z)

    def spriteAt(texture: String, z: Int32): Render.PlacedItem = { at = { x = 2.0, y = 2.0 }, item = Render.sprite(texture, z) }

    def triangleAt(z: Int32): Render.PlacedItem =
        { at = Vec2.zero(), item = RawDraw.polygon({ x = 0.0, y = 0.0 } :: { x = 4.0, y = 0.0 } :: { x = 0.0, y = 4.0 } :: Nil, { r = 1.0, g = 1.0, b = 1.0 }, z) }

    def sceneAt(z: Int32): Render.PlacedItem =
        let camera = { eye = Vec3.v3(0.0, 2.0, 10.0), yaw = 0.0, pitch = 0.0, fovY = 0.8, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        Render.scene3d(Vec2.zero(), { zIndex = z | Scene3d.scene(camera, { x = 32.0, y = 18.0 }) })

    /// item 1 つの短い名前（群れは "群れ:絵@z"・Sprite は "絵@z"）。
    def label(placed: Render.PlacedItem): String = labelOf(placed#item)

    def labelOf(item: Render.Item): String = match item {
        case Render.Item.Clipped(c)     => labelOf(c#inner)
        case Render.Item.MultiMesh2d(g) => "群れ:${Render.Internal.MultiMeshItem.textureOf(g)}@${Int32.toString(g#zIndex)}"
        case Render.Item.Sprite(s)      => "${s#texture}@${Int32.toString(s#zIndex)}"
        case Render.Item.Poly(p)        => "poly@${Int32.toString(p#zIndex)}"
        case _                          => "other"
    }

    def rectTuple(r: Rect2.Rect2): (Float64, Float64, Float64, Float64) = (r#position#x, r#position#y, r#size#x, r#size#y)

    def fastTextures(p: Render.Internal.MultiMeshItem.Partition): List[String] =
        p#fast |> List.map(f -> Render.Internal.MultiMeshItem.textureOf(f#group))

    // ── 16. 群れの無い画面 ──

    /// 群れが 1 つも無い items は、そのまま返り、速い道も落ちた群れも空。
    @Test
    def testNoGroupsLeavesItemsAsTheyAre(): Unit \ Assert =
        let items = spriteAt("a", 1) :: triangleAt(2) :: spriteAt("b", 3) :: Nil;
        let p = Render.Internal.MultiMeshItem.partitionMultiMeshes(items);
        Assert.assertEq(expected = (0, "a@1" :: "poly@2" :: "b@3" :: Nil, 0),
                        (List.length(p#fast), List.map(label, p#rest), List.length(p#fallen)))

    // ── 17. 後ろに同じ z の Sprite がある群れだけ今の道 ──

    /// 後ろに同じ z の Sprite がある群れは今の道に残り（rest の中・fallen に載る）、無い群れは速い道へ出る。
    @Test
    def testGroupBehindSameZSpriteStaysOnTheCurrentPath(): Unit \ Assert =
        let items = spriteAt("s", 2) :: groupAt("a", 1) :: groupAt("b", 2) :: spriteAt("t", 1) :: spriteAt("u", 3) :: Nil;
        let p = Render.Internal.MultiMeshItem.partitionMultiMeshes(items);
        Assert.assertEq(expected = ("b" :: Nil, "s@2" :: "群れ:a@1" :: "t@1" :: "u@3" :: Nil, ("a", 1) :: Nil),
                        (fastTextures(p), List.map(label, p#rest), p#fallen))

    /// 群れより前の Sprite と、z の違う Sprite は群れを落とさない。
    @Test
    def testSpritesBeforeOrOnOtherZDoNotDropTheGroup(): Unit \ Assert =
        let items = spriteAt("s", 1) :: groupAt("a", 1) :: spriteAt("t", 2) :: spriteAt("u", 0) :: Nil;
        let p = Render.Internal.MultiMeshItem.partitionMultiMeshes(items);
        Assert.assertEq(expected = ("a" :: Nil, Nil), (fastTextures(p), p#fallen))

    /// Clipped に包んだ Sprite も、同じ z の後ろにあれば群れを落とす。
    @Test
    def testClippedSpriteBehindDropsTheGroup(): Unit \ Assert =
        let clip = { position = { x = 0.0, y = 0.0 }, size = { x = 8.0, y = 8.0 } };
        let behind = { item = Render.clipped(clip, (spriteAt("s", 1))#item) | spriteAt("s", 1) };
        let p = Render.Internal.MultiMeshItem.partitionMultiMeshes(groupAt("a", 1) :: behind :: Nil);
        Assert.assertEq(expected = (Nil, ("a", 1) :: Nil), (fastTextures(p), p#fallen))

    // ── 18. 同 z の群れ 2 つ・Poly と Scene3d ──

    /// 同じ z の群れ 2 つの後ろに Sprite が来ると、2 つとも今の道に落ちる。
    @Test
    def testSpriteBehindDropsEveryGroupOfThatZ(): Unit \ Assert =
        let p = Render.Internal.MultiMeshItem.partitionMultiMeshes(groupAt("a", 1) :: groupAt("b", 1) :: spriteAt("s", 1) :: Nil);
        Assert.assertEq(expected = (Nil, "a" :: "b" :: Nil), (fastTextures(p), Sort.sortStable(List.map(fst, p#fallen))))

    /// Poly と Scene3d は群れの後ろの別の列に出るので、同じ z の後ろにあっても群れを落とさない。cmd の列は item の順。
    @Test
    def testPolyAndSceneBehindKeepTheGroupsInItemOrder(): Unit \ Assert =
        let p = Render.Internal.MultiMeshItem.partitionMultiMeshes(groupAt("a", 1) :: groupAt("b", 1) :: triangleAt(1) :: sceneAt(1) :: Nil);
        Assert.assertEq(expected = ("a" :: "b" :: Nil, Nil), (fastTextures(p), p#fallen))

    /// 速い道の群れを外した rest は、ほかの item の順を保つ。
    @Test
    def testRestKeepsTheOrderOfTheOtherItems(): Unit \ Assert =
        let p = Render.Internal.MultiMeshItem.partitionMultiMeshes(spriteAt("s", 0) :: groupAt("a", 1) :: triangleAt(1) :: spriteAt("t", 2) :: Nil);
        Assert.assertEq(expected = "s@0" :: "poly@1" :: "t@2" :: Nil, List.map(label, p#rest))

    // ── 19. Clipped の中の群れ ──

    /// Clipped の入れ子の中の群れは、交差した clip 矩形を持って速い道へ出る。
    @Test
    def testNestedClipIsIntersectedOnTheFastGroup(): Unit \ Assert =
        let outer = { position = { x = 0.0, y = 0.0 }, size = { x = 10.0, y = 10.0 } };
        let inner = { position = { x = 4.0, y = 6.0 }, size = { x = 10.0, y = 10.0 } };
        let wrapped = { item = Render.clipped(outer, Render.clipped(inner, (groupAt("a", 1))#item)) | groupAt("a", 1) };
        let p = Render.Internal.MultiMeshItem.partitionMultiMeshes(wrapped :: Nil);
        Assert.assertEq(expected = (1, Some(rectTuple(Rect2.intersect(inner, outer)))),
                        (List.length(p#fast), List.head(p#fast) |> Option.flatMap(f -> f#clip) |> Option.map(rectTuple)))

    // ── 20. toRenderCmd ──

    /// cmd の値が、tinted・fade・turned・scaled を掛けた後の群れと等しい。
    @Test
    def testRenderCmdCarriesTheGroupValues(): Unit \ Assert =
        let base = groupAt("a", 7);
        let item = (base#item) |> Render.tinted(Color.rgb(0.25, 0.5, 1.0)) |> Render.fade(0.5) |> Render.turned(0.25) |> Render.scaled(2.0);
        let p = Render.Internal.MultiMeshItem.partitionMultiMeshes({ item = item | base } :: Nil);
        let cmd = List.head(p#fast) |> Option.map(f -> Render.Internal.MultiMeshItem.toRenderCmd(noInfo(), f));
        let expected = match item {
            case Render.Item.MultiMesh2d(g) => Some((Option.map(t -> (t#r, t#g, t#b), g#tint), g#alpha, g#scale, g#rotation, g#zIndex, g#blend))
            case _                          => None
        };
        Assert.assertEq(expected = expected,
                        Option.map(c -> (Option.map(t -> (t#r, t#g, t#b), c#tint), c#alpha, c#scale, c#rotation, c#zIndex, c#blend), cmd))

    /// 切り出しの無い群れの cmd は UV が絵の全体で、寸法の欄は None。
    @Test
    def testRenderCmdWithoutRectUsesTheWholeTexture(): Unit \ Assert =
        let p = Render.Internal.MultiMeshItem.partitionMultiMeshes(groupAt("a", 1) :: Nil);
        let cmd = List.head(p#fast) |> Option.map(f -> Render.Internal.MultiMeshItem.toRenderCmd(_ -> Some({ id = GpuHandle.wrapTextureId(0), width = 64.0, height = 32.0 }), f));
        Assert.assertEq(expected = Some((0.0, 0.0, 1.0, 1.0, None, None)),
                        Option.map(c -> (c#uvOffset#x, c#uvOffset#y, c#uvScale#x, c#uvScale#y, Option.map(v -> v#x, c#regionSize), Option.map(v -> v#x, c#textureSize)), cmd))

    /// 切り出しのある群れの cmd は、絵の寸法から UV と寸法の欄を作る。寸法が引けなければ全体（寸法の欄は None）。
    @Test
    def testRenderCmdWithRectReadsTheTextureSize(): Unit \ Assert =
        let rect = { position = { x = 16.0, y = 8.0 }, size = { x = 32.0, y = 16.0 } };
        let slice = Render.multiMesh2d(MultiMesh2d.build("a", Some(rect), Vector#{1.0}, Vector#{1.0}), 1);
        let p = Render.Internal.MultiMeshItem.partitionMultiMeshes(slice :: Nil);
        let info = _ -> Some({ id = GpuHandle.wrapTextureId(0), width = 64.0, height = 32.0 });
        let pick = c -> (c#uvOffset#x, c#uvOffset#y, c#uvScale#x, c#uvScale#y, Option.map(v -> v#x, c#regionSize), Option.map(v -> v#x, c#textureSize));
        Assert.assertEq(expected = (Some((0.25, 0.25, 0.5, 0.5, Some(32.0), Some(64.0))), Some((0.0, 0.0, 1.0, 1.0, None, None))),
                        (List.head(p#fast) |> Option.map(f -> pick(Render.Internal.MultiMeshItem.toRenderCmd(info, f))),
                         List.head(p#fast) |> Option.map(f -> pick(Render.Internal.MultiMeshItem.toRenderCmd(noInfo(), f)))))

    // ── 21. 積む順と知らせ ──

    /// 描き手の偽物。頼みを文字列で並べる: 群れ "mm:絵@z"・renderCommands "render:sprites の絵（, 区切り）"・Pass "begin:名前" / "end"。
    // WhyNot: 呼ぶ所へインライン展開させない — 4 つの handler の閉包がテストごとに書き写されてコード生成が重くなる。
    @DontInline
    def trace(body: Unit -> Unit \ (IO + Platform.Draw2d + Platform.Draw3d + Platform.GpuResources + RenderTarget.Target)): List[String] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let log = Ref.fresh(Global, Nil);
        let note = line -> Ref.put(line :: Ref.get(log), log);
        run {
            body()
        } with handler RenderTarget.Target {
            def beginTarget(spec, k) = { note("begin:${spec#name}"); k(()) }
            def endTarget(k) = { note("end"); k(()) }
            def pixelScale(k) = k(1.0)
        } with handler Platform.Draw2d {
            def renderCommands(sprites, _tileMaps, _polygons, _staticLayers, k) = {
                note("render:${List.join(",", sprites |> List.map(d -> DrawCmd.toSpec(d)#texture))}");
                k(())
            }
            def drawSurface(_cmd, k) = k(())
            def drawMultiMesh2d(cmd, k) = { note("mm:${cmd#texture}@${Int32.toString(cmd#zIndex)}"); k(()) }
            def fillLetterbox(_texture, k) = k(())
        } with handler Platform.Draw3d {
            def drawScene3d(_cmd, k) = k(())
            def preload3d(_cmd, k) = k(Scene3d.noPreload())
            def preload3dWithin(_cmd, _budgetMs, k) = k(Scene3d.noPreload())
        } with handler Platform.GpuResources {
            def initTileBuffer(_instances, _k) = bug!("unused")
            def updateTileBuffer(_vaoId, _instances, _k) = bug!("unused")
            def ensureTexture(_name, _key, _w, _h, _argb, k) = k(())
            def dropTexture(_name, k) = k(())
            def ensureGlyphs(_textureName, _codepoints, k) = k(())
            def getFontAtlas(_name, k) = k(RenderStub.atlas())
            def getTextureInfo(_name, k) = k(None)
            def buildProgram(_spec, k) = k(GpuHandle.wrapShaderProgram(0))
        };
        List.reverse(Ref.get(log))
    }

    def single(texture: String, z: Int32): Render.PlacedItem = Render.multiMesh2d(oneMember(texture), z)

    def submit(warn: WarnSink.WarnSink, items: List[Render.PlacedItem]): List[String] \ IO =
        trace(() -> App.Internal.Paint.submitGpuItems(warn, items, Nil, Nil))

    /// 速い道の群れは renderCommands の前に積まれ、その Drawable は sprites に入らない。
    @Test
    def testFastGroupIsSubmittedBeforeRenderAndLeavesSprites(): Unit \ Assert + IO =
        Assert.assertEq(expected = "mm:fish@5" :: "render:hero" :: Nil, submit(WarnSink.quiet(), spriteAt("hero", 1) :: single("fish", 5) :: Nil))

    /// 今の道に残る群れは Drawable になって sprites に入り、描き手へは群れとして渡らない。
    @Test
    def testSlowGroupBecomesDrawablesInSprites(): Unit \ Assert + IO =
        Assert.assertEq(expected = "render:fish,hero" :: Nil, submit(WarnSink.quiet(), single("fish", 1) :: spriteAt("hero", 1) :: Nil))

    /// 今の道に落ちた群れの知らせは、同じコマを 2 回通しても同じ字（呼ぶ側の warnOnce が 1 回にまとめる鍵）。
    @Test
    def testFallenGroupWarnsWithTheSameKeyEachFrame(): Unit \ Assert + IO = unsafe { Read[Global], Write[Global] } as IO {
        let buffer = Ref.fresh(Global, Nil);
        let warn = WarnSink.collecting(buffer);
        let items = single("fish", 1) :: spriteAt("hero", 1) :: Nil;
        discard submit(warn, items);
        discard submit(warn, items);
        Assert.assertEq(expected = (2, 1), { let texts = WarnSink.collected(buffer); (List.length(texts), Set.size(List.toSet(texts))) })
    }

    /// 同じ文を 1 回にする出し先を渡しても、落ちた群れの知らせが 1 件出る。
    @Test
    def testFallenGroupWarnsOnce(): Unit \ Assert + IO = unsafe { Read[Global], Write[Global] } as IO {
        let buffer = Ref.fresh(Global, Nil);
        let warn = WarnSink.deduplicating(WarnSink.collecting(buffer));
        discard trace(() -> App.Internal.Paint.submitGpuItems(warn, single("fish", 1) :: spriteAt("hero", 1) :: Nil, Nil, Nil));
        Assert.assertEq(expected = 1, List.length(WarnSink.collected(buffer)))
    }

    /// 面の知らせ（同じ z の並び・Param の渡し忘れ・2D の面に置いた world 読み）も、1 件ずつ出る。
    @Test
    def testSurfaceNoticesAreWarned(): Unit \ Assert + IO = unsafe { Read[Global], Write[Global] } as IO {
        let spec: ShaderDoc.Spec = { name = "w", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.0, g = 0.0, b = 1.0 }),
                alpha = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Add,
                    a = ShaderDoc.Field.Param({ name = "p" }), b = ShaderDoc.Field.World({ axis = ShaderDoc.Axis3.X }) }) }) };
        let surface = Render.shaderFill(spec, { position = Vec2.zero(), size = { x = 8.0, y = 8.0 } }, 0.0, 5);
        let box = RawDraw.boxAt(Vec2.zero(), { x = 4.0, y = 4.0 }, { r = 1.0, g = 0.0, b = 0.0 }, 5);
        let buffer = Ref.fresh(Global, Nil);
        let warn = WarnSink.deduplicating(WarnSink.collecting(buffer));
        discard trace(() -> App.Internal.Paint.submitGpuItems(warn, surface :: box :: Nil, Nil, Nil));
        Assert.assertEq(expected = 3, List.length(WarnSink.collected(buffer)))
    }

    /// 面の知らせ 3 種（同じ z・Param の渡し忘れ・2D の面の world 読み）が、それぞれ 1 件ずつ出る。
    @Test
    def testEachSurfaceNoticeKindIsWarnedOnce(): Unit \ Assert + IO = unsafe { Read[Global], Write[Global] } as IO {
        let spec: ShaderDoc.Spec = { name = "w", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.0, g = 0.0, b = 1.0 }),
                alpha = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Add,
                    a = ShaderDoc.Field.Param({ name = "p" }), b = ShaderDoc.Field.World({ axis = ShaderDoc.Axis3.X }) }) }) };
        let surface = Render.shaderFill(spec, { position = Vec2.zero(), size = { x = 8.0, y = 8.0 } }, 0.0, 5);
        let box = RawDraw.boxAt(Vec2.zero(), { x = 4.0, y = 4.0 }, { r = 1.0, g = 0.0, b = 0.0 }, 5);
        let buffer = Ref.fresh(Global, Nil);
        let warn = WarnSink.deduplicating(WarnSink.collecting(buffer));
        discard trace(() -> App.Internal.Paint.submitGpuItems(warn, surface :: box :: Nil, Nil, Nil));
        let texts = WarnSink.collected(buffer);
        let count = part -> List.length(List.filter(t -> String.contains(substr = part, t), texts));
        Assert.assertEq(expected = (1, 1, 1), (count("z=5"), count("param 'p'"), count("world / normal")))
    }

    /// 速い道に乗った群れは何も知らせない。
    @Test
    def testFastGroupWarnsNothing(): Unit \ Assert + IO = unsafe { Read[Global], Write[Global] } as IO {
        let buffer = Ref.fresh(Global, Nil);
        discard submit(WarnSink.collecting(buffer), single("fish", 5) :: spriteAt("hero", 1) :: Nil);
        Assert.assertEq(expected = 0, List.length(WarnSink.collected(buffer)))
    }

    /// Pass の中の群れは、その Pass を開いた後・その Pass の renderCommands の前に積まれる。
    @Test
    def testGroupInsideAPassIsSubmittedBeforeThatPassRenders(): Unit \ Assert + IO =
        let pass = ({ name = "p", clear = RenderTarget.LoadOp.ClearTransparent, items = single("fish", 5) :: Nil }: Render.Pass);
        let ops = trace(() -> discard App.Internal.Paint.drawPassPlan(WarnSink.quiet(), Vec2.zero(), Set.empty(), Render.passPlan(pass :: Nil)));
        Assert.assertEq(expected = "begin:p" :: "mm:fish@5" :: "render:" :: "end" :: Nil, ops)
}
