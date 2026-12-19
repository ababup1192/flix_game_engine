// Render3d.ScenePlan.ShadowCasters — 影の地図の光ごとに描く物を選ぶ所（計画の側。GL を呼ばない）。
// 影を落とす物は場面ごとに 1 回だけ分け（候補の番号・頭・batch の鍵は光で変わらない）、光ごとには間引きと範囲づくりだけをする。
mod Render3d.ScenePlan.ShadowCasters {
    use Render3d.{ShadowCaster, ShadowLight}
    use Render3d.Batch.{SpanBatch}
    use Render3d.ScenePlan.{Planner, Tables, FrameBatches}

    /// 影の地図の光すべてで使う、影を落とす物の分け方（間引かずに 1 回分けた物）と間引きの材料（物の番号ごと）。
    /// fields = 物の中身・reached = 読む面のある点光源（slot）ごとの、境界球が灯りの届く球に掛かる物と、視錐台で間引かない物の番号（小さい順）・
    /// culled = 光ごとの間引きを書く 1 本（光の後に全部を真へ戻す）。
    pub type alias Shared = {
        work = FrameBatches, fields = Array[Scene3d.InstanceFields, Global], reached = Map[Int32, Array[Int32, Global]], culled = Array[Bool, Global]
    }

    /// solid（影を落とす物）を 1 回分け、casters の読む面のある点光源ごとに届く球に掛かる物を選ぶ。
    pub def sharedOf(planner: Planner, tables: Tables, solid: List[Scene3d.Instance3d], casters: List[(ShadowLight, ShadowCaster)]): Shared \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let g = Render3d.ScenePlan.grouping(planner, tables, _ -> false, _ -> false, false, Render3d.ProgramKey.defaultShaderVariant(), false);
        let w = Render3d.ScenePlan.frameBatches(g, solid, true);
        let fields = Array.map(Global, d -> d#fields, w#draws);
        // WhyNot: 読まない面だけの灯りの届く球を求めない — その面は物を選ばない（shadowPlansOf が Nil にする）。
        let lights = casters |> List.filter(found -> not Render3d.isUnreadFace(fst(found))) |> List.filterMap(found -> pointLightOf(fst(found)))
            |> List.distinctWith((a, b) -> a#slot == b#slot);
        // WhyNot: 点光源の無い場面で境界球を求めない — 太陽とスポットは届く球で外さず、物ごとに角 8 つを写すだけ損になる。
        let spheres = if (List.isEmpty(lights)) Array.empty(Global, 0) else boundingSpheresOf(fields);
        { work = w, fields = fields,
          reached = lights |> List.map(light -> (light#slot, reachedBy(light, spheres))) |> List.toMap, culled = Array.repeat(Global, Array.length(fields), true) }
    }

    /// 光 light（視錐台 frustum）の影の地図の候補（分け方は sc のまま・間引く物だけが光ごと）。点光源は届く球に掛かる物だけを視錐台で見る。
    pub def groupsOf(planner: Planner, tables: Tables, sc: Shared, light: ShadowLight, frustum: Frustum.Frustum): List[SpanBatch] \ IO =
        let w = sc#work;
        let candidates = pointLightOf(light) |> Option.flatMap(p -> Map.get(p#slot, sc#reached));
        let n = Render3d.ScenePlan.SpanOrder.candidateCountOf(candidates, Array.length(sc#fields));
        cullFrom(sc, frustum, candidates, 0, n);
        let groups = Render3d.ScenePlan.emitSpans(planner, tables, w#draws, w#placements, w#layout, Some(sc#culled), candidates);
        restoreFrom(sc, candidates, 0, n);
        groups |> List.map(gr -> gr#batch)

    def pointLightOf(light: ShadowLight): Option[Scene3d.PointShadows.ShadowedPointLight] = match light {
        case ShadowLight.Point(p) => Some(p#light)
        case _                    => None
    }

    def cullFrom(sc: Shared, frustum: Frustum.Frustum, candidates: Option[Array[Int32, Global]], j: Int32, n: Int32): Unit \ IO =
        if (j >= n) ()
        else {
            cullOne(sc, frustum, Render3d.ScenePlan.SpanOrder.candidateAt(candidates, j));
            cullFrom(sc, frustum, candidates, j + 1, n)
        }

    /// i 番の物を間引くか（Scene3d.isOutsideFrustum の本体をそのまま呼ぶ）。
    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る cullFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def cullOne(sc: Shared, frustum: Frustum.Frustum, i: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.put(Scene3d.Internal.Instances.isOutsideFrustumFields(frustum, Array.get(i, sc#fields)), i, sc#culled);
        ()
    }

    def restoreFrom(sc: Shared, candidates: Option[Array[Int32, Global]], j: Int32, n: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (j >= n) ()
        else {
            Array.put(true, Render3d.ScenePlan.SpanOrder.candidateAt(candidates, j), sc#culled);
            restoreFrom(sc, candidates, j + 1, n)
        }
    }

    /// 物ごとの world の箱を囲む球（4 つずつ: 中心 x・y・z と半径）。視錐台で間引かない物（world の箱の無い物）は半径を無限大にする（どの灯りの届く球にも掛かる）。
    def boundingSpheresOf(fields: Array[Scene3d.InstanceFields, Global]): Array[Float64, Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let out = Array.repeat(Global, 4 * Array.length(fields), 0.0);
        spheresFrom(fields, out, 0, Array.length(fields));
        out
    }

    def spheresFrom(fields: Array[Scene3d.InstanceFields, Global], out: Array[Float64, Global], i: Int32, n: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (i >= n) ()
        else {
            putSphere(out, i, Scene3d.Internal.Instances.worldBoundsOfFields(Array.get(i, fields)));
            spheresFrom(fields, out, i + 1, n)
        }
    }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る spheresFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def putSphere(out: Array[Float64, Global], i: Int32, bounds: Option[Mesh3d.Bounds]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match bounds {
        case None    => Array.put(Float64.positiveInfinity(), 4 * i + 3, out); ()
        case Some(b) =>
            let (hx, hy, hz) = ((b#max#x - b#min#x) * 0.5, (b#max#y - b#min#y) * 0.5, (b#max#z - b#min#z) * 0.5);
            Array.put((b#min#x + b#max#x) * 0.5, 4 * i, out);
            Array.put((b#min#y + b#max#y) * 0.5, 4 * i + 1, out);
            Array.put((b#min#z + b#max#z) * 0.5, 4 * i + 2, out);
            Array.put(Num.sqrt(hx * hx + hy * hy + hz * hz), 4 * i + 3, out);
            ()
    }
    }

    /// 境界球が点光源 light の届く球（中心は灯り・半径は面の far = max(2, range)）に掛かる物の番号（小さい順）。
    // WhyNot: 届く球の外の物を 6 面の視錐台で 1 つずつ見ない — 灯りは far より先を照らさず、その物の奥行きは届く球の中の受ける点より遠いので影を落とさない
    //   （影を落とすビルボードも、灯りの range の球に板の大きさぶんを足した球に掛かる物だけを選ぶ・Scene3d.PointShadows.castingBillboardsOf）。
    def reachedBy(light: Scene3d.PointShadows.ShadowedPointLight, spheres: Array[Float64, Global]): Array[Int32, Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let out = MutList.empty(Global);
        reachedFrom(light#position#x, light#position#y, light#position#z, light#far, spheres, out, 0, Array.length(spheres) / 4);
        MutList.toArray(Global, out)
    }

    def reachedFrom(lx: Float64, ly: Float64, lz: Float64, far: Float64, spheres: Array[Float64, Global], out: MutList[Int32, Global], i: Int32, n: Int32): Unit \ IO =
        if (i >= n) ()
        else {
            pushIfReached(lx, ly, lz, far, spheres, out, i);
            reachedFrom(lx, ly, lz, far, spheres, out, i + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る reachedFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def pushIfReached(lx: Float64, ly: Float64, lz: Float64, far: Float64, spheres: Array[Float64, Global], out: MutList[Int32, Global], i: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let dx = Array.get(4 * i, spheres) - lx;
        let dy = Array.get(4 * i + 1, spheres) - ly;
        let dz = Array.get(4 * i + 2, spheres) - lz;
        let reach = far + Array.get(4 * i + 3, spheres);
        if (dx * dx + dy * dy + dz * dz > reach * reach) () else MutList.push(i, out);
        ()
    }

}
