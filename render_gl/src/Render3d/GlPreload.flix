mod Render3d.GlPreload {
    import fge.gl.GlContext
    use Render3d.{PreloadState, TextureRead, TextureSlot, TextureSource}
    use Render3d.GlState.{State, planCapsOf, tablesOf, warnSceneOnce}
    use Render3d.Internal.GlMeshes.{meshEntry}
    use Render3d.Internal.GlPrograms.{programsOf, skinnedProgramsOf}
    use Render3d.Batch.{MaterialBatch, SpanBatch, isSkinned}
    use Render3d.Counts.{Phase, timed}
    use Render3d.Material.{MaterialTable, entryAt, materialTextureNames, textureSlotOf}
    use Render3d.GlMaterial.{resolveMaterials, resolveTextureAs, splitByMaterial}
    use Render3d.ScenePlan.{groupInstances, isCoverageCutout, splitGroups}
    use Render3d.Preload.{extraVariantsOf, groupPairsOf, missingTextureLine, noteRebuild, stepGroups}

    /// 宣言 cmd の形と絵と材質のプログラムを上げ（upload）、宣言の集まりをこのコマの予算まで先に作って進み具合を返す。gen = これから描く画面のコマの世代。
    pub def preload(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                    cmd: Scene3d.PreloadCmd): Scene3d.PreloadProgress \ IO =
        let { counts = counts | _ } = state;
        upload(gl, state, gen, textureOf, cmd);
        timed(counts, Phase.Preload, () -> prepareGroups(gl, state, gen, textureOf))

    /// preload の、集まりを作る予算の締めを今から budgetMs ミリ秒後に開け直してから進める版（世代は進めない）。
    pub def preloadWithin(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                          cmd: Scene3d.PreloadCmd, budgetMs: Int32): Scene3d.PreloadProgress \ IO =
        let { counts = counts | _ } = state;
        upload(gl, state, gen, textureOf, cmd);
        Render3d.StaticRows.reopenBudget(state#statics#cache, gen, Int32.toInt64(budgetMs) * 1000000i64);
        let progress = timed(counts, Phase.Preload, () -> prepareGroups(gl, state, gen, textureOf));
        Render3d.StaticRows.clearBudget(state#statics#cache);
        progress

    /// 宣言 cmd の形と絵と材質のプログラムを上げる。最後に上げた宣言と同じ key なら何もしない（cmd の中身も読まない）。
    // WhyNot: instances を集まりと同じ 1 コマの予算で分けて上げない — 材質のプログラムを組む所（splitByMaterial）が全部の物を 1 回で候補に分けて組み、
    //   途中で止めて続きから組む形を持たない。分けるには物を区切って分け直す段と、それを進み具合に数える欄が GL と WebGPU の両方に要る。
    //   key が替わるのは起動と束が届いた時だけで、その 1 コマは暗転の内（docs/scene3d.md の手本）に払う。
    pub def upload(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                   cmd: Scene3d.PreloadCmd): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { preloadRef = preloadRef, planner = planner, counts = counts | _ } = state;
        let held = Ref.get(preloadRef);
        if (held#builtKey == Some(cmd#key)) ()
        else {
            let rebuilds = noteRebuild(planner, gen, held#rebuilds);
            let uploaded = timed(counts, Phase.Preload, () -> uploadCmd(gl, state, gen, textureOf, cmd));
            Ref.put({ rebuilds = rebuilds | uploaded }, preloadRef)
        }
    }

    /// 宣言の集まりを場面ごとに GL の持ち越しの行で先に作り、進み具合を返す。
    def prepareGroups(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO): Scene3d.PreloadProgress \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { preloadRef = preloadRef | _ } = state;
        let held = Ref.get(preloadRef);
        if (Vector.isEmpty(held#pairs)) Scene3d.noPreload()
        else {
            let caps = planCapsOf(gl, state);
            let tables = tablesOf(gl, state, gen, textureOf);
            // WhyNot: 描き先の標本の数から版を 1 つに決めない — 描き先（画面か MSAA の Pass か）は場面を描くコマまで分からず、外すと先に作った物を使わない。
            let prepare = (g: Scene3d.StaticGroup, scene: Scene3d.Scene3dCmd) -> {
                let plain = Render3d.GlStatic.prepareAhead(gl, state, gen, tables, false, scene, g);
                let covered = if (Render3d.ScenePlan.coverageOf(caps, 4, scene)) Render3d.GlStatic.prepareAhead(gl, state, gen, tables, true, scene, g) else Some(Vector.empty());
                plain |> Option.flatMap(p -> covered |> Option.map(c -> Vector.append(p, c)))
            };
            let (progress, settled, meshes, kept) = stepGroups(held#pairs, held#settled, held#kept, gen, prepare);
            Ref.put({ settled = settled, meshes = Set.union(held#meshes, meshes), kept = kept | held }, preloadRef);
            progress
        }
    }

    /// cmd の置いた物を上げ、上げた物の控えを置き換えた状態を返す（前に上げた物は普通の物に戻る）。
    def uploadCmd(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                  cmd: Scene3d.PreloadCmd): PreloadState \ IO =
        let instances = (cmd#instances)();
        // WhyNot: 頂点の色のプログラムを最初の場面に任せない — 2D のタイトルの後の最初の 3D のコマで組むことになり、そのコマが跳ねる。
        if (List.isEmpty(instances)) () else discard programsOf(gl, state);
        let ((plain, materials), table) = splitByMaterial(gl, state, gen, _ -> true, _ -> true, false, instances);
        let draws = headsOf(plain, materials);
        if (List.exists(isSkinned, draws)) discard skinnedProgramsOf(gl, state) else ();
        draws |> List.forEach(d -> discard meshEntry(gl, state, gen, d#fields#mesh));
        let extra = extraVersionsOf(gl, state, gen, cmd, draws, instances);
        let allMaterials = List.append(withTable(table, materials), List.append(coverageVersions(gl, state, gen, instances), extra));
        let source = sourceOf(textureOf, cmd);
        let meshes = draws |> List.map(d -> Mesh3d.contentHash(d#fields#mesh)) |> List.toSet;
        let pairs = groupPairsOf(state#planner, cmd);
        let programs = programsIn(allMaterials);
        let textures = uploadTextures(gl, state, gen, source, textureReadsIn(allMaterials));
        { builtKey = Some(cmd#key), rebuilds = Nil, meshes = meshes, pairs = pairs, settled = Set.empty(), kept = Vector.empty(), programs = programs, textures = textures }

    /// batch の頭の物（plain の後に材質の batch）。
    def headsOf(plain: List[SpanBatch], materials: List[MaterialBatch[SpanBatch]]): List[Render3d.MeshDraw] =
        List.append(plain, List.map(d -> Render3d.Batch.batchOfMaterialBatch(d), materials)) |> List.map(b -> b#head)

    def withTable(table: MaterialTable, materials: List[MaterialBatch[SpanBatch]]): List[(MaterialTable, MaterialBatch[SpanBatch])] =
        List.map(d -> (table, d), materials)

    /// cmd の既定でない変種の材質の版（draws = 頭の物・頂点の色の版を組むかを決める）。
    def extraVersionsOf(gl: GlContext, state: State, gen: Int64, cmd: Scene3d.PreloadCmd, draws: List[Render3d.MeshDraw],
                        instances: List[Scene3d.Instance3d]): List[(MaterialTable, MaterialBatch[SpanBatch])] \ IO =
        let shapes = List.exists(d -> not isSkinned(d), draws);
        let skinned = List.exists(isSkinned, draws);
        extraVariantsOf(cmd) |> List.flatMap(v -> variantVersions(gl, state, gen, v, shapes, skinned, instances))

    def sourceOf(textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO, cmd: Scene3d.PreloadCmd): TextureSource =
        { textureOf = textureOf, own = (cmd#textures)() |> List.map(t -> (Texture3d.name(t), t)) |> List.toMap }

    /// 材質の batch の program の番号。
    def programsIn(allMaterials: List[(MaterialTable, MaterialBatch[SpanBatch])]): Set[Int32] =
        allMaterials |> List.map(td -> { let (t, d) = td; entryAt(t, Render3d.Batch.handleOfMaterialBatch(d))#uniforms#program }) |> List.toSet

    /// 材質の batch の絵（重なりは 1 つ）。
    def textureReadsIn(allMaterials: List[(MaterialTable, MaterialBatch[SpanBatch])]): List[TextureRead] =
        allMaterials |> List.flatMap(td -> { let (t, d) = td; materialTextureNames(entryAt(t, Render3d.Batch.handleOfMaterialBatch(d)), Render3d.Batch.materialOfMaterialBatch(d), Render3d.Batch.batchOfMaterialBatch(d)#head) })
            |> List.toSet |> Set.toList

    /// 変種 v の材質のプログラムを組み、その batch を引いた表と組にして返す。shapes・skinned = 頂点の色の物（骨の無い物・骨つきの物）があれば、その版の頂点の色のプログラムも組む。
    def variantVersions(gl: GlContext, state: State, gen: Int64, v: Render3d.ProgramKey.ShaderVariant, shapes: Bool, skinned: Bool,
                        instances: List[Scene3d.Instance3d]): List[(MaterialTable, MaterialBatch[SpanBatch])] \ IO =
        if (shapes) discard Render3d.GlVariantPrograms.litProgramOfVariant(gl, state, v, false) else ();
        if (skinned) discard Render3d.GlVariantPrograms.litProgramOfVariant(gl, state, v, true) else ();
        let (groups, requests) = groupInstances(state#planner, v, _ -> true, _ -> true, false, instances);
        let table = resolveMaterials(gl, state, gen, requests);
        let (_, materials) = splitGroups(groups, table#orders);
        List.map(d -> (table, d), materials)

    /// cutout の材質の alpha to coverage の版を組み、その batch を引いた表と組にして返す。
    // WhyNot: 版を描き先から選ばない — 描き先が標本を持つかは場面ごとに決まり、宣言の時には分からない。
    def coverageVersions(gl: GlContext, state: State, gen: Int64, instances: List[Scene3d.Instance3d]): List[(MaterialTable, MaterialBatch[SpanBatch])] \ IO =
        if (not gl.hasAlphaToOne()) Nil
        else {
            let ((_, materials), table) = splitByMaterial(gl, state, gen, _ -> true, _ -> true, true, List.filter(isCoverageInstance, instances));
            List.map(d -> (table, d), materials)
        }

    def isCoverageInstance(i: Scene3d.Instance3d): Bool =
        Scene3d.instanceFieldsOf(i)#material |> Option.exists(m -> isCoverageCutout(true, Scene3d.materialFieldsOf(m)))

    /// reads の絵のうち source にある物を上げ、その置き場の鍵を返す。無い "tex3d:" の絵は名前ごとに 1 回知らせる。
    // WhyNot: 無い絵を resolveTextureAs へ渡さない — 「0 で読む」の知らせを鳴らすが、描くのはまだ先で、その時の場面の textures にはあるかもしれない。
    // WhyNot: 無い全体の登録の名前を知らせない — Pass の絵は、その Pass が初めて走るまで無いのが正常で、誤りに見える。
    def uploadTextures(gl: GlContext, state: State, gen: Int64, source: TextureSource, reads: List[TextureRead]): Set[TextureSlot] \ IO =
        reads |> List.foldLeft((held, read) -> {
            let (label, name, textureUse) = read;
            match textureSlotOf(gl, state#textures3d, gen, source, name, textureUse) {
                case Some(slot) =>
                    discard resolveTextureAs(gl, state, gen, source, label, name, textureUse);
                    Set.insert(slot, held)
                case None =>
                    if (String.startsWith(prefix = Texture3d.namePrefix(), name)) warnSceneOnce(state, "preload:" + name, missingTextureLine(name))
                    else ();
                    held
            }
        }, Set.empty())
}
