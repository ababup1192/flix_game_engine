mod Render3d.Preload {
    use Render3d.{PreloadState, rebuildStreakLimit}
    use Render3d.GlPreload.{preload}

    /// 何も上げていない状態。
    pub def empty(): PreloadState =
        { builtKey = None, meshes = Set.empty(), programs = Set.empty(), textures = Set.empty(), rebuilds = Nil, pairs = Vector.empty(), settled = Set.empty(), kept = Vector.empty() }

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
    pub def stepGroups(pairs: Vector[(Scene3d.StaticGroup, Scene3d.Scene3dCmd)], settled: Set[Int32], kept: Vector[Array[Int64, Global]], gen: Int64,
                       prepare: (Scene3d.StaticGroup, Scene3d.Scene3dCmd) -> Option[Vector[Array[Int64, Global]]] \ IO):
                       (Scene3d.PreloadProgress, Set[Int32], Set[String], Vector[Array[Int64, Global]]) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Vector.forEach(cell -> Array.put(gen, 0, cell), kept);
        let refresh = Int64.remainder(gen, refreshEvery()) == 0i64;
        let ready = Set.size(settled);
        let total = Vector.length(pairs);
        // 全組が済んだ通常のコマは、組ごとの番号と作業用の列を作り直さない。
        if (not refresh and ready == total)
            ({ done = ready, total = total }, settled, List.toSet(Nil), kept)
        else {
            let pending = pairs |> Vector.mapWithIndex((i, pair) -> (i, pair)) |> Vector.filter(ip -> refresh or not Set.memberOf(fst(ip), settled));
            let results = pending |> Vector.map(ip -> (fst(ip), prepare(fst(snd(ip)), snd(snd(ip)))));
            let done = results |> Vector.filter(res -> Option.nonEmpty(snd(res))) |> Vector.map(fst);
            let fresh = done |> Vector.filter(i -> not Set.memberOf(i, settled)) |> Vector.toList;
            let meshes = fresh |> List.flatMap(i -> Scene3d.groupInstancesOf(fst(Vector.get(i, pairs))) |> List.map(inst -> Mesh3d.contentHash(Scene3d.instanceFieldsOf(inst)#mesh)));
            let cells = results |> Vector.flatMap(res -> Option.getWithDefault(Vector.empty(), snd(res)));
            let doneCount = if (refresh) Vector.length(done) else ready + Vector.length(done);
            let nextSettled = if (refresh) done |> Vector.toList |> List.toSet else Set.union(settled, List.toSet(fresh));
            let nextKept = if (refresh) cells else Vector.append(kept, cells);
            ({ done = doneCount, total = total }, nextSettled, List.toSet(meshes), nextKept)
        }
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

    /// cmd#variants のうち既定でない変種（字が重なる物は 1 つ）。
    pub def extraVariantsOf(cmd: Scene3d.PreloadCmd): List[Render3d.ProgramKey.ShaderVariant] =
        cmd#variants |> List.filter(v -> Scene3d.Backend.preloadVariantKey(v) != "") |> List.map(v -> (Scene3d.Backend.preloadVariantKey(v), v)) |> List.toMap |> Map.valuesOf
}
