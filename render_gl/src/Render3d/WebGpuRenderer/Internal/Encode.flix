// Render3d.WebGpuRenderer.Internal.Encode — 場面の pass 1 つを command へ積む所（pass の開き・持ち越した行・材質の行・ビルボードの行）。

pub mod Render3d.WebGpuRenderer.Internal.Encode {

    use Render3d.ProgramKey.{ShaderVariant, variantKeyOf}
    use Render3d.ScenePlan.{ScenePassSpec}
    use Render3d.SceneList.{CarriedPart, SceneList, carriedSpanOf, countAt, textureIdAt, valuesAt}
    use Render3d.{WebGpuBillboards, WebGpuMaterials, WebGpuShadows, WebGpuSky, WebGpuStatic}
    use Render3d.WebGpuMaterials.{BoundPipeline}
    use Render3d.WebGpuRows.{MeshBuffers, RowDrawer, drawRows, drawRowsSpan}
    use RenderPaint.Internal.{WebGpuPipelines}
    use Render3d.WebGpuRenderer.{Host, PassTarget, Renderer, RendererData, SceneTarget, StagedPass}
    use Render3d.WebGpuRenderer.Internal.State.{bindingsOf, frameStateOf, storesOf}
    use Render3d.WebGpuRenderer.Group0.{layoutCodeOf, sceneLayoutOf}
    use Render3d.WebGpuRenderer.Targets.{sceneDepthFormat}
    import fge.webgpu.BindGroup
    import fge.webgpu.Buffer
    import fge.webgpu.RenderCommands
    import fge.webgpu.RenderPass
    import fge.webgpu.RenderPassDesc

