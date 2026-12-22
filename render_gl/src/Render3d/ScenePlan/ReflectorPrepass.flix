// 映り込みを辿る不透明の物を、写しの前に環境マップの映り込みで描くための候補を作る。互いの映り込みに写るようにする。
pub mod Render3d.ScenePlan.ReflectorPrepass {
    use Render3d.{MeshDraw}
    use Render3d.ProgramKey.{ProgramKind, ShaderVariant}
    use Render3d.ScenePlan.{Planner, Tables, Group, Grouping, MaterialRequest}
    use Render3d.ScenePlan.Reuse.{ReflectionPolicy}

    /// 版 kind の材質 m が、写し 1 を読んで映り込みを辿る不透明の物か。この物は写し 1 の前に環境マップ版で描き、写しの後に同じ深度の上へ描き直す。
    // WhyNot: 奥が透ける物と半透明の物を入れない — 写し 2 を読む物で、写しに入れると自分の姿が透けて見える。
    pub def isReflector(kind: ProgramKind, m: Scene3d.MaterialFields): Bool =
        Render3d.ProgramKey.screenReflectionsOfKind(kind) and not m#blend and not (force m#seesThrough)

    /// groups に、映り込みを辿る不透明の候補（isReflector）の環境マップ版を足す。足した候補は写しを読まないので、写し 1 の前の行になる。
    // WhyNot: 映り込みを辿る物が 1 つの場面でも省かない — staticGroup とインスタンシングでは 1 つの行に何体も入り、画面の外の物を足しただけで絵が変わる。
    pub def withReflectorPrepass(g: Grouping, groups: List[Group]): List[Group] \ IO =
        groups |> List.flatMap(group -> match group#surface {
            case Some((m, kind)) if isReflector(kind, m) =>
                let (request, handle) = environmentRequestOf(g#planner, g#tables, g#coverage, g#variant, group#batch#head, m);
                group :: { surface = Some(request), handle = handle | group } :: Nil
            case _ => group :: Nil
        })

    /// 物 d の材質 m を、映り込みを辿らない環境マップ版で聞いた問い合わせとその番号。
    pub def environmentRequestOf(planner: Planner, tables: Tables, coverage: Bool, variant: ShaderVariant, d: MeshDraw, m: Scene3d.MaterialFields): (MaterialRequest, Int32) \ IO =
        let kind = Render3d.ScenePlan.kindWith(ReflectionPolicy.EnvironmentOnly, coverage, variant, d, m);
        ((m, kind), Render3d.ScenePlan.verifiedHandle(planner, tables, Render3d.ScenePlan.requestOf(tables, m, kind), m, kind))
}
