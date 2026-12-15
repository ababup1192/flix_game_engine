// Render3d.ScenePlan.MaterialIntern — 描き手ごとの、材質の中身で引く表（intern）。
// 計画の頭で受け取った材質を、前に見た同じ中身の値（木も欄も同じなら、その値そのもの。木だけが同じなら、その木と Lazy（shaderHash・texReads・seesThrough）を借りた値）に置き換える。
// 木の参照がそろうので、プログラムの表（Render3d.MaterialCacheCheck）は参照で当たり、木を比べ直さない。中身の同じ材質は同じ値になるので、計画の分け方も参照で使い回せる。
// WhyNot: 作る口（Scene3d.material・Water3d.material）の中に表を持たない — 作る口は引数しか持たず、engine は Java の static を持てない（HashCollisionTest.maskHash）。
// WhyNot: 描き手をまたいで表を分け合わない — 描き手ごとの状態にすれば、テストの順と描き出しの job のスレッドで答えが変わらない。
// WhyNot: 表から落ちた木で別の知らせを出さない — 落ちた木の材質は今までの道で描かれ、プログラムの表で同じ木（@material-rebuild-hint）か
//   新しいプログラム（毎コマ組み直す知らせ）として、もう数えられる。
mod Render3d.ScenePlan.MaterialIntern {
    import java.lang.Object
    import java.lang.ref.WeakReference
    import java.util.HashMap
    import java.util.HashSet
    import java.util.IdentityHashMap
    import java.util.Objects

    /// 木 1 つの控え。tree = 初めに見た値（木と Lazy を借りる元）・byFields = この木で木の外の欄が違う値（最近使った順・fieldsLimit() 個まで）。
    type alias TreeEntry = { tree = Scene3d.MaterialFields, byFields = Ref[List[Scene3d.MaterialFields], Static] }

    /// refs = 受け取った材質の値（参照）→ 置き換えた値（IdentityCache。世代は数の上限でだけ進む）・
    /// bySpec = パラメータだけ更新した材質から今の世代の木を引く表。発光と金属・粗さの式は別に確かめる。
    /// now と before = 列の鍵（rowKeyOf）→ その鍵の木の控えの列（List[TreeEntry]）の 2 世代（コマの終わりに進める）・treeCount = now の木の数・
    /// crowded = 列が rowLimit() を越えた spec の名前（以後その名前の木は読む絵の名前も鍵に入れる）。
    pub type alias MaterialIntern = {
        refs = IdentityCache.IdentityCache, now = Ref[HashMap[Object, Object], Static], before = Ref[HashMap[Object, Object], Static], treeCount = Ref[Int32, Static],
        bySpec = IdentityHashMap[Object, Object], crowded = HashSet[String]
    }

