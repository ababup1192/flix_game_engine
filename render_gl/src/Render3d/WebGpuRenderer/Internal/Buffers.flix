pub mod Render3d.WebGpuRenderer.Internal.Buffers {
    import fge.webgpu.Buffer
    import fge.webgpu.BufferUsage
    import fge.webgpu.WebGpu
    import java.nio.ByteBuffer
    import java.nio.ByteOrder

    /// 1 体ごとの値の buffer の始めの大きさ（体の数）。
    pub def initialInstances(): Int32 = 1024

    /// 姿勢の buffer の始めの大きさ（バイト）。
    pub def initialPoseBytes(): Int32 = 65536

    /// storage の binding の位置のそろえ（core の minStorageBufferOffsetAlignment の上限）。
    pub def storageAlignBytes(): Int32 = 256

    pub def directBytes(bytes: Int32): ByteBuffer \ IO = ByteBuffer.allocateDirect(Int32.max(4, bytes)).order(ByteOrder.LITTLE_ENDIAN)

    pub def createInstanceBuffer(gpu: WebGpu, bytes: Int32): Buffer \ IO =
        gpu.createBuffer("fge scene3d instances", Int32.toInt64(bytes), Int32.bitwiseOr(BufferUsage.STORAGE, Int32.bitwiseOr(BufferUsage.VERTEX, BufferUsage.COPY_DST)))

    pub def createPoseBuffer(gpu: WebGpu, bytes: Int32): Buffer \ IO =
        gpu.createBuffer("fge scene3d poses", Int32.toInt64(bytes), Int32.bitwiseOr(BufferUsage.STORAGE, BufferUsage.COPY_DST))

    pub def sizeOf(b: Buffer): Int32 \ IO = Int64.tryToInt32(b.size()) |> Option.getWithDefault(Int32.maxValue())
}
