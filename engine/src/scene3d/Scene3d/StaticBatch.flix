// Scene3d.StaticBatch — 3D の場面（Scene3d）の部品。動かない物の集まり（Scene3d.staticGroup）の中で 1 回しか使わない形を、world を頂点へ掛けておいて 1 つの形につなぐ（static batching）。
// 2 回以上使う形は描き手の instancing（同じ形・同じ材質を 1 回の draw）のまま残す（描き手が CombineMode の sharedShapes を立てると、使う回数 × 頂点の数が小さい形は繋ぐ）。
// つなぐ単位: 材質の無い物は 1 つ（tint は頂点の色へ掛けておいて白に・uv は捨てる）・材質のある物は uv の有無・材質の値・tint・ベイクした影の鍵ごと（tint は置いた物に残す）。
// 描き手が CombineMode の vertexTints を立てると（GL）、材質のある物も tint の違いを越えて繋ぎ、単位の中の tint が違えば物ごとの線形の tint を頂点に持たせて、置いた物の tint を白にする。
// WhyNot: 絵つきの材質の tint を頂点の色へ掛けておかない — 絵つきの材質は「絵 × 頂点の色」を sRGB の値で掛けてから線形に直して tint を掛けるので、
//   掛けておくと曲線をまたいで色が変わる（測った差は画素の 1 割・8 bit で 7〜9 段）。材質の無い物は頂点の色と tint を別々に線形に直して掛けるので掛けておいても同じ。

/// 動かない物の集まりを描き手（GL・WebGPU）がつなぐための材料。CPU の描き手はつながない（同じ絵の答え合わせの相手）。ゲームは呼ばない。
pub mod Scene3d.StaticBatch {

    /// つなぐ計画の 1 つ。Single = そのまま描く物・Combine = 1 つの形につなぐ物（2 つ以上・来た順）。
    pub enum PlanEntry {
        case Single(Scene3d.Instance3d)
        case Combine(List[Scene3d.Instance3d])
    }

    /// 置いた物 1 つの鍵（keysWith）。shape = 形の中身の鍵（1 回しか使わないかを数える）・unit = つなぐ単位の鍵（つながない物は None）。
    pub type alias ItemKeys = { shape = String, unit = Option[String] }

    /// つないだ 1 つの形の頂点の数の上限（超える分は次の形へ分ける）。
    // WhyNot: 鍵 1 つを上限なしで 1 つの形にしない — 描き手は 1 つの形を 1 コマの中で作るので、大きな集まりほど 1 コマが長く止まる。
    def maxVertices(): Int32 = 8192

