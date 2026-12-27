// Render3d.SceneParams — 持ち越した行（Render3d.StaticRows）の材質の値のうち、場面の共通の値（Scene3dCmd#shaderParams）で決まる物の書き直し。
mod Render3d.SceneParams {
    use Render3d.MaterialValues
    use Render3d.SceneList.{SceneList, materialAt, rowCountOf, valuesAt}

    /// names = 行の材質が読み、材質の値に無い名前・last = names の順の、行の values に今書いてある値・blocks = 書き直す値の区画・
    /// timeOnly = 共通の値を読まない区画の uTime の位置。
    pub type alias Values = { names = Vector[String], last = Array[Float64, Global], blocks = Vector[Block], timeOnly = Vector[Int32] }

    /// 値の区画 1 つ。start = uTime の位置・count = uTime から最後の uParamN までの個数・writes = 書き直す (values の位置, names の番号)。
    pub type alias Block = { start = Int32, count = Int32, writes = Vector[(Int32, Int32)] }

    /// 行の並び list の書き直す位置。timeAt = 区画ごとの uTime の位置（Render3d.StaticRows.shareSameValues の後・同じ区画を指す行は 1 つに数える）・
    /// params = list の値を書いた時の場面の共通の値。
    // WhyNot: 材質の値にある名前を入れない — 材質の値が場面の値に勝つ（Scene3d.Backend.paramOf）ので、場面の値が替わっても変わらない。
    pub def valuesOf(layouts: MaterialValues.Layouts, list: SceneList, timeAt: Vector[Int32], params: Map[String, Float64]): Values \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let seen = MutSet.empty(Global);
        let numbers = MutMap.empty(Global);
        let names = MutList.empty(Global);
        let blocks = MutList.empty(Global);
        let numberOf = (name: String) -> match MutMap.get(name, numbers) {
            case Some(i) => i
            case None    =>
                let i = MutList.length(names);
                MutMap.put(name, i, numbers);
                MutList.push(name, names);
                i
        };
        Vector.range(0, rowCountOf(list)) |> Vector.forEach(row -> {
            let at = valuesAt(list, row);
            let isNew = at >= 0 and not MutSet.memberOf(at, seen);
            match materialAt(list, row) {
                case Some(m) if isNew =>
                    MutSet.add(at, seen);
                    let layout = MaterialValues.layoutOf(layouts, m);
                    let start = at + MaterialValues.drawValueFloats();
                    let first = start + 1 + layout#readCount;
                    let writes = layout#paramNames |> List.zipWithIndex |> List.filter(match (_, name) -> not Map.memberOf(name, m#params))
                        |> List.map(match (i, name) -> (first + i, numberOf(name)));
                    if (List.isEmpty(writes)) ()
                    else MutList.push({ start = start, count = 1 + layout#readCount + List.length(layout#paramNames), writes = List.toVector(writes) }, blocks)
                case _ => ()
            }
        });
        let made = MutList.toArray(Global, blocks) |> Array.toVector;
        let starts = Vector.map(b -> b#start, made) |> Vector.toSet;
        let all = MutList.toArray(Global, names) |> Array.toVector;
        { names = all, last = lookUp(all, params), blocks = made, timeOnly = Vector.filter(at -> not Set.memberOf(at, starts), timeAt) }
    }

    def lookUp(names: Vector[String], params: Map[String, Float64]): Array[Float64, Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.init(Global, i -> Map.getWithDefault(Vector.get(i, names), 0.0, params), Vector.length(names))
    }

    /// v を作った行の並び list の値を params にする（読む名前の値が前と同じなら何もせず偽・書き直したら真）。
    pub def setParams(v: Values, list: SceneList, params: Map[String, Float64]): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Vector.isEmpty(v#names)) false
        else {
            let now = lookUp(v#names, params);
            if (Array.sameElements(now, v#last)) false
            else {
                Array.copyInto(srcPos = 0, dstPos = 0, len = Array.length(now), src = now, v#last);
                v#blocks |> Vector.forEach(b -> b#writes |> Vector.forEach(match (at, i) -> Array.put(RenderUtil.f32(Array.get(i, now)), at, list#values)));
                true
            }
        }
    }
}
