// Render.Internal.PassReads — Pass の items の読み先の名前（面の tex / blur・sprite と billboard の texture）を集めて書き換える所。resolvePassReads の中身。
// ゲームからは呼ばない（Render の中身）。
pub mod Render.Internal.PassReads {
    import java.lang.{Object => JObject}
    import java.util.IdentityHashMap

    /// 読んではいけない名前の置き換え先（必ず存在しない名前 — 面は黒・sprite は貼らない）。
    pub def missingName(name: String): String = "@missing:" + name

    /// items の読み先の名前（面の tex / blur・sprite と絵つき多角形の texture）を初出順・重複なしで。面の名前は facts から引く。
    /// （Internal の口なので、表の型を App の 1 コマの表へ替えても外の形は変わらない。呼ぶのは resolveWith だけ）
    pub def passReadNames(facts: Render.Internal.SpecFacts.Table, items: List[Render.PlacedItem]): List[String] =
        items |> List.flatMap(placed -> {
            let (leaf, _clip) = Render.unwrapClip(placed#item, None);
            match leaf {
                case Render.Item.Sprite(sp)  => sp#texture :: Nil
                case Render.Item.Poly(pl)    =>
                    match pl#texture {
                        case None    => Nil
                        case Some(t) =>
                            match t#alphaMask {
                                case None    => t#name :: Nil
                                case Some(m) => t#name :: m#texture :: Nil
                            }
                    }
                case Render.Item.Shader(sh)  => Render.Internal.SpecFacts.factsOf(facts, sh#spec)#texNames
                case Render.Item.Scene3d(sc) => sc#billboards |> List.map(b -> Scene3d.billboardFieldsOf(b)#texture)
                case Render.Item.MultiMesh2d(g) => Render.Internal.MultiMeshItem.textureOf(g) :: Nil
                case Render.Item.Text(_)     => Nil
                case Render.Item.Box(_)      => Nil
                case Render.Item.Clipped(_)  => bug!("Render.passReadNames: unwrapClip が Clipped を剥がすのでここには届かない")
            }
        }) |> List.distinct

    /// 読む名前 names が f で 1 つも変わらないなら spec そのもの（同じ物）を、変わるなら書き換えた Spec を返す。
    /// WhyNot: 変わらない時も renameTex を通さない — 木を丸ごと作り直すので、毎コマ別の物になって
    /// program の当たり（ShaderGen.eqSpec の参照の早抜け）が外れ、構造の比べに戻る。
    pub def renameKeepingSame(f: String -> String, names: List[String], spec: ShaderDoc.Spec): ShaderDoc.Spec =
        if (List.forAll(name -> f(name) == name, names)) spec
        else ShaderDoc.renameTex(f, spec)

