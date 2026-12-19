// RenderPaint.Internal.WebGpuPaint.VertexBuffers — 塗りのコア（WebGpuPaint）の、タイルの層と static layer の頂点の buffer を作る・入れ直す・捨てる所。
// WhyNot: WebGpuPaint の兄弟の mod にしない — buffer の表と submit を借りるので、子の mod でなければそれらを pub にすることになる。
pub mod RenderPaint.Internal.WebGpuPaint.VertexBuffers {
    import fge.webgpu.Buffer
    import java.nio.ByteBuffer
    import java.nio.ByteOrder
    use RenderFrame.Internal.RenderList
    use RenderPaint.Internal.TileTable
    use RenderPaint.Internal.WebGpuPaint.{Paint, PaintData, buffersOf, flushPending}
    use RenderPaint.Internal.WebGpuPaint.Streams.{createStreamBuffer, vertexUsage}

    /// 頂点の buffer の次の番号。
    def takeBufferNumber(paint: Paint): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let {nextBuffer = nextBuffer | _} = buffersOf(paint);
        let id = Array.get(0, nextBuffer);
        Array.put(id + 1, 0, nextBuffer);
        id
    }

    /// floats の頭 count 個を入れた、頂点の buffer として読む GPU の buffer（積んだ pass があれば先に submit する）。
    def createFilledBuffer(paint: Paint, label: String, floats: Array[Float32, Global], count: Int32): (Buffer, Int32) \ IO =
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        flushPending(paint);
        let bytes = Int32.max(4, 4 * count);
        let buffer = createStreamBuffer(gpu, label, vertexUsage(), bytes);
        writeFloats(paint, buffer, floats, count);
        (buffer, bytes)

    def writeFloats(paint: Paint, buffer: Buffer, floats: Array[Float32, Global], count: Int32): Unit \ IO =
        let PaintData.PaintData({gpu = gpu | _}) = paint;
        if (count <= 0) ()
        else {
            let data = ByteBuffer.allocateDirect(4 * count).order(ByteOrder.LITTLE_ENDIAN);
            discard data.asFloatBuffer().put(0, floats, 0, count);
            gpu.writeBuffer(buffer, 0i64, data, 0, 4 * count)
        }

    /// WebGPU でタイルの層の instance の buffer を作る・入れ直す・大きくする関数の組（積んだ pass があれば先に submit する）。
    /// 大きくする時は同じ番号のまま buffer を捨てて作り直し、表を差し替える。
    /// 表の値は (buffer, 入る枚数)。
    pub def webGpuTileAllocator(paint: Paint): TileTable.TileAllocator =
        let {tileBuffers = tileBuffers | _} = buffersOf(paint);
        { create = (floats, count) -> unsafe { Read[Global], Write[Global] } as IO {
              let id = takeBufferNumber(paint);
              let buffer = fst(createFilledBuffer(paint, "fge tiles", floats, count * TileTable.tileFloats()));
              Ref.put(Map.insert(id, (buffer, count), Ref.get(tileBuffers)), tileBuffers);
              id
          },
          write = (id, floats, count) -> unsafe { Read[Global], Write[Global] } as IO { Map.get(id, Ref.get(tileBuffers)) |> Option.forEach(match (buffer, _) -> {
              flushPending(paint);
              writeFloats(paint, buffer, floats, count * TileTable.tileFloats())
          }) },
          grow = (id, floats, count) -> unsafe { Read[Global], Write[Global] } as IO { Map.get(id, Ref.get(tileBuffers)) |> Option.forEach(match (buffer, _) -> {
              flushPending(paint);
              buffer.destroy();
              let grown = fst(createFilledBuffer(paint, "fge tiles", floats, count * TileTable.tileFloats()));
              Ref.put(Map.insert(id, (grown, count), Ref.get(tileBuffers)), tileBuffers)
          }) } }

    /// WebGPU で static layer の頂点の buffer を作る・捨てる関数の組（積んだ pass があれば先に submit する）。
    pub def webGpuStaticAllocator(paint: Paint): RenderStatic.StaticAllocator =
        let {staticBuffers = staticBuffers | _} = buffersOf(paint);
        { create = (data, count) -> unsafe { Read[Global], Write[Global] } as IO {
              let id = takeBufferNumber(paint);
              let buffer = fst(createFilledBuffer(paint, "fge static", data, count * RenderList.vertexFloats()));
              Ref.put(Map.insert(id, (buffer, count), Ref.get(staticBuffers)), staticBuffers);
              id
          },
          destroy = id -> unsafe { Read[Global], Write[Global] } as IO { Map.get(id, Ref.get(staticBuffers)) |> Option.forEach(match (buffer, _) -> {
              flushPending(paint);
              buffer.destroy();
              Ref.put(Map.remove(id, Ref.get(staticBuffers)), staticBuffers)
          }) } }
}
