// Render3d.Preload — 3D の描き手（Render3d）の、遊びの途中で初めて出る物（形・絵・材質のプログラム）を描く前に GPU へ上げる所。約束は Render3d.flix の頭。
mod Render3d.Preload {
    import fge.gl.GlContext
    use Render3d.{PreloadState, State, TextureRead, TextureSlot, TextureSource, planCapsOf, rebuildStreakLimit, tablesOf, warnSceneOnce}
    use Render3d.Internal.Meshes.{meshEntry}
    use Render3d.Internal.Programs.{programsOf, skinnedProgramsOf}
    use Render3d.Batch.{MaterialBatch, SpanBatch}
    use Render3d.Counts.{Phase, timed}
    use Render3d.Material.{MaterialTable, entryAt, materialTextureNames, resolveMaterials, resolveTextureAs, splitByMaterial, textureSlotOf}
    use Render3d.ScenePlan.{groupInstances, isCoverageCutout, isSkinned, splitGroups}

    /// 何も上げていない状態。
    pub def empty(): PreloadState =
        { builtKey = None, meshes = Set.empty(), programs = Set.empty(), textures = Set.empty(), rebuilds = Nil, pairs = Vector.empty(), settled = Set.empty(), kept = Vector.empty() }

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

    /// 宣言 cmd の集まり × 場面の組（groups と scenes をここで 1 回読む）。同じ名前の集まりが 2 つ以上あれば planner で 1 回知らせる。
    pub def groupPairsOf(planner: Render3d.ScenePlan.Planner, cmd: Scene3d.PreloadCmd): Vector[(Scene3d.StaticGroup, Scene3d.Scene3dCmd)] \ IO =
        let scenes = (cmd#scenes)();
        let groups = (cmd#groups)();
        let names = groups |> List.map(g -> Scene3d.staticGroupFieldsOf(g)#name);
        if (List.length(names) != Set.size(List.toSet(names)))
            Render3d.ScenePlan.warnOnce(planner, "@preload-group-names", "scene3d: withPreload3d の groups に同じ名前の集まりがある — 作りかけを捨て合って作り終えない（集まりの名前は別々に）")
        else ();
        groups |> List.flatMap(g -> List.map(scene -> (g, scene), scenes)) |> List.toVector

    /// 組 pairs を prepare（作り終えていれば、その組の控え・形・絵の lastUsed の入れ物を返す）で 1 つずつ進め、進み具合と、作り終えた組の番号と、
    /// このコマで初めて作り終えた組の形の中身の鍵（置き場の上限で捨てる候補から外す）と、作り終えた組の lastUsed の入れ物を返す（GL と WebGPU の両方が呼ぶ）。
    /// 作り終えた組は prepare せず、kept の lastUsed を gen にするだけにする。refreshEvery() コマに 1 回だけ全部 prepare し直し（捨てられていれば作り直し、入れ物も取り直す）。
    // WhyNot: 作り終えた組を毎コマ prepare しない — 名前で控えを引いて形と絵を触る費用が 1 組あたり約 1 µs で、200 組だと毎コマ 0.2 ms の CPU になる。
    // WhyNot: kept の lastUsed を触らずに間引かない — 置き場の上限を超える構成では「今のコマに使った物は捨てない」が唯一の守りで、古くなると捨てて作り直しが続く。
    pub def stepGroups(pairs: Vector[(Scene3d.StaticGroup, Scene3d.Scene3dCmd)], settled: Set[Int32], kept: Vector[Array[Int64, Static]], gen: Int64,
                       prepare: (Scene3d.StaticGroup, Scene3d.Scene3dCmd) -> Option[Vector[Array[Int64, Static]]] \ IO):
                       (Scene3d.PreloadProgress, Set[Int32], Set[String], Vector[Array[Int64, Static]]) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Vector.forEach(cell -> Array.put(gen, 0, cell), kept);
        let refresh = Int64.remainder(gen, refreshEvery()) == 0i64;
        let pending = pairs |> Vector.mapWithIndex((i, pair) -> (i, pair)) |> Vector.filter(ip -> refresh or not Set.memberOf(fst(ip), settled));
        let results = pending |> Vector.map(ip -> (fst(ip), prepare(fst(snd(ip)), snd(snd(ip)))));
        let done = results |> Vector.filter(res -> Option.nonEmpty(snd(res))) |> Vector.map(fst);
        let fresh = done |> Vector.filter(i -> not Set.memberOf(i, settled)) |> Vector.toList;
        let meshes = fresh |> List.flatMap(i -> Scene3d.groupInstancesOf(fst(Vector.get(i, pairs))) |> List.map(inst -> Mesh3d.contentHash(Scene3d.instanceFieldsOf(inst)#mesh)));
        let cells = results |> Vector.flatMap(res -> Option.getWithDefault(Vector.empty(), snd(res)));
        let doneCount = if (refresh) Vector.length(done) else Set.size(settled) + Vector.length(done);
        let nextSettled = if (refresh) done |> Vector.toList |> List.toSet else Set.union(settled, List.toSet(fresh));
        let nextKept = if (refresh) cells else Vector.append(kept, cells);
        ({ done = doneCount, total = Vector.length(pairs) }, nextSettled, List.toSet(meshes), nextKept)
    }

    /// 作り終えた組を prepare し直す間隔（コマ）。持ち越しを手放す idleFrames（128）より短く、捨てられる前に守れる。
    def refreshEvery(): Int64 = 64i64

    /// 先に上げる物の材質が読む "tex3d:" の絵 name が宣言の textures に無い時の知らせの文（GL と WebGPU の両方が出す）。
    pub def missingTextureLine(name: String): String =
        "scene3d: 先に上げる物の材質が読む絵 '${name}' が withPreload3d の textures に無い — 上げられない"

    /// 宣言を組み直した世代の控え rebuilds（新しい物が頭）に gen を足した物を返す。上限の数の組み直しが rebuildWindow() の内に溜まれば planner で 1 回知らせる
    /// （GL と WebGPU の両方が呼ぶ）。
    pub def noteRebuild(planner: Render3d.ScenePlan.Planner, gen: Int64, rebuilds: List[Int64]): List[Int64] \ IO =
        let next = List.take(rebuildStreakLimit(), gen :: rebuilds);
        if (isRebuildingOften(next)) Render3d.ScenePlan.warnOnce(planner, "@preload-key", "scene3d: withPreload3d の key が ${rebuildStreakLimit()} 回、${rebuildWindow()} コマの内に変わった"
            + " — そのたびに組み直している。key には、上げる物の中身を決める入力だけを入れる（時刻やコマの番号を混ぜない）")
        else ();
        next

    /// 組み直しの回数を見るコマの幅。
    // WhyNot: uploadStreak のように続いたコマで数えない — key を 2 コマに 1 回変えるだけで続きが切れ、鳴らない。
    pub def rebuildWindow(): Int64 = 300i64

    /// rebuilds（新しい物が頭）が上限の数まで溜まり、一番古い物まで rebuildWindow() の内か。
    pub def isRebuildingOften(rebuilds: List[Int64]): Bool =
        List.length(rebuilds) >= rebuildStreakLimit() and (List.head(rebuilds) |> Option.getWithDefault(0i64)) - (List.last(rebuilds) |> Option.getWithDefault(0i64)) < rebuildWindow()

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
        List.append(plain, List.map(d -> d#batch, materials)) |> List.map(b -> b#head)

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
        allMaterials |> List.map(td -> { let (t, d) = td; entryAt(t, d#handle)#uniforms#program }) |> List.toSet

    /// 材質の batch の絵（重なりは 1 つ）。
    def textureReadsIn(allMaterials: List[(MaterialTable, MaterialBatch[SpanBatch])]): List[TextureRead] =
        allMaterials |> List.flatMap(td -> { let (t, d) = td; materialTextureNames(entryAt(t, d#handle), d#material, d#batch#head) })
            |> List.toSet |> Set.toList

    /// cmd#variants のうち既定でない変種（字が重なる物は 1 つ）。
    pub def extraVariantsOf(cmd: Scene3d.PreloadCmd): List[Render3d.ProgramKey.ShaderVariant] =
        cmd#variants |> List.filter(v -> Scene3d.Backend.preloadVariantKey(v) != "") |> List.map(v -> (Scene3d.Backend.preloadVariantKey(v), v)) |> List.toMap |> Map.valuesOf

    /// 変種 v の材質のプログラムを組み、その batch を引いた表と組にして返す。shapes・skinned = 頂点の色の物（骨の無い物・骨つきの物）があれば、その版の頂点の色のプログラムも組む。
    def variantVersions(gl: GlContext, state: State, gen: Int64, v: Render3d.ProgramKey.ShaderVariant, shapes: Bool, skinned: Bool,
                        instances: List[Scene3d.Instance3d]): List[(MaterialTable, MaterialBatch[SpanBatch])] \ IO =
        if (shapes) discard Render3d.VariantPrograms.litProgramOfVariant(gl, state, v, false) else ();
        if (skinned) discard Render3d.VariantPrograms.litProgramOfVariant(gl, state, v, true) else ();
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
