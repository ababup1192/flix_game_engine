// 前のコマの batch の分け方を控え、置いた物の少しの増減や材質の変化なら分け直さずに使う（使う側は Render3d.ScenePlan.frameBatches）。
pub mod Render3d.ScenePlan.LayoutCache {
    use Render3d.{MeshDraw}
    use Render3d.Batch.{isSkinned}
    use Render3d.ScenePlan.{Grouping, Placement}
    use Render3d.ScenePlan.Reuse.{ReuseKey}
    use Render3d.ScenePlan.SpanOrder.{SpanLayout}
    import java.lang.Object
    import java.lang.ref.WeakReference

    /// 静止した物は draw も借りる。位置や色だけが変わった物は batch 内の番号だけを借りる。
    /// 前のコマの Tables・問い合わせ番号・カメラは保持しない。
    pub type alias LayoutKey = { fields = WeakReference[Object], mesh = WeakReference[Object], material = WeakReference[Object] }
    // 色の作業配列は emitSpans が要素を members に移すまでだけ使う。照合元の draws は書き換えない。
    pub type alias SavedLayout = { scratch = Array[MeshDraw, Global], placements = Array[Placement, Global], keys = Array[LayoutKey, Global], draws = Array[MeshDraw, Global], layout = SpanLayout, reuseKey = ReuseKey, bindings = Array[Int32, Global] }
    // テスト・診断でだけ集計する。色と影で別々に持ち、インスタンスのループ内では数えない。
    pub type alias LayoutStats = { hits = Int32, bypass = Int32, cold = Int32, conditions = Int32, resized = Int32, members = Int32 }
    pub def isSmallLayout(n: Int32): Bool = n < 16

    pub enum SmallLayout {
        case Ready, Missed, Wait(Int32)
    }

    pub type alias LayoutCache = { small = Ref[SmallLayout, Global], stats = Option[Ref[LayoutStats, Global]], previous = Ref[Option[SavedLayout], Global], current = Ref[Option[SavedLayout], Global] }

