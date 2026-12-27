// Render.Internal.MultiMeshItem — 群れ（Render.Item.MultiMesh2d）を item として扱う所: 置いた時の値・升目への書き直し・外形・絵の名前の付け替え。
// ゲームからは呼ばない（Render の中身）。群れの中身そのものは engine の MultiMesh2d。

/// 木の中での群れ 1 つは 1 枚の多角形と同じ扱い: rotation と scale は群れ全体を置き場所 at を軸に回す・縮める値
/// （1 匹ごとの回転・大きさは MultiMesh2d の withRotations・withScales が持つ）。tint が Some なら 1 匹ごとの色を捨てて全部その色。
pub mod Render.Internal.MultiMeshItem {

    pub type alias Group = { mesh = MultiMesh2d.MultiMesh2d, zIndex = Int32, tint = Option[Color], alpha = Float64,
                             blend = DrawCmd.BlendMode, scale = Float64, rotation = Float64 }

    /// mm を z に置く群れ（回転なし・等倍・不透明・Normal）。
    pub def make(mm: MultiMesh2d.MultiMesh2d, zIndex: Int32): Group =
        { mesh = mm, zIndex = zIndex, tint = None, alpha = 1.0, blend = DrawCmd.BlendMode.Normal, scale = 1.0, rotation = 0.0 }

