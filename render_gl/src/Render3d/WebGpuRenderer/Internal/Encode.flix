// Render3d.WebGpuRenderer.Internal.Encode — 場面の pass 1 つを command へ積む所（pass の開き・持ち越した行・材質の行・ビルボードの行）。

pub mod Render3d.WebGpuRenderer.Internal.Encode {

    use Render3d.ProgramKey.{ShaderVariant, variantKeyOf}
    use Render3d.ScenePlan.{ScenePassSpec}
    use Render3d.SceneList.{SceneList, countAt, textureIdAt, valuesAt}
    use Render3d.{WebGpuBillboards, WebGpuMaterials, WebGpuShadows, WebGpuSky, WebGpuStatic}
    use Render3d.WebGpuMaterials.{BoundPipeline}
    use Render3d.WebGpuRows.{MeshBuffers, RowDrawer, drawRows}
    use RenderPaint.Internal.{WebGpuPipelines}
    use Render3d.WebGpuRenderer.{Host, PassTarget, Renderer, RendererData, SceneTarget, StagedPass, bindingsOf, frameStateOf, layoutCodeOf, sceneDepthFormat, sceneLayoutOf, storesOf}
    import fge.webgpu.BindGroup
    import fge.webgpu.Buffer
    import fge.webgpu.RenderCommands
    import fge.webgpu.RenderPass
    import fge.webgpu.RenderPassDesc