    pub def freshLayoutCache(): LayoutCache \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { small = Ref.fresh(Global, SmallLayout.Ready), stats = None, previous = Ref.fresh(Global, None), current = Ref.fresh(Global, None) }
    }

    pub def rotateLayout(cache: LayoutCache): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let current = Ref.get(cache#current);
        match Ref.get(cache#small) {
            case SmallLayout.Wait(left) if left > 1 => Ref.put(SmallLayout.Wait(left - 1), cache#small)
            case SmallLayout.Ready => ()
            case SmallLayout.Missed if Option.exists(s -> isSmallLayout(Array.length(s#draws)), current) => ()
            case _ => Ref.put(SmallLayout.Ready, cache#small)
        };
        Ref.put(current, cache#previous);
        Ref.put(None, cache#current)
    }

    // 少数で配置の変化が続くと、毎回の照合と保存の方が分け直すより高い。色と影は別々に休む。
    pub def shouldSaveSmall(cache: LayoutCache, previous: Option[SavedLayout]): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        // 大きな場面の前に小さい場面があると、直後に上書きされる照合用の配列が毎コマできる。
        if (Option.exists(s -> not isSmallLayout(Array.length(s#draws)), previous)) false
        else match Ref.get(cache#small) {
            case SmallLayout.Wait(_) => false
            case SmallLayout.Missed => {
                Ref.put(SmallLayout.Wait(30 + 1), cache#small);
                false
            }
            case SmallLayout.Ready => {
                if (Option.nonEmpty(previous)) Ref.put(SmallLayout.Missed, cache#small) else ();
                true
            }
        }
    }

    pub def isPlain(f: Scene3d.InstanceFields): Bool = Option.isEmpty(f#pose) and Option.isEmpty(f#lightmap)

    // WhyNot: 参照の比較ごとに WeakReference を作らない。1 万体だと色と影で 1 コマ 5 万個になる。
    @DontInline
    pub def layoutKeyOf(d: MeshDraw): LayoutKey \ IO =
        let f = d#fields;
        { fields = new WeakReference(unchecked_cast(f as Object)), mesh = new WeakReference(unchecked_cast(f#mesh as Object)),
          material = new WeakReference(materialRefOf(f)) }

    def materialRefOf(f: Scene3d.InstanceFields): Object = match f#material {
        case None    => unchecked_cast(f#mesh as Object)
        case Some(m) => unchecked_cast(m as Object)
    }

    pub def refreshFrom(g: Grouping, old: SavedLayout, items: List[Scene3d.Instance3d], draws: Array[MeshDraw, Global],
                    shadow: Bool, i: Int32): Option[(Int32, List[Scene3d.Instance3d])] \ IO = match items {
        case Nil => None
        case item :: rest =>
            if (refreshOne(g, old, item, draws, shadow, i)) refreshFrom(g, old, rest, draws, shadow, i + 1)
            else Some((i, items))
    }

    // 先頭が動くと材質の問い合わせ順や描画順が変わり得る。既存の候補に後から加わる物だけを許す。
    // 候補の走査が二乗にならないよう、種類が多い場面では通常の分類に戻す。
    pub def adaptLayout(g: Grouping, old: SavedLayout, tail: List[Scene3d.Instance3d], shadow: Bool, n: Int32, start: Int32,
                    prefix: Array[MeshDraw, Global]):
        Option[(SavedLayout, Array[MeshDraw, Global])] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let heads = old#layout#heads;
        if (Array.length(heads) > 16 or Array.exists(i -> i >= n, heads)) None
        else {
            let draws = if (start == 0) Array.empty(Global, n) else prefix;
            let groups = Array.empty(Global, n);
            let keys = Array.empty(Global, n);
            let source = Array.empty(Global, n);
            if (start > 0) {
                Array.copyInto(srcPos = 0, dstPos = 0, len = start, src = old#keys, keys);
                Array.copyInto(srcPos = 0, dstPos = 0, len = start, src = old#draws, source);
                Array.copyInto(srcPos = 0, dstPos = 0, len = start, src = old#layout#groupOf, groups)
            } else ();
            if (not adaptFrom(g, old, tail, shadow, draws, groups, keys, source, start)) None
            else {
                let placements = if (shadow) old#placements else Array.map(Global, k ->
                    Array.get(Array.get(k, heads), old#placements), groups);
                let saved = { layout = { heads = heads, groupOf = groups }, placements = placements, draws = source,
                              scratch = if (shadow) old#scratch else draws, keys = keys | old };
                Some((saved, draws))
            }
        }
    }

    def adaptFrom(g: Grouping, old: SavedLayout, items: List[Scene3d.Instance3d], shadow: Bool, draws: Array[MeshDraw, Global],
                  groups: Array[Int32, Global], keys: Array[LayoutKey, Global], source: Array[MeshDraw, Global], i: Int32): Bool \ IO =
        unsafe { Read[Global], Write[Global] } as IO {
            match items {
                case Nil => true
                case item :: rest =>
                    let prev = if (i < Array.length(old#draws)) Array.get(i, old#layout#groupOf) else -1;
                    let srcIndex =
                        if (prev >= 0 and refreshOne(g, old, item, draws, shadow, i)) i
                        else if (prev >= 0 and Array.get(prev, old#layout#heads) == i) -1
                        else {
                            let f = Scene3d.instanceFieldsOf(item);
                            let h = if (isPlain(f)) repeatHead(old, f, shadow, i, 0) else -1;
                            if (h >= 0) Array.put({ fields = f, pose = None, poseRow = 0, culled = not shadow and (g#outside)(item) }, i, draws) else ();
                            h
                        };
                    if (srcIndex < 0) false
                    else {
                        // 参照の照合に使う鍵と元の draw は対で残す。今の位置を元の鍵と組ませると、位置が戻ったときに誤る。
                        Array.put(Array.get(srcIndex, old#keys), i, keys);
                        Array.put(Array.get(srcIndex, old#draws), i, source);
                        Array.put(Array.get(srcIndex, old#layout#groupOf), i, groups);
                        adaptFrom(g, old, rest, shadow, draws, groups, keys, source, i + 1)
                    }
            }
        }

    // 影は材質を使わず、骨のない同じ形をまとめる。色では半透明など個別に描く物を除く。
    def repeatHead(old: SavedLayout, f: Scene3d.InstanceFields, shadow: Bool, i: Int32, k: Int32): Int32 \ IO =
        unsafe { Read[Global], Write[Global] } as IO {
            if (k >= Array.length(old#layout#heads)) -1
            else {
                let h = Array.get(k, old#layout#heads);
                let key = Array.get(h, old#keys);
                if (h < i and key#mesh.refersTo(unchecked_cast(f#mesh as Object)) and
                    isPlain(Array.get(h, old#draws)#fields) and
                    (shadow or (Array.get(h, old#placements)#key >= 0 and key#material.refersTo(materialRefOf(f))))) h
                else repeatHead(old, f, shadow, i, k + 1)
            }
        }

    // WhyNot: 影は isShadowCasting で選び直した後なので、材質が変わっただけなら分け直さない。
    @DontInline
    def refreshOne(g: Grouping, old: SavedLayout, item: Scene3d.Instance3d, draws: Array[MeshDraw, Global], shadow: Bool, i: Int32): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let key = Array.get(i, old#keys);
        let f = Scene3d.instanceFieldsOf(item);
        if (key#fields.refersTo(unchecked_cast(f as Object))) {
            let draw = Array.get(i, old#draws);
            Array.put(if (shadow) draw else Render3d.ScenePlan.SpanOrder.drawWithCulled((g#outside)(item), draw), i, draws);
            true
        } else if (key#mesh.refersTo(unchecked_cast(f#mesh as Object)) and (shadow or key#material.refersTo(materialRefOf(f)))
                   and Option.isEmpty(f#lightmap)) {
            // WhyNot: pose の有無だけで分けない — ジョイント数が合わない姿勢では描くプログラムが変わる。
            let pose = Scene3d.skinningOf(item);
            if (Option.nonEmpty(pose) != isSkinned(Array.get(i, old#draws)) or (Option.nonEmpty(f#pose) and Option.isEmpty(pose))) false
            else {
                Array.put({ fields = f, pose = pose, poseRow = 0, culled = not shadow and (g#outside)(item) }, i, draws);
                true
            }
        } else false
    }
}
