// Render.Internal.PassPlanning — Pass の計画（Render.PassPlan）を、レンダーターゲットへ貼る Item・描き出し側の宣言・読みの解決へ変える def。
// 型（Pass・PassPlan・PassSpecRec・PassPlanIssue）は Render に置き、ゲームからは Render の pub 越しに呼ぶ（Render の中身）。
pub mod Render.Internal.PassPlanning {

    pub def blit(name: String, design: Vec2.Vec2, z: Int32): Render.PlacedItem =
        { at = { x = design#x / 2.0, y = design#y / 2.0 }, item = Render.sprite(name, z) }

    pub def blitRegion(spec: { name = String, src = Rect2.Rect2,
                               at = Vec2.Vec2, size = Vec2.Vec2, z = Int32 }): Render.PlacedItem =
        { at = spec#at,
          item = Render.Item.Sprite({ texture = spec#name, tint = Render.white(), alpha = 1.0,
              scale = { x = spec#size#x / spec#src#size#x, y = spec#size#y / spec#src#size#y },
              rotation = 0.0, centered = true, flipH = false, flipV = false,
              sourceRect = Some(spec#src), zIndex = spec#z,
              blend = DrawCmd.BlendMode.Normal, maskPolys = Nil, squashY = 1.0, fit = None }) }

    pub def passSpecOf(textureInfoOf: String -> Option[GameEngine.TextureInfo] \ ef, p: Render.Pass): Render.PassSpecRec \ ef =
        passSpecScaled(textureInfoOf, RenderTarget.defaultDescriptor(), p)

    /// target の scale は RenderTarget.scaleOf で範囲に収めて入れる（描き出し側は読むだけ）。
    def passSpecScaled(textureInfoOf: String -> Option[GameEngine.TextureInfo] \ ef, target: RenderTarget.Descriptor, p: Render.Pass): Render.PassSpecRec \ ef =
        let (ds, ps) = Render.drawWith(textureInfoOf, Render.withoutScenes3d(Render.withoutShaders(p#items)));
        { name = p#name, clear = p#clear, drawables = ds, polygons = ps,
          surfaces = Render.shaderSurfaces(p#items), scenes = Render.drawScenes3d(p#items),
          target = { scale = RenderTarget.scaleOf(target) | target } }

    pub def passSpecsOf(textureInfoOf: String -> Option[GameEngine.TextureInfo] \ ef, plan: Render.PassPlan):
            { specs = List[Render.PassSpecRec], issues = List[Render.PassPlanIssue] } \ ef =
        let resolved = Render.resolvePassReads(Set.empty(), plan);
        let specs = resolved#plan#passes |> List.map(p ->
            passSpecScaled(textureInfoOf, targetDescriptorOf(resolved#plan, p#name), p));
        { specs = specs, issues = resolved#issues }

    pub def passPlan(passes: List[Render.Pass]): Render.PassPlan = { passes = passes, targets = Map.empty() }

    pub def mergePassPlans(a: Render.PassPlan, b: Render.PassPlan): Result[List[Render.PassPlanIssue], Render.PassPlan] =
        let names = a#passes |> List.map(p -> p#name) |> List.toSet;
        let clashes = b#passes |> List.filter(p -> Set.memberOf(p#name, names)) |> List.map(p -> Render.PassPlanIssue.DuplicatePass(p#name));
        if (not List.isEmpty(clashes)) Err(clashes)
        else Ok({ passes = List.append(a#passes, b#passes), targets = Map.union(a#targets, b#targets) })

    pub def targetScaleOf(plan: Render.PassPlan, name: String): Float64 =
        RenderTarget.scaleOf(targetDescriptorOf(plan, name))

    pub def targetDescriptorOf(plan: Render.PassPlan, name: String): RenderTarget.Descriptor =
        Map.getWithDefault(name, RenderTarget.defaultDescriptor(), plan#targets)

    pub def resolvePassReads(knownTargets: Set[String], plan: Render.PassPlan): { plan = Render.PassPlan, issues = List[Render.PassPlanIssue] } =
        Render.Internal.PassReads.resolve(knownTargets, plan)
}
