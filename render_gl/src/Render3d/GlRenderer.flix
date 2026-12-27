// Render3d — 3D の場面（Scene3d.RenderCmd）を GL で深度つきで描く。メッシュの置き場・3D のプログラムを持つ。
// makeRenderer で Scene3dRenderer.Renderer として 2D の描き手へ渡り、2D の並びの z の 1 点で draw が呼ばれる。その中だけ深度で前後を決めて、GL の状態を元へ戻して返す。
// 座標の約束（左手系・表の面は時計回り）は engine の scene3d/Scene3d.flix の頭。
// 光の uniform は Render3d.Light・影の地図は Render3d.Shadow・材質のある置いた物と場面の絵は Render3d.Material（render_gl/src/Render3d/）・シェーダーの字は Render3dGlsl。
// 置いた物を batch に分けて並べる計画（GL を呼ばない）は Render3d.ScenePlan・不透明の batch の行は Render3d.SceneList・その行を GL で流すのは Render3d.GlRows。
//
// 光・かすみ・空の式の元は engine の LightModel3d の木。GLSL は木から作り（Render3dGlsl）、CPU の描き手は木から生成した関数を回す。
//   色 = 頂点の色 × tint × light。
//   材質のある物は 色 = fog(albedo × tint × light) + emission（頂点の色は掛けない）。cutout なら α < 材質のしきい値（既定 0.5）を捨てる。
//   材質の Tex は unit 0〜5（ShaderDoc.materialTexReads の並び・上限 Scene3d.Backend.maxMaterialTextures()）に貼り、材質を描いた後に
//   その unit の sampler を外して unit 0 へ戻す（ビルボードと 2D の面が unit 0 で読む）。法線マップは unit 6・スポットの影の地図は unit 7・太陽の影の地図は unit 13・
//   点光源の影の atlas は unit 14。
//   骨つきの物の joint 行列は unit 10 の絵（Render3d.GlRows.JointTexture・行の割り当ては Render3d.PoseRows）を頂点シェーダーが読む。行は prepare の中で 1 回だけ決めて MeshDraw に持たせる。
//   同じ形と材質の物は batch （Render3d.Batch）にして 1 回の instanced draw で描き、batch にならない物も instance 数 1 で同じプログラムで描く。world・法線の行列・tint・emissionIntensity・joint の行は
//   1 体ごとの値で、unit 11 の絵（Render3d.GlRows.Instancing・並びは Render3d.InstanceValues）を頂点シェーダーが uInstanceBase + gl_InstanceID で読む。
//   法線マップ（uv つきの形だけ）: T = normalize(T − N (N·T))・B = cross(N, T) × w・c = 絵の rgb・
//   m = ((c.x·2 − 1)·s, (c.y·2 − 1)·s, c.z·2 − 1)・n' = normalize(T m.x + B m.y + N m.z)。光の計算は n'、Spec の Normal は当てる前の N。
//   ビルボードの法線はカメラへ向く向き（−forward）。Output.Depth の灰色は目からの距離で (d − near) / range。
//   半透明（材質の blend）・両面（doubleSided）・空（sky）の約束は SoftRaster3d の頭と同じ:
//   描く順は 不透明（頂点の色 → 材質をプログラムごと）→ ビルボード（来た順の行）→ 半透明（計画 Render3d.ScenePlan が Scene3d.Backend.blendOrderOf で並べた行の順・深度は読むが書かない・
//   glBlendFuncSeparate(SRC_ALPHA, ONE_MINUS_SRC_ALPHA, ONE, ONE_MINUS_SRC_ALPHA)・出す α は材質の albedo.a）。
//   両面の材質は GL_CULL_FACE をその物だけ切り、裏の面（!gl_FrontFacing）は光の計算の法線を裏返す。
//   空は深度を消した後、深度を書かずに場面の矩形いっぱいの四角で塗る（向きは Scene3d.Backend.skyBasisOf・式は LightModel3d.skyModel）。
// 先に上げた物（Render3d.Preload）は、置き場の上限で捨てる順を後ろへ回す。形と絵は上限に足りなければそれらも捨てて 1 回知らせ、材質のプログラムは大きさの上限が無いので必ず守る。
pub mod Render3d.GlRenderer {
    import fge.gl.GlConst
    import fge.gl.GlContext
    import java.nio.FloatBuffer
    use Render3d.Internal.GlSceneSetup.{beginScene, drawSky, endScene}
    use Render3d.Internal.Eviction.{noteMaterialStreak, noteUploadStreak}
    use Render3d.Internal.GlEviction.{trimToBudget}
    use Render3d.Internal.GlPrograms.{programsOf}
    use Render3d.ShaderLibrary.{ShaderSources}
    use Render3d.Light.{lightDataOf}
    use Render3d.GlLight.{putLights}
    use Render3d.ProgramKey.{ShaderVariant, passVariantOf}
    use Render3d.Batch.{MeshBatch}
    use Render3d.ScenePlan.{PlanCaps, ScenePassSpec, coverageOf, groupScenesWith, planScenes}
    use Render3d.SceneList.{CarriedPart, SceneList, buildScenePasses, carriedSpanOf, contextOf, firstBillboardRowOf, firstBlendedRowOf}
    use Render3d.GlRows.{SceneInputs, SceneItem, SceneTarget, drawRows, uploadRows}
    use Render3d.GlShadow.{bindShadowMap, renderShadows, sweepShadowTargets, unbindShadowMap}
    use Render3d.Material.{MaterialTable}
    use Render3d.GlMaterial.{bindEnvironmentMap, releaseEnvironmentMap, resolveMaterials, sweepMaterials, sweepTextures3d}
    use Render3d.Counts.{BatchBreak, Counter, Phase, count, countDroppedLights, takeCounts, timed}
    use Render3d.Uniforms.{R3dUniform, UniformLocations, put1i}
    use Render3d.{CameraData, DrawMode, LightData, MaterialPass, PixelBox, ProgramUniforms, SceneShadows, ShaderSourceProvider, TextureBudget, TextureSource, clipBox, instanceTextureUnit, jointTextureUnit, matrixArray, readsTexture, sceneRect, textureBudgetOf}
    use Render3d.GlState.{State, planCapsOf, putDepthRange, putVec3, tablesOf, useMeshProgram, warnSceneOnce}

