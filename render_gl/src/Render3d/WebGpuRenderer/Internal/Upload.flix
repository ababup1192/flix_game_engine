// Render3d.WebGpuRenderer.Internal.Upload — 場面の置いた物の値と骨の行列を GPU の buffer へ上げる所（instance の番号振り・CPU 側の置き場・送り・姿勢の行の詰めと bind group）。

pub mod Render3d.WebGpuRenderer.Internal.Upload {

    use Render3d.{MeshDraw, TextureSource}
    use Render3d.Batch.{SpanBatch}
    use Render3d.InstanceValues.{numberSpan}
    use Render3d.ScenePlan.{ScenePlan}
    use Render3d.SceneList.{ScenePasses, buildScenePasses, contextWith}
    use Render3d.PoseRows.{PoseRows, floatCountOf, packRows, posesInRowOrder}
    use Render3d.ShadowMaps.{ShadowMapUse, ShadowPass}
    use Render3d.WebGpuRenderer.{Host, Poses, Renderer, RendererData}
    use Render3d.WebGpuRenderer.Internal.State.{bindingsOf, frameStateOf, stagingOf, storesOf}
    use Render3d.WebGpuRenderer.Internal.Buffers.{createInstanceBuffer, createPoseBuffer, directBytes, sizeOf, storageAlignBytes}
    use Render3d.WebGpuRenderer.Internal.Submission.{flushHost}
    use Render3d.WebGpuRenderer.Internal.SceneResources.{tablesOf}
    import fge.webgpu.BindGroup
    import fge.webgpu.BindGroupDesc
    import java.lang.Object
    import java.nio.ByteBuffer
    import java.nio.ByteOrder

    type alias Packed = { data = ByteBuffer, bytes = Int32, multi = Bool, previousBytes = Int32,
                          reserved = List[Render3d.WebGpuRenderer.Simulations.Reserved] }

