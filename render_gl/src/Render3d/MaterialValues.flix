// Render3d.MaterialValues — 不透明の材質の行の draw ごとの値（Render3d.SceneList の values）と絵の組（reads）を計画の側で書く所。
// 値の並びは材質ごとに 2 つの区画: 頭の drawValueFloats() 個 = 物ごとの値（Render3dWgsl の R3dDraw: cutout・法線マップの強さ・法線マップの段の数・lightmap の段の数・
// lightmap の色空間（sRGB なら 1）・lightmap の強さ・バンプの強さ・高さマップの深さ・lightmap の atlas の矩形（x・y・幅・高さ。R3dDraw の vec4 の 16 バイトそろえ）・
// 風の版だけ 12〜19 番に Scene3d.Internal.Wind.uniformOf の 8 つ（頂点シェーダーの uWindWave・uWindShape）・
// 流れる法線マップの版だけ 20〜27 番に Scene3d.Internal.NormalLayers.uniformOf の 8 つ（frag の uNormalLayerOffsets・uNormalLayerParams））、
// 続く区画 = ShaderGen.Wgsl.compile3d の slots の並び（uTime・uTexLevelsN・uParamN）。どちらの区画の頭も valueAlign() 個（256 バイト）の倍数の位置。
// 絵の組は 1 つ readStride() 個: 0 = 絵の表の番号（Render3d.TextureTable3d。無い絵・上下を返して読む全体の登録の絵は -1）・1 = 補間（0 Nearest・1 Linear）・2 = 読み方（0 Repeat・1 Clamp）。
// 並びは材質の絵（ShaderDoc.materialTexReads を上限で切った物）→ 法線マップ（法線マップの版だけ）→ lightmap（lightmap の版だけ・Clamp と段つきの Linear で読む）。
// lightmap の行は 1 行 1 体（Render3d.Batch が lightmap つきを batch にしない）で、値と絵の組は行の頭の物の lightmap。
// WhyNot: 区画を 256 バイトにそろえずに詰めない — WebGPU は uniform の binding を 256 バイト（core の minUniformBufferOffsetAlignment の上限）の倍数の位置でしか付けられない（2D の面の values と同じ・12.22）。
// WhyNot: 値の並びを backend が材質の program を組んだ時に決めない — 計画が backend に聞かずに書け、GL と WebGPU が同じ値を読む（並びは ShaderGen が決め、ここは同じ数え方で写す）。
mod Render3d.MaterialValues {
    use Render3d.{TextureSource}
    use Render3d.ProgramKey.{ProgramKind}
    use Render3d.Batch.{MaterialBatch, MeshBatch}
    use Render3d.TextureTable3d

    /// 材質の値の並びの元。readCount = 読む絵の組の数（Scene3d.Backend.maxMaterialTextures() で切った後）・paramNames = uParamN の名前の並び。
    pub type alias Layout = { readCount = Int32, paramNames = List[String] }

    /// 材質の木の鍵（MaterialFields#shaderHash）→ 並びの元と、それを数えた材質の木（Render3d.MaterialCacheCheck）。
    pub type alias Layouts = {
        entries = Ref[Map[Int64, (Layout, Render3d.MaterialCacheCheck.Built)], Global],
        bindings = IdentityCache.IdentityCache, lastId = Ref[Int64, Global]
    }

