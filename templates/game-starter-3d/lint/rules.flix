/// このゲームの決まりのうち、型と名前解決が要る物（flixlint の規則）。流すのは make lint-flixlint（make lint も束ねる）。
///
/// 層と、呼んでよい向き（矢印の向きだけ。逆は止める）:
///
///     App の境目（Main・Game・src/dev/ の E2e・Starts・DevHooks と src/dev/render/・src/dev/catalog/）── どれを呼んでもよい
///        ↓
///     入力の境目（Controls）── キーと押し所から規則を呼ぶ。押し所を選ぶのに View の木も読む
///        ↓
///     View（src/View*.flix・src/*View.flix と viewFiles）── 描くだけ。World は入口（viewEntries）だけが受け、
///        ↓                                              中の部品は入口が組んだ値（View.In など）を受ける
///     規則の側（World・Doc・形の表…）── View と Controls を呼ばない
///
/// 加えて src/ のファイルどうしは輪を作らない（A が B を使い、B が A を使う形。型を使うのも数える）。
/// 2 つのファイルが同じ型を要るなら、その型を下の層のファイル（どちらも使ってよい側）へ移す。
/// App の境目どうし（Game が E2e の flow の語彙を読み、E2e の入口が Game の App を流す）だけは輪に数えない。
///
/// テストの形（test-calc・test-branch・test-shipped-doc）は quality-assurance スキルの「期待値は Doc から導く」節を機械で止める物。
///
/// 名前は flixlint が作る Flixlint.Names から取るので、消えた def を指す allowIn はコンパイルで止まる。
/// test-shipped-doc と test-calc の文は game-starter・game-starter-3d が先で、他のテンプレートは古い文のまま。
/// ほかの規則の本文はテンプレートどうしで同じ。ゲームごとに変えるのは「このゲームの表」の節だけ。
mod GameLint {
    use Flixlint.{RuleSet, customRule, allowIn}
    use Flixlint.Facts.{Facts, Def}
    use Flixlint.Violation.Violation
    use Flixlint.Names.{Fn, Type}

