// 色の pass の手前で、MultiMesh の可視な体を元の順に詰める。影の地図は元の並びを読む。
pub mod Render3d.WebGpuRenderer.Internal.Visibility {
    use Render3d.WebGpuRenderer.{Renderer, SceneTarget, StagedPass, frameStateOf, stagingOf, storesOf, directBytes}
    import fge.webgpu.Buffer
    import fge.webgpu.BufferUsage
    import fge.webgpu.BindGroup
    import fge.webgpu.CommandEncoder
    import fge.webgpu.RenderPass
    import fge.webgpu.WebGpu
    import java.nio.ByteBuffer
    use Render3d.Internal.Compute.{Compute, Kernel, Access}
    use Render3d.SceneList.{countAt, firstInstanceAt, meshAt, materialAt, firstBillboardRowOf}

    /// 1 つの submit で複数のカメラ・行を描く間、出力と引数を上書きしない。次の submit から再利用する。
    pub type alias State = {
        compute = Compute, slots = Array[Option[Slot], Static], used = Array[Int32, Static],
        header = ByteBuffer, groups = Ref[List[BindGroup], Static], kernels = (Kernel, Kernel, Kernel)
    }
    pub type alias Slot = { visible = Buffer, masks = Buffer, args = Buffer, capacity = Int32 }

    pub def create(gpu: WebGpu): State \ IO =
        { compute = Render3d.Internal.Compute.create(gpu), slots = Array.repeat(Static, 4, None),
          used = Array#{0} @ Static, header = directBytes(32), groups = Ref.fresh(Static, Nil),
          kernels = (kernel("mark", lazy mark()), kernel("prefix", lazy prefix()), kernel("scatter", lazy scatter())) }

