// RenderStatic — 「1 度だけ GPU に生成して使い回す静的多角形」をエンジン内部でキャッシュする。
// テクスチャを名前で 1 度だけ GPU に上げて使い回すのと同じ隠蔽: ゲームは層ごとに id とキャッシュキー
// （フロア id・テーマ・世代番号などを 1 文字列にまとめた物）と中身の作り方を宣言するだけで、
// GL ハンドルも無効化ロジックも持たない。id ごとに buffer を 1 本持ち、キーが前回と同じなら使い回し、
// 変わったらその id の古い buffer だけを捨てて作り直す。前のコマにあって今のコマに無い id の buffer は捨てる。
// 使い回すか・いつ捨てるかはここだけで決め、
// backend は頂点の buffer を作る・捨てる 2 つ（StaticAllocator）だけを渡す（GL と WebGPU が同じ決まりで動く）。
// 注意: 実際の三角形化とアップロードは resolve が行い、毎フレームの描画は範囲だけを
//   RenderFrame へ渡す（頂点は運ばない）。

mod RenderStatic {

    /// backend が頂点の buffer を作る・捨てる関数の組。create(頂点, 頂点の数) は buffer の番号（backend の表の番号）を返す。
    /// 頂点は 1 頂点 6 個（RenderSprite.writePolyVerts の並び）。
    pub type alias StaticAllocator = {
        create = (Array[Float32, Global], Int32) -> Int32 \ IO,
        destroy = Int32 -> Unit \ IO
    }

    /// 毎フレーム RenderFrame へ渡す 1 レンジの描画情報（頂点は運ばない）。
    /// buffer は頂点の buffer の番号、first/count はその中の頂点範囲、
    /// viewOffset/viewScale は camera を uniform で当てる値。
    pub type alias Range = {
        buffer = Int32,
        first = Int32,
        count = Int32,
        blend = DrawCmd.BlendMode,
        clip = Option[Rect2.Rect2],
        zIndex = Int32,
        viewOffset = Vec2.Vec2,
        viewScale = Vec2.Vec2,
        halfDesign = Vec2.Vec2
    }

    /// キャッシュの中身: 生成したときのキーと、その buffer の番号・レンジ目次。
    pub type alias Entry = {
        key = DrawCmd.StaticKey,
        buffer = Int32,
        metas = List[DrawCmd.StaticPolyMeta]
    }

    /// 層の id → その層の Entry。
    pub type alias Cache = Ref[Map[String, Entry], Global]