    pub def fresh(): MaterialIntern \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { refs = IdentityCache.fresh(), now = Ref.fresh(Static, new HashMap()), before = Ref.fresh(Static, new HashMap()), treeCount = Ref.fresh(Static, 0),
          bySpec = new IdentityHashMap(), crowded = new HashSet() }
    }

    /// 1 つの名前の列に並べる木の数の目安（越えたら、その名前の木は読む絵の名前でも分ける）。
    def rowLimit(): Int32 = 16

    /// コマの終わりに世代を進める、今の世代の木の数。毎コマ使う木は何個でも当たり、使わなくなった木は世代を 2 つ進めると落ちる。
    // WhyNot: 木を足す途中で数の上限で世代を進めない — 毎コマ使う木が上限の半分を越えると、毎コマ前の世代から移す木が落ち続ける（木 130 個で毎コマ 1〜2 個外れた）。
    // WhyNot: 毎コマ世代を進めない — 毎コマ使う木を毎コマ前の世代から今の世代へ移す代金になる。
    def generationLimit(): Int32 = 128

    /// 1 つの木に控える、木の外の欄が違う値の数。
    // WhyNot: 欄の違う値を木の数に数えない — 毎コマ withParams で値を替える正しい書き方が、ほかの材質の木を表から押し出す。
    def fieldsLimit(): Int32 = 8

    /// m を、前に見た同じ中身の値にする（初めての木なら m のまま表に入れる）。
    // WhyNot: refs の世代をコマの終わりに進めない — 毎コマ同じ値を渡すゲームの値を、毎コマ前の世代から今の世代へ移す代金になる。
    //   数の上限（IdentityCache の 2,048 組）でだけ進むので、古い値は毎コマ新しい値を作るゲームの時だけ押し出される。
    // WhyNot: byFields の列から落ちた値を refs から消さない — refs の答えは置き換えた値そのもので、その値で描いても中身は同じ（正しさには響かない）。
    pub def internOf(t: MaterialIntern, m: Scene3d.MaterialFields): Scene3d.MaterialFields \ IO =
        let key = unchecked_cast(m as Object);
        match IdentityCache.lookup(t#refs, key) {
            case Some(found) => unchecked_cast(found as Scene3d.MaterialFields)
            case None        =>
                let made = canonicalOf(t, m);
                IdentityCache.put(t#refs, key, unchecked_cast(made as Object));
                made
        }

    // WhyNot: shaderHash を鍵にしない — 新しい値の木を hash で 1 回たどり、tex の名前の表と途中の値を割り当てる（森の水で 1 コマ約 90 KB）。
    //   名前ごとに分けた列を木の比べでたどれば、違う木は途中で抜け、置き換えた値は前の値の shaderHash を借りるので hash を求めない。
    // WhyNot: 初めから読む絵の名前を鍵に入れない — 絵の組（texReads）を求めるのに木をたどり、大きな木（水）で割り当てる。
    //   同じ名前の材質（texturedMaterial）が絵の数だけ並んだ名前だけ分ける。分けないと 1 体ずつ作り直すゲームで新しい値ごとに列を頭からたどり、
    //   絵 100 枚 × 1,000 体で 1 コマ約 10 ms（分けて約 3 ms・TestMaterialIntern の測り）。最悪は物の数 × 絵の数の比べ。
    def canonicalOf(t: MaterialIntern, m: Scene3d.MaterialFields): Scene3d.MaterialFields \ IO =
        let key = unchecked_cast(m#spec as Object);
        let found = t#bySpec.get(key);
        if (Objects.isNull(found)) searchTree(t, key, m)
        else {
            let e = unchecked_cast(found as TreeEntry);
            if (ShaderGen.isSameEmission(e#tree#emission, m#emission) and ShaderGen.isSameEmission(e#tree#metallicRoughnessShade, m#metallicRoughnessShade))
                valueWithFieldsOf(e, m)
            else searchTree(t, key, m)
        }

    def searchTree(t: MaterialIntern, spec: Object, m: Scene3d.MaterialFields): Scene3d.MaterialFields \ IO =
        let e = entryOf(t, m);
        // 同じ内容の spec を毎回作り直しても参照を溜め続けない。
        if (t#bySpec.size() < 2048) discard t#bySpec.put(spec, unchecked_cast(e as Object)) else ();
        valueWithFieldsOf(e, m)

    def entryOf(t: MaterialIntern, m: Scene3d.MaterialFields): TreeEntry \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let name = m#spec#name;
        let crowded = t#crowded.contains(name);
        let key = rowKeyOf(crowded, m);
        match findIn(Ref.get(t#now), key, m) {
            case Some(e) => e
            case None    => match findIn(Ref.get(t#before), key, m) {
                case Some(e) => takeFromBefore(t, key, e); addTree(t, key, crowded, e); e
                case None =>
                    let e = { tree = m, byFields = Ref.fresh(Static, m :: Nil) };
                    addTree(t, key, crowded, e);
                    e
            }
        }
    }

    /// 列の鍵: spec の名前（混んだ名前は、読む絵の名前の並びも \u0000 でつないで足す）。
    def rowKeyOf(crowded: Bool, m: Scene3d.MaterialFields): Object =
        if (crowded) unchecked_cast(String.intercalate("\u0000", m#spec#name :: (Scene3d.Backend.materialTexReadsOf(m) |> List.map(fst))) as Object)
        else unchecked_cast(m#spec#name as Object)

    // 古い列を残すと、新しい鍵で見つからないたびに最大 17 本の木を再比較する。
    // 世代と byFields は維持する。テクスチャのない木は元と同じ鍵になるので、先に列を外す。
    def splitRow(table: HashMap[Object, Object], key: Object): Unit \ IO =
        let old = table.remove(key);
        if (Objects.isNull(old)) ()
        else List.forEach(e -> {
            let dest = rowKeyOf(true, e#tree);
            discard prependTree(table, dest, e)
        }, unchecked_cast(old as List[TreeEntry]))

    /// table の key の列で m と同じ木の控え（無ければ None）。
    def findIn(table: HashMap[Object, Object], key: Object, m: Scene3d.MaterialFields): Option[TreeEntry] \ IO =
        let found = table.get(key);
        if (Objects.isNull(found)) None
        else List.find(e -> isSameTree(e#tree, m), unchecked_cast(found as List[TreeEntry]))

    // WhyNot: The shader key alone cannot prove that the texture names and uniforms still match.
    pub def sameValue(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool \ IO =
        isSameObject(a, b) or (isSameFields(a, b) and isSameTree(a, b))

    def isSameTree(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool =
        ShaderDoc.Internal.SpecKey.eqMaterialExact(a#spec, a#emission, a#metallicRoughnessShade, b#spec, b#emission, b#metallicRoughnessShade)

    /// e の木で m と木の外の欄が同じ値（無ければ e の木と Lazy を借りた m を作って控える）。使った値を列の頭へ動かす。
    def valueWithFieldsOf(e: TreeEntry, m: Scene3d.MaterialFields): Scene3d.MaterialFields \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let known = Ref.get(e#byFields);
        match known {
            case head :: _ if isSameFields(head, m) => head
            case _ => match List.find(v -> isSameFields(v, m), known) {
                case Some(v) =>
                    Ref.put(v :: List.filter(x -> not isSameObject(x, v), known), e#byFields); v
                case None    =>
                    let made = withTreeOf(e#tree, m);
                    Ref.put(List.take(fieldsLimit(), made :: known), e#byFields); made
            }
        }
    }

    def isSameObject(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool \ IO =
        new WeakReference(unchecked_cast(a as Object)).refersTo(unchecked_cast(b as Object))

    /// 1 つ前の世代の key の列から e を外す（今の世代へ移す前に）。
    def takeFromBefore(t: MaterialIntern, key: Object, e: TreeEntry): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let before = Ref.get(t#before);
        let rest = List.filter(x -> not isSameObject(x#tree, e#tree), unchecked_cast(before.get(key) as List[TreeEntry]));
        discard before.put(key, unchecked_cast(rest as Object))
    }

    def prependTree(table: HashMap[Object, Object], key: Object, e: TreeEntry): List[TreeEntry] \ IO =
        let found = table.get(key);
        let known: List[TreeEntry] = if (Objects.isNull(found)) Nil else unchecked_cast(found as List[TreeEntry]);
        let row = e :: known;
        discard table.put(key, unchecked_cast(row as Object));
        row

    def addTree(t: MaterialIntern, key: Object, crowded: Bool, e: TreeEntry): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put(Ref.get(t#treeCount) + 1, t#treeCount);
        let row = prependTree(Ref.get(t#now), key, e);
        if (not crowded and List.length(row) > rowLimit()) {
            discard t#crowded.add(e#tree#spec#name);
            splitRow(Ref.get(t#now), key);
            splitRow(Ref.get(t#before), key)
        } else ()
    }

    /// m の木と Lazy を c の物にした値。木の外の欄（params・cutout・kind を決める欄）は m のまま。
    def withTreeOf(c: Scene3d.MaterialFields, m: Scene3d.MaterialFields): Scene3d.MaterialFields =
        { spec = c#spec, emission = c#emission, metallicRoughnessShade = c#metallicRoughnessShade, shaderHash = c#shaderHash, texReads = c#texReads, seesThrough = c#seesThrough, readsOffset = c#readsOffset | m }

    /// 木の外の欄が全部同じか（木は呼ぶ前に比べてある）。欄の一覧は TestMaterialIntern の閉じたパターンと欄ごとの表が見張る。
    // WhyNot: 欄を比べ漏らして同じと答えない — 置き換えた値で描くので、比べ漏らした欄（両面・半透明・風）の違う物が別の材質で描かれる。
    // WhyNot: ここで閉じたパターンで開かない — 欄の多い record を開くと欄ごとに残りの record を作り直し、置いた物ごとに数 KB を割り当てる。
    def isSameFields(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool =
        a#cutout == b#cutout and a#blend == b#blend and a#doubleSided == b#doubleSided and a#emissionIntensity == b#emissionIntensity
            and a#maxMipLevels == b#maxMipLevels and a#screenAoOnBlend == b#screenAoOnBlend and a#decal == b#decal and a#cutoutThreshold == b#cutoutThreshold
            and a#thinSheet == b#thinSheet and a#transmissionFresnel == b#transmissionFresnel and a#wrap == b#wrap and a#reflections == b#reflections and a#params == b#params
            and a#heightDepth == b#heightDepth and isSameNormalMap(a#normalMap, b#normalMap) and isSameMetallicRoughness(a#metallicRoughness, b#metallicRoughness)
            and isSameOcclusion(a#occlusion, b#occlusion) and isSameClearcoat(a#clearcoat, b#clearcoat) and isSameBumpField(a#bumpField, b#bumpField)
            and isSameWind(a, b) and isSameNormalFlows(a, b)

    def isSameBumpField(a: Option[Scene3d.BumpField], b: Option[Scene3d.BumpField]): Bool = match (a, b) {
        case (None, None)       => true
        case (Some(x), Some(y)) => x#strength == y#strength
        case _                  => false
    }

    def isSameNormalMap(a: Option[Scene3d.NormalMap], b: Option[Scene3d.NormalMap]): Bool = match (a, b) {
        case (None, None)       => true
        case (Some(x), Some(y)) => x#texture == y#texture and x#strength == y#strength
        case _                  => false
    }

    def isSameMetallicRoughness(a: Option[Scene3d.MetallicRoughness], b: Option[Scene3d.MetallicRoughness]): Bool = match (a, b) {
        case (None, None)       => true
        case (Some(x), Some(y)) => x#metallic == y#metallic and x#roughness == y#roughness and x#texture == y#texture
        case _                  => false
    }

    def isSameOcclusion(a: Option[Scene3d.Occlusion], b: Option[Scene3d.Occlusion]): Bool = match (a, b) {
        case (None, None)       => true
        case (Some(x), Some(y)) => x#texture == y#texture and x#strength == y#strength
        case _                  => false
    }

    def isSameClearcoat(a: Option[Scene3d.Clearcoat], b: Option[Scene3d.Clearcoat]): Bool = match (a, b) {
        case (None, None)       => true
        case (Some(x), Some(y)) => x#strength == y#strength and x#roughness == y#roughness
        case _                  => false
    }

    /// 風の比べ（描き手が uniform に入れる 8 つの値・Scene3d.Internal.Wind.uniformOf）。
    // WhyNot: Wind の record の欄で比べない — 描き手は向きの長さを 1 にそろえた値を使うので、長さだけ違う向きは同じ絵になる
    //   （batch の鍵 Render3d.Batch.batchKeyOf も同じ値で比べる。描き出しのキャッシュの DrawHash は CPU の描き手だけが読む）。
    def isSameWind(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool = match (a#worldPositionOffset, b#worldPositionOffset) {
        case (None, None)       => true
        case (Some(_), Some(_)) => Scene3d.Internal.Wind.uniformOf(a) == Scene3d.Internal.Wind.uniformOf(b)
            and Render3d.ProgramKey.motionKey(a) == Render3d.ProgramKey.motionKey(b)
        case _                  => false
    }

    def isSameNormalFlows(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool = match (a#normalFlows, b#normalFlows) {
        case (None, None)       => true
        case (Some(_), Some(_)) => Scene3d.Internal.NormalLayers.keyOf(a) == Scene3d.Internal.NormalLayers.keyOf(b)
        case _                  => false
    }

    /// コマの終わりに 1 回: 今の世代の木が generationLimit() 個以上なら世代を進める（1 つ前の世代の木を捨てる）。
    pub def endFrame(t: MaterialIntern): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Ref.get(t#treeCount) < generationLimit()) ()
        else {
            t#bySpec.clear();
            Ref.put(Ref.get(t#now), t#before);
            Ref.put(new HashMap(), t#now);
            Ref.put(0, t#treeCount)
        }
    }

    // ── 計画の段の控え（材質の値ごとの分け方）を中身の同じ値で分け合う ──

    /// 材質の値 m の参照で table を引き、無ければ中身の同じ材質の値（internOf）で引く（見つけた物は m の参照でも引けるように置く）。どちらにも無ければ null。
    // WhyNot: 初めから中身の値で引かない — 同じ値を毎コマ渡す正しいゲームは参照で当たり、置いた物ごとに中身の表を引かずに済む。
    // WhyNot: 置き換える前の材質の値だけで引かない — 中身の同じ材質を 1 体ずつ作るゲームで、1 体ごとに分け方を決め直す。
    // WhyNot: 無い時に作る関数を受け取らない — 参照で当たる道でも置いた物ごとに閉包を作ることになる。
    pub def lookupShared(t: MaterialIntern, table: IdentityHashMap[Object, Object], m: Scene3d.Material3d): Object \ IO =
        let key = unchecked_cast(m as Object);
        let found = table.get(key);
        if (not Objects.isNull(found)) found
        else {
            let shared = table.get(contentKeyOf(t, m));
            if (not Objects.isNull(shared)) discard table.put(key, shared) else ();
            shared
        }

    /// lookupShared が null だった m の控え value を、m の参照と中身の同じ材質の値の両方で引けるように置く。
    pub def keepShared(t: MaterialIntern, table: IdentityHashMap[Object, Object], m: Scene3d.Material3d, value: Object): Unit \ IO =
        discard table.put(unchecked_cast(m as Object), value);
        discard table.put(contentKeyOf(t, m), value)

    def contentKeyOf(t: MaterialIntern, m: Scene3d.Material3d): Object \ IO =
        unchecked_cast(internOf(t, Scene3d.materialFieldsOf(m)) as Object)
}