    /// 3D の描き手を、空の置き場で作る（textureBudget = 場面の絵の置き場の上限）。
    pub def fresh(textureBudget: TextureBudget, drawMode: DrawMode, shaders: ShaderSources): State \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { shaders = shaders, textureByteBudget = Int32.toInt64(Int32.max(1, textureBudget#megabytes)) * 1048576i64,
          textureCountBudget = Int32.max(1, textureBudget#count), meshes = Render3d.MeshTable.fresh(), meshEntriesRef = Ref.fresh(Global, Map.empty()),
          uploadStreak = Array#{0, 0, 0} @ Global, materialStreak = Array#{0, 0, 0} @ Global, programsRef = Ref.fresh(Global, None),
          skinnedRef = Ref.fresh(Global, None), skyRef = Ref.fresh(Global, None), screenPasses = Render3d.GlScreenPasses.fresh(),
          variantLitRef = Ref.fresh(Global, Map.empty()), variantBillboardRef = Ref.fresh(Global, Map.empty()),
          designTargets = Render3d.SceneTargets.fresh(), missingTexturesRef = Ref.fresh(Global, Set.empty()),
          materialsRef = Ref.fresh(Global, Map.empty()), retiredMaterialsRef = Ref.fresh(Global, Nil),
          thrashWarnedRef = Ref.fresh(Global, Set.empty()), timeHolder = Array#{0.0} @ Global,
          shadowMaps = Render3d.ShadowMaps.fresh(), shadowTargetsRef = Ref.fresh(Global, Map.empty()), textures3d = Render3d.TextureTable3d.fresh(), textureIdsRef = Ref.fresh(Global, Map.empty()),
          layoutsRef = Render3d.MaterialValues.freshLayouts(),
          materialSamplers = Array#{0, 0, 0, 0, 0, 0, 0, 0} @ Global,
          blankTexture = Array#{0} @ Global, blankDepthArray = Array#{0} @ Global, counts = Render3d.Counts.freshHolders(), preloadRef = Ref.fresh(Global, Render3d.Preload.empty()),
          joints = Render3d.GlRows.DataTexture.freshTextures(), instances = Render3d.GlRows.DataTexture.freshTextures(),
          planner = Render3d.ScenePlan.freshGlPlanner(drawMode), statics = Render3d.GlStatic.fresh(), multiCarry = Render3d.InstanceValues.freshMultiCarry() }
    }

    /// 2D の描き手へ渡す 3D の描き手を、空の置き場で作る。場面の絵の置き場の上限は config（project.json）から読む。
    /// シェーダーの字はその場で木から作る（環境変数 FLIX_GE_SHADER_VARIANTS があれば使った鍵を記録する・Render3d.ShaderLibrary.recordingFromEnv）。
    pub def makeRenderer(gl: GlContext, config: GameEngine.EngineConfig, drawMode: DrawMode): Scene3dRenderer.Renderer \ IO =
        makeRendererFrom(gl, config, drawMode, Render3d.ShaderLibrary.recordingFromEnv(Render3dShaders.makeRuntimeProvider()))

    /// makeRenderer の、シェーダーの字を provider から引く版（ブラウザの描き手は書き出しの時に作った表を渡す。記録しない）。
    // WhyNot: makeRenderer に provider の引数を足して 1 本にしない — ブラウザの束から木で字を作る道（makeRuntimeProvider）へ届くと、wasm に木と printer が残る。
    pub def makeRendererWith(gl: GlContext, config: GameEngine.EngineConfig, drawMode: DrawMode, provider: ShaderSourceProvider): Scene3dRenderer.Renderer \ IO =
        makeRendererFrom(gl, config, drawMode, Render3d.ShaderLibrary.withoutRecording(provider))

    def makeRendererFrom(gl: GlContext, config: GameEngine.EngineConfig, drawMode: DrawMode, shaders: ShaderSources): Scene3dRenderer.Renderer \ IO =
        let state = fresh(textureBudgetOf(config), drawMode, shaders);
        { prepare = (gen, textureOf, dest, cmds) -> prepareNumbered(gl, state, gen, textureOf, dest, cmds),
          endFrame = gen -> endFrame(gl, state, gen),
          takeCounts = () -> Render3d.ScenePlan.withRemadeCounts(state#planner, takeCounts(state#counts)),
          setDiagnostics = on -> Render3d.Counts.setEnabled(state#counts, on),
          readsTexture = readsTexture,
          preload = (gen, textureOf, cmd) -> Render3d.GlPreload.preload(gl, state, gen, textureOf, cmd),
          preloadWithin = (gen, textureOf, cmd, budgetMs) -> Render3d.GlPreload.preloadWithin(gl, state, gen, textureOf, cmd, budgetMs) }

    /// 場面を先に描いておき、番号で引いて描く形にする。
    pub def prepareNumbered(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                        dest: Scene3dRenderer.Dest, cmds: List[Scene3d.RenderCmd]): Scene3dRenderer.Prepared \ IO =
        if (List.isEmpty(cmds)) Scene3dRenderer.noScenes()
        else {
            let items = List.toVector(prepareScenes(gl, state, gen, textureOf, dest, cmds));
            { zIndexes = Vector.map(item -> item#cmd#scene#zIndex, items),
              draw = (vp, index) -> { let item = Vector.get(index, items); dest#measure(Render3d.GpuSpans.sceneSpanOf(item#cmd#scene), () -> drawItem(gl, state, gen, textureOf, vp, item)) } }
        }

    // ── 場面を描く（2D の並びの中から）──

    /// Design の解像度の場面を、そのテクスチャへ先に描いておく（2D の並びを描き始める前に呼ぶ）。
    /// dest#framebuffer = 描き終えた後に戻す描き先（今開いているレンダーターゲットか画面）・dest#format = その形式
    /// （Design の中継の描き先も同じ形式で作る — HDR の Pass の中で、中継だけ 0..1 に切られないように）。
    // WhyNot: 2D の並びの途中で FBO を替えて描かない — タイル型の GPU で描き先の出し入れが重く、viewport と scissor の戻し漏れも増える。
    def prepareScenes(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                      dest: Scene3dRenderer.Dest, cmds: List[Scene3d.RenderCmd]): List[SceneItem] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { counts = counts | _ } = state;
        let { samples = samples, measure = measure, framebuffer = framebuffer, format = format | _ } = dest;
        // 影の地図は全部の場面の姿勢を上げた後に描く — 影の道も同じ行を読む。
        let { plans = plans, lists = lists, materials = materials, jointTexture = jointTexture, instanceTexture = instanceTexture,
              shadowPasses = shadowPasses, carried = carried | _ } = timed(counts, Phase.Split, () -> planFrame(gl, state, gen, textureOf, samples, cmds));
        // 影の地図は Design の場面より先に描く — Design の場面の塗りがその地図を読む。
        let shadows = timed(counts, Phase.Shadows, () -> renderShadows(gl, state, gen, instanceTexture, measure, List.zip(shadowPasses, carried)));
        let designCount = Array#{0} @ Global;
        let shared = { materials = materials, jointTexture = jointTexture, instanceTexture = instanceTexture, framebuffer = framebuffer, samples = samples, format = format };
        let items = List.zip(List.zip(plans, lists), List.zip(shadows, carried))
            |> List.map(sceneItemOfPlan(gl, state, gen, textureOf, format, designCount, shared));
        let movedTarget = Array.get(0, designCount) > 0 or List.exists(hasShadowMap, shadows);
        if (movedTarget) gl.bindFramebuffer(GlConst.FRAMEBUFFER, framebuffer) else ();
        items
    }

    /// prepareScenes の、どの場面にも同じ inputs の欄。
    type alias SharedInputs = { materials = MaterialTable, jointTexture = Option[Int32], instanceTexture = Option[Int32], framebuffer = Int32, samples = Int32, format = RenderTarget.Format }

    /// 場面 1 つの計画・行・影の地図・持ち越した集まり（pls）から 2D の並びへ出す形（sceneItemOf）。
    def sceneItemOfPlan(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                        format: RenderTarget.Format, designCount: Array[Int32, Global], shared: SharedInputs,
                        pls: ((Render3d.ScenePlan.ScenePlan[MeshBatch], Render3d.SceneList.ScenePasses), (SceneShadows, List[Render3d.GlStatic.CarriedDraw]))): SceneItem \ IO =
        let ((plan, passes), (shadow, cs)) = pls;
        let inputs = { passes = passes, materials = shared#materials, shadows = shadow, jointTexture = shared#jointTexture,
                       instanceTexture = shared#instanceTexture, carried = cs, framebuffer = shared#framebuffer, samples = shared#samples, format = shared#format };
        sceneItemOf(gl, state, gen, textureOf, format, designCount, inputs, plan#cmd)

    /// s が影の地図を 1 枚でも持つか（描き先を替えた）。
    def hasShadowMap(s: SceneShadows): Bool = Option.nonEmpty(s#spot) or Option.nonEmpty(s#sun) or Option.nonEmpty(s#point)

    /// prepareScenes の前半の答え（どれも場面と同じ並び）。plans = 1 体ごとの値の番号を振った計画・lists = 場面の pass と行・
    /// shadowPasses = 影の地図の pass・carried = 持ち越した集まり。
    type alias FramePlan = {
        plans = List[Render3d.ScenePlan.ScenePlan[MeshBatch]], lists = List[Render3d.SceneList.ScenePasses], materials = MaterialTable,
        jointTexture = Option[Int32], instanceTexture = Option[Int32],
        shadowPasses = List[List[Render3d.ShadowMaps.ShadowPass]], carried = List[List[Render3d.GlStatic.CarriedDraw]]
    }

    /// 場面 cmds を計画し、行を組み、姿勢と 1 体ごとの値を上げる（samples = 描き先の標本の数）。
    def planFrame(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                  samples: Int32, original: List[Scene3d.RenderCmd]): FramePlan \ IO =
        let caps: PlanCaps = planCapsOf(gl, state);
        let tables: Render3d.SceneList.Tables = tablesOf(gl, state, gen, textureOf);
        let ready = (scene, g) -> Render3d.GlStatic.prepareAhead(gl,state,gen,tables,coverageOf(caps,samples,scene),scene,g);
        let cmds = if (state#planner#drawMode != Render3d.DrawMode.Instanced) original else
            List.map(Render3d.ScenePlan.StaticPlacement.prepare(state#planner#placement,gen,ready),original);
        let carried: List[List[Render3d.GlStatic.CarriedDraw]] = carriedOfCmds(gl, state, gen, tables, caps, samples, cmds);
        let grouped: Render3d.ScenePlan.Grouped = groupScenesWith(state#planner, caps, samples, perFrameOfCmds(cmds, carried));
        let materials: MaterialTable = resolveMaterials(gl, state, gen, grouped#requests);
        planGrouped(gl, state, gen, tables, caps, materials, grouped, carried)

    // WhyNot: planFrame の本文に後半を並べない — 計画・行・影の地図の呼び先と lambda が 1 つの本文へ展開され、planFrame の Simplifier が重い（下の 2 つも同じ）。
    @DontInline

    def planGrouped(gl: GlContext, state: State, gen: Int64, tables: Render3d.SceneList.Tables, caps: PlanCaps, materials: MaterialTable,
                    grouped: Render3d.ScenePlan.Grouped, carried: List[List[Render3d.GlStatic.CarriedDraw]]): FramePlan \ IO =
        let planner = state#planner;
        let (planned, rows) = planScenes(planner, caps, materials#orders, grouped);
        let joints = Render3d.GlRows.JointTexture.upload(gl, state, gen, rows);
        let (numbered, instances, values) = Render3d.GlRows.Instancing.upload(gl, state, gen, planned, grouped#members);
        let contexts = List.zipWith(contextOfPlan(tables), numbered, carried);
        let lists = List.zipWith(buildScenePasses(false), contexts, numbered);
        let shadowPasses = shadowPassesOf(planner, state#shadowMaps, gen, values, contexts, numbered);
        { plans = numbered, lists = lists, materials = materials, jointTexture = joints, instanceTexture = instances, shadowPasses = shadowPasses, carried = carried }

    @DontInline

    def carriedOfCmds(gl: GlContext, state: State, gen: Int64, tables: Render3d.SceneList.Tables, caps: PlanCaps, samples: Int32,
                      cmds: List[Scene3d.RenderCmd]): List[List[Render3d.GlStatic.CarriedDraw]] \ IO =
        List.map((cmd: Scene3d.RenderCmd) ->
            Render3d.GlStatic.carriedOf(gl, state, gen, tables, coverageOf(caps, samples, cmd#scene), cmd#scene), cmds)

    @DontInline

    def perFrameOfCmds(cmds: List[Scene3d.RenderCmd], carried: List[List[Render3d.GlStatic.CarriedDraw]]): List[(Scene3d.RenderCmd, List[Scene3d.Instance3d])] = List.zipWith(perFrameOfCmd, cmds, carried)

    // WhyNot: planFrame の lambda のまま置かない — 呼び先が lambda ごと planFrame へ展開され、planFrame の Simplifier が重い。
    @DontInline

    def perFrameOfCmd(cmd: Scene3d.RenderCmd, cs: List[Render3d.GlStatic.CarriedDraw]): (Scene3d.RenderCmd, List[Scene3d.Instance3d]) =
        (cmd, Render3d.StaticRows.perFrameOf(cmd#scene, List.map(c -> c#carried#rows, cs)))

    def contextOfPlan(tables: Render3d.SceneList.Tables, plan: Render3d.ScenePlan.ScenePlan[MeshBatch], carried: List[Render3d.GlStatic.CarriedDraw]): Render3d.SceneList.Context =
        Render3d.SceneList.withCarriedCopyOf(List.map(c -> c#carried#rows#list, carried), contextOf(tables, plan#cmd#scene))

    @DontInline

    def shadowPassesOf(planner: Render3d.ScenePlan.Planner, table: Render3d.ShadowMaps.Table, gen: Int64, values: Option[FloatBuffer],
                       contexts: List[Render3d.SceneList.Context], numbered: List[Render3d.ScenePlan.ScenePlan[MeshBatch]]): List[List[Render3d.ShadowMaps.ShadowPass]] \ IO =
        let shadowUses = Render3d.ShadowMaps.assign(planner, table, gen, List.map(plan -> plan#shadowPlans, numbered));
        // 描く物が 1 体も無い prepare は値の入れ物が無い。鍵が読む物の数も 0 なので、空の入れ物を渡す。
        let out = Option.getWithDefault(FloatBuffer.allocate(0), values);
        List.zipWith((ctxUses, plan) -> {
            let ctx = fst(ctxUses);
            Render3d.ShadowMaps.withContentKeys(out, ctx#naming#source#textureOf, Render3d.ShadowMaps.buildPasses(ctx, snd(ctxUses), plan))
        }, List.zip(contexts, shadowUses), numbered)

    /// 場面 cmd を 2D の並びへ出す形にする。Design の場面はここで描き先へ描き、designCount（このコマの Design の場面の数）を 1 つ進める。
    def sceneItemOf(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                    format: RenderTarget.Format, designCount: Array[Int32, Global], inputs: SceneInputs, cmd: Scene3d.RenderCmd): SceneItem \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let target = match cmd#scene#resolution {
            case Scene3d.Resolution.Native => SceneTarget.Native(inputs)
            case Scene3d.Resolution.Design =>
                let index = Array.get(0, designCount);
                Array.put(index + 1, 0, designCount);
                SceneTarget.Design(renderDesign(gl, state, gen, textureOf, (index, format), inputs, cmd))
        };
        { cmd = cmd, target = target }
    }

    /// 場面 1 つを 2D の並びの中で描く。描き終えたら viewport を vp へ、scissor を切り、blend を Normal へ戻す。
    def drawItem(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                 vp: Scene3dRenderer.Viewport, item: SceneItem): Unit \ IO =
        let scene = item#cmd#scene;
        let rect = sceneRect(vp, item#cmd);
        let scissor = clipBox(vp, rect, item#cmd#clip);
        if (rect#width <= 0 or rect#height <= 0 or scissor#width <= 0 or scissor#height <= 0) ()
        else match item#target {
            case SceneTarget.Native(inputs)       => timed(state#counts, Phase.Draw, () -> drawScene(gl, state, gen, textureOf,
                                                         { viewport = rect, scissor = scissor, fillBackground = true, target = inputs#framebuffer, samples = inputs#samples, format = inputs#format }, inputs, scene))
            case SceneTarget.Design(Some(target)) => blitDesign(gl, state, rect, scissor, target)
            case SceneTarget.Design(None)         => ()
        };
        gl.viewport(vp#x, vp#y, vp#width, vp#height);
        gl.disable(GlConst.SCISSOR_TEST);
        gl.enable(GlConst.BLEND);
        RenderSprite.applyBlend(gl, DrawCmd.BlendMode.Normal)

    /// Design の場面を design px の FBO に透明から描く。大きさが 0 以下なら None。1 画素に満たない辺は CPU の描き手と同じ 1 画素で描く。
    def renderDesign(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                     slot: (Int32, RenderTarget.Format), inputs: SceneInputs, cmd: Scene3d.RenderCmd): Option[RenderTargetGl.Entry] \ IO =
        let w = Int32.max(1, Num.floorInt(cmd#scene#size#x + 0.5));
        let h = Int32.max(1, Num.floorInt(cmd#scene#size#y + 0.5));
        if (cmd#scene#size#x <= 0.0 or cmd#scene#size#y <= 0.0) None
        else {
            let target = designTarget(gl, state, gen, slot, w, h);
            RenderTargetGl.bind(gl, target);
            let full = { x = 0, y = 0, width = w, height = h };
            gl.viewport(0, 0, w, h);
            gl.disable(GlConst.SCISSOR_TEST);
            gl.clearColor(0.0f32, 0.0f32, 0.0f32, 0.0f32);
            gl.clear(GlConst.COLOR_BUFFER_BIT);
            timed(state#counts, Phase.Draw, () -> drawScene(gl, state, gen, textureOf, { viewport = full, scissor = full, fillBackground = true, target = RenderTargetGl.drawFramebuffer(target), samples = 1, format = snd(slot) }, inputs, cmd#scene));
            gl.disable(GlConst.SCISSOR_TEST);
            Some(target)
        }

    /// (番号, 形式) の Design の描き先（寿命の表 Render3d.SceneTargets。大きさが変わったら作り直し、古い方は捨てる）。gen = 今の世代。
    /// WhyNot: 鍵を番号だけにしない — 画面（Rgba8Unorm）と HDR の Pass で同じ番号の場面を描くと、コマごとに作り直しが続く。
    /// 鍵の形式は Format の名前（Map の鍵には Order が要り、Format は Eq と ToString だけを持つ）。
    def designTarget(gl: GlContext, state: State, gen: Int64, slot: (Int32, RenderTarget.Format), w: Int32, h: Int32): RenderTargetGl.Entry \ IO =
        let (index, format) = slot;
        let shape = { width = w, height = h, format = format, samples = 1 };
        let { designTargets = designTargets, counts = counts | _ } = state;
        let (target, made) = Render3d.SceneTargets.ensure(designTargets, designAllocator(gl), gen, (index, ToString.toString(format)), shape);
        if (made) count(counts, Counter.TargetRebuilds, 1) else ();
        target

    def designAllocator(gl: GlContext): Render3d.SceneTargets.Allocator[RenderTargetGl.Entry] =
        { create = shape -> RenderTargetGl.create(gl, shape#width, shape#height, shape#format), destroy = e -> RenderTargetGl.destroy(gl, e) }

    /// Design の FBO のテクスチャを、場面の矩形へ最も近い画素で α で重ねる。FBO の色は α を掛けた後の値として重ねる
    /// （GL_ONE, GL_ONE_MINUS_SRC_ALPHA）: 透明から描いた FBO に半透明を重ねると、色は src × α・α は α になるため。
    /// 半透明の無い場面の FBO の画素は α が 0（色も 0）か 1 なので、Normal で重ねた時と 1 bit も同じ。
    def blitDesign(gl: GlContext, state: State, rect: PixelBox, scissor: PixelBox, target: RenderTargetGl.Entry): Unit \ IO =
        let programs = programsOf(gl, state);
        if (programs#blit#program == 0) ()
        else {
            gl.viewport(rect#x, rect#y, rect#width, rect#height);
            gl.enable(GlConst.SCISSOR_TEST);
            gl.scissor(scissor#x, scissor#y, scissor#width, scissor#height);
            // WhyNot: R32Float の描き先へ blend で重ねない — WebGL2 は EXT_float_blend が無いと float32 の描き先への blend を誤りにする（奥行きは置き換えで描く）。
            if (target#storedFormat == RenderTarget.Format.R32Float) gl.disable(GlConst.BLEND)
            else {
                gl.enable(GlConst.BLEND);
                gl.blendFunc(GlConst.ONE, GlConst.ONE_MINUS_SRC_ALPHA)
            };
            gl.useProgram(programs#blit#program);
            gl.activeTexture(GlConst.TEXTURE0);
            gl.bindTexture(GlConst.TEXTURE_2D, target#tex);
            gl.bindVertexArray(programs#quadVao);
            put1i(gl, programs#blit#locs, R3dUniform.Image, 0);
            gl.drawArrays(GlConst.TRIANGLES, 0, 6);
            gl.bindVertexArray(0);
            gl.useProgram(0)
        }

    // ── 1 つの場面 ──

    /// 場面 1 つを、今 bind されている描き先の area へ描く。描き終えたら深度・カリングを切り、blend・program・VAO を戻す。
    /// viewport と scissor は呼ぶ側が戻す。stencil には触らない（mask 付きの Shader 面が使う）。
    def drawScene(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                  area: SceneArea, inputs: SceneInputs, scene: Scene3d.Scene3dCmd): Unit \ IO =
        if (area#target == 0 and (Render3d.GlVolumes.hasGlVolumes(scene#rayVolumes) or List.exists(pl -> Render3d.SceneList.hasCopyRowsWith(snd(pl), carriedListsOf(inputs)), inputs#passes))) drawSceneInternally(gl, state, gen, textureOf, area, inputs, scene)
        else drawSceneTo(gl, state, gen, textureOf, area, inputs, scene)

    /// 場面を描く矩形。target = 描き先の FBO（0 は窓）・samples = その標本の数。
    type alias SceneArea = { viewport = PixelBox, scissor = PixelBox, fillBackground = Bool, target = Int32, samples = Int32, format = RenderTarget.Format }

    /// 写しを読む材質のある場面を、窓へ直に描く代わりに内側の描き先（標本なし・DEPTH24_STENCIL8）へ描き、終えたら窓の scissor の中へ写す。
    /// 窓に前から描いてある物は描く前に内側へ写して、重ねて描く場面（背景も空も無い）が窓の上のまま重なるようにする。
    // WhyNot: 窓の深度を直に読まない — 窓の深度の形式は機種で違い、glBlitFramebuffer は深度の形式が同じでないと INVALID_OPERATION になる。
    // WhyNot: 写しを読む材質が視錐台の中にあるかで内側へ描くかを決めない — 水が画面を出入りするたびに描き先が替わり、縁がコマごとに揺れる。
    def drawSceneInternally(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                            area: SceneArea, inputs: SceneInputs, scene: Scene3d.Scene3dCmd): Unit \ IO =
        let { viewport = viewport, scissor = scissor | _ } = area;
        let inner = designTarget(gl, state, gen, (-1, RenderTarget.Format.Rgba8Unorm), viewport#width, viewport#height);
        let local = { x = scissor#x - viewport#x, y = scissor#y - viewport#y, width = scissor#width, height = scissor#height | scissor };
        let copyRegion = (readFbo: Int32, drawFbo: Int32, a: PixelBox, b: PixelBox) -> {
            gl.disable(GlConst.SCISSOR_TEST);
            gl.bindFramebuffer(GlConst.READ_FRAMEBUFFER, readFbo);
            gl.bindFramebuffer(GlConst.DRAW_FRAMEBUFFER, drawFbo);
            gl.blitFramebuffer(a#x, a#y, a#x + a#width, a#y + a#height, b#x, b#y, b#x + b#width, b#y + b#height, GlConst.COLOR_BUFFER_BIT, GlConst.NEAREST)
        };
        copyRegion(0, inner#fbo, scissor, local);
        gl.bindFramebuffer(GlConst.FRAMEBUFFER, inner#fbo);
        drawSceneTo(gl, state, gen, textureOf,
                    { viewport = { x = 0, y = 0, width = viewport#width, height = viewport#height | viewport }, scissor = local, target = inner#fbo, samples = 1 | area },
                    { framebuffer = inner#fbo | inputs }, scene);
        copyRegion(inner#fbo, 0, local, scissor);
        gl.bindFramebuffer(GlConst.FRAMEBUFFER, 0)

    def drawSceneTo(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                    area: SceneArea, inputs: SceneInputs, scene: Scene3d.Scene3dCmd): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { timeHolder = timeHolder, counts = counts, planner = planner | _ } = state;
        let { time = time, sky = sky, environment = environment, textures = sceneTextures, camera = sceneCamera | _ } = scene;
        let { viewport = viewport, scissor = scissor, fillBackground = fillBackground | _ } = area;
        let { shadows = shadows, framebuffer = framebuffer | _ } = inputs;
        Array.put(time, 0, timeHolder);
        discard programsOf(gl, state);
        let background = if (fillBackground and Option.isEmpty(sky)) environment#background else None;
        let variant = passVariantOf(scene);
        let aoMask = if (variant#ambientOcclusion) Some(Render3d.GlScreenPasses.renderMask(gl, state, textureOf, viewport, framebuffer, scene)) else None;
        beginScene(gl, viewport, scissor, background);
        let source = { textureOf = textureOf, own = sceneTextures |> List.map(t -> (Texture3d.name(t), t)) |> List.toMap };
        let environmentLevels = bindEnvironmentMap(gl, state, gen, source, scene);
        Render3d.GlMaterial.bindBakedAtlases(gl, state, gen, source, scene);
        if (fillBackground) drawSky(gl, state, viewport, scene) else ();
        noteDroppedLights(state, scene);
        Render3d.ScenePlan.noteStaticGroupHint(planner, Render3d.StaticRows.itemCountOf(scene), scene);
        let camera = cameraOf(viewport, scene, environmentLevels, shadows, variant);
        let (bakedSlots, bakedMoving) = Render3d.Shadow.bakedCountsOf(camera#shadows#point |> Option.map(p -> p#baked) |> Option.getWithDefault(Vector.empty()));
        Render3d.Counts.count(counts, Render3d.Counts.Counter.BakedSlots, bakedSlots);
        Render3d.Counts.count(counts, Render3d.Counts.Counter.BakedMovingSlots, bakedMoving);
        let held = Render3d.Material.freshHeldTextures();
        uploadSceneRows(gl, state, gen, source, held, inputs, scene);
        let copy = if (area#target != 0) Some({ source = area#target, rect = viewport, scissor = scissor, msaa = if (area#samples > 1) Some(area#format) else None }) else None;
        let ctx = { camera = camera, eye = sceneCamera#eye, source = source, billboard = Render3d.GlVariantPrograms.billboardProgramFor(gl, state, variant), scene = scene,
                    aoMask = aoMask, held = held, copy = copy };
        let (callsBefore, meshBefore) = Render3d.Counts.drawCallsSoFar(counts);
        if (Render3d.GpuSpans.skipsColorDraws()) ()
        else if (Render3d.ScreenPasses.isShown(scene)) aoMask |> Option.forEach(Render3d.GlScreenPasses.drawShow(gl, state, viewport, scene))
        else {
            let visible = Render3d.ScenePlan.StaticPlacement.visible(planner#placement, scene, inputs#carried);
            drawPasses(gl, state, gen, ctx, { carried = visible | inputs })
        };
        let (callsAfter, meshAfter) = Render3d.Counts.drawCallsSoFar(counts);
        Render3d.ScenePlan.noteDrawCallHint(planner, callsAfter - callsBefore, meshAfter - meshBefore);
        releaseEnvironmentMap(gl, scene);
        Render3d.GlMaterial.releaseBakedAtlases(gl, scene);
        endScene(gl)
    }

    /// 場面 scene を viewport へ描く時の目と光の値（environmentLevels = 環境マップの段の数・bindEnvironmentMap）。
    def cameraOf(viewport: PixelBox, scene: Scene3d.Scene3dCmd, environmentLevels: Int32, shadows: SceneShadows, variant: ShaderVariant): CameraData \ IO =
        let sceneCamera = scene#camera;
        let picked = Scene3d.Backend.pickLights(scene);
        let lights = Render3d.Light.withScreenAo(viewport#width, viewport#height, scene, withTargetRect(viewport, ScreenEffects3d.ReflectionTrace.ssrSteps(), lightDataOf(picked, environmentLevels)));
        let view = matrixArray(Camera3d.viewMatrix(sceneCamera));
        let proj = matrixArray(Camera3d.projectionMatrix(sceneCamera, Scene3d.aspectOf(scene)));
        { view = view, proj = proj, lights = lights, shadows = shadows, variant = variant, shaderParams = scene#shaderParams }

    /// 場面の joint texture と 1 体ごとの値のテクスチャを貼り、持ち越した集まりの行と場面の行の形と絵を上げる。
    def uploadSceneRows(gl: GlContext, state: State, gen: Int64, source: TextureSource, held: Render3d.Material.HeldTextures, inputs: SceneInputs,
                        scene: Scene3d.Scene3dCmd): Unit \ IO =
        let carried = inputs#carried;
        Render3d.GlRows.DataTexture.bind(gl, jointTextureUnit(), inputs#jointTexture);
        Render3d.GlRows.DataTexture.bind(gl, instanceTextureUnit(), inputs#instanceTexture);
        Render3d.GlStatic.setTime(scene#time, carried);
        carried |> List.forEach(Render3d.GlStatic.upload(gl, state, gen, source, held, inputs));
        Render3d.Counts.countInstances(state#counts, 0, List.sumWith(c -> c#carried#rows#combinedAway, carried));
        Render3d.StaticRows.countKinds(state#counts, scene);
        uploadRows(gl, state, gen, source, held, inputs, Render3d.StaticRows.itemCountOf(scene) + Render3d.StaticRows.multiMeshCountOf(scene))

    def drawPasses(gl: GlContext, state: State, gen: Int64, ctx: PassContext, inputs: SceneInputs): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        inputs#passes |> List.forEach(match (spec, list) -> drawPass(gl, state, gen, ctx, MutSet.empty(Global), inputs, spec, list))
    }

    /// 光の値 d の psxTarget を、描き先の矩形 viewport（GL の左下が原点の画素）にする（PS1 風の変種のディザの格子と頂点の丸めの描き先）。
    /// copyFrame は写しを読む材質の矩形で、3 つ目に映り込みを辿る歩数 steps を入れる・4 つ目に写しのmipの一番小さい段を入れる（幅と高さは写しの絵の大きさから分かる）。
    def withTargetRect(viewport: PixelBox, steps: Int32, d: LightData): LightData \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { psxTarget = Array#{ Int32.toFloat32(viewport#x), Int32.toFloat32(viewport#y), Int32.toFloat32(viewport#width), Int32.toFloat32(viewport#height) } @ Global,
          copyFrame = Array#{ Int32.toFloat32(viewport#x), Int32.toFloat32(viewport#y), Int32.toFloat32(steps), Int32.toFloat32(ScreenEffects3d.ReflectionTrace.ssrBlurTopLevel(viewport#width, viewport#height)) } @ Global | d }
    }

    /// drawPass が場面 1 つの中で pass をまたいで使う物。billboard = ビルボードのプログラム・aoMask = SSAO の mask の絵（+ao の場面だけ）・
    /// held = この場面で引いた材質の絵（Render3d.Material.HeldTextures）。
    pub type alias PassContext = { camera = CameraData, eye = Vec3.Vec3, source = TextureSource, billboard = ProgramUniforms, scene = Scene3d.Scene3dCmd,
                               aoMask = Option[Int32], held = Render3d.Material.HeldTextures, copy = Option[CopySource] }

    /// 写しを作る元。source = 場面の描き先の FBO・rect = 場面の矩形・scissor = 描く範囲・msaa = 描き先が標本つきなら、その色の形式。
    type alias CopySource = { source = Int32, rect = PixelBox, scissor = PixelBox, msaa = Option[RenderTarget.Format] }

    /// 写しを作って貼る（traced = 写しを読む物に、映り込みを辿る物があるか。あれば、粗い面が読む mip も作る・needed = 写しを読む行の描く物が 1 つでも視錐台の中にあるか。無いコマと、RGBA16F に描けない機種は、何も無い写しのまま）。
    pub def bindOpaqueCopy(gl: GlContext, state: State, ctx: PassContext, needed: Bool, traced: Bool): Unit \ IO =
        if (not needed) ()
        else ctx#copy |> Option.forEach(c ->
            Render3d.GlOpaqueCopy.make(gl, state, c#source, c#rect, c#scissor, c#msaa, ctx#camera#proj,
                                       if (traced) ScreenEffects3d.ReflectionTrace.ssrBlurTopLevel(c#rect#width, c#rect#height) else 0) |> Option.forEach(tex -> Render3d.GlOpaqueCopy.bind(gl, tex)))

    /// 場面の pass spec の行 list を描く（形は uploadRows で上げてある）。色の pass は不透明の行 → ビルボードの行 → 半透明の行・奥行きの書き出しは不透明の行 → ビルボードの行。
    /// 持ち越した集まり（inputs#carried）の行は、不透明の行の前に描く（Render3d.GlStatic の頭）。
    // WhyNot: ビルボードの灰色と空の白を spec でなく scene#output で決めたままにする — 場面の pass が 1 つで spec と output が 1 対 1（空は行になっていない）。
    def drawPass(gl: GlContext, state: State, gen: Int64, ctx: PassContext, ready: Render3d.GlRows.PassPrograms,
                 inputs: SceneInputs, spec: ScenePassSpec, list: SceneList): Unit \ IO =
        let camera = ctx#camera;
        match spec {
            case ScenePassSpec.Color =>
                bindShadowMap(gl, inputs#shadows);
                Render3d.GlScreenPasses.bindMask(gl, ctx#aoMask);
                Render3d.GlColorPass.drawColorRows(gl, state, gen, ctx, ready, inputs, list);
                Render3d.GlScreenPasses.bindMask(gl, ctx#aoMask |> Option.map(_ -> 0));
                unbindShadowMap(gl, state, inputs#shadows)
            case ScenePassSpec.DepthOut(dr) =>
                drawCarriedRows(gl, state, gen, ctx, MaterialPass.Depth(dr), ready, inputs, CarriedPart.Whole);
                drawRows(gl, state, gen, camera, MaterialPass.Depth(dr), ctx#eye, ctx#source, ready, ctx#held, inputs, list);
                drawBillboards(gl, state, ctx#billboard, camera, ctx#scene, list)
        }

    /// 場面の持ち越した集まりの行（写しを読む行があるかの判定に渡す）。
    pub def carriedListsOf(inputs: SceneInputs): List[SceneList] = List.map(c -> c#carried#rows#list, inputs#carried)

    /// 持ち越した集まりの part の範囲を描く（範囲が空の集まりは bind もしない）。
    pub def drawCarriedRows(gl: GlContext, state: State, gen: Int64, ctx: PassContext, pass: MaterialPass, ready: Render3d.GlRows.PassPrograms, inputs: SceneInputs, part: CarriedPart): Unit \ IO =
        let drawn = inputs#carried |> List.filter(c -> { let (first, end) = carriedSpanOf(part, c#carried#rows#list); first < end });
        Render3d.GlStatic.withValues(gl, inputs#instanceTexture, c -> {
            let rows = c#carried#rows#list;
            let (first, end) = carriedSpanOf(part, rows);
            Render3d.GlRows.drawRowsSpan(gl, state, gen, ctx#camera, pass, ctx#eye, ctx#source, ready, ctx#held, Render3d.GlStatic.inputsOf(inputs, c), rows, first, end)
        }, drawn)

    /// 画面のコマを描き終えた後に 1 回呼ぶ。上限を超えた分のメッシュを捨て、毎コマの作り直しを知らせる。
    // WhyNot: しばらく使わなかった形を捨てない — たまにしか出ない物（蹴りの脚・手榴弾）を出すたびに上げ直し、そのコマが跳ねる。
    //   毎コマ新しい形を作るゲームは、上限で古い物から押し出される。
    pub def endFrame(gl: GlContext, state: State, gen: Int64): Unit \ IO =
        let { counts = counts | _ } = state;
        timed(counts, Phase.EndFrame, () -> endFrameNow(gl, state, gen))

    def endFrameNow(gl: GlContext, state: State, gen: Int64): Unit \ IO =
        let { uploadStreak = uploadStreak, materialStreak = materialStreak, planner = planner, designTargets = designTargets,
              joints = joints, instances = instances, textures3d = textures3d, statics = statics, meshes = meshes | _ } = state;
        noteUploadStreak(uploadStreak);
        noteMaterialStreak(materialStreak);
        Render3d.ScenePlan.endPlannerFrame(planner);
        sweepMaterials(gl, state, gen);
        sweepShadowTargets(gl, state, gen);
        discard Render3d.SceneTargets.sweep(designTargets, designAllocator(gl), gen);
        sweepTextures3d(gl, state, gen);
        Render3d.GlRows.DataTexture.endFrame(gl, joints, gen);
        Render3d.GlRows.DataTexture.endFrame(gl, instances, gen);
        discard trimToBudget(gl, state, gen);
        // WhyNot: 捨てた絵の番号で持ち越した集まりを外さない — GL は材質の絵を描く時に名前で引き（Render3d.Material）、持ち越した行の絵の番号を読まない。
        discard Render3d.TextureTable3d.takeDropped(textures3d);
        Render3d.GlStatic.endFrame(gl, statics, gen, Render3d.MeshTable.takeDropped(meshes))

    /// 行 list のビルボードの行（firstBillboardRowOf から firstBlendedRowOf の前まで・同じ絵の板の並び）を描く（drawBillboardRuns）。
    pub def drawBillboards(gl: GlContext, state: State, p: ProgramUniforms, camera: CameraData, scene: Scene3d.Scene3dCmd, list: SceneList): Unit \ IO =
        let first = firstBillboardRowOf(list);
        let end = firstBlendedRowOf(list);
        if (first >= end or p#program == 0) ()
        else {
            let locs = p#locs;
            // WhyNot: ビルボードに裏の面の間引き（GL_CULL_FACE）を掛けない — 四角はいつもカメラを向くので裏は来ず、頂点の巻き方を合わせる手間だけが増える。
            gl.disable(GlConst.CULL_FACE);
            useMeshProgram(gl, p, camera#view, camera#proj);
            putLights(gl, locs, camera#lights);
            Render3d.GlShadow.putSunShadow(gl, locs, camera#shadows#sun);
            putVec3(gl, locs, R3dUniform.Right, Camera3d.right(scene#camera));
            putVec3(gl, locs, R3dUniform.Up, Camera3d.up(scene#camera));
            put1i(gl, locs, R3dUniform.RightPerBillboard, 0);
            putVec3(gl, locs, R3dUniform.Facing, Vec3.mul(Camera3d.forward(scene#camera), -1.0));
            putBillboardOutput(gl, locs, scene#output);
            Render3d.GlRows.drawBillboardRuns(gl, state, list, BatchBreak.Billboard);
            gl.enable(GlConst.CULL_FACE)
        }

    def putBillboardOutput(gl: GlContext, locs: UniformLocations, output: Scene3d.Output): Unit \ IO =
        match output {
            case Scene3d.Output.Color => put1i(gl, locs, R3dUniform.DepthOut, 0)
            case Scene3d.Output.Depth(dr) =>
                put1i(gl, locs, R3dUniform.DepthOut, 1);
                putDepthRange(gl, locs, dr)
        }

    /// 場面 1 つで上限を超えて落とした光を数え、種類ごとに初めての時だけ知らせる（景色の拡散の光の知らせも同じ口で出す）。
    def noteDroppedLights(state: State, scene: Scene3d.Scene3dCmd): Unit \ IO =
        countDroppedLights(state#counts, scene);
        (Scene3d.Backend.droppedLightsWarnings(scene) ::: Scene3d.Internal.SkyIrradiance.warningsOf(scene)) |> List.forEach(kl -> warnSceneOnce(state, fst(kl), snd(kl)))
}
