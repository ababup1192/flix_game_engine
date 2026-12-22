// Render3d.InstanceValues — 1 回の prepare の batch に 1 体ごとの値の番号を振り、値を Float の並びへ詰める所（計画の側。GPU を呼ばない）。
// 1 体 = 32 float（RGBA の 8 組）: 0〜3 組 = world の列・4〜6 組 = 法線の行列の列の xyz・7 組 = tint の rgb（線形）。4 組の w = emissionIntensity・5 組の w = 姿勢の行（float で 2^24 まで正確）・
// 7 組の w（31 番）= 画素の模様で残す割合（Scene3d.withDitherOpacity。MultiMesh は 1）。
// 番号は prepare（WebGPU は場面）の中の通し番号で、上げるのは backend: GL は RGBA32F の絵（Render3d.GlRows.Instancing・頂点シェーダーが uInstanceBase + gl_InstanceID で引く）・
// WebGPU は instance の頂点の buffer（Render3d.WebGpuRenderer・行の頭の物は draw の firstInstance）。
// WhyNot: pub を外さない — 1 体の長さを GLSL と WGSL の字を作る所（Render3dGlsl・Render3dWgsl。Render3d の外）が読む（親の Render3d が pub でないので、ゲームからは見えない）。
pub mod Render3d.InstanceValues {
    import java.lang.Object
    import java.lang.Double
    import java.nio.FloatBuffer
    import java.lang.ref.WeakReference
    import java.util.IdentityHashMap
    import java.util.Objects
    use Render3d.{MeshDraw}
    use Render3d.Batch.{MaterialBatch, MeshBatch, PlannedBatch, SpanBatch}
    use Render3d.ScenePlan.{ScenePlan}

    /// 1 体の RGBA の組の数（GL の絵の texel の数・WGSL の頂点の属性の数）。
    pub def texelsPerInstance(): Int32 = 8

    /// 1 体の float の数。
    pub def floatsPerInstance(): Int32 = 4 * texelsPerInstance()

    /// 共有の CPU バッファの各位置に最後に詰めた draw と更新番号。GL の各リングと WebGPU の先頭がそれぞれ読んだ番号を持つ。
    /// 同じ draw は不変。影の行は法線を省くため、同じ参照でも Lit への切替時には詰め直す。
    pub type alias Changes = {
        keys = Array[WeakReference[Object], Global], lit = Array[Bool, Global], written = Array[Int64, Global],
        empty = WeakReference[Object], dirty = Array[Int32, Global], valid = Int32, revision = Int64, learn = Bool
    }

    pub type alias Stream = {
        previous = Ref[Option[Changes], Global], clock = Array[Int64, Global], retry = Array[Int32, Global],
        next = Array[Int32, Global], ranges = Array[Int32, Global]
    }

