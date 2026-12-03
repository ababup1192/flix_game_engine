// ShaderJson.Internal.ExprHoist — 同じ部分式を shared の _s数字 へ括り出す。
// 部分木に番号を下から 1 巡で振り（子は番号で引くので鍵が深さで伸びない）、2 回以上出る物を括り出す。
// 利用者の shared の本文と同じ部分木は、その shared より後ろならその名前の Ref に寄せる（計画の 3 回目のレビューの直し 5）。
// WhyNot: 部分木ごとに JSON の字を作って比べない — 部分木ごとに字を作り直すと節の数 × 深さの手間になる。

pub mod ShaderJson.Internal.ExprHoist {
    use Util.Json.Json
    use Util.Json.Json.{JObject, JArray, JString}
    use ShaderJson.Internal.ExprVocab.{fieldKeysOf, hoistsInto}

    /// 番号を振った部分木: 元の JSON・番号・節の数・括り出せない物（blur・texSize）を含むか・kind・場の子。
    enum ANode {
        case ANode(Json, Int32, Int32, Bool, String, List[(String, ANode)])
    }

    /// 括り出しの下限の節の数（葉と小さな部分木は括り出さない）。
    def minNodes(): Int32 = 4

    def kindOf(m: Map[String, Json]): String = match Map.get("kind", m) {
        case Some(JString(k)) => k
        case _                => ""
    }

    // ── 番号を振る ───────────────────────────────────────────

    def annotate(json: Json, table: Map[String, Int32]): (ANode, Map[String, Int32]) = match json {
        case JObject(m) =>
            let kind = kindOf(m);
            let keys = List.filter(k -> isObject(Map.get(k, m)), fieldKeysOf(kind));
            let (revKids, table1) = List.foldLeft((acc, k) -> {
                let (ks, t) = acc;
                let (child, t1) = annotate(Map.get(k, m) |> Option.getWithDefault(json), t);
                ((k, child) :: ks, t1)
            }, (Nil, table), keys);
            let kids = List.reverse(revKids);
            let scalars = List.foldLeft((acc, k) -> Map.remove(k, acc), m, keys);
            let key = "${Util.Json.toCompactString(JObject(scalars))}|${String.intercalate(",", List.map(kc -> "${fst(kc)}:${Int32.toString(idOf(snd(kc)))}", kids))}";
            let (id, table2) = intern(key, table1);
            let size = List.foldLeft((s, kc) -> s + sizeOf(snd(kc)), 1, kids);
            let blocked = kind == "blur" or kind == "texSize" or List.foldLeft((b, kc) -> b or isBlocked(snd(kc)), false, kids);
            (ANode.ANode(json, id, size, blocked, kind, kids), table2)
        case other =>
            let (id, table1) = intern("!${Util.Json.toCompactString(other)}", table);
            (ANode.ANode(other, id, 1, false, "", Nil), table1)
    }

    def isObject(j: Option[Json]): Bool = match j {
        case Some(JObject(_)) => true
        case _                => false
    }

    def intern(key: String, table: Map[String, Int32]): (Int32, Map[String, Int32]) = match Map.get(key, table) {
        case Some(id) => (id, table)
        case None     => let id = Map.size(table); (id, Map.insert(key, id, table))
    }

    def idOf(a: ANode): Int32 = let ANode.ANode(_, id, _, _, _, _) = a; id
    def sizeOf(a: ANode): Int32 = let ANode.ANode(_, _, size, _, _, _) = a; size
    def isBlocked(a: ANode): Bool = let ANode.ANode(_, _, _, blocked, _, _) = a; blocked

    def eligible(a: ANode): Bool = sizeOf(a) >= minNodes() and not isBlocked(a)

    /// 子のうち括り出しが中を見てよい物。
    def hoistableKids(a: ANode): List[(String, ANode)] =
        let ANode.ANode(_, _, _, _, kind, kids) = a;
        List.filter(kc -> hoistsInto(kind, fst(kc)), kids)

    // ── 数える ─────────────────────────────────────────────

    /// 出る回数。2 回目に出た部分木の中は数えない（括り出した後は 1 回しか残らないため）。
    type alias Counts = { seen = Set[Int32], counts = Map[Int32, Int32] }

