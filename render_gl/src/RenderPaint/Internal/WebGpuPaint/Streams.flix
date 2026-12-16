// 同じ encoder で使う instance・頂点・uniform のバッファを一緒に管理する。
pub mod RenderPaint.Internal.WebGpuPaint.Streams {
    use RenderPaint.Internal.WebGpuPaint.UploadPlan.{Alignment, Capacity, Demand, Offset, Placement, TransferSize, aligned}
    import fge.webgpu.Buffer
    import fge.webgpu.BufferUsage
    import fge.webgpu.WebGpu
    import java.nio.ByteBuffer
    import java.nio.ByteOrder
    import java.nio.FloatBuffer

    /// GPU へ毎コマ送る float の Stream 1 本: CPU の入れ物（LITTLE_ENDIAN の bytes と、その float の見方）と、送り先の GPU の buffer（usage = その使い道）。
    /// sizes: 0 = GPU の buffer の bytes・1 = 今の encoder（submit まで）に使った bytes。
    pub type alias Stream = {
        label = String,
        usage = Int32,
        cpuBytes = Array[ByteBuffer, Static],
        cpuFloats = Array[FloatBuffer, Static],
        gpuBuffer = Array[Buffer, Static],
        sizes = Array[Int32, Static]
    }

    /// 頂点の buffer として読み、queue から書く buffer の使い道。
    pub def vertexUsage(): Int32 = Int32.bitwiseOr(BufferUsage.VERTEX, BufferUsage.COPY_DST)

    /// bytes の GPU の buffer（使い道 usage）。
    pub def createStreamBuffer(gpu: WebGpu, label: String, usage: Int32, bytes: Int32): Buffer \ IO =
        gpu.createBuffer(label, Int32.toInt64(bytes), usage)

    pub def freshStream(gpu: WebGpu, label: String, usage: Int32, bytes: Int32): Stream \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let cpu = ByteBuffer.allocateDirect(bytes).order(ByteOrder.LITTLE_ENDIAN);
        { label = label, usage = usage, cpuBytes = Array#{cpu} @ Static, cpuFloats = Array#{cpu.asFloatBuffer()} @ Static,
          gpuBuffer = Array#{createStreamBuffer(gpu, label, usage, bytes)} @ Static, sizes = Array#{bytes, 0} @ Static }
    }

    /// n 個の float を書ける stream の CPU の入れ物。足りなければ倍に作り直す。
    pub def floatsFor(stream: Stream, n: Int32): FloatBuffer \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let bytes = Array.get(0, stream#cpuBytes);
        if (bytes.capacity() >= 4 * n) Array.get(0, stream#cpuFloats)
        else {
            let raw = ByteBuffer.allocateDirect(Int32.max(4 * n, 2 * bytes.capacity()));
            let grown = raw.order(ByteOrder.LITTLE_ENDIAN);
            let floats = grown.asFloatBuffer();
            Array.put(grown, 0, stream#cpuBytes);
            Array.put(floats, 0, stream#cpuFloats);
            floats
        }
    }

    pub def demandOf(stream: Stream, alignment: Alignment, size: TransferSize): Demand \ IO = unsafe { Read[Global] } as IO {
        aligned(Capacity.Capacity(Array.get(0, stream#sizes)), Array.get(1, stream#sizes), alignment, size)
    }

    pub def resetUsage(stream: Stream): Unit \ IO = unsafe { Write[Global] } as IO {
        Array.put(0, 1, stream#sizes)
    }

    /// 計画した容量・位置・転送量をまとめて適用する。
    pub def sendPlanned(gpu: WebGpu, stream: Stream, planned: Placement): Offset \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let Placement.Placement(Capacity.Capacity(capacity), offset, TransferSize.TransferSize(bytes)) = planned;
        let Offset.Offset(base) = offset;
        if (capacity == Array.get(0, stream#sizes)) ()
        else {
            Array.get(0, stream#gpuBuffer).destroy();
            Array.put(createStreamBuffer(gpu, stream#label, stream#usage, capacity), 0, stream#gpuBuffer);
            Array.put(capacity, 0, stream#sizes)
        };
        if (bytes > 0) gpu.writeBuffer(Array.get(0, stream#gpuBuffer), Int32.toInt64(base), Array.get(0, stream#cpuBytes), 0, bytes) else ();
        Array.put(base + bytes, 1, stream#sizes);
        offset
    }
}