    pub def freshStream(): Stream \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { previous = Ref.fresh(Global, None), clock = Array#{0i64} @ Global, retry = Array#{0} @ Global, next = Array#{0} @ Global,
          ranges = Array.repeat(Global, 32, 0) }
    }

    /// 予約領域を含む時と小さい場面では従来の一括書き込み。番号は無効化しても巻き戻さない。
    pub def beginStream(s: Stream, n: Int32, ordinary: Bool): Option[Changes] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let rev = Array.get(0, s#clock) + 1i64;
        Array.put(rev, 0, s#clock);
        let valid = Array.get(0, s#next);
        Array.put(0, 0, s#next);
        // WhyNot: 全体が動くと参照を毎回調べる方が重い。初回を除き 3/4 以上が変わったら、しばらく連続書き込みに戻す。
        let wait = match Ref.get(s#previous) {
            case Some(c) if c#valid > 0 and valid >= 256 => if (Array.get(0, c#dirty) * 4 >= valid * 3) 60 else 0
            case _ => Int32.max(0, Array.get(0, s#retry) - 1)
        };
        Array.put(wait, 0, s#retry);
        let changes = if (wait > 0 or not ordinary or n < 64 or n > 65536) None
            else match Ref.get(s#previous) {
                case Some(c) if Array.length(c#keys) >= n =>
                    Array.put(0, 0, c#dirty);
                    Some({ valid = valid, revision = rev, learn = Int64.remainder(rev, 32i64) == 0i64 | c })
                case old =>
                    let size = Int32.min(65536, Int32.max(n, Option.getWithDefault(0, Option.map(c -> 2 * Array.length(c#keys), old))));
                    let empty = new WeakReference(unchecked_cast(s#clock as Object));
                    Some({ keys = Array.repeat(Global, size, empty), empty = empty, dirty = Array#{0} @ Global, lit = Array.repeat(Global, size, false),
                           written = Array.repeat(Global, size, 0i64), valid = 0, revision = rev, learn = true })
            };
        Ref.put(changes, s#previous);
        changes
    }

    pub def numberChanged(c: Changes, out: FloatBuffer, scratch: Array[Float32, Global], next: Array[Int32, Global],
                          members: MutList[MeshDraw, Global], mode: PackMode, b: SpanBatch): MeshBatch \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let first = Array.get(0, next);
        let lit = match mode { case PackMode.Lit => true case PackMode.ShadowDepth => false };
        updateFrom(c, out, scratch, members, mode, lit, b#start - first, first, first + b#count);
        Array.put(first + b#count, 0, next);
        { head = b#head, count = b#count, first = first }
    }

    def updateFrom(c: Changes, out: FloatBuffer, scratch: Array[Float32, Global], members: MutList[MeshDraw, Global],
                   mode: PackMode, lit: Bool, offset: Int32, i: Int32, end: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (i >= end) ()
        else {
            let d = MutList.get(offset + i, members);
            let key = unchecked_cast(d as Object);
            if (i < c#valid and Array.get(i, c#lit) == lit and Array.get(i, c#keys).refersTo(key)) ()
            else {
                discard out.position(i * floatsPerInstance());
                packDraw(out, scratch, mode, d);
                // 動く物に毎回 WeakReference を作らない。再学習まで空の印に替え、元の参照に戻っても古い値を使わない。
                Array.put(if (c#learn or Array.get(i, c#written) == 0i64) new WeakReference(key) else c#empty, i, c#keys);
                Array.put(lit, i, c#lit);
                Array.put(c#revision, i, c#written);
                Array.put(Array.get(0, c#dirty) + 1, 0, c#dirty)
            };
            updateFrom(c, out, scratch, members, mode, lit, offset, i + 1, end)
        }
    }

    /// [先頭, 終端) を体の番号で渡す。転送の成功後にだけ同期済みにする。
    pub def sendChanges(s: Stream, synced: Array[Int64, Global], send: (Int32, Int32) -> Unit \ IO): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match Ref.get(s#previous) {
            case None => ()
            case Some(c) =>
                let n = Array.get(0, s#next);
                let since = Array.get(0, synced);
                if (since == 0i64) send(0, n)
                else {
                    let count = collectFrom(c#written, since, s#ranges, 0, 0, n);
                    sendFrom(send, s#ranges, 0, count)
                };
                Array.put(c#revision, 0, synced)
        }
    }

    // WhyNot: まばらな変更を全て別々に送るとドライバの呼び出しが増える。16 区間を超えたらまとめる。
    def collectFrom(stamps: Array[Int64, Global], since: Int64, ranges: Array[Int32, Global], used: Int32, i: Int32, n: Int32): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (i >= n) used
        else if (Array.get(i, stamps) <= since) collectFrom(stamps, since, ranges, used, i + 1, n)
        else if (used > 0 and Array.get(used - 1, ranges) == i) {
            Array.put(i + 1, used - 1, ranges);
            collectFrom(stamps, since, ranges, used, i + 1, n)
        } else if (used == Array.length(ranges)) {
            Array.put(n, 1, ranges);
            2
        } else {
            Array.put(i, used, ranges);
            Array.put(i + 1, used + 1, ranges);
            collectFrom(stamps, since, ranges, used + 2, i + 1, n)
        }
    }

    def sendFrom(send: (Int32, Int32) -> Unit \ IO, ranges: Array[Int32, Global], i: Int32, n: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (i >= n) ()
        else {
            send(Array.get(i, ranges), Array.get(i + 1, ranges));
            sendFrom(send, ranges, i + 2, n)
        }
    }

    /// 値をどこまで詰めるか。Lit = 全部・ShadowDepth = world と姿勢の行だけ（影の地図は法線と色を使わない）。
    pub enum PackMode {
        case Lit
        case ShadowDepth
    }

    /// plan の全部の batch へ f を当てる（色・深度の場面の batch の後にその場面の影の batch）。
    // WhyNot: 呼ぶ所へ展開させない — mapBatchesWithMultiMeshes と同じ。
    @DontInline
    pub def mapBatches(f: PackMode -> SpanBatch -> MeshBatch \ ef, plan: ScenePlan[SpanBatch]): ScenePlan[MeshBatch] \ ef =
        let lit = f(PackMode.Lit);
        let shadowDepth = f(PackMode.ShadowDepth);
        let material = (d: MaterialBatch[SpanBatch]) -> Render3d.Batch.makeMaterialBatch(Render3d.Batch.handleOfMaterialBatch(d), Render3d.Batch.orderOfMaterialBatch(d), Render3d.Batch.kindOfMaterialBatch(d), Render3d.Batch.materialOfMaterialBatch(d), lit(Render3d.Batch.batchOfMaterialBatch(d)));
        let draws = plan#draws;
        { cmd = plan#cmd, frustum = plan#frustum, mainPass = plan#mainPass,
          draws = { plain = List.map(lit, draws#plain), skinned = List.map(lit, draws#skinned),
                    opaque = List.map(material, draws#opaque), blended = List.map(material, draws#blended), billboards = draws#billboards },
          shadowPlans = plan#shadowPlans |> List.map(s -> { plain = List.map(shadowDepth, s#plain), skinned = List.map(shadowDepth, s#skinned) | s }),
          multis = plan#multis }

    /// plan の batch の描く物の数の合計（multis の体は 1 回だけ数える。影の地図の pass は場面の pass と同じ番号を読む）。
    pub def countOf(plan: ScenePlan[SpanBatch]): Int32 =
        let draws = plan#draws;
        let meshes = (bs: List[SpanBatch]) -> List.sumWith(b -> b#count, bs);
        let materials = (ds: List[MaterialBatch[SpanBatch]]) -> List.sumWith(d -> Render3d.Batch.batchOfMaterialBatch(d)#count, ds);
        meshes(draws#plain) + meshes(draws#skinned) + materials(draws#opaque) + materials(draws#blended)
            + List.sumWith(s -> meshes(s#plain) + meshes(s#skinned), plan#shadowPlans)
            + List.sumWith(mp -> MultiMesh3d.countOf(mp#mesh), plan#multis)

    /// mapBatches に、plan#multis を 1 つ 1 本の batch として足した物。場面の pass は材質があれば opaque・無ければ plain の後ろ、影の地図の pass は plain の後ろ。
    /// 群れ全体の境界がどの pass の視錐台にも掛からない物は詰めない。g = 1 つの MultiMesh の並びを詰めて番号を振る関数（numberMultiMesh）。
    // WhyNot: 影の地図の pass ごとに詰め直さない — 1 体の並びは場面の pass と同じ位置に world と姿勢の行を持ち、点光源の影は面 6 つ × 灯りの数だけ詰め直すことになる。
    // WhyNot: 呼ぶ所へ展開させない — f と g の部分適用ごとに本文が呼び手へ写され、呼び手の Simplifier が重い。
    @DontInline
    pub def mapBatchesWithMultiMeshes(multiFirst: Bool, f: PackMode -> SpanBatch -> MeshBatch \ ef, g: MultiMesh3d.MultiMesh3d -> MeshBatch \ ef,
                                      plan: ScenePlan[SpanBatch]): ScenePlan[MeshBatch] \ ef =
        if (List.isEmpty(plan#multis)) mapBatches(f, plan)
        else {
            let casters = List.map(sp -> if (Render3d.isUnreadFace(sp#light)) None else Some(sp#caster#frustum), plan#shadowPlans);
            // 単体の数が変わっても、群れのバッファ位置を保つ。容量不足では単体優先の順を変えない。
            let (mapped, numbered) = if (multiFirst) {
                let batches = List.map(numberedMultiOf(g, plan#frustum, casters), plan#multis);
                (mapBatches(f, plan), batches)
            } else {
                let singles = mapBatches(f, plan);
                (singles, List.map(numberedMultiOf(g, plan#frustum, casters), plan#multis))
            };
            let draws = mapped#draws;
            let shadowPlans = mapped#shadowPlans |> List.mapWithIndex((k, sp) -> { plain = List.append(sp#plain, shadowExtraOf(numbered, k)) | sp });
            { draws = { plain = List.append(draws#plain, litPlainOf(numbered)), opaque = List.append(draws#opaque, litOpaqueOf(numbered)) | draws },
              shadowPlans = shadowPlans | mapped }
        }

    /// 番号を振った MultiMesh 1 つ。lit = 場面の pass の視錐台に掛かるか・shadows = 影の地図の pass ごとに掛かるか・batch = 詰めた batch（どの pass にも掛からなければ None）。
    type alias NumberedMulti = { planned = Render3d.MultiMeshPlan.Planned, lit = Bool, shadows = List[Bool], batch = Option[MeshBatch] }

    def numberedMultiOf(g: MultiMesh3d.MultiMesh3d -> MeshBatch \ ef, sceneFrustum: Frustum.Frustum, casters: List[Option[Frustum.Frustum]],
                        mp: Render3d.MultiMeshPlan.Planned): NumberedMulti \ ef =
        let lit = Render3d.MultiMeshPlan.isVisibleIn(sceneFrustum, mp#mesh);
        let castsShadows = MultiMesh3d.Backend.blocksOf(mp#mesh)#castShadows;
        let shadows = List.map(c -> castsShadows and Option.exists(f -> Render3d.MultiMeshPlan.isVisibleIn(f, mp#mesh), c), casters);
        let batch = if (not (lit or List.exists(identity, shadows))) None else {
            let keep = (box: Mesh3d.Bounds) -> {
                let inside = f -> Frustum.intersectsBox(f, box#min, box#max, Mat4.identity());
                (lit and inside(sceneFrustum)) or
                    (castsShadows and List.exists(c -> Option.exists(inside, c), casters))
            };
            match MultiMesh3d.Backend.visibleBlocks(keep, mp#mesh) {
                case None => None
                case Some(mesh) => Some(g(mesh))
            }
        };
        { planned = mp, lit = lit, shadows = shadows, batch = batch }

    /// 場面の pass に掛かる、材質の無い物の batch（来た順）。
    def litPlainOf(numbered: List[NumberedMulti]): List[MeshBatch] =
        List.filterMap(n -> if (n#lit and Option.isEmpty(n#planned#material)) n#batch else None, numbered)

    /// 場面の pass に掛かる、材質のある物の batch（来た順。環境マップ版も同じ並びを読む）。
    def litOpaqueOf(numbered: List[NumberedMulti]): List[MaterialBatch[MeshBatch]] =
        numbered |> List.flatMap(n -> match n#batch {
            case Some(b) if n#lit => List.filterMap(Option.map(materialBatchOf(b)), n#planned#prepass :: n#planned#material :: Nil)
            case _                => Nil
        })

    def materialBatchOf(b: MeshBatch, m: (Int32, Int32, Render3d.ProgramKey.ProgramKind, Scene3d.MaterialFields)): MaterialBatch[MeshBatch] =
        let (handle, order, kind, material) = m;
        Render3d.Batch.makeMaterialBatch(handle, order, kind, material, b)

    /// k 番目の影の地図の pass に掛かる物の batch（来た順）。
    def shadowExtraOf(numbered: List[NumberedMulti], k: Int32): List[MeshBatch] =
        List.filterMap(n -> if (List.nth(k, n#shadows) == Some(true)) n#batch else None, numbered)

    /// MultiMesh mm の体を next の番号から out へ詰め、番号を振った batch を返す（頭は形を原点に置いた 1 体）。capacity を超える体は詰めない。
    /// carry と gen = 続けて描く値の詰めた並びの控えと、今のコマの世代（packOrCarry）。
    pub def numberMultiMesh(out: FloatBuffer, scratch: Array[Float32, Global], capacity: Int32, next: Array[Int32, Global], carry: MultiCarry, gen: Int64,
                            mm: MultiMesh3d.MultiMesh3d): MeshBatch \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let r = MultiMesh3d.Backend.blocksOf(mm);
        let first = Array.get(0, next);
        let count = Int32.max(0, Int32.min(MultiMesh3d.countOf(mm), capacity - first));
        let emission = r#material |> Option.map(m -> Scene3d.materialFieldsOf(m)#emissionIntensity) |> Option.getWithDefault(1.0);
        // WhyNot: packDraw と共有する scratch には別の行列の最終行が残り得る。
        Array.put(0.0f32, 3, scratch);
        Array.put(0.0f32, 7, scratch);
        Array.put(0.0f32, 11, scratch);
        Array.put(1.0f32, 15, scratch);
        Array.put(RenderUtil.f32(emission), 19, scratch);
        Array.put(0.0f32, 23, scratch);
        Array.put(0.0f32, 27, scratch);
        Array.put(1.0f32, 31, scratch);
        if (count > 0) match carry#changes {
            case None => packOrCarry(out, scratch, carry, gen, mm, count)
            case Some(c) =>
                let key = unchecked_cast(mm as Object);
                // 同じ不変の群れが同じ行から始まれば、長さも全行の内容も同じ。容量不足では差分経路を使わない。
                if (first + count <= c#valid and Array.get(first, c#keys).refersTo(key)) ()
                else {
                    discard out.position(first * floatsPerInstance());
                    packOrCarry(out, scratch, carry, gen, mm, count);
                    markMultiRows(c, first, first + count);
                    Array.put(new WeakReference(key), first, c#keys);
                    Array.put(Array.get(0, c#dirty) + count, 0, c#dirty)
                }
        } else ();
        Array.put(first + count, 0, next);
        // 可視範囲や前の群れの数が変わると開始行がずれる。配置が同じ時だけ番号ごと再利用。
        let key = unchecked_cast(mm as Object);
        match IdentityCache.lookup(carry#batches, key) |> Option.map(v -> unchecked_cast(v as MeshBatch)) {
            case Some(b) if b#first == first and b#count == count => b
            case old =>
                let head = match old {
                    case Some(b) => b#head
                    case None => { fields = Scene3d.instanceFieldsOf(MultiMesh3d.headOf(mm)), pose = None, poseRow = 0, culled = false }
                };
                let batch = { head = head, count = count, first = first };
                // 容量を使い切った群れは packOrCarry で世代を進めないので、表にも残さない。
                if (count > 0) IdentityCache.put(carry#batches, key, unchecked_cast(batch as Object)) else ();
                batch
        }
    }

    // ── 同じ MultiMesh の値を続けて描くコマで、詰めた並びを持ち越す ──

    /// 前のコマと今のコマに詰めた MultiMesh の値（参照）→ 詰めた並び（一度だけ見た物は長さ 0 の印）。frame = maps[0] のコマの世代・
    /// free = 使い終えた控えの並び（次の控えに使い回す）。
    /// tints = 行列だけが変わる群れで再利用する、色の参照ごとの線形 RGB。
    pub type alias MultiCarry = { changes = Option[Changes], batches = IdentityCache.IdentityCache, frame = Array[Int64, Global], maps = Array[IdentityHashMap[Object, Object], Global],
                                  tints = Array[IdentityHashMap[Object, Object], Global], free = Ref[List[Array[Float32, Global]], Global] }

    pub def freshMultiCarry(): MultiCarry \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { changes = None, batches = IdentityCache.fresh(), frame = Array#{-1i64} @ Global, maps = Array#{new IdentityHashMap(), new IdentityHashMap()} @ Global,
          tints = Array#{new IdentityHashMap(), new IdentityHashMap()} @ Global, free = Ref.fresh(Global, Nil) }
    }

    // 同じ値（参照）を 2 コマ続けて見たら、2 コマ目に out へ詰めた所を控えに写し、3 コマ目からは控えを写すだけにする。1 度しか見ない値（毎コマ作る群れ）は控えない。
    // WhyNot: 初めて見た値から並びを控えない — 毎コマ作り直す群れで、使わない写しを毎コマ作ることになる。
    // WhyNot: 2 コマ目に控えへ詰め直さない・控えを毎回作らない — 刻みより速い画面（120 Hz と刻み 60）では World の値がちょうど 2 コマずつ同じ参照で来るので、
    //   控えは一度も使われず、詰め直しと 1 万体で 1.28 MB の確保だけが毎回乗る。控えは out からの写しにし、並びは使い終えた控えから使い回す。
    // WhyNot: 中身で比べない — MultiMesh3d は作った後に変わらない値なので、参照が同じなら中身も同じ。中身の比べは詰めるのと同じ代金になる。
    def packOrCarry(out: FloatBuffer, scratch: Array[Float32, Global], carry: MultiCarry, gen: Int64, mm: MultiMesh3d.MultiMesh3d, count: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Array.get(0, carry#frame) != gen) rotateCarry(carry, gen) else ();
        let r = MultiMesh3d.Backend.blocksOf(mm);
        // 形の原点を中心とする立方体。中心のずれ・非一様スケール・せん断も含む上界を 27 番へ入れる。
        let bounds = Mesh3d.bounds(r#mesh);
        let extent = (v: Vec3.Vec3) -> Float64.max(Float64.abs(v#x), Float64.max(Float64.abs(v#y), Float64.abs(v#z)));
        let half = Float64.max(extent(bounds#min), extent(bounds#max));
        let tints = tintsFor(carry, r#colors);
        def pack(i) = {
            let block = Vector.get(i, r#transforms);
            let n = Int32.min(count - block#first, Vector.length(block#rows) / 12);
            packBlock(out, scratch, carry, block#rows, block#first, n, r#colors, tints, half);
            if (block#first + n < count) pack(i + 1) else ()
        };
        pack(0)
    }

    // 群れが移動したとき、途中の行に以前の群れや単体のキーを残さない。
    def markMultiRows(c: Changes, i: Int32, end: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (i < end) {
            Array.put(c#empty, i, c#keys);
            Array.put(c#revision, i, c#written);
            markMultiRows(c, i + 1, end)
        } else ()
    }

    def packBlock(out: FloatBuffer, scratch: Array[Float32, Global], carry: MultiCarry, rows: Vector[Float64], first: Int32, count: Int32,
                  rgb: Option[Vector[Float64]], tints: Tints, half: Float64): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let key = unchecked_cast(rows as Object);
        let emission = Array.get(19, scratch);
        let now = Array.get(0, carry#maps);
        let held = now.get(key);
        let found = if (Objects.isNull(held)) Array.get(1, carry#maps).get(key) else held;
        let floats = count * floatsPerInstance();
        let cached = if (Objects.isNull(found)) None else {
            let Carried.Carried(colors, em, size, offset, valid, data) = unchecked_cast(found as Carried);
            if (em == emission and size == half and offset == first and isSameColors(colors, rgb)) Some((valid, data)) else None
        };
        match cached {
            case Some((valid, data)) if valid >= floats =>
                discard out.put(data, 0, floats);
                discard now.put(key, found)
            case _ =>
                let start = out.position();
                packMultiFrom(out, scratch, rows, tints, half, first, 0, count);
                let (valid, data) = if (Option.isEmpty(cached)) (0, Array.empty(Global, 0)) else {
                    let kept = takeFree(carry, floats);
                    let view = out.duplicate();
                    discard view.position(start);
                    discard view.get(kept, 0, floats);
                    (floats, kept)
                };
                discard now.put(key, unchecked_cast(Carried.Carried(rgb, emission, half, first, valid, data) as Object))
        }
    }

    // 控えの値 = 詰めた時の colors と emission（19 番）と形の大きさも持つ。鍵は transforms の参照だけなので、withMaterial・withColors・withCastShadows が
    // transforms を共有したままの別の群れに、他の群れの 19 番や色を描かないための確かめ。
    // WhyNot: 再利用した配列の容量は、描画上限で切った前回の有効長より大きいことがある。
    enum Carried { case Carried(Option[Vector[Float64]], Float32, Float64, Int32, Int32, Array[Float32, Global]) }

    // WhyNot: colors を中身で比べない — 詰めるのと同じ代金になる。Option の包みも作り直されうるので中の Vector の参照で見る。
    def isSameColors(a: Option[Vector[Float64]], b: Option[Vector[Float64]]): Bool \ IO = match (a, b) {
        case (None, None)       => true
        case (Some(x), Some(y)) => Objects.equals(unchecked_cast(x as Object), unchecked_cast(y as Object))
        case _                  => false
    }

    // 前の前のコマの表を捨て、そこにしか無い控えの並びを free へ戻す。
    def rotateCarry(carry: MultiCarry, gen: Int64): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        IdentityCache.advance(carry#batches);
        let dropped = Array.get(1, carry#maps);
        let kept = Array.get(0, carry#maps);
        dropped.keySet().toArray() |> Array.forEach(key -> {
            let Carried.Carried(_, _, _, _, _, data) = unchecked_cast(dropped.get(key) as Carried);
            if (Array.length(data) > 0) {
                let current = kept.get(key);
                let reused = if (Objects.isNull(current)) false else {
                    let Carried.Carried(_, _, _, _, _, active) = unchecked_cast(current as Carried);
                    Objects.equals(unchecked_cast(active as Object), unchecked_cast(data as Object))
                };
                if (reused) () else Ref.put(data :: Ref.get(carry#free), carry#free)
            } else ()
        });
        dropped.clear();
        Array.put(kept, 1, carry#maps);
        Array.put(dropped, 0, carry#maps);
        let old = Array.get(1, carry#tints);
        old.clear();
        Array.put(Array.get(0, carry#tints), 1, carry#tints);
        Array.put(old, 0, carry#tints);
        Array.put(gen, 0, carry#frame)
    }

    // floats 個以上の並びを free から取る（無ければ作る）。
    def takeFree(carry: MultiCarry, floats: Int32): Array[Float32, Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match Ref.get(carry#free) {
            case a :: rest =>
                Ref.put(rest, carry#free);
                if (Array.length(a) >= floats) a else Array.empty(Global, floats)
            case Nil => Array.empty(Global, floats)
        }
    }

    enum Tints {
        case Raw(Option[Vector[Float64]])
        case Linear(Vector[Float32])
    }

    // WhyNot: 初回から変換済みの配列を持つと、毎コマ色を変える群れにも配列を 1 本余計に作る。
    def tintsFor(carry: MultiCarry, colors: Option[Vector[Float64]]): Tints \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match colors {
        case None => Tints.Raw(None)
        case Some(rgb) =>
            let key = unchecked_cast(rgb as Object);
            let now = Array.get(0, carry#tints);
            let held = now.get(key);
            let found = if (Objects.isNull(held)) Array.get(1, carry#tints).get(key) else held;
            let tints = if (Objects.isNull(found)) Tints.Raw(colors) else match unchecked_cast(found as Tints) {
                case Tints.Raw(_) => Tints.Linear(Vector.map(v -> RenderUtil.f32(Texture3d.srgbToLinear(v)), rgb))
                case cached => cached
            };
            discard now.put(key, unchecked_cast(tints as Object));
            tints
    }
    }

    def packMultiFrom(out: FloatBuffer, scratch: Array[Float32, Global], t: Vector[Float64], colors: Tints, half: Float64, first: Int32, i: Int32, end: Int32): Unit \ IO =
        if (i >= end) ()
        else {
            packMultiOne(out, scratch, t, colors, half, i, first + i);
            packMultiFrom(out, scratch, t, colors, half, first, i + 1, end)
        }

    // WhyNot: WASM で体ごとに 22 回通る変換。Float64.truncateToFloat32 と同じ変換を
    // 呼び手に展開して、Flix の戻り値を包むオブジェクトを作らない。
    @Inline
    def packedFloat(x: Float64): Float32 = Double.valueOf(x).floatValue()

    // 1 体の 3×4（行優先）を、packDraw と同じ 32 個の並び（world の列・法線の行列の列・tint）にする。15・19・23・27・31 は numberMultiMesh が先に置く。
    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る packMultiFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    @DontInline
    def packMultiOne(out: FloatBuffer, scratch: Array[Float32, Global], t: Vector[Float64], colors: Tints, half: Float64, local: Int32, i: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let o = local * 12;
        let a = Vector.get(o, t); let b = Vector.get(o + 1, t); let c = Vector.get(o + 2, t);
        let d = Vector.get(o + 4, t); let e = Vector.get(o + 5, t); let f = Vector.get(o + 6, t);
        let g = Vector.get(o + 8, t); let h = Vector.get(o + 9, t); let k = Vector.get(o + 10, t);
        let put = (at: Int32, v: Float64) -> Array.put(packedFloat(v), at, scratch);
        let tx = Vector.get(o + 3, t); let ty = Vector.get(o + 7, t); let tz = Vector.get(o + 11, t);
        put(0, a); put(1, d); put(2, g);
        put(4, b); put(5, e); put(6, h);
        put(8, c); put(9, f); put(10, k);
        put(12, tx); put(13, ty); put(14, tz);
        putNormalOf(a, b, c, d, e, f, g, h, k, scratch);
        let row = (x: Float64, y: Float64, z: Float64) -> Float64.abs(x) + Float64.abs(y) + Float64.abs(z);
        // 大きい座標ほど view・projection の乗算順による丸め誤差を多く見込む。
        let margin = row(tx, ty, tz) * 0.00001;
        put(27, half * Float64.max(row(a, b, c), Float64.max(row(d, e, f), row(g, h, k))) * 1.0001 + margin);
        // WhyNot: 色の無い群れで colorAt を呼ばない — 白の Color を体ごとに 1 つ作り、putTint はその欄を読んで白と分かるだけになる。
        match colors {
            case Tints.Linear(cs) if Vector.length(cs) >= i * 3 + 3 =>
                Array.put(Vector.get(i * 3, cs), 28, scratch);
                Array.put(Vector.get(i * 3 + 1, cs), 29, scratch);
                Array.put(Vector.get(i * 3 + 2, cs), 30, scratch)
            case Tints.Raw(Some(cs)) if Vector.length(cs) >= i * 3 + 3 => putTint(MultiMesh3d.colorAt(Some(cs), i), scratch)
            case _ =>
                Array.put(1.0f32, 28, scratch);
                Array.put(1.0f32, 29, scratch);
                Array.put(1.0f32, 30, scratch)
        };
        discard out.put(scratch);
        ()
    }

    /// numberBatch の、描く物を members の [b#start, b#start + b#count) で受ける形。
    pub def numberSpan(out: FloatBuffer, scratch: Array[Float32, Global], capacity: Int32, next: Array[Int32, Global], members: MutList[MeshDraw, Global],
                   mode: PackMode, b: SpanBatch): MeshBatch \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let first = Array.get(0, next);
        let count = Int32.max(0, Int32.min(b#count, capacity - first));
        packFrom(out, scratch, mode, members, b#start, b#start + count);
        Array.put(first + count, 0, next);
        { head = b#head, count = count, first = first }
    }

    def packFrom(out: FloatBuffer, scratch: Array[Float32, Global], mode: PackMode, members: MutList[MeshDraw, Global], i: Int32, end: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (i >= end) ()
        else {
            packDraw(out, scratch, mode, MutList.get(i, members));
            packFrom(out, scratch, mode, members, i + 1, end)
        }
    }

    /// next の番号から b の物の値を out へ詰め、番号を振った b を返す。capacity を超える物は詰めない。
    // WhyNot: 本番（numberSpan）から呼ばない・消さない — 描く物を列で持つ素直な形を、上限で止まる決まりの答え合わせの相手（TestRender3dBatch）として残す。
    pub def numberBatch(out: FloatBuffer, scratch: Array[Float32, Global], capacity: Int32, next: Array[Int32, Global], mode: PackMode, b: PlannedBatch): MeshBatch \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let first = Array.get(0, next);
        let count = Int32.max(0, Int32.min(b#count, capacity - first));
        (if (count == b#count) b#draws else List.take(count, b#draws)) |> List.forEach(packDraw(out, scratch, mode));
        Array.put(first + count, 0, next);
        { head = b#head, count = count, first = first }
    }

    /// d の 1 体ごとの値を scratch（1 体の長さ）へ組み、out の今の位置へ 1 回で詰める。ShadowDepth は法線と tint の所へ前の物の値を残す。
    pub def packDraw(out: FloatBuffer, scratch: Array[Float32, Global], mode: PackMode, d: MeshDraw): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let fields = d#fields;
        let m = Mat4.asRows(fields#world);
        let a = Vector.get(0, m); let b = Vector.get(1, m); let c = Vector.get(2, m);
        let e = Vector.get(4, m); let f = Vector.get(5, m); let g = Vector.get(6, m);
        let h = Vector.get(8, m); let k = Vector.get(9, m); let l = Vector.get(10, m);
        let put = (at: Int32, v: Float64) -> Array.put(packedFloat(v), at, scratch);
        put(0, a); put(1, e); put(2, h); put(3, Vector.get(12, m));
        put(4, b); put(5, f); put(6, k); put(7, Vector.get(13, m));
        put(8, c); put(9, g); put(10, l); put(11, Vector.get(14, m));
        put(12, Vector.get(3, m)); put(13, Vector.get(7, m)); put(14, Vector.get(11, m)); put(15, Vector.get(15, m));
        match mode {
            case PackMode.Lit =>
                putNormalOf(a, b, c, e, f, g, h, k, l, scratch);
                Array.put(0.0f32, 19, scratch);
                Array.put(0.0f32, 23, scratch);
                Array.put(0.0f32, 27, scratch);
                Array.put(RenderUtil.f32(emissionIntensityOf(d)), 19, scratch);
                putTint(fields#tint, scratch);
                Array.put(RenderUtil.f32(fields#ditherOpacity), 31, scratch)
            case PackMode.ShadowDepth => ()
        };
        Array.put(Int32.toFloat32(d#poseRow), 23, scratch);
        discard out.put(scratch)
    }

    // 行優先の左上 3×3（a b c / d e f / g h i）から、Mat4.normalMatrix の列優先の xyz を scratch[16..26] へ（w の所 19・23・27 は書かない）。
    // 式と足す順は Mat4.normalMatrix と同じ（丸めを変えない）。packDraw（Mat4 の 16 個）と packMultiOne（3×4 の 12 個）が、world の列を詰める時に読んだ値を渡す。
    // WhyNot: Mat4.toColumns・Mat4.normalMatrix を通さない — 1 体ごとに Vector を作り、物が万を超える場面で確保と GC が 1 コマの何割にもなる。
    def putNormalOf(a: Float64, b: Float64, c: Float64, d: Float64, e: Float64, f: Float64, g: Float64, h: Float64, i: Float64,
                    scratch: Array[Float32, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let c00 = e * i - f * h;
        let c01 = f * g - d * i;
        let c02 = d * h - e * g;
        let c10 = c * h - b * i;
        let c11 = a * i - c * g;
        let c12 = b * g - a * h;
        let c20 = b * f - c * e;
        let c21 = c * d - a * f;
        let c22 = a * e - b * d;
        let det = a * c00 + b * c01 + c * c02;
        let s = if (Float64.abs(det) < 1.0e-12) 1.0 else 1.0 / det;
        let put = (k: Int32, v: Float64) -> Array.put(packedFloat(v), k, scratch);
        put(16, c00 * s); put(17, c10 * s); put(18, c20 * s);
        put(20, c01 * s); put(21, c11 * s); put(22, c21 * s);
        put(24, c02 * s); put(25, c12 * s); put(26, c22 * s)
    }

    /// 1 体ぶんの並びの中の tint の rgb の位置（putTint が書く所）。持ち越した行が tint だけを書き直す時に使う。
    pub def tintOffset(): Int32 = 28

    // WhyNot: 白の tint で pow を回さない — 物の多くは白のままで、srgbToLinear(1) は 1 ちょうど。
    def putTint(c: Color, scratch: Array[Float32, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (c#r == 1.0 and c#g == 1.0 and c#b == 1.0) {
            Array.put(1.0f32, 28, scratch);
            Array.put(1.0f32, 29, scratch);
            Array.put(1.0f32, 30, scratch)
        } else {
            let tint = Texture3d.srgbToLinearColor(c);
            Array.put(RenderUtil.f32(tint#r), 28, scratch);
            Array.put(RenderUtil.f32(tint#g), 29, scratch);
            Array.put(RenderUtil.f32(tint#b), 30, scratch)
        }
    }

    def emissionIntensityOf(d: MeshDraw): Float64 = match d#fields#material {
        case None    => 1.0
        case Some(m) => Scene3d.materialFieldsOf(m)#emissionIntensity
    }
}
