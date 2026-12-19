// Render3d.Batch — 3D の描き手（Render3d）の、同じ形・同じ材質の物を 1 回の instanced draw へまとめる所。GL を呼ばずに決まる。約束は Render3d.flix の頭。
// tint・emissionIntensity・world・姿勢は 1 体ごとの値（Render3d.InstanceValues）なので、batch を分けない。
mod Render3d.Batch {
    import java.lang.Object
    import java.util.HashMap
    import java.util.Objects
    use Render3d.{DrawMode, MeshDraw}
    use Render3d.ProgramKey.{ProgramKind}

    pub def isSkinned(d: MeshDraw): Bool = Option.nonEmpty(d#pose)

    /// 答え合わせの見本の batch（描く物を列で持つ形・batchOf と shapeBatches が返す）。head = 頭の物・draws = 描く物（間引いた物を除く・来た順）・count = 描く物の数。
    pub type alias PlannedBatch = { head = MeshDraw, draws = List[MeshDraw], count = Int32 }

    /// 1 体ごとの値の番号を振る前の batch。描く物は prepare の描く物の配列（Render3d.ScenePlan の members）の [start, start + count)（来た順）。
    /// head = 頭の物（間引いた物のこともある。形と lightmap を読む）・count = 描く物の数（0 なら、形と絵を今のコマで使った物として数えるだけ）。
    // WhyNot: 描く物を batch ごとの列で持たない — 物ごとに列の節を作り、番号を振る所で列を辿り直す代金が物の数だけ 1 コマに乗る。
    pub type alias SpanBatch = { head = MeshDraw, start = Int32, count = Int32 }

    /// 1 体ごとの値の番号を振った batch。first = 頭の物の番号。
    pub type alias MeshBatch = { head = MeshDraw, count = Int32, first = Int32 }

    /// 材質のある物の batch（backend が使えると答えた材質だけ）。handle = backend の材質の表の番号（Render3d.ScenePlan.MaterialRequest の聞いた並び）・order = backend が返す材質の順の番号（描く順と、前の batch と同じ材質かを決める）・
    /// kind = プログラムの版・material = 頭の物の材質。emissionIntensity だけは 1 体ごとに描く物の材質から読む。
    // WhyNot: backend の材質の控え（GL のプログラムと uniform の番号）を持たない — 計画が GL を知ることになり、WebGPU の backend が同じ計画を使えない。
    pub enum MaterialBatch[b] {
        case MaterialBatch(Int32, Int32, ProgramKind, Scene3d.MaterialFields, b)
    }

    pub def makeMaterialBatch(handle: Int32, order: Int32, kind: ProgramKind, material: Scene3d.MaterialFields, batch: b): MaterialBatch[b] =
        MaterialBatch.MaterialBatch(handle, order, kind, material, batch)

    pub def handleOfMaterialBatch(d: MaterialBatch[b]): Int32 =
        let MaterialBatch.MaterialBatch(handle, _, _, _, _) = d;
        handle

    pub def orderOfMaterialBatch(d: MaterialBatch[b]): Int32 =
        let MaterialBatch.MaterialBatch(_, order, _, _, _) = d;
        order

    pub def kindOfMaterialBatch(d: MaterialBatch[b]): ProgramKind =
        let MaterialBatch.MaterialBatch(_, _, kind, _, _) = d;
        kind

    pub def materialOfMaterialBatch(d: MaterialBatch[b]): Scene3d.MaterialFields =
        let MaterialBatch.MaterialBatch(_, _, _, material, _) = d;
        material

    pub def batchOfMaterialBatch(d: MaterialBatch[b]): b =
        let MaterialBatch.MaterialBatch(_, _, _, _, batch) = d;
        batch


    /// 同じ形の中で、同じ batch へ入れてよい物の鍵。Shape = 材質の無い物（骨つきか）・Surface = 材質のある物。
    /// 材質の絵の名前は鍵に入れない（読むのに材質の木を辿るので、同じ鍵の中を絵の名前の並びで分ける）。
    pub enum BatchKey with Eq, Order {
        case Shape(Bool)
        case Surface(SurfaceKey)
    }

    /// プログラムの版（kindBits）・木の鍵（MaterialFields#shaderHash）・wrap が Clamp か・cutout の境の α（Scene3d.Backend.cutoutUniformOf）・params・法線マップの (絵の名前, 強さ, 深さ)・mip のレベルの数の上限・
    /// 風の値（Scene3d.Internal.Wind.uniformOf）と法線マップの流れの鍵（Scene3d.Internal.NormalLayers.keyOf。時刻を含まない）。
    // WhyNot: 同じ shaderHash の木を比べて確かめない — 比べるのは物の数だけ木を辿る手間で、batch の分だけ材質の解決を減らした意味が消える。64 ビットの鍵の衝突は、batch の頭の木で描く絵の誤りになるだけで止まらない。
    pub type alias SurfaceKey = (Int32, Int64, Bool, Float64, Map[String, Float64], Option[(String, Float64, Float64)], Int32, (Vector[Float64], List[Float64], (Float64, Float64), Option[Float64]))

    /// 置いた物 d の鍵（batch にしない物は None）。surface = 描く材質とプログラムの版（無ければ頂点の色で描く）。
    /// DrawMode.OneByOne は全部の物を batch にしない。
    // WhyNot: 半透明を batch にしない — 物ごとに遠い順に描く。lightmap つきは物ごとに絵が違う。
    pub def batchKeyOf(mode: DrawMode, d: MeshDraw, surface: Option[(Scene3d.MaterialFields, ProgramKind)]): Option[BatchKey] =
        match surface {
            case _ if mode == DrawMode.OneByOne              => None
            case None                                        => Some(BatchKey.Shape(isSkinned(d)))
            case Some((m, kind)) if m#blend or Render3d.ProgramKey.lightmapOfKind(kind) => None
            case Some((m, kind))                             =>
                Some(BatchKey.Surface((kindBits(kind), force m#shaderHash, m#wrap == Scene3d.Wrap.Clamp, Scene3d.Backend.cutoutUniformOf(m), m#params,
                                       m#normalMap |> Option.map(n -> (n#texture, n#strength, m#heightDepth)), m#maxMipLevels,
                                       (Scene3d.Internal.Wind.uniformOf(m), Scene3d.Internal.NormalLayers.keyOf(m), Scene3d.Backend.clearcoatUniformOf(m), m#bumpField |> Option.map(bf -> bf#strength)))))
        }

    /// 鍵に入るプログラムの版（lightmap と blend は batch にしないので入らない）。
    def kindBits(kind: ProgramKind): Int32 =
        let bit = (on, value) -> if (on) value else 0;
        bit(Render3d.ProgramKey.skinnedOfKind(kind), 1) + bit(Render3d.ProgramKey.uvOfKind(kind), 2) + bit(Render3d.ProgramKey.normalMapOfKind(kind), 4) + bit(Render3d.ProgramKey.doubleSidedOfKind(kind), 8) + bit(Render3d.ProgramKey.coverageOfKind(kind), 16) + bit(Render3d.ProgramKey.metallicRoughnessOfKind(kind), 32) + bit(Render3d.ProgramKey.materialOcclusionOfKind(kind), 64) + bit(Render3d.ProgramKey.windOfKind(kind), 128) + bit(Render3d.ProgramKey.normalLayersOfKind(kind), 256) + bit(Render3d.ProgramKey.opaqueCopyOfKind(kind), 512) + bit(Render3d.ProgramKey.screenReflectionsOfKind(kind), 1024) + bit(Render3d.ProgramKey.transmissionFresnelOfKind(kind), 2048) + bit(Render3d.ProgramKey.vertexTintOfKind(kind), 4096) + bit(Render3d.ProgramKey.variantOfKind(kind)#bakedShadows, 8192) + bit(Render3d.ProgramKey.clearcoatOfKind(kind), 16384) + bit(Render3d.ProgramKey.thinSheetOfKind(kind), 65536) + bit(Render3d.ProgramKey.bumpFieldOfKind(kind), 32768)

    // ── 答え合わせの見本（groupInOrder・groupByTextures・batchOf・shapeBatches）──
    // WhyNot: 計画の本番（Render3d.ScenePlan.groupWith）から呼ばない・消さない — 本番は材質の値ごとの控えと配列で同じ並びを作り、
    //   この素直な形は「同じ入力で同じ候補の並びになるか」を確かめる答え合わせの相手（TestRender3dBatch・TestSceneList）として残す。

    /// xs を同じ bucketOf の字で同じ keyOf の物ごとにまとめる。keyOf が None の物は 1 体の batch。batch の中は来た順・batch どうしは頭の物が来た順。bucketOf = 形の鍵の字。
    pub def groupInOrder(bucketOf: a -> String, keyOf: a -> Option[k], xs: List[a]): List[List[a]] \ IO with Order[k] = unsafe { Read[Global], Write[Global] } as IO {
        let buckets: HashMap[String, Object] = new HashMap();
        let cells = xs |> List.foldLeft((order, x) -> match keyOf(x) {
            case None      => Ref.fresh(Global, x :: Nil) :: order
            case Some(key) => addToCell(bucketIn(buckets, bucketOf(x)), key, x, order)
        }, Nil);
        cells |> List.foldLeft((groups, cell) -> List.reverse(Ref.get(cell)) :: groups, Nil)
    }

    /// 字 name の鍵の表（無ければ空の表を置いて返す）。
    def bucketIn(buckets: HashMap[String, Object], name: String): Ref[Map[k, Ref[List[a], Global]], Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let found = buckets.get(name);
        if (Objects.isNull(found)) {
            let made: Ref[Map[k, Ref[List[a], Global]], Global] = Ref.fresh(Global, Map.empty());
            discard buckets.put(name, unchecked_cast(made as Object));
            made
        } else unchecked_cast(found as Ref[Map[k, Ref[List[a], Global]], Global])
    }

    /// x を held の key の batch へ足す。新しい batch なら order の頭へ足した並びを返す。
    def addToCell(held: Ref[Map[k, Ref[List[a], Global]], Global], key: k, x: a, order: List[Ref[List[a], Global]]): List[Ref[List[a], Global]] \ IO with Order[k] = unsafe { Read[Global], Write[Global] } as IO {
        match Map.get(key, Ref.get(held)) {
            case Some(cell) =>
                Ref.put(x :: Ref.get(cell), cell);
                order
            case None =>
                let cell = Ref.fresh(Global, x :: Nil);
                Ref.put(Map.insert(key, cell, Ref.get(held)), held);
                cell :: order
        }
    }

    /// 同じ鍵の xs を、材質の絵の名前の並びが同じ物ごとにまとめる（材質の無い物は 1 つの batch）。材質の木が同じ 1 つの値なら木を辿らない。
    pub def groupByTextures(materialOf: a -> Option[Scene3d.MaterialFields], xs: List[a]): List[List[a]] \ IO =
        match xs {
            case Nil      => Nil
            case _ :: Nil => xs :: Nil
            case x :: _   =>
                let first = materialOf(x);
                if (List.forAll(y -> hasSameTree(first, materialOf(y)), xs)) xs :: Nil
                else groupInOrder(_ -> "", y -> Some(textureNamesOf(materialOf(y))), xs)
        }

    def hasSameTree(a: Option[Scene3d.MaterialFields], b: Option[Scene3d.MaterialFields]): Bool = match (a, b) {
        case (Some(x), Some(y)) =>
            ShaderGen.isSameSpec(x#spec, y#spec) and ShaderGen.isSameEmission(x#emission, y#emission)
                and ShaderGen.isSameEmission(x#metallicRoughnessShade, y#metallicRoughnessShade)
        case (None, None)       => true
        case _                  => false
    }

    def textureNamesOf(material: Option[Scene3d.MaterialFields]): List[String] =
        material |> Option.toList |> List.flatMap(m -> Scene3d.Backend.materialTexReadsOf(m) |> List.map(fst))

    /// members（来た順）の batch。間引いた物は描かない。
    pub def batchOf(head: MeshDraw, members: List[MeshDraw]): PlannedBatch =
        let visible = List.filter(d -> not d#culled, members);
        { head = head, draws = visible, count = List.length(visible) }

    /// 材質の無い物の batch（形と骨つきかで分ける）。
    pub def shapeBatches(mode: DrawMode, draws: List[MeshDraw]): List[PlannedBatch] \ IO =
        groupInOrder(d -> Mesh3d.contentHash(d#fields#mesh), d -> batchKeyOf(mode, d, None), draws)
            |> List.filterMap(members -> List.head(members) |> Option.map(head -> batchOf(head, members)))
}
