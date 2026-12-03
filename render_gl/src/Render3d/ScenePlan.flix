// Render3d.ScenePlan — 3D の描き手（Render3d）の、prepare の中で場面を描く物へ分ける所（計画の側。GL を呼ばない）。描く順（半透明の物の遠い順も）と姿勢の行はここで決まる。約束は Render3d.flix の頭。
// WhyNot: backend を計画の中から呼ばない — 計画が GL を知ることになり、WebGPU の backend が同じ計画を使えない。描き先の能力と材質の答えは値で受け取る（groupScenes の後・planScenes の前に backend が材質を引く）。
mod Render3d.ScenePlan {
    import java.lang.Integer
    import java.lang.Object
    import java.util.HashMap
    import java.util.IdentityHashMap
    import java.util.Objects
    import java.lang.ref.WeakReference
    use Render3d.{DrawMode, MeshDraw, ShadowCaster, ShadowLight, ShadowPlan, maxShadowMapSize, maxShadowPcfRadius}
    use Render3d.ProgramKey.{ProgramKind, ShaderVariant, defaultShaderVariant}
    use Render3d.Batch.{BatchKey, MaterialBatch, SpanBatch, batchKeyOf}
    use Render3d.PoseRows.{PoseRows, noRows, withPoseRow}

    /// 計画の側の状態（GL の物を持たない）。drawMode = 置いた物の描き方・sceneWarnedRef = 場面について知らせ済みの鍵（見つからない絵・上限を超えた材質と光・
    /// 場面の絵の置き場あふれ・空・lightmap・uv の無い法線マップ）・skinWarnedRef = ジョイントの数の食い違いを知らせた形（contentHash）・shadowWarnedRef = 影について知らせ済みの種類・
    /// crowdedScenesRef = 置いた物が多いのに staticGroup の無い場面が続いた数（noteStaticGroupHint）・
    /// shapeSplitScenesRef = draw call が多く、その半分超が形の違いで分かれた場面が続いた数（noteDrawCallHint）・
    /// sameShapeScenesRef = instances に同じ形と材質の物が多い場面が続いた数（noteSameShapeHint）・
    /// spreadScenesRef = 散らばりすぎた MultiMesh のある場面が続いた数（Render3d.MultiMeshPlan.noteSpreadHint）・
    /// verified = 候補の頭の材質が聞いた材質と同じ GLSL を生むと確かめた組の、コマをまたぐ控え（verifiedHandle）・
    /// shapes = 候補の頭の形と同じ頂点と確かめた形の組の、コマをまたぐ控え（levelOf）・
    /// remade = 同じ中身の作り直しの数 [今のコマの材質（noteRemadeMaterials）, 材質の続いたコマ, 前に引き取ってからの材質, 前に引き取ってからの集まり（noteRemadeGroup）]・
    /// combineMode = 集まりを繋ぐ時の繋ぎ方（Scene3d.StaticBatch.CombineMode。頂点の tint を読めるのは GL の描き手だけなので freshGlPlanner だけが旗を立てる）。
    pub type alias Planner = {
        drawMode = DrawMode, combineMode = Scene3d.StaticBatch.CombineMode, sceneWarnedRef = Ref[Set[String], Static], skinWarnedRef = Ref[Set[String], Static], shadowWarnedRef = Ref[Set[String], Static],
        crowdedScenesRef = Ref[Int32, Static], shapeSplitScenesRef = Ref[Int32, Static], sameShapeScenesRef = Ref[Int32, Static], spreadScenesRef = Ref[Int32, Static],
        verified = IdentityCache.IdentityCache, shapes = Render3d.ContentMatch.Checked, remade = Array[Int32, Static]
    }

    /// 旗の無い繋ぎ方の計画の状態（WebGPU の描き手とテスト）。
    pub def freshPlanner(drawMode: DrawMode): Planner \ IO = plannerWith({ vertexTints = false, sharedShapes = false }, drawMode)

    /// GL の描き手の計画の状態（頂点の tint を読む版を持つので tint を越えて繋ぎ、draw の数が CPU に効くので 2 回以上使う小さな形も繋ぐ）。
    pub def freshGlPlanner(drawMode: DrawMode): Planner \ IO = plannerWith({ vertexTints = true, sharedShapes = true }, drawMode)

