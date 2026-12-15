// Render3d.WebGpuRenderer.Internal.SceneGroup — 場面の group 0（値の buffer・影の地図・環境マップ・絵）の bind group を作る所と、場面の消し色・影の標本の符号。

pub mod Render3d.WebGpuRenderer.Internal.SceneGroup {

    use Render3d.ProgramKey.{Group0Binding, ShaderVariant}
    use Render3d.ScenePlan.{ScenePassSpec}
    use Render3d.ShadowMaps.{ShadowPass, ShadowSampling}
    use Render3d.{WebGpuSceneValues, WebGpuShadows}
    use Render3d.WebGpuRenderer.{Renderer, RendererData, SceneTarget}
    use Render3d.WebGpuRenderer.Internal.State.{bindingsOf, frameStateOf, storesOf}
    use Render3d.WebGpuRenderer.Group0.{layoutCodeOf, sceneLayoutOf}
    import fge.webgpu.BindGroup
    import fge.webgpu.BindGroupDesc
    import fge.webgpu.Texture
    import fge.webgpu.TextureView
    import java.lang.Object
    import java.util.Objects

    /// 場面の group 0: 影の地図も環境マップも無い既定の変種の場面なら target の物。ほかは、スポットと太陽の影の地図（無い方は代わりの絵）を binding 1・2 に、
    /// 環境マップの絵 environment（無ければ代わりの絵）を binding 3 に、変種 variant の場面は R3dLight（target#lightValues）を 6 に・+ps なら点光源の影の atlas
    /// （無ければ代わりの絵）を 7 に付けた物を作る（submit の後に手放す）。影の地図の pass を積んだ後に呼ぶ（その間の submit で手放さない）。
    /// 描き先と読む絵が同じ group は前のコマの物を使う（持ち越した集まりの bundle が group 0 を参照で比べて使い続ける）。
    /// aoView = +ao の場面の SSAO の mask の view（binding 8・R3dAo は 9）・baked = +smask の場面のベイクした影の絵 2 枚（binding 10・11）。
    pub def sceneGroupOf(r: Renderer, target: SceneTarget, shadows: List[ShadowPass], environment: Option[(Texture, Int32)], variant: ShaderVariant,
                     aoView: Option[TextureView], baked: Option[(Texture, Texture)]): BindGroup \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({gen = genHolder, gpu = gpu | _}) = r;
        let {blankDepth = blankDepth, blankDepthArray = blankDepthArray, blankImage = blankImage, environmentSampler = environmentSampler | _} = bindingsOf(r);
        let {sceneGroups = sceneGroups | _} = frameStateOf(r);
        let {shadows = shadowTable | _} = storesOf(r);
        let code = layoutCodeOf(variant);
        let bindings = Render3d.ProgramKey.group0Of(variant);
        let has = (b: Group0Binding) -> Set.memberOf(b, bindings);
        let {aoValues = aoValues, camera = camera, lightValues = lightValues, sceneGroup = targetGroup, sceneValues = sceneValues | _} = target;
        if (code == 0 and List.isEmpty(shadows) and Option.isEmpty(environment)) targetGroup
        else {
            let viewFor = (kind: Int32) -> shadows |> List.find(p -> samplingCodeOf(p#map#sampling) == kind) |> Option.flatMap(p -> WebGpuShadows.viewOf(shadowTable, p#map#key))
                                                  |> Option.getWithDefault(if (kind == 2) blankDepthArray.defaultView() else blankDepth.defaultView());
            let envImage = environment |> Option.map(fst) |> Option.getWithDefault(blankImage);
            let base: Vector[Object] = Vector#{checked_cast(sceneValues), checked_cast(camera), checked_cast(viewFor(0)), checked_cast(viewFor(1)),
                                               checked_cast(envImage.defaultView())};
            let aoMask = aoView |> Option.getWithDefault(blankImage.defaultView());
            let bakedViews = baked |> Option.map(ab -> (fst(ab).defaultView(), snd(ab).defaultView())) |> Option.getWithDefault((blankImage.defaultView(), blankImage.defaultView()));
            let extra: Vector[Object] = Vector.append(Vector.append(Vector.append(
                if (has(Group0Binding.LightBuffer)) Vector#{checked_cast(lightValues)} else Vector.empty(),
                if (has(Group0Binding.PointShadowAtlas)) Vector#{checked_cast(viewFor(2))} else Vector.empty()),
                if (has(Group0Binding.AoMask)) Vector#{checked_cast(aoMask), checked_cast(aoValues)} else Vector.empty()),
                if (has(Group0Binding.BakedAtlas)) Vector#{checked_cast(fst(bakedViews)), checked_cast(snd(bakedViews))} else Vector.empty());
            let parts = Vector.append(base, extra);
            let gen = Array.get(0, genHolder);
            match Ref.get(sceneGroups) |> List.find(e -> isSameParts(e#parts, parts)) {
                case Some(e) =>
                    Array.put(gen, 0, e#lastUsed);
                    e#group
                case None =>
                    let desc = new BindGroupDesc("fge scene3d shadowed or environment", sceneLayoutOf(r, code));
                    discard desc.buffer(0, sceneValues, 0i64, Int32.toInt64(WebGpuSceneValues.sceneValueBytes()));
                    discard desc.textureView(1, viewFor(0)).textureView(2, viewFor(1));
                    discard desc.textureView(3, envImage.defaultView()).sampler(4, environmentSampler).buffer(5, camera, 0i64, Int32.toInt64(Render3dWgsl.cameraBytes()));
                    if (has(Group0Binding.LightBuffer)) discard desc.buffer(Render3dWgsl.lightBinding(), lightValues, 0i64, Int32.toInt64(Render3dWgsl.lightValueBytes())) else ();
                    if (has(Group0Binding.PointShadowAtlas)) discard desc.textureView(Render3dWgsl.pointShadowMapBinding(), viewFor(2)) else ();
                    if (has(Group0Binding.AoMask))
                        discard desc.textureView(Render3dWgsl.aoMaskBinding(), aoMask).buffer(Render3dWgsl.aoMaskBinding() + 1, aoValues, 0i64, Int32.toInt64(Render3dWgsl.aoValueBytes()))
                    else ();
                    if (has(Group0Binding.BakedAtlas)) discard desc.textureView(Render3dWgsl.bakedAtlasBinding(), fst(bakedViews)).textureView(Render3dWgsl.bakedAtlasBinding() + 1, snd(bakedViews)) else ();
                    let group = gpu.createBindGroup(desc);
                    Ref.put({ parts = parts, group = group, lastUsed = Array#{gen} @ Static } :: Ref.get(sceneGroups), sceneGroups);
                    group
            }
        }
    }

    pub def isSameParts(a: Vector[Object], b: Vector[Object]): Bool \ IO =
        Vector.length(a) == Vector.length(b) and Vector.forAll(i -> Objects.equals(Vector.get(i, a), Vector.get(i, b)), Vector.range(0, Vector.length(a)))

    /// 影の地図の種類の番号（0 = スポット・1 = 太陽・2 = 点光源の atlas）。
    pub def samplingCodeOf(s: ShadowSampling): Int32 = match s {
        case ShadowSampling.Spot(_)  => 0
        case ShadowSampling.Sun(_)   => 1
        case ShadowSampling.Point(_, _) => 2
    }

    /// pass spec の地の色（GL の Render3d.GlRenderer.drawScene の beginScene と drawSky と同じ）: 空の無い場面は background（無ければ透明）。
    /// 奥行きの書き出しは空の有無に関わらず一番奥の白（透明な黒で消すと、置き換えで貼る ps_depth_far の空が距離 0 になり高さの霧が積もらない）。
    pub def clearOf(spec: ScenePassSpec, scene: Scene3d.Scene3dCmd): (Float64, Float64, Float64, Float64) =
        let background = if (Option.isEmpty(scene#sky)) scene#environment#background else None;
        let ground = background |> Option.map(c -> (c#r, c#g, c#b, 1.0)) |> Option.getWithDefault((0.0, 0.0, 0.0, 0.0));
        match spec {
            case ScenePassSpec.DepthOut(_) => (1.0, 1.0, 1.0, 1.0)
            case ScenePassSpec.Color       => ground
        }
}
