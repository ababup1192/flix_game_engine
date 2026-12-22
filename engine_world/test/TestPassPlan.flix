// Pass の計画（Render.resolvePassReads / passSpecsOf）を具体値で固定する。
// 読みの書き換えは GL と描き出しが同じ結果を使う決まりの芯なので、名前の行き先を 1 本ずつ見る。
mod TestPassPlan {
    import java.lang.{Object => JObject}
    import java.lang.ref.WeakReference

    /// 名前のテクスチャを r で読むだけの全面の面（4×4）。
    def readsFill(name: String): Render.PlacedItem =
        let spec: ShaderDoc.Spec = { name = "reads_" + name, cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.0, g = 0.0, b = 0.0 }),
                                       alpha = ShaderDoc.Field.Tex({ name = name, chan = ShaderDoc.TexChan.R }) }) };
        Render.shaderFill(spec, { position = { x = 0.0, y = 0.0 }, size = { x = 4.0, y = 4.0 } }, 0.0, 0)

    def spriteOf(name: String): Render.PlacedItem =
        { at = { x = 2.0, y = 2.0 }, item = Render.sprite(name, 1) }

    /// 名前のテクスチャを貼った三角形 1 枚の絵つき多角形。
    def texPolyOf(name: String): Render.PlacedItem =
        let vs = { pos = { x = 0.0, y = 0.0 }, uv = { x = 0.0, y = 0.0 } }
            :: { pos = { x = 4.0, y = 0.0 }, uv = { x = 1.0, y = 0.0 } }
            :: { pos = { x = 0.0, y = 4.0 }, uv = { x = 0.0, y = 1.0 } } :: Nil;
        { at = { x = 2.0, y = 2.0 }, item = Render.texturedPolygon(name, vs, Vector#{0, 1, 2}, 1) }

    def pass(name: String, items: List[Render.PlacedItem]): Render.Pass =
        { name = name, clear = RenderTarget.LoadOp.ClearTransparent, items = items }

    /// a → b → c の 3 本。a は後ろの c を読み、b は前の a と自分の b を読む。
    def chainPlan(): Render.PassPlan =
        Render.passPlan(pass("a", readsFill("c") :: Nil)
            :: pass("b", readsFill("a") :: readsFill("b") :: Nil)
            :: pass("c", Nil) :: Nil)

    /// Pass の中の読みの名前（面の tex 名と sprite の texture 名を、置いた順に）。
    def readsIn(p: Render.Pass): List[String] =
        p#items |> List.flatMap(placed -> match placed#item {
            case Render.Item.Shader(sh) => ShaderDoc.texNames(sh#spec)
            case Render.Item.Sprite(sp) => sp#texture :: Nil
            case Render.Item.Poly(pl)   => Option.toList(Option.map(t -> t#name, pl#texture))
            case Render.Item.Scene3d(sc) => sc#billboards |> List.map(b -> Scene3d.billboardFieldsOf(b)#texture)
            case _                      => Nil
        })

    /// 名前の絵を貼るビルボードを 1 枚ずつ並べた 3D の場面。
    def boardsOf(names: List[String]): Render.PlacedItem =
        let camera = { eye = Vec3.v3(0.0, 2.0, 10.0), yaw = 0.0, pitch = 0.0, fovY = 0.8, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        let boards = names |> List.map(n -> Scene3d.billboard(n, { position = Vec2.zero(), size = { x = 1.0, y = 1.0 } }, Vec3.v3(0.0, 0.0, 0.0), { x = 1.0, y = 1.0 }));
        Render.scene3d(Vec2.zero(), { billboards = boards | Scene3d.scene(camera, { x = 32.0, y = 18.0 }) })

    /// 場面の item のビルボードの列。
    def boardsIn(item: Render.Item): List[Scene3d.Billboard3d] = match item {
        case Render.Item.Scene3d(sc) => sc#billboards
        case _                       => Nil
    }

    /// a と b が同じ物（参照が同じ）か。
    def sameObject(a: x, b: x): Bool = unsafe IO {
        new WeakReference(unchecked_cast(a as JObject)).refersTo(unchecked_cast(b as JObject))
    }

    // まだ描いていない Pass を読むのだけが問題になる（前の Pass と自分の名前は問題ではない）。
    @Test
    def testValidReadsReusePassUntilTargetBecomesKnown(): Unit \ Assert =
        let original = pass("dst", spriteOf("texture") :: Nil);
        let plan = Render.passPlan(original :: Nil);
        let valid = Render.resolvePassReads(Set.empty(), plan);
        let invalid = Render.resolvePassReads(Set.singleton("texture"), plan);
        Assert.assertEq(expected = true, List.exists(p -> sameObject(original, p), valid#plan#passes));
        Assert.assertEq(expected = ("@missing:texture" :: Nil) :: Nil, List.map(readsIn, invalid#plan#passes))

    @Test
    def testLongAndShortPassListsRejectSameForwardRead(): Unit \ Assert =
        let short = chainPlan();
        let extra = List.map(i -> pass("extra${i}", Nil), 1 :: 2 :: 3 :: 4 :: 5 :: 6 :: 7 :: 8 :: 9 :: 10 :: 11 :: 12 :: 13 :: 14 :: Nil);
        let longPlan = Render.passPlan(List.append(short#passes, extra));
        Assert.assertEq(expected = Render.resolvePassReads(Set.empty(), short)#issues,
                        Render.resolvePassReads(Set.empty(), longPlan)#issues)

    @Test
    def testLaterPassReadIsTheOnlyIssue(): Unit \ Assert =
        Assert.assertEq(expected = Render.PassPlanIssue.ReadsLaterPass("a", "c") :: Nil,
                        Render.resolvePassReads(Set.empty(), chainPlan())#issues)

    // 後ろの c は見つからない名前へ・前の a はそのまま・自分の b は history の別名へ。
    @Test
    def testReadsAreRenamed(): Unit \ Assert =
        let passes = Render.resolvePassReads(Set.empty(), chainPlan())#plan#passes;
        Assert.assertEq(expected = ("@missing:c" :: Nil) :: ("a" :: "b@history" :: Nil) :: Nil :: Nil,
                        List.map(readsIn, passes))

    // 同じ面（同じ Spec の物）を 2 つの Pass に置いても、読み替えは Pass ごと（a の中では自分の history・b の中では前の a）。
    @Test
    def testSharedSurfaceIsRenamedPerPass(): Unit \ Assert =
        let shared = readsFill("a");
        let plan = Render.passPlan(pass("a", shared :: shared :: Nil) :: pass("b", shared :: readsFill("b") :: Nil) :: Nil);
        let passes = Render.resolvePassReads(Set.empty(), plan)#plan#passes;
        Assert.assertEq(expected = ("a@history" :: "a@history" :: Nil) :: ("a" :: "b@history" :: Nil) :: Nil,
                        List.map(readsIn, passes))

    /// 名前のテクスチャの幅（TexSize）だけを読む全面の面（4×4）。
    def sizeFill(name: String): Render.PlacedItem =
        let spec: ShaderDoc.Spec = { name = "size_" + name, cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.0, g = 0.0, b = 0.0 }),
                                       alpha = ShaderDoc.Field.TexSize({ name = name, axis = ShaderDoc.Axis.U }) }) };
        Render.shaderFill(spec, { position = { x = 0.0, y = 0.0 }, size = { x = 4.0, y = 4.0 } }, 0.0, 0)

    // TexSize も読みとして書き換わる: 自分の名前は history・後ろの Pass は見つからない名前（寸法 0）へ・後ろを読んだことを知らせる。
    @Test
    def testTexSizeReadsAreRenamedLikeTex(): Unit \ Assert =
        let plan = Render.passPlan(pass("a", sizeFill("a") :: sizeFill("b") :: Nil) :: pass("b", Nil) :: Nil);
        let resolved = Render.resolvePassReads(Set.empty(), plan);
        Assert.assertEq(expected = (Render.PassPlanIssue.ReadsLaterPass("a", "b") :: Nil, ("a@history" :: "@missing:b" :: Nil) :: Nil :: Nil),
                        (resolved#issues, List.map(readsIn, resolved#plan#passes)))

    // sprite で貼る名前も面と同じに書き換わる（GL で後ろの Pass の古い中身が貼られない）。
    @Test
    def testSpriteReadIsRenamedLikeSurface(): Unit \ Assert =
        let plan = Render.passPlan(pass("a", spriteOf("b") :: spriteOf("a") :: Nil) :: pass("b", Nil) :: Nil);
        let passes = Render.resolvePassReads(Set.empty(), plan)#plan#passes;
        Assert.assertEq(expected = ("@missing:b" :: "a@history" :: Nil) :: Nil :: Nil, List.map(readsIn, passes))

    // 絵つき多角形が貼る名前も sprite と同じに読みとして数える（後ろの Pass は知らせて見つからない名前へ・自分は history へ）。
    @Test
    def testTexturedPolygonReadIsRenamedLikeSprite(): Unit \ Assert =
        let plan = Render.passPlan(pass("a", texPolyOf("b") :: texPolyOf("a") :: texPolyOf("plain") :: Nil) :: pass("b", Nil) :: Nil);
        let resolved = Render.resolvePassReads(Set.empty(), plan);
        Assert.assertEq(expected = (Render.PassPlanIssue.ReadsLaterPass("a", "b") :: Nil, ("@missing:b" :: "a@history" :: "plain" :: Nil) :: Nil :: Nil),
                        (resolved#issues, List.map(readsIn, resolved#plan#passes)))

    // ビルボードの貼る名前も sprite と同じに書き換わる（後ろの Pass は知らせて見つからない名前へ・自分は history へ）。
    @Test
    def testBillboardReadIsRenamedLikeSprite(): Unit \ Assert =
        let plan = Render.passPlan(pass("a", boardsOf("b" :: "a" :: "plain" :: Nil) :: Nil) :: pass("b", Nil) :: Nil);
        let resolved = Render.resolvePassReads(Set.empty(), plan);
        Assert.assertEq(expected = (Render.PassPlanIssue.ReadsLaterPass("a", "b") :: Nil, ("@missing:b" :: "a@history" :: "plain" :: Nil) :: Nil :: Nil),
                        (resolved#issues, List.map(readsIn, resolved#plan#passes)))

    // 名前の変わらないビルボードの列は写し直さず同じ物のまま（WebGPU の描き手が色の場面と奥行きの場面を参照で同じと見る）。
    @Test
    def testUnrenamedBillboardsKeepTheSameList(): Unit \ Assert =
        let placed = boardsOf("tiles" :: "plain" :: Nil);
        let plan = Render.passPlan(pass("a", placed :: Nil) :: Nil);
        let after = Render.resolvePassReads(Set.empty(), plan)#plan#passes |> List.flatMap(p -> p#items) |> List.map(x -> boardsIn(x#item));
        Assert.assertEq(expected = true :: Nil, after |> List.map(bs -> sameObject(boardsIn(placed#item), bs)))

    // 同じ名前の 2 回目は列から外れ、'@' を含む名前も外れる。
    @Test
    def testDuplicateAndReservedNamesAreDropped(): Unit \ Assert =
        let plan = Render.passPlan(pass("a", Nil) :: pass("a", Nil) :: pass("x@y", Nil) :: Nil);
        let resolved = Render.resolvePassReads(Set.empty(), plan);
        Assert.assertEq(expected = ("a" :: Nil,
                                    Render.PassPlanIssue.DuplicatePass("a") :: Render.PassPlanIssue.ReservedPassName("x@y") :: Nil),
                        (resolved#plan#passes |> List.map(p -> p#name), resolved#issues))

    // これまでに描いた古いターゲットはこのコマで宣言していなければ黒・普通のテクスチャ名はそのまま。
    @Test
    def testUndeclaredOldTargetIsMissingButPlainTextureIsKept(): Unit \ Assert =
        let plan = Render.passPlan(pass("a", readsFill("old") :: readsFill("tiles") :: Nil) :: Nil);
        let resolved = Render.resolvePassReads(Set#{"old"}, plan);
        Assert.assertEq(expected = (Render.PassPlanIssue.ReadsUndeclaredTarget("a", "old") :: Nil,
                                    ("@missing:old" :: "tiles" :: Nil) :: Nil),
                        (resolved#issues, List.map(readsIn, resolved#plan#passes)))

    // targets に書いて Pass に無い名前は知らせる（綴り違いで倍率が効いていないのに気づけるように）。
    @Test
    def testUnknownDescriptorIsReported(): Unit \ Assert =
        let plan = { targets = Map#{ "ghost" => { scale = 0.5 | RenderTarget.defaultDescriptor() } }
                     | Render.passPlan(pass("a", Nil) :: Nil) };
        Assert.assertEq(expected = Render.PassPlanIssue.UnknownDescriptor("ghost") :: Nil,
                        Render.resolvePassReads(Set.empty(), plan)#issues)

    // targets の scale が範囲（0 より大きく 1 以下）の外なら、Pass の名前と書いた値つきで知らせる（黙って 1 に直さない）。
    @Test
    def testScaleOutOfRangeIsReported(): Unit \ Assert =
        let plan = { targets = Map#{ "a" => { scale = 2.0 | RenderTarget.defaultDescriptor() } }
                     | Render.passPlan(pass("a", Nil) :: Nil) };
        Assert.assertEq(expected = Render.PassPlanIssue.ScaleOutOfRange("a", 2.0) :: Nil,
                        Render.resolvePassReads(Set.empty(), plan)#issues)

    // Window の作り方は passSpecsOf の target に届き、targetDescriptorOf で引ける（書かない名前は Design）。
    @Test
    def testWindowDescriptorReachesPassSpec(): Unit \ Assert =
        let plan = { targets = Map#{ "a" => { scale = 0.5 | RenderTarget.windowDescriptor() } }
                     | Render.passPlan(pass("a", Nil) :: pass("b", Nil) :: Nil) };
        let specs = Render.passSpecsOf(_ -> None, plan)#specs;
        Assert.assertEq(expected = ((RenderTarget.Basis.Window, 0.5) :: (RenderTarget.Basis.Design, 1.0) :: Nil, RenderTarget.Basis.Design),
                        (specs |> List.map(sp -> (sp#target#basis, sp#target#scale)), Render.targetDescriptorOf(plan, "b")#basis))

    // passSpecsOf は面を surfaces に・残りを drawables に分け、倍率を targets から読む（書かない名前は 1.0）。
    @Test
    def testPassSpecsOfSplitsSurfacesAndReadsScale(): Unit \ Assert =
        let plan = { targets = Map#{ "a" => { scale = 0.5 | RenderTarget.defaultDescriptor() } }
                     | Render.passPlan(pass("a", readsFill("tiles") :: { at = { x = 0.0, y = 0.0 },
                                                   item = RawDraw.box({ x = 1.0, y = 1.0 }, { r = 1.0, g = 0.0, b = 0.0 }, 0) } :: Nil)
                                       :: pass("b", Nil) :: Nil) };
        let specs = Render.passSpecsOf(_ -> None, plan)#specs;
        Assert.assertEq(expected = (1, 1, 0.5) :: (0, 0, 1.0) :: Nil,
                        specs |> List.map(sp -> (List.length(sp#surfaces), List.length(sp#drawables), sp#target#scale)))

    /// GL の無い所で App.Internal.Paint.drawPassPlan を 1 回流す（描く命令は全部捨てる）。
    def drawPassPlanStubbed(known: Set[String], plan: Render.PassPlan): Set[String] =
        RenderTarget.runNoop(() -> run {
            App.Internal.Paint.drawPassPlan(WarnSink.quiet(), { x = 8.0, y = 8.0 }, known, plan)
        } with handler Platform.Draw2d {
            def renderCommands(_sprites, _tileMaps, _polygons, _staticLayers, k) = k(())
            def drawSurface(_cmd, k) = k(())
            def drawMultiMesh2d(_cmd, k) = k(())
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
            def getFontAtlas(_name, _k) = bug!("unused")
            def getTextureInfo(_name, k) = k(None)
            def buildProgram(_spec, k) = k(GpuHandle.wrapShaderProgram(0))
        })

    // 返す known は前の known にこのコマの Pass の名前を足した物（コマをまたいで減らない）。
    @Test
    def testDrawPassPlanGrowsKnownTargets(): Unit \ Assert =
        let plan = Render.passPlan(pass("a", Nil) :: pass("b", readsFill("a") :: Nil) :: Nil);
        Assert.assertEq(expected = Set#{"old", "a", "b"}, drawPassPlanStubbed(Set#{"old"}, plan))
    @Test
    def testCompiledPassesUseCurrentItemsAndRejectChangedDependencies(): Unit \ Assert = {
        let facts = Render.Internal.SpecFacts.fresh();
        let make = tex -> Render.passPlan(pass("a", Nil) :: pass("b", spriteOf(tex) :: Nil) :: Nil);
        let saved = Render.Internal.PassReads.resolveReusing(facts, Set.empty(), make("a"), None)#compiled;
        Assert.assertTrue(Option.nonEmpty(saved));
        let fresh = Render.passPlan(pass("a", Nil) :: pass("b", readsFill("a") :: Nil) :: Nil);
        let hit = Render.Internal.PassReads.resolveReusing(facts, Set.empty(), fresh, saved);
        Assert.assertTrue(sameObject(fresh, hit#plan));
        let reversed = { passes = List.reverse(fresh#passes) | fresh };
        let badScale = { targets = Map#{ "a" => { scale = 2.0 | RenderTarget.defaultDescriptor() } } | fresh };
        List.forEach(plan -> {
            let got = Render.Internal.PassReads.resolveReusing(facts, Set.empty(), plan, saved);
            let expected = Render.resolvePassReads(Set.empty(), plan);
            Assert.assertEq(expected = expected#issues, got#issues);
            Assert.assertTrue(Option.isEmpty(got#compiled))
        }, reversed :: badScale :: chainPlan() :: Nil);
        let history = Render.Internal.PassReads.resolveReusing(facts, Set.empty(), make("b"), saved);
        Assert.assertEq(expected = Nil :: ("b@history" :: Nil) :: Nil, List.map(readsIn, history#plan#passes));
        let external = make("old");
        let prior = Render.Internal.PassReads.resolveReusing(facts, Set.empty(), external, None);
        let known = Set#{"old"};
        let changed = Render.Internal.PassReads.resolveReusing(facts, known, external, prior#compiled);
        Assert.assertEq(expected = Render.resolvePassReads(known, external)#issues, changed#issues)
    }

    @Test
    def testHistoryGraphUsesCurrentItemsAndRejectsNewForwardRead(): Unit \ Assert =
        let facts = Render.Internal.SpecFacts.fresh();
        let make = items -> Render.passPlan(pass("a", items) :: pass("b", spriteOf("a") :: Nil) :: Nil);
        let current = readsFill("a");
        let first = Render.Internal.PassReads.resolveReusing(facts, Set.empty(), make(current :: Nil), None);
        let next = make(current :: spriteOf("a") :: texPolyOf("a") :: Nil);
        let cached = Render.Internal.PassReads.resolveReusing(facts, Set.empty(), next, first#compiled);
        let full = Render.resolvePassReads(Set.empty(), next);
        let bad = make(current :: spriteOf("b") :: Nil);
        let changed = Render.Internal.PassReads.resolveReusing(facts, Set.empty(), bad, cached#compiled);
        let checked = Render.resolvePassReads(Set.empty(), bad);
        Assert.assertEq(expected = (true, List.map(readsIn, full#plan#passes), checked#issues, List.map(readsIn, checked#plan#passes)),
            (Option.nonEmpty(cached#compiled) and sameObject(first#compiled, cached#compiled),
             List.map(readsIn, cached#plan#passes), changed#issues, List.map(readsIn, changed#plan#passes)))

    @Test
    def testHistorySpecReusePreservesCurrentTimeAndChecksIdentity(): Unit \ Assert =
        let facts = Render.Internal.SpecFacts.fresh();
        let make = item -> Render.passPlan(pass("a", item :: Nil) :: Nil);
        let setTime = (item: Render.PlacedItem) -> match item#item {
            case Render.Item.Shader(sh) => { item = Render.Item.Shader({ t = 3.0 | sh }) | item }
            case _ => bug!("expected a shader")
        };
        let value = (plan: Render.PassPlan) -> match plan#passes {
            case p :: Nil => match p#items {
                case placed :: Nil => match placed#item {
                    case Render.Item.Shader(sh) => (sh#spec, sh#t)
                    case _ => bug!("expected a shader")
                }
                case _ => bug!("expected one item")
            }
            case _ => bug!("expected one pass")
        };
        let initial = readsFill("a");
        let first = Render.Internal.PassReads.resolveReusing(facts, Set.empty(), make(initial), None);
        let cached = Render.Internal.PassReads.resolveReusing(facts, Set.empty(), make(setTime(initial)), first#compiled);
        let changed = make(sizeFill("a"));
        let replaced = Render.Internal.PassReads.resolveReusing(facts, Set.empty(), changed, cached#compiled);
        let full = Render.resolvePassReads(Set.empty(), changed);
        let (spec, time) = value(cached#plan);
        Assert.assertEq(expected = (true, 3.0, fst(value(full#plan))#name),
            (sameObject(fst(value(first#plan)), spec), time, fst(value(replaced#plan))#name))
}