    /// 前回の転送に使った領域を、次に詰める直前に控えへ回す。
    // WhyNot: 送信直後には入れ替えない。影と色のカリングがこの後も cpuInstances を読む。
    def rotateUpload(cpu: Array[ByteBuffer, Global], spare: Array[ByteBuffer, Global], valid: Array[Int32, Global], multi: Bool): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let n = Array.get(0, valid);
        Array.put(0, 0, valid);
        if (not multi or n == 0) 0
        else {
            let prior = Array.get(0, cpu);
            Array.put(Array.get(0, spare), 0, cpu);
            Array.put(prior, 0, spare);
            n
        }
    }

    /// 場面の頂点の色の batch・骨つきの batch・材質の batch（半透明も）と、影の地図の batch（world と姿勢の行だけ）に 1 体ごとの値の番号を振って CPU の入れ物へ詰め、
    /// 計画の pass ごとの行の列と、uses の描き先への影の地図の pass と、詰めた値（送るのは呼ぶ側）を返す。source = 場面の絵を引く元（SceneList.sourceOf・host#textureOf）。
    /// boardsId = 動かない板を見分ける場面の識別（Render3d.WebGpuShadowBoards.idOf。見分けない場面は空の字）。見分ける場面の太陽の地図の行には、
    /// 控えに入れる動かない板を入れない（Render3d.WebGpuShadowBoards）。
    pub def numberInstances(r: Renderer, host: Host, source: TextureSource, members: MutList[MeshDraw, Global], plan: ScenePlan[SpanBatch], uses: List[ShadowMapUse],
                                carried: List[Render3d.SceneList.SceneList], boardsId: String):
            (ScenePasses, List[ShadowPass], Packed) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let bytes = Render3d.InstanceValues.countOf(plan) * Render3dWgsl.instanceBytes();
        let staging = stagingOf(r);
        let multi = not List.isEmpty(plan#multis);
        let previousBytes = rotateUpload(staging#cpuInstances, staging#multiSpare, staging#multiBytes, multi);
        let raw = cpuInstancesFor(r, bytes);
        let out = raw.asFloatBuffer();
        let stream = stagingOf(r)#stream;
        let next = stream#next;
        let reserved = MutList.empty(Global);
        let {scratch = scratch | _} = stagingOf(r);
        let changes = Render3d.InstanceValues.beginStream(stream, bytes / Render3dWgsl.instanceBytes(), not multi);
        let number = match changes {
            case None => numberSpan(out, scratch, Int32.maxValue(), next, members)
            case Some(c) => Render3d.InstanceValues.numberChanged(c, out, scratch, next, members)
        };
        let numbered = Render3d.InstanceValues.mapBatchesWithMultiMeshes(false, number,
            Render3d.WebGpuRenderer.Simulations.numberMultiMesh(r, out, next, reserved), plan);
        let tables = tablesOf(r, host);
        let ctx = Render3d.SceneList.withCarriedCopyOf(carried, contextWith(tables, source, numbered#cmd#scene));
        let reservedNow = MutList.toList(reserved);
        let keyed = Render3d.ShadowMaps.withContentKeys(out, ctx#naming#source#textureOf, shadowPassesOf(r, host, ctx, uses, numbered, boardsId));
        (buildScenePasses(true, ctx, numbered), Render3d.WebGpuRenderer.Simulations.withoutKeysOver(reservedNow, keyed),
         // countOf は確保量の上限。実際に番号を振った分だけ送る（影のみと compute の予約を含む）。
         { data = raw, bytes = Array.get(0, next) * Render3dWgsl.instanceBytes(), multi = multi, previousBytes = previousBytes, reserved = reservedNow })
    }

    /// 場面の影の地図の pass（Render3d.ShadowMaps.buildPasses）。動かない板を見分ける場面（boardsId が空でない）は、太陽の地図の行に動く板だけを入れる。
    def shadowPassesOf(r: Renderer, host: Host, ctx: Render3d.SceneList.Context, uses: List[ShadowMapUse], numbered: ScenePlan[Render3d.Batch.MeshBatch], boardsId: String): List[ShadowPass] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (List.isEmpty(uses) or boardsId == "") Render3d.ShadowMaps.buildPasses(ctx, uses, numbered)
        else {
            let RendererData.RendererData({gen = gen, materials = materials | _}) = r;
            let {shadows = shadows | _} = storesOf(r);
            let inputs = { textureOf = ctx#naming#source#textureOf, hasGroup = id -> Option.nonEmpty(host#groupById(id)),
                           place = values -> Render3d.WebGpuMaterials.createValuesOf(materials, "fge scene3d shadow boards", values), context = ctx, gen = Array.get(0, gen) };
            Render3d.ShadowMaps.buildPassesWith(ctx, uses, numbered, Render3d.WebGpuShadowBoards.sunBoardsOf(shadows#boards, boardsId, inputs))
        }
    }

    /// bytes を書ける 1 体ごとの値の CPU の入れ物（足りなければ要る大きさか倍の大きい方へ作り直す）。
    pub def cpuInstancesFor(r: Renderer, bytes: Int32): ByteBuffer \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {cpuInstances = cpuInstances | _} = stagingOf(r);
        let held = Array.get(0, cpuInstances);
        if (held.capacity() >= bytes) held
        else {
            let grown = directBytes(Int32.max(bytes, 2 * held.capacity()));
            Ref.put(None, stagingOf(r)#stream#previous);
            Array.put(grown, 0, cpuInstances);
            grown
        }
    }

    /// bytes の 1 体ごとの値を buffer の空きへ書き、書いた位置（体の番号）を返す。空きに入らなければ積んだ pass を submit して頭から書き、
    /// 頭からでも入らなければ buffer を要る大きさか倍の大きい方へ作り直す。
    /// reserved の場所は compute の出口から写すので書かない（Render3d.WebGpuRenderer.Simulations）。
    pub def sendInstances(r: Renderer, host: Host, packed: Packed): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {data = data, bytes = bytes, reserved = reserved | _} = packed;
        let RendererData.RendererData({gpu = gpu | _}) = r;
        let {instanceUsed = instanceUsed, instances = instances | _} = frameStateOf(r);
        let capacity = sizeOf(Array.get(0, instances));
        if (Array.get(0, instanceUsed) + bytes > capacity) flushHost(r, host) else ();
        if (bytes > capacity) {
            Array.get(0, instances).destroy();
            Array.put(createInstanceBuffer(gpu, Int32.max(bytes, 2 * capacity)), 0, instances)
        } else ();
        let at = Array.get(0, instanceUsed);
        let {stream = stream, synced = synced | _} = stagingOf(r);
        if (bytes > capacity) Array.put(0i64, 0, synced) else ();
        if (bytes <= 0) ()
        else if (at == 0 and not Option.isEmpty(Ref.get(stream#previous)) and List.isEmpty(reserved)) {
            let unit = Render3dWgsl.instanceBytes();
            Render3d.InstanceValues.sendChanges(stream, synced, (first, end) -> unsafe { Read[Global], Write[Global] } as IO {
                gpu.writeBuffer(Array.get(0, instances), Int32.toInt64(first * unit), data, first * unit, (end - first) * unit)
            })
        } else {
            Array.put(0i64, 0, synced);
            if (packed#multi and at == 0 and List.isEmpty(reserved) and bytes >= 8192 and data.capacity() <= 8 * 1024 * 1024) {
                let staging = stagingOf(r);
                let valid = if (bytes > capacity) 0 else packed#previousBytes;
                sendMulti(data, bytes, Array.get(0, staging#multiSpare), valid, (start, size) -> unsafe { Read[Global], Write[Global] } as IO {
                    gpu.writeBuffer(Array.get(0, instances), Int32.toInt64(start), data, start, size)
                });
                Array.put(bytes, 0, staging#multiBytes)
            } else Render3d.WebGpuRenderer.Simulations.writeInstances(r, Array.get(0, instances), at, data, bytes, reserved)
        };
        Array.put(at + bytes, 0, instanceUsed);
        at / Render3dWgsl.instanceBytes()
    }

    /// 先頭と末尾の一致するブロックを除いた範囲を一度で送る。拡張した末尾は比較せず必ず送る。
    // WhyNot: 行ごとに writeBuffer を分けない。全体が動くときは両端の比較だけで一括転送に戻す。
    def sendMulti(data: ByteBuffer, bytes: Int32, old: ByteBuffer, valid: Int32, send: (Int32, Int32) -> Unit \ IO): Unit \ IO =
        if (valid == 0) send(0, bytes)
        else {
            // WhyNot: WASM で数 MB を 1 バイトずつ比べない。1 体もブロックも 4 バイトの倍数。
            // FloatBuffer の比較では +0/-0 や NaN のビットの違いを見落とす。
            let words = (buf: ByteBuffer) -> {
                let view = buf.duplicate();
                discard view.clear();
                view.order(data.order()).asIntBuffer()
            };
            let a = words(data);
            let b = words(old);
            let same = (lo: Int32, hi: Int32) -> {
                discard a.limit(hi / 4);
                discard a.position(lo / 4);
                discard b.limit(hi / 4);
                discard b.position(lo / 4);
                a.equals(unchecked_cast(b as Object))
            };
            let common = Int32.min(bytes, valid);
            def prefix(lo) = {
                let hi = Int32.min(common, lo + 4096);
                if (lo < common and same(lo, hi)) prefix(hi) else lo
            };
            let start = prefix(0);
            def suffix(hi) = {
                let lo = Int32.max(start, hi - 4096);
                if (hi > start and same(lo, hi)) suffix(lo) else hi
            };
            let end = if (bytes > valid) bytes else suffix(bytes);
            if (start < end) send(start, end - start) else ()
        }

    // ── 姿勢 ──

    /// 1 回の prepare の姿勢 rows を CPU の入れ物へ詰める（頭の Render3dWgsl.poseHeaderBytes() に 1 行のジョイントの数）。姿勢が無ければ None。
    /// 行をもらえなかった姿勢があれば 1 回知らせる（GL の Render3d.GlRows.JointTexture.upload と同じ文）。
    /// 診断の JointUploads は GL と同じく prepare 1 回に 1 つ数える（submit の後に送り直した分は数えない）。
    pub def packPoses(r: Renderer, rows: PoseRows): Option[Poses] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({counts = counts, planner = planner | _}) = r;
        let {cpuPoses = cpuPoses | _} = stagingOf(r);
        if (rows#dropped > 0)
            Render3d.ScenePlan.warnOnce(planner, "@joint-rows", Log.fellBackLine("scene3d", "1 回の prepare の違う姿勢", "最後の行の姿勢", "${rows#limit} 行を超えた（${rows#dropped} 個）"))
        else ();
        if (rows#used == 0) None
        else {
            let header = Render3dWgsl.poseHeaderBytes();
            let bytes = header + 4 * floatCountOf(rows);
            let held = Array.get(0, cpuPoses);
            let data = if (held.capacity() >= bytes) held else {
                let grown = directBytes(Int32.max(bytes, 2 * held.capacity()));
                Array.put(grown, 0, cpuPoses);
                grown
            };
            discard data.putInt(0, rows#joints);
            discard data.position(header);
            let floats = data.slice().order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer();
            discard data.position(0);
            packRows(rows#joints, posesInRowOrder(rows), floats);
            Render3d.Counts.count(counts, Render3d.Counts.Counter.JointUploads, 1);
            Some({ data = data, bytes = bytes, written = Ref.fresh(Global, None) })
        }
    }

    /// 姿勢 p を今の encoder で送ってあるか。
    pub def isWrittenNow(r: Renderer, p: Poses): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {epoch = epoch | _} = frameStateOf(r);
        let now = Array.get(0, epoch);
        Option.exists(w -> fst(w) == now, Ref.get(p#written))
    }

    /// 姿勢 p の group 2（今の encoder で送ってなければ姿勢の buffer の空きへ送って作る）。呼ぶ前に needsFlush で空きを確かめておく。
    /// それでも入らない（buffer を使っていない時に 1 つの prepare で足りない）なら、buffer を要る大きさか倍の大きい方へ作り直す。
    // WhyNot: prepare の頭で 1 回だけ送らない — 場面の間で submit が入る（1 体ごとの値の buffer があふれる）と、次の prepare が同じ encoder の頭から書き、
    //   まだ submit していない後の場面の姿勢を上書きする。submit の後の最初の場面で送り直す。
    pub def sendPoses(r: Renderer, p: Poses): BindGroup \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let RendererData.RendererData({gpu = gpu | _}) = r;
        let {poseLayout = poseLayout | _} = bindingsOf(r);
        let {epoch = epochHolder, poseGroups = poseGroups, poses = poses, posesUsed = posesUsed | _} = frameStateOf(r);
        let {bytes = bytes, data = data, written = written} = p;
        let now = Array.get(0, epochHolder);
        match Ref.get(written) {
            case Some((epoch, group)) if epoch == now => group
            case _ =>
                let capacity = sizeOf(Array.get(0, poses));
                if (Array.get(0, posesUsed) == 0 and bytes > capacity) {
                    Array.get(0, poses).destroy();
                    Array.put(createPoseBuffer(gpu, Int32.max(bytes, 2 * capacity)), 0, poses)
                } else ();
                let at = roundUp(Array.get(0, posesUsed), storageAlignBytes());
                let buffer = Array.get(0, poses);
                gpu.writeBuffer(buffer, Int32.toInt64(at), data, 0, bytes);
                Array.put(at + bytes, 0, posesUsed);
                let desc = new BindGroupDesc("fge scene3d poses", poseLayout);
                discard desc.buffer(0, buffer, Int32.toInt64(at), Int32.toInt64(bytes));
                let group = gpu.createBindGroup(desc);
                Ref.put(group :: Ref.get(poseGroups), poseGroups);
                Ref.put(Some((now, group)), written);
                group
        }
    }

    pub def roundUp(n: Int32, step: Int32): Int32 = ((n + step - 1) / step) * step
}