    def plannerWith(combineMode: Scene3d.StaticBatch.CombineMode, drawMode: DrawMode): Planner \ IO =
        { drawMode = drawMode, combineMode = combineMode, sceneWarnedRef = Ref.fresh(Static, Set.empty()), skinWarnedRef = Ref.fresh(Static, Set.empty()),
          shadowWarnedRef = Ref.fresh(Static, Set.empty()), crowdedScenesRef = Ref.fresh(Static, 0), shapeSplitScenesRef = Ref.fresh(Static, 0),
          sameShapeScenesRef = Ref.fresh(Static, 0), spreadScenesRef = Ref.fresh(Static, 0), verified = IdentityCache.fresh(), shapes = Render3d.ContentMatch.fresh(),
          remade = Array#{0, 0, 0, 0} @ Static }

    /// 描き手の画面のコマの終わりに 1 回呼ぶ（確かめた組の世代を進め、作り直しの知らせの数を締める）。
    // WhyNot: Pass ごとの prepare で世代を進めない — 1 コマに何度も進むと、前のコマの組が次のコマまで残らない。
    pub def endPlannerFrame(planner: Planner): Unit \ IO =
        IdentityCache.advance(planner#verified);
        Render3d.ContentMatch.advance(planner#shapes);
        noteMaterialRebuildHint(planner)

    // WhyNot: Objects.equals で比べない — Flix の値が equals を中身の比べにした時に、木を辿る比べへ黙って戻る（ShaderGen.isSameSpec と同じ）。
    def isSameObject(a: Object, b: Object): Bool \ IO = new WeakReference(a).refersTo(b)

    /// head の値を asked の値と比べて同じと確かめてあるか。
    def wasVerified(v: IdentityCache.IdentityCache, head: Object, asked: Object): Bool \ IO =
        IdentityCache.lookup(v, head) |> Option.exists(found -> isSameObject(found, asked))

    def noteVerified(v: IdentityCache.IdentityCache, head: Object, asked: Object): Unit \ IO = IdentityCache.put(v, head, asked)

    // ── 同じ中身の作り直しの数と知らせ（@material-rebuild-hint・@static-group-rebuild-hint）──

    /// 材質の表（GL の Render3d.Material・WebGPU の Render3d.WebGpuMaterials）が、前に組んだ材質と同じ木を、知らない参照の木で n 回引いた（Render3d.MaterialCacheCheck.Verdict.SameTree）。
    pub def noteRemadeMaterials(planner: Planner, n: Int32): Unit \ IO =
        let r = planner#remade;
        Array.put(Array.get(0, r) + n, 0, r);
        Array.put(Array.get(2, r) + n, 2, r)

    /// 動かない物の集まりを、items の値は同じまま作り直した（Render3d.StaticRows）。
    pub def noteRemadeGroup(planner: Planner): Unit \ IO =
        let r = planner#remade;
        Array.put(Array.get(3, r) + 1, 3, r)

    /// counts に、前に呼んでからの同じ中身の作り直しの数（remadeMaterials・remadeGroups）を入れて返し、数を 0 に戻す。
    pub def withRemadeCounts(planner: Planner, counts: FrameDiagnostics.Scene3dCounts): FrameDiagnostics.Scene3dCounts \ IO =
        let r = planner#remade;
        let (materials, groups) = (Array.get(2, r), Array.get(3, r));
        Array.put(0, 2, r);
        Array.put(0, 3, r);
        { remadeMaterials = materials, remadeGroups = groups | counts }

    /// 同じ木の材質を知らない参照で引いたコマが Render3d.rebuildStreakLimit() コマ続いたら、1 回だけ知らせる（コマの終わりに 1 回）。
    // WhyNot: 1 コマの数で知らせない — 読み込みの途中に同じ木の材質が何コマかに分かれて届くのは正しい使い方。
    // WhyNot: 材質の値（MaterialFields）の参照で数えない — withParams・withTint・withAlphaBlend は木の参照をそのまま渡すので、毎コマ呼んでも木を比べ直さない。
    def noteMaterialRebuildHint(planner: Planner): Unit \ IO =
        let r = planner#remade;
        let streak = if (Array.get(0, r) > 0) Array.get(1, r) + 1 else 0;
        Array.put(0, 0, r);
        Array.put(streak, 1, r);
        if (streak >= Render3d.rebuildStreakLimit())
            warnOnce(planner, "@material-rebuild-hint", "scene3d: 前に組んだ材質と同じ木（ShaderDoc の spec・emission）を、新しく作った木で ${streak} コマ続けて受けている — "
                + "材質は読み込みの時に 1 回作って Resources に持ち、毎コマ同じ値を渡す。毎コマ変える数は ShaderDoc の param にして Scene3d.withParams で、"
                + "1 体ごとの色と透け具合は Scene3d.withTint・Scene3d.withDitherOpacity で渡す（木を作り直すと毎コマ木のハッシュと木の比べを払う）")
        else ()

    /// 置いた物が staticHintInstances() 個を超え、staticGroup が 1 つも無い場面が staticHintScenes() 回続いたら、1 回だけ知らせる（GL と WebGPU が場面ごとに呼ぶ）。
    /// placed = 場面の instances と集まりの物の数（MultiMesh の体は入れない・Render3d.StaticRows.placedCountOf / itemCountOf）。
    // WhyNot: 1 回超えただけで知らせない — 人の多い場面を一瞬通るだけのゲームにまで、まとめ直しを勧めることになる。
    pub def noteStaticGroupHint(planner: Planner, placed: Int32, scene: Scene3d.Scene3dCmd): Unit \ IO =
        let crowded = placed > staticHintInstances() and List.isEmpty(scene#groups);
        let streak = if (crowded) Ref.get(planner#crowdedScenesRef) + 1 else 0;
        Ref.put(streak, planner#crowdedScenesRef);
        if (streak >= staticHintScenes())
            warnOnce(planner, "@static-group-hint", "scene3d: 置いた物が ${placed} 個あり staticGroup の無い場面が続いている — 動かない物は Scene3d.staticGroup にまとめると"
                + "計画と 1 体ごとの値を持ち越して CPU が減る。同じ形で毎コマ動く物は MultiMesh3d.build で 1 つにする（engine の docs/scene3d.md の「描く量」の質問の木）")
        else ()

    /// instances の中の同じ形と材質の物（1 つの候補にまとまった物）が sameShapeHintCount() 体以上ある場面が staticHintScenes() 回続いたら、1 回だけ知らせる
    /// （groupScenesWith が場面ごとに呼ぶ）。largest = 場面の候補の描く物の数の一番大きい物（間引いた物と集まりの物は入らない）。
    // WhyNot: noteStaticGroupHint に足して 1 つの文にしない — あちらは置いた物の数だけで鳴り、形の違う町（30 種 × 数百）でも鳴る。こちらは同じ形が多い時だけで、勧める口が違う。
    // WhyNot: 材質を中身で比べて数えない — 候補は材質の値と形でまとまった物で、毎コマ材質を作り直すゲームでは分かれて鳴らないが、その時は noteStaticGroupHint が数だけで鳴る。
    pub def noteSameShapeHint(planner: Planner, largest: Int32): Unit \ IO =
        let crowded = largest >= sameShapeHintCount();
        let streak = if (crowded) Ref.get(planner#sameShapeScenesRef) + 1 else 0;
        Ref.put(streak, planner#sameShapeScenesRef);
        if (streak >= staticHintScenes())
            warnOnce(planner, "@same-shape-hint", "scene3d: 同じ形と材質の物が ${largest} 体 instances にある — 毎コマ動くなら MultiMesh3d.build で 1 つにする（1 体ずつの計画と詰めが消える）。"
                + "動かないなら Scene3d.staticGroup にまとめる（engine の docs/scene3d.md の「描く量」の質問の木）")
        else ()

    /// noteSameShapeHint が多いと見る同じ形の物の数（docs/scene3d.md の目安と同じ数。ブラウザで MultiMesh3d が 1 コマ 1 ms 以上縮める境目）。
    pub def sameShapeHintCount(): Int32 = 2000

    /// 場面の pass の draw call が drawCallHintCalls() を超え、その半分超が形の違い（Counts.BatchBreak.Mesh）で分かれた場面が staticHintScenes() 回続いたら、1 回だけ知らせる
    /// （GL と WebGPU が場面ごとに呼ぶ）。drawCalls と meshBreaks = その場面の pass の draw call の数と、そのうち形の違いで分かれた数（影の地図の pass は入れない）。
    // WhyNot: コマごとにまとめて数えない — 場面ごとに数えるので、1 コマに小さな場面（ミニマップ）が混ざると続いた数が 0 に戻って鳴らない。
    //   noteStaticGroupHint と同じ作りで、まとめるなら 2 つを一緒に替える。
    // WhyNot: 置いた物の数で知らせない — 違う形の小物 800 個は置いた物の線（staticHintInstances）に届かないまま、draw call だけが 800 になる。
    pub def noteDrawCallHint(planner: Planner, drawCalls: Int32, meshBreaks: Int32): Unit \ IO =
        let split = drawCalls > drawCallHintCalls() and meshBreaks * 2 > drawCalls;
        let streak = if (split) Ref.get(planner#shapeSplitScenesRef) + 1 else 0;
        Ref.put(streak, planner#shapeSplitScenesRef);
        if (streak >= staticHintScenes())
            warnOnce(planner, "@draw-call-hint", "scene3d: 場面の draw call が ${drawCalls} あり、うち ${meshBreaks} は形が違うので分かれた — 動かない物は Scene3d.staticGroup に入れると"
                + "1 回しか使わない形を engine が 1 つの形につなぐ（GL・WebGL2 は tint の違いを越えて繋ぐ。WebGPU では集まりの中の絵つきの小物の tint（色合い）を数種にそろえるとまとまる）"
                + "（engine の docs/scene3d.md の「動かない物をまとめる（staticGroup）」）")
        else ()

    /// noteDrawCallHint が多いと見る draw call の数。
    pub def drawCallHintCalls(): Int32 = 300

    /// noteStaticGroupHint が多いと見る置いた物の数。
    pub def staticHintInstances(): Int32 = 2000

    /// noteStaticGroupHint が知らせるまでに続く場面の数（60 fps で約 2 秒）。
    pub def staticHintScenes(): Int32 = 120

    /// 場面についての知らせを鍵ごとに 1 回だけ出す。
    pub def warnOnce(planner: Planner, key: String, message: String): Unit \ IO = warnOnceIn(planner#sceneWarnedRef, key, message)

    /// warned に無い鍵なら控えて message を出す。
    pub def warnOnceIn(warned: Ref[Set[String], Static], key: String, message: String): Unit \ IO =
        if (Set.memberOf(key, Ref.get(warned))) ()
        else {
            Ref.put(Set.insert(key, Ref.get(warned)), warned);
            Log.warn(message)
        }

    /// backend に聞いて決める描き先の能力。alphaToOne = 標本つきの描き先で cutout を alpha to coverage で抜けるか・poseRowLimit = 姿勢の行の数の上限。
    pub type alias PlanCaps = { alphaToOne = Bool, poseRowLimit = Int32 }

    /// 場面 1 つを描く材料を batch に分け終えた物（どれも描く順に並べてある）。plain = 材質の無い骨の無い物・skinned = 材質の無い骨つきの物・
    /// opaque = 不透明の材質の物（Output.Depth では材質で描く物）・blended = 半透明の材質の物（1 体ずつの batch を Scene3d.blendOrderOf の順＝目から遠い物から。Output.Depth では空）・
    /// billboards = 場面のビルボード（来た順のまま・視錐台の外の物も culled を立てて残す）。
    pub type alias SceneDraws[b] = { plain = List[b], skinned = List[b], opaque = List[MaterialBatch[b]], blended = List[MaterialBatch[b]], billboards = List[BillboardDraw] }

    /// ビルボード 1 つ。culled = 視錐台の外（外接球で見る・Scene3d.isBillboardOutsideFrustum）なので描かない（見つからない絵の知らせは描く物と同じに出す）。
    pub type alias BillboardDraw = { fields = Scene3d.BillboardFields, culled = Bool }

    /// 場面の pass 1 つが場面の描き先へ書く物。Color = 光を当てた色・DepthOut = 目からの距離の灰色（near が黒・near + range が白。Output.Depth）。
    /// どちらも描き先の attachment は色 1 つ（場面の描き先の形式）と深度で、2D の pass（RenderFrame.Internal.RenderList.PassSpec の
    /// ColorAttachment と DepthStencil.Depth）と同じ組。光ごとの影の地図（深度だけを書き、色を持たない pass）は Render3d.ShadowMaps.ShadowPass（場面の列の外）。
    // WhyNot: 描き先の texture の番号を持たない — 場面の描き先は backend が場面の番号で持つ（WebGPU の Render3d.WebGpuRenderer.SceneTarget・GL は 2D の描き先か Design の描き先）。
    pub enum ScenePassSpec {
        case Color
        case DepthOut({ near = Float64, range = Float64 })
    }

    /// 場面の Output で決まる pass。
    def passSpecOf(output: Scene3d.Output): ScenePassSpec = match output {
        case Scene3d.Output.Color    => ScenePassSpec.Color
        case Scene3d.Output.Depth(r) => ScenePassSpec.DepthOut(r)
    }

    /// prepare の中で分け終えた場面 1 つ。mainPass = 場面の置いた物を場面の描き先へ描く pass（影の地図の pass は含まない）・shadowPlans = 影の地図を描く材料（影を落とす光ごとに 1 つ。無ければ空。スポットの次に太陽）・
    /// multis = 場面の multiMeshes（1 つにつき 1 本の draw。番号を振る時に場面の pass と影の地図の pass へ足す・Render3d.InstanceValues.mapBatchesWithMultiMeshes）。
    pub type alias ScenePlan[b] = { cmd = Scene3d.RenderCmd, mainPass = ScenePassSpec, draws = SceneDraws[b], shadowPlans = List[ShadowPlan[b]], multis = List[Render3d.MultiMeshPlan.Planned] }

    /// 材質を backend に聞く 1 つ（材質とプログラムの版）。聞く並びの番号が、そのまま材質の表の番号（MaterialBatch#handle）になる。
    pub type alias MaterialRequest = (Scene3d.MaterialFields, ProgramKind)

    /// batch の候補 1 つ。surface = 頭の物の材質とプログラムの版（無ければ頂点の色で描く）・handle = surface を聞いた番号（surface が無ければ -1）。
    pub type alias Group = { batch = SpanBatch, surface = Option[MaterialRequest], handle = Int32 }

    /// 置いた物を batch の候補に分け終えた場面 1 つ。shadowPlans = 影の地図の batch（姿勢の行はまだ振っていない）・multis = 場面の multiMeshes の材質を聞いた物。
    pub type alias GroupedScene = { cmd = Scene3d.RenderCmd, mainPass = ScenePassSpec, groups = List[Group], shadowPlans = List[ShadowPlan[SpanBatch]], multis = List[Render3d.MultiMeshPlan.Grouped] }

    /// 1 回の prepare の計画の答え。members = batch の描く物（batch ごとに続けて並ぶ・SpanBatch の start が指す）・requests = backend に聞く材質（聞いた順）。
    pub type alias Grouped = { scenes = List[GroupedScene], requests = Vector[MaterialRequest], members = MutList[MeshDraw, Static] }

    // ── 置いた物 1 つ ──

    pub def isSkinned(d: MeshDraw): Bool = Option.nonEmpty(d#pose)

    pub def hasUv(d: MeshDraw): Bool = Option.nonEmpty(Mesh3d.uvs(d#fields#mesh))

    /// 置いた物を描く材料にする（outside が真なら間引く）。姿勢の行は描く物が決まった後で割り当てる。ジョイントの数の食い違いは形ごとに 1 回だけ知らせる（Scene3d.skinningWarning）。
    pub def meshDrawOf(planner: Planner, outside: Scene3d.Instance3d -> Bool, placed: Scene3d.Instance3d): MeshDraw \ IO =
        let fields = Scene3d.instanceFieldsOf(placed);
        Scene3d.skinningWarning(placed) |> Option.forEach(message -> warnOnceIn(planner#skinWarnedRef, Mesh3d.contentHash(fields#mesh), message));
        { fields = fields, pose = Scene3d.skinningOf(placed), poseRow = 0, culled = outside(placed) }

    /// 材質 m の cutout を alpha to coverage で描くか。coverage = 描き先が標本を持ち、色の段で描く（Output.Depth は偽で渡す）。
    // WhyNot: 深度の段（Output.Depth）と半透明に使わない — 深度の灰色は縁で混ぜると奥行きが嘘になり、半透明の α は重ねる量に使う。
    pub def isCoverageCutout(coverage: Bool, m: Scene3d.MaterialFields): Bool =
        coverage and m#cutout and not m#blend

    /// 描く順の鍵で並べる。鍵が同じ物は来た順（同じ入力はいつも同じ順）。
    // WhyNot: 並べ替えにしない — 鍵（材質の順の番号）はほとんど並んで来る入力で、1 棟 1 個の都市では鍵の種類が物の数に近い。
    // 鍵ごとに集めて小さい順につなげば、並び方に関わらず物の数 × log(鍵の種類) で済む。
    pub def inDrawOrder(keyOf: a -> Int32, xs: List[a]): List[a] =
        let byKey = List.foldLeft((m, x) -> {
            let key = keyOf(x);
            Map.insert(key, x :: Map.getWithDefault(key, Nil, m), m)
        }, (Map.empty(): Map[Int32, List[a]]), xs);
        Map.foldRightWithKey((_, group, acc) -> List.reverse(group) ::: acc, Nil, byKey)

    /// kindOf の、映り込みを切る場面（reflectionsOff）では材質の ScreenSpace を環境マップへ戻した版。
    // WhyNot: 切る時に材質の値 m を呼び手へ返さない — プログラムの版（kind）と写しの段だけが変わればよく、材質の値の同一性（cache・鍵）は保つ。
    pub def kindWith(reflectionsOff: Bool, coverage: Bool, variant: ShaderVariant, d: MeshDraw, m: Scene3d.MaterialFields): ProgramKind =
        kindOf(coverage, variant, d, if (reflectionsOff) { reflections = Scene3d.Reflections.EnvironmentMap | m } else m)

    /// 置いた物 d を材質 m で、場面の変種 variant で描くプログラムの版。法線マップは uv つきの形にだけ当てる。
    pub def kindOf(coverage: Bool, variant: ShaderVariant, d: MeshDraw, m: Scene3d.MaterialFields): ProgramKind =
        let uv = hasUv(d);
        let ssr = m#reflections == Scene3d.Reflections.ScreenSpace and Option.nonEmpty(m#metallicRoughnessShade);
        // WhyNot: ベイクした影の変種（+smask）を場面の全部の物に付けない — ベイクしていない物は 2 本目の uv を持たず、ベイクした絵ではなく影の地図で受ける。
        let drawVariant = if (variant#bakedShadows and not isSkinned(d) and Scene3d.Internal.Baked.isBakedFields(d#fields) and Option.isEmpty(Scene3d.lightmapOfFields(d#fields))) variant
                          else { bakedShadows = false | variant };
        { skinned = isSkinned(d), uv = uv, normalMap = Option.nonEmpty(m#normalMap) and uv, lightmap = Option.nonEmpty(Scene3d.lightmapOfFields(d#fields)),
          blend = m#blend, doubleSided = m#doubleSided, coverage = isCoverageCutout(coverage, m),
          metallicRoughness = Option.nonEmpty(m#metallicRoughnessShade), screenAoOnBlend = Render3d.ProgramKey.screenAoOnBlendOf(variant, m),
          materialOcclusion = Scene3d.hasMaterialOcclusion(m), wind = Option.nonEmpty(Scene3d.windOfFields(m)),
          normalLayers = Option.nonEmpty(m#normalFlows) and Option.nonEmpty(m#normalMap) and uv, opaqueCopy = force m#seesThrough or ssr, screenReflections = ssr, transmissionFresnel = m#transmissionFresnel and Option.nonEmpty(m#metallicRoughnessShade),
          vertexTint = Option.nonEmpty(Mesh3d.Internal.vertexTintsOf(d#fields#mesh)), variant = drawVariant }

    /// プログラムの版の欄を 1 つの数にした物（Render3d.ProgramKey.materialKey の版の部分と同じ欄）。
    // WhyNot: Render3d.Batch.kindBits を使わない — あちらは batch にしない版（lightmap・blend）を落とした batch の鍵で、材質の問い合わせは別のプログラムの版を分けなければいけない。
    def kindCodeOf(kind: ProgramKind): Int32 =
        let bit = (on, value) -> if (on) value else 0;
        bit(kind#skinned, 1) + bit(kind#uv, 2) + bit(kind#normalMap, 4) + bit(kind#lightmap, 8) + bit(kind#blend, 16) + bit(kind#doubleSided, 32)
            + bit(kind#coverage, 64) + bit(kind#metallicRoughness, 128) + bit(kind#screenAoOnBlend, 8192) + bit(kind#materialOcclusion, 16384) + bit(kind#wind, 32768) + bit(kind#normalLayers, 65536) + bit(kind#opaqueCopy, 131072) + bit(kind#screenReflections, 262144) + bit(kind#transmissionFresnel, 524288) + bit(kind#vertexTint, 1048576) + Render3d.ProgramKey.kindCodeBitsOf(kind#variant)

    // ── 候補に分ける ──

    /// 1 回の prepare の控え。keys = batch の鍵 → 番号・textures = 材質の絵の名前の並び → 番号・requests = backend に聞く材質・
    /// requestIds = (プログラムの版, 材質の木の鍵) → requests の番号・members = batch の描く物。
    pub type alias Tables = {
        keys = Ref[Map[BatchKey, Int32], Static], textures = Ref[Map[List[String], Int32], Static], requests = MutList[MaterialRequest, Static],
        requestIds = Ref[Map[(Int32, Int64), Int32], Static], members = MutList[MeshDraw, Static]
    }

    pub def freshTables(): Tables \ IO =
        { keys = Ref.fresh(Static, Map.empty()), textures = Ref.fresh(Static, Map.empty()), requests = MutList.empty(Static),
          requestIds = Ref.fresh(Static, Map.empty()), members = MutList.empty(Static) }

    /// 材質の値と頂点の形 1 組の分け方。surface = 聞く材質（頂点の色で描くなら None）・handle = その聞いた番号（無ければ -1）・
    /// key = batch の鍵の番号（-1 = batch にしない）・texture = 材質の絵の名前の並びの番号・needsUv = 法線マップを持つ材質（uv の無い形なら知らせる）。
    pub type alias Placement = { surface = Option[MaterialRequest], handle = Int32, key = Int32, texture = Int32, needsUv = Bool }

    /// 候補に分ける時に変わらない物。variant = 場面のシェーダーの変種・cache = 材質の値（同じ 1 つの値）→ 頂点の形の番号 → Placement。
    pub type alias Grouping = {
        planner = Planner, tables = Tables, outside = Scene3d.Instance3d -> Bool, wants = Scene3d.MaterialFields -> Bool, coverage = Bool,
        variant = ShaderVariant, reflectionsOff = Bool, cache = IdentityHashMap[Object, Object]
    }

    /// 1 回の prepare の場面を候補に分け、backend に聞く材質を、その材質の物が初めて来た順に並べる。samples = 描き先の標本の数。
    /// 同じプログラム（版と材質の木の鍵が同じで、同じ GLSL を生む）の材質は 1 回だけ聞く（requestOf）。
    pub def groupScenes(planner: Planner, caps: PlanCaps, samples: Int32, cmds: List[Scene3d.RenderCmd]): Grouped \ IO =
        groupScenesWith(planner, caps, samples, cmds |> List.map(c -> (c, Scene3d.instancesOf({ multiMeshes = Nil | c#scene }))))

    /// groupScenes の、場面ごとに計画へ通す置いた物を場面と組で渡す形（組の外の集まりの物は backend が持ち越した行で描く・Render3d.StaticRows）。
    /// 影を落とす光があるかは組の物でなく場面の全部の物で決める。
    pub def groupScenesWith(planner: Planner, caps: PlanCaps, samples: Int32, cmds: List[(Scene3d.RenderCmd, List[Scene3d.Instance3d])]): Grouped \ IO =
        let tables = freshTables();
        let scenes = cmds |> List.map(groupScene(planner, tables, caps, samples));
        scenes |> List.forEach(s -> noteSameShapeHint(planner, List.foldLeft((acc, g) -> Int32.max(acc, g#batch#count), 0, s#groups)));
        { scenes = scenes, requests = MutList.toArray(Static, tables#requests) |> Array.toVector, members = tables#members }

    /// 場面 scene の持ち越す物 items を、視錐台で間引かずに候補に分ける（場面の pass の候補と、影の地図の形だけの候補）。
    /// 場面の pass の候補は groupScene と同じ決め方（材質を組む物・変種は場面の Output で決まる）。奥行きの書き出しの場面は影の地図を描かないので影の候補は空。
    /// coverage = cutout を alpha to coverage の版にするか（coverageOf。持ち越しの控えの鍵にも入れる）。
    /// 答えは (場面の pass の候補, 影の地図の候補, backend に聞く材質, batch の描く物)。
    pub def groupCarried(planner: Planner, coverage: Bool, scene: Scene3d.Scene3dCmd, items: List[Scene3d.Instance3d]): (List[Group], List[SpanBatch], Vector[MaterialRequest], MutList[MeshDraw, Static]) \ IO =
        let c = startCarried(planner, coverage, scene, items);
        stepCarriedToEnd(c);
        carriedResultOf(c)

    // ── 持ち越す物を少しずつ候補に分ける ──

    /// 作りかけの groupCarried。lit = 場面の pass の分け方・shadow = 影の地図の分け方（奥行きの書き出しの場面は None）・
    /// litGroups と shadowGroups = 分け終えた候補（分け終えるまで None）。場面の pass を分け終えてから影の地図を分ける（groupCarried と同じ順）。
    pub type alias CarriedGrouping = {
        tables = Tables, lit = PlaceWork, shadow = Option[PlaceWork], litGroups = Ref[Option[List[Group]], Static], shadowGroups = Ref[Option[List[SpanBatch]], Static]
    }

    /// 作りかけの groupWith。next = 次に分ける物の番号。
    pub type alias PlaceWork = {
        g = Grouping, split = Split, placed = Array[Scene3d.Instance3d, Static], draws = Array[MeshDraw, Static], placements = Array[Placement, Static],
        levels = Array[Int32, Static], subs = Array[Int32, Static], next = Array[Int32, Static]
    }

    /// 置いた物 i の影を影の地図に描くか（withInstanceCastShadows）。持ち越す集まりの影の束から外す物を選ぶ。
    def castsShadow(i: Scene3d.Instance3d): Bool = Scene3d.Internal.Instances.castsShadowFields(Scene3d.instanceFieldsOf(i))

    /// groupCarried の作りかけを始める（まだ 1 つも分けない）。
    pub def startCarried(planner: Planner, coverage: Bool, scene: Scene3d.Scene3dCmd, items: List[Scene3d.Instance3d]): CarriedGrouping \ IO =
        let tables = freshTables();
        let spec = passSpecOf(scene#output);
        let variant = Render3d.ProgramKey.passVariantOf(scene);
        let placed = List.toArray(Static, items);
        let shadow = match spec {
            case ScenePassSpec.Color       => Some(placeWorkOf(grouping(planner, tables, _ -> false, _ -> false, false, variant, false), List.toArray(Static, List.filter(castsShadow, items))))
            case ScenePassSpec.DepthOut(_) => None
        };
        { tables = tables, lit = placeWorkOf(grouping(planner, tables, _ -> false, materialWantedIn(spec), coverage, variant, Scene3d.Internal.ScreenInputs.reflectionsOff(scene)), placed), shadow = shadow,
          litGroups = Ref.fresh(Static, None), shadowGroups = Ref.fresh(Static, None) }

    /// c の物を count 個まで分け進める。全部を分け終えたら真。
    pub def stepCarried(c: CarriedGrouping, count: Int32): Bool \ IO =
        if (Option.isEmpty(Ref.get(c#litGroups))) {
            if (placeSome(c#lit, count)) {
                Ref.put(Some(spansOfWork(c#lit)), c#litGroups);
                if (Option.isEmpty(c#shadow)) Ref.put(Some(Nil), c#shadowGroups) else ()
            } else ()
        } else c#shadow |> Option.forEach(w -> if (placeSome(w, count)) Ref.put(Some(spansOfWork(w) |> List.map(gr -> gr#batch)), c#shadowGroups) else ());
        Option.nonEmpty(Ref.get(c#shadowGroups))

    def stepCarriedToEnd(c: CarriedGrouping): Unit \ IO =
        if (stepCarried(c, Int32.maxValue())) () else stepCarriedToEnd(c)

    /// 分け終えた c の答え（groupCarried と同じ形）。
    pub def carriedResultOf(c: CarriedGrouping): (List[Group], List[SpanBatch], Vector[MaterialRequest], MutList[MeshDraw, Static]) \ IO =
        (Ref.get(c#litGroups) |> Option.getWithDefault(Nil), Ref.get(c#shadowGroups) |> Option.getWithDefault(Nil),
         MutList.toArray(Static, c#tables#requests) |> Array.toVector, c#tables#members)

    def placeWorkOf(g: Grouping, placed: Array[Scene3d.Instance3d, Static]): PlaceWork \ IO =
        let n = Array.length(placed);
        { g = g, split = freshSplit(), placed = placed, draws = Array.empty(Static, n), placements = Array.empty(Static, n),
          levels = Array.repeat(Static, n, 0), subs = Array.repeat(Static, n, 0), next = Array#{0} @ Static }

    /// w の物を count 個まで分け進める。全部を分け終えたら真。
    def placeSome(w: PlaceWork, count: Int32): Bool \ IO =
        let i = Array.get(0, w#next);
        let n = Array.length(w#placed);
        let end = if (count >= n - i) n else i + count;
        placeFrom(w#g, w#split, w#placed, w#draws, w#placements, w#levels, w#subs, i, end);
        Array.put(end, 0, w#next);
        end >= n

    def spansOfWork(w: PlaceWork): List[Group] \ IO = spansOf(w#g#planner, w#g#tables, w#split, w#draws, w#placements, w#levels, w#subs)

    /// pass spec の場面で材質のプログラムを組む材質か（組まない材質の物は頂点の色の道で形だけ描く）。
    // WhyNot: 奥行きの書き出しで cutout でも両面でも風でもない材質に材質のプログラムを組まない — 奥行きは形だけで決まり、色の計算は捨てられる
    //   （両面の物は材質の道でカリングを切る・風の物は材質の頂点シェーダーで揺らす。頂点の色の道へ回すと裏の面が捨てられ・揺れずに、CPU の奥行きと食い違う）。
    def materialWantedIn(spec: ScenePassSpec): Scene3d.MaterialFields -> Bool = match spec {
        case ScenePassSpec.Color       => _ -> true
        case ScenePassSpec.DepthOut(_) => isWantedInDepth
    }

    /// 奥行きの書き出し（Output.Depth）で材質のプログラムを組む材質か（cutout・両面・風。Render3d.ShaderLibrary.collectionKeysOf も同じ決め方）。
    pub def isWantedInDepth(m: Scene3d.MaterialFields): Bool = m#cutout or m#doubleSided or Option.nonEmpty(Scene3d.windOfFields(m))

    /// 置いた物を候補に分ける（Preload の形。場面の矩形も影も持たない）。outside = 間引く物か・variant = 組むプログラムの変種。
    pub def groupInstances(planner: Planner, variant: ShaderVariant, outside: Scene3d.Instance3d -> Bool, wants: Scene3d.MaterialFields -> Bool, coverage: Bool,
                           instances: List[Scene3d.Instance3d]): (List[Group], Vector[MaterialRequest]) \ IO =
        let tables = freshTables();
        let groups = groupWith(grouping(planner, tables, outside, wants, coverage, variant, false), instances);
        (groups, MutList.toArray(Static, tables#requests) |> Array.toVector)

    pub def grouping(planner: Planner, tables: Tables, outside: Scene3d.Instance3d -> Bool, wants: Scene3d.MaterialFields -> Bool, coverage: Bool,
                 variant: ShaderVariant, reflectionsOff: Bool): Grouping \ IO =
        { planner = planner, tables = tables, outside = outside, wants = wants, coverage = coverage, variant = variant, reflectionsOff = reflectionsOff, cache = new IdentityHashMap() }

    /// 場面 scene の色の pass で cutout を alpha to coverage の版にするか（標本を持つ Native の描き先で、backend が alpha to one を持つ時）。
    /// samples = 描き先の標本の数。奥行きの書き出しの場面は版を聞かないので偽。
    // WhyNot: Design の解像度の描き先に標本を持たせない — ドット絵と画素をそろえる場面に縁のならしは要らない。
    pub def coverageOf(caps: PlanCaps, samples: Int32, scene: Scene3d.Scene3dCmd): Bool = match (scene#resolution, scene#output) {
        case (Scene3d.Resolution.Native, Scene3d.Output.Color) => samples > 1 and caps#alphaToOne
        case _                                                 => false
    }

    /// 場面の unitsPerMeter が 1 でない時に、映り込みを辿る材質が置いてあれば 1 回知らせる（辿る長さは場面の長さ 1 = 1 m のまま）。
    def noteSsrUnits(planner: Planner, scene: Scene3d.Scene3dCmd, drawn: List[Scene3d.Instance3d]): Unit \ IO =
        if (scene#unitsPerMeter == 1.0) ()
        else if (List.exists(i -> Scene3d.instanceFieldsOf(i)#material |> Option.exists(m -> Scene3d.materialFieldsOf(m)#reflections == Scene3d.Reflections.ScreenSpace), drawn))
            warnOnce(planner, "@ssr-units", "scene3d: 場面の unitsPerMeter が 1 でない — 映り込みを辿る長さ（歩幅・厚み）は場面の長さ 1 = 1 m のまま")
        else ()

    /// 場面の置いた物を、Output に合わせて batch の候補に分け、影の地図の batch も分ける。
    def groupScene(planner: Planner, tables: Tables, caps: PlanCaps, samples: Int32, cd: (Scene3d.RenderCmd, List[Scene3d.Instance3d])): GroupedScene \ IO =
        let (cmd, drawn) = cd;
        let scene = cmd#scene;
        let frustum = Scene3d.frustumOf(scene);
        // WhyNot: 透かし切った物（ditherOpacity 0）を影の地図からも外さない — 影は残す決まり（Scene3d.withDitherOpacity）。
        let outside = (i: Scene3d.Instance3d) -> Scene3d.isOutsideFrustum(frustum, i) or Scene3d.isDitheredOutFields(Scene3d.instanceFieldsOf(i));
        let coverage = coverageOf(caps, samples, scene);
        let mainPass = passSpecOf(scene#output);
        let variant = Render3d.ProgramKey.passVariantOf(scene);
        let groups = match mainPass {
            case ScenePassSpec.Color => groupWith(grouping(planner, tables, outside, materialWantedIn(mainPass), coverage, variant, Scene3d.Internal.ScreenInputs.reflectionsOff(scene)), drawn)
            case ScenePassSpec.DepthOut(_) =>
                // WhyNot: 半透明の物を描かない — 奥行きを書くと、ピントの Pass がガラスの手前に合う。
                let solidInstances = List.filter(i -> not Scene3d.isBlendedFields(Scene3d.instanceFieldsOf(i)), drawn);
                groupWith(grouping(planner, tables, outside, materialWantedIn(mainPass), false, variant, false), solidInstances)
        };
        let multis = Render3d.MultiMeshPlan.groupedOf(planner, tables, materialWantedIn(mainPass), coverage, variant, Scene3d.Internal.ScreenInputs.reflectionsOff(scene), scene#multiMeshes);
        noteSsrUnits(planner, scene, drawn);
        Render3d.MultiMeshPlan.noteSpreadHint(planner, scene);
        { cmd = cmd, mainPass = mainPass, groups = groups, shadowPlans = shadowPlansOf(planner, tables, scene, drawn), multis = multis }

    /// instances を候補に分ける。候補の並びは、(形, batch の鍵) が初めて来た順・その中は材質の絵の名前の並びが初めて来た順（Render3d.Batch.groupInOrder と
    /// groupByTextures の並びと同じ）。batch の鍵が無い物は 1 体の候補。
    def groupWith(g: Grouping, instances: List[Scene3d.Instance3d]): List[Group] \ IO =
        let w = placeWorkOf(g, List.toArray(Static, instances));
        discard placeSome(w, Int32.maxValue());
        spansOfWork(w)

    def freshSplit(): Split \ IO =
        { buckets = (new HashMap(): HashMap[String, Object]), firstTexture = MutList.empty(Static), subCount = MutList.empty(Static),
          extraSubs = Ref.fresh(Static, (Map.empty(): Map[(Int32, Int32), Int32])), plainSeen = new IdentityHashMap(), heads = MutList.empty(Static) }

    /// (形, 鍵) の候補の番号を振る控え。buckets = 形の鍵の字 → (batch の鍵の番号 → その鍵の候補の番号の列)・firstTexture = 候補ごとの最初の絵の並びの番号・
    /// subCount = 候補ごとの絵の並びの数・extraSubs = (候補, 2 つ目からの絵の並び) → その中の番号・
    /// plainSeen = 姿勢・lightmap の無い物の、材質の値（参照）→ 形の値（参照）→ その組を初めて分けた物の番号（seenByMeshOf）・
    /// heads = 候補ごとの頭の物の形と材質（形の鍵と batch の鍵が同じ別の物を、同じ候補に入れてよいか比べる相手）。
    pub type alias Split = {
        buckets = HashMap[String, Object], firstTexture = MutList[Int32, Static], subCount = MutList[Int32, Static],
        extraSubs = Ref[Map[(Int32, Int32), Int32], Static], plainSeen = IdentityHashMap[Object, Object],
        heads = MutList[(Mesh3d.Mesh3d, Option[MaterialRequest]), Static]
    }

    def placeFrom(g: Grouping, split: Split, placed: Array[Scene3d.Instance3d, Static], draws: Array[MeshDraw, Static], placements: Array[Placement, Static],
                  levels: Array[Int32, Static], subs: Array[Int32, Static], i: Int32, n: Int32): Unit \ IO =
        if (i >= n) ()
        else {
            placeOne(g, split, placed, draws, placements, levels, subs, i);
            placeFrom(g, split, placed, draws, placements, levels, subs, i + 1, n)
        }

    /// i 番目の置いた物を描く材料にし、分け方と候補の番号を控える（lightmap と法線マップの食い違いは形ごとに 1 回知らせる）。
    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る placeFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    @DontInline
    def placeOne(g: Grouping, split: Split, placed: Array[Scene3d.Instance3d, Static], draws: Array[MeshDraw, Static], placements: Array[Placement, Static],
                 levels: Array[Int32, Static], subs: Array[Int32, Static], i: Int32): Unit \ IO =
        let item = Array.get(i, placed);
        let fields = Scene3d.instanceFieldsOf(item);
        let plain = Option.isEmpty(fields#pose) and Option.isEmpty(fields#lightmap);
        let byMesh = if (plain) Some(seenByMeshOf(split#plainSeen, fields#material)) else None;
        let seen = byMesh |> Option.map(m -> seenIndexOf(m, unchecked_cast(fields#mesh as Object))) |> Option.getWithDefault(-1);
        // WhyNot: batch の鍵の無い分け方（DrawMode.OneByOne）を使い回さない — 鍵の無い物は 1 体ずつ別の候補にする決まり。
        if (seen >= 0 and Array.get(seen, placements)#key >= 0) {
            Array.put({ fields = fields, pose = None, poseRow = 0, culled = (g#outside)(item) }, i, draws);
            Array.put(Array.get(seen, placements), i, placements);
            Array.put(Array.get(seen, levels), i, levels);
            Array.put(Array.get(seen, subs), i, subs)
        } else {
            placeFresh(g, split, placed, draws, placements, levels, subs, i);
            byMesh |> Option.forEach(m -> discard m.put(unchecked_cast(fields#mesh as Object), unchecked_cast(Integer.valueOf(i) as Object)))
        };
        ()

    // 材質の値（参照・無ければ控えそのものを鍵にする）ごとの、形の値（参照）→ 初めて分けた物の番号の表。
    def seenByMeshOf(seen: IdentityHashMap[Object, Object], material: Option[Scene3d.Material3d]): IdentityHashMap[Object, Object] \ IO =
        let key = match material {
            case Some(m) => unchecked_cast(m as Object)
            case None    => unchecked_cast(seen as Object)
        };
        let found = seen.get(key);
        if (Objects.isNull(found)) {
            let made: IdentityHashMap[Object, Object] = new IdentityHashMap();
            discard seen.put(key, unchecked_cast(made as Object));
            made
        } else unchecked_cast(found as IdentityHashMap[Object, Object])

    def seenIndexOf(seen: IdentityHashMap[Object, Object], key: Object): Int32 \ IO =
        let found = seen.get(key);
        if (Objects.isNull(found)) -1 else unchecked_cast(found as Integer).intValue()

    // 姿勢・lightmap の無い物で、同じ材質の値と同じ形の値の組を前に分けた物があれば、その分け方と候補の番号をそのまま使う（placeOne）。初めての組はここで決める。
    // WhyNot: 2 つ目からの同じ形で batchKeyOf・表の引き・形の鍵の字の引きをやり直さない — どれも形と材質だけで決まり、1 万個の物では 1 コマの数 ms になる。
    def placeFresh(g: Grouping, split: Split, placed: Array[Scene3d.Instance3d, Static], draws: Array[MeshDraw, Static], placements: Array[Placement, Static],
                   levels: Array[Int32, Static], subs: Array[Int32, Static], i: Int32): Unit \ IO =
        let item = Array.get(i, placed);
        Scene3d.lightmapWarning(item) |> Option.forEach(line ->
            warnOnce(g#planner, "lightmap:" + line + Mesh3d.contentHash(Scene3d.instanceFieldsOf(item)#mesh), line));
        let d = meshDrawOf(g#planner, g#outside, item);
        let p = placementOf(g, d);
        if (p#needsUv and not hasUv(d)) warnNoUv(g#planner, d, p) else ();
        let level = levelOf(g#planner, split, d, p);
        Array.put(d, i, draws);
        Array.put(p, i, placements);
        Array.put(level, i, levels);
        Array.put(subOf(split, level, p#texture), i, subs);
        ()

    def warnNoUv(planner: Planner, d: MeshDraw, p: Placement): Unit \ IO =
        p#surface |> Option.forEach(mk ->
            warnOnce(planner, "nouv:" + Mesh3d.contentHash(d#fields#mesh),
                "scene3d: uv の無い形に法線マップの材質 '${fst(mk)#spec#name}' が付いている — 法線マップを当てずに描く（Mesh3d.withUvs か withBoxUvs で uv を付ける）"))

    /// 頂点の形の番号（uv・骨・lightmap）。プログラムの版のうち置いた物で決まる欄。
    def shapeBitsOf(d: MeshDraw): Int32 =
        (if (hasUv(d)) 1 else 0) + (if (isSkinned(d)) 2 else 0) + (if (Option.nonEmpty(Scene3d.lightmapOfFields(d#fields))) 4 else 0)

    /// d の分け方。材質の値が同じ 1 つの値で頂点の形が同じなら、前に決めた物を使う。
    // WhyNot: 材質の値の中身で引かない — 中身の比べ（木・params）が物の数だけ要り、それを避けるための控え。値が別なら中身が同じでも作り直すだけで、答えは同じ。
    def placementOf(g: Grouping, d: MeshDraw): Placement \ IO =
        match d#fields#material {
            case None    => plainPlacement(g, d)
            case Some(m) => cachedPlacement(g, d, m)
        }

    /// 材質 m の値と d の頂点の形の分け方（控えに無ければ決めて控える）。
    def cachedPlacement(g: Grouping, d: MeshDraw, m: Scene3d.Material3d): Placement \ IO =
        let bits = shapeBitsOf(d);
        let byShape = byShapeOf(g#cache, unchecked_cast(m as Object));
        match Map.get(bits, Ref.get(byShape)) {
            case Some(p) => p
            case None    =>
                let made = materialPlacement(g, d, Scene3d.materialFieldsOf(m));
                Ref.put(Map.insert(bits, made, Ref.get(byShape)), byShape);
                made
        }

    def byShapeOf(cache: IdentityHashMap[Object, Object], key: Object): Ref[Map[Int32, Placement], Static] \ IO =
        let found = cache.get(key);
        if (Objects.isNull(found)) {
            let made: Ref[Map[Int32, Placement], Static] = Ref.fresh(Static, Map.empty());
            discard cache.put(key, unchecked_cast(made as Object));
            made
        } else unchecked_cast(found as Ref[Map[Int32, Placement], Static])

    def plainPlacement(g: Grouping, d: MeshDraw): Placement \ IO =
        { surface = None, handle = -1, key = keySlotOf(g#tables, batchKeyOf(g#planner#drawMode, d, None)), texture = textureSlotOf(g#tables, Nil), needsUv = false }

    pub def materialPlacement(g: Grouping, d: MeshDraw, m: Scene3d.MaterialFields): Placement \ IO =
        if (not (g#wants)(m)) plainPlacement(g, d)
        else {
            if (m#reflections == Scene3d.Reflections.ScreenSpace and Option.isEmpty(m#metallicRoughnessShade))
                warnOnce(g#planner, "@ssr-no-pbr:" + m#spec#name, "scene3d: 材質 '${m#spec#name}' の映り込みは ScreenSpace だが withMetallicRoughness が無い — 映り込みは出ない")
            else ();
            let kind = kindWith(g#reflectionsOff, g#coverage, g#variant, d, m);
            let names = Scene3d.materialTexReadsOf(m) |> List.map(fst);
            { surface = Some((m, kind)), handle = requestOf(g#tables, m, kind), key = keySlotOf(g#tables, batchKeyOf(g#planner#drawMode, d, Some((m, kind)))),
              texture = textureSlotOf(g#tables, names), needsUv = Option.nonEmpty(m#normalMap) }
        }

    /// 材質 m を版 kind で聞いた番号（版と木の鍵が同じ材質を前に聞いていれば、その番号。木の中身は比べない — 候補の頭で verifiedHandle が比べる）。
    pub def requestOf(tables: Tables, m: Scene3d.MaterialFields, kind: ProgramKind): Int32 \ IO =
        let id = (kindCodeOf(kind), force m#shaderHash);
        match Map.get(id, Ref.get(tables#requestIds)) {
            case Some(handle) => handle
            case None         =>
                let handle = pushRequest(tables, m, kind);
                Ref.put(Map.insert(id, handle, Ref.get(tables#requestIds)), tables#requestIds);
                handle
        }

    /// handle 番の材質と m が同じ GLSL を生むならその番号・違えば（木の鍵の衝突）新しい番号で聞く。
    // WhyNot: 物ごとに比べない — 材質の値を毎コマ作り直すゲームでは参照で比べられず、物の数だけ木を辿る。候補の中の物は頭の材質で描くので、頭で 1 回比べれば足りる。
    // WhyNot: ぶつかった 2 つを同じ控えの中で両方保たない — backend の控えの鍵は木の鍵なので、ぶつかった 2 つは毎コマ組み直しになるが、64 ビットの衝突でだけ起き、絵は正しい。
    // WhyNot: 確かめた組の控えを 1 つのコマの中だけにしない — 材質の値を作り置くゲームでも、毎コマ候補の数だけ木を辿ることになる。
    pub def verifiedHandle(planner: Planner, tables: Tables, handle: Int32, m: Scene3d.MaterialFields, kind: ProgramKind): Int32 \ IO =
        let asked = fst(MutList.get(handle, tables#requests));
        let (askedObj, headObj) = (unchecked_cast(asked as Object), unchecked_cast(m as Object));
        if (wasVerified(planner#verified, headObj, askedObj)) handle
        else if (isSameProgram(asked, m)) { noteVerified(planner#verified, headObj, askedObj); handle }
        else pushRequest(tables, m, kind)

    def pushRequest(tables: Tables, m: Scene3d.MaterialFields, kind: ProgramKind): Int32 \ IO =
        let handle = MutList.size(tables#requests);
        MutList.push((m, kind), tables#requests);
        handle

    /// a と b が同じ GLSL を生むか（参照が同じ木なら木を辿らない・ShaderGen.eqMaterial）。
    def isSameProgram(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool =
        ShaderGen.eqMaterial(a#spec, a#emission, a#metallicRoughnessShade, b#spec, b#emission, b#metallicRoughnessShade)

    /// batch の鍵の番号（鍵が無ければ -1）。
    def keySlotOf(tables: Tables, key: Option[BatchKey]): Int32 \ IO =
        key |> Option.map(k -> slotIn(tables#keys, k)) |> Option.getWithDefault(-1)

    def textureSlotOf(tables: Tables, names: List[String]): Int32 \ IO = slotIn(tables#textures, names)

    /// 表 table の中の k の番号（無ければ次の番号を振る）。
    def slotIn(table: Ref[Map[k, Int32], Static], k: k): Int32 \ IO with Order[k] =
        match Map.get(k, Ref.get(table)) {
            case Some(slot) => slot
            case None       =>
                let slot = Map.size(Ref.get(table));
                Ref.put(Map.insert(k, slot, Ref.get(table)), table);
                slot
        }

    /// d の (形, batch の鍵) の候補の番号（鍵が無ければ新しい番号）。形の鍵と batch の鍵が同じでも、頭の物と頂点か材質の木が違えば別の候補にする
    /// （候補の物は頭の物の形と材質のプログラムで描く。鍵は 64 bit のハッシュを含み、違う中身が同じ鍵になりうる）。
    def levelOf(planner: Planner, split: Split, d: MeshDraw, p: Placement): Int32 \ IO =
        if (p#key < 0) newLevel(split, d, p)
        else {
            let byKey = bucketOf(split#buckets, Mesh3d.contentHash(d#fields#mesh));
            let known = Map.getWithDefault(p#key, Nil, Ref.get(byKey));
            match List.find(level -> isSameHead(planner, MutList.get(level, split#heads), d, p), known) {
                case Some(level) => level
                case None        =>
                    let level = newLevel(split, d, p);
                    Ref.put(Map.insert(p#key, level :: known, Ref.get(byKey)), byKey);
                    level
            }
        }

    def newLevel(split: Split, d: MeshDraw, p: Placement): Int32 \ IO =
        let level = MutList.size(split#firstTexture);
        MutList.push(p#texture, split#firstTexture);
        MutList.push(1, split#subCount);
        MutList.push((d#fields#mesh, p#surface), split#heads);
        level

    /// 候補の頭 head と d が同じ頂点の形で、同じプログラムの材質か（材質の比べは verifiedHandle と同じ控えを引く）。
    def isSameHead(planner: Planner, head: (Mesh3d.Mesh3d, Option[MaterialRequest]), d: MeshDraw, p: Placement): Bool \ IO =
        let (mesh, surface) = head;
        isSameShape(planner, mesh, d#fields#mesh) and (match (surface, p#surface) {
            case (None, None)                 => true
            case (Some((a, _)), Some((b, _))) => isSameMaterialTree(planner, a, b)
            case _                            => false
        })

    def isSameShape(planner: Planner, head: Mesh3d.Mesh3d, asked: Mesh3d.Mesh3d): Bool \ IO =
        Render3d.ContentMatch.isSame(planner#shapes, unchecked_cast(head as Object), unchecked_cast(asked as Object),
            (a, b) -> Mesh3d.isSameContent(unchecked_cast(a as Mesh3d.Mesh3d), unchecked_cast(b as Mesh3d.Mesh3d)))

    def isSameMaterialTree(planner: Planner, head: Scene3d.MaterialFields, asked: Scene3d.MaterialFields): Bool \ IO =
        let (headObj, askedObj) = (unchecked_cast(head as Object), unchecked_cast(asked as Object));
        if (isSameObject(headObj, askedObj) or wasVerified(planner#verified, headObj, askedObj)) true
        else if (isSameProgram(head, asked)) { noteVerified(planner#verified, headObj, askedObj); true }
        else false

    def bucketOf(buckets: HashMap[String, Object], name: String): Ref[Map[Int32, List[Int32]], Static] \ IO =
        let found = buckets.get(name);
        if (Objects.isNull(found)) {
            let made: Ref[Map[Int32, List[Int32]], Static] = Ref.fresh(Static, Map.empty());
            discard buckets.put(name, unchecked_cast(made as Object));
            made
        } else unchecked_cast(found as Ref[Map[Int32, List[Int32]], Static])

    /// 候補 level の中の、材質の絵の並び texture の番号（初めて来た並びは次の番号）。
    def subOf(split: Split, level: Int32, texture: Int32): Int32 \ IO =
        if (MutList.get(level, split#firstTexture) == texture) 0
        else match Map.get((level, texture), Ref.get(split#extraSubs)) {
            case Some(sub) => sub
            case None      =>
                let sub = MutList.get(level, split#subCount);
                MutList.put(sub + 1, level, split#subCount);
                Ref.put(Map.insert((level, texture), sub, Ref.get(split#extraSubs)), split#extraSubs);
                sub
        }

    /// 物ごとの候補の番号から、候補ごとの頭の物と描く物の範囲を作る（描く物は members の後ろへ候補の順に足す・候補の中は来た順）。
    def spansOf(planner: Planner, tables: Tables, split: Split, draws: Array[MeshDraw, Static], placements: Array[Placement, Static],
                levels: Array[Int32, Static], subs: Array[Int32, Static]): List[Group] \ IO =
        let layout = layoutOf(split, levels, subs);
        emitSpans(planner, tables, draws, placements, layout, Array.map(Static, d -> d#culled, draws), indicesTo(Array.length(draws)))

    /// 物ごとの候補の番号と候補ごとの頭の物（どちらも間引く物によらない）。groupOf = 物の候補の番号・heads = 候補の頭の物の番号（候補の中で一番前の物）。
    type alias SpanLayout = { groupOf = Array[Int32, Static], heads = Array[Int32, Static] }

    def layoutOf(split: Split, levels: Array[Int32, Static], subs: Array[Int32, Static]): SpanLayout \ IO =
        let levelCount = MutList.size(split#subCount);
        let offsets = Array.repeat(Static, levelCount + 1, 0);
        prefixFrom(offsets, l -> MutList.get(l, split#subCount), 0, levelCount);
        let n = Array.length(levels);
        let layout = { groupOf = Array.repeat(Static, n, 0), heads = Array.repeat(Static, Array.get(levelCount, offsets), -1) };
        layoutFrom(layout, levels, subs, offsets, 0, n);
        layout

    /// 0 から n − 1 までの番号の並び。
    def indicesTo(n: Int32): Array[Int32, Static] \ IO =
        let out = Array.repeat(Static, n, 0);
        fillIndicesFrom(out, 0, n);
        out

    def fillIndicesFrom(out: Array[Int32, Static], i: Int32, n: Int32): Unit \ IO =
        if (i >= n) ()
        else {
            Array.put(i, i, out);
            fillIndicesFrom(out, i + 1, n)
        }

    /// layout の候補を、picks（番号の小さい順）の中の culled でない物で範囲にする。頭の物の culled も culled に合わせる（picks の外の頭は culled を真にして渡す）。
    def emitSpans(planner: Planner, tables: Tables, draws: Array[MeshDraw, Static], placements: Array[Placement, Static], layout: SpanLayout,
                  culled: Array[Bool, Static], picks: Array[Int32, Static]): List[Group] \ IO =
        let groupCount = Array.length(layout#heads);
        let span = { draws = draws, culled = culled, groupOf = layout#groupOf, picks = picks, counts = Array.repeat(Static, groupCount, 0) };
        countFrom(span, 0, Array.length(picks));
        let starts = Array.repeat(Static, groupCount + 1, 0);
        prefixFrom(starts, k -> Array.get(k, span#counts), 0, groupCount);
        let base = MutList.size(tables#members);
        let ordered: Array[MeshDraw, Static] = Array.empty(Static, Array.get(groupCount, starts));
        let filled = Array.repeat(Static, groupCount + 1, 0);
        Array.copyInto(srcPos = 0, dstPos = 0, len = groupCount + 1, src = starts, filled);
        orderFrom(span, ordered, filled, 0, Array.length(picks));
        pushFrom(ordered, tables#members, 0, Array.length(ordered));
        List.range(0, groupCount) |> List.map(k -> {
            let head = Array.get(k, layout#heads);
            let p = Array.get(head, placements);
            { batch = { head = drawWithCulled(Array.get(head, culled), Array.get(head, draws)), start = base + Array.get(k, starts), count = Array.get(k, span#counts) }, surface = p#surface,
              handle = p#surface |> Option.map(mk -> verifiedHandle(planner, tables, p#handle, fst(mk), snd(mk))) |> Option.getWithDefault(-1) }
        })

    /// emitSpans の物ごとの控え。culled = 間引く物・groupOf = 物の候補の番号・picks = 見る物の番号・counts = 候補の描く物の数。
    type alias SpanWork = { draws = Array[MeshDraw, Static], culled = Array[Bool, Static], groupOf = Array[Int32, Static], picks = Array[Int32, Static], counts = Array[Int32, Static] }

    /// d の culled を c にした物（同じなら d のまま）。
    def drawWithCulled(c: Bool, d: MeshDraw): MeshDraw = if (d#culled == c) d else { culled = c | d }

    /// out[k + 1] = out[k] + sizeOf(k)（k = from..n − 1）。
    def prefixFrom(out: Array[Int32, Static], sizeOf: Int32 -> Int32 \ IO, k: Int32, n: Int32): Unit \ IO =
        if (k >= n) ()
        else {
            Array.put(Array.get(k, out) + sizeOf(k), k + 1, out);
            prefixFrom(out, sizeOf, k + 1, n)
        }

    def pushFrom(xs: Array[MeshDraw, Static], out: MutList[MeshDraw, Static], i: Int32, n: Int32): Unit \ IO =
        if (i >= n) ()
        else {
            MutList.push(Array.get(i, xs), out);
            pushFrom(xs, out, i + 1, n)
        }

    def layoutFrom(layout: SpanLayout, levels: Array[Int32, Static], subs: Array[Int32, Static], offsets: Array[Int32, Static], i: Int32, n: Int32): Unit \ IO =
        if (i >= n) ()
        else {
            layoutOne(layout, levels, subs, offsets, i);
            layoutFrom(layout, levels, subs, offsets, i + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る layoutFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def layoutOne(layout: SpanLayout, levels: Array[Int32, Static], subs: Array[Int32, Static], offsets: Array[Int32, Static], i: Int32): Unit \ IO =
        let group = Array.get(Array.get(i, levels), offsets) + Array.get(i, subs);
        Array.put(group, i, layout#groupOf);
        if (Array.get(group, layout#heads) < 0) Array.put(i, group, layout#heads) else ();
        ()

    def countFrom(span: SpanWork, j: Int32, n: Int32): Unit \ IO =
        if (j >= n) ()
        else {
            countOne(span, j);
            countFrom(span, j + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る countFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def countOne(span: SpanWork, j: Int32): Unit \ IO =
        let i = Array.get(j, span#picks);
        if (Array.get(i, span#culled)) ()
        else {
            let group = Array.get(i, span#groupOf);
            Array.put(Array.get(group, span#counts) + 1, group, span#counts)
        };
        ()

    def orderFrom(span: SpanWork, ordered: Array[MeshDraw, Static], filled: Array[Int32, Static], j: Int32, n: Int32): Unit \ IO =
        if (j >= n) ()
        else {
            orderOne(span, ordered, filled, j);
            orderFrom(span, ordered, filled, j + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る orderFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def orderOne(span: SpanWork, ordered: Array[MeshDraw, Static], filled: Array[Int32, Static], j: Int32): Unit \ IO =
        let i = Array.get(j, span#picks);
        if (Array.get(i, span#culled)) ()
        else {
            let d = drawWithCulled(false, Array.get(i, span#draws));
            let group = Array.get(i, span#groupOf);
            Array.put(d, Array.get(group, filled), ordered);
            Array.put(Array.get(group, filled) + 1, group, filled)
        };
        ()

    // ── 影 ──

    /// 影の地図に描く物か（半透明でなく、withInstanceCastShadows が偽でなく、奥の透ける読みの材質でない）。
    // WhyNot: 閉包を作らず名前の付いた関数のまま filter に渡す — 置いた物ごとに通る道で、毎コマ閉包を作らない。
    def isShadowCasting(i: Scene3d.Instance3d): Bool =
        let f = Scene3d.instanceFieldsOf(i);
        Scene3d.Internal.Instances.castsShadowFields(f) and not Scene3d.isBlendedFields(f)

    /// 影を落とす光（スポットと太陽）ごとに、影の地図を描く batch を分ける。スポットの次に太陽。無ければ空。
    /// 太陽を使えない理由（Scene3d.directionalLightWarning）は、影の有無に関わらずここで鍵ごとに初回 1 回だけ知らせる（場面ごとにここを通る）。
    // WhyNot: 半透明の物に影を落とさせない — 影の地図は 0 か 1 の奥行きで、薄い色ガラスが真っ黒な影を落とす。
    // WhyNot: 光ごとに groupWith で置いた物を分け直さない — 分け方（候補の番号・頭・鍵）は光で変わらず、変わるのは間引く物だけ。
    //   点光源 8 本 × 6 面で 1 コマに置いた物の数 × 48 回の分け直しと配列づくりになる。
    def shadowPlansOf(planner: Planner, tables: Tables, scene: Scene3d.Scene3dCmd, drawn: List[Scene3d.Instance3d]): List[ShadowPlan[SpanBatch]] \ IO =
        Scene3d.directionalLightWarning(scene) |> Option.forEach(line -> warnShadowOnce(planner, "@sun:direction", line));
        let casters = shadowCastersOf(planner, scene);
        let read = casters |> List.exists(found -> not Render3d.isUnreadFace(fst(found)));
        let shared = if (read) Some(sharedCastersOf(planner, tables, List.filter(isShadowCasting, drawn), casters)) else None;
        casters |> List.map(found -> {
            let (light, caster) = found;
            let groups = match shared {
                case Some(sc) if not Render3d.isUnreadFace(light) => casterGroupsOf(planner, tables, sc, light, caster#frustum)
                case _                                            => Nil
            };
            let (skinned, plain) = List.partition(b -> isSkinned(b#head), groups);
            { caster = caster, light = light, plain = plain, skinned = skinned }
        })

    /// 影の地図の光すべてで使う、影を落とす物の分け方（間引かずに 1 回分けた物）と間引きの材料（物の番号ごと）。
    /// free = 骨つきか頂点の無い物（視錐台で間引かない）・mins と maxs = 形の箱・worlds = 置いた行列・all = 全部の物の番号・
    /// reached = 影を落とす点光源（slot）ごとの、境界球が灯りの届く球に掛かる物と free の物の番号（小さい順）。
    type alias SharedCasters = {
        work = PlaceWork, layout = SpanLayout, free = Array[Bool, Static], mins = Array[Vec3.Vec3, Static], maxs = Array[Vec3.Vec3, Static],
        worlds = Array[Mat4.Mat4, Static], all = Array[Int32, Static], reached = Map[Int32, Array[Int32, Static]]
    }

    def sharedCastersOf(planner: Planner, tables: Tables, solid: List[Scene3d.Instance3d], casters: List[(ShadowLight, ShadowCaster)]): SharedCasters \ IO =
        let w = placeWorkOf(grouping(planner, tables, _ -> false, _ -> false, false, defaultShaderVariant(), false), List.toArray(Static, solid));
        discard placeSome(w, Int32.maxValue());
        let fields = Array.map(Static, Scene3d.instanceFieldsOf, w#placed);
        let boxes = Array.map(Static, f -> Mesh3d.bounds(f#mesh), fields);
        let lights = casters |> List.filterMap(found -> pointLightOf(fst(found))) |> List.distinctWith((a, b) -> a#slot == b#slot);
        // WhyNot: 点光源の無い場面で境界球を求めない — 太陽とスポットは届く球で外さず、物ごとに角 8 つを写すだけ損になる。
        let spheres = if (List.isEmpty(lights)) Array.empty(Static, 0) else boundingSpheresOf(fields);
        { work = w, layout = layoutOf(w#split, w#levels, w#subs),
          free = Array.map(Static, f -> Option.nonEmpty(Scene3d.Internal.Instances.skinningOfFields(f)) or Mesh3d.vertexCount(f#mesh) == 0, fields),
          mins = Array.map(Static, b -> b#min, boxes), maxs = Array.map(Static, b -> b#max, boxes), worlds = Array.map(Static, f -> f#world, fields),
          all = indicesTo(Array.length(fields)), reached = lights |> List.map(light -> (light#slot, reachedBy(light, spheres))) |> List.toMap }

    /// 物ごとの world の箱を囲む球（4 つずつ: 中心 x・y・z と半径）。骨つきと頂点の無い物は半径を無限大にする（どの灯りの届く球にも掛かる）。
    def boundingSpheresOf(fields: Array[Scene3d.InstanceFields, Static]): Array[Float64, Static] \ IO =
        let out = Array.repeat(Static, 4 * Array.length(fields), 0.0);
        spheresFrom(fields, out, 0, Array.length(fields));
        out

    def spheresFrom(fields: Array[Scene3d.InstanceFields, Static], out: Array[Float64, Static], i: Int32, n: Int32): Unit \ IO =
        if (i >= n) ()
        else {
            putSphere(out, i, Scene3d.Internal.Instances.worldBoundsOfFields(Array.get(i, fields)));
            spheresFrom(fields, out, i + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る spheresFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def putSphere(out: Array[Float64, Static], i: Int32, bounds: Option[Mesh3d.Bounds]): Unit \ IO = match bounds {
        case None    => Array.put(Float64.positiveInfinity(), 4 * i + 3, out); ()
        case Some(b) =>
            let (hx, hy, hz) = ((b#max#x - b#min#x) * 0.5, (b#max#y - b#min#y) * 0.5, (b#max#z - b#min#z) * 0.5);
            Array.put((b#min#x + b#max#x) * 0.5, 4 * i, out);
            Array.put((b#min#y + b#max#y) * 0.5, 4 * i + 1, out);
            Array.put((b#min#z + b#max#z) * 0.5, 4 * i + 2, out);
            Array.put(Num.sqrt(hx * hx + hy * hy + hz * hz), 4 * i + 3, out);
            ()
    }

    /// 境界球が点光源 light の届く球（中心は灯り・半径は面の far）に掛かる物の番号（小さい順）。
    // WhyNot: 届く球の外の物を 6 面の視錐台で 1 つずつ見ない — 灯りは far より先を照らさず、その物の奥行きは届く球の中の受ける点より遠いので影を落とさない
    //   （影を落とすビルボードも同じ球で選ぶ・Scene3d.PointShadows.castingBillboardsOf）。
    def reachedBy(light: Scene3d.PointShadows.ShadowedPointLight, spheres: Array[Float64, Static]): Array[Int32, Static] \ IO =
        let out = MutList.empty(Static);
        reachedFrom(light#position#x, light#position#y, light#position#z, light#far, spheres, out, 0, Array.length(spheres) / 4);
        MutList.toArray(Static, out)

    def reachedFrom(lx: Float64, ly: Float64, lz: Float64, far: Float64, spheres: Array[Float64, Static], out: MutList[Int32, Static], i: Int32, n: Int32): Unit \ IO =
        if (i >= n) ()
        else {
            pushIfReached(lx, ly, lz, far, spheres, out, i);
            reachedFrom(lx, ly, lz, far, spheres, out, i + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る reachedFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def pushIfReached(lx: Float64, ly: Float64, lz: Float64, far: Float64, spheres: Array[Float64, Static], out: MutList[Int32, Static], i: Int32): Unit \ IO =
        let dx = Array.get(4 * i, spheres) - lx;
        let dy = Array.get(4 * i + 1, spheres) - ly;
        let dz = Array.get(4 * i + 2, spheres) - lz;
        let reach = far + Array.get(4 * i + 3, spheres);
        if (dx * dx + dy * dy + dz * dz > reach * reach) () else MutList.push(i, out);
        ()

    /// 光 light（視錐台 frustum）の影の地図の候補（分け方は sc のまま・間引く物だけが光ごと）。点光源は届く球に掛かる物だけを視錐台で見る。
    def casterGroupsOf(planner: Planner, tables: Tables, sc: SharedCasters, light: ShadowLight, frustum: Frustum.Frustum): List[SpanBatch] \ IO =
        let w = sc#work;
        let picks = pointLightOf(light) |> Option.flatMap(p -> Map.get(p#slot, sc#reached)) |> Option.getWithDefault(sc#all);
        let culled = Array.repeat(Static, Array.length(w#placed), true);
        cullFrom(sc, frustum, picks, culled, 0, Array.length(picks));
        emitSpans(planner, tables, w#draws, w#placements, sc#layout, culled, picks) |> List.map(gr -> gr#batch)

    def cullFrom(sc: SharedCasters, frustum: Frustum.Frustum, picks: Array[Int32, Static], culled: Array[Bool, Static], j: Int32, n: Int32): Unit \ IO =
        if (j >= n) ()
        else {
            cullOne(sc, frustum, Array.get(j, picks), culled);
            cullFrom(sc, frustum, picks, culled, j + 1, n)
        }

    /// i 番の物を間引くか（Scene3d.isOutsideFrustum と同じ答え）。
    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る cullFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def cullOne(sc: SharedCasters, frustum: Frustum.Frustum, i: Int32, culled: Array[Bool, Static]): Unit \ IO =
        let out = if (Array.get(i, sc#free)) false
            else not Frustum.intersectsBox(frustum, Array.get(i, sc#mins), Array.get(i, sc#maxs), Array.get(i, sc#worlds));
        Array.put(out, i, culled);
        ()

    def pointLightOf(light: ShadowLight): Option[Scene3d.PointShadows.ShadowedPointLight] = match light {
        case ShadowLight.Point(p) => Some(p#light)
        case _                    => None
    }

    /// 場面のベイクした影の灯りの枠の表（Scene3d.Internal.Baked.slotsOf。+smask でない場面は空）。場面の点光源の影の面を作る時に 1 回だけ求め、
    /// 面と色の pass の uBaked が同じ表を読む。合わない物と動く物と、点光源の影より前に付けたベイクした影は 1 回ずつ知らせる。
    def bakedSlotsOf(planner: Planner, scene: Scene3d.Scene3dCmd, atlas: Scene3d.PointShadows.Atlas): Vector[Scene3d.Internal.Baked.Slot] \ IO =
        Scene3d.Internal.Baked.orderWarningOf(scene) |> Option.forEach(kl -> warnOnce(planner, fst(kl), snd(kl)));
        if (not Render3d.ProgramKey.passVariantOf(scene)#bakedShadows) Vector.empty()
        else match scene#bakedShadows {
            case None    => Vector.empty()
            case Some(b) =>
                let frame = Scene3d.Internal.Baked.frameOf(b, scene);
                Scene3d.Internal.Baked.warningsOf(b, frame, scene) |> List.forEach(kl -> warnOnce(planner, fst(kl), snd(kl)));
                let slots = Scene3d.Internal.Baked.slotsOf(b, frame, atlas#lights);
                let names = slots |> Vector.toList |> List.filter(s -> s#channel >= 0) |> List.flatMap(s -> s#dynamicCasters) |> List.distinct;
                if (List.isEmpty(names)) ()
                else warnOnce(planner, "@baked-moving", "scene3d: ベイクした影の灯りの範囲にベイクしていない物がある（その灯りはベイクした物も影の地図を読む。"
                    + "名前の無い物・材質の無い物・ベイクしていない静物も数える）: ${String.intercalate(",", List.take(8, names))}");
                slots
        }

    /// 影を落とす光（スポットがあれば先・太陽・点光源の面の順）。Output.Depth の場面と、置いた物の無い場面は空。
    def shadowCastersOf(planner: Planner, scene: Scene3d.Scene3dCmd): List[(ShadowLight, ShadowCaster)] \ IO =
        let spot = spotCasterOf(planner, scene) |> Option.map(found -> { let (i, caster) = found; (ShadowLight.Spot(i), caster) }) |> Option.toList;
        let sun = Scene3d.directionalShadowOf(scene) |> Option.map(sunCasterOf(planner, scene)) |> Option.toList;
        List.flatten(spot :: sun :: pointCastersOf(planner, scene) :: Nil)

    /// 点光源の影の面（影を落とす灯り × 面 6 つ・灯りは slot の順・面は 0〜5）。面ごとの視錐台で影を落とす物を間引く。
    /// atlas を maxShadowMapSize() に収めるため面の一辺を縮めた時は 1 回知らせる（縮めた値は Scene3d.PointShadows.atlasOf が決める）。
    def pointCastersOf(planner: Planner, scene: Scene3d.Scene3dCmd): List[(ShadowLight, ShadowCaster)] \ IO =
        Scene3d.PointShadows.atlasOf(Scene3d.pickLights(scene)) |> Option.toList |> List.flatMap(atlas -> {
            if (atlas#requestedSize > atlas#tileSize)
                warnShadowOnce(planner, "pointSize", "scene3d: 点光源の影の mapSize ${atlas#requestedSize} は atlas（上限 ${maxShadowMapSize()}）に収まらない"
                    + " — 面の一辺 ${atlas#tileSize} で描く（maxShadowedLights を減らすか mapSize を下げる）")
            else ();
            scene#pointShadows |> Option.forEach(m -> {
                if (m#maxShadowedLights > Scene3d.maxShadowedPointLights())
                    warnShadowOnce(planner, "pointLights", "scene3d: 点光源の影の maxShadowedLights ${m#maxShadowedLights} は上限より多い — ${Scene3d.maxShadowedPointLights()} 本で描く")
                else ();
                if (m#pcfRadius > atlas#pcfRadius)
                    warnShadowOnce(planner, "pointPcf", "scene3d: 点光源の影の pcfRadius ${m#pcfRadius} は面の一辺 ${atlas#tileSize} に対して大きい — ${atlas#pcfRadius} で数える")
                else ()
            });
            // WhyNot: だれも読まない灯りの面を外さない — 外すと場面に点光源の面が 1 つも無くなり、受ける側が atlas を引けず、ベイクした値の channel も渡らない。
            // WhyNot: 持ち越した集まりもその面から外さない — 持ち越した集まりは場面ごとに 1 つの並びで、どの影の面にも同じ物を描く（面ごとに選ぶ道が無い）。
            //   読まない面に描くだけで絵は変わらず、中身が同じ面は前のコマから持ち越して描き直さない。
            let slots = bakedSlotsOf(planner, scene, atlas);
            let isUnread = (light: Scene3d.PointShadows.ShadowedPointLight) ->
                light#pointIndex < Vector.length(slots) and { let s = Vector.get(light#pointIndex, slots); s#channel >= 0 and not s#readsMap };
            atlas#lights |> List.flatMap(light -> List.range(0, 6) |> List.map(face ->
                (ShadowLight.Point({ atlas = atlas, light = light, face = face, unread = isUnread(light), slots = slots }),
                 { matrix = Vector.get(face, light#faces), frustum = Vector.get(face, light#frustums),
                   settings = { mapSize = atlas#tileSize, bias = atlas#bias, pcfRadius = atlas#pcfRadius, strength = light#strength } })))
        })

    /// 太陽の影の地図を描く光。設定が上限を超えて頭打ちになった時は 1 回知らせる（頭打ちの値は Scene3d.directionalShadowOf が決める）。
    def sunCasterOf(planner: Planner, scene: Scene3d.Scene3dCmd, setup: Scene3d.SunShadowSetup): (ShadowLight, ShadowCaster) \ IO =
        Scene3d.directionalLightOf(scene) |> Option.flatMap(l -> l#shadow) |> Option.forEach(s -> {
            if (s#mapSize > maxShadowMapSize())
                warnShadowOnce(planner, "sunSize", "scene3d: 太陽の影の mapSize ${s#mapSize} は大きすぎる — ${maxShadowMapSize()} で描く")
            else ();
            if (s#pcfRadius > maxShadowPcfRadius())
                warnShadowOnce(planner, "sunPcf", "scene3d: 太陽の影の pcfRadius ${s#pcfRadius} は大きすぎる — ${maxShadowPcfRadius()} で数える")
            else ()
        });
        (ShadowLight.Sun(setup), { matrix = setup#matrix, frustum = setup#frustum,
                                   settings = { mapSize = setup#mapSize, bias = setup#depthBias, pcfRadius = setup#pcfRadius, strength = setup#strength } })

    /// 影を落とすスポット。Output.Depth の場面と、置いた物の無い場面は None。
    /// mapSize が 0 以下の shadow は無い物として扱う。2 本目以降の shadow は使わない（1 回知らせる）。
    /// 返すのは (pickLights の後の並びの番号, 光)。
    def spotCasterOf(planner: Planner, scene: Scene3d.Scene3dCmd): Option[(Int32, ShadowCaster)] \ IO =
        match scene#output {
            case Scene3d.Output.Depth(_) => None
            case Scene3d.Output.Color if not Scene3d.hasDrawnInstance(scene) => None
            case Scene3d.Output.Color =>
                let casters = Scene3d.pickLights(scene)#spotLights
                    |> List.mapWithIndex((i, spot) -> spot#shadow |> Option.filter(m -> m#mapSize > 0)
                        |> Option.map(m -> (i, { matrix = Scene3d.shadowMatrix(spot), frustum = Scene3d.shadowFrustumOf(spot),
                                                 settings = { bias = Scene3d.spotShadowDepthBiasOf(spot, m#bias) | m } })))
                    |> List.filterMap(identity);
                if (List.length(casters) > 1)
                    warnShadowOnce(planner, "second", "scene3d: 影を落とすスポットが 1 つの場面に 2 本以上ある — 最初の 1 本だけが影を落とす")
                else ();
                List.head(casters)
        }

    /// 影についての知らせを種類ごとに 1 回だけ出す。
    pub def warnShadowOnce(planner: Planner, kind: String, message: String): Unit \ IO = warnOnceIn(planner#shadowWarnedRef, kind, message)

    // ── batch に分けて並べる ──

    /// 候補に分けた場面を batch に分けて描く順に並べ、描く物の姿勢の行を振って、割り当てと一緒に返す。orders = backend が聞いた材質の順に返した順の番号。
    /// 姿勢の行は場面の順に、頂点の色の骨つき → 不透明の材質 → 半透明（遠い順）→ 影の地図の骨つきの batch の順で振る（1 体ごとの値の番号も同じ並び）。
    /// 姿勢の行か 1 体ごとの値が上限を超えると後ろから落ちるので、半透明の物は目に近い物から落ちる。
    pub def planScenes(planner: Planner, caps: PlanCaps, orders: Vector[Int32], grouped: Grouped): (List[ScenePlan[SpanBatch]], PoseRows) \ IO =
        let rows = Ref.fresh(Static, noRows(caps#poseRowLimit));
        let plans = grouped#scenes |> List.map(s -> {
            let draws = sceneDrawsOf(planner, orders, s);
            withPoseRows(rows, grouped#members, draws);
            s#shadowPlans |> List.forEach(sp -> sp#skinned |> List.forEach(spanPoseRows(rows, grouped#members)));
            { cmd = s#cmd, mainPass = s#mainPass, draws = draws, shadowPlans = s#shadowPlans, multis = List.map(Render3d.MultiMeshPlan.plannedOf(orders), s#multis) }
        });
        (plans, Ref.get(rows))

    /// 候補を頂点の色で描く batch と材質の batch に分ける。orders = backend の答え（handle の番号で引く。0 なら頂点の色で描く）。
    pub def splitGroups(groups: List[Group], orders: Vector[Int32]): (List[SpanBatch], List[MaterialBatch[SpanBatch]]) =
        let (plain, materials) = groups |> List.foldLeft(addGroup(orders), (Nil, Nil));
        (List.reverse(plain), List.reverse(materials))

    def addGroup(orders: Vector[Int32], acc: (List[SpanBatch], List[MaterialBatch[SpanBatch]]), g: Group): (List[SpanBatch], List[MaterialBatch[SpanBatch]]) =
        let (plain, materials) = acc;
        match g#surface |> Option.flatMap(materialBatchOf(orders, g)) {
            case Some(d) => (plain, d :: materials)
            case None    => (g#batch :: plain, materials)
        }

    /// 候補 g の材質 mk の batch（backend が使えないと答えたら None）。
    def materialBatchOf(orders: Vector[Int32], g: Group, mk: MaterialRequest): Option[MaterialBatch[SpanBatch]] =
        let (m, kind) = mk;
        let order = Vector.get(g#handle, orders);
        if (order == 0) None else Some({ handle = g#handle, order = order, kind = kind, material = m, batch = g#batch })

    /// 描く骨つきの物に姿勢の行を割り当てる（members の中の物を、行を振った物に置き換える）。
    def withPoseRows(rows: Ref[PoseRows, Static], members: MutList[MeshDraw, Static], draws: SceneDraws[SpanBatch]): Unit \ IO =
        draws#skinned |> List.forEach(spanPoseRows(rows, members));
        draws#opaque |> List.forEach(d -> spanPoseRows(rows, members, d#batch));
        draws#blended |> List.forEach(d -> spanPoseRows(rows, members, d#batch))

    def spanPoseRows(rows: Ref[PoseRows, Static], members: MutList[MeshDraw, Static], b: SpanBatch): Unit \ IO =
        if (not isSkinned(b#head)) () else poseRowsFrom(rows, members, b#start, b#start + b#count)

    def poseRowsFrom(rows: Ref[PoseRows, Static], members: MutList[MeshDraw, Static], i: Int32, end: Int32): Unit \ IO =
        if (i >= end) ()
        else {
            MutList.put(withPoseRow(rows, MutList.get(i, members)), i, members);
            poseRowsFrom(rows, members, i + 1, end)
        }

    /// 候補を batch に分けて描く順に並べる。
    // WhyNot: 不透明の物を来た順のまま描かない — 深度で前後が決まるので順は同じ深さの面の勝ち方しか変えず、batch にするとプログラムの切り替えも draw も減る。
    def sceneDrawsOf(planner: Planner, orders: Vector[Int32], s: GroupedScene): SceneDraws[SpanBatch] =
        let (vertexColored, materials) = splitGroups(s#groups, orders);
        let (skinned, plain) = List.partition(b -> isSkinned(b#head), vertexColored);
        let billboards = billboardDrawsOf(s#cmd#scene);
        match s#mainPass {
            case ScenePassSpec.Color =>
                let (blended, solid) = List.partition(d -> d#material#blend, materials);
                { plain = plain, skinned = skinned, opaque = materialsInOrder(planner, solid),
                  blended = Scene3d.blendOrderOf(s#cmd#scene#camera#eye, d -> d#batch#head#fields, blended), billboards = billboards }
            case ScenePassSpec.DepthOut(_) =>
                { plain = plain, skinned = skinned, opaque = materialsInOrder(planner, materials), blended = Nil, billboards = billboards }
        }

    /// 場面のビルボード（来た順）。視錐台は置いた物の間引きと同じ Scene3d.frustumOf。
    // WhyNot: 視錐台の外のビルボードを列から外さない — GL は絵が見つからない知らせを間引く前に出すので、外した物の知らせが消える。
    def billboardDrawsOf(scene: Scene3d.Scene3dCmd): List[BillboardDraw] =
        let frustum = Scene3d.frustumOf(scene);
        scene#billboards |> List.map(b -> { fields = Scene3d.billboardFieldsOf(b), culled = Scene3d.isBillboardOutsideFrustum(frustum, b) })

    /// 材質の batch の描く順。backend の順の番号で並べる。DrawMode.OneByOne は来た順のまま（並べ替えの影響も on と off の差に出す）。
    pub def materialsInOrder(planner: Planner, batches: List[MaterialBatch[SpanBatch]]): List[MaterialBatch[SpanBatch]] =
        match planner#drawMode {
            case DrawMode.Instanced => inDrawOrder(d -> d#order, batches)
            case DrawMode.OneByOne  => batches
        }
}
