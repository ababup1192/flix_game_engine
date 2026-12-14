pub mod Render3d.WebGpuRenderer.Internal.HiZ {
    import fge.webgpu.BindGroup
    import fge.webgpu.BindGroupDesc
    import fge.webgpu.Buffer
    import fge.webgpu.BufferUsage
    import fge.webgpu.CommandEncoder
    import fge.webgpu.TextureView
    use Render3d.Internal.Compute.{Compute, Kernel, Access}

    pub type alias Cache = Array[Option[Buffer], Static]

    pub def release(cache: Cache): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.forEach(slot -> Option.forEach(b -> b.destroy(), slot), cache)
    }

    pub def bytes(width: Int32, height: Int32): Int64 =
        (Int32.toInt64((width + 31) / 32) * Int32.toInt64((height + 31) / 32) * 65i64 + 2i64) * 4i64

    // WhyNot: 同じ submit の前のカメラが使った buffer を resize しない。可視配列の先頭スロットに寿命を合わせる。
    def reserve(c: Compute, cache: Cache, i: Int32, size: Int64): Buffer \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let oldSlot = Array.get(i, cache);
        let capacity = match oldSlot { case Some(b) => b.size() case None => 0i64 };
        match oldSlot {
            case Some(b) if capacity >= size => b
            case old =>
                Option.forEach(b -> b.destroy(), old);
                let b = c#gpu.createBuffer("fge Hi-Z", size, BufferUsage.STORAGE);
                Array.put(Some(b), i, cache);
                b
        }
    }

    pub def build(c: Compute, cache: Cache, i: Int32, groups: Ref[List[BindGroup], Static], encoder: CommandEncoder, depth: TextureView, width: Int32, height: Int32): Buffer \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let k: Kernel = { name = "fge Hi-Z", bindings = Access.DepthTexture :: Access.ReadWrite :: Nil, source = lazy String.unlines(reduceDepth()) };
        let buffer = reserve(c, cache, i, bytes(width, height));
        let built = Render3d.Internal.Compute.pipelineOf(c, k);
        let desc = new BindGroupDesc(k#name, built#layout);
        discard desc.textureView(0, depth).buffer(1, buffer, 0i64, buffer.size());
        let group = c#gpu.createBindGroup(desc);
        Ref.put(group :: Ref.get(groups), groups);
        let pass = Render3d.Internal.Compute.beginPass(encoder, k#name, None);
        pass.setPipeline(built#pipeline);
        pass.setBindGroup(0, group);
        pass.dispatchWorkgroups((width + 31) / 32, (height + 31) / 32, 1);
        pass.end();
        buffer
    }

    // WhyNot: 手前の深度だけで隠すと隙間の奥が欠ける。4×4 と 32×32 の各タイルで最も遠い値を残す。
    def reduceDepth(): List[String] =
        "@group(0) @binding(0) var z: texture_depth_2d;" ::
        "@group(0) @binding(1) var<storage, read_write> pyramid: array<u32>;" ::
        "var<workgroup> farthest: atomic<u32>;" ::
        "@compute @workgroup_size(8, 8)" ::
        "fn cs_main(@builtin(global_invocation_id) id: vec3u, @builtin(local_invocation_index) lane: u32, @builtin(workgroup_id) g: vec3u) {" ::
        "  let size = textureDimensions(z);" ::
        "  let groups = (size + 31u) / 32u;" ::
        "  let cell = g.y * groups.x + g.x;" ::
        "  var d = 0.0;" ::
        "  for (var y = 0u; y < 4u; y++) {" ::
        "    for (var x = 0u; x < 4u; x++) {" ::
        "      let pos = id.xy * 4u + vec2u(x, y);" ::
        "      if (all(pos < size)) { d = max(d, textureLoad(z, pos, 0)); }" ::
        "    }" ::
        "  }" ::
        "  pyramid[2u + cell * 65u + 1u + lane] = bitcast<u32>(d);" ::
        "  atomicMax(&farthest, bitcast<u32>(d));" ::
        "  workgroupBarrier();" ::
        "  if (lane == 0u) {" ::
        "    pyramid[2u + cell * 65u] = atomicLoad(&farthest);" ::
        "    if (cell == 0u) { pyramid[0] = size.x; pyramid[1] = size.y; }" ::
        "  }" ::
        "}" :: Nil

    // WhyNot: 中心だけで隠さない。投影した箱の全域に 1px 足し、近クリップ面をまたぐもの・大きいものは残す。
    pub def testSource(): List[String] =
        "@group(0) @binding(5) var<storage, read> pyramid: array<u32>;" ::
        "fn occluded(center: vec4f, r: vec4f) -> bool {" ::
        "  var lo = vec2f(1.0);" ::
        "  var hi = vec2f(-1.0);" ::
        "  var front = 1.0;" ::
        "  for (var i = 0u; i < 8u; i++) {" ::
        "    let signXYZ = select(vec3f(-1.0), vec3f(1.0), (vec3u(i) & vec3u(1u, 2u, 4u)) != vec3u(0u));" ::
        "    let p = center + cam.proj * vec4f(signXYZ * r.xyz, 0.0);" ::
        "    if (p.w <= 0.001 || p.z <= -p.w) { return false; }" ::
        "    let ndc = p.xyz / p.w;" ::
        "    lo = min(lo, ndc.xy);" ::
        "    hi = max(hi, ndc.xy);" ::
        "    front = min(front, ndc.z * 0.5 + 0.5);" ::
        "  }" ::
        "  let size = vec2u(pyramid[0], pyramid[1]);" ::
        "  let edge = vec2f(size - 1u);" ::
        "  let a = vec2u(clamp((vec2f(lo.x, -hi.y) * 0.5 + 0.5) * vec2f(size) - 1.0, vec2f(0.0), edge));" ::
        "  let b = vec2u(clamp((vec2f(hi.x, -lo.y) * 0.5 + 0.5) * vec2f(size) + 1.0, vec2f(0.0), edge));" ::
        "  if (any(a > b) || any(b - a > vec2u(128u))) { return false; }" ::
        "  let step = select(4u, 32u, any(b - a > vec2u(16u)));" ::
        "  for (var y = a.y / step; y <= b.y / step; y++) {" ::
        "    for (var x = a.x / step; x <= b.x / step; x++) {" ::
        "      let tile = vec2u(x, y) * step / 32u;" ::
        "      let cell = tile.y * ((size.x + 31u) / 32u) + tile.x;" ::
        "      let offset = select(0u, 1u + (y % 8u) * 8u + x % 8u, step == 4u);" ::
        "      if (!(front > bitcast<f32>(pyramid[2u + cell * 65u + offset]) + 0.00002)) { return false; }" ::
        "    }" ::
        "  }" ::
        "  return true;" ::
        "}" :: Nil
}