    /// 群れの匹の数。
    pub def countOf(g: Group): Int32 = Vector.length(MultiMesh2d.fieldsOf(g#mesh)#xs)

    /// 群れの絵の名前。
    pub def textureOf(g: Group): String = MultiMesh2d.fieldsOf(g#mesh)#texture

    /// items から群れ（Clipped の中も）を外した列と、外した数。多角形しか焼けない静的層へ渡す前に使う。
    pub def withoutGroups(items: List[Render.PlacedItem]): (List[Render.PlacedItem], Int32) =
        let kept = items |> List.filter(placed -> not isGroup(placed#item));
        (kept, List.length(items) - List.length(kept))

    def isGroup(item: Render.Item): Bool = Option.nonEmpty(Render.asMultiMesh2d(Render.leafOf(item)))

    /// 速い道（描き手へ列のまま渡す道）に乗る群れ 1 つ。at = 置き場所・clip = Clipped の入れ子を交差した矩形。
    pub type alias Fast = { at = Vec2.Vec2, clip = Option[Rect2.Rect2], group = Group }

    /// partitionMultiMeshes の答え。fast は items の順・rest は速い道の群れを外した items・fallen は今の道に残した群れの（絵の名前・z）。
    pub type alias Partition = { fast = List[Fast], rest = List[Render.PlacedItem], fallen = List[(String, Int32)] }

    /// 群れを、速い道（Drawable に広げず列のまま描き手へ渡す道）と今の道（1 匹ずつ Drawable にして sprites の列へ入れる道）に分ける。
    /// 同じ z の後ろに Drawable を作る item（Sprite・Box・Text・Shader）がある群れは今の道に残す — 描き手は群れを同 z の sprites の後ろに置くので、
    /// 後ろに Sprite がある群れを速い道に乗せると、item の順と描く前後が入れ替わる。Poly・Scene3d は別の列で群れの後ろに来るので落とさない。
    /// items を前から 1 巡する。群れが無ければ items のまま返す。純粋（知らせは呼ぶ側が fallen を見て出す）。
    // WhyNot: Drawable を作る item に迷うものは作る側に倒す — 倒す先は今の道で、絵も前後も今と同じになる。
    pub def partitionMultiMeshes(items: List[Render.PlacedItem]): Partition =
        if (not List.exists(placed -> isGroup(placed#item), items)) { fast = Nil, rest = items, fallen = Nil }
        else region rc {
            let fallen: MutList[(String, Int32), rc] = MutList.empty(rc);
            let waiting = scanGroups(items, 0, Map.empty(), fallen);
            let keep = waiting |> Map.foldLeft((acc, gs) -> gs |> List.foldLeft((s, g) -> Set.insert(fst(g), s), acc), Set.empty());
            let fast: MutList[Fast, rc] = MutList.empty(rc);
            let rest: MutList[Render.PlacedItem, rc] = MutList.empty(rc);
            splitKept(items, 0, keep, fast, rest);
            { fast = MutList.toList(fast), rest = MutList.toList(rest), fallen = MutList.toList(fallen) }
        }

    /// items を前から 1 巡し、z ごとに「後ろをまだ見ていない群れ」（位置・絵の名前）を溜める。Drawable を作る item に出会ったら、
    /// その z の待ちの群れを全部 fallen へ移す。返すのは最後まで待ちに残った群れ（= 速い道）。
    // WhyNot: 末尾を呼び出しで終えないのは、匹でなく item の数だけ回るこのループを JIT の対象に保つため（docs/performance.md の 13 節）。
    @DontInline
    def scanGroups(items: List[Render.PlacedItem], idx: Int32, waiting: Map[Int32, List[(Int32, String)]],
                   fallen: MutList[(String, Int32), rc]): Map[Int32, List[(Int32, String)]] \ Read[rc] + Write[rc] =
        match items {
            case Nil                => waiting
            case placed :: following => scanGroups(following, idx + 1, scanItem(placed#item, idx, waiting, fallen), fallen)
        }

    def scanItem(item: Render.Item, idx: Int32, waiting: Map[Int32, List[(Int32, String)]],
                 fallen: MutList[(String, Int32), rc]): Map[Int32, List[(Int32, String)]] \ Read[rc] + Write[rc] =
        match item {
            case Render.Item.MultiMesh2d(g) => Map.insertWith((added, held) -> List.append(held, added), g#zIndex, (idx, textureOf(g)) :: Nil, waiting)
            case Render.Item.Sprite(s)      => dropWaiting(s#zIndex, waiting, fallen)
            case Render.Item.Box(b)         => dropWaiting(b#zIndex, waiting, fallen)
            case Render.Item.Text(t)        => dropWaiting(t#zIndex, waiting, fallen)
            case Render.Item.Styled(s)      => dropWaiting(s#zIndex, waiting, fallen)
            case Render.Item.Shader(s)      => dropWaiting(s#zIndex, waiting, fallen)
            case Render.Item.Clipped(_)     => scanItem(Render.leafOf(item), idx, waiting, fallen)
            // WhyNot: Poly・Scene3d は待ちを落とさない — 別の列で群れの後ろに描くので、z が同じでも群れの前後は変わらない（partitionMultiMeshes の doc）。
            case Render.Item.Poly(_)        => waiting
            case Render.Item.Scene3d(_)     => waiting
        }

    /// z で待っている群れを今の道へ落とす（待ちが空の間は Map を引かない）。
    def dropWaiting(z: Int32, waiting: Map[Int32, List[(Int32, String)]], fallen: MutList[(String, Int32), rc]):
            Map[Int32, List[(Int32, String)]] \ Read[rc] + Write[rc] =
        if (Map.isEmpty(waiting)) waiting
        else match Map.get(z, waiting) {
            case None     => waiting
            case Some(gs) =>
                List.forEach(g -> MutList.push((snd(g), z), fallen), gs);
                Map.remove(z, waiting)
        }

    /// 位置が keep にある群れを fast へ、ほかを rest へ（どちらも items の順）。
    // WhyNot: 末尾を呼び出しで終えないのは scanGroups と同じ。
    @DontInline
    def splitKept(items: List[Render.PlacedItem], idx: Int32, keep: Set[Int32], fast: MutList[Fast, rc],
                  rest: MutList[Render.PlacedItem, rc]): Unit \ Read[rc] + Write[rc] =
        match items {
            case Nil                 => ()
            case placed :: following =>
                match (if (Set.memberOf(idx, keep)) fastOf(placed) else None) {
                    case Some(f) => MutList.push(f, fast)
                    case None    => MutList.push(placed, rest)
                };
                splitKept(following, idx + 1, keep, fast, rest)
        }

    def fastOf(placed: Render.PlacedItem): Option[Fast] =
        let (leaf, clip) = Render.unwrapClip(placed#item, None);
        Render.asMultiMesh2d(leaf) |> Option.map(g -> { at = placed#at, clip = clip, group = g })

    /// 速い道の群れ 1 つぶんの描画依頼。絵の寸法は切り出しのある群れだけ textureInfoOf で引く（引けなければ全体 × 大きさ。今の道と同じ）。
    pub def toRenderCmd(textureInfoOf: String -> Option[GameEngine.TextureInfo] \ ef, fast: Fast): DrawCmd.MultiMesh2dRenderCmd \ ef =
        let g = fast#group;
        let f = MultiMesh2d.fieldsOf(g#mesh);
        let info = if (Option.isEmpty(f#sourceRect)) None else textureInfoOf(f#texture);
        let (uvOffset, uvScale) = Render.Internal.Extract.regionUv(f#sourceRect, info);
        let (regionSize, textureSize) = match (f#sourceRect, info) {
            case (Some(rect), Some(ti)) => (Some(rect#size), Some({ x = ti#width, y = ti#height }))
            case _                      => (None, None)
        };
        { mesh = g#mesh, texture = f#texture, uvOffset = uvOffset, uvScale = uvScale, regionSize = regionSize, textureSize = textureSize,
          tint = g#tint, alpha = g#alpha, blend = g#blend, zIndex = g#zIndex, position = fast#at, scale = g#scale, rotation = g#rotation,
          clip = fast#clip }

    /// 絵の名前を name に替えた群れ（1 匹ごとの値はそのまま。名前が同じなら作り直さない）。
    // WhyNot: 名前を替える pub を MultiMesh2d に足さない — 替わるのは Pass の読み替えの時だけで、その時だけ境界を出し直せば足りる。
    pub def withTexture(name: String, g: Group): Group =
        if (name == textureOf(g)) g
        else { mesh = rebuilt(name, MultiMesh2d.fieldsOf(g#mesh)#xs, MultiMesh2d.fieldsOf(g#mesh)#ys, g#mesh) | g }

    /// xs・ys と絵の名前を差し替え、ほかの 1 匹ごとの値は引き継いだ群れ（中心の境界を出し直す）。
    def rebuilt(texture: String, xs: Vector[Float64], ys: Vector[Float64], mm: MultiMesh2d.MultiMesh2d): MultiMesh2d.MultiMesh2d =
        let f = MultiMesh2d.fieldsOf(mm);
        let base = MultiMesh2d.build(texture, f#sourceRect, xs, ys) |> MultiMesh2d.withRotations(f#rotations);
        let scaled = if (Vector.isEmpty(f#scales)) base else MultiMesh2d.withScales(f#scales, base);
        match f#colors {
            case Some(v) => MultiMesh2d.withColors(i -> colorAt(v, i), scaled)
            case None    => scaled
        }

    def colorAt(v: Vector[Float64], i: Int32): Color =
        if (Vector.length(v) >= i * 3 + 3) Color.rgb(Vector.get(i * 3, v), Vector.get(i * 3 + 1, v), Vector.get(i * 3 + 2, v))
        else Color.rgb(1.0, 1.0, 1.0)

    /// 位置を升目に載せる。at は newAt へ動く（snappedAll は round(at)・単体の snapped は at を知らないので (0, 0) のまま）。
    /// 描く時の位置 newAt + s·R(r)·(x', y') が、元の 1 匹の位置 at + s·R(r)·(x, y) を升目へ丸めた点に合うよう、群れの中の位置を書き直す。
    /// 丸めがカメラの前に来るので、後から掛かるカメラ・movedAll は N 個の Sprite と同じ順で効く。
    /// 回転 0・大きさ 1（Render.multiMesh2d で置いた直後）なら割り算は 1.0 での割り算で、ビット単位で Sprite と等しい。
    pub def snapped(step: Float64, at: Vec2.Vec2, newAt: Vec2.Vec2, g: Group): Group =
        if (g#scale == 0.0) g
        else {
            let f = MultiMesh2d.fieldsOf(g#mesh);
            let n = Vector.length(f#xs);
            let turns = Num.tau() * g#rotation;
            let c = Num.cos(turns);
            let sn = Num.sin(turns);
            let (xs, ys) = region rc {
                let outX = Array.repeat(rc, n, 0.0);
                let outY = Array.repeat(rc, n, 0.0);
                bakeFrom(outX, outY, f#xs, f#ys, { step = step, at = at, newAt = newAt, scale = g#scale, c = c, sn = sn }, 0, n);
                (Array.toVector(outX), Array.toVector(outY))
            };
            { mesh = rebuilt(f#texture, xs, ys, g#mesh) | g }
        }

    def bakeFrom(outX: Array[Float64, r], outY: Array[Float64, r], xs: Vector[Float64], ys: Vector[Float64],
                 look: { step = Float64, at = Vec2.Vec2, newAt = Vec2.Vec2, scale = Float64, c = Float64, sn = Float64 },
                 i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) () else { bakeOne(outX, outY, xs, ys, look, i); bakeFrom(outX, outY, xs, ys, look, i + 1, n) }

    // WhyNot: 末尾を呼び出しで終えない — 匹の数だけ回る bakeFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    @DontInline
    def bakeOne(outX: Array[Float64, r], outY: Array[Float64, r], xs: Vector[Float64], ys: Vector[Float64],
                look: { step = Float64, at = Vec2.Vec2, newAt = Vec2.Vec2, scale = Float64, c = Float64, sn = Float64 },
                i: Int32): Unit \ Write[r] =
        let x = Vector.get(i, xs);
        let y = MultiMesh2d.valueAt(ys, i, 0.0);
        let px = look#at#x + look#scale * (x * look#c - y * look#sn);
        let py = look#at#y + look#scale * (x * look#sn + y * look#c);
        let snapped = Render.snapVec(look#step, { x = px, y = py });
        let vx = snapped#x - look#newAt#x;
        let vy = snapped#y - look#newAt#y;
        Array.put((vx * look#c + vy * look#sn) / look#scale, i, outX);
        Array.put((vy * look#c - vx * look#sn) / look#scale, i, outY);
        ()

    /// 群れを覆う矩形（回転は無視せず、絵 1 枚の対角の半分 × 最大の大きさ × 群れの大きさで広げる）。
    /// base は絵 1 枚の大きさ（切り出しの大きさ・無ければ絵の寸法・引けなければ 0）。0 匹は at の 1 点。
    pub def aabb(at: Vec2.Vec2, base: Vec2.Vec2, g: Group): Rect2.Rect2 =
        match MultiMesh2d.fieldsOf(g#mesh)#positionBounds {
            case None    => { position = at, size = Vec2.zero() }
            case Some(b) =>
                let turns = Num.tau() * g#rotation;
                let c = Num.cos(turns);
                let sn = Num.sin(turns);
                let corner = (x: Float64, y: Float64) -> ({ x = at#x + g#scale * (x * c - y * sn), y = at#y + g#scale * (x * sn + y * c) }: Vec2.Vec2);
                let lo = b#position;
                let hi = Vec2.add(b#position, b#size);
                let a = corner(lo#x, lo#y);
                let bb = corner(hi#x, lo#y);
                let cc = corner(lo#x, hi#y);
                let d = corner(hi#x, hi#y);
                let minX = Float64.min(Float64.min(a#x, bb#x), Float64.min(cc#x, d#x));
                let maxX = Float64.max(Float64.max(a#x, bb#x), Float64.max(cc#x, d#x));
                let minY = Float64.min(Float64.min(a#y, bb#y), Float64.min(cc#y, d#y));
                let maxY = Float64.max(Float64.max(a#y, bb#y), Float64.max(cc#y, d#y));
                let reach = 0.5 * Num.sqrt(base#x * base#x + base#y * base#y) * MultiMesh2d.fieldsOf(g#mesh)#maxScale * Float64.abs(g#scale);
                { position = { x = minX - reach, y = minY - reach }, size = { x = maxX - minX + 2.0 * reach, y = maxY - minY + 2.0 * reach } }
        }
}