    /// 場面の pass 1 つの行を onto へ描く pass を積む（pipeline は行ごとに RowDrawer が付ける・場面の値は staged の group 0）。
    /// 色の pass で写しを読む材質の行（持ち越した行も）がある時は、写しを読まない不透明の行・ビルボード・デカールの板を描いて pass を閉じ、写しを作ってから、
    /// 写しを読む不透明の行と残りの半透明の行を色と深度を残した次の pass で描く（写しを読む行があっても今のコマに写す必要が無い・写せない描き先は、何も無い写しを束ねて 1 つの pass のまま描く）。
    /// 標本つきの描き先は、前の pass が色を resolve の先へ書き（標本は残す）、写しの pass がそれと標本つきの深度の標本 0 を読む。
    // WhyNot: 写しを読む行が無い pass を 2 つに割らない — 割ると色と深度の書き出しと読み戻しがコマごとに増える（標本つきの描き先ではタイルの往復になる）。
    pub def encodeScene(r: Renderer, host: Host, target: SceneTarget, staged: StagedPass, onto: PassTarget): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let list = staged#list;
        let carriedLists = staged#carried |> List.map(c -> c#rows#list);
        let readsCopy = Render3d.WebGpuRenderer.LitPipelines.isColorPass(staged#spec) and Render3d.SceneList.hasCopyRowsWith(list, carriedLists);
        let wantedEarly = readsCopy and Render3d.SceneList.needsEarlyCopyWith(list, carriedLists);
        let wantedLate = readsCopy and Render3d.SceneList.needsLateCopyWith(list, carriedLists);
        let possible = (wantedEarly or wantedLate) and Render3d.WebGpuScreenPasses.canCopy(target#format);
        let volumes = if (Render3d.WebGpuRenderer.LitPipelines.isColorPass(staged#spec) and Render3d.WebGpuScreenPasses.canCopy(target#format))
                      List.filter(v -> v#language == Scene3d.RayLanguage.Wgsl, staged#scene#rayVolumes) else Nil;
        if (not List.isEmpty(volumes)) encodeSplit(r, host, target, staged, onto, wantedEarly, wantedLate, volumes)
        else if (not readsCopy) encodePart(r, host, target, staged, onto, ScenePart.Whole)
        else if (not possible) encodePart(r, host, target, staged, onto, ScenePart.Single)
        else encodeSplit(r, host, target, staged, onto, wantedEarly, wantedLate, Nil)
    }

    def hasHistoryRow(list: Render3d.SceneList.SceneList, row: Int32, end: Int32): Bool \ IO =
        if (row >= end) false else
            let visible = Render3d.SceneList.countAt(list,row) > 0 and Render3d.SceneList.hasFlag(list,row,Render3d.SceneList.flagReadsCopy());
            let needs = if (visible) match Render3d.SceneList.materialAt(list,row) {
                case Some(m) => m#transmissionFresnel and Option.nonEmpty(m#normalFlows) and m#reflections == Scene3d.Reflections.ScreenSpace
                case None => false
            } else false;
            needs or hasHistoryRow(list,row+1,end)

    /// 写しの前の pass・写しの pass・写しの後の pass を積む。映り込みだけの行を描く時（early）は、写し 1 の pass と、その行とデカールの板の pass を間に挟む。
    /// 奥が透ける行と半透明の行を描く時（late）は、その前に写し 2 を作り直す。
    // WhyNot: encodeScene の本文に並べない — 大きな record の型（StagedPass・SceneTarget・PassTarget）が 1 つの本文に集まり、Typer が重い。
    @DontInline
    def encodeSplit(r: Renderer, host: Host, target: SceneTarget, staged: StagedPass, onto: PassTarget, early: Bool, late: Bool, volumes: List[Scene3d.RayVolume]): Unit \ IO =
        let {screen = screen | _} = storesOf(r);
        let proj = Render3d.matrixArray(Camera3d.projectionMatrix(staged#scene#camera, Scene3d.aspectOf(staged#scene)));
        let steps = ScreenEffects3d.ReflectionTrace.ssrSteps();
        let tracesLate = late and Render3d.SceneList.tracesLateCopyWith(staged#list, staged#carried |> List.map(c -> c#rows#list));
        let source = { width = target#width, height = target#height, color = target#color, depth = target#depth, multisampled = target#samples > 1 };
        let carryOn = { clear = None | onto };
        encodePart(r, host, target, staged, onto, ScenePart.Early(early));
        let reflective = (list: Render3d.SceneList.SceneList) ->
            hasHistoryRow(list,list#firstLateCopy,list#firstBillboard) or hasHistoryRow(list,list#firstBlended,list#count);
        let camera = if (late and (reflective(staged#list) or List.exists(c -> reflective(c#rows#list),staged#carried))) Some(staged#scene#camera) else None;
        let first = if (early or late) Render3d.WebGpuScreenPasses.encodeOpaqueCopy(screen, host, target#copy, source, proj, steps, early or tracesLate, camera, true) else None;
        // 写しを作り直さず volume も挟まない時は、デカールと残りの半透明を同じ pass に描く。
        // WhyNot: MSAA の途中の resolve や持ち越した LateCopy の描画順を変えない。
        let merged = early and not late and List.isEmpty(volumes) and target#samples == 1 and
            List.forAll(c -> {
                let (start, end) = carriedSpanOf(CarriedPart.LateCopy, c#rows#list);
                start == end
            }, staged#carried);
        let copy = if (early) {
            encodePart(r, host, target, staged, carryOn, ScenePart.Mid(first, merged));
            if (late) Render3d.WebGpuScreenPasses.encodeOpaqueCopy(screen, host, target#copy, source, proj, steps, tracesLate, camera, false) else first
        } else first;
        if (merged) ()
        else if (List.isEmpty(volumes)) encodePart(r, host, target, staged, carryOn, ScenePart.Late(copy))
        else {
            if (late) encodePart(r, host, target, staged, carryOn, ScenePart.LateOpaque(copy)) else ();
            Render3d.WebGpuScreenPasses.encodeVolumes(screen, host, {format = target#format, samples = target#samples, depth = target#depth},
                {color = onto#color, resolve = onto#resolve, viewport = onto#viewport, scissor = onto#scissor}, staged#scene, volumes);
            // WhyNot: 半透明の行が無いときは合成済みの色と深度を再度 load/store しない。MSAA は resolve を維持する。
            if (target#samples == 1 and Render3d.SceneList.firstAfterDecalRowOf(staged#list) == Render3d.SceneList.rowCountOf(staged#list)) ()
            else encodePart(r, host, target, staged, carryOn, ScenePart.Transparent(copy))
        }

    /// encodeScene が 1 つの pass に描く行の範囲。Whole = 行の順（写しを読む行が無い pass と奥行きの書き出し）・
    /// Early(mid) = 写し 1 の前（写しを読まない不透明の行と、映り込みだけを読む物の環境マップ版の行 → ビルボード。mid が偽ならデカールの板も）・
    /// Mid(写し 1, merged) = 映り込みだけを読む不透明の行（環境マップ版と同じ深度の上へ描き直す）→ デカールの板（merged なら Late も続ける）・Late(写し) = 奥が透ける不透明の行 → 残りの半透明の行（写し = None は何も無い写し）・
    /// Single = 全部を写しなしで 1 つの pass に。どの範囲でも持ち越した行は同じ分け目で流す。
    enum ScenePart {
        case Whole
        case Early(Bool)
        case Mid(Option[WebGpuMaterials.CopyBinding], Bool)
        case Late(Option[WebGpuMaterials.CopyBinding])
        case LateOpaque(Option[WebGpuMaterials.CopyBinding])
        case Transparent(Option[WebGpuMaterials.CopyBinding])
        case Single
    }

    def isLate(part: ScenePart): Bool = match part {
        case ScenePart.LateOpaque(_) => true
        case ScenePart.Transparent(_) => true
        case ScenePart.Late(_) => true
        case ScenePart.Mid(_, _) => true
        case _                 => false
    }

    def copyOfPart(part: ScenePart): Option[WebGpuMaterials.CopyBinding] = match part {
        case ScenePart.LateOpaque(c) => c
        case ScenePart.Transparent(c) => c
        case ScenePart.Late(c) => c
        case ScenePart.Mid(c, _) => c
        case _                 => None
    }

    /// part の範囲の行を onto へ描く pass を積む。Late の pass は色と深度を残して始め、空と持ち越した集まりは描かない（Early の pass が描いた）。
    @DontInline
    def encodePart(r: Renderer, host: Host, target: SceneTarget, staged: StagedPass, onto: PassTarget, part: ScenePart): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({counts = counts, materials = materials | _}) = r;
        let {instances = instancesHolder | _} = frameStateOf(r);
        let {meshStore = meshStore, sky = sky | _} = storesOf(r);
        let {instanceBase = instanceBase, list = list, poseGroup = poseGroup, sceneGroup = sceneGroup, sky = drawsSky, spec = spec,
             valuesBase = valuesBase, variant = variant | _} = staged;
        let late = isLate(part);
        let skip = Render3d.GpuSpans.skipsColorDraws();
        let candidate = match part {
            case ScenePart.Whole => staged#firstMulti != Int32.maxValue() and not variant#psx and not skip and Render3d.WebGpuRenderer.LitPipelines.isColorPass(spec)
            case _ => false
        };
        let split = if (candidate) Render3d.WebGpuRenderer.Internal.Visibility.splitAt(r, target, staged, onto) else -1;
        let prepare = () -> Render3d.WebGpuRenderer.Internal.Visibility.prepare(r, host#encoder, target, staged, split, onto);
        let ready = if (candidate and split < 0) prepare() else Map.empty();
        let initial = beginScenePass(host, spec, onto, late);
        initial.setBindGroup(0, sceneGroup);
        let code = layoutCodeOf(variant);
        if (not late and drawsSky and Render3d.WebGpuRenderer.LitPipelines.isColorPass(spec)) {
            WebGpuSky.draw(sky, initial, target#format, target#samples, (code, sceneLayoutOf(r, code)));
            Render3d.Counts.countDrawCall(counts, Render3d.Counts.BatchBreak.Sky)
        } else ();
        let instances = Array.get(0, instancesHolder);
        let bind = (p: RenderPass, sceneBound: Bool) -> {
            if (sceneBound) () else p.setBindGroup(0, sceneGroup);
            Option.forEach(g -> p.setBindGroup(2, g), poseGroup);
            p.setVertexBuffer(1, instances, 0i64, instances.size())
        };
        let copy = copyOfPart(part);
        let carriedBefore = match part {
            case ScenePart.Whole   => CarriedPart.Whole
            case ScenePart.LateOpaque(_) => CarriedPart.LateCopy
            case ScenePart.Late(_) => CarriedPart.LateCopy
            case ScenePart.Mid(_, _) => CarriedPart.EarlyCopy
            case _                 => CarriedPart.BeforeCopy
        };
        match part {
            case ScenePart.Transparent(_) => ()
            case ScenePart.Single => runCarried(r, host, target, staged, initial, carriedBefore, false, copy)
            case _ => runCarried(r, host, target, staged, initial, carriedBefore, true, copy)
        };
        // WhyNot: bundle を流した後に group 0 を付け直さずに描かない — bundle を流すと pass の bind group と頂点の buffer は付いていない形に戻る。
        bind(initial, List.isEmpty(staged#carried));
        let mp = materialPassOf(r, target, staged, { base = valuesBase, values = WebGpuMaterials.valuesBufferOf(materials), programs = WebGpuMaterials.currentPrograms(materials),
                                                      groups = WebGpuMaterials.frameGroupsOf(materials), cacheable = true, copy = copy });
        let drawer = rowDrawerOf(r, host, target, staged, mp);
        let (pass, jobs) = if (split < 0) (initial, ready) else {
            drawRowsSpan(checked_cast(initial), meshStore, drawer, list, instanceBase, 0, split, None);
            initial.end();
            let jobs = prepare();
            // WhyNot: 先に描いた空・静的な物・遮蔽物は再描画しない。色と深度をロードし、pass の状態だけ付け直す。
            let rest = beginScenePass(host, spec, { clear = None | onto }, true);
            bind(rest, false);
            Ref.put(BoundPipeline.Unbound, mp#bound);
            Array.put(-1, 0, mp#groupRow);
            (rest, jobs)
        };
        // WhyNot: 色の pass の不透明の行・ビルボードの行・半透明の行を GL の drawPass のように 3 回に分けて流さない — 行の順（SceneList の頭）がその 3 つの順で、
        //   GL が分ける理由の深度の書き込みと blend は WebGPU では pipeline ごとに決まっている。分けるのは写しを読む行の前後だけ。
        if (skip) ()
        else {
            let indirect = if (Map.isEmpty(jobs)) None else Some(Render3d.WebGpuRenderer.Internal.Visibility.draw(pass, instances, jobs));
            let draw = (first: Int32, end: Int32) -> drawRowsSpan(checked_cast(pass), meshStore, drawer, list, instanceBase, first, end, indirect);
            let (fc, fx, fb, fl, n) = (Render3d.SceneList.firstCopyRowOf(list), Render3d.SceneList.firstLateCopyRowOf(list), Render3d.SceneList.firstBillboardRowOf(list),
                                       Render3d.SceneList.firstBlendedRowOf(list), Render3d.SceneList.rowCountOf(list));
            let fd = Render3d.SceneList.firstAfterDecalRowOf(list);
            // Single は持ち越した行を、同じ段の不透明の行の前に流す（1 つの pass の中なので bind を付け直す）。
            // bundle を流すと pass の pipeline と bind group が外れるので、mp の控えも付いていない形へ戻す。
            let carriedThen = (carriedPart: CarriedPart, first: Int32, end: Int32) -> {
                runCarried(r, host, target, staged, pass, carriedPart, false, None);
                bind(pass, List.isEmpty(staged#carried));
                Ref.put(BoundPipeline.Unbound, mp#bound);
                Array.put(-1, 0, mp#groupRow);
                draw(first, end)
            };
            match part {
                case ScenePart.Whole    => draw(Int32.max(0, split), n)
                case ScenePart.Early(mid) => { draw(0, fc); draw(fb, fl); if (mid) () else draw(fl, fd) }
                case ScenePart.Mid(_, merged) => {
                    draw(fc, fx); draw(fl, fd);
                    if (merged) { draw(fx, fb); draw(fd, n) } else ()
                }
                case ScenePart.LateOpaque(_) => draw(fx, fb)
                case ScenePart.Transparent(_) => draw(fd, n)
                case ScenePart.Late(_)  => { draw(fx, fb); draw(fd, n) }
                case ScenePart.Single   => { draw(0, fc); draw(fb, fl); carriedThen(CarriedPart.EarlyCopy, fc, fx); draw(fl, fd); carriedThen(CarriedPart.LateCopy, fx, fb); draw(fd, n) }
            }
        };
        pass.end()
    }

    /// spec の pass を onto へ開く（地の色か前の中身・深度は 1 で消す（keepDepth なら前の中身を残す）・viewport と scissor を付ける）。
    pub def beginScenePass(host: Host, spec: ScenePassSpec, onto: PassTarget, keepDepth: Bool): RenderPass \ IO =
        let desc = new RenderPassDesc("fge scene3d"); host#stamp(desc, Render3d.GpuSpans.passSpanOf(spec));
        let {clear = clear, color = color, depth = depth, resolve = resolve, scissor = scissor, viewport = viewport} = onto;
        match clear {
            case Some((cr, cg, cb, ca)) => discard desc.clearColor(color, cr, cg, cb, ca)
            case None                   => discard desc.loadColor(color)
        };
        Option.forEach(v -> discard desc.resolveTo(v), resolve);
        if (keepDepth) discard desc.loadDepthStencil(depth, false) else discard desc.clearDepth(depth, 1.0);
        let pass = host#encoder().beginRenderPass(desc);
        host#notePass();
        let (vx, vy, vw, vh) = viewport;
        pass.setViewport(Int32.toFloat64(vx), Int32.toFloat64(vy), Int32.toFloat64(vw), Int32.toFloat64(vh), 0.0, 1.0);
        let (sx, sy, sw, sh) = scissor;
        pass.setScissorRect(sx, sy, sw, sh);
        pass

    def carriedCodeOf(part: CarriedPart): String = match part {
        case CarriedPart.Whole      => "w"
        case CarriedPart.BeforeCopy => "b"
        case CarriedPart.EarlyCopy  => "e"
        case CarriedPart.LateCopy   => "l"
    }

    /// 場面の持ち越した集まりの範囲 part を、描き先と pass の形ごとの bundle で pass へ流す（場面の行の前）。copy = 写しの後の範囲が読む写し（None は何も無い写し）。
    // WhyNot: 持ち越した物を場面の行の後に描かない — 半透明の行は場面の行の末尾にあり、持ち越した不透明の物より後に重ねる。同じ深さで重なる面の勝ち方は GL（集まりを instances の後ろに並べる）と逆になりうる。
    pub def runCarried(r: Renderer, host: Host, target: SceneTarget, staged: StagedPass, pass: RenderPass, part: CarriedPart, allowRanges: Bool,
                       copy: Option[WebGpuMaterials.CopyBinding]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({gen = gen, gpu = gpu, materials = materials | _}) = r;
        let {meshStore = meshStore, statics = statics | _} = storesOf(r);
        let {carried = carried, sceneGroup = sceneGroup, spec = spec, targetKey = targetKey, variant = variant | _} = staged;
        let {format = format, samples = samples | _} = target;
        let bundleTarget = { color = Some(WebGpuPipelines.textureFormatOf(format)), depth = sceneDepthFormat(), samples = samples };
        // WhyNot: 鍵に描き先を入れずに形式と標本だけにしない — group 0 は描き先ごとに違い、同じ集まりを 2 つの描き先の場面で描くと毎コマ積み直しになる。
        let copySuffix = if (Option.isEmpty(copy)) "" else "c";
        // WhyNot: 鍵に範囲と、写しがあるかを入れずに済ませない — 同じ集まりの写しの前の bundle と後の bundle は積む行が違い、後の bundle は積んだ時の写し（本物か何も無い物）の group を持つ。
        let bundleKey = "color:${targetKey}:${WebGpuPipelines.formatCode(format)}:${samples}:${Render3d.WebGpuRenderer.LitPipelines.passCodeOf(spec)}${variantKeyOf(variant)}:${carriedCodeOf(part)}${copySuffix}";
        let epoch = WebGpuMaterials.textureEpochOf(materials);
        let drawn = carried |> List.filter(c -> { let (first, end) = carriedSpanOf(part, c#rows#list); first < end });
        (if (Render3d.GpuSpans.skipsColorDraws()) Nil else drawn) |> List.forEach(c ->
            let rows = c#rows#list;
            let (first, end) = carriedSpanOf(part, rows);
            let (values, valuesKey) = WebGpuStatic.currentValuesOf(c);
            let selection = if (not allowRanges or variant#psx or List.isEmpty(c#rows#ranges)) Nil else {
                let candidates = c#rows#ranges |> List.filterMap(match (i, item) -> if (first <= i and i < end) Some(item) else None);
                Render3d.StaticRanges.selectionOf(staged#frustum, candidates)
            };
            WebGpuStatic.runBundle(statics, gpu, Array.get(0, gen), c, bundleKey + valuesKey, sceneGroup, epoch, bundleTarget, selection, (commands, groups) -> {
                commands.setVertexBuffer(1, c#instances, 0i64, c#instances.size());
                let mp = materialPassOf(r, target, staged, { base = 0, values = values, programs = c#programs, groups = groups, cacheable = false, copy = copy });
                let draw = (row: Int32) -> {
                    let at = Render3d.SceneList.firstInstanceAt(rows, row);
                    if (Render3d.SceneList.countAt(rows, row) != 1) false
                    else match List.find(p -> fst(p) == at, selection) {
                        case None => false
                        case Some((_, spans)) =>
                            spans |> List.forEach(match (a, n) -> commands.drawIndexed(n, 1, a, 0, at));
                            true
                    }
                };
                drawRowsSpan(commands, meshStore, rowDrawerOf(r, host, target, staged, mp), rows, 0, first, end, if (List.isEmpty(selection)) None else Some(draw))
            }, pass))
    }

    /// 材質の行を描く時の値と program（base = 行の values を送った位置・groups = 作った group の控え・cacheable = group を控えて使い回すか）。
    pub def materialPassOf(r: Renderer, target: SceneTarget, staged: StagedPass,
                       src: { base = Int32, values = Buffer, programs = Vector[Option[WebGpuMaterials.Program]], groups = Ref[List[BindGroup], Global], cacheable = Bool,
                              copy = Option[WebGpuMaterials.CopyBinding] }): WebGpuMaterials.MaterialPass \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {poseLayout = poseLayout | _} = bindingsOf(r);
        { base = src#base, values = src#values, programs = src#programs, format = target#format, samples = target#samples, sceneLayout = sceneLayoutOf(r, layoutCodeOf(staged#variant)), sceneLayoutCode = layoutCodeOf(staged#variant),
          poseLayout = poseLayout, hasPoses = Option.nonEmpty(staged#poseGroup), bound = Ref.fresh(Global, BoundPipeline.Unbound), groupRow = Array#{-1} @ Global,
          groups = src#groups, cacheable = src#cacheable, copy = src#copy }
    }

    /// 場面の pass の行を描く時に pipeline と group を付ける関数の組（材質の行は mp の値と program で付ける）。
    pub def rowDrawerOf(r: Renderer, host: Host, target: SceneTarget, staged: StagedPass, mp: WebGpuMaterials.MaterialPass): RowDrawer =
        let RendererData.RendererData({materials = materials | _}) = r;
        let {emptyGroup = emptyGroup | _} = bindingsOf(r);
        let bindShape = (p: RenderCommands, mesh: MeshBuffers, skin: Option[Int32]) -> unsafe { Read[Global], Write[Global] } as IO {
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
    pub def drawBillboardRow(r: Renderer, host: Host, mp: WebGpuMaterials.MaterialPass, variant: ShaderVariant, p: RenderCommands, list: SceneList, row: Int32): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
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
    }

    /// 影の地図のビルボードの行 row（同じ絵の板の並び）を描く（貼る絵の group が無ければ偽）。値は行の values を送った位置 valuesBase から頂点の buffer 0 として読む（場面の行の drawBillboardRow と同じ）。
    /// group 0（光の目と板の向き）は pass の頭で付けてある。rightPerBillboard なら板の横の向きを行の値から読む pipeline（点光源の面）。
    pub def drawShadowBillboardRow(r: Renderer, host: Host, p: RenderCommands, list: SceneList, row: Int32, valuesBase: Int32, rightPerBillboard: Bool): Bool \ IO =
        let RendererData.RendererData({materials = materials | _}) = r;
        drawShadowBillboardRowFrom(r, host, p, list, row, WebGpuMaterials.valuesBufferOf(materials), valuesBase, rightPerBillboard)

    /// drawShadowBillboardRow の、行の values を buffer の valuesBase（バイト）から読む版（太陽の地図の控えに入れた動かない板は、板の値を自分の buffer に持つ:
    /// Render3d.WebGpuShadowBoards）。
    pub def drawShadowBillboardRowFrom(r: Renderer, host: Host, p: RenderCommands, list: SceneList, row: Int32, buffer: Buffer, valuesBase: Int32, rightPerBillboard: Bool): Bool \ IO =
        let {billboards = billboards, shadows = shadows | _} = storesOf(r);
        let values = valuesAt(list, row);
        let n = countAt(list, row);
        match host#groupById(textureIdAt(list, row)) {
            case _ if values < 0 => true
            case None => false
            case Some(group) =>
                p.setPipeline(WebGpuBillboards.shadowPipelineOf(billboards, WebGpuShadows.layoutOf(shadows), WebGpuShadows.depthFormat(), rightPerBillboard));
                p.setBindGroup(1, group);
                p.setVertexBuffer(0, buffer, Int32.toInt64(valuesBase + 4 * values), Int32.toInt64(n) * WebGpuBillboards.valueBytes());
                p.draw(6, n, 0, 0);
                true
        }
}
