// Render3d.ScenePlan.MaterialIntern — 描き手ごとの、材質の中身で引く表（intern）。
// 計画の頭で受け取った材質を、前に見た同じ中身の値（木も欄も同じなら、その値そのもの。木だけが同じなら、その木と Lazy（shaderHash・texReads・seesThrough）を借りた値）に置き換える。
// 木の参照がそろうので、プログラムの表（Render3d.MaterialCacheCheck）は参照で当たり、木を比べ直さない。中身の同じ材質は同じ値になるので、計画の分け方も参照で使い回せる。
// WhyNot: 作る口（Scene3d.material・Water3d.material）の中に表を持たない — 作る口は引数しか持たず、engine は Java の static を持てない（HashCollisionTest.maskHash）。
// WhyNot: 描き手をまたいで表を分け合わない — 描き手ごとの状態にすれば、テストの順と描き出しの job のスレッドで答えが変わらない。
// WhyNot: 上限を越えた時に別の知らせを出さない — 表から落ちた木の材質は今までの道で描かれ、プログラムの表で同じ木（@material-rebuild-hint）か
//   新しいプログラム（毎コマ組み直す知らせ）として、もう数えられる。
mod Render3d.ScenePlan.MaterialIntern {
    import java.lang.Object
    import java.lang.ref.WeakReference
    import java.util.HashMap
    import java.util.Objects

    /// 木 1 つの控え。tree = 初めに見た値（木と Lazy を借りる元）・variants = この木で欄の違う値（最近使った順・variantLimit() 個まで）。
    pub type alias TreeEntry = { tree = Scene3d.MaterialFields, variants = Ref[List[Scene3d.MaterialFields], Static] }

    /// refs = 受け取った材質の値（参照）→ 置き換えた値（IdentityCache の 2 世代・コマの終わりに進める）・
    /// now と before = spec の名前 → その名前の木の控えの列（List[TreeEntry]）の 2 世代・counts = [now の木の数]。
    pub type alias MaterialIntern = {
        refs = IdentityCache.IdentityCache, now = Ref[HashMap[Object, Object], Static], before = Ref[HashMap[Object, Object], Static], counts = Array[Int32, Static]
    }

