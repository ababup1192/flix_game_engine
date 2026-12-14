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
    /// 場面の絵の置き場あふれ・空・lightmap・uv の無い法線マップ）・skinWarnedRef = ジョイントの数の食い違いを知らせた形（contentHash）・shadowWarnedRef = 影について知らせ済みの種類・sunHeldRef = 太陽の影の地図に使った向き（新しい順・heldSunDirection）・
    /// crowdedScenesRef = 置いた物が多いのに staticGroup の無い場面が続いた数（noteStaticGroupHint）・
    /// shapeSplitScenesRef = draw call が多く、その半分超が形の違いで分かれた場面が続いた数（noteDrawCallHint）・
    /// sameShapeScenesRef = instances に同じ形と材質の物が多い場面が続いた数（noteSameShapeHint）・
    /// spreadScenesRef = 散らばりすぎた MultiMesh のある場面が続いた数（Render3d.MultiMeshPlan.noteSpreadHint）・
    /// verified = 候補の頭の材質が聞いた材質と同じ GLSL を生むと確かめた組の、コマをまたぐ控え（verifiedHandle）・
    /// shapes = 候補の頭の形と同じ頂点と確かめた形の組の、コマをまたぐ控え（levelOf）・
    /// remade = 同じ中身の作り直しの数 [今のコマの材質（noteRemadeMaterials）, 材質の続いたコマ, 前に引き取ってからの材質, 前に引き取ってからの集まり（noteRemadeGroup）]・
    /// interned = 材質の木の中身で引く表（Render3d.ScenePlan.MaterialIntern。計画の頭で、同じ木の材質を前に見た値の木と Lazy を借りた値に置き換える）・
    /// colorLayout・shadowLayout = 色と影それぞれで、前のコマの大きい場面の batch の分け方（frameBatches）。
    /// combineMode = 集まりを繋ぐ時の繋ぎ方（Scene3d.StaticBatch.CombineMode。頂点の tint を読めるのは GL の描き手だけなので freshGlPlanner だけが旗を立てる）。
    pub type alias Planner = {
        placement = Render3d.ScenePlan.StaticPlacement.Cache, drawMode = DrawMode, combineMode = Scene3d.StaticBatch.CombineMode, sceneWarnedRef = Ref[Set[String], Static], skinWarnedRef = Ref[Set[String], Static], shadowWarnedRef = Ref[Set[String], Static], sunHeldRef = Ref[List[Vec3.Vec3], Static],
        crowdedScenesRef = Ref[Int32, Static], shapeSplitScenesRef = Ref[Int32, Static], sameShapeScenesRef = Ref[Int32, Static], spreadScenesRef = Ref[Int32, Static],
        colorLayout = LayoutCache, shadowLayout = LayoutCache,
        verified = IdentityCache.IdentityCache, shapes = Render3d.ContentMatch.Checked, remade = Array[Int32, Static], interned = Render3d.ScenePlan.MaterialIntern.MaterialIntern
    }

    /// 旗の無い繋ぎ方の計画の状態（WebGPU の描き手とテスト）。
    pub def freshPlanner(drawMode: DrawMode): Planner \ IO = plannerWith({ vertexTints = false, sharedShapes = false }, drawMode)

    /// GL の描き手の計画の状態（頂点の tint を読む版を持つので tint を越えて繋ぎ、draw の数が CPU に効くので 2 回以上使う小さな形も繋ぐ）。
    pub def freshGlPlanner(drawMode: DrawMode): Planner \ IO = plannerWith({ vertexTints = true, sharedShapes = true }, drawMode)

    def plannerWith(combineMode: Scene3d.StaticBatch.CombineMode, drawMode: DrawMode): Planner \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { placement = Render3d.ScenePlan.StaticPlacement.fresh(), drawMode = drawMode, combineMode = combineMode, sceneWarnedRef = Ref.fresh(Static, Set.empty()), skinWarnedRef = Ref.fresh(Static, Set.empty()),
          shadowWarnedRef = Ref.fresh(Static, Set.empty()), sunHeldRef = Ref.fresh(Static, Nil), crowdedScenesRef = Ref.fresh(Static, 0), shapeSplitScenesRef = Ref.fresh(Static, 0),
          sameShapeScenesRef = Ref.fresh(Static, 0), spreadScenesRef = Ref.fresh(Static, 0), verified = IdentityCache.fresh(), shapes = Render3d.ContentMatch.fresh(),
          colorLayout = freshLayoutCache(), shadowLayout = freshLayoutCache(),
          remade = Array#{0, 0, 0, 0} @ Static, interned = Render3d.ScenePlan.MaterialIntern.fresh() }
    }

    /// 描き手の画面のコマの終わりに 1 回呼ぶ（確かめた組の世代を進め、作り直しの知らせの数を締める）。
    // WhyNot: Pass ごとの prepare で世代を進めない — 1 コマに何度も進むと、前のコマの組が次のコマまで残らない。
    pub def endPlannerFrame(planner: Planner): Unit \ IO =
        rotateLayout(planner#colorLayout);
        rotateLayout(planner#shadowLayout);
        IdentityCache.advance(planner#verified);
        Render3d.ContentMatch.advance(planner#shapes);
        noteMaterialRebuildHint(planner);
        Render3d.ScenePlan.MaterialIntern.endFrame(planner#interned)

    // WhyNot: Objects.equals で比べない — Flix の値が equals を中身の比べにした時に、木を辿る比べへ黙って戻る（ShaderGen.isSameSpec と同じ）。
    def isSameObject(a: Object, b: Object): Bool \ IO = new WeakReference(a).refersTo(b)

    /// head の値を asked の値と比べて同じと確かめてあるか。
    def wasVerified(v: IdentityCache.IdentityCache, head: Object, asked: Object): Bool \ IO =
        IdentityCache.lookup(v, head) |> Option.exists(found -> isSameObject(found, asked))

    def noteVerified(v: IdentityCache.IdentityCache, head: Object, asked: Object): Unit \ IO = IdentityCache.put(v, head, asked)

    // ── 同じ中身の作り直しの数と知らせ（@material-rebuild-hint・@static-group-rebuild-hint）──

    /// 材質の表（GL の Render3d.Material・WebGPU の Render3d.WebGpuMaterials）が、前に組んだ材質と同じ木を、知らない参照の木で n 回引いた（Render3d.MaterialCacheCheck.Verdict.SameTree）。
    pub def noteRemadeMaterials(planner: Planner, n: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let r = planner#remade;
        Array.put(Array.get(0, r) + n, 0, r);
        Array.put(Array.get(2, r) + n, 2, r)
    }

    /// 動かない物の集まりを、items の値は同じまま作り直した（Render3d.StaticRows）。
    pub def noteRemadeGroup(planner: Planner): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let r = planner#remade;
        Array.put(Array.get(3, r) + 1, 3, r)
    }

    /// counts に、前に呼んでからの同じ中身の作り直しの数（remadeMaterials・remadeGroups）を入れて返し、数を 0 に戻す。
    pub def withRemadeCounts(planner: Planner, counts: FrameDiagnostics.Scene3dCounts): FrameDiagnostics.Scene3dCounts \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let r = planner#remade;
        let (materials, groups) = (Array.get(2, r), Array.get(3, r));
        Array.put(0, 2, r);
        Array.put(0, 3, r);
        { remadeMaterials = materials, remadeGroups = groups | counts }
    }

    /// 同じ木の材質を知らない参照で引いたコマが Render3d.rebuildStreakLimit() コマ続いたら、1 回だけ知らせる（コマの終わりに 1 回）。
    // WhyNot: 1 コマの数で知らせない — 読み込みの途中に同じ木の材質が何コマかに分かれて届くのは正しい使い方。
    // WhyNot: 材質の値（MaterialFields）の参照で数えない — withParams・withTint・withAlphaBlend は木の参照をそのまま渡すので、毎コマ呼んでも木を比べ直さない。
    def noteMaterialRebuildHint(planner: Planner): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let r = planner#remade;
        let streak = if (Array.get(0, r) > 0) Array.get(1, r) + 1 else 0;
        Array.put(0, 0, r);
        Array.put(streak, 1, r);
        if (streak >= Render3d.rebuildStreakLimit())
            warnOnce(planner, "@material-rebuild-hint", "scene3d: 前に組んだ材質と同じ木（ShaderDoc の spec・emission）を、新しく作った木で ${streak} コマ続けて受けている — "
                + "材質は読み込みの時に 1 回作って Resources に持ち、毎コマ同じ値を渡す。毎コマ変える数は ShaderDoc の param にして Scene3d.withParams で、"
                + "1 体ごとの色と透け具合は Scene3d.withTint・Scene3d.withDitherOpacity で渡す（木を作り直すと毎コマ木のハッシュと木の比べを払う）")
        else ()
    }

    /// 置いた物が staticHintInstances() 個を超え、staticGroup が 1 つも無い場面が staticHintScenes() 回続いたら、1 回だけ知らせる（GL と WebGPU が場面ごとに呼ぶ）。
    /// placed = 場面の instances と集まりの物の数（MultiMesh の体は入れない・Render3d.StaticRows.placedCountOf / itemCountOf）。
    // WhyNot: 1 回超えただけで知らせない — 人の多い場面を一瞬通るだけのゲームにまで、まとめ直しを勧めることになる。
    pub def noteStaticGroupHint(planner: Planner, placed: Int32, scene: Scene3d.Scene3dCmd): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let crowded = placed > staticHintInstances() and List.isEmpty(scene#groups);
        let streak = if (crowded) Ref.get(planner#crowdedScenesRef) + 1 else 0;
        Ref.put(streak, planner#crowdedScenesRef);
        if (streak >= staticHintScenes())
            warnOnce(planner, "@static-group-hint", "scene3d: 置いた物が ${placed} 個あり自動バッチが成立していない。固定物は instances の順序と材質を確認。種類と位置の表から配置するなら読み込み時に Scene3d.placeMany を使う。"
                + "同じ形で動く群れは MultiMesh3d.animated または MultiMesh3d.build を検討（docs/scene3d.md）")
        else ()
    }

    /// instances の中の同じ形と材質の物（1 つの候補にまとまった物）が sameShapeHintCount() 体以上ある場面が staticHintScenes() 回続いたら、1 回だけ知らせる
    /// （groupScenesWith が場面ごとに呼ぶ）。largest = 場面の候補の描く物の数の一番大きい物（間引いた物と集まりの物は入らない）。
    // WhyNot: noteStaticGroupHint に足して 1 つの文にしない — あちらは置いた物の数だけで鳴り、形の違う町（30 種 × 数百）でも鳴る。こちらは同じ形が多い時だけで、勧める口が違う。
    // WhyNot: 材質を中身で比べて数えない — 候補は材質の値と形でまとまった物で、毎コマ材質を作り直すゲームでは分かれて鳴らないが、その時は noteStaticGroupHint が数だけで鳴る。
    pub def noteSameShapeHint(planner: Planner, largest: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let crowded = largest >= sameShapeHintCount();
        let streak = if (crowded) Ref.get(planner#sameShapeScenesRef) + 1 else 0;
        Ref.put(streak, planner#sameShapeScenesRef);
        if (streak >= staticHintScenes())
            warnOnce(planner, "@same-shape-hint", "scene3d: 同じ形と材質の物が ${largest} 体 instances にある。固定物は順序と自動バッチの条件を確認。"
                + "影なしで時刻や初期値から動かすなら MultiMesh3d.animated、行列を個別に更新するなら MultiMesh3d.build を検討（docs/scene3d.md）")
        else ()
    }

    /// noteSameShapeHint が多いと見る同じ形の物の数（docs/scene3d.md の目安と同じ数。ブラウザで MultiMesh3d が 1 コマ 1 ms 以上縮める境目）。
    pub def sameShapeHintCount(): Int32 = 2000

    /// 場面の pass の draw call が drawCallHintCalls() を超え、その半分超が形の違い（Counts.BatchBreak.Mesh）で分かれた場面が staticHintScenes() 回続いたら、1 回だけ知らせる
    /// （GL と WebGPU が場面ごとに呼ぶ）。drawCalls と meshBreaks = その場面の pass の draw call の数と、そのうち形の違いで分かれた数（影の地図の pass は入れない）。
    // WhyNot: コマごとにまとめて数えない — 場面ごとに数えるので、1 コマに小さな場面（ミニマップ）が混ざると続いた数が 0 に戻って鳴らない。
    //   noteStaticGroupHint と同じ作りで、まとめるなら 2 つを一緒に替える。
    // WhyNot: 置いた物の数で知らせない — 違う形の小物 800 個は置いた物の線（staticHintInstances）に届かないまま、draw call だけが 800 になる。
    pub def noteDrawCallHint(planner: Planner, drawCalls: Int32, meshBreaks: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let split = drawCalls > drawCallHintCalls() and meshBreaks * 2 > drawCalls;
        let streak = if (split) Ref.get(planner#shapeSplitScenesRef) + 1 else 0;
        Ref.put(streak, planner#shapeSplitScenesRef);
        if (streak >= staticHintScenes())
            warnOnce(planner, "@draw-call-hint", "scene3d: 場面の draw call が ${drawCalls} あり、うち ${meshBreaks} は形の違いで分かれた。固定物は自動バッチの条件と材質の違いを確認。"
                + "種類と位置の表なら Scene3d.placeMany、区画単位で切り替えるなら Scene3d.staticGroup を読み込み時に作る（docs/scene3d.md）")
        else ()
    }

    /// noteDrawCallHint が多いと見る draw call の数。
    pub def drawCallHintCalls(): Int32 = 300

    /// noteStaticGroupHint が多いと見る置いた物の数。
    pub def staticHintInstances(): Int32 = 2000

    /// noteStaticGroupHint が知らせるまでに続く場面の数（60 fps で約 2 秒）。
    pub def staticHintScenes(): Int32 = 120

    /// 場面についての知らせを鍵ごとに 1 回だけ出す。
    pub def warnOnce(planner: Planner, key: String, message: String): Unit \ IO = warnOnceIn(planner#sceneWarnedRef, key, message)

    /// warned に無い鍵なら控えて message を出す。
    pub def warnOnceIn(warned: Ref[Set[String], Static], key: String, message: String): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Set.memberOf(key, Ref.get(warned))) ()
        else {
            Ref.put(Set.insert(key, Ref.get(warned)), warned);
            Log.warn(message)
        }
    }

    /// backend に聞いて決める描き先の能力。alphaToOne = 標本つきの描き先で cutout を alpha to coverage で抜けるか・poseRowLimit = 姿勢の行の数の上限。
    pub type alias PlanCaps = { alphaToOne = Bool, poseRowLimit = Int32 }

    /// 場面 1 つを描く材料を batch に分け終えた物（どれも描く順に並べてある）。plain = 材質の無い骨の無い物・skinned = 材質の無い骨つきの物・
    /// opaque = 不透明の材質の物（Output.Depth では材質で描く物）・blended = 半透明の材質の物（1 体ずつの batch を Scene3d.Backend.blendOrderOf の順＝目から遠い物から。Output.Depth では空）・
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
    /// frustum = 通常のメッシュ・ビルボード・MultiMesh が共有する、このカメラの視錐台。影の判定には各光源の視錐台を使う。
    pub type alias ScenePlan[b] = { cmd = Scene3d.RenderCmd, frustum = Frustum.Frustum, mainPass = ScenePassSpec, draws = SceneDraws[b], shadowPlans = List[ShadowPlan[b]], multis = List[Render3d.MultiMeshPlan.Planned] }

    /// 材質を backend に聞く 1 つ（材質とプログラムの版）。聞く並びの番号が、そのまま材質の表の番号（MaterialBatch#handle）になる。
    pub type alias MaterialRequest = (Scene3d.MaterialFields, ProgramKind)

    /// batch の候補 1 つ。surface = 頭の物の材質とプログラムの版（無ければ頂点の色で描く）・handle = surface を聞いた番号（surface が無ければ -1）。
    pub type alias Group = { batch = SpanBatch, surface = Option[MaterialRequest], handle = Int32 }

    /// 置いた物を batch の候補に分け終えた場面 1 つ。shadowPlans = 影の地図の batch（姿勢の行はまだ振っていない）・multis = 場面の multiMeshes の材質を聞いた物。
    pub type alias GroupedScene = { cmd = Scene3d.RenderCmd, frustum = Frustum.Frustum, mainPass = ScenePassSpec, groups = List[Group], shadowPlans = List[ShadowPlan[SpanBatch]], multis = List[Render3d.MultiMeshPlan.Grouped] }

    /// 1 回の prepare の計画の答え。members = batch の描く物（batch ごとに続けて並ぶ・SpanBatch の start が指す）・requests = backend に聞く材質（聞いた順）。
    pub type alias Grouped = { scenes = List[GroupedScene], requests = Vector[MaterialRequest], members = MutList[MeshDraw, Static] }

    // ── 置いた物 1 つ ──

    pub def isSkinned(d: MeshDraw): Bool = Option.nonEmpty(d#pose)

    pub def hasUv(d: MeshDraw): Bool = Option.nonEmpty(Mesh3d.uvs(d#fields#mesh))

    /// 置いた物を描く材料にする（outside が真なら間引く）。姿勢の行は描く物が決まった後で割り当てる。ジョイントの数の食い違いは形ごとに 1 回だけ知らせる（Scene3d.Backend.skinningWarning）。
    pub def meshDrawOf(planner: Planner, outside: Scene3d.Instance3d -> Bool, placed: Scene3d.Instance3d): MeshDraw \ IO =
        let fields = Scene3d.instanceFieldsOf(placed);
        Scene3d.Backend.skinningWarning(placed) |> Option.forEach(message -> warnOnceIn(planner#skinWarnedRef, Mesh3d.contentHash(fields#mesh), message));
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
        let hasLightmap = Option.nonEmpty(Scene3d.Backend.lightmapOfFields(d#fields));
        let ssr = m#reflections == Scene3d.Reflections.ScreenSpace and Option.nonEmpty(m#metallicRoughnessShade);
        // WhyNot: ベイクした影の変種（+smask）を場面の全部の物に付けない — ベイクしていない物は 2 本目の uv を持たず、ベイクした絵ではなく影の地図で受ける。
        let drawVariant = if (variant#bakedShadows and not isSkinned(d) and Scene3d.Internal.Baked.isBakedFields(d#fields) and not hasLightmap) variant
                          else { bakedShadows = false | variant };
        { skinned = isSkinned(d), uv = uv, normalMap = Option.nonEmpty(m#normalMap) and uv, lightmap = hasLightmap,
          blend = m#blend, doubleSided = m#doubleSided, coverage = isCoverageCutout(coverage, m),
          metallicRoughness = Option.nonEmpty(m#metallicRoughnessShade), screenAoOnBlend = Render3d.ProgramKey.screenAoOnBlendOf(variant, m),
          materialOcclusion = Scene3d.Backend.hasMaterialOcclusion(m), wind = Scene3d.Internal.Wind.isOffset(m),
          normalLayers = Option.nonEmpty(m#normalFlows) and Option.nonEmpty(m#normalMap) and uv, opaqueCopy = force m#seesThrough or ssr, screenReflections = ssr, transmissionFresnel = m#transmissionFresnel and Option.nonEmpty(m#metallicRoughnessShade), clearcoat = Scene3d.Backend.hasClearcoat(m), bumpField = Option.nonEmpty(m#bumpField),
          vertexTint = Option.nonEmpty(Mesh3d.Internal.vertexTintsOf(d#fields#mesh)), variant = drawVariant }

    /// プログラムの版の欄を 1 つの数にした物（Render3d.ProgramKey.materialKey の版の部分と同じ欄）。
    // WhyNot: Render3d.Batch.kindBits を使わない — あちらは batch にしない版（lightmap・blend）を落とした batch の鍵で、材質の問い合わせは別のプログラムの版を分けなければいけない。
    def kindCodeOf(kind: ProgramKind): Int32 =
        let bit = (on, value) -> if (on) value else 0;
        bit(kind#skinned, 1) + bit(kind#uv, 2) + bit(kind#normalMap, 4) + bit(kind#lightmap, 8) + bit(kind#blend, 16) + bit(kind#doubleSided, 32)
            + bit(kind#coverage, 64) + bit(kind#metallicRoughness, 128) + bit(kind#screenAoOnBlend, 8192) + bit(kind#materialOcclusion, 16384) + bit(kind#wind, 32768) + bit(kind#normalLayers, 65536) + bit(kind#opaqueCopy, 131072) + bit(kind#screenReflections, 262144) + bit(kind#transmissionFresnel, 524288) + bit(kind#vertexTint, 1048576) + bit(kind#clearcoat, 4194304) + bit(kind#bumpField, 8388608) + Render3d.ProgramKey.kindCodeBitsOf(kind#variant)

    // ── 候補に分ける ──

    /// 1 回の prepare の控え。keys = batch の鍵 → 番号・textures = 材質の絵の名前の並び → 番号・requests = backend に聞く材質・
    /// requestIds = (プログラムの版, 材質の木の鍵) → requests の番号・members = batch の描く物。
    pub type alias Tables = {
        keys = Ref[Map[BatchKey, Int32], Static], textures = Ref[Map[List[String], Int32], Static], requests = MutList[MaterialRequest, Static],
        requestIds = Ref[Map[(Int32, Int64), Int32], Static], members = MutList[MeshDraw, Static]
    }

    pub def freshTables(): Tables \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { keys = Ref.fresh(Static, Map.empty()), textures = Ref.fresh(Static, Map.empty()), requests = MutList.empty(Static),
          requestIds = Ref.fresh(Static, Map.empty()), members = MutList.empty(Static) }
    }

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
    pub def groupScenesWith(planner: Planner, caps: PlanCaps, samples: Int32, cmds: List[(Scene3d.RenderCmd, List[Scene3d.Instance3d])]): Grouped \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let tables = freshTables();
        let scenes = cmds |> List.map(groupScene(planner, tables, caps, samples));
        scenes |> List.forEach(s -> noteSameShapeHint(planner, List.foldLeft((acc, g) -> Int32.max(acc, g#batch#count), 0, s#groups)));
        { scenes = scenes, requests = MutList.toArray(Static, tables#requests) |> Array.toVector, members = tables#members }
    }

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
    pub def startCarried(planner: Planner, coverage: Bool, scene: Scene3d.Scene3dCmd, items: List[Scene3d.Instance3d]): CarriedGrouping \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let tables = freshTables();
        let spec = passSpecOf(scene#output);
        let variant = Render3d.ProgramKey.passVariantOf(scene);
        let shadow = match spec {
            case ScenePassSpec.Color       => Some(placeWorkOf(grouping(planner, tables, _ -> false, _ -> false, false, variant, false), List.filter(castsShadow, items)))
            case ScenePassSpec.DepthOut(_) => None
        };
        { tables = tables, lit = placeWorkOf(grouping(planner, tables, _ -> false, materialWantedIn(spec), coverage, variant, Scene3d.Internal.ScreenInputs.reflectionsOff(scene)), items), shadow = shadow,
          litGroups = Ref.fresh(Static, None), shadowGroups = Ref.fresh(Static, None) }
    }

    /// c の物を count 個まで分け進める。全部を分け終えたら真。
    pub def stepCarried(c: CarriedGrouping, count: Int32): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Option.isEmpty(Ref.get(c#litGroups))) {
            if (placeSome(c#lit, count)) {
                Ref.put(Some(spansOfWork(c#lit)), c#litGroups);
                if (Option.isEmpty(c#shadow)) Ref.put(Some(Nil), c#shadowGroups) else ()
            } else ()
        } else c#shadow |> Option.forEach(w -> if (placeSome(w, count)) Ref.put(Some(spansOfWork(w) |> List.map(gr -> gr#batch)), c#shadowGroups) else ());
        Option.nonEmpty(Ref.get(c#shadowGroups))
    }

    def stepCarriedToEnd(c: CarriedGrouping): Unit \ IO =
        if (stepCarried(c, Int32.maxValue())) () else stepCarriedToEnd(c)

    /// 分け終えた c の答え（groupCarried と同じ形）。
    pub def carriedResultOf(c: CarriedGrouping): (List[Group], List[SpanBatch], Vector[MaterialRequest], MutList[MeshDraw, Static]) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        (Ref.get(c#litGroups) |> Option.getWithDefault(Nil), Ref.get(c#shadowGroups) |> Option.getWithDefault(Nil),
         MutList.toArray(Static, c#tables#requests) |> Array.toVector, c#tables#members)
    }

    def placeWorkOf(g: Grouping, items: List[Scene3d.Instance3d]): PlaceWork \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let n = List.length(items);
        let placed = Array.empty(Static, n);
        copyInstances(items, placed, 0);
        newWork(g, placed)
    }

    def newWork(g: Grouping, placed: Array[Scene3d.Instance3d, Static]): PlaceWork \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let n = Array.length(placed);
        { g = g, split = freshSplit(), placed = placed, draws = Array.empty(Static, n), placements = Array.empty(Static, n),
          levels = Array.repeat(Static, n, 0), subs = Array.repeat(Static, n, 0), next = Array#{0} @ Static }
    }

    // List.toArray の zipWithIndex は描画のたびに全インスタンス分のペアとリストを作る。
    def copyInstances(items: List[Scene3d.Instance3d], dst: Array[Scene3d.Instance3d, Static], i: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match items {
        case Nil => ()
        case item :: rest =>
            Array.put(item, i, dst);
            copyInstances(rest, dst, i + 1)
    }
    }

    /// w の物を count 個まで分け進める。全部を分け終えたら真。
    def placeSome(w: PlaceWork, count: Int32): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let i = Array.get(0, w#next);
        let n = Array.length(w#placed);
        let end = if (count >= n - i) n else i + count;
        placeFrom(w#g, w#split, w#placed, w#draws, w#placements, w#levels, w#subs, i, end);
        Array.put(end, 0, w#next);
        end >= n
    }

    def spansOfWork(w: PlaceWork): List[Group] \ IO = spansOf(w#g#planner, w#g#tables, w#split, w#draws, w#placements, w#levels, w#subs)

    /// pass spec の場面で材質のプログラムを組む材質か（組まない材質の物は頂点の色の道で形だけ描く）。
    // WhyNot: 奥行きの書き出しで cutout でも両面でも風でもない材質に材質のプログラムを組まない — 奥行きは形だけで決まり、色の計算は捨てられる
    //   （両面の物は材質の道でカリングを切る・風の物は材質の頂点シェーダーで揺らす。頂点の色の道へ回すと裏の面が捨てられ・揺れずに、CPU の奥行きと食い違う）。
    def materialWantedIn(spec: ScenePassSpec): Scene3d.MaterialFields -> Bool = match spec {
        case ScenePassSpec.Color       => _ -> true
        case ScenePassSpec.DepthOut(_) => isWantedInDepth
    }

    /// 奥行きの書き出し（Output.Depth）で材質のプログラムを組む材質か（cutout・両面・風。Render3d.ShaderLibrary.collectionKeysOf も同じ決め方）。
    pub def isWantedInDepth(m: Scene3d.MaterialFields): Bool = m#cutout or m#doubleSided or Scene3d.Internal.Wind.isOffset(m)

    /// 置いた物を候補に分ける（Preload の形。場面の矩形も影も持たない）。outside = 間引く物か・variant = 組むプログラムの変種。
    pub def groupInstances(planner: Planner, variant: ShaderVariant, outside: Scene3d.Instance3d -> Bool, wants: Scene3d.MaterialFields -> Bool, coverage: Bool,
                           instances: List[Scene3d.Instance3d]): (List[Group], Vector[MaterialRequest]) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let tables = freshTables();
        let groups = groupWith(grouping(planner, tables, outside, wants, coverage, variant, false), instances);
        (groups, MutList.toArray(Static, tables#requests) |> Array.toVector)
    }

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
        let outside = (i: Scene3d.Instance3d) -> Scene3d.isOutsideFrustum(frustum, i) or Scene3d.Backend.isDitheredOutFields(Scene3d.instanceFieldsOf(i));
        let fogFar = fogCullFarOf(scene);
        let outsideColor = match fogFar {
            case None     => outside
            case Some(ff) => (i: Scene3d.Instance3d) -> outside(i) or isBeyondFog(scene#camera#eye, ff, i)
        };
        let coverage = coverageOf(caps, samples, scene);
        let mainPass = passSpecOf(scene#output);
        let variant = Render3d.ProgramKey.passVariantOf(scene);
        let groups = match mainPass {
            case ScenePassSpec.Color =>
                let g = grouping(planner, tables, outsideColor, materialWantedIn(mainPass), coverage, variant, Scene3d.Internal.ScreenInputs.reflectionsOff(scene));
                if (List.isEmpty(drawn)) Nil else {
                    let b = frameBatches(g, drawn, false);
                    emitSpans(planner, tables, b#draws, b#placements, b#layout, None, None)
                }
            case ScenePassSpec.DepthOut(_) =>
                // WhyNot: 半透明の物を描かない — 奥行きを書くと、ピントの Pass がガラスの手前に合う。
                let solidInstances = List.filter(i -> not Scene3d.Backend.isBlendedFields(Scene3d.instanceFieldsOf(i)), drawn);
                groupWith(grouping(planner, tables, outside, materialWantedIn(mainPass), false, variant, false), solidInstances)
        };
        let multis = Render3d.MultiMeshPlan.groupedOf(planner, tables, materialWantedIn(mainPass), coverage, variant, Scene3d.Internal.ScreenInputs.reflectionsOff(scene), scene#multiMeshes);
        noteSsrUnits(planner, scene, drawn);
        Render3d.MultiMeshPlan.noteSpreadHint(planner, scene);
        { cmd = cmd, frustum = frustum, mainPass = mainPass, groups = groups, shadowPlans = shadowPlansOf(planner, tables, scene, drawn), multis = multis }

    /// instances を候補に分ける。候補の並びは、(形, batch の鍵) が初めて来た順・その中は材質の絵の名前の並びが初めて来た順（Render3d.Batch.groupInOrder と
    /// groupByTextures の並びと同じ）。batch の鍵が無い物は 1 体の候補。
    def groupWith(g: Grouping, instances: List[Scene3d.Instance3d]): List[Group] \ IO =
        if (List.isEmpty(instances)) Nil
        else {
            let w = placeWorkOf(g, instances);
            discard placeSome(w, Int32.maxValue());
            spansOfWork(w)
        }

    /// 静止した物は draw も借りる。位置や色だけが変わった物は batch 内の番号だけを借りる。
    /// 前のコマの Tables・問い合わせ番号・カメラは保持しない。
    type alias LayoutKey = { fields = WeakReference[Object], mesh = WeakReference[Object], material = WeakReference[Object] }
    type alias SavedLayout = { keys = Array[LayoutKey, Static], draws = Array[MeshDraw, Static], layout = SpanLayout, variant = Int32, coverage = Bool, reflectionsOff = Bool }
    type alias LayoutCache = { previous = Ref[Option[SavedLayout], Static], current = Ref[Option[SavedLayout], Static] }
    type alias FrameBatches = { draws = Array[MeshDraw, Static], placements = Array[Placement, Static], layout = SpanLayout }

    def freshLayoutCache(): LayoutCache \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { previous = Ref.fresh(Static, None), current = Ref.fresh(Static, None) }
    }

    def rotateLayout(cache: LayoutCache): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put(Ref.get(cache#current), cache#previous);
        Ref.put(None, cache#current)
    }

    /// 色と影専用。奥行き・先読みは材質を選ぶ条件が別なので groupWith を使う。
    def frameBatches(g: Grouping, items: List[Scene3d.Instance3d], shadow: Bool): FrameBatches \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let n = List.length(items);
        let cache = if (shadow) g#planner#shadowLayout else g#planner#colorLayout;
        let eligible = n >= 16 and n <= 16384 and g#planner#drawMode == DrawMode.Instanced;
        let variant = if (eligible) Render3d.ProgramKey.kindCodeBitsOf(g#variant) else 0;
        let reuse = match Ref.get(cache#previous) {
            case Some(old) if eligible and Array.length(old#draws) == n and old#variant == variant and old#coverage == g#coverage
                              and old#reflectionsOff == g#reflectionsOff =>
                let draws = Array.empty(Static, n);
                if (refreshFrom(g, old, items, draws, shadow, 0)) Some((old, draws)) else None
            case _ => None
        };
        let batches = match reuse {
            case Some((old, draws)) =>
                // 影の材質は空で、骨も無い。全 batch で同じ分け方を使える。
                let placements = if (shadow) Array.repeat(Static, n, plainPlacement(g, Array.get(0, old#draws))) else Array.empty(Static, n);
                if (not shadow) bindFrom(g, old#layout, draws, placements, 0, n) else ();
                { draws = draws, placements = placements, layout = old#layout }
            case None =>
                // WhyNot: キャッシュを使える時は先頭から 1 回しか読まないので、添字で引くための配列を作らない。
                let placed = Array.empty(Static, n);
                copyInstances(items, placed, 0);
                let w = newWork(g, placed);
                discard placeSome(w, Int32.maxValue());
                { draws = w#draws, placements = w#placements, layout = layoutOf(w#split, w#levels, w#subs) }
        };
        if (eligible and not Option.exists(s -> Array.length(s#draws) >= n, Ref.get(cache#current))) {
            match reuse {
                case Some((old, _)) => Ref.put(Some(old), cache#current)
                case None =>
                    if (Array.forAll(d -> isPlain(d#fields), batches#draws)) {
                        let keys = Array.map(Static, layoutKeyOf, batches#draws);
                        Ref.put(Some({ keys = keys, draws = batches#draws, layout = batches#layout, coverage = g#coverage,
                                       variant = variant, reflectionsOff = g#reflectionsOff }), cache#current)
                    } else ()
            }
        } else ();
        batches
    }

    def isPlain(f: Scene3d.InstanceFields): Bool = Option.isEmpty(f#pose) and Option.isEmpty(f#lightmap)

    // WhyNot: 参照の比較ごとに WeakReference を作らない。1 万体だと色と影で 1 コマ 5 万個になる。
    @DontInline
    def layoutKeyOf(d: MeshDraw): LayoutKey \ IO =
        let f = d#fields;
        { fields = new WeakReference(unchecked_cast(f as Object)), mesh = new WeakReference(unchecked_cast(f#mesh as Object)),
          material = new WeakReference(materialRefOf(f)) }

    def materialRefOf(f: Scene3d.InstanceFields): Object = match f#material {
        case None    => unchecked_cast(f#mesh as Object)
        case Some(m) => unchecked_cast(m as Object)
    }

    def refreshFrom(g: Grouping, old: SavedLayout, items: List[Scene3d.Instance3d], draws: Array[MeshDraw, Static],
                    shadow: Bool, i: Int32): Bool \ IO = match items {
        case Nil => true
        case item :: rest =>
            if (refreshOne(g, old, item, draws, shadow, i)) refreshFrom(g, old, rest, draws, shadow, i + 1)
            else false
    }

    // WhyNot: 影は isShadowCasting で選び直した後なので、材質が変わっただけなら分け直さない。
    @DontInline
    def refreshOne(g: Grouping, old: SavedLayout, item: Scene3d.Instance3d, draws: Array[MeshDraw, Static], shadow: Bool, i: Int32): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let key = Array.get(i, old#keys);
        let f = Scene3d.instanceFieldsOf(item);
        if (key#fields.refersTo(unchecked_cast(f as Object))) {
            let draw = Array.get(i, old#draws);
            Array.put(if (shadow) draw else drawWithCulled((g#outside)(item), draw), i, draws);
            true
        } else if (key#mesh.refersTo(unchecked_cast(f#mesh as Object)) and (shadow or key#material.refersTo(materialRefOf(f)))
                   and Option.isEmpty(f#pose) and Option.isEmpty(f#lightmap)) {
            Array.put({ fields = f, pose = None, poseRow = 0, culled = not shadow and (g#outside)(item) }, i, draws);
            true
        } else false
    }

    // WhyNot: 一致を確かめながら問い合わせない。途中で外れた時に、今回の表に余分な問い合わせが残る。
    def bindFrom(g: Grouping, layout: SpanLayout, draws: Array[MeshDraw, Static], placements: Array[Placement, Static], i: Int32, n: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (i >= n) ()
        else {
            if (Array.get(Array.get(i, layout#groupOf), layout#heads) == i) Array.put(placementOf(g, Array.get(i, draws)), i, placements) else ();
            bindFrom(g, layout, draws, placements, i + 1, n)
        }
    }

    def freshSplit(): Split \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { buckets = (new HashMap(): HashMap[String, Object]), firstTexture = MutList.empty(Static), subCount = MutList.empty(Static),
          extraSubs = Ref.fresh(Static, (Map.empty(): Map[(Int32, Int32), Int32])), plainSeen = new IdentityHashMap(), heads = MutList.empty(Static) }
    }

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
                 levels: Array[Int32, Static], subs: Array[Int32, Static], i: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let item = Array.get(i, placed);
        let fields = Scene3d.instanceFieldsOf(item);
        if (not isPlain(fields)) placeFresh(g, split, placed, draws, placements, levels, subs, i)
        else {
            let byMesh = seenByMeshOf(split#plainSeen, fields#material);
            let key = unchecked_cast(fields#mesh as Object);
            let seen = seenIndexOf(byMesh, key);
            // WhyNot: 鍵の無い物（半透明・DrawMode.OneByOne）は 1 体ずつ別の候補にする。
            if (seen >= 0 and Array.get(seen, placements)#key >= 0) {
                Array.put({ fields = fields, pose = None, poseRow = 0, culled = (g#outside)(item) }, i, draws);
                Array.put(Array.get(seen, placements), i, placements);
                Array.put(Array.get(seen, levels), i, levels);
                Array.put(Array.get(seen, subs), i, subs)
            } else {
                placeFresh(g, split, placed, draws, placements, levels, subs, i);
                discard byMesh.put(key, unchecked_cast(Integer.valueOf(i) as Object))
            }
        };
        ()
    }

    // 材質の値（参照・無ければ控えそのものを鍵にする）ごとの、形の値（参照）→ 初めて分けた物の番号の表。
    // WhyNot: ここで中身の同じ材質（internOf）でも引かない — 置いた物ごとに通る道で、参照で当たる時も分岐と引数が増え、ブラウザ版の 1 万個の箱で計画の時間に出た。
    //   中身の同じ材質を 1 体ずつ作るゲームは、ここで外れても cachedPlacement で中身の値で分け方を引き直す。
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
                   levels: Array[Int32, Static], subs: Array[Int32, Static], i: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let item = Array.get(i, placed);
        Scene3d.Backend.lightmapWarning(item) |> Option.forEach(line ->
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
    }

    def warnNoUv(planner: Planner, d: MeshDraw, p: Placement): Unit \ IO =
        p#surface |> Option.forEach(mk ->
            warnOnce(planner, "nouv:" + Mesh3d.contentHash(d#fields#mesh),
                "scene3d: uv の無い形に法線マップの材質 '${fst(mk)#spec#name}' が付いている — 法線マップを当てずに描く（Mesh3d.withUvs か withBoxUvs で uv を付ける）"))

    /// 頂点の形の番号（uv・骨・lightmap）。プログラムの版のうち置いた物で決まる欄。
    def shapeBitsOf(d: MeshDraw): Int32 =
        (if (hasUv(d)) 1 else 0) + (if (isSkinned(d)) 2 else 0) + (if (Option.nonEmpty(Scene3d.Backend.lightmapOfFields(d#fields))) 4 else 0)

    /// d の分け方。材質の値が同じ 1 つの値（か、internOf で同じ値になる中身）で頂点の形が同じなら、前に決めた物を使う。
    def placementOf(g: Grouping, d: MeshDraw): Placement \ IO =
        match d#fields#material {
            case None    => plainPlacement(g, d)
            case Some(m) => cachedPlacement(g, d, m)
        }

    /// 材質 m の値と d の頂点の形の分け方（控えに無ければ決めて控える）。
    def cachedPlacement(g: Grouping, d: MeshDraw, m: Scene3d.Material3d): Placement \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let bits = shapeBitsOf(d);
        let found = Render3d.ScenePlan.MaterialIntern.lookupShared(g#planner#interned, g#cache, m);
        let byShape: Ref[Map[Int32, Placement], Static] = if (not Objects.isNull(found)) unchecked_cast(found as Ref[Map[Int32, Placement], Static]) else {
            let made: Ref[Map[Int32, Placement], Static] = Ref.fresh(Static, Map.empty());
            Render3d.ScenePlan.MaterialIntern.keepShared(g#planner#interned, g#cache, m, unchecked_cast(made as Object));
            made
        };
        match Map.get(bits, Ref.get(byShape)) {
            case Some(p) => p
            case None    =>
                let made = materialPlacement(g, d, Scene3d.materialFieldsOf(m));
                Ref.put(Map.insert(bits, made, Ref.get(byShape)), byShape);
                made
        }
    }

    def plainPlacement(g: Grouping, d: MeshDraw): Placement \ IO =
        { surface = None, handle = -1, key = keySlotOf(g#tables, batchKeyOf(g#planner#drawMode, d, None)), texture = textureSlotOf(g#tables, Nil), needsUv = false }

    pub def materialPlacement(g: Grouping, d: MeshDraw, asked: Scene3d.MaterialFields): Placement \ IO =
        if (not (g#wants)(asked)) plainPlacement(g, d)
        else {
            let m = internOf(g#planner, asked);
            if (m#reflections == Scene3d.Reflections.ScreenSpace and Option.isEmpty(m#metallicRoughnessShade))
                warnOnce(g#planner, "@ssr-no-pbr:" + m#spec#name, "scene3d: 材質 '${m#spec#name}' の映り込みは ScreenSpace だが withMetallicRoughness が無い — 映り込みは出ない")
            else ();
            let kind = kindWith(g#reflectionsOff, g#coverage, g#variant, d, m);
            let names = Scene3d.Backend.materialTexReadsOf(m) |> List.map(fst);
            { surface = Some((m, kind)), handle = requestOf(g#tables, m, kind), key = keySlotOf(g#tables, batchKeyOf(g#planner#drawMode, d, Some((m, kind)))),
              texture = textureSlotOf(g#tables, names), needsUv = Option.nonEmpty(m#normalMap) }
        }

    /// asked を、前に見た同じ木の材質の木と Lazy を借りた値にする（Render3d.ScenePlan.MaterialIntern）。backend に聞く材質は、ここを通した値にする。
    pub def internOf(planner: Planner, asked: Scene3d.MaterialFields): Scene3d.MaterialFields \ IO =
        Render3d.ScenePlan.MaterialIntern.internOf(planner#interned, asked)

    /// 材質 m を版 kind で聞いた番号（版と木の鍵が同じ材質を前に聞いていれば、その番号。木の中身は比べない — 候補の頭で verifiedHandle が比べる）。
    pub def requestOf(tables: Tables, m: Scene3d.MaterialFields, kind: ProgramKind): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let id = (kindCodeOf(kind), force m#shaderHash);
        match Map.get(id, Ref.get(tables#requestIds)) {
            case Some(handle) => handle
            case None         =>
                let handle = pushRequest(tables, m, kind);
                Ref.put(Map.insert(id, handle, Ref.get(tables#requestIds)), tables#requestIds);
                handle
        }
    }

    /// handle 番の材質と m が同じ GLSL を生むならその番号・違えば（木の鍵の衝突）新しい番号で聞く。
    // WhyNot: 物ごとに比べない — 材質の値を毎コマ作り直すゲームでは参照で比べられず、物の数だけ木を辿る。候補の中の物は頭の材質で描くので、頭で 1 回比べれば足りる。
    // WhyNot: ぶつかった 2 つを同じ控えの中で両方保たない — backend の控えの鍵は木の鍵なので、ぶつかった 2 つは毎コマ組み直しになるが、64 ビットの衝突でだけ起き、絵は正しい。
    // WhyNot: 確かめた組の控えを 1 つのコマの中だけにしない — 材質の値を作り置くゲームでも、毎コマ候補の数だけ木を辿ることになる。
    pub def verifiedHandle(planner: Planner, tables: Tables, handle: Int32, m: Scene3d.MaterialFields, kind: ProgramKind): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let asked = fst(MutList.get(handle, tables#requests));
        let (askedObj, headObj) = (unchecked_cast(asked as Object), unchecked_cast(m as Object));
        if (wasVerified(planner#verified, headObj, askedObj)) handle
        else if (isSameProgram(asked, m)) { noteVerified(planner#verified, headObj, askedObj); handle }
        else pushRequest(tables, m, kind)
    }

    def pushRequest(tables: Tables, m: Scene3d.MaterialFields, kind: ProgramKind): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let handle = MutList.size(tables#requests);
        MutList.push((m, kind), tables#requests);
        handle
    }

    /// a と b が同じ GLSL を生むか（参照が同じ木なら木を辿らない・ShaderGen.eqMaterial）。
    def isSameProgram(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool =
        ShaderGen.eqMaterial(a#spec, a#emission, a#metallicRoughnessShade, b#spec, b#emission, b#metallicRoughnessShade)

    /// batch の鍵の番号（鍵が無ければ -1）。
    def keySlotOf(tables: Tables, key: Option[BatchKey]): Int32 \ IO =
        key |> Option.map(k -> slotIn(tables#keys, k)) |> Option.getWithDefault(-1)

    def textureSlotOf(tables: Tables, names: List[String]): Int32 \ IO = slotIn(tables#textures, names)

    /// 表 table の中の k の番号（無ければ次の番号を振る）。
    def slotIn(table: Ref[Map[k, Int32], Static], k: k): Int32 \ IO with Order[k] = unsafe { Read[Global], Write[Global] } as IO {
        match Map.get(k, Ref.get(table)) {
            case Some(slot) => slot
            case None       =>
                let slot = Map.size(Ref.get(table));
                Ref.put(Map.insert(k, slot, Ref.get(table)), table);
                slot
        }
    }

    /// d の (形, batch の鍵) の候補の番号（鍵が無ければ新しい番号）。形の鍵と batch の鍵が同じでも、頭の物と頂点か材質の木が違えば別の候補にする
    /// （候補の物は頭の物の形と材質のプログラムで描く。鍵は 64 bit のハッシュを含み、違う中身が同じ鍵になりうる）。
    def levelOf(planner: Planner, split: Split, d: MeshDraw, p: Placement): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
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
    }

    def newLevel(split: Split, d: MeshDraw, p: Placement): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let level = MutList.size(split#firstTexture);
        MutList.push(p#texture, split#firstTexture);
        MutList.push(1, split#subCount);
        MutList.push((d#fields#mesh, p#surface), split#heads);
        level
    }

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

    def bucketOf(buckets: HashMap[String, Object], name: String): Ref[Map[Int32, List[Int32]], Static] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let found = buckets.get(name);
        if (Objects.isNull(found)) {
            let made: Ref[Map[Int32, List[Int32]], Static] = Ref.fresh(Static, Map.empty());
            discard buckets.put(name, unchecked_cast(made as Object));
            made
        } else unchecked_cast(found as Ref[Map[Int32, List[Int32]], Static])
    }

    /// 候補 level の中の、材質の絵の並び texture の番号（初めて来た並びは次の番号）。
    def subOf(split: Split, level: Int32, texture: Int32): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (MutList.get(level, split#firstTexture) == texture) 0
        else match Map.get((level, texture), Ref.get(split#extraSubs)) {
            case Some(sub) => sub
            case None      =>
                let sub = MutList.get(level, split#subCount);
                MutList.put(sub + 1, level, split#subCount);
                Ref.put(Map.insert((level, texture), sub, Ref.get(split#extraSubs)), split#extraSubs);
                sub
        }
    }

    /// 物ごとの候補の番号から、候補ごとの頭の物と描く物の範囲を作る（描く物は members の後ろへ候補の順に足す・候補の中は来た順）。
    def spansOf(planner: Planner, tables: Tables, split: Split, draws: Array[MeshDraw, Static], placements: Array[Placement, Static],
                levels: Array[Int32, Static], subs: Array[Int32, Static]): List[Group] \ IO =
        emitSpans(planner, tables, draws, placements, layoutOf(split, levels, subs), None, None)

    /// 物ごとの候補の番号と候補ごとの頭の物（どちらも間引く物によらない）。groupOf = 物の候補の番号・heads = 候補の頭の物の番号（候補の中で一番前の物）。
    type alias SpanLayout = { groupOf = Array[Int32, Static], heads = Array[Int32, Static] }

    def layoutOf(split: Split, levels: Array[Int32, Static], subs: Array[Int32, Static]): SpanLayout \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let levelCount = MutList.size(split#subCount);
        let offsets = Array.repeat(Static, levelCount + 1, 0);
        prefixFrom(offsets, l -> unsafe { Read[Global], Write[Global] } as IO { MutList.get(l, split#subCount) }, 0, levelCount);
        let n = Array.length(levels);
        let layout = { groupOf = Array.repeat(Static, n, 0), heads = Array.repeat(Static, Array.get(levelCount, offsets), -1) };
        layoutFrom(layout, levels, subs, offsets, 0, n);
        layout
    }

    /// layout の候補を、candidates（番号の小さい順・None は全部の物）の中の間引かない物で範囲にする。
    /// 間引くかは culled（None は draws の culled）で決め、頭の物の culled もそれに合わせる。頭が candidates の外の時は、culled のその番号を真にして渡す
    /// （点光源の届く球の外の物が頭の候補は、頭の culled が真で数 0 の範囲になる）。
    def emitSpans(planner: Planner, tables: Tables, draws: Array[MeshDraw, Static], placements: Array[Placement, Static], layout: SpanLayout,
                  culled: Option[Array[Bool, Static]], candidates: Option[Array[Int32, Static]]): List[Group] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let groupCount = Array.length(layout#heads);
        let span = { draws = draws, culled = culled, groupOf = layout#groupOf, candidates = candidates, counts = Array.repeat(Static, groupCount, 0) };
        let n = candidateCountOf(candidates, Array.length(draws));
        countFrom(span, 0, n);
        let starts = Array.repeat(Static, groupCount + 1, 0);
        prefixFrom(starts, k -> unsafe { Read[Global], Write[Global] } as IO { Array.get(k, span#counts) }, 0, groupCount);
        let base = MutList.size(tables#members);
        let ordered: Array[MeshDraw, Static] = Array.empty(Static, Array.get(groupCount, starts));
        let filled = Array.repeat(Static, groupCount + 1, 0);
        Array.copyInto(srcPos = 0, dstPos = 0, len = groupCount + 1, src = starts, filled);
        orderFrom(span, ordered, filled, 0, n);
        pushFrom(ordered, tables#members, 0, Array.length(ordered));
        List.range(0, groupCount) |> List.map(k -> {
            let head = Array.get(k, layout#heads);
            let p = Array.get(head, placements);
            { batch = { head = drawWithCulled(isCulledAt(span, head), Array.get(head, draws)), start = base + Array.get(k, starts), count = Array.get(k, span#counts) }, surface = p#surface,
              handle = p#surface |> Option.map(mk -> verifiedHandle(planner, tables, p#handle, fst(mk), snd(mk))) |> Option.getWithDefault(-1) }
        })
    }

    /// emitSpans の物ごとの控え。culled = 間引く物（None は draws の culled）・groupOf = 物の候補の番号・candidates = 見る物の番号（None は全部）・counts = 候補の描く物の数。
    type alias SpanWork = { draws = Array[MeshDraw, Static], culled = Option[Array[Bool, Static]], groupOf = Array[Int32, Static], candidates = Option[Array[Int32, Static]], counts = Array[Int32, Static] }

    /// candidates の数（None は全部の物の数 n）。
    def candidateCountOf(candidates: Option[Array[Int32, Static]], n: Int32): Int32 = match candidates {
        case Some(c) => Array.length(c)
        case None    => n
    }

    /// candidates の j 番目の物の番号（None は j）。
    def candidateAt(candidates: Option[Array[Int32, Static]], j: Int32): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match candidates {
        case Some(c) => Array.get(j, c)
        case None    => j
    }
    }

    def isCulledAt(span: SpanWork, i: Int32): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match span#culled {
        case Some(c) => Array.get(i, c)
        case None    => Array.get(i, span#draws)#culled
    }
    }

    /// d の culled を c にした物（同じなら d のまま）。
    def drawWithCulled(c: Bool, d: MeshDraw): MeshDraw = if (d#culled == c) d else { culled = c | d }

    /// out[k + 1] = out[k] + sizeOf(k)（k = from..n − 1）。
    def prefixFrom(out: Array[Int32, Static], sizeOf: Int32 -> Int32 \ IO, k: Int32, n: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (k >= n) ()
        else {
            Array.put(Array.get(k, out) + sizeOf(k), k + 1, out);
            prefixFrom(out, sizeOf, k + 1, n)
        }
    }

    def pushFrom(xs: Array[MeshDraw, Static], out: MutList[MeshDraw, Static], i: Int32, n: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (i >= n) ()
        else {
            MutList.push(Array.get(i, xs), out);
            pushFrom(xs, out, i + 1, n)
        }
    }

    def layoutFrom(layout: SpanLayout, levels: Array[Int32, Static], subs: Array[Int32, Static], offsets: Array[Int32, Static], i: Int32, n: Int32): Unit \ IO =
        if (i >= n) ()
        else {
            layoutOne(layout, levels, subs, offsets, i);
            layoutFrom(layout, levels, subs, offsets, i + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る layoutFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def layoutOne(layout: SpanLayout, levels: Array[Int32, Static], subs: Array[Int32, Static], offsets: Array[Int32, Static], i: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let group = Array.get(Array.get(i, levels), offsets) + Array.get(i, subs);
        Array.put(group, i, layout#groupOf);
        if (Array.get(group, layout#heads) < 0) Array.put(i, group, layout#heads) else ();
        ()
    }

    def countFrom(span: SpanWork, j: Int32, n: Int32): Unit \ IO =
        if (j >= n) ()
        else {
            countOne(span, j);
            countFrom(span, j + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る countFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def countOne(span: SpanWork, j: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let i = candidateAt(span#candidates, j);
        if (isCulledAt(span, i)) ()
        else {
            let group = Array.get(i, span#groupOf);
            Array.put(Array.get(group, span#counts) + 1, group, span#counts)
        };
        ()
    }

    def orderFrom(span: SpanWork, ordered: Array[MeshDraw, Static], filled: Array[Int32, Static], j: Int32, n: Int32): Unit \ IO =
        if (j >= n) ()
        else {
            orderOne(span, ordered, filled, j);
            orderFrom(span, ordered, filled, j + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る orderFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def orderOne(span: SpanWork, ordered: Array[MeshDraw, Static], filled: Array[Int32, Static], j: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let i = candidateAt(span#candidates, j);
        if (isCulledAt(span, i)) ()
        else {
            let d = drawWithCulled(false, Array.get(i, span#draws));
            let group = Array.get(i, span#groupOf);
            Array.put(d, Array.get(group, filled), ordered);
            Array.put(Array.get(group, filled) + 1, group, filled)
        };
        ()
    }

    // ── 影 ──

    /// 影の地図に描く物か（半透明でなく、withInstanceCastShadows が偽でなく、奥の透ける読みの材質でない）。
    // WhyNot: 閉包を作らず名前の付いた関数のまま filter に渡す — 置いた物ごとに通る道で、毎コマ閉包を作らない。
    def isShadowCasting(i: Scene3d.Instance3d): Bool =
        let f = Scene3d.instanceFieldsOf(i);
        Scene3d.Internal.Instances.castsShadowFields(f) and not Scene3d.Backend.isBlendedFields(f)

    /// 影を落とす光（スポットと太陽）ごとに、影の地図を描く batch を分ける。スポットの次に太陽。無ければ空。
    /// 太陽を使えない理由（Scene3d.Backend.directionalLightWarning）は、影の有無に関わらずここで鍵ごとに初回 1 回だけ知らせる（場面ごとにここを通る）。
    // WhyNot: 半透明の物に影を落とさせない — 影の地図は 0 か 1 の奥行きで、薄い色ガラスが真っ黒な影を落とす。
    // WhyNot: 光ごとに groupWith で置いた物を分け直さない — 分け方（候補の番号・頭・鍵）は光で変わらず、変わるのは間引く物だけ。
    //   点光源 8 本 × 6 面で 1 コマに置いた物の数 × 48 回の分け直しと配列づくりになる。
    def shadowPlansOf(planner: Planner, tables: Tables, scene: Scene3d.Scene3dCmd, drawn: List[Scene3d.Instance3d]): List[ShadowPlan[SpanBatch]] \ IO =
        Scene3d.Backend.directionalLightWarning(scene) |> Option.forEach(line -> warnShadowOnce(planner, "@sun:direction", line));
        let casters = shadowCastersOf(planner, scene);
        let read = casters |> List.exists(found -> not Render3d.isUnreadFace(fst(found)));
        let shared = if (read) {
            let solid = if (List.forAll(isShadowCasting, drawn)) drawn else List.filter(isShadowCasting, drawn);
            Some(Render3d.ScenePlan.ShadowCasters.sharedOf(planner, tables, solid, casters))
        } else None;
        casters |> List.map(found -> {
            let (light, caster) = found;
            let groups = match shared {
                case Some(sc) if not Render3d.isUnreadFace(light) => Render3d.ScenePlan.ShadowCasters.groupsOf(planner, tables, sc, light, caster#frustum)
                case _                                            => Nil
            };
            let (skinned, plain) = List.partition(b -> isSkinned(b#head), groups);
            { caster = caster, light = light, plain = plain, skinned = skinned }
        })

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
        let sun = Scene3d.Backend.directionalShadowOf(scene) |> Option.map(sunCasterOf(planner, scene)) |> Option.toList;
        List.flatten(spot :: sun :: pointCastersOf(planner, scene) :: Nil)

    /// 点光源の影の面（影を落とす灯り × 面 6 つ・灯りは slot の順・面は 0〜5）。面ごとの視錐台で影を落とす物を間引く。
    /// atlas を maxShadowMapSize() に収めるため面の一辺を縮めた時は 1 回知らせる（縮めた値は Scene3d.PointShadows.atlasOf が決める）。
    def pointCastersOf(planner: Planner, scene: Scene3d.Scene3dCmd): List[(ShadowLight, ShadowCaster)] \ IO =
        Scene3d.PointShadows.atlasOf(Scene3d.Backend.pickLights(scene)) |> Option.toList |> List.flatMap(atlas -> {
            if (atlas#requestedSize > atlas#tileSize)
                warnShadowOnce(planner, "pointSize", "scene3d: 点光源の影の mapSize ${atlas#requestedSize} は atlas（上限 ${maxShadowMapSize()}）に収まらない"
                    + " — 面の一辺 ${atlas#tileSize} で描く（maxShadowedLights を減らすか mapSize を下げる）")
            else ();
            scene#pointShadows |> Option.forEach(m -> {
                let limit = Scene3d.shadowLimits()#pointLights;
                if (m#maxShadowedLights > limit)
                    warnShadowOnce(planner, "pointLights", "scene3d: 点光源の影の maxShadowedLights ${m#maxShadowedLights} は上限より多い — ${limit} 本で描く")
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

    /// 太陽の影の地図を描く光。設定が上限を超えて頭打ちになった時は 1 回知らせる（頭打ちの値は Scene3d.Backend.directionalShadowOf が決める）。
    def sunCasterOf(planner: Planner, scene: Scene3d.Scene3dCmd, setup: Scene3d.SunShadowSetup): (ShadowLight, ShadowCaster) \ IO =
        Scene3d.Backend.directionalLightOf(scene) |> Option.flatMap(l -> l#shadow) |> Option.forEach(s -> {
            if (s#mapSize > maxShadowMapSize())
                warnShadowOnce(planner, "sunSize", "scene3d: 太陽の影の mapSize ${s#mapSize} は大きすぎる — ${maxShadowMapSize()} で描く")
            else ();
            if (s#pcfRadius > maxShadowPcfRadius())
                warnShadowOnce(planner, "sunPcf", "scene3d: 太陽の影の pcfRadius ${s#pcfRadius} は大きすぎる — ${maxShadowPcfRadius()} で数える")
            else ()
        });
        let held = heldSunSetupOf(planner, scene, setup);
        (ShadowLight.Sun(held), { matrix = held#matrix, frustum = held#frustum,
                                  settings = { mapSize = held#mapSize, bias = held#depthBias, pcfRadius = held#pcfRadius, strength = held#strength } })

    /// 太陽の影の地図に使う向きを切り替える刻み（度）。陰影と動く物の影はこの刻みに関わらず毎コマ正確な向きのまま。
    // WhyNot: 向きを格子へ丸めない — 止まった太陽と 1 枚だけ描く場面が今と 1 画素も変わらないことを、最初に見た向きをそのまま使うことで守る。
    // WhyNot: 前の向き 1 つだけを持たない — 向きの違う場面を交互に描くと、場面ごとに前の向きを捨てて控えを描き直し続ける。
    def sunHoldDegrees(): Float64 = 0.25

    def sunHeldLimit(): Int32 = 4

    /// 今の向き d が、前に使った向きのどれかから sunHoldDegrees() 未満ならその向きを、そうでなければ d を新しい使った向きにして返す（先頭が最後に使った向き）。
    pub def heldSunDirection(held: List[Vec3.Vec3], d: Vec3.Vec3): (Vec3.Vec3, List[Vec3.Vec3]) =
        let cosLimit = Num.cos(sunHoldDegrees() * Num.pi() / 180.0);
        List.find(h -> Vec3.dot(h, d) > cosLimit, held)
            |> Option.map(h -> (h, h :: List.filter(x -> not isSameDirection(x, h), held)))
            |> Option.getWithDefault((d, List.take(sunHeldLimit(), d :: held)))

    /// 使った向きを全部忘れる（窓なしの描き出しが、場面の区切りごとに呼ぶ）。
    // WhyNot: 描き出しの場面で向きを持ち越さない — 場面を続けて描くと 2 枚目以降が前の場面の向きで描かれ、1 枚ずつ描いた時と画が割れる。
    pub def forgetSunDirections(planner: Planner): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put(Nil, planner#sunHeldRef)
    }

    def isSameDirection(a: Vec3.Vec3, b: Vec3.Vec3): Bool = a#x == b#x and a#y == b#y and a#z == b#z

    /// 影の地図に使う太陽の向きを heldSunDirection で決め、今の向きと違う時だけ setup をその向きで組み直す。
    def heldSunSetupOf(planner: Planner, scene: Scene3d.Scene3dCmd, setup: Scene3d.SunShadowSetup): Scene3d.SunShadowSetup \ IO =
        Scene3d.Backend.directionalLightOf(scene) |> Option.flatMap(l -> l#shadow |> Option.map(s -> (l#direction, s)))
            |> Option.map(found -> heldSunSetupWith(planner, scene, setup, fst(found), snd(found)))
            |> Option.getWithDefault(setup)

    def heldSunSetupWith(planner: Planner, scene: Scene3d.Scene3dCmd, setup: Scene3d.SunShadowSetup, d: Vec3.Vec3, s: Scene3d.DirectionalShadow): Scene3d.SunShadowSetup \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (dir, next) = heldSunDirection(Ref.get(planner#sunHeldRef), d);
        Ref.put(next, planner#sunHeldRef);
        if (isSameDirection(dir, d)) setup
        else Scene3d.Internal.SunShadow.setupOf(scene, dir, s) |> Option.getWithDefault(setup)
    }

    /// 影を落とすスポット。Output.Depth の場面と、置いた物の無い場面は None。
    /// mapSize が 0 以下の shadow は無い物として扱う。2 本目以降の shadow は使わない（1 回知らせる）。
    /// 返すのは (pickLights の後の並びの番号, 光)。
    def spotCasterOf(planner: Planner, scene: Scene3d.Scene3dCmd): Option[(Int32, ShadowCaster)] \ IO =
        match scene#output {
            case Scene3d.Output.Depth(_) => None
            case Scene3d.Output.Color if not Scene3d.Backend.hasDrawnInstance(scene) => None
            case Scene3d.Output.Color =>
                let casters = Scene3d.Backend.pickLights(scene)#spotLights
                    |> List.mapWithIndex((i, spot) -> spot#shadow |> Option.filter(m -> m#mapSize > 0)
                        |> Option.map(m -> (i, { matrix = Scene3d.Backend.shadowMatrix(spot), frustum = Scene3d.Backend.shadowFrustumOf(spot),
                                                 settings = { bias = Scene3d.Backend.spotShadowDepthBiasOf(spot, m#bias) | m } })))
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
    pub def planScenes(planner: Planner, caps: PlanCaps, orders: Vector[Int32], grouped: Grouped): (List[ScenePlan[SpanBatch]], PoseRows) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let rows = Ref.fresh(Static, noRows(caps#poseRowLimit));
        let plans = grouped#scenes |> List.map(s -> {
            let draws = sceneDrawsOf(planner, orders, s);
            withPoseRows(rows, grouped#members, draws);
            s#shadowPlans |> List.forEach(sp -> sp#skinned |> List.forEach(spanPoseRows(rows, grouped#members)));
            { cmd = s#cmd, frustum = s#frustum, mainPass = s#mainPass, draws = draws, shadowPlans = s#shadowPlans, multis = List.map(Render3d.MultiMeshPlan.plannedOf(orders), s#multis) }
        });
        (plans, Ref.get(rows))
    }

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

    def poseRowsFrom(rows: Ref[PoseRows, Static], members: MutList[MeshDraw, Static], i: Int32, end: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (i >= end) ()
        else {
            MutList.put(withPoseRow(rows, MutList.get(i, members)), i, members);
            poseRowsFrom(rows, members, i + 1, end)
        }
    }

    /// 候補を batch に分けて描く順に並べる。
    // WhyNot: 不透明の物を来た順のまま描かない — 深度で前後が決まるので順は同じ深さの面の勝ち方しか変えず、batch にするとプログラムの切り替えも draw も減る。
    def sceneDrawsOf(planner: Planner, orders: Vector[Int32], s: GroupedScene): SceneDraws[SpanBatch] =
        let (vertexColored, materials) = splitGroups(s#groups, orders);
        let (skinned, plain) = List.partition(b -> isSkinned(b#head), vertexColored);
        let billboards = billboardDrawsOf(s);
        match s#mainPass {
            case ScenePassSpec.Color =>
                let (blended, solid) = List.partition(d -> d#material#blend, materials);
                { plain = plain, skinned = skinned, opaque = materialsInOrder(planner, solid),
                  blended = Scene3d.Backend.blendOrderOf(s#cmd#scene#camera#eye, d -> d#batch#head#fields, blended), billboards = billboards }
            case ScenePassSpec.DepthOut(_) =>
                { plain = plain, skinned = skinned, opaque = materialsInOrder(planner, materials), blended = Nil, billboards = billboards }
        }

    /// 場面のビルボード（来た順）。視錐台は置いた物の間引きと同じ Scene3d.frustumOf。
    // WhyNot: 視錐台の外のビルボードを列から外さない — GL は絵が見つからない知らせを間引く前に出すので、外した物の知らせが消える。
    def billboardDrawsOf(grouped: GroupedScene): List[BillboardDraw] =
        let frustum = grouped#frustum;
        grouped#cmd#scene#billboards |> List.map(b -> { fields = Scene3d.billboardFieldsOf(b), culled = Scene3d.isBillboardOutsideFrustum(frustum, b) })

    /// 材質の batch の描く順。backend の順の番号で並べる。DrawMode.OneByOne は来た順のまま（並べ替えの影響も on と off の差に出す）。
    pub def materialsInOrder(planner: Planner, batches: List[MaterialBatch[SpanBatch]]): List[MaterialBatch[SpanBatch]] =
        match planner#drawMode {
            case DrawMode.Instanced => inDrawOrder(d -> d#order, batches)
            case DrawMode.OneByOne  => batches
        }

    /// メイン Pass（Color）で霧の奥の不透明物を間引いてよいか（空なし・霧色 == 背景色・fog.far > 0 の時のみ Some(far)）。
    def fogCullFarOf(scene: Scene3d.Scene3dCmd): Option[Float64] =
        if (Option.nonEmpty(scene#sky)) None
        else match (scene#environment#fog, scene#environment#background) {
            case (Some(f), Some(bg)) if f#far > 0.0 and sameColor(f#color, bg) => Some(f#far)
            case _ => None
        }

    def sameColor(a: Color, b: Color): Bool =
        Float64.abs(a#r - b#r) < 1.0e-5 and Float64.abs(a#g - b#g) < 1.0e-5 and Float64.abs(a#b - b#b) < 1.0e-5

    /// 不透明かつ頂点変位・発光を持たない物の AABB 最近接点が eye から fogFar より遠いか（Scene3d.Backend.isBeyondFog へ委譲）。
    pub def isBeyondFog(eye: Vec3.Vec3, fogFar: Float64, i: Scene3d.Instance3d): Bool = Scene3d.Backend.isBeyondFog(eye, fogFar, i)
}
