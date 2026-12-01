// 置いた物ごとに影を落とさない（Scene3d.withInstanceCastShadows）が、影の地図の draw と持ち越す集まりの影の束に効くこと。GL を呼ばない。
mod Render3d.TestInstanceCastShadows {
    use Render3d.FakeGl.{cmdOf, plainTriangle, sceneOf, shadowSpot}
    use Render3d.ScenePlan.{freshPlanner, groupCarried, groupScenes, planScenes}

    def caps(): Render3d.ScenePlan.PlanCaps = { alphaToOne = false, poseRowLimit = 4096 }

    def at(x: Float64): Scene3d.Instance3d =
        Scene3d.meshInstance(plainTriangle(), Mat4.translate(Vec3.v3(x, 0.0, 0.0)))

    def quiet(i: Scene3d.Instance3d): Scene3d.Instance3d = Scene3d.withInstanceCastShadows(false, i)

    /// scene を計画した、スポットの影の地図に描く体の数と、場面の pass に描く体の数。
    @DontInline
    def shadowAndLit(instances: List[Scene3d.Instance3d]): (Int32, Int32) \ IO =
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let grouped = groupScenes(planner, caps(), 1, cmdOf({ spotLights = shadowSpot() :: Nil | sceneOf(instances) }) :: Nil);
        let answer = Vector.range(0, Vector.length(grouped#requests)) |> Vector.map(k -> k + 1);
        let (plans, _) = planScenes(planner, caps(), answer, grouped);
        match List.head(plans) {
            case Some(pl) => (List.sumWith(s -> List.sumWith(b -> b#count, s#plain), pl#shadowPlans), List.sumWith(b -> b#count, pl#draws#plain))
            case None     => bug!("plan")
        }

    /// 既定（withInstanceCastShadows を呼ばない・真を渡す）は、影の地図にも場面の pass にも全部の体を描く（今と同じ）。
    @Test
    def testDefaultCastsEveryInstance(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = ((3, 3), (3, 3)),
                        (shadowAndLit(at(0.0) :: at(1.0) :: at(2.0) :: Nil),
                         shadowAndLit(at(0.0) :: Scene3d.withInstanceCastShadows(true, at(1.0)) :: at(2.0) :: Nil)))

    /// 偽の物は影の地図の draw から 1 つ減り、場面の pass には今どおり描く。
    @Test
    def testFalseDropsOneFromShadowMapOnly(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = (2, 3), shadowAndLit(at(0.0) :: quiet(at(1.0)) :: at(2.0) :: Nil))

    /// 持ち越す集まりの影の束は、偽の物を外す（場面の pass の行は全部）。
    @Test
    def testCarriedShadowBundleDropsQuietItems(): Unit \ {Assert, IO} =
        let planner = freshPlanner(Render3d.DrawMode.Instanced);
        let scene = sceneOf(Nil);
        let (_, all, _, _) = groupCarried(planner, false, scene, at(0.0) :: at(1.0) :: at(2.0) :: Nil);
        let (lit, some, _, _) = groupCarried(planner, false, scene, at(0.0) :: quiet(at(1.0)) :: at(2.0) :: Nil);
        Assert.assertEq(expected = (3, 2, 3), (List.sumWith(b -> b#count, all), List.sumWith(b -> b#count, some), List.sumWith(g -> g#batch#count, lit)))
}