    pub def afterSubmit(state: State): Unit \ IO =
        Array.put(0, 0, state#used);
        Ref.get(state#groups) |> List.forEach(g -> g.release());
        Ref.put(Nil, state#groups)

    def destroy(slot: Slot): Unit \ IO =
        slot#visible.destroy();
        slot#masks.destroy();
        slot#args.destroy()

    pub def release(state: State): Unit \ IO =
        Array.forEach(s -> Option.forEach(destroy, s), state#slots);
        Render3d.Internal.Compute.release(state#compute)

    def allocate(gpu: WebGpu, n: Int32): Slot \ IO =
        let storage = BufferUsage.STORAGE;
        let bytes = Int32.toInt64(n * Render3dWgsl.instanceBytes());
        { capacity = n,
          visible = gpu.createBuffer("fge visible", bytes, Int32.bitwiseOr(storage, Int32.bitwiseOr(BufferUsage.COPY_SRC, BufferUsage.VERTEX))),
          masks = gpu.createBuffer("fge masks", Int32.toInt64(((n + 31) / 32) * 8), storage),
          args = gpu.createBuffer("fge indirect", 32i64, Int32.bitwiseOr(storage, Int32.bitwiseOr(BufferUsage.INDIRECT, Int32.bitwiseOr(BufferUsage.COPY_SRC, BufferUsage.COPY_DST)))) }

    def take(state: State, count: Int32): Slot \ IO =
        let i = Array.get(0, state#used);
        Array.put(i + 1, 0, state#used);
        match Array.get(i, state#slots) {
            case Some(slot) if slot#capacity >= count => slot
            case old =>
                let n = match old {
                    case None => count
                    case Some(slot) => destroy(slot); Int32.min(65536, Int32.max(2 * slot#capacity, count))
                };
                let made = allocate(state#compute#gpu, n);
                Array.put(Some(made), i, state#slots);
                made
        }

    /// 引数の先頭 5 語は drawIndexedIndirect。残りは元の先頭・体数・32 体ずつのブロック数。
    /// firstInstance は常に 0。indirect-first-instance の無い device でも同じ道を通す。
    pub def compact(state: State, encoder: CommandEncoder, camera: Buffer, input: Buffer, first: Int32, n: Int32, indices: Int32): Slot \ IO =
        let slot = take(state, n);
        let blocks = (n + 31) / 32;
        let data = state#header;
        discard data.putInt(0, indices).putInt(4, 0).putInt(8, 0).putInt(12, 0).putInt(16, 0).putInt(20, first).putInt(24, n).putInt(28, blocks);
        let c = state#compute;
        c#gpu.writeBuffer(slot#args, 0i64, data, 0, 32);
        let (a, b, d) = state#kernels;
        let group = Render3d.Internal.Compute.bindGroupOf(c, a, camera :: input :: slot#masks :: slot#visible :: slot#args :: Nil);
        Ref.put(group :: Ref.get(state#groups), state#groups);
        let pass = Render3d.Internal.Compute.beginPass(encoder, "fge MultiMesh cull", None);
        Render3d.Internal.Compute.dispatch(c, pass, a, group, blocks);
        Render3d.Internal.Compute.dispatch(c, pass, b, group, 1);
        Render3d.Internal.Compute.dispatch(c, pass, d, group, blocks);
        pass.end();
        slot

    // WhyNot: 全体が見えている時はコピーの分だけ損をする。16 点の標本は経路の選択だけに使い、可視判定は GPU で全件行う。
    def worthCompacting(data: ByteBuffer, frustum: Frustum.Frustum, first: Int32, n: Int32, i: Int32, outside: Int32): Bool \ IO =
        if (outside >= 6) true
        else if (i >= 16) false
        else {
            let base = (first + ((2 * i + 1) * n) / 32) * Render3dWgsl.instanceBytes();
            let pos = Vec3.v3(Float32.toFloat64(data.getFloat(base + 48)), Float32.toFloat64(data.getFloat(base + 52)), Float32.toFloat64(data.getFloat(base + 56)));
            worthCompacting(data, frustum, first, n, i + 1, outside + (if (Frustum.containsPoint(frustum, pos)) 0 else 1))
        }

    pub def prepare(r: Renderer, encoder: Unit -> CommandEncoder \ IO, target: SceneTarget, staged: StagedPass): Map[Int32, Slot] \ IO =
        let state = frameStateOf(r)#visibility;
        let input = Array.get(0, frameStateOf(r)#instances);
        let limits = state#compute#gpu.limits();
        if (input.size() > limits.maxStorageBufferBindingSize() or limits.maxStorageBuffersPerShaderStage() < 4) Map.empty()
        else {
            let data = Array.get(0, stagingOf(r)#cpuInstances);
            let meshes = Ref.get(storesOf(r)#meshStore);
            let list = staged#list;
            let frustum = Scene3d.frustumOf(staged#scene);
            collect(state, 0, firstBillboardRowOf(list), Map.empty(), row -> {
                let n = countAt(list, row);
                let first = firstInstanceAt(list, row);
                if (first < staged#firstMulti or n < 1024 or n > 65536) None
                else if (Option.exists(m -> m#blend or Option.nonEmpty(m#worldPositionOffset), materialAt(list, row))) None
                else match Map.get(meshAt(list, row), meshes) {
                    // scene3d の narrow で、軽い形は 3 dispatch の費用が勝つ。頂点の総数も見る。
                    case Some(mesh) if mesh#indexCount > 0 and Int32.toInt64(n) * Int32.toInt64(mesh#vertexCount) >= 3000000i64 =>
                        if (worthCompacting(data, frustum, first, n, 0, 0))
                            Some(compact(state, encoder(), target#camera, input, staged#instanceBase + first, n, mesh#indexCount))
                        else None
                    case _ => None
                }
            })
        }

    def collect(state: State, row: Int32, end: Int32, jobs: Map[Int32, Slot], jobAt: Int32 -> Option[Slot] \ IO): Map[Int32, Slot] \ IO =
        if (row >= end or Array.get(0, state#used) >= Array.length(state#slots)) jobs
        else {
            let next = match jobAt(row) {
                case Some(slot) => Map.insert(row, slot, jobs)
                case None => jobs
            };
            collect(state, row + 1, end, next, jobAt)
        }

    pub def draw(pass: RenderPass, original: Buffer, jobs: Map[Int32, Slot], row: Int32): Bool \ IO =
        match Map.get(row, jobs) {
            case None => false
            case Some(slot) =>
                pass.setVertexBuffer(1, slot#visible, 0i64, slot#visible.size());
                pass.drawIndexedIndirect(slot#args, 0);
                pass.setVertexBuffer(1, original, 0i64, original.size());
                true
        }

    def kernel(name: String, body: Lazy[List[String]]): Kernel =
        { name = "fge visibility " + name,
          bindings = Access.Uniform :: Access.ReadOnly :: Access.ReadWrite :: Access.ReadWrite :: Access.ReadWrite :: Nil,
          source = lazy String.unlines(declarations() ::: (force body)) }

    def declarations(): List[String] =
        "struct View { view: mat4x4f, proj: mat4x4f }" ::
        "struct Instance { rows: array<vec4u, 8> }" ::
        "@group(0) @binding(0) var<uniform> cam: View;" ::
        "@group(0) @binding(1) var<storage, read> src: array<Instance>;" ::
        "@group(0) @binding(2) var<storage, read_write> masks: array<vec2u>;" ::
        "@group(0) @binding(3) var<storage, read_write> dst: array<Instance>;" ::
        "@group(0) @binding(4) var<storage, read_write> args: array<u32>;" :: Nil

    // 境界 0 は未設定。頂点シェーダーと同じ拡張をして完全に外の体だけを除く。
    def mark(): List[String] =
        "var<workgroup> bits: atomic<u32>;" ::
        "@compute @workgroup_size(32)" ::
        "fn cs_main(@builtin(global_invocation_id) id: vec3u, @builtin(local_invocation_index) lane: u32) {" ::
        "  if (id.x < args[6]) {" ::
        "    let i = args[5] + id.x;" ::
        "    let extent = bitcast<f32>(src[i].rows[6].w);" ::
        "    let center = cam.proj * (cam.view * bitcast<vec4f>(src[i].rows[3]));" ::
        "    let r = (abs(cam.view[0]) + abs(cam.view[1]) + abs(cam.view[2])) * extent;" ::
        "    let span = abs(cam.proj[0]) * r.x + abs(cam.proj[1]) * r.y + abs(cam.proj[2]) * r.z + abs(cam.proj[3]) * r.w;" ::
        "    let outside = any(abs(center.xyz) > center.www + span.xyz + span.www + vec3f(0.001));" ::
        "    if (!(extent > 0.0 && outside)) { atomicOr(&bits, 1u << lane); }" ::
        "  }" ::
        "  workgroupBarrier();" ::
        "  if (lane == 0u) { masks[id.x / 32u] = vec2u(atomicLoad(&bits), 0u); }" ::
        "}" :: Nil

    // WhyNot: atomicAdd だけで出力先を決めると同じ深度での前後が入れ替わる。32 体のマスクの順位を使い並びを保つ。
    def prefix(): List[String] =
        Render3d.Internal.Kernels.scan64() ::: (
        "@compute @workgroup_size(64)" ::
        "fn cs_main(@builtin(local_invocation_index) lane: u32) {" ::
        "  let width = (args[7] + 63u) / 64u;" ::
        "  let start = width * lane;" ::
        "  let stop = min(start + width, args[7]);" ::
        "  var sum = 0u;" ::
        "  for (var i = start; i < stop; i++) { sum += countOneBits(masks[i].x); }" ::
        "  var base = scan64(lane, sum);" ::
        "  if (lane == 63u) { args[1] = base + sum; }" ::
        "  for (var i = start; i < stop; i++) {" ::
        "    masks[i].y = base;" ::
        "    base += countOneBits(masks[i].x);" ::
        "  }" ::
        "}" :: Nil)

    def scatter(): List[String] =
        "@compute @workgroup_size(32)" ::
        "fn cs_main(@builtin(global_invocation_id) id: vec3u, @builtin(local_invocation_index) lane: u32) {" ::
        "  let block = masks[id.x / 32u];" ::
        "  let bit = 1u << lane;" ::
        "  if ((block.x & bit) != 0u) {" ::
        "    let targetIndex = block.y + countOneBits(block.x & (bit - 1u));" ::
        "    dst[targetIndex] = src[args[5] + id.x];" ::
        "  }" ::
        "}" :: Nil
}
