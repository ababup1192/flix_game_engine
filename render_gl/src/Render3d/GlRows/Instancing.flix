// Render3d.GlRows.Instancing — GL の backend の、1 回の prepare の全部の batch の 1 体ごとの値（並びと番号の振り方は Render3d.InstanceValues）を 1 枚の RGBA32F のテクスチャへ上げる所。
// 頂点シェーダーは uInstanceBase + gl_InstanceID で引く（Render3dGlsl.MeshVertex.instanceDeclarations）。テクスチャの回し方は Render3d.GlRows.DataTexture。約束は Render3d.flix の頭。
// WhyNot: GL で頂点の属性に置かない — GL 3.3 と WebGL2 に baseInstance が無く、batch にならない draw ごとに 8 本の属性を指し直すことになり、WebGL2 では submit が 3 倍を超える。
// WhyNot: pub を外さない — 呼び手の Render3d（と偽の GL を通るテスト）は GlRows の外で、pub でない孫の mod には届かない（親の Render3d が pub でないので、ゲームからは見えない）。
pub mod Render3d.GlRows.Instancing {
    import fge.gl.GlConst
    import fge.gl.GlContext
    import java.nio.FloatBuffer
    use Render3d.{MeshDraw, instanceTextureUnit}
    use Render3d.GlState.{State}
    use Render3d.Batch.{MeshBatch, SpanBatch}
    use Render3d.GlRows.DataTexture.{bufferFor, heightFor, rowLimit, takeTexture, textureWidth}
    use Render3d.InstanceValues.{PackMode, countOf, mapBatches, mapBatchesWithMultiMeshes, numberMultiMesh, numberSpan}
    use Render3dGlsl.{instancesPerRow, texelsPerInstance}
    use Render3d.ScenePlan.{ScenePlan}

    /// count 体を入れる行の数。
    pub def rowsFor(count: Int32): Int32 =
        (count + instancesPerRow() - 1) / instancesPerRow()

    /// 今の prepare の全部の batch に番号を振り、1 体ごとの値をテクスチャへ上げて、振り終えた plans とテクスチャの番号と、詰めた値の入れ物（次のコマの upload まで中身が残る）を返す。描く物が無ければテクスチャを作らず None。
    /// テクスチャに入り切らない batch の物は描かない（1 回知らせる）。members = batch の描く物（Render3d.ScenePlan.Grouped#members）。
    pub def upload(gl: GlContext, state: State, gen: Int64, plans: List[ScenePlan[SpanBatch]], members: MutList[MeshDraw, Static]): (List[ScenePlan[MeshBatch]], Option[Int32], Option[FloatBuffer]) \ IO =
        let total = List.sumWith(countOf, plans);
        if (total == 0) (List.map(mapBatches(emptyBatchOf), plans), None, None)
        else uploadInto(gl, uploadInputsOf(state, gen), total, plans, members)

    def uploadInputsOf(state: State, gen: Int64): UploadInputs =
        { textures = state#instances, multiCarry = state#multiCarry, planner = state#planner, gen = gen }

    /// 描く物の無い batch（番号を振らない）。
    def emptyBatchOf(_: PackMode): SpanBatch -> MeshBatch = b -> { head = b#head, count = 0, first = 0 }

    /// uploadInto が状態から使う物。textures = 1 体ごとの値のテクスチャの置き場・gen = 今の世代。
    type alias UploadInputs = {
        textures = Render3d.GlRows.DataTexture.DataTextures, multiCarry = Render3d.InstanceValues.MultiCarry, planner = Render3d.ScenePlan.Planner, gen = Int64
    }

    /// plans の描く物 total 体（0 より多い）に番号を振り、1 体ごとの値をテクスチャへ上げる。
    def uploadInto(gl: GlContext, held: UploadInputs, total: Int32, plans: List[ScenePlan[SpanBatch]], members: MutList[MeshDraw, Static]): (List[ScenePlan[MeshBatch]], Option[Int32], Option[FloatBuffer]) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { textures = textures, multiCarry = multiCarry, planner = planner, gen = gen | _ } = held;
        let limit = rowLimit(gl, textures);
        let capacity = limit * instancesPerRow();
        if (total > capacity)
            Render3d.ScenePlan.warnOnce(planner, "@instance-rows", Log.fellBackLine("scene3d", "1 回の prepare の描く物", "入り切らない物を描かない", "${capacity} 体を超えた（${total} 体）"))
        else ();
        let kept = Int32.min(total, capacity);
        let rows = rowsFor(kept);
        let width = if (rows == 1) kept * texelsPerInstance() else textureWidth();
        let out = bufferFor(gl, textures, rows * textureWidth() * 4);
        discard out.clear();
        let scratch = textures#scratch;
        let stream = textures#stream;
        let next = stream#next;
        let changes = Render3d.InstanceValues.beginStream(stream, kept, total <= capacity and (total <= 4096 or List.forAll(p -> List.isEmpty(p#multis), plans)));
        let number = match changes {
            case None => numberSpan(out, scratch, capacity, next, members)
            case Some(c) => Render3d.InstanceValues.numberChanged(c, out, scratch, next, members)
        };
        let numbered = plans |> List.map(mapBatchesWithMultiMeshes(Option.nonEmpty(changes), number, numberMultiMesh(out, scratch, capacity, next, { changes = changes | multiCarry }, gen)));
        discard out.position(0);
        discard out.limit(rows * width * 4);
        gl.activeTexture(GlConst.TEXTURE0 + instanceTextureUnit());
        let texture = takeTexture(gl, textures, gen, heightFor(limit, rows));
        match changes {
            case None =>
                Array.put(0i64, 0, texture#synced);
                gl.texSubImageRgba32f(0, 0, width, rows, out)
            case Some(_) =>
                Render3d.InstanceValues.sendChanges(stream, texture#synced, sendRange(gl, out));
                discard out.position(0);
                discard out.limit(rows * width * 4)
        };
        gl.activeTexture(GlConst.TEXTURE0);
        (numbered, Some(texture#texId), Some(out))
    }

    /// 先頭と末尾の端数の行だけ分け、中間の完全な行は一緒に送る。
    def sendRange(gl: GlContext, out: FloatBuffer, first: Int32, end: Int32): Unit \ IO =
        if (first >= end) ()
        else {
            let row = instancesPerRow();
            let x = Int32.remainder(first, row);
            let w = Int32.min(end - first, row - x);
            let h = if (w == row) (end - first) / row else 1;
            let stop = first + w * h;
            discard out.limit(stop * texelsPerInstance() * 4);
            discard out.position(first * texelsPerInstance() * 4);
            gl.texSubImageRgba32f(x * texelsPerInstance(), first / row, w * texelsPerInstance(), h, out);
            sendRange(gl, out, stop, end)
        }
}