    pub def freshLayouts(): Layouts \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { entries = Ref.fresh(Global, Map.empty()), bindings = IdentityCache.fresh(), lastId = Ref.fresh(Global, 0i64) }
    }

    /// 絵の名前を表の番号へ引く元。source = 場面の textures と全体の登録・gpuMip = 段を GPU に作らせる backend か（鍵の作り方）・
    /// textures = 絵の表・gen = 番号を振る時の世代。
    pub type alias Naming = { source = TextureSource, gpuMip = Bool, textures = TextureTable3d.Table, gen = Int64 }

    /// 区画の頭をそろえる個数（Float32 で 256 バイト）。
    pub def valueAlign(): Int32 = 64

    /// 物ごとの値の区画の個数。
    pub def drawValueFloats(): Int32 = valueAlign()

    /// 絵の組 1 つの個数。
    pub def readStride(): Int32 = 3

    /// 材質 m の並びの元（木の鍵ごとに 1 回だけ求める。鍵で引き当てた後は、数えた材質と同じ木かを確かめ、違えば数え直して置き換える）。
    // WhyNot: 毎コマ木から uParamN の並びを数え直さない — 材質の行は物の数だけあり、木を回すのが行の数だけ増える。
    pub def layoutOf(layouts: Layouts, m: Scene3d.MaterialFields): Layout \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let key = force m#shaderHash;
        let entries = Ref.get(layouts#entries);
        match Map.get(key, entries) {
            case Some((found, built)) if Render3d.MaterialCacheCheck.isMostRecent(built, m) => found
            case hit =>
                let (layout, built) = match hit {
                    case Some((found, previous)) => match Render3d.MaterialCacheCheck.verifyHit(previous, m) {
                        case Some(known) => (found, known)
                        case None        => (countLayout(m), Render3d.MaterialCacheCheck.makeBuilt(m))
                    }
                    case None => (countLayout(m), Render3d.MaterialCacheCheck.makeBuilt(m))
                };
                Ref.put(Map.insert(key, (layout, built), entries), layouts#entries);
                layout
        }
    }

    def countLayout(m: Scene3d.MaterialFields): Layout =
        let (spec, emission, metallicRoughness) = ShaderDoc.limitMaterialTexReads(Scene3d.Backend.maxMaterialTextures(), m#spec, m#emission, m#metallicRoughnessShade);
        { readCount = List.length(ShaderDoc.materialTexReads(spec, emission, metallicRoughness)),
          paramNames = ShaderDoc.materialParamNames(spec, emission, metallicRoughness) }

    /// layout の材質 1 つが values に取る個数（2 つの区画）。
    pub def valueSizeOf(layout: Layout): Int32 =
        drawValueFloats() + roundUp(1 + layout#readCount + List.length(layout#paramNames), valueAlign())

    /// layout と版 kind の材質 1 つが reads に取る組の数。
    pub def readCountOf(layout: Layout, kind: ProgramKind): Int32 = layout#readCount + (if (Render3d.ProgramKey.normalMapOfKind(kind)) 1 else 0) + (if (Render3d.ProgramKey.lightmapOfKind(kind)) 1 else 0)

    /// 絵の組の中の lightmap の番号（readCount = 材質の絵の数・normalMapped = 法線マップの版。並びは材質の絵 → 法線マップ → lightmap）。
    pub def lightmapReadAt(readCount: Int32, normalMapped: Bool): Int32 = readCount + (if (normalMapped) 1 else 0)

    /// lightmap lm を段の数 textureLevels の絵で読む時の段の数（GL の uniform と WebGPU の values の両方がこの数を使う）。
    pub def lightmapLevelsOf(lm: Scene3d.Lightmap, textureLevels: Int32): Int32 = Int32.min(textureLevels, lm#maxLevels)

    def roundUp(n: Int32, step: Int32): Int32 = ((n + step - 1) / step) * step

    /// 材質の batch d（並びの元 layout）の値を values の at から、絵の組を reads の readAt から書く。time = 場面の時刻（uTime）・shared = 場面の共通の値。
    pub def put(naming: Naming, layout: Layout, d: MaterialBatch[MeshBatch], time: Float64, shared: Map[String, Float64], values: Array[Float32, Global], at: Int32,
                reads: Array[Int32, Global], readAt: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let m = Render3d.Batch.materialOfMaterialBatch(d);
        let kind = Render3d.Batch.kindOfMaterialBatch(d);
        let readCount = layout#readCount;
        let wrap = if (m#wrap == Scene3d.Wrap.Clamp) 1 else 0;
        let names = Scene3d.Backend.materialTexReadsOf(m) |> List.take(readCount);
        let sg = at + drawValueFloats();
        Array.put(RenderUtil.f32(time), sg, values);
        names |> List.forEachWithIndex((k, nf) -> {
            let (name, filter) = nf;
            let levels = putRead(naming, name, Texture3d.TextureUse.MaterialTexture, (filterCodeOf(filter), wrap), reads, readAt + readStride() * k);
            Array.put(Int32.toFloat32(Scene3d.Backend.materialMipLevelsOf(m, levels)), sg + 1 + k, values)
        });
        layout#paramNames |> List.forEachWithIndex((i, name) ->
            Array.put(RenderUtil.f32(Scene3d.Backend.paramOf(name, m, shared)), sg + 1 + readCount + i, values));
        Array.put(RenderUtil.f32(Scene3d.Backend.cutoutUniformOf(m)), at, values);
        Array.put(RenderUtil.f32(m#heightDepth), at + 7, values);
        if (Render3d.ProgramKey.bumpFieldOfKind(kind)) m#bumpField |> Option.forEach(bf -> Array.put(RenderUtil.f32(bf#strength), at + 6, values)) else ();
        if (Render3d.ProgramKey.clearcoatOfKind(kind)) {
            let (cs, cr) = Scene3d.Backend.clearcoatUniformOf(m);
            Array.put(RenderUtil.f32(cs), at + 28, values);
            Array.put(RenderUtil.f32(cr), at + 29, values)
        } else ();
        if (Render3d.ProgramKey.normalLayersOfKind(kind)) Scene3d.Internal.NormalLayers.uniformOf(m, time) |> Vector.forEachWithIndex((i, v) -> Array.put(RenderUtil.f32(v), at + 20 + i, values)) else ();
        if (Render3d.ProgramKey.windOfKind(kind)) Scene3d.Internal.Wind.uniformOf(m) |> Vector.forEachWithIndex((i, v) -> Array.put(RenderUtil.f32(v), at + 12 + i, values)) else ();
        if (Render3d.ProgramKey.normalMapOfKind(kind)) m#normalMap |> Option.forEach(n -> {
            let levels = putRead(naming, n#texture, Texture3d.TextureUse.NormalMap, (1, wrap), reads, readAt + readStride() * readCount);
            Array.put(RenderUtil.f32(n#strength), at + 1, values);
            Array.put(Int32.toFloat32(levels), at + 2, values)
        }) else ();
        if (Render3d.ProgramKey.lightmapOfKind(kind)) Scene3d.Backend.lightmapOfFields(Render3d.Batch.batchOfMaterialBatch(d)#head#fields) |> Option.forEach(lm -> {
            let rect = lm#uvRect;
            let position = rect#position;
            let size = rect#size;
            let k = lightmapReadAt(readCount, Render3d.ProgramKey.normalMapOfKind(kind));
            let levels = putRead(naming, lm#texture, Texture3d.TextureUse.Lightmap(lm#colorSpace), (1, 1), reads, readAt + readStride() * k);
            Array.put(Int32.toFloat32(lightmapLevelsOf(lm, levels)), at + 3, values);
            Array.put(if (lightmapSrgbOf(naming#source, lm)) 1.0f32 else 0.0f32, at + 4, values);
            Array.put(RenderUtil.f32(lm#intensity), at + 5, values);
            Array.put(RenderUtil.f32(position#x), at + 8, values);
            Array.put(RenderUtil.f32(position#y), at + 9, values);
            Array.put(RenderUtil.f32(size#x), at + 10, values);
            Array.put(RenderUtil.f32(size#y), at + 11, values)
        }) else ()
    }

    /// lightmap lm の絵を sRGB から線形へ戻して読むか（half の絵は colorSpace を見ず戻さない。GL の uniform と WebGPU の values が同じ判定を使う）。
    pub def lightmapSrgbOf(source: TextureSource, lm: Scene3d.Lightmap): Bool \ IO =
        lm#colorSpace == Texture3d.ColorSpace.Srgb and not TextureTable3d.isHalfTexture(source, lm#texture)

    /// 絵 name の組を reads の at へ書き、段の数を返す（無い絵は番号 -1・段 1）。how = (補間, 読み方)。
    def putRead(naming: Naming, name: String, textureUse: Texture3d.TextureUse, how: (Int32, Int32), reads: Array[Int32, Global], at: Int32): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (filter, wrap) = how;
        // WhyNot: half の絵を材質の色と法線マップの読みに貼らない — 環境マップと lightmap の絵の約束で、GL と CPU の描き手は 0 で読む。
        let hdrInMaterial = textureUse != Texture3d.TextureUse.Lightmap(Texture3d.ColorSpace.Srgb) and textureUse != Texture3d.TextureUse.Lightmap(Texture3d.ColorSpace.Linear)
            and TextureTable3d.isHalfTexture(naming#source, name);
        let found = if (hdrInMaterial) None else TextureTable3d.readOf(naming#textures, naming#gen, naming#gpuMip, naming#source, name, textureUse);
        let handle = found |> Option.map(sl -> TextureTable3d.numberOf(naming#textures, naming#gen, fst(sl))) |> Option.getWithDefault(-1);
        Array.put(handle, at, reads);
        Array.put(filter, at + 1, reads);
        Array.put(wrap, at + 2, reads);
        found |> Option.map(snd) |> Option.getWithDefault(1)
    }

    def filterCodeOf(f: ShaderDoc.FilterMode): Int32 = match f {
        case ShaderDoc.FilterMode.Nearest => 0
        case ShaderDoc.FilterMode.Linear  => 1
    }
}
