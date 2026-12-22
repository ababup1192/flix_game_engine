// 映り込みを写しの上で辿る材質（Scene3d.Reflections.ScreenSpace）: ProgramKind の版・鍵・frag の字（GLSL・WGSL）・画質 Low で環境マップへ戻す道。GL・WebGPU を呼ばない。
mod Render3d.TestScreenReflections {
    def specOf(): ShaderDoc.Spec =
        { name = "wet", cycleRate = 0.0, bindings = Nil,
          out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.2, g = 0.3, b = 0.4 }), alpha = ShaderDoc.Field.Const(1.0) }) }

    def glossy(): Scene3d.Material3d = Scene3d.material(specOf()) |> Scene3d.withMetallicRoughness(0.0, 0.1)

    def wet(): Scene3d.MaterialFields = Scene3d.materialFieldsOf(glossy() |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace))

    def dry(): Scene3d.MaterialFields = Scene3d.materialFieldsOf(glossy())

    def noPbr(): Scene3d.MaterialFields = Scene3d.materialFieldsOf(Scene3d.material(specOf()) |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace))

    def draw(): Render3d.MeshDraw =
        let mesh = Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil);
        { fields = Scene3d.instanceFieldsOf(Scene3d.meshInstance(mesh, Mat4.identity())), pose = None, poseRow = 0, culled = false }

    def kindOf(m: Scene3d.MaterialFields): Render3d.ProgramKey.ProgramKind =
        Render3d.ScenePlan.kindOf(false, Render3d.ProgramKey.defaultShaderVariant(), draw(), m)

    /// ScreenSpace で metallicRoughness のある材質だけが screenReflections の版になり、写しも読む（opaqueCopy）。EnvironmentMap の材質と、PBR の無い材質は今のまま。
    @Test
    def testKindFollowsReflectionsAndPbr(): Unit \ Assert =
        let pair = (m: Scene3d.MaterialFields) -> (Render3d.ProgramKey.screenReflectionsOfKind(kindOf(m)), Render3d.ProgramKey.opaqueCopyOfKind(kindOf(m)));
        Assert.assertEq(expected = ((true, true), (false, false), (false, false)), (pair(wet()), pair(dry()), pair(noPbr())))

    /// 映り込みを辿るだけの材質は奥が透ける読みを持たないので、SceneList の段は写し 1（映り込みだけ）になる。
    @Test
    def testScreenSpaceOnlyIsNotSeeThrough(): Unit \ Assert =
        Assert.assertFalse(force wet()#seesThrough)

    /// 鍵に +sr が付くのは映り込みを辿る版だけ（+oc も付く）。
    @Test
    def testKeysCarryTheFlag(): Unit \ Assert =
        let key = (m: Scene3d.MaterialFields) -> Render3d.ProgramKey.materialKey(m, kindOf(m));
        Assert.assertEq(expected = (true, true, false), (String.contains(substr = "+sr", key(wet())), String.contains(substr = "+oc", key(wet())), String.contains(substr = "+sr", key(dry()))))

    def glslFragment(m: Scene3d.MaterialFields): String =
        let kind = kindOf(m);
        Render3dGlsl.materialFragmentSource(ShaderGen.compile3dOpaqueCopy(m#spec, m#emission, m#metallicRoughnessShade, false, Render3d.ProgramKey.opaqueCopyOfKind(kind), Render3d.ProgramKey.screenReflectionsOfKind(kind)), kind)

    def wgslFragment(m: Scene3d.MaterialFields): String =
        let kind = kindOf(m);
        Render3dWgsl.materialFragmentSource(ShaderGen.Wgsl.compile3dOpaqueCopy(m#spec, m#emission, m#metallicRoughnessShade, false, 1, Render3d.ProgramKey.opaqueCopyOfKind(kind), Render3d.ProgramKey.screenReflectionsOfKind(kind)), kind)

    /// 映り込みを辿る材質の GLSL は写しの上で sg_ssr を呼び、確からしさを掛けた色と環境に残す割合を pbrAt へ渡す。辿らない材質は呼ばない。
    @Test
    def testGlslCallsTheTrace(): Unit \ Assert =
        let wetText = glslFragment(wet());
        let dryText = glslFragment(dry());
        Assert.assertEq(expected = (true, true, false, false),
                        (String.contains(substr = "sg_ssr(", wetText), String.contains(substr = "ssrColor", wetText),
                         String.contains(substr = "sg_ssr", dryText), String.contains(substr = "ssrKeep", dryText)))

    /// 辿る式は、歩数を写しの矩形の uniform から読み、二分 4 回・厚み 5% で組まれる（表の値を字で確かめる。表を替えたらこの期待値も替える）。
    @Test
    def testGlslTraceConstants(): Unit \ Assert =
        let text = glslFragment(wet());
        Assert.assertEq(expected = (true, true, true),
                        (String.contains(substr = "k <= int(uOpaqueCopyFrame.z);", text), String.contains(substr = "j < 4;", text), String.contains(substr = "probe.w * 0.05;", text)))

    /// 奥が透けるだけの材質（映り込みは環境マップ）は写しを読んでも、辿る関数 sg_ssr を字に持たない。
    @Test
    def testSeeThroughOnlyMaterialHasNoTraceFunction(): Unit \ Assert =
        let kind = Render3d.TestKind.pack({ opaqueCopy = true | Render3d.TestKind.unpack(kindOf(dry())) });
        let text = Render3dGlsl.materialFragmentSource(ShaderGen.compile3dOpaqueCopy(dry()#spec, dry()#emission, dry()#metallicRoughnessShade, false, Render3d.ProgramKey.opaqueCopyOfKind(kind), Render3d.ProgramKey.screenReflectionsOfKind(kind)), kind);
        Assert.assertEq(expected = (true, false), (String.contains(substr = "sg_copyRead", text), String.contains(substr = "sg_ssr", text)))

    @Test
    def testGlReusesRefinedUv(): Unit \ Assert =
        let src = ShaderGen.ssrSource();
        let has = text -> String.contains(substr = text, src);
        Assert.assertEq(expected = (true, true, false),
            (has("hitUv = probe.xy;"), has("hi = mid; hitUv = m.xy;"), has("sg_ssrProbe(hi,")))

    @Test
    def testSsrProbeReusesHitAndSkipsLowWeight(): Unit \ Assert =
        let src = wgslFragment(wet());
        let has = text -> String.contains(substr = text, src);
        Assert.assertEq(expected = (true, true, false, true),
            (has("origin + delta * t"), has("hi = mid; hitUv = m.xy;"), has("sg_ssrProbe(hi,"), has("if (confidence <")))

    /// 正射影（proj[3][3] == 1）は辿らず、GLSL も WGSL も早く返す。
    @Test
    def testTraceSkipsOrthographicProjection(): Unit \ Assert =
        Assert.assertEq(expected = (true, true), (String.contains(substr = "proj[3][3] == 1.0", glslFragment(wet())), String.contains(substr = "proj[3][3] == 1.0", wgslFragment(wet()))))

    def planner(): Render3d.ScenePlan.Planner \ IO = Render3d.ScenePlan.freshPlanner(Render3d.DrawMode.Instanced)

    def groupingOf(p: Render3d.ScenePlan.Planner, off: Bool): Render3d.ScenePlan.Grouping \ IO =
        Render3d.ScenePlan.grouping(p, Render3d.ScenePlan.freshTables(), _ -> false, _ -> true, false, Render3d.ProgramKey.defaultShaderVariant(), off)

    def placedKind(off: Bool): Render3d.ProgramKey.ProgramKind \ IO =
        match Render3d.ScenePlan.materialPlacement(groupingOf(planner(), off), draw(), wet())#surface {
            case Some((_, kind)) => kind
            case None            => kindOf(dry())
        }

    /// 画質 Low の場面（reflectionsOff）は、材質の置き場所の計画で ScreenSpace を外し（+sr も写しも無い版）、切らない場面は +sr のまま。
    @Test
    def testPlacementDropsScreenSpaceWhenOff(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = ((true, true), (false, false)), ((Render3d.ProgramKey.screenReflectionsOfKind(placedKind(false)), Render3d.ProgramKey.opaqueCopyOfKind(placedKind(false))), (Render3d.ProgramKey.screenReflectionsOfKind(placedKind(true)), Render3d.ProgramKey.opaqueCopyOfKind(placedKind(true)))))

    /// PBR の無い材質に ScreenSpace を付けると、知らせの鍵が控えられ、2 回目の置き場所の計画では出ない（鍵は 1 つだけ）。
    @Test
    def testNoPbrWarnsOnce(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let p = planner();
        let g = groupingOf(p, false);
        // WhyNot: 標準エラーの字を数えない — 同じ JVM で並んで走る試しも System.err を差し替えるので、知らせが別の試しの入れ物へ入って揺れる。
        discard Render3d.FakeGl.stderrOf(() -> { discard Render3d.ScenePlan.materialPlacement(g, draw(), noPbr()); discard Render3d.ScenePlan.materialPlacement(g, draw(), noPbr()) });
        Assert.assertEq(expected = Set#{ "@ssr-no-pbr:wet" }, Set.filter(k -> String.startsWith(prefix = "@ssr-no-pbr", k), Ref.get(p#sceneWarnedRef)))
    }

    /// 多層の波を履歴で安定させるときは、GL と WebGPU の両方で材質の粗さをそのまま使う。
    @Test
    def testTemporalWaterKeepsAuthoredRoughness(): Unit \ Assert =
        let m = wet();
        let kind = Render3d.TestKind.pack({ uv = true, normalMap = true, normalLayers = true, transmissionFresnel = true | Render3d.TestKind.unpack(kindOf(m)) });
        let gl = Render3dGlsl.materialFragmentSource(ShaderGen.compile3dOpaqueCopy(m#spec, m#emission, m#metallicRoughnessShade, false, true, true), kind);
        let wg = Render3dWgsl.materialFragmentSource(ShaderGen.Wgsl.compile3dOpaqueCopy(m#spec, m#emission, m#metallicRoughnessShade, false, 1, true, true), kind);
        Assert.assertEq(expected = (true, false, false),
            (Render3d.ProgramKey.temporalSsr(kind), String.contains(substr = "filteredMetalRough", gl),
             String.contains(substr = "filteredMetalRough", wg)))

    /// 法線マップを使う PBR だけが粗さを補正する。
    @Test
    def testSpecularFilterRequiresNormalMap(): Unit \ Assert =
        let m = wet();
        let kind = Render3d.TestKind.pack({ uv = true, normalMap = true | Render3d.TestKind.unpack(kindOf(m)) });
        let gl = Render3dGlsl.materialFragmentSource(ShaderGen.compile3dOpaqueCopy(m#spec, m#emission, m#metallicRoughnessShade, false, true, true), kind);
        let wg = Render3dWgsl.materialFragmentSource(ShaderGen.Wgsl.compile3dOpaqueCopy(m#spec, m#emission, m#metallicRoughnessShade, false, 1, true, true), kind);
        Assert.assertEq(expected = (true, true, false),
            (String.contains(substr = "dFdx(n)", gl), String.contains(substr = "dpdx(n)", wg),
             String.contains(substr = "filteredMetalRough", wgslFragment(m))))

    /// WGSL は camera の binding（r3dCamera）を frag に宣言し、textureLoad と textureSampleLevel だけで写しを読む（textureSample は使わない）。
    @Test
    def testWgslDeclaresTheCameraAndReadsWithoutImplicitDerivatives(): Unit \ Assert =
        let text = wgslFragment(wet());
        let dryText = wgslFragment(dry());
        Assert.assertEq(expected = (true, true, true, false, false),
                        (String.contains(substr = "r3dCamera.uView", text), String.contains(substr = "var<uniform> r3dCamera", text),
                         String.contains(substr = "textureSampleLevel(uOpaqueCopy", text), String.contains(substr = "textureSample(uOpaqueCopy", text),
                         String.contains(substr = "r3dCamera", dryText)))

    /// 候補ごとの、映り込みを辿る版か。
    def tracedOf(groups: List[Render3d.ScenePlan.Group]): List[Bool] =
        groups |> List.filterMap(g -> g#surface |> Option.map(mk -> Render3d.ProgramKey.screenReflectionsOfKind(snd(mk))))

    def placedWith(m: Scene3d.Material3d): Scene3d.Instance3d =
        let mesh = Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 5.0) :: Vec3.v3(1.0, 0.0, 5.0) :: Vec3.v3(0.0, 1.0, 5.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil);
        Scene3d.meshInstance(mesh, Mat4.identity()) |> Scene3d.withMaterial(m)

    def traced(): Scene3d.Material3d = glossy() |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace)

    def groupsOf(m: Scene3d.Material3d): List[Render3d.ScenePlan.Group] \ IO =
        fst(Render3d.ScenePlan.groupInstances(planner(), Render3d.ProgramKey.defaultShaderVariant(), _ -> false, _ -> true, false, placedWith(m) :: Nil))

    /// 映り込みを辿る不透明の物は、辿る版と環境マップ版の 2 つの候補になる。辿らない物と半透明の物は 1 つのまま。
    @Test
    def testReflectorIsAlsoDrawnWithTheEnvironmentMap(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (true :: false :: Nil, false :: Nil, 1),
                        (tracedOf(groupsOf(traced())), tracedOf(groupsOf(glossy())), List.length(groupsOf(traced() |> Scene3d.withAlphaBlend(true)))))

    def sceneWith(m: Scene3d.Material3d): Scene3d.Scene3dCmd =
        let camera = { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        { instances = placedWith(m) :: Nil | Scene3d.scene(camera, { x = 8.0, y = 8.0 }) }

    /// staticGroup の物も、辿る版と環境マップ版の 2 つの候補になる。
    @Test
    def testStaticGroupReflectorIsAlsoDrawnWithTheEnvironmentMap(): Unit \ {Assert, IO} =
        let (lit, _, _, _) = Render3d.ScenePlan.groupCarried(planner(), false, sceneWith(traced()), placedWith(traced()) :: Nil);
        Assert.assertEq(expected = true :: false :: Nil, tracedOf(lit))

    /// 奥行きの書き出しの場面は写しを作らないので、環境マップ版の候補を足さない。
    @Test
    def testDepthOutputDrawsReflectorOnce(): Unit \ {Assert, IO} =
        let scene = { output = Scene3d.Output.Depth({ near = 0.1, range = 10.0 }) | sceneWith(traced()) };
        let (lit, _, _, _) = Render3d.ScenePlan.groupCarried(planner(), false, scene, placedWith(traced() |> Scene3d.withDoubleSided(true)) :: Nil);
        Assert.assertEq(expected = 1, List.length(lit))

    /// MultiMesh は、環境マップ版の問い合わせを辿る版と別に持つ。
    @Test
    def testMultiMeshReflectorAsksForTheEnvironmentMap(): Unit \ {Assert, IO} =
        let mm = MultiMesh3d.build(draw()#fields#mesh, 2, _ -> Mat4.identity()) |> MultiMesh3d.withMaterial(traced());
        let grouped = Render3d.ScenePlan.groupScenes(planner(), { alphaToOne = false, poseRowLimit = 16 }, 1, { at = Vec2.zero(), clip = None, scene = { multiMeshes = mm :: Nil | sceneWith(glossy()) } } :: Nil);
        let prepass = grouped#scenes |> List.flatMap(s -> s#multis) |> List.filterMap(m -> m#prepass) |> List.map(p -> Render3d.ProgramKey.screenReflectionsOfKind(snd(fst(p))));
        Assert.assertEq(expected = false :: Nil, prepass)

    /// 辿る版の形だけの記録（前の engine の記録）からも、ブラウザ版の書き出しは環境マップ版の frag を作る。
    @Test
    def testRecordOfTheTracedShapeAlsoBuildsTheEnvironmentVersion(): Unit \ Assert =
        let names = (m: Scene3d.Material3d) -> Render3d.ShaderLibrary.requiredKeysOf(Render3d.ShaderLibrary.collectionKeysOf(sceneWith(m))) |> List.map(Render3d.ShaderSourceKey.toKeyString) |> List.toSet;
        Assert.assertEq(expected = Set.empty(), Set.difference(names(glossy()), names(traced())))

    /// 映り込みを辿る場面の記録は、写しの downsample の frag も作る。奥が透けるだけの場面は作らない。
    @Test
    def testOnlyTracedShapeBuildsTheDownsampleFragment(): Unit \ Assert =
        let names = (m: Scene3d.Material3d) -> Render3d.ShaderLibrary.requiredKeysOf(Render3d.ShaderLibrary.collectionKeysOf(sceneWith(m))) |> List.map(Render3d.ShaderSourceKey.toKeyString) |> List.toSet;
        Assert.assertEq(expected = (true, false), (Set.memberOf("screen.fs.opaque-copy-downsample", names(traced())), Set.memberOf("screen.fs.opaque-copy-downsample", names(glossy()))))

    /// 描き直しが同じ深度を通るよう、材質の頂点シェーダーは位置に invariant を付ける。
    @Test
    def testMaterialVertexPositionIsInvariant(): Unit \ Assert =
        let glsl = Render3dGlsl.litVertexSourceFor(false, Render3d.ProgramKey.defaultShaderVariant());
        let wgsl = Render3dWgsl.materialVertexSourceFor(true, false, false, false);
        Assert.assertEq(expected = (true, true), (String.contains(substr = "invariant gl_Position;", glsl), String.contains(substr = "@builtin(position) @invariant position", wgsl)))

    /// GPU の両方で最後の深度を使い、別の面の色を混ぜない。
    @Test
    def testDepthAwareReflection(): Unit \ Assert =
        let filtered = text -> String.contains(substr = "hitDepth = m.zw", text) and
            String.contains(substr = "abs(neighbor.a - hitDepth.y)", text) and
            String.contains(substr = "depthWeight * smoothness", text);
        Assert.assertTrue(filtered(glslFragment(wet())) and filtered(wgslFragment(wet())))
}