    /// 面の tex / blur（renameSpec）と sprite・絵つき多角形の texture（f）の名前を替える（Clipped の中まで）。
    pub def renameReads(f: String -> String, renameSpec: ShaderDoc.Spec -> ShaderDoc.Spec \ IO, item: Render.Item): Render.Item \ IO =
        onLeafIO(leaf -> match leaf {
            case Render.Item.Sprite(sp)  => Render.Item.Sprite({ texture = f(sp#texture) | sp })
            case Render.Item.Poly(pl)    => Render.Item.Poly({ texture = Option.map(t -> { name = f(t#name), alphaMask = Option.map(m -> { texture = f(m#texture) | m }, t#alphaMask) | t }, pl#texture) | pl })
            case Render.Item.Shader(sh)  => Render.Item.Shader({ spec = renameSpec(sh#spec) | sh })
            case Render.Item.MultiMesh2d(g) => Render.Item.MultiMesh2d(Render.Internal.MultiMeshItem.withTexture(f(Render.Internal.MultiMeshItem.textureOf(g)), g))
            // WhyNot: 名前の変わらない場面のビルボードの列を写し直さない — 毎コマ板の数だけ列を作り、同じ場面の奥行きの書き出しと
            //   色の場面の列が別の参照になる（3D の描き手が参照で同じ場面と見る所が外れる）。
            case Render.Item.Scene3d(sc) =>
                if (List.forAll(b -> { let t = Scene3d.billboardFieldsOf(b)#texture; f(t) == t }, sc#billboards)) leaf
                else Render.Item.Scene3d({ billboards = List.map(renameBillboard(f), sc#billboards) | sc })
            case Render.Item.Text(_)     => leaf
            case Render.Item.Box(_)      => leaf
            case Render.Item.Clipped(_)  => bug!("Render.renameReads: onLeafIO が Clipped を剥がすのでここには届かない")
        }, item)

    /// ビルボードの貼る絵の名前だけを f で替える（ほかの欄はそのまま）。
    // WhyNot: Scene3d に名前を替える口を足さない — engine の閉じた型を増やさずに、公開の作る関数で組み直せる。
    def renameBillboard(f: String -> String, b: Scene3d.Billboard3d): Scene3d.Billboard3d =
        let r = Scene3d.billboardFieldsOf(b);
        let renamed = f(r#texture);
        if (renamed == r#texture) b
        else {
            let base = Scene3d.billboard(renamed, r#sourceRect, r#position, r#size)
                |> Scene3d.withAnchor(r#anchor)
                |> Scene3d.withBillboardTint(r#tint);
            if (r#lit) base else Scene3d.unlit(base)
        }

    /// onLeaf の、葉の書き換えに効果のある形。
    def onLeafIO(f: Render.Item -> Render.Item \ IO, item: Render.Item): Render.Item \ IO =
        match item {
            case Render.Item.Clipped(c) => Render.Item.Clipped({ inner = onLeafIO(f, c#inner) | c })
            // catch-all-ok: 種類ごとの腕を並べない — 種類の見分けは f の match が全腕で持つ（Render.onLeaf と同じ）。
            case leaf                   => f(leaf)
        }

    /// Render.resolvePassReads の中身（説明はそちら）。
    // WhyNot: 純粋な SpecFacts.fresh() を渡さない — 純粋な let は renameSpec の closure の中へ畳まれて、面ごとに空の表になりうる。
    pub def resolve(knownTargets: Set[String], plan: Render.PassPlan): { plan = Render.PassPlan, issues = List[Render.PassPlanIssue] } = unsafe IO {
        let facts = Render.Internal.SpecFacts.freshIO();
        resolveWith(facts, knownTargets, plan)
    }

    // 短いパス列では毎フレームの木の構築を省く。長い列では全件走査の繰り返しを避ける。
    enum Names {
        case Short(List[String])
        case Indexed(Set[String])
    }

    def containsName(name: String, names: Names): Bool = match names {
        case Names.Short(xs) => List.memberOf(name, xs)
        case Names.Indexed(xs) => Set.memberOf(name, xs)
    }

    def noteName(name: String, names: Names): Names = match names {
        case Names.Short(xs) => Names.Short(name :: xs)
        case Names.Indexed(xs) => Names.Indexed(Set.insert(name, xs))
    }

    // 自己参照の検査は個別の読み先だけに限定する。
    def readsSelf(target: String, reads: List[String]): Bool = match reads {
        case Nil => false
        case name :: rest => name == target or readsSelf(target, rest)
    }

    // 宣言順が実行順。並べ替えも書き換えも不要と証明した依存だけを保存する。
    // Pass 本体は動画・時刻・絵・カメラを含むため保持しない。
    pub enum Compiled {
        case Direct(List[(String, List[String])], Set[String], List[(String, Float64)])
    }

    def matches(facts: Render.Internal.SpecFacts.Table, steps: List[(String, List[String])], passes: List[Render.Pass]): Bool =
        match (steps, passes) {
            case (Nil, Nil) => true
            case ((name, reads) :: rest, p :: tail) =>
                name == p#name and reads == passReadNames(facts, p#items) and matches(facts, rest, tail)
            case _ => false
        }

    /// 書き換えが必要な履歴読みと不正な計画は、毎回最新の項目で警告と名前を決める。
    pub def resolveReusing(facts: Render.Internal.SpecFacts.Table, known: Set[String], plan: Render.PassPlan, saved: Option[Compiled]):
            { plan = Render.PassPlan, issues = List[Render.PassPlanIssue], compiled = Option[Compiled] } =
        let scales = Map.toList(plan#targets) |> List.map(nd -> (fst(nd), snd(nd)#scale));
        match saved {
            case Some(Compiled.Direct(steps, targets, sizes)) if targets == known and sizes == scales and matches(facts, steps, plan#passes) =>
                { plan = plan, issues = Nil, compiled = saved }
            case _ =>
                let result = resolveWith(facts, known, plan);
                let compiled = if (List.isEmpty(result#issues) and not List.isEmpty(plan#passes)) {
                    let steps = plan#passes |> List.map(p -> (p#name, passReadNames(facts, p#items)));
                    if (List.exists(step -> readsSelf(fst(step), snd(step)), steps)) None
                    else Some(Compiled.Direct(steps, known, scales))
                } else None;
                { plan = result#plan, issues = result#issues, compiled = compiled }
        }

    /// resolve の、面の Spec の答えを facts（App の 1 コマの表）から引く形。
    pub def resolveWith(facts: Render.Internal.SpecFacts.Table, knownTargets: Set[String], plan: Render.PassPlan):
            { plan = Render.PassPlan, issues = List[Render.PassPlanIssue] } = unsafe IO {
        let passNames = plan#passes |> List.map(p -> p#name);
        let (declared, initial) = if (List.length(passNames) <= 16) (Names.Short(passNames), Names.Short(Nil))
                                  else (Names.Indexed(List.toSet(passNames)), Names.Indexed(Set.empty()));
        let (keptRev, _, issuesRev) = plan#passes |> List.foldLeft((acc, p) -> {
            let (kept, seen, issues) = acc;
            if (String.contains({ substr = "@" }, p#name)) (kept, seen, Render.PassPlanIssue.ReservedPassName(p#name) :: issues)
            else if (containsName(p#name, seen)) (kept, seen, Render.PassPlanIssue.DuplicatePass(p#name) :: issues)
            else {
                let issueOf = name ->
                    if (name == p#name or containsName(name, seen)) None
                    else if (containsName(name, declared)) Some(Render.PassPlanIssue.ReadsLaterPass(p#name, name))
                    else if (Set.memberOf(name, knownTargets)) Some(Render.PassPlanIssue.ReadsUndeclaredTarget(p#name, name))
                    else None;
                let reads = passReadNames(facts, p#items);
                let found = reads |> List.filterMap(issueOf);
                // 検証済みの読み先に不正な参照も自己参照もなければ、元の Pass をそのまま使える。
                let p1 = if (List.isEmpty(found) and not readsSelf(p#name, reads)) p
                else {
                    let rename = name ->
                        if (name == p#name) RenderTarget.historyName(name)
                        else if (Option.isEmpty(issueOf(name))) name
                        else missingName(name);
                    let renamedOf = Render.specTable();
                    let renameSpec = spec -> {
                        let names = Render.Internal.SpecFacts.factsOf(facts, spec)#texNames;
                        Render.cachedBySpec(renamedOf, sp -> renameKeepingSame(rename, names, sp), spec)
                    };
                    { items = p#items |> List.map(placed -> { item = renameReads(rename, renameSpec, placed#item) | placed }) | p }
                };
                (p1 :: kept, noteName(p#name, seen), List.append(List.reverse(found), issues))
            }
        }, (Nil, initial, Nil));
        let descriptors = Map.toList(plan#targets);
        let unknown = descriptors |> List.map(fst)
            |> List.filter(name -> not containsName(name, declared))
            |> List.map(Render.PassPlanIssue.UnknownDescriptor);
        // WhyNot: 範囲の外の scale を黙って 1 に直さない — 「画面の画素で描きたい」つもりの 2.0 が design の寸法に縮み、絵が荒いまま気づかない。
        let outOfRange = descriptors
            |> List.filter(nd -> not RenderTarget.isScaleInRange(snd(nd)))
            |> List.map(nd -> Render.PassPlanIssue.ScaleOutOfRange(fst(nd), snd(nd)#scale));
        { plan = { passes = List.reverse(keptRev) | plan },
          issues = List.append(List.reverse(issuesRev), List.append(unknown, outOfRange)) }
    }
}
