// 色と影で共有する候補の順序付け。計画や光源の状態には依存しない。
mod Render3d.ScenePlan.SpanOrder {
    use Render3d.{MeshDraw}

    /// 物ごとの候補の番号と候補ごとの頭の物（どちらも間引く物によらない）。groupOf = 物の候補の番号・heads = 候補の頭の物の番号（候補の中で一番前の物）。
    pub type alias SpanLayout = { groupOf = Array[Int32, Static], heads = Array[Int32, Static] }

    /// emitSpans の物ごとの控え。culled = 間引く物（None は draws の culled）・groupOf = 物の候補の番号・candidates = 見る物の番号（None は全部）・counts = 候補の描く物の数。
    pub type alias SpanWork = { draws = Array[MeshDraw, Static], culled = Option[Array[Bool, Static]], groupOf = Array[Int32, Static], candidates = Option[Array[Int32, Static]], counts = Array[Int32, Static] }

    /// candidates の数（None は全部の物の数 n）。
    pub def candidateCountOf(candidates: Option[Array[Int32, Static]], n: Int32): Int32 = match candidates {
        case Some(c) => Array.length(c)
        case None    => n
    }

    /// candidates の j 番目の物の番号（None は j）。
    pub def candidateAt(candidates: Option[Array[Int32, Static]], j: Int32): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match candidates {
        case Some(c) => Array.get(j, c)
        case None    => j
    }
    }

    pub def isCulledAt(span: SpanWork, i: Int32): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match span#culled {
        case Some(c) => Array.get(i, c)
        case None    => Array.get(i, span#draws)#culled
    }
    }

    /// d の culled を c にした物（同じなら d のまま）。
    pub def drawWithCulled(c: Bool, d: MeshDraw): MeshDraw = if (d#culled == c) d else { culled = c | d }

    /// out[k + 1] = out[k] + sizeOf(k)（k = from..n − 1）。
    pub def prefixFrom(out: Array[Int32, Static], sizeOf: Int32 -> Int32 \ IO, k: Int32, n: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (k >= n) ()
        else {
            Array.put(Array.get(k, out) + sizeOf(k), k + 1, out);
            prefixFrom(out, sizeOf, k + 1, n)
        }
    }

    pub def pushFrom(xs: Array[MeshDraw, Static], out: MutList[MeshDraw, Static], i: Int32, n: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (i >= n) ()
        else {
            MutList.push(Array.get(i, xs), out);
            pushFrom(xs, out, i + 1, n)
        }
    }

    pub def layoutFrom(layout: SpanLayout, levels: Array[Int32, Static], subs: Array[Int32, Static], offsets: Array[Int32, Static], i: Int32, n: Int32): Unit \ IO =
        if (i >= n) ()
        else {
            layoutOne(layout, levels, subs, offsets, i);
            layoutFrom(layout, levels, subs, offsets, i + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る layoutFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def layoutOne(layout: SpanLayout, levels: Array[Int32, Static], subs: Array[Int32, Static], offsets: Array[Int32, Static], i: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let group = Array.get(Array.get(i, levels), offsets) + Array.get(i, subs);
        Array.put(group, i, layout#groupOf);
        if (Array.get(group, layout#heads) < 0) Array.put(i, group, layout#heads) else ();
        ()
    }

    pub def countFrom(span: SpanWork, j: Int32, n: Int32): Unit \ IO =
        if (j >= n) ()
        else {
            countOne(span, j);
            countFrom(span, j + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る countFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def countOne(span: SpanWork, j: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let i = candidateAt(span#candidates, j);
        if (isCulledAt(span, i)) ()
        else {
            let group = Array.get(i, span#groupOf);
            Array.put(Array.get(group, span#counts) + 1, group, span#counts)
        };
        ()
    }

    pub def orderFrom(span: SpanWork, ordered: Array[MeshDraw, Static], filled: Array[Int32, Static], j: Int32, n: Int32): Unit \ IO =
        if (j >= n) ()
        else {
            orderOne(span, ordered, filled, j);
            orderFrom(span, ordered, filled, j + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る orderFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def orderOne(span: SpanWork, ordered: Array[MeshDraw, Static], filled: Array[Int32, Static], j: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let i = candidateAt(span#candidates, j);
        if (isCulledAt(span, i)) ()
        else {
            let d = drawWithCulled(false, Array.get(i, span#draws));
            let group = Array.get(i, span#groupOf);
            Array.put(d, Array.get(group, filled), ordered);
            Array.put(Array.get(group, filled) + 1, group, filled)
        };
        ()
    }
}