    pub def rules(): RuleSet = Flixlint.ruleSet(List#{
        Flixlint.customs(List#{
            customRule({ id = "view-no-world", check = viewNoWorld })
                |> allowIn(Fn.View_frame, "描く入口（App の view が World を渡す）。View.inputOf で In を組んで部品へ渡す")
                |> allowIn(Fn.View_hud, "HUD の描く入口（App の withHudView が World を渡す）。View.inputOf で In を組んで部品へ渡す")
                |> allowIn(Fn.View_sceneInOf, "World から 3D の場面の In を組む口（View の中で World を読むのは入口とここだけ）")
                |> allowIn(Fn.View_inputOf, "World から HUD の In を組む口（View の中で World を読むのは入口とここだけ。Controls も押し所を選ぶのに呼ぶ）"),
            customRule({ id = "rule-to-view", check = ruleToView }),
            customRule({ id = "module-cycle", check = moduleCycle }),
            customRule({ id = "pub-no-caller", check = pubNoCaller })
                |> allowIn(Fn.SceneRender_all, "Makefile の口（make render-all）が名前で呼ぶ入口")
                |> allowIn(Fn.SceneRender_one, "Makefile の口（make render）が名前で呼ぶ入口")
                |> allowIn(Fn.DocSchemas_write, "project.json の tasks（bin/fge task doc-schema）が名前で呼ぶ入口")
                |> allowIn(Fn.CatalogBook_write, "project.json の tasks（bin/fge catalog build）が名前で呼ぶ入口")
                |> allowIn(Fn.E2e_play, "Makefile の口（make flow）が名前で呼ぶ入口")
                |> allowIn(Fn.E2e_vocab, "Makefile の口（make flow-vocab）と bin/headless-run が名前で呼ぶ入口")
                |> allowIn(Fn.FlowVideo_play, "Makefile の口（make tape）が bin/headless-run で名前で呼ぶ入口"),
            customRule({ id = "test-shipped-doc", check = testShippedDoc }),
            customRule({ id = "test-calc", check = testCalc }),
            customRule({ id = "test-branch", check = testBranch })
        })
    })

    // ── このゲームの表 ──

    /// src/View*.flix・src/*View.flix のほかに View の層に数えるファイル（描く部品だけを持つファイル）。
    def viewFiles(): Set[String] = Set#{}

    /// 出荷した JSON（assets/*.json）を読んでよい test/ のファイル。出荷物の検査（TestShipped*）と、引数・起動との橋渡し。
    def isShippedTestFile(file: String): Bool =
        String.startsWith(prefix = "test/TestShipped", file) or file == "test/TestStarts.flix" or file == "test/TestGame.flix"

    /// bin/fge plugin add が写した Plugin のファイル。直すのは元（plugins/）なので、pub-no-caller とテストの形の検査の外に置く。
    def isPluginFile(file: String): Bool =
        String.startsWith(prefix = "src/Plugin/", file) or String.startsWith(prefix = "test/TestPlugin", file)

    /// 入力の境目のファイル。
    def inputFiles(): Set[String] = Set#{"src/Controls.flix"}

    /// App の境目のファイル（src/dev/render/ と src/dev/catalog/ の下はいつも App の境目）。
    def appFiles(): Set[String] = Set#{"src/Main.flix", "src/Game.flix", "src/dev/E2e.flix", "src/dev/Starts.flix", "src/dev/DevHooks.flix"}

    // ── 層 ──

    def isViewFile(file: String): Bool =
        Set.memberOf(file, viewFiles())
            or (String.startsWith(prefix = "src/", file) and not String.startsWith(prefix = "src/dev/render/", file)
                and (String.startsWith(prefix = "src/View", file) or String.endsWith(suffix = "View.flix", file)))

    def isInputBoundary(file: String): Bool = Set.memberOf(file, inputFiles())

    def isAppBoundary(file: String): Bool =
        Set.memberOf(file, appFiles()) or String.startsWith(prefix = "src/dev/render/", file) or String.startsWith(prefix = "src/dev/catalog/", file)

    def isRuleSide(file: String): Bool =
        String.startsWith(prefix = "src/", file) and not isViewFile(file) and not isInputBoundary(file) and not isAppBoundary(file)

    /// View の層の def は World.World を受けない（引数の型のどこか。record・Option・エイリアスの中も）。
    def takesWorld(facts: Facts, fn: Fn): Bool =
        Set.memberOf(Type.World_World, Flixlint.Facts.argTypesDeepOf(facts, fn) |> List.map(a -> a#tycon) |> List.toSet)

    /// World を受けるのは App が呼ぶ入口と、World から In を組む口だけ（allowIn に理由）。
    def viewNoWorld(facts: Facts): List[Violation] =
        Flixlint.Facts.defs(facts)
            |> List.filter(d -> isViewFile(d#file))
            |> List.filter(d -> takesWorld(facts, d#fn))
            |> List.map(d -> Flixlint.Violation.atDef(facts, "view-no-world", d, "takes World.World",
                "View の部品は World を丸ごと受けない。入口（View.frame・hud）が View.inputOf で組んだ In か、要る値だけを受ける"))

    /// 逆向きの呼び出しを止める: 規則の側 → View・規則の側 → 入力の境目・View → 入力の境目。
    def ruleToView(facts: Facts): List[Violation] =
        Flixlint.Facts.calls(facts) |> List.filterMap(c ->
            match (Flixlint.Facts.defOf(facts, c#caller), Flixlint.Facts.defOf(facts, c#callee)) {
                case (Some(caller), Some(callee)) if isRuleSide(caller#file) and isViewFile(callee#file) =>
                    Some(Flixlint.Violation.atCall(facts, "rule-to-view", c,
                        "規則の側は View を呼ばない。規則も View も要る値（大きさ・並び・z の順）は規則の側のファイルへ移し、View がそれを呼ぶ"))
                case (Some(caller), Some(callee)) if isRuleSide(caller#file) and isInputBoundary(callee#file) =>
                    Some(Flixlint.Violation.atCall(facts, "rule-to-view", c,
                        "規則の側は入力の境目（Controls）を呼ばない。Doc を読む・入力を流して場面を作る所は App の境目（Game・Starts）に置く"))
                case (Some(caller), Some(callee)) if isViewFile(caller#file) and isInputBoundary(callee#file) =>
                    Some(Flixlint.Violation.atCall(facts, "rule-to-view", c,
                        "View は入力の境目（Controls）を呼ばない。入力が決めた値は World に置き、View は In で受ける"))
                case _ => None
            })

    /// src/ のファイルどうしの輪。A の def が B の def を呼ぶか、A の def の引数・戻り値や A の型の中身に B の型が出たら A → B。
    /// A → B で、B から辿って A へ戻れる所を 1 つずつ出す（同じ向きの 2 つ目からは出さない）。
    def moduleCycle(facts: Facts): List[Violation] =
        let inSrc = f -> String.startsWith(prefix = "src/", f);
        let typeFiles = Flixlint.Facts.typeAliases(facts) |> List.map(a -> (Flixlint.Facts.typeName(facts, a#typeAlias), a#file))
            |> List.append(Flixlint.Facts.enums(facts) |> List.map(e -> (Flixlint.Facts.enumName(facts, e#ofEnum), e#file)))
            |> List.toMap;
        let fileOfType = t -> Map.get(Flixlint.Facts.typeName(facts, t), typeFiles);
        let byCall = Flixlint.Facts.calls(facts) |> List.filterMap(c ->
            match (Flixlint.Facts.defOf(facts, c#caller), Flixlint.Facts.defOf(facts, c#callee)) {
                case (Some(a), Some(b)) => Some((a#file, b#file, a#fn, c#line))
                case _ => None
            });
        let byDefType = Flixlint.Facts.defs(facts) |> List.flatMap(d ->
            (Flixlint.Facts.argTypesDeepOf(facts, d#fn) |> List.map(a -> a#tycon))
                |> List.append(Set.toList(Flixlint.Facts.retTypesDeepOf(facts, d#fn)))
                |> List.filterMap(t -> fileOfType(t) |> Option.map(f -> (d#file, f, d#fn, d#line))));
        // WhyNot: App の境目どうしを数えない。flow の入口（E2e.play）は Makefile が名前で呼ぶので E2e に置くしかなく、
        // 同じ App を実機と flow で組む（Game.app が E2e の語彙を足す）と、どちらへ寄せても輪が残る。
        let counted = (a, b) -> inSrc(a) and inSrc(b) and a != b and not (isAppBoundary(a) and isAppBoundary(b));
        let edges = List.append(byCall, byDefType) |> List.filter(e -> { let (a, b, _, _) = e; counted(a, b) });
        let declared = typeEdges(facts, fileOfType) |> List.filter(e -> { let (a, b) = e; counted(a, b) });
        let adj = List.append(edges |> List.map(e -> { let (a, b, _, _) = e; (a, b) }), declared)
            |> List.foldLeft((m, e) -> { let (a, b) = e; Map.insertWith(Set.union, a, Set#{b}, m) }, Map.empty());
        let reach = a -> reachFrom(adj, Set.empty(), a :: Nil);
        let firstUse = edges |> List.foldLeft((m, e) -> { let (a, b, _, _) = e; if (Map.memberOf((a, b), m)) m else Map.insert((a, b), e, m) }, Map.empty());
        Map.toList(firstUse) |> List.filterMap(p -> {
            let ((a, b), (_, _, fn, line)) = p;
            if (Set.memberOf(a, reach(b)))
                Some(Flixlint.Violation.inBody(facts, "module-cycle", fn, line, "${a} uses ${b}, and ${b} leads back to ${a}",
                    "依存は一方通行にする。輪の 2 つのファイルが両方使う型・値を、下の層のファイル（World・Doc 側。どちらからも使ってよい）へ移す。例: View と Controls が同じ型を使うなら、型を World 側へ移して両方がそれを使う"))
            else None
        })

    /// 型の宣言の中身の向き: enum の case と、エイリアスの中に別のファイルの型が出る所。
    def typeEdges(facts: Facts, fileOfType: Type -> Option[String]): List[(String, String)] =
        let enumFiles = Flixlint.Facts.enums(facts) |> List.map(e -> (e#ofEnum, e#file)) |> List.toMap;
        let fromCases = Flixlint.Facts.caseTypesDeep(facts) |> List.filterMap(c ->
            match (Map.get(c#ofEnum, enumFiles), fileOfType(c#tycon)) {
                case (Some(a), Some(b)) => Some((a, b))
                case _ => None
            });
        let fromAliases = Flixlint.Facts.typeAliases(facts) |> List.flatMap(a ->
            Set.toList(Flixlint.Facts.aliasTypesAllOf(facts, a#typeAlias)) |> List.filterMap(t -> fileOfType(t) |> Option.map(b -> (a#file, b))));
        List.append(fromCases, fromAliases)

    /// todo から辿れるファイル。
    def reachFrom(adj: Map[String, Set[String]], seen: Set[String], todo: List[String]): Set[String] = match todo {
        case Nil => seen
        case x :: rest =>
            if (Set.memberOf(x, seen)) reachFrom(adj, seen, rest)
            else reachFrom(adj, Set.insert(x, seen), List.append(Set.toList(Map.getWithDefault(x, Set.empty(), adj)), rest))
    }

    /// src/ の pub な def のうち、定義元の mod の外（src/ と test/ のどこか）からは呼ばれない物（名前で渡すのも呼び出しに数える）。
    /// src/Main.flix（プログラムの入口 main）は見ない。
    def pubNoCaller(facts: Facts): List[Violation] =
        let fromOutside = Flixlint.Facts.calls(facts) |> List.filter(c ->
            match (Flixlint.Facts.defOf(facts, c#caller), Flixlint.Facts.defOf(facts, c#callee)) {
                case (Some(caller), Some(callee)) => caller#module != callee#module
                case _                            => false
            }) |> List.map(c -> c#callee) |> List.toSet;
        Flixlint.Facts.defs(facts)
            |> List.filter(d -> d#isPub and String.startsWith(prefix = "src/", d#file) and d#file != "src/Main.flix" and not isPluginFile(d#file)
                and not Set.memberOf(d#fn, fromOutside))
            |> List.map(d -> Flixlint.Violation.atDef(facts, "pub-no-caller", d, "has no caller outside its module",
                "呼び手がどこにも無い → この lint が出した名前を並べて 1 回で消す: bin/fge refactor remove-dead --def A,B,C --apply（1 つずつ流さない。--only unreferenced は Makefile が名前で呼ぶ入口まで消すので使わない）。同じ mod の中にだけある → まとめて pub を外す: bin/fge refactor make-private --def A,B,C --apply。Makefile や常駐が名前で呼ぶ入口だけ allowIn に理由を書く"))

    /// test/ のテストの本体と、呼ぶ所が 1 か所だけの test/ の手伝いの def で、値を加工する List の関数を呼ぶ所。
    def testCalc(facts: Facts): List[Violation] =
        let callSites = Flixlint.Facts.calls(facts) |> List.foldLeft((m, c) -> Map.insertWith((a, b) -> a + b, c#callee, 1, m), Map.empty());
        let sharedHelper = fn -> Map.getWithDefault(fn, 0, callSites) >= 2;
        let shaping = Set#{Fn.List_map, Fn.List_flatMap, Fn.List_filter, Fn.List_filterMap, Fn.List_count, Fn.List_sum,
                           Fn.List_sumWith, Fn.List_fold, Fn.List_foldLeft, Fn.List_foldRight};
        Flixlint.Facts.calls(facts)
            |> List.filter(c -> Set.memberOf(c#callee, shaping) and inTest(facts, c#caller) and not sharedHelper(c#caller))
            |> List.map(c -> Flixlint.Violation.atCall(facts, "test-calc", c,
                "テストの中で値を加工しない（List.map・sum・fold・filter・count など）。期待値は Doc の既定値か直の値で書き、本体が返す値をそのまま assertEq で比べる。例: `assertEq(Rules.total(w), 30)`・`assertEq(Rules.total(w), X.defaults()#base + 5)`（期待値を List.sum などで作らない）。要る形を作る口が本体に無ければ本体に足す（quality-assurance）"))

    /// test/ の中の分岐: if・match と、Some と None・Ok と Err を分ける getWithDefault・fold。
    def testBranch(facts: Facts): List[Violation] =
        let reason = "テストで分けない。Option・Result は Some(…)・Ok(…) のまま assertEq で比べ、作る値は本体の型と関数で 1 通りに決める。例: `assertEq(Rules.find(w, id), Some(sword))`・`assertEq(Rules.parse(s), Ok(3))`。場合ごとに別のテストへ分ける（quality-assurance）";
        let splitting = Set#{Fn.Option_getWithDefault, Fn.Option_fold, Fn.Result_getWithDefault};
        let byBranch = Flixlint.Facts.branches(facts)
            |> List.filter(b -> inTest(facts, b#fn))
            |> List.map(b -> Flixlint.Violation.inBody(facts, "test-branch", b#fn, b#line, "branches with ${b#kind}", reason));
        let byCall = Flixlint.Facts.calls(facts)
            |> List.filter(c -> Set.memberOf(c#callee, splitting) and inTest(facts, c#caller))
            |> List.map(c -> Flixlint.Violation.atCall(facts, "test-branch", c, reason));
        byBranch ::: byCall

    /// 許しの外の test/ の def が、src/ の def のうち出荷した JSON を読む物（Fs.FileRead を持つ）を呼ぶ所（名前で渡すのも数える）。
    def testShippedDoc(facts: Facts): List[Violation] =
        let readsFile = fn -> Flixlint.Facts.effectOf(facts, fn) |> Set.exists(e -> Flixlint.Facts.effName(facts, e) == "Fs.FileRead");
        Flixlint.Facts.calls(facts) |> List.filter(c ->
            match (Flixlint.Facts.defOf(facts, c#caller), Flixlint.Facts.defOf(facts, c#callee)) {
                case (Some(caller), Some(callee)) =>
                    String.startsWith(prefix = "test/", caller#file) and not isShippedTestFile(caller#file) and not isPluginFile(caller#file)
                        and String.startsWith(prefix = "src/", callee#file) and readsFile(c#callee)
                case _ => false
            })
            |> List.map(c -> Flixlint.Violation.atCall(facts, "test-shipped-doc", c,
                "規則のテストは出荷 JSON（assets/）を読む口（`X.load…`・`Doc.fromFile` など）を呼ばない。Doc はテストが組む: `X.Doc.Doc({ weapons = {…} :: Nil | X.rec(X.defaults()) })`。出荷物の検査なら test/TestShipped*.flix へ移す（quality-assurance）"))

    def inTest(facts: Facts, fn: Fn): Bool =
        Flixlint.Facts.defOf(facts, fn) |> Option.exists(d -> String.startsWith(prefix = "test/", d#file) and not isPluginFile(d#file))
}