    /// 空のキャッシュ。
    pub def freshCache(): Cache \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.fresh(Global, Map.empty())
    }

    /// 静的レイヤー依頼の並びを解決して、この 1 フレームで描くレンジ列を返す（並びの順に繋ぐ）。
    /// 依頼に無い id の buffer を先に捨て、次に依頼ごとに、その id の Entry のキーが一致すれば作り直さず、
    /// 一致しなければ古い buffer を捨ててから polys を評価・三角形化・アップロードして差し替える。
    /// cache の更新はこの関数が行う（呼び側は cache を渡すだけ）。
    /// 戻り値の Range 列は依頼の viewOffset/viewScale を各レンジに載せた物。空の並びは何も捨てずに Nil を返す。
    // WhyNot: 空の並びで全部を捨てない — Pass の中のコマも静的層を持たない並び（Nil）で通るので、
    //   捨てると画面のコマで毎回作り直しになる。静的層をやめたゲームの buffer は次に並びが来た時に捨てる。
    pub def resolve(alloc: StaticAllocator, cache: Cache, layers: List[DrawCmd.StaticLayerCmd]): List[Range] \ IO =
        if (List.isEmpty(layers)) Nil else resolveNonEmpty(alloc, cache, layers)

    def resolveNonEmpty(alloc: StaticAllocator, cache: Cache, layers: List[DrawCmd.StaticLayerCmd]): List[Range] \ IO =
        let named = cacheIds(layers);
        let live = List.foldLeft((s, p) -> Set.insert(fst(p), s), Set.empty(), named);
        evictMissing(alloc, cache, live);
        named |> List.flatMap(p -> {
            let (cacheId, layer) = p;
            let entry = ensureBaked(alloc, cache, cacheId, layer);
            let buffer = entry#buffer;
            entry#metas |> List.map(m -> {
                buffer = buffer, first = m#first, count = m#count,
                blend = m#blend, clip = m#clip, zIndex = m#zIndex,
                viewOffset = layer#viewOffset, viewScale = layer#viewScale,
                halfDesign = layer#halfDesign
            })
        })

    /// 依頼ごとのキャッシュの名前。同じ id の 2 つ目からは出た順の番号を付ける。
    // WhyNot: 重なった id を 1 つの枠にまとめない — 2 つの依頼が同じ枠を取り合うと、キーが違うたびに
    //   互いの buffer を捨てて毎コマ作り直す。番号を付ければ並びが同じ間は使い回せる。
    def cacheIds(layers: List[DrawCmd.StaticLayerCmd]): List[(String, DrawCmd.StaticLayerCmd)] =
        let (_, rev) = List.foldLeft((acc, layer) -> {
            let (seen, out) = acc;
            let n = Map.getWithDefault(layer#id, 0, seen);
            let cacheId = if (n == 0) layer#id else "${layer#id}\u0000${Int32.toString(n)}";
            (Map.insert(layer#id, n + 1, seen), (cacheId, layer) :: out)
        }, (Map.empty(), Nil), layers);
        List.reverse(rev)

    /// live に無い id の buffer を捨てて表から消す。
    def evictMissing(alloc: StaticAllocator, cache: Cache, live: Set[String]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let all = Ref.get(cache);
        let kept = Map.filterWithKey((id, _) -> Set.memberOf(id, live), all);
        let gone = Map.filterWithKey((id, _) -> not Set.memberOf(id, live), all);
        if (Map.isEmpty(gone)) ()
        else {
            Map.forEach((_, e) -> (alloc#destroy)(e#buffer), gone);
            Ref.put(kept, cache)
        }
    }

    /// その id のキャッシュがキー一致ならそのまま、違えば作り直して返す（cache を更新する副作用つき）。
    def ensureBaked(alloc: StaticAllocator, cache: Cache, cacheId: String, layer: DrawCmd.StaticLayerCmd): Entry \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match Map.get(cacheId, Ref.get(cache)) {
            case Some(e) if e#key == layer#key => e
            case old =>
                // 古い世代があれば必ず捨てる（フロア往復で buffer が増え続けないように）。
                Option.forEach(e -> (alloc#destroy)(e#buffer), old);
                let fresh = bake(alloc, layer#key, layer#polys());
                Ref.put(Map.insert(cacheId, fresh, Ref.get(cache)), cache);
                fresh
        }
    }

    /// キャッシュを空にする（あれば buffer を全部捨てる）。
    pub def release(alloc: StaticAllocator, cache: Cache): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Map.forEach((_, e) -> (alloc#destroy)(e#buffer), Ref.get(cache));
        Ref.put(Map.empty(), cache)
    }

    /// 多角形列を z 昇順に並べ、blend / 切り抜き clip 矩形ごとにまとめて三角形化し、1 本の buffer へ
    /// 連続配置する。レンジ目次（z / blend / clip ごとの開始頂点・頂点数）も同時に作る。
    /// 同 z 内は入力順を保つ（動的側の stableByZ と同じ安定性）。
    def bake(alloc: StaticAllocator, key: DrawCmd.StaticKey, polys: List[DrawCmd.PolygonRenderCmd]): Entry \ IO = unsafe { Read[Global], Write[Global] } as IO {
        // 絵つきは静的層に入れない。頂点が 6 floats（位置と色）で uv を持てず、入れると白い形で作られる。
        // WhyNot: static 用に uv つきの buffer と絵ごとのレンジを足さない — 静的層は 1 層 1 draw call の単色の道で、
        //   絵つきは動的な Poly（毎コマの TexPoly の行）で描く。
        let plain = List.filter(pc -> Option.isEmpty(pc#texture), polys);
        // 外したことを知らせるのは呼び側（App の polys のサンク）— ここで stderr へ書くとテストが落ちる。
        let sorted = stableByZ(pc -> pc#zIndex, plain);
        // 各多角形を三角形化して 6 floats/頂点の配列にし、(頂点配列列, レンジ目次) にまとめる。
        // レンジは「連続する同 z・同 blend・同 clip」でまとめる。
        // 展開（単色の耳切り / grad の扇割り＋頂点色）は RenderSprite.polyVertsRev に共通化。
        let init = { vertsRev = (Nil: List[Array[Float32, Global]]), total = 0,
                     metasRev = (Nil: List[DrawCmd.StaticPolyMeta]),
                     cur = (None: Option[{ z = Int32, blend = DrawCmd.BlendMode,
                                           clip = Option[Rect2.Rect2], start = Int32, count = Int32 }]) };
        let folded = List.foldLeft((acc, pc) -> {
            let (n, polyRev) = RenderSprite.polyVertsRev(pc);
            if (n < 3) acc
            else {
                let verts2 = List.append(polyRev, acc#vertsRev);
                let total2 = acc#total + n;
                // レンジをまとめられるか（同 z・同 blend・同 clip）。Rect2 に Eq が無いので clip は
                // 座標 4 つを直接比べる（clipEq）。
                let sameRange = r -> r#z == pc#zIndex and r#blend == pc#blend and clipEq(r#clip, pc#clip);
                let cur2 = match acc#cur {
                    case Some(r) if sameRange(r) =>
                        Some({ count = r#count + n | r })
                    case _ =>
                        Some({ z = pc#zIndex, blend = pc#blend, clip = pc#clip,
                               start = acc#total, count = n })
                };
                // 直前のレンジを確定するのは cur が切り替わったとき。
                let metasRev2 = match acc#cur {
                    case Some(r) if not sameRange(r) =>
                        { first = r#start, count = r#count, blend = r#blend, clip = r#clip, zIndex = r#z } :: acc#metasRev
                    case _ => acc#metasRev
                };
                { vertsRev = verts2, total = total2, metasRev = metasRev2, cur = cur2 }
            }
        }, init, sorted);
        // 最後のレンジを確定する。
        let metasRev = match folded#cur {
            case None => folded#metasRev
            case Some(r) => { first = r#start, count = r#count, blend = r#blend, clip = r#clip, zIndex = r#z } :: folded#metasRev
        };
        let metas = List.reverse(metasRev);
        // 頂点配列（逆順の cons）を末尾から前へ詰め戻して 1 本の連続配列にする（入力順を守る）。
        let data = Array.empty(Global, folded#total * 6);
        discard List.foldLeft((endIdx, v) -> {
            let base = (endIdx - 1) * 6;
            Array.forEachWithIndex((j, x) -> Array.put(x, base + j, data), v);
            endIdx - 1
        }, folded#total, folded#vertsRev);
        { key = key, buffer = (alloc#create)(data, folded#total), metas = metas }
    }

    /// 2 つの切り抜き clip 矩形が同じか（Rect2 に Eq が無いので座標 4 つを直接比べる）。
    /// None どうしは同じ、片方だけ None は違う。
    def clipEq(a: Option[Rect2.Rect2], b: Option[Rect2.Rect2]): Bool =
        match (a, b) {
            case (None, None)         => true
            case (Some(r1), Some(r2)) =>
                r1#position#x == r2#position#x and r1#position#y == r2#position#y and
                r1#size#x == r2#size#x and r1#size#y == r2#size#y
            case _                    => false
        }

    /// zIndex 昇順・同 z 内は入力順のまま並べ替える（RenderFrame.stableByZTree と同じ考え方の局所版）。
    def stableByZ(zOf: a -> Int32, items: List[a]): List[a] =
        let buckets = List.foldLeft((m, x) -> {
            let z = zOf(x);
            let bucket = Map.get(z, m) |> Option.getWithDefault(Nil);
            Map.insert(z, x :: bucket, m)
        }, Map.empty(), items);
        Map.foldRight((bucket, acc) ->
            List.foldLeft((rest, x) -> x :: rest, acc, bucket), Nil, buckets)

}