    /// 場面の pass 1 つの行を onto へ描く pass を積む（pipeline は行ごとに RowDrawer が付ける・場面の値は staged の group 0）。
    pub def encodeScene(r: Renderer, host: Host, target: SceneTarget, staged: StagedPass, onto: PassTarget): Unit \ IO =
        let RendererData.RendererData({counts = counts, materials = materials | _}) = r;
        let {instances = instancesHolder | _} = frameStateOf(r);
        let {meshStore = meshStore, sky = sky | _} = storesOf(r);
        let {carried = carried, instanceBase = instanceBase, list = list, poseGroup = poseGroup, sceneGroup = sceneGroup, sky = drawsSky, spec = spec,
             valuesBase = valuesBase, variant = variant | _} = staged;
        let pass = beginScenePass(host, spec, onto);
        pass.setBindGroup(0, sceneGroup);
        let code = layoutCodeOf(variant);
        if (drawsSky and Render3d.WebGpuRenderer.LitPipelines.isColorPass(spec)) {
            WebGpuSky.draw(sky, pass, target#format, target#samples, (code, sceneLayoutOf(r, code)));
            Render3d.Counts.countDrawCall(counts, Render3d.Counts.BatchBreak.Sky)
        } else ();
        runCarried(r, host, target, staged, pass);
        // WhyNot: bundle を流した後に group 0 を付け直さずに描かない — bundle を流すと pass の bind group と頂点の buffer は付いていない形に戻る。
        if (List.isEmpty(carried)) () else pass.setBindGroup(0, sceneGroup);
        Option.forEach(g -> pass.setBindGroup(2, g), poseGroup);
        let instances = Array.get(0, instancesHolder);
        pass.setVertexBuffer(1, instances, 0i64, instances.size());
        let mp = materialPassOf(r, target, staged, { base = valuesBase, values = WebGpuMaterials.valuesBufferOf(materials), programs = WebGpuMaterials.currentPrograms(materials),
                                                      groups = WebGpuMaterials.frameGroupsOf(materials), cacheable = true });
        let drawer = rowDrawerOf(r, host, target, staged, mp);
        // WhyNot: 不透明の行・ビルボードの行・半透明の行を GL の drawPass のように 3 回に分けて流さない — 行の順（SceneList の頭）がその 3 つの順で、
        //   GL が分ける理由の深度の書き込みと blend は WebGPU では pipeline ごとに決まっている。
        if (Render3d.GpuSpans.skipsColorDraws()) () else drawRows(checked_cast(pass), meshStore, drawer, list, instanceBase);
        pass.end()

    /// spec の pass を onto へ開く（地の色か前の中身・深度は 1 で消す・viewport と scissor を付ける）。
    pub def beginScenePass(host: Host, spec: ScenePassSpec, onto: PassTarget): RenderPass \ IO =
        let desc = new RenderPassDesc("fge scene3d"); host#stamp(desc, Render3d.GpuSpans.passSpanOf(spec));
        let {clear = clear, color = color, depth = depth, resolve = resolve, scissor = scissor, viewport = viewport} = onto;
        match clear {
            case Some((cr, cg, cb, ca)) => discard desc.clearColor(color, cr, cg, cb, ca)
            case None                   => discard desc.loadColor(color)
        };
        Option.forEach(v -> discard desc.resolveTo(v), resolve);
        discard desc.clearDepth(depth, 1.0);
        let pass = host#encoder().beginRenderPass(desc);
        host#notePass();
        let (vx, vy, vw, vh) = viewport;
        pass.setViewport(Int32.toFloat64(vx), Int32.toFloat64(vy), Int32.toFloat64(vw), Int32.toFloat64(vh), 0.0, 1.0);
        let (sx, sy, sw, sh) = scissor;
        pass.setScissorRect(sx, sy, sw, sh);
        pass

    /// 場面の持ち越した集まりを、描き先と pass の形ごとの bundle で pass へ流す（場面の行の前）。
    // WhyNot: 持ち越した物を場面の行の後に描かない — 半透明の行は場面の行の末尾にあり、持ち越した不透明の物より後に重ねる。同じ深さで重なる面の勝ち方は GL（集まりを instances の後ろに並べる）と逆になりうる。
    pub def runCarried(r: Renderer, host: Host, target: SceneTarget, staged: StagedPass, pass: RenderPass): Unit \ IO =
        let RendererData.RendererData({gen = gen, gpu = gpu, materials = materials | _}) = r;
        let {meshStore = meshStore, statics = statics | _} = storesOf(r);
        let {carried = carried, sceneGroup = sceneGroup, spec = spec, targetKey = targetKey, variant = variant | _} = staged;
        let {format = format, samples = samples | _} = target;
        let bundleTarget = { color = Some(WebGpuPipelines.textureFormatOf(format)), depth = sceneDepthFormat(), samples = samples };
        // WhyNot: 鍵に描き先を入れずに形式と標本だけにしない — group 0 は描き先ごとに違い、同じ集まりを 2 つの描き先の場面で描くと毎コマ積み直しになる。
        let bundleKey = "color:${targetKey}:${WebGpuPipelines.formatCode(format)}:${samples}:${Render3d.WebGpuRenderer.LitPipelines.passCodeOf(spec)}${variantKeyOf(variant)}";
        let epoch = WebGpuMaterials.textureEpochOf(materials);
        (if (Render3d.GpuSpans.skipsColorDraws()) Nil else carried) |> List.forEach(c -> WebGpuStatic.runBundle(statics, gpu, Array.get(0, gen), c, bundleKey, sceneGroup, epoch, bundleTarget, (commands, groups) -> {
            commands.setVertexBuffer(1, c#instances, 0i64, c#instances.size());
            let mp = materialPassOf(r, target, staged, { base = 0, values = c#values, programs = c#programs, groups = groups, cacheable = false });
            drawRows(commands, meshStore, rowDrawerOf(r, host, target, staged, mp), c#rows#list, 0)
        }, pass))

    /// 材質の行を描く時の値と program（base = 行の values を送った位置・groups = 作った group の控え・cacheable = group を控えて使い回すか）。
    pub def materialPassOf(r: Renderer, target: SceneTarget, staged: StagedPass,
                       src: { base = Int32, values = Buffer, programs = Vector[Option[WebGpuMaterials.Program]], groups = Ref[List[BindGroup], Static], cacheable = Bool }): WebGpuMaterials.MaterialPass \ IO =
        let {poseLayout = poseLayout | _} = bindingsOf(r);
        { base = src#base, values = src#values, programs = src#programs, format = target#format, samples = target#samples, sceneLayout = sceneLayoutOf(r, layoutCodeOf(staged#variant)),
          poseLayout = poseLayout, hasPoses = Option.nonEmpty(staged#poseGroup), bound = Ref.fresh(Static, BoundPipeline.Unbound), groupRow = Array#{-1} @ Static,
          groups = src#groups, cacheable = src#cacheable }

    /// 場面の pass の行を描く時に pipeline と group を付ける関数の組（材質の行は mp の値と program で付ける）。
    pub def rowDrawerOf(r: Renderer, host: Host, target: SceneTarget, staged: StagedPass, mp: WebGpuMaterials.MaterialPass): RowDrawer =
        let RendererData.RendererData({materials = materials | _}) = r;
        let {emptyGroup = emptyGroup | _} = bindingsOf(r);
        let bindShape = (p: RenderCommands, mesh: MeshBuffers, skin: Option[Int32]) -> {
            let key = BoundPipeline.Shape(Render3d.WebGpuRenderer.LitPipelines.passCodeOf(staged#spec), mesh#stride, Option.nonEmpty(skin));
            if (Ref.get(mp#bound) == key) true
            else match Render3d.WebGpuRenderer.LitPipelines.pipelineOf(r, target#format, target#samples, staged#spec, mesh#stride, skin, staged#variant) {
                case None           => false
                case Some(pipeline) =>
                    p.setPipeline(pipeline);
                    // WhyNot: 骨つきの版で group 1 を付けずに描かない — pipeline の layout に group 2 があると group 1 も付いていなければならず、前の材質の group 1 は layout が違う。
                    if (Option.nonEmpty(skin)) p.setBindGroup(1, emptyGroup) else ();
                    Ref.put(key, mp#bound);
                    Array.put(-1, 0, mp#groupRow);
                    true
            }
        };
        { shape = (p, mesh) -> bindShape(p, mesh, None),
          skinned = (p, mesh) -> Option.nonEmpty(staged#poseGroup) and Option.nonEmpty(mesh#skinAt) and bindShape(p, mesh, mesh#skinAt),
          material = (p, list, row, mesh) -> WebGpuMaterials.bindRow(materials, mp, p, list, row, mesh),
          billboard = (p, list, row) -> drawBillboardRow(r, host, mp, staged#variant, p, list, row),
          unbound = n -> host#skip("3D の付けられなかった行の物（pipeline か group が無い・飛ばす）", n) }

    /// ビルボードの行 row（同じ絵の板の並び）を 1 回の instanced draw で描く（貼る絵の group が無ければ偽）。絵が見つからなかった行（値の無い行・知らせは stageScene）は描かずに真。
    /// 値は行の values を送った位置（mp#base）から頂点の buffer 0（instance ごと）として読む。
    /// 付けた pipeline と group 1 は材質の行と共用の控え（mp）に書き、次の材質の行が付け直すようにする。
    pub def drawBillboardRow(r: Renderer, host: Host, mp: WebGpuMaterials.MaterialPass, variant: ShaderVariant, p: RenderCommands, list: SceneList, row: Int32): Bool \ IO =
        let RendererData.RendererData({materials = materials | _}) = r;
        let {billboards = billboards | _} = storesOf(r);
        let values = valuesAt(list, row);
        let n = countAt(list, row);
        match host#groupById(textureIdAt(list, row)) {
            case _ if values < 0 => true
            case None => false
            case Some(group) =>
                let bound = Ref.get(mp#bound) == BoundPipeline.Billboard or
                    (match WebGpuBillboards.pipelineOf(billboards, mp#format, mp#samples, variant, (layoutCodeOf(variant), mp#sceneLayout)) {
                        case None           => false
                        case Some(pipeline) => p.setPipeline(pipeline); Ref.put(BoundPipeline.Billboard, mp#bound); true
                    });
                if (not bound) false
                else {
                    Array.put(-1, 0, mp#groupRow);
                    p.setBindGroup(1, group);
                    p.setVertexBuffer(0, WebGpuMaterials.valuesBufferOf(materials), Int32.toInt64(mp#base + 4 * values), Int32.toInt64(n) * WebGpuBillboards.valueBytes());
                    p.draw(6, n, 0, 0);
                    true
                }
        }

    /// 影の地図のビルボードの行 row（同じ絵の板の並び）を描く（貼る絵の group が無ければ偽）。値は行の values を送った位置 valuesBase から頂点の buffer 0 として読む（場面の行の drawBillboardRow と同じ）。
    /// group 0（光の目と板の向き）は pass の頭で付けてある。rightPerBillboard なら板の横の向きを行の値から読む pipeline（点光源の面）。
    pub def drawShadowBillboardRow(r: Renderer, host: Host, p: RenderCommands, list: SceneList, row: Int32, valuesBase: Int32, rightPerBillboard: Bool): Bool \ IO =
        let RendererData.RendererData({materials = materials | _}) = r;
        let {billboards = billboards, shadows = shadows | _} = storesOf(r);
        let values = valuesAt(list, row);
        let n = countAt(list, row);
        match host#groupById(textureIdAt(list, row)) {
            case _ if values < 0 => true
            case None => false
            case Some(group) =>
                p.setPipeline(WebGpuBillboards.shadowPipelineOf(billboards, WebGpuShadows.layoutOf(shadows), WebGpuShadows.depthFormat(), rightPerBillboard));
                p.setBindGroup(1, group);
                p.setVertexBuffer(0, WebGpuMaterials.valuesBufferOf(materials), Int32.toInt64(valuesBase + 4 * values), Int32.toInt64(n) * WebGpuBillboards.valueBytes());
                p.draw(6, n, 0, 0);
                true
        }
}
