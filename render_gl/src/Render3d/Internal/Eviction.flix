// Render3d.Internal.Eviction — 予算を超えた形を古い順に捨てる所と、毎コマ作り直しが続いた時の知らせ。

pub mod Render3d.Internal.Eviction {

    use Render3d.Material.{budgetEvictions}
    use Render3d.Counts.{Counter, count}
    use Render3d.{State, rebuildStreakLimit, vertexBudget, warnDroppedMeshes}
    use Render3d.Internal.Meshes.{meshAllocator}
    import fge.gl.GlContext

    /// 頂点の合計が上限に収まるまで、形を捨てる（捨てる順は meshEvictions・選ぶのは Render3d.MeshTable.trim）。捨てた形があれば真。
    pub def trimToBudget(gl: GlContext, state: State, gen: Int64): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { preloadRef = preloadRef, meshes = meshes, counts = counts, planner = planner | _ } = state;
        let preloaded = Ref.get(preloadRef)#meshes;
        let victims = Render3d.MeshTable.trim(meshes, meshAllocator(gl, state), gen, vertexBudget(), preloaded);
        // WhyNot: 捨てる物が無いコマで知らせない — 今のコマで使う形だけで上限を超えていると、毎コマ同じ知らせが出る。
        if (List.isEmpty(victims)) false
        else {
            noteEvictions(counts, planner, victims, preloaded);
            true
        }
    }

    pub def noteEvictions(counts: Render3d.Counts.Holders, planner: Render3d.ScenePlan.Planner, victims: List[String], preloaded: Set[String]): Unit \ IO =
        count(counts, Counter.MeshEvictions, List.length(victims));
        warnDroppedMeshes(planner, victims, preloaded);
        Log.warn("scene3d: メッシュの置き場が頂点 ${vertexBudget()} を超えたので、古い形を ${List.length(victims)} 個捨てた")

    /// entries = (鍵, 頂点の数, 最後に使った世代)。頂点の合計を vertexLimit に収めるために捨てる形の鍵。今と前のコマで使った物
    /// （Pass の場面は画面のコマの 1 つ前の世代で描かれる）は選ばず、先に上げていない物から、最後に使ったのが古い順に選ぶ。
    pub def meshEvictions(vertexLimit: Int32, gen: Int64, preloaded: Set[String], entries: List[(String, Int32, Int64)]): List[String] =
        budgetEvictions({ count = Int32.maxValue(), size = Int32.toInt64(vertexLimit) }, gen - 1i64, entries |> List.map(e -> {
            let (key, vertexCount, lastUsed) = e;
            (key, { lastUsed = lastUsed, size = Int32.toInt64(vertexCount), counted = false, preloaded = Set.memberOf(key, preloaded) })
        }))

    pub def noteUploadStreak(uploadStreak: Array[Int32, Static]): Unit \ IO =
        noteStreak(uploadStreak, "scene3d: 新しい形（Mesh3d）が ${rebuildStreakLimit()} コマ続けて GPU へ上がっている"
            + " — 形を毎コマ作り直している。動きは形を作り直さず、置いた物の行列か tint で付ける")

    /// 材質のプログラムを rebuildStreakLimit() コマ続けて新しく組んだら 1 回知らせる（鍵は木の中身なので、木の数を毎コマ変えると毎コマ組む）。
    pub def noteMaterialStreak(materialStreak: Array[Int32, Static]): Unit \ IO =
        noteStreak(materialStreak, "scene3d: 材質のプログラムを ${rebuildStreakLimit()} コマ続けて新しく組んでいる"
            + " — 材質の木（spec か emission）の数を毎コマ変えている。毎コマ変わる数は ShaderDoc の param にして Scene3d.withParams で渡す（数に NaN があっても毎コマ組む）")

    /// streak = [このことが続いたコマの数, 知らせ済みなら 1, このコマで起きたら 1]。コマの終わりに 1 回呼び、続いた数が上限に届いたら 1 回だけ message を出す。
    pub def noteStreak(streak: Array[Int32, Static], message: String): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let happened = Array.get(2, streak) == 1;
        Array.put(0, 2, streak);
        let next = if (happened) Array.get(0, streak) + 1 else 0;
        Array.put(next, 0, streak);
        if (next >= rebuildStreakLimit() and Array.get(1, streak) == 0) {
            Array.put(1, 1, streak);
            Log.warn(message)
        } else ()
    }

    // ── ビルボード ──
}