    pub def fresh(): MaterialIntern \ IO =
        { refs = IdentityCache.fresh(), now = Ref.fresh(Static, new HashMap()), before = Ref.fresh(Static, new HashMap()), counts = Array#{0} @ Static }

    /// 1 つの世代に置く木の数の上限（2 つの世代を合わせて 256 個まで）。
    // WhyNot: 上限を設けずに控えない — 時刻を Const に書き込んだ木のように毎コマ違う木を作るゲームで、表が増え続ける。
    pub def generationLimit(): Int32 = 128

    /// 1 つの木に控える、欄の違う値の数。
    // WhyNot: 欄の違う値を木の数に数えない — 毎コマ withParams で値を替える正しい書き方が、ほかの材質の木を表から押し出す。
    def variantLimit(): Int32 = 8

    /// m を、前に見た同じ中身の値にする（初めての木なら m のまま表に入れる）。
    pub def internOf(t: MaterialIntern, m: Scene3d.MaterialFields): Scene3d.MaterialFields \ IO =
        let key = unchecked_cast(m as Object);
        match IdentityCache.lookup(t#refs, key) {
            case Some(found) => unchecked_cast(found as Scene3d.MaterialFields)
            case None        =>
                let made = canonicalOf(t, m);
                // WhyNot: put を値の捨てられる文にしない — 純粋と見える文は消され、控えへ入らず毎回木を比べる。控えた値を返す。
                IdentityCache.put(t#refs, key, unchecked_cast(made as Object)); made
        }

    // WhyNot: shaderHash を鍵にしない — 新しい値の木を hash で 1 回たどり、tex の名前の表と途中の値を割り当てる（森の水で 1 コマ約 90 KB）。
    //   名前ごとに分けた列を木の比べでたどれば、違う木は途中で抜け、置き換えた値は前の値の shaderHash を借りるので hash を求めない。
    def canonicalOf(t: MaterialIntern, m: Scene3d.MaterialFields): Scene3d.MaterialFields \ IO =
        let key = unchecked_cast(m#spec#name as Object);
        match findIn(Ref.get(t#now), key, m) {
            case Some(e) => variantOf(e, m)
            case None    => match findIn(Ref.get(t#before), key, m) {
                case Some(e) => takeFromBefore(t, key, e); addTree(t, key, e); variantOf(e, m)
                case None    => addTree(t, key, { tree = m, variants = Ref.fresh(Static, m :: Nil) }); m
            }
        }

    /// table の key の列で m と同じ木の控え（無ければ None）。
    def findIn(table: HashMap[Object, Object], key: Object, m: Scene3d.MaterialFields): Option[TreeEntry] \ IO =
        let found = table.get(key);
        if (Objects.isNull(found)) None
        else List.find(e -> isSameTree(e#tree, m), unchecked_cast(found as List[TreeEntry]))

    def isSameTree(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool =
        ShaderGen.Internal.SpecKey.eqMaterialExact(a#spec, a#emission, a#metallicRoughnessShade, b#spec, b#emission, b#metallicRoughnessShade)

    /// e の木で m と欄の同じ値（無ければ e の木と Lazy を借りた m を作って控える）。使った値を列の頭へ動かす。
    def variantOf(e: TreeEntry, m: Scene3d.MaterialFields): Scene3d.MaterialFields \ IO =
        let known = Ref.get(e#variants);
        match List.find(v -> isSameSurface(v, m), known) {
            case Some(v) =>
                Ref.put(v :: List.filter(x -> not isSameObject(x, v), known), e#variants); v
            case None    =>
                let made = withTreeOf(e#tree, m);
                Ref.put(List.take(variantLimit(), made :: known), e#variants); made
        }

    def isSameObject(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool \ IO =
        new WeakReference(unchecked_cast(a as Object)).refersTo(unchecked_cast(b as Object))

    /// 1 つ前の世代の key の列から e を外す（今の世代へ移す前に）。
    def takeFromBefore(t: MaterialIntern, key: Object, e: TreeEntry): Unit \ IO =
        let before = Ref.get(t#before);
        let rest = List.filter(x -> not isSameObject(x#tree, e#tree), unchecked_cast(before.get(key) as List[TreeEntry]));
        discard before.put(key, unchecked_cast(rest as Object))

    /// e を今の世代の key の列へ足す（今の世代が上限なら先に世代を進める）。
    def addTree(t: MaterialIntern, key: Object, e: TreeEntry): Unit \ IO =
        if (Array.get(0, t#counts) >= generationLimit()) rotate(t) else ();
        let now = Ref.get(t#now);
        let found = now.get(key);
        let known: List[TreeEntry] = if (Objects.isNull(found)) Nil else unchecked_cast(found as List[TreeEntry]);
        discard now.put(key, unchecked_cast((e :: known) as Object));
        Array.put(Array.get(0, t#counts) + 1, 0, t#counts)

    def rotate(t: MaterialIntern): Unit \ IO =
        Ref.put(Ref.get(t#now), t#before);
        Ref.put(new HashMap(), t#now);
        Array.put(0, 0, t#counts)

    /// m の木と Lazy を c の物にした値。木の外の欄（params・cutout・kind を決める欄）は m のまま。
    def withTreeOf(c: Scene3d.MaterialFields, m: Scene3d.MaterialFields): Scene3d.MaterialFields =
        { spec = c#spec, emission = c#emission, metallicRoughnessShade = c#metallicRoughnessShade, shaderHash = c#shaderHash, texReads = c#texReads, seesThrough = c#seesThrough | m }

    /// 木の外の欄が全部同じか（木は呼ぶ前に比べてある）。欄の一覧は TestMaterialIntern の閉じたパターンが見張る（欄を足すとテストのコンパイルが止まる）。
    // WhyNot: 欄を比べ漏らして同じと答えない — 置き換えた値で描くので、比べ漏らした欄（両面・半透明・風）の違う物が別の材質で描かれる。
    // WhyNot: ここで閉じたパターンで開かない — 欄の多い record を開くと欄ごとに残りの record を作り直し、置いた物ごとに数 KB を割り当てる。
    def isSameSurface(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool =
        a#cutout == b#cutout and a#blend == b#blend and a#doubleSided == b#doubleSided and a#emissionIntensity == b#emissionIntensity
            and a#maxMipLevels == b#maxMipLevels and a#screenAoOnBlend == b#screenAoOnBlend and a#decal == b#decal and a#cutoutThreshold == b#cutoutThreshold
            and a#transmissionFresnel == b#transmissionFresnel and a#wrap == b#wrap and a#reflections == b#reflections and a#params == b#params
            and isSameNormalMap(a#normalMap, b#normalMap) and isSameMetallicRoughness(a#metallicRoughness, b#metallicRoughness)
            and isSameOcclusion(a#occlusion, b#occlusion) and isSameWind(a, b) and isSameNormalFlows(a, b)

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

    def isSameWind(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool = match (a#worldPositionOffset, b#worldPositionOffset) {
        case (None, None)       => true
        case (Some(_), Some(_)) => Scene3d.Internal.Wind.uniformOf(a) == Scene3d.Internal.Wind.uniformOf(b)
        case _                  => false
    }

    def isSameNormalFlows(a: Scene3d.MaterialFields, b: Scene3d.MaterialFields): Bool = match (a#normalFlows, b#normalFlows) {
        case (None, None)       => true
        case (Some(_), Some(_)) => Scene3d.Internal.NormalLayers.keyOf(a) == Scene3d.Internal.NormalLayers.keyOf(b)
        case _                  => false
    }

    /// コマの終わりに 1 回: 参照の控えの世代を進める。
    pub def endFrame(t: MaterialIntern): Unit \ IO = IdentityCache.advance(t#refs)
}