    /// i をつないでよいか: lightmap・骨の重み・法線マップ・風の無い物で、影を落とす物（castShadows が真）で、画素の模様で透かしていない物（ditherOpacity が 1）。
    // WhyNot: 法線マップの材質をつながない — glb のタンジェントはつなぐと捨てることになり、三角形から求め直すと軸ごとに違う scale の物でずれる。
    // WhyNot: 骨の重みのある形をつながない — 姿勢を渡せば曲がる形で、集まりに入れても姿勢を付け替えるゲームがある。
    // WhyNot: 透かしかけの物をつながない — つないだ形は 1 体なので、全部の物が同じ割合で透ける。
    // WhyNot: 影を落とさない物をつながない — つないだ形は 1 体で、影の束に入れるかを物ごとに決められない。
    // WhyNot: 風の材質の物をつながない — つないだ形の座標は world になり、Height の重みが形の原点でなく world の高さで決まる。
    pub def isCombinable(i: Scene3d.Instance3d): Bool =
        let f = Scene3d.instanceFieldsOf(i);
        Option.isEmpty(Scene3d.lightmapOf(i)) and Option.isEmpty(Scene3d.skinningOf(i)) and Option.isEmpty(Mesh3d.skinJoints(f#mesh))
            and not Scene3d.Backend.isBlendedFields(f) and not Scene3d.Internal.Instances.isDitheredFields(f) and f#castShadows
            and not (f#material |> Option.exists(m -> Scene3d.Internal.Wind.isOffset(Scene3d.materialFieldsOf(m))))
            and not (f#material |> Option.exists(m -> Option.nonEmpty(Scene3d.materialFieldsOf(m)#normalMap)))

    /// 繋ぎ方の旗（描き手が選ぶ）。vertexTints = 材質のある物を tint の違いを越えて繋ぐ（違う時は頂点ごとの線形の tint を形に持たせる。
    /// その形を描けるのは頂点の tint を読む描き手だけ）・sharedShapes = 2 回以上使う小さな形も繋ぐ。
    pub type alias CombineMode = { vertexTints = Bool, sharedShapes = Bool }

    /// 旗が全部偽の繋ぎ方（keysOf・planFromKeys・instanceOf・combineAll の繋ぎ方）。
    def plainMode(): CombineMode = { vertexTints = false, sharedShapes = false }

    /// i の鍵（形の中身の鍵を初めて読む形は、ここで頂点を舐める。描き手は 1 つずつ前もって取る）。
    def keysOf(i: Scene3d.Instance3d): ItemKeys = keysWith(plainMode(), i)

    /// mode で繋ぐ時の i の鍵。planFromKeysWith に同じ mode を渡す。
    pub def keysWith(mode: CombineMode, i: Scene3d.Instance3d): ItemKeys =
        { shape = Mesh3d.contentHash(Scene3d.instanceFieldsOf(i)#mesh), unit = if (isCombinable(i)) Some(unitKeyOf(mode, i)) else None }

    /// 入力順の items をつなぐ計画。鍵は内部で求める。
    pub def planOf(items: List[Scene3d.Instance3d]): Vector[PlanEntry] =
        let all = List.toVector(items);
        planFromKeys(Vector.map(keysOf, all), all)

    /// items をつなぐ計画。keys = items と同じ並びの keysOf の鍵。1 回しか使わない形でつないでよい物を、
    /// つなぐ単位ごとに Combine へまとめ（頂点の数の上限で分ける）、頭の物の場所に置く。ほかの物と、単位に 1 つしか無い物は Single で元の場所に置く。
    /// 形の鍵が同じでも頂点が違う物は別の形として数え、単位の鍵が同じでも材質の木が違う物は別の単位にする（checkedKeysOf）。
    // WhyNot: 形の鍵（Mesh3d.contentHash）と単位の鍵（unitKeyOf）だけで同じと見なさない — どちらも 64 bit のハッシュを含み、違う中身が同じ鍵になりうる。
    //   つないだ形は頭の物の材質で描くので、単位を取り違えると別の色で描く。
    def planFromKeys(keys: Vector[ItemKeys], items: Vector[Scene3d.Instance3d]): Vector[PlanEntry] = planFromKeysWith(plainMode(), keys, items)

    /// 計算済みの鍵を使う計画。keys は同じ mode で keysWith から求める。
    pub def planFromKeysWith(mode: CombineMode, keys: Vector[ItemKeys], items: Vector[Scene3d.Instance3d]): Vector[PlanEntry] = region rc {
        let fields = Vector.map(Scene3d.instanceFieldsOf, items);
        let shapes = checkedKeysOf(Mesh3d.isSameContent, Vector.zipWith((k, f) -> (Some(k#shape), f#mesh), keys, fields));
        let units = checkedKeysOf(isSameMaterialTree, Vector.zipWith((k, f) -> (k#unit, f#material |> Option.map(Scene3d.materialFieldsOf)), keys, fields));
        let checked = Vector.zipWith((shape, unit) -> { shape = Option.getWithDefault("", shape), unit = unit }, shapes, units);
        let counts = Vector.foldLeft((acc, k) -> Map.insertWith((a, b) -> a + b, k#shape, 1, acc), Map.empty(), checked);
        let chunks: MutList[(List[Scene3d.Instance3d], Int32), rc] = MutList.empty(rc);
        let open: MutMap[String, Int32, rc] = MutMap.empty(rc);
        let slots: MutList[Slot, rc] = MutList.empty(rc);
        Vector.zip(checked, items) |> Vector.forEach(match (k, i) -> placeOne(chunks, open, slots, unitToCombineOf(mode, counts, k, i), i));
        MutList.toList(slots) |> List.toVector |> Vector.map(slot -> entryOf(chunks, slot))
    }

    /// 鍵と値の組の並びの鍵を、値で確かめた鍵にした並び。鍵が同じで値が前の物と same でなければ "#番号" を足す（鍵が None の物は None のまま）。
    def checkedKeysOf(same: (v, v) -> Bool, pairs: Vector[(Option[String], v)]): Vector[Option[String]] =
        let step = (acc: (Map[String, List[(String, v)]], List[Option[String]]), kv: (Option[String], v)) -> {
            let (seen, out) = acc;
            match kv {
                case (None, _)          => (seen, None :: out)
                case (Some(key), value) =>
                    let known = Map.getWithDefault(key, Nil, seen);
                    match List.find(kn -> same(snd(kn), value), known) {
                        case Some((checked, _)) => (seen, Some(checked) :: out)
                        case None               =>
                            let checked = if (List.isEmpty(known)) key else "${key}#${Int32.toString(List.length(known))}";
                            (Map.insert(key, (checked, value) :: known, seen), Some(checked) :: out)
                    }
            }
        };
        let (_, out) = Vector.foldLeft(step, (Map.empty(), Nil), pairs);
        List.reverse(out) |> List.toVector

    def isSameMaterialTree(a: Option[Scene3d.MaterialFields], b: Option[Scene3d.MaterialFields]): Bool = match (a, b) {
        case (None, None)       => true
        case (Some(x), Some(y)) => ShaderDoc.Internal.SpecKey.eqMaterial(x#spec, x#emission, x#metallicRoughnessShade, y#spec, y#emission, y#metallicRoughnessShade)
        case _                  => false
    }

    /// i を、つなぐ単位 unit があればその形へ、無ければそのまま描く物として slots に置く。
    def placeOne(chunks: MutList[(List[Scene3d.Instance3d], Int32), r], open: MutMap[String, Int32, r], slots: MutList[Slot, r],
                 unit: Option[String], i: Scene3d.Instance3d): Unit \ r = match unit {
        case Some(u) => addToChunk(chunks, open, slots, u, i)
        case None    => MutList.push(Slot.Keep(i), slots)
    }

    /// k の形を繋ぐなら（1 回しか使わない・mode の sharedShapes が真なら使う回数 × i の頂点の数が sharedVertices() 以下）、その単位の鍵（つないでよくない物は None）。
    // WhyNot: sharedShapes でも大きな形を繋がない — 頂点を CPU で写して持つ分が使う回数だけ増え、大きな形を沢山置く集まりは instanced の方が軽い。
    def unitToCombineOf(mode: CombineMode, counts: Map[String, Int32], k: ItemKeys, i: Scene3d.Instance3d): Option[String] =
        let uses = Map.getWithDefault(k#shape, 0, counts);
        let small = mode#sharedShapes and uses * Mesh3d.vertexCount(Scene3d.instanceFieldsOf(i)#mesh) <= sharedVertices();
        if (uses == 1 or small) k#unit else None

    /// sharedShapes の時に 2 回以上使う形を繋ぐ、使う回数 × 頂点の数の上限（maxVertices の半分）。
    def sharedVertices(): Int32 = maxVertices() / 2

    /// 計画の作りかけの 1 つ。Keep = そのまま描く物・Chunk = つなぐ形の番号（その形の頭の物の場所に置く）。
    enum Slot {
        case Keep(Scene3d.Instance3d)
        case Chunk(Int32)
    }

    /// i を単位 unit の開いている形へ足す（頂点の数が上限を超えるなら新しい形を開き、その頭として slots に置く）。
    def addToChunk(chunks: MutList[(List[Scene3d.Instance3d], Int32), r], open: MutMap[String, Int32, r], slots: MutList[Slot, r],
                   unit: String, i: Scene3d.Instance3d): Unit \ r =
        let verts = Mesh3d.vertexCount(Scene3d.instanceFieldsOf(i)#mesh);
        let fits = (at: Int32) -> {
            let (_, n) = MutList.get(at, chunks);
            n + verts <= maxVertices()
        };
        match MutMap.get(unit, open) |> Option.filter(fits) {
            case Some(at) =>
                let (members, n) = MutList.get(at, chunks);
                MutList.put((i :: members, n + verts), at, chunks)
            case None =>
                let at = MutList.length(chunks);
                MutList.push((i :: Nil, verts), chunks);
                MutMap.put(unit, at, open);
                MutList.push(Slot.Chunk(at), slots)
        }

    def entryOf(chunks: MutList[(List[Scene3d.Instance3d], Int32), r], slot: Slot): PlanEntry \ r = match slot {
        case Slot.Keep(i)   => PlanEntry.Single(i)
        case Slot.Chunk(at) => entryOfMembers(List.reverse(fst(MutList.get(at, chunks))))
    }

    def entryOfMembers(members: List[Scene3d.Instance3d]): PlanEntry = match members {
        case i :: Nil => PlanEntry.Single(i)
        case _        => PlanEntry.Combine(members)
    }

    /// 計画の 1 つの描く物（Combine はここでつなぐ）。
    pub def instanceOf(e: PlanEntry): Scene3d.Instance3d = instanceWith(plainMode(), e)

    /// mode で繋ぐ時の計画の 1 つの描く物（instanceOf の旗を受ける形）。
    pub def instanceWith(mode: CombineMode, e: PlanEntry): Scene3d.Instance3d = match e {
        case PlanEntry.Single(i)     => i
        case PlanEntry.Combine(list) => combineWith(mode, list)
    }

    /// items をつないだ物（planOf の並びのまま instanceOf を当てる。1 回で全部作る形）。
    pub def combineAll(items: List[Scene3d.Instance3d]): List[Scene3d.Instance3d] = combineAllWith(plainMode(), items)

    /// mode で items をつないだ物（combineAll の旗を受ける形）。
    pub def combineAllWith(mode: CombineMode, items: List[Scene3d.Instance3d]): List[Scene3d.Instance3d] =
        let all = List.toVector(items);
        planFromKeysWith(mode, Vector.map(keysWith(mode), all), all) |> Vector.map(instanceWith(mode)) |> Vector.toList

    /// つなぐ単位の鍵（材質の無い物は 1 つ・材質のある物は uv の有無・材質の値・tint・ベイクした影の鍵。mode の vertexTints が真なら tint を入れない）。
    // WhyNot: 材質の無い物を uv の有無で分けない — 頂点の色で描く道は uv を読まず、描き手の batch も uv で分けない。
    def unitKeyOf(mode: CombineMode, i: Scene3d.Instance3d): String =
        let f = Scene3d.instanceFieldsOf(i);
        let uv = if (Option.nonEmpty(Mesh3d.uvs(f#mesh))) "uv" else "-";
        let tint = if (mode#vertexTints) "" else "|${f#tint#r},${f#tint#g},${f#tint#b}";
        match f#material {
            case None    => "plain"
            case Some(m) => "mat|${uv}|${Scene3d.Internal.MaterialKey.materialKeyOf(Scene3d.materialFieldsOf(m))}${tint}${shadowmaskKeyOf(f)}"
        }

    /// ベイクした影の鍵の単位の鍵の部分（ベイクした物でなければ ""）。
    // WhyNot: ベイクした物とベイクしていない物を 1 つの形につながない — つないだ形はベイクした影を読むか読まないかのどちらかで、片方の物が別の道で受けることになる。
    def shadowmaskKeyOf(f: Scene3d.InstanceFields): String = match Mesh3d.Internal.shadowmaskOf(f#mesh) {
        case Some(key) => "|smask:${key}"
        case None      => ""
    }

    /// group（同じ単位の物・2 つ以上）を 1 つの形につないで置いた物。world は単位行列。
    /// 材質の無い物は tint を頂点の色へ掛けておき（線形の量で掛けて sRGB の値へ戻す）、置いた物の tint は白。材質のある物は頂点の色のまま、頭の物の材質と tint を付ける。
    /// uv は材質のある物で、全部の物にある時だけ付ける。ベイクした影の 2 本目の uv（絵の中の位置で world に依らない）は、全部の物が同じ鍵を持つ時だけ写して目印も付ける。
    /// 中身の鍵は元の形の鍵と world（材質の無い物は tint も）から作る。
    pub def combine(group: List[Scene3d.Instance3d]): Scene3d.Instance3d = combineWith(plainMode(), group)

    /// mode で group をつないだ物（combine の旗を受ける形）。mode の vertexTints が真で、材質のある物の tint が単位の中で違う時は、
    /// 物ごとの線形の tint（linearTintOf）を頂点に持たせ（Mesh3d.Internal.withVertexTintsOrBug）、置いた物の tint を白にする。中身の鍵には tint も入れる。
    /// tint が全部同じなら combine と同じ形（頂点の tint は無く、頭の物の tint を置いた物に付ける）。
    pub def combineWith(mode: CombineMode, group: List[Scene3d.Instance3d]): Scene3d.Instance3d =
        let fs = List.map(Scene3d.instanceFieldsOf, group);
        let head = List.head(fs);
        let material = head |> Option.flatMap(f -> f#material);
        let bakeTint = Option.isEmpty(material);
        let vertexTints = mode#vertexTints and not bakeTint and hasMixedTints(fs);
        let mesh = combinedMesh(bakeTint, vertexTints, fs);
        let placed = Scene3d.meshInstance(mesh, Mat4.identity());
        match (material, head) {
            case (Some(m), Some(f)) => placed |> Scene3d.withMaterial(m) |> Scene3d.withTint(if (vertexTints) Color.rgb(1.0, 1.0, 1.0) else f#tint)
            case _                  => placed
        }

    /// fs の tint が 1 つでも違うか。
    def hasMixedTints(fs: List[Scene3d.InstanceFields]): Bool = match fs {
        case first :: rest => List.exists(f -> f#tint#r != first#tint#r or f#tint#g != first#tint#g or f#tint#b != first#tint#b, rest)
        case Nil           => false
    }

    /// 頂点に持たせる線形の tint（描き手が 1 体ごとの値へ書く値と同じ扱い: 白は 1 ちょうど・ほかは Texture3d.srgbToLinearColor）。
    // WhyNot: writeOne の t（srgbToLinearColor）をそのまま使わない — 白の特別扱いが無く、描き手の 1 体ごとの値と f32 で食い違いうる。
    def linearTintOf(c: Color): Color =
        if (c#r == 1.0 and c#g == 1.0 and c#b == 1.0) c else Texture3d.srgbToLinearColor(c)

    /// fs の物ごとの線形の tint を、物の頂点の数だけ並べた物（頂点 i の r・g・b は [3i, 3i + 3)）。
    def vertexTintsOf(vertexTotal: Int32, fs: List[Scene3d.InstanceFields]): Vector[Float64] = region rc {
        let out = Array.empty(rc, vertexTotal * 3);
        discard List.foldLeft((vBase, f) -> {
            let t = linearTintOf(f#tint);
            let count = Mesh3d.vertexCount(f#mesh);
            foreach (k <- Vector.range(0, count)) {
                let o = (vBase + k) * 3;
                Array.put(t#r, o, out); Array.put(t#g, o + 1, out); Array.put(t#b, o + 2, out)
            };
            vBase + count
        }, 0, fs);
        Array.toVector(out)
    }

    def combinedMesh(bakeTint: Bool, vertexTints: Bool, fs: List[Scene3d.InstanceFields]): Mesh3d.Mesh3d =
        let vertexTotal = List.sumWith(f -> Mesh3d.vertexCount(f#mesh), fs);
        let indexTotal = List.sumWith(f -> Vector.length(Mesh3d.indices(f#mesh)), fs);
        let allUv = not bakeTint and List.forAll(f -> Option.nonEmpty(Mesh3d.uvs(f#mesh)), fs);
        let arrays: Arrays = region rc {
            let out: Out[rc] = { positions = Array.empty(rc, vertexTotal * 3), normals = Array.empty(rc, vertexTotal * 3), colors = Array.empty(rc, vertexTotal * 3),
                        uvs = Array.empty(rc, if (allUv) vertexTotal * 2 else 0), indices = Array.empty(rc, indexTotal) };
            discard List.foldLeft((cursor, f) -> writeOne(bakeTint, allUv, out, cursor, f), (0, 0), fs);
            { positions = Array.toVector(out#positions), normals = Array.toVector(out#normals), colors = Array.toVector(out#colors),
              uvs = Array.toVector(out#uvs), indices = Array.toVector(out#indices) }
        };
        let base = meshOrBug(arrays);
        let withUv = if (allUv) uvsOrBug(arrays#uvs, base) else base;
        let tinted = if (vertexTints) Mesh3d.Internal.withVertexTintsOrBug(vertexTintsOf(vertexTotal, fs), withUv) else withUv;
        let keyed = Mesh3d.withContentKey(contentKeyOf(bakeTint or vertexTints, fs), tinted);
        match sharedShadowmaskOf(fs) {
            case Some(key) => shadowmaskUvsOrBug(key, Vector.flatten(List.toVector(List.map(f -> Mesh3d.uvs2(f#mesh) |> Option.getWithDefault(Vector.empty()), fs))), keyed)
            case None      => keyed
        }

    /// fs が全部同じベイクした影の鍵と 2 本目の uv を持てば、その鍵。
    def sharedShadowmaskOf(fs: List[Scene3d.InstanceFields]): Option[String] = match fs {
        case first :: _ =>
            Mesh3d.Internal.shadowmaskOf(first#mesh) |> Option.filter(key ->
                List.forAll(f -> Mesh3d.Internal.shadowmaskOf(f#mesh) == Some(key) and Option.nonEmpty(Mesh3d.uvs2(f#mesh)), fs))
        case Nil => None
    }

    /// 元の形の 2 本目の uv を写しただけの並びから作るので、数は食い違わない（食い違えば作る所の誤り）。
    def shadowmaskUvsOrBug(key: String, uvs: Vector[Float64], m: Mesh3d.Mesh3d): Mesh3d.Mesh3d = match Mesh3d.Internal.withShadowmaskUvs(key, uvs, m) {
        case Ok(withUv2) => withUv2
        case Err(e)      => bug!("Scene3d.StaticBatch.combine: ${e}")
    }

    /// 元の形の頂点を写しただけの並びから作るので、数と番号の範囲は食い違わない（食い違えば作る所の誤り）。
    def meshOrBug(arrays: Arrays): Mesh3d.Mesh3d =
        match Mesh3d.fromArrays({ positions = arrays#positions, normals = arrays#normals, colors = arrays#colors, indices = arrays#indices, skin = None }) {
            case Ok(m)  => m
            case Err(e) => bug!("Scene3d.StaticBatch.combine: ${e}")
        }

    def uvsOrBug(uvs: Vector[Float64], m: Mesh3d.Mesh3d): Mesh3d.Mesh3d = match Mesh3d.withUvs(uvs, m) {
        case Ok(withUv) => withUv
        case Err(e)     => bug!("Scene3d.StaticBatch.combine: ${e}")
    }

    /// つないだ形の中身の鍵の元: 物ごとの (元の形の鍵, world の 16 の値のビット, 掛けた tint のビット) を ContentHash で混ぜた 64 bit の鍵と物の数。
    /// withTint = 頂点の色へ掛けたか頂点に持たせた時。
    // WhyNot: つないだ頂点から SHA-256 を取らない — 頂点の数だけ数を辿り、集まりの作り直しのたびに 1 コマが延びる。元の形の鍵と world で中身は決まる。
    // WhyNot: 物ごとの値を字に並べた鍵にしない — 物の数 × 19 個の Float64 を字にし、その長い字を描き手の表が 1 字ずつ混ぜ直すので、
    //   小さな形を沢山繋ぐ集まり（S2）で初めて描くコマが 30 ms 延びた。鍵が同じでも表は頂点で確かめる（Mesh3d.isSameContent）ので 64 bit で足りる。
    def contentKeyOf(withTint: Bool, fs: List[Scene3d.InstanceFields]): String =
        let one = (h: Int64, f: Scene3d.InstanceFields) -> {
            let withShape = ContentHash.combineFloat64s(Mat4.asRows(f#world), ContentHash.combineString(Mesh3d.contentHash(f#mesh), h));
            if (withTint) ContentHash.combineFloat64s(Vector#{f#tint#r, f#tint#g, f#tint#b}, withShape) else withShape
        };
        let h = List.foldLeft(one, ContentHash.combineString(if (withTint) "tint" else "-", ContentHash.start()), fs);
        "static-batch|${List.length(fs)}|${ContentHash.toHex(h)}"

    type alias Arrays = { positions = Vector[Float64], normals = Vector[Float64], colors = Vector[Float64], uvs = Vector[Float64], indices = Vector[Int32] }

    type alias Out[r: Region] = { positions = Array[Float64, r], normals = Array[Float64, r], colors = Array[Float64, r], uvs = Array[Float64, r], indices = Array[Int32, r] }

    /// f の頂点を world で写して out の cursor（頂点の頭, 番号の頭）から書き、次の cursor を返す。
    // WhyNot: Mat4.apply と Vec3 で頂点ごとに写さない — 頂点ごとに record を 2 つ作り、集まりの全部の頂点（十数万）で初めて描くコマが倍に延びる。
    def writeOne(bakeTint: Bool, allUv: Bool, out: Out[r], cursor: (Int32, Int32), f: Scene3d.InstanceFields): (Int32, Int32) \ r =
        let (vBase, iBase) = cursor;
        let p = Mesh3d.positions(f#mesh);
        let n = Mesh3d.normals(f#mesh);
        let c = Mesh3d.colors(f#mesh);
        let count = Vector.length(p) / 3;
        let w = Mat4.asRows(f#world);
        // WhyNot: normalizing an already placed mesh again changes rounded normals.
        let unchanged = w == Mat4.asRows(Mat4.identity());
        let nm = if (unchanged) w else Mat4.asRows(Mat4.normalMatrix(f#world));
        let t = Texture3d.srgbToLinearColor(f#tint);
        foreach (k <- Vector.range(0, count)) {
            let o = (vBase + k) * 3;
            let (px, py, pz) = (Vector.get(k * 3, p), Vector.get(k * 3 + 1, p), Vector.get(k * 3 + 2, p));
            Array.put(rowDot(w, 0, px, py, pz) + Vector.get(3, w), o, out#positions);
            Array.put(rowDot(w, 1, px, py, pz) + Vector.get(7, w), o + 1, out#positions);
            Array.put(rowDot(w, 2, px, py, pz) + Vector.get(11, w), o + 2, out#positions);
            let (nx, ny, nz) = (Vector.get(k * 3, n), Vector.get(k * 3 + 1, n), Vector.get(k * 3 + 2, n));
            let (wx, wy, wz) = (rowDot(nm, 0, nx, ny, nz), rowDot(nm, 1, nx, ny, nz), rowDot(nm, 2, nx, ny, nz));
            let len = Num.sqrt(wx * wx + wy * wy + wz * wz);
            let inv = if (unchanged) 1.0 else if (len < 1.0e-12) 0.0 else 1.0 / len;
            Array.put(wx * inv, o, out#normals); Array.put(wy * inv, o + 1, out#normals); Array.put(wz * inv, o + 2, out#normals);
            Array.put(tinted(bakeTint, Vector.get(k * 3, c), t#r), o, out#colors);
            Array.put(tinted(bakeTint, Vector.get(k * 3 + 1, c), t#g), o + 1, out#colors);
            Array.put(tinted(bakeTint, Vector.get(k * 3 + 2, c), t#b), o + 2, out#colors)
        };
        if (allUv) {
            let u = Mesh3d.uvs(f#mesh) |> Option.getWithDefault(Vector.empty());
            foreach (k <- Vector.range(0, count * 2)) Array.put(Vector.get(k, u), vBase * 2 + k, out#uvs)
        } else ();
        let ix = Mesh3d.indices(f#mesh);
        foreach (k <- Vector.range(0, Vector.length(ix))) Array.put(Vector.get(k, ix) + vBase, iBase + k, out#indices);
        (vBase + count, iBase + Vector.length(ix))

    /// 行優先の行列 m の row 行の左 3 列と (x, y, z) の内積。
    def rowDot(m: Vector[Float64], row: Int32, x: Float64, y: Float64, z: Float64): Float64 =
        Vector.get(row * 4, m) * x + Vector.get(row * 4 + 1, m) * y + Vector.get(row * 4 + 2, m) * z

    /// 頂点の色の 1 成分 v に線形の tint の成分 tl を掛けた値（掛けない時と tl が 1 の時は v のまま）。
    def tinted(bakeTint: Bool, v: Float64, tl: Float64): Float64 =
        if (not bakeTint or tl == 1.0) v else Texture3d.linearToSrgb(Texture3d.srgbToLinear(v) * tl)
}