    def countNode(user: Map[Int32, (Int32, String)], rootIdx: Int32, st: Counts, a: ANode): Counts =
        if (not eligible(a)) countKids(user, rootIdx, st, a)
        else if (isUserBefore(user, rootIdx, idOf(a))) st
        else if (Set.memberOf(idOf(a), st#seen)) { counts = Map.insertWith((x, y) -> x + y, idOf(a), 1, st#counts) | st }
        else countKids(user, rootIdx, { seen = Set.insert(idOf(a), st#seen), counts = Map.insert(idOf(a), 1, st#counts) }, a)

    def countKids(user: Map[Int32, (Int32, String)], rootIdx: Int32, st: Counts, a: ANode): Counts =
        List.foldLeft((s, kc) -> countNode(user, rootIdx, s, snd(kc)), st, hoistableKids(a))

    def isUserBefore(user: Map[Int32, (Int32, String)], rootIdx: Int32, id: Int32): Bool = match Map.get(id, user) {
        case Some((idx, _)) => idx < rootIdx
        case None           => false
    }

    // ── 書き換える ───────────────────────────────────────────

    /// 名前を付けた部分木の番号 → 名前・出した shared（逆順）・次の番号。
    type alias Rewrite = { names = Map[Int32, String], out = List[(String, Json)], next = Int32 }

    type alias Plan = { user = Map[Int32, (Int32, String)], chosen = Set[Int32] }

    def useOf(name: String): Json = JObject(Map#{ "kind" => JString("use"), "name" => JString(name) })

    def rewrite(plan: Plan, rootIdx: Int32, rw: Rewrite, a: ANode): (Json, Rewrite) =
        if (not eligible(a)) rewriteKids(plan, rootIdx, rw, a)
        else match Map.get(idOf(a), plan#user) {
            case Some((idx, name)) if idx < rootIdx => (useOf(name), rw)
            case _ => rewriteChosen(plan, rootIdx, rw, a)
        }

    def rewriteChosen(plan: Plan, rootIdx: Int32, rw: Rewrite, a: ANode): (Json, Rewrite) =
        if (not Set.memberOf(idOf(a), plan#chosen)) rewriteKids(plan, rootIdx, rw, a)
        else match Map.get(idOf(a), rw#names) {
            case Some(name) => (useOf(name), rw)
            case None =>
                let (body, rw1) = rewriteKids(plan, rootIdx, rw, a);
                let name = "_s${Int32.toString(rw1#next)}";
                (useOf(name), { names = Map.insert(idOf(a), name, rw1#names), out = (name, body) :: rw1#out, next = rw1#next + 1 })
        }

    def rewriteKids(plan: Plan, rootIdx: Int32, rw: Rewrite, a: ANode): (Json, Rewrite) =
        let ANode.ANode(json, _, _, _, _, _) = a;
        match json {
            case JObject(m) =>
                let (m1, rw1) = List.foldLeft((acc, kc) -> {
                    let (mm, r) = acc;
                    let (j, r1) = rewrite(plan, rootIdx, r, snd(kc));
                    (Map.insert(fst(kc), j, mm), r1)
                }, (m, rw), hoistableKids(a));
                (JObject(m1), rw1)
            case other => (other, rw)
        }

    // ── 文書 1 枚 ──────────────────────────────────────────

    /// shared（埋め戻し済み）と out を括り出した文書のトップ。
    pub def hoistTop(top: Map[String, Json], bindings: List[(String, Json)]): Json =
        let outFields = outFieldsOf(top);
        let (revAnn, table) = List.foldLeft((acc, nb) -> {
            let (anns, t) = acc;
            let (a, t1) = annotate(snd(nb), t);
            ((fst(nb), a) :: anns, t1)
        }, (Nil, Map.empty()), bindings);
        let annBindings = List.reverse(revAnn);
        let (revOut, _) = List.foldLeft((acc, pj) -> {
            let (os, t) = acc;
            let (a, t1) = annotate(snd(pj), t);
            ((fst(pj), a) :: os, t1)
        }, (Nil, table), outFields);
        let annOut = List.reverse(revOut);
        let user = userBodies(annBindings);
        let rootOut = List.length(annBindings);
        let counts0 = List.foldLeft((st, ia) -> countNode(user, fst(ia), st, snd(snd(ia))),
                                    { seen = Set.empty(), counts = Map.empty() }, List.zip(List.range(0, rootOut), annBindings));
        let counts1 = List.foldLeft((st, pa) -> countNode(user, rootOut, st, snd(pa)), counts0, annOut);
        let chosen = Map.foldLeftWithKey((s, id, n) -> if (n >= 2) Set.insert(id, s) else s, Set.empty(), counts1#counts);
        if (Set.isEmpty(chosen) and not hasUserReuse(user, annBindings, annOut)) JObject(top)
        else {
            let plan = { user = user, chosen = chosen };
            let rw0 = { names = Map.empty(), out = Nil, next = 1 };
            let rwB = List.foldLeft((rw, ia) -> {
                let (idx, (name, a)) = ia;
                let (j, rw1) = rewrite(plan, idx, rw, a);
                { out = (name, j) :: rw1#out | rw1 }
            }, rw0, List.zip(List.range(0, rootOut), annBindings));
            let (revFields, rwO) = List.foldLeft((acc, pa) -> {
                let (fs, rw) = acc;
                let (j, rw1) = rewrite(plan, rootOut, rw, snd(pa));
                ((fst(pa), j) :: fs, rw1)
            }, (Nil, rwB), annOut);
            let top1 = Map.insert("shared", ShaderJson.Internal.ExprCanon.bindingsToJson(List.reverse(rwO#out)), top);
            JObject(Map.adjust(out -> withOutFields(List.reverse(revFields), out), "out", top1))
        }

    /// 利用者の shared の本文（括り出せる大きさの物）の番号 → (何番目, 名前)。同じ本文が 2 つあれば前の方。
    def userBodies(ann: List[(String, ANode)]): Map[Int32, (Int32, String)] =
        List.foldLeft((m, ia) -> {
            let (idx, (name, a)) = ia;
            if (eligible(a) and not Map.memberOf(idOf(a), m)) Map.insert(idOf(a), (idx, name), m) else m
        }, Map.empty(), List.zip(List.range(0, List.length(ann)), ann))

    /// 寄せる先の名前を持つ部分木が後ろに出るか（出なければ文書をそのまま返す）。
    def hasUserReuse(user: Map[Int32, (Int32, String)], annBindings: List[(String, ANode)], annOut: List[(String, ANode)]): Bool =
        if (Map.isEmpty(user)) false
        else {
            let inB = List.exists(ia -> containsUserBefore(user, fst(ia), snd(snd(ia))), List.zip(List.range(0, List.length(annBindings)), annBindings));
            inB or List.exists(pa -> containsUserBefore(user, List.length(annBindings), snd(pa)), annOut)
        }

    def containsUserBefore(user: Map[Int32, (Int32, String)], rootIdx: Int32, a: ANode): Bool =
        (eligible(a) and isUserBefore(user, rootIdx, idOf(a))) or List.foldLeft((b, kc) -> b or containsUserBefore(user, rootIdx, snd(kc)), false, hoistableKids(a))

    /// out の場の欄（色の場と alpha）を "shade.field" のような道で並べる。
    def outFieldsOf(top: Map[String, Json]): List[(String, Json)] = match Map.get("out", top) {
        case Some(JObject(out)) =>
            let shadeFields = match Map.get("shade", out) {
                case Some(JObject(sm)) =>
                    let keys = if (kindOf(sm) == "rgb") "r" :: "g" :: "b" :: Nil else "field" :: Nil;
                    List.filterMap(k -> Option.map(j -> ("shade.${k}", j), Map.get(k, sm)), keys)
                case _ => Nil
            };
            let alpha = Map.get("alpha", out) |> Option.map(j -> ("alpha", j)) |> Option.toList;
            List.append(shadeFields, alpha)
        case _ => Nil
    }

    def withOutFields(fields: List[(String, Json)], out: Json): Json = match out {
        case JObject(m) => JObject(List.foldLeft((acc, pj) -> setOutField(fst(pj), snd(pj), acc), m, fields))
        case other      => other
    }

    def setOutField(path: String, j: Json, out: Map[String, Json]): Map[String, Json] =
        if (path == "alpha") Map.insert("alpha", j, out)
        else {
            let key = String.drop(6, path);
            Map.adjust(s -> match s {
                case JObject(sm) => JObject(Map.insert(key, j, sm))
                case other       => other
            }, "shade", out)
        }

}
