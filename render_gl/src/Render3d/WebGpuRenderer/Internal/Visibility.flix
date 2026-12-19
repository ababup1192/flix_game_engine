// 色と影は視点が違うため、可視な MultiMesh の列を共有しない。
pub mod Render3d.WebGpuRenderer.Internal.Visibility {
    use Render3d.WebGpuRenderer.{Renderer, SceneTarget, StagedPass}
    use Render3d.WebGpuRenderer.Internal.State.{frameStateOf, stagingOf, storesOf}
    use Render3d.WebGpuRenderer.Internal.Buffers.{directBytes}
    use Render3d.WebGpuRenderer.Internal.HiZ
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
        compute = Compute, slots = Array[Option[Slot], Global], used = Array[Int32, Global],
        pyramids = HiZ.Cache, masked = Kernel, header = ByteBuffer, groups = Ref[List[BindGroup], Global], kernels = (Kernel, Kernel, Kernel)
    }
    pub type alias Slot = { visible = Buffer, masks = Buffer, args = Buffer, capacity = Int32 }

    pub def create(gpu: WebGpu): State \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { compute = Render3d.Internal.Compute.create(gpu), slots = Array.repeat(Global, 4, None),
          used = Array#{0} @ Global, header = directBytes(40), pyramids = Array.repeat(Global, 4, None),
          masked = depthKernel(), groups = Ref.fresh(Global, Nil),
          kernels = (kernel("mark", lazy mark(false)), kernel("prefix", lazy prefix()), kernel("scatter", lazy scatter())) }
    }

    pub def afterSubmit(state: State): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.put(0, 0, state#used);
        Ref.get(state#groups) |> List.forEach(g -> g.release());
        Ref.put(Nil, state#groups)
    }

    def destroy(slot: Slot): Unit \ IO =
        slot#visible.destroy();
        slot#masks.destroy();
        slot#args.destroy()

    pub def release(state: State): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.forEach(s -> Option.forEach(destroy, s), state#slots);
        HiZ.release(state#pyramids);
        Render3d.Internal.Compute.release(state#compute)
    }

    def allocate(gpu: WebGpu, n: Int32): Slot \ IO =
        let storage = BufferUsage.STORAGE;
        let bytes = Int32.toInt64(n * Render3dWgsl.instanceBytes());
        { capacity = n,
          visible = gpu.createBuffer("fge visible", bytes, Int32.bitwiseOr(storage, Int32.bitwiseOr(BufferUsage.COPY_SRC, BufferUsage.VERTEX))),
          masks = gpu.createBuffer("fge masks", Int32.toInt64(((n + 31) / 32) * 8), storage),
          args = gpu.createBuffer("fge indirect", 40i64, Int32.bitwiseOr(storage, Int32.bitwiseOr(BufferUsage.INDIRECT, Int32.bitwiseOr(BufferUsage.COPY_SRC, BufferUsage.COPY_DST)))) }

    // mark と scatter は 32 体で 1 workgroup。WebGPU の 1 次元の上限を超えたら通常描画を使う。
    def maxInstances(): Int32 = 32 * 65535

    pub def supportsCount(n: Int32): Bool = n >= 1024 and n <= maxInstances()

    def take(state: State, input: Buffer, count: Int32): Slot \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let i = Array.get(0, state#used);
        Array.put(i + 1, 0, state#used);
        match Array.get(i, state#slots) {
            case Some(slot) if slot#capacity >= count => slot
            case old =>
                let n = match old {
                    case None => count
                    case Some(slot) =>
                        // 入力は storage の上限を検査済み。倍増で出力だけが上限を超えるのを防ぐ。
                        let available = input.size() / Int32.toInt64(Render3dWgsl.instanceBytes());
                        let limit = Int64.clampToInt32(min = count, max = maxInstances(), available);
                        destroy(slot);
                        Int32.min(limit, Int32.max(2 * slot#capacity, count))
                };
                let made = allocate(state#compute#gpu, n);
                Array.put(Some(made), i, state#slots);
                made
        }
    }

    /// 引数の先頭 5 語は drawIndexedIndirect。残りは元の先頭・体数・32 体ずつのブロック数・遠景用インデックスの数。
    /// firstInstance は常に 0。indirect-first-instance の無い device でも同じ道を通す。
    pub def compact(state: State, encoder: CommandEncoder, camera: Buffer, input: Buffer, first: Int32, n: Int32, indices: Int32): Slot \ IO =
        compactWith(state, encoder, camera, input, first, n, indices, 0, None, 0.0f32)

    pub def compactWith(state: State, encoder: CommandEncoder, camera: Buffer, input: Buffer, first: Int32, n: Int32, indices: Int32, lodCount: Int32, depth: Option[Buffer], localHalf: Float32): Slot \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let slot = take(state, input, n);
        let blocks = (n + 31) / 32;
        let data = state#header;
        discard data.putInt(0, indices).putInt(4, 0).putInt(8, 0).putInt(12, 0).putInt(16, 0).putInt(20, first).putInt(24, n).putInt(28, blocks).putInt(32, lodCount);
        let c = state#compute;
        discard data.putFloat(36, localHalf);
        c#gpu.writeBuffer(slot#args, 0i64, data, 0, 40);
        let (a, b, d) = state#kernels;
        let buffers = camera :: input :: slot#masks :: slot#visible :: slot#args :: Nil;
        let group = Render3d.Internal.Compute.bindGroupOf(c, a, buffers);
        let (test, maskGroup) = match depth {
            case None => (a, group)
            case Some(z) =>
                let g = Render3d.Internal.Compute.bindGroupOf(c, state#masked, buffers ::: (z :: Nil));
                Ref.put(g :: Ref.get(state#groups), state#groups);
                (state#masked, g)
        };
        Ref.put(group :: Ref.get(state#groups), state#groups);
        let pass = Render3d.Internal.Compute.beginPass(encoder, "fge MultiMesh cull", None);
        Render3d.Internal.Compute.dispatch(c, pass, test, maskGroup, blocks);
        Render3d.Internal.Compute.dispatch(c, pass, b, group, 1);
        Render3d.Internal.Compute.dispatch(c, pass, d, group, blocks);
        pass.end();
        slot
    }

    // WhyNot: 全体が見えている時はコピーの分だけ損をする。16 点の標本は経路の選択だけに使い、可視判定は GPU で全件行う。
    pub def worthCompacting(data: ByteBuffer, frustum: Frustum.Frustum, first: Int32, n: Int32, i: Int32, outside: Int32): Bool \ IO =
        if (outside >= 6) true
        else if (i >= 16) false
        else {
            let base = (first + ((2 * i + 1) * n) / 32) * Render3dWgsl.instanceBytes();
            let pos = Vec3.v3(Float32.toFloat64(data.getFloat(base + 48)), Float32.toFloat64(data.getFloat(base + 52)), Float32.toFloat64(data.getFloat(base + 56)));
            worthCompacting(data, frustum, first, n, i + 1, outside + (if (Frustum.containsPoint(frustum, pos)) 0 else 1))
        }

    def eligible(staged: StagedPass, row: Int32, meshes: Map[Int32, Render3d.WebGpuRows.MeshBuffers]): Option[Render3d.WebGpuRows.MeshBuffers] \ IO =
        let list = staged#list;
        let n = countAt(list, row);
        // 通常の配置は CPU で視野判定済み。深度ピラミッドを作る費用に見合う大きな行だけを対象にする。
        let minimum = if (firstInstanceAt(list, row) < staged#firstMulti) 24000000i64 else 3000000i64;
        if (not supportsCount(n)) None
        else if (Option.exists(m -> m#blend or Option.nonEmpty(m#worldPositionOffset), materialAt(list, row))) None
        else Map.get(meshAt(list, row), meshes) |> Option.filter(mesh ->
            mesh#indexCount > 0 and Option.isEmpty(mesh#skinAt) and Int32.toInt64(n) * Int32.toInt64(mesh#vertexCount) >= minimum)

    def firstCandidate(staged: StagedPass, row: Int32, end: Int32, meshes: Map[Int32, Render3d.WebGpuRows.MeshBuffers]): Int32 \ IO =
        if (row >= end) -1
        else match eligible(staged, row, meshes) {
            case Some(_) => row
            case None => firstCandidate(staged, row + 1, end, meshes)
        }

    // WhyNot: 前フレームの深度は、移動・カメラ切り替えで手前の物まで隠す。先に描く物がないときは分割しない。
    pub def splitAt(r: Renderer, target: SceneTarget, staged: StagedPass, onto: Render3d.WebGpuRenderer.PassTarget): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let frame = frameStateOf(r);
        let state = frame#visibility;
        let limits = state#compute#gpu.limits();
        let full = (0, 0, target#width, target#height);
        if (target#samples != 1 or onto#viewport != full or onto#scissor != full or
            Array.get(0, state#used) >= Array.length(state#slots) or limits.maxStorageBuffersPerShaderStage() < 5 or
            HiZ.bytes(target#width, target#height) > limits.maxStorageBufferBindingSize() or
            Array.get(0, frame#instances).size() > limits.maxStorageBufferBindingSize()) -1
        else {
            let end = firstBillboardRowOf(staged#list);
            let meshes = Ref.get(storesOf(r)#meshStore);
            let row = firstCandidate(staged, 0, end, meshes);
            // WhyNot: 先頭の MultiMesh を深度のためにそのまま描くと、視野判定と LOD が外れる。
            if (row != 0 or not List.isEmpty(staged#carried)) row
            else if (firstInstanceAt(staged#list, 0) >= staged#firstMulti) -1
            else firstCandidate(staged, 1, end, meshes)
        }
    }

    pub def prepare(r: Renderer, encoder: Unit -> CommandEncoder \ IO, target: SceneTarget, staged: StagedPass,
                    split: Int32, onto: Render3d.WebGpuRenderer.PassTarget): Map[Int32, Slot] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let state = frameStateOf(r)#visibility;
        let input = Array.get(0, frameStateOf(r)#instances);
        let limits = state#compute#gpu.limits();
        if (input.size() > limits.maxStorageBufferBindingSize() or limits.maxStorageBuffersPerShaderStage() < 4) Map.empty()
        else {
            let data = Array.get(0, stagingOf(r)#cpuInstances);
            let meshes = Ref.get(storesOf(r)#meshStore);
            let list = staged#list;
            let frustum = staged#frustum;
            let depth = if (split < 0) None else Some(HiZ.build(state#compute, state#pyramids, Array.get(0, state#used), state#groups,
                                                               encoder(), onto#depth, target#width, target#height));
            collect(state, Int32.max(0, split), firstBillboardRowOf(list), Map.empty(), row -> {
                let n = countAt(list, row);
                let first = firstInstanceAt(list, row);
                match eligible(staged, row, meshes) {
                    case Some(mesh) if first < staged#firstMulti =>
                        // WhyNot: 通常の配置は CPU で視野を判定済み。手前の深度が無い時にもう一度判定しない。
                        if (split < 0) None else {
                            let bounds = Mesh3d.bounds(Render3d.SceneList.headAt(list, row)#fields#mesh);
                            let extent = (v: Vec3.Vec3) -> Float64.max(Float64.abs(v#x), Float64.max(Float64.abs(v#y), Float64.abs(v#z)));
                            let half = RenderUtil.f32(Float64.max(extent(bounds#min), extent(bounds#max)));
                            Some(compactWith(state, encoder(), target#camera, input, staged#instanceBase + first, n, mesh#indexCount, 0, depth, half))
                        }
                    case Some(mesh) =>
                        if (split >= 0 or mesh#lodCount > 0 or worthCompacting(data, frustum, first, n, 0, 0))
                            Some(compactWith(state, encoder(), target#camera, input, staged#instanceBase + first, n, mesh#indexCount, mesh#lodCount, depth, 0.0f32))
                        else None
                    case None => None
                }
            })
        }
    }

    pub def collect(state: State, row: Int32, end: Int32, jobs: Map[Int32, Slot], jobAt: Int32 -> Option[Slot] \ IO): Map[Int32, Slot] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (row >= end or Array.get(0, state#used) >= Array.length(state#slots)) jobs
        else {
            let next = match jobAt(row) {
                case Some(slot) => Map.insert(row, slot, jobs)
                case None => jobs
            };
            collect(state, row + 1, end, next, jobAt)
        }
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

    def depthKernel(): Kernel =
        let base = kernel("Hi-Z mark", lazy (HiZ.testSource() ::: mark(true)));
        { bindings = base#bindings ::: (Access.ReadOnly :: Nil) | base }

    // WhyNot: 同じ列の近景と遠景を別に描くと同じ深度で順が変わる。全て小さいときだけ行単位で LOD を選ぶ。
    def mark(depth: Bool): List[String] =
        let hidden = if (depth) " || occluded(center, r)" else "";
        "var<workgroup> detailed: atomic<u32>;" ::
        "var<workgroup> bits: atomic<u32>;" ::
        "@compute @workgroup_size(32)" ::
        "fn cs_main(@builtin(global_invocation_id) id: vec3u, @builtin(local_invocation_index) lane: u32) {" ::
        "  if (id.x < args[6]) {" ::
        "    let i = args[5] + id.x;" ::
        "    var extent = bitcast<f32>(src[i].rows[6].w);" ::
        "    if (args[9] != 0u) {" ::
        "      let scale = abs(bitcast<vec4f>(src[i].rows[0])) + abs(bitcast<vec4f>(src[i].rows[1])) + abs(bitcast<vec4f>(src[i].rows[2]));" ::
        "      let origin = bitcast<vec4f>(src[i].rows[3]);" ::
        "      let margin = dot(abs(origin.xyz), vec3f(0.00001));" ::
        "      let radius = bitcast<f32>(args[9]) * max(scale.x, max(scale.y, scale.z)) * 1.0001 + margin;" ::
        "      extent = select(0.0, radius, scale.w == 0.0 && origin.w == 1.0);" ::
        "    }" ::
        "    let center = cam.proj * (cam.view * bitcast<vec4f>(src[i].rows[3]));" ::
        "    let r = (abs(cam.view[0]) + abs(cam.view[1]) + abs(cam.view[2])) * extent;" ::
        "    let span = abs(cam.proj[0]) * r.x + abs(cam.proj[1]) * r.y + abs(cam.proj[2]) * r.z + abs(cam.proj[3]) * r.w;" ::
        "    let outside = any(abs(center.xyz) > center.www + span.xyz + span.www + vec3f(0.001));" ::
        ("    if (!(extent > 0.0 && (outside" + hidden + "))) {") ::
        "      atomicOr(&bits, 1u << lane);" ::
        "      let diameter = max(span.x, span.y) + span.w;" ::
        "      if (args[8] > 0u && !(extent > 0.0 && diameter < 0.04 * (center.w - span.w))) { atomicStore(&detailed, 1u); }" ::
        "    }" ::
        "  }" ::
        "  workgroupBarrier();" ::
        "  if (lane == 0u) { masks[id.x / 32u] = vec2u(atomicLoad(&bits), atomicLoad(&detailed)); }" ::
        "}" :: Nil

    // WhyNot: atomicAdd だけで出力先を決めると同じ深度での前後が入れ替わる。32 体のマスクの順位を使い並びを保つ。
    def prefix(): List[String] =
        Render3d.Internal.Kernels.scan64() ::: (
        "var<workgroup> fullDetail: atomic<u32>;" ::
        "@compute @workgroup_size(64)" ::
        "fn cs_main(@builtin(local_invocation_index) lane: u32) {" ::
        "  let width = (args[7] + 63u) / 64u;" ::
        "  let start = width * lane;" ::
        "  let stop = min(start + width, args[7]);" ::
        "  var sum = 0u;" ::
        "  var detail = 0u;" ::
        "  for (var i = start; i < stop; i++) { sum += countOneBits(masks[i].x); detail |= masks[i].y; }" ::
        "  if (detail != 0u) { atomicStore(&fullDetail, 1u); }" ::
        "  workgroupBarrier();" ::
        "  if (lane == 0u && args[8] > 0u && atomicLoad(&fullDetail) == 0u) {" ::
        "    args[2] = args[0]; args[0] = args[8];" ::
        "  }" ::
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
