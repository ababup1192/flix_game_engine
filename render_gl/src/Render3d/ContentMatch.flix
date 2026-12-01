// Render3d.ContentMatch — 中身の鍵（ContentHash の 64 bit）で引き当てた表の物（形・絵・batch の候補）が、聞いた値と同じ中身かを確かめる。
// 参照が同じなら比べない。違えば、前に同じと確かめた組（聞いた値 → 控えの値。2 世代）を引き、それにも無ければ中身を比べて控える。
// Render3d.MeshTable・Render3d.TextureTable3d・Render3d.ScenePlan の候補分けが使う。
mod Render3d.ContentMatch {
    import java.lang.ref.WeakReference
    import java.lang.Object
    import java.util.IdentityHashMap
    import java.util.Objects

    /// 同じ中身と確かめた組（聞いた値 → 控えの値。どちらも参照）を 2 世代で持つ: now = 今の世代・before = 1 つ前の世代・gen = now の世代（要素 1 つ）。
    /// 世代を進める時に before を捨てて now を before にするので、2 世代続けて聞かなかった組は落ちる。値は作った後に変わらないので、同じ参照の組なら答えも同じ。
    pub type alias Checked = { now = Ref[IdentityHashMap[Object, Object], Static], before = Ref[IdentityHashMap[Object, Object], Static], gen = Array[Int64, Static] }

    pub def fresh(): Checked \ IO =
        { now = Ref.fresh(Static, new IdentityHashMap()), before = Ref.fresh(Static, new IdentityHashMap()), gen = Array#{0i64} @ Static }

    /// 1 世代に控える組の上限（超えた分は控えずに毎回比べる）。
    pub def limit(): Int32 = 4096

    /// 世代を 1 つ進める（描き手の画面のコマの終わりに 1 回）。
    pub def advance(c: Checked): Unit \ IO =
        Ref.put(Ref.get(c#now), c#before);
        Ref.put(new IdentityHashMap(), c#now);
        Array.put(Array.get(0, c#gen) + 1i64, 0, c#gen)

    /// 世代を gen まで進める（gen が今の世代以下なら何もしない・2 つ以上進んだら両方の世代を捨てる）。
    // WhyNot: gen が今より小さい時に戻さない — Pass の場面は画面のコマの 1 つ前の世代で表を引く。
    pub def advanceTo(c: Checked, gen: Int64): Unit \ IO =
        let current = Array.get(0, c#gen);
        if (gen <= current) ()
        else if (gen == current + 1i64) advance(c)
        else {
            Ref.put(new IdentityHashMap(), c#before);
            Ref.put(new IdentityHashMap(), c#now);
            Array.put(gen, 0, c#gen)
        }

    /// 控えの値 rep と聞いた値 asked が同じ中身か（sameContent(rep, asked) は参照が違い、控えにも無い時だけ呼ぶ）。
    pub def isSame(c: Checked, rep: Object, asked: Object, sameContent: (Object, Object) -> Bool \ IO): Bool \ IO =
        if (isSameObject(rep, asked) or wasChecked(c, asked, rep)) true
        else if (sameContent(rep, asked)) { note(c, asked, rep); true }
        else false

    /// 弱い参照 rep の先の値と asked が同じ中身か（先の値が捨てられていたら偽）。先の値そのものを聞いたら keep する。
    pub def isSameWeak(c: Checked, rep: WeakReference[Object], asked: Object, sameContent: (Object, Object) -> Bool \ IO): Bool \ IO =
        if (rep.refersTo(asked)) { keep(c, asked); true }
        else {
            let held = rep.get();
            not Objects.isNull(held) and isSame(c, held, asked, sameContent)
        }

    /// 弱い参照で控える値 value を、2 世代の間は捨てさせない（今の世代に value → value の組を置く）。
    // WhyNot: 控えの値を弱い参照だけで持たない — 中身の同じ値をコマごとに作り直すゲームで、前のコマの値が先に捨てられると比べる相手が無く、毎コマ GPU へ上げ直す。
    pub def keep(c: Checked, value: Object): Unit \ IO =
        let now = Ref.get(c#now);
        if (Objects.isNull(now.get(value)) and now.size() < limit()) discard now.put(value, value) else ()

    /// 弱い参照 rep の先の値が捨てられたか。
    pub def isGone(rep: WeakReference[Object]): Bool \ IO = Objects.isNull(rep.get())

    /// asked を指す弱い参照。
    pub def weakOf(asked: Object): WeakReference[Object] \ IO = new WeakReference(asked)

    // WhyNot: Objects.equals で比べない — Flix の値が equals を中身の比べにした時に、中身を辿る比べへ黙って戻る（Render3d.ScenePlan.isSameObject と同じ）。
    def isSameObject(a: Object, b: Object): Bool \ IO = new WeakReference(a).refersTo(b)

    def wasChecked(c: Checked, asked: Object, rep: Object): Bool \ IO =
        let found = Ref.get(c#now).get(asked);
        if (not Objects.isNull(found) and isSameObject(found, rep)) true
        else {
            let old = Ref.get(c#before).get(asked);
            if (not Objects.isNull(old) and isSameObject(old, rep)) { note(c, asked, rep); true } else false
        }

    def note(c: Checked, asked: Object, rep: Object): Unit \ IO =
        let now = Ref.get(c#now);
        if (now.size() < limit()) discard now.put(asked, rep) else ()
}
