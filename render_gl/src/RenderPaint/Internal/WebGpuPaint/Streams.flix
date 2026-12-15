// 同じ encoder で使う instance・頂点・uniform のバッファを一緒に管理する。
pub mod RenderPaint.Internal.WebGpuPaint.Streams {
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

    /// 1 つの pass の送り方を決める。3 本の Stream（instance・頂点・values）ごとに (GPU の buffer の bytes, 今の encoder に使った bytes, 送る bytes)。
    /// 返すのは (先に submit するか, 3 本それぞれの (送った後の GPU の buffer の bytes, 送る位置の bytes))。
    /// どれかが空きに入らなければ submit して 3 本とも頭から送る（1 本だけ submit の後へ送ると、前の本が今の encoder の外で後の書き込みに上書きされる）。
    /// 頭からでも入らない本は、要る大きさか倍の大きい方へ伸ばす。
    pub def planUpload(instances: (Int32, Int32, Int32), vertices: (Int32, Int32, Int32), values: (Int32, Int32, Int32)):
            (Bool, (Int32, Int32), (Int32, Int32), (Int32, Int32)) =
        let submit = overflows(instances) or overflows(vertices) or overflows(values);
        (submit, placeIn(submit, instances), placeIn(submit, vertices), placeIn(submit, values))

    def overflows(demand: (Int32, Int32, Int32)): Bool =
        let (capacity, used, need) = demand;
        used + need > capacity

    /// 1 本の (送った後の GPU の buffer の bytes, 送る位置)。submit したら頭から・頭からでも入らなければ要る大きさか倍の大きい方。
    def placeIn(submit: Bool, demand: (Int32, Int32, Int32)): (Int32, Int32) =
        let (capacity, used, need) = demand;
        let base = if (submit) 0 else used;
        (if (base + need <= capacity) capacity else Int32.max(base + need, 2 * capacity), base)

    /// stream の (GPU の buffer の bytes, 使った bytes を align の倍数へ切り上げた物, 送る bytes)。
    pub def demandOf(stream: Stream, align: Int32, bytes: Int32): (Int32, Int32, Int32) \ IO = unsafe { Read[Global] } as IO {
        (Array.get(0, stream#sizes), (Array.get(1, stream#sizes) + align - 1) / align * align, bytes)
    }

    /// planUpload の 1 本ぶんを行う: GPU の buffer を planned の大きさに作り直し（変わる時だけ）、CPU の入れ物の頭 bytes を送る位置へ書く。返すのは送る位置。
    pub def sendPlanned(gpu: WebGpu, stream: Stream, planned: (Int32, Int32), bytes: Int32): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (capacity, base) = planned;
        if (capacity == Array.get(0, stream#sizes)) ()
        else {
            Array.get(0, stream#gpuBuffer).destroy();
            Array.put(createStreamBuffer(gpu, stream#label, stream#usage, capacity), 0, stream#gpuBuffer);
            Array.put(capacity, 0, stream#sizes)
        };
        if (bytes > 0) gpu.writeBuffer(Array.get(0, stream#gpuBuffer), Int32.toInt64(base), Array.get(0, stream#cpuBytes), 0, bytes) else ();
        Array.put(base + bytes, 1, stream#sizes);
        base
    }
}
