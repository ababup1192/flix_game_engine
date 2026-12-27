/// カタログに載せる動く説明。1 本で 1 つの事だけを見せる。
mod CatalogClips {
    use RuleCatalog.Kind
    use fge::GameCatalog

    pub def all(res: Res.Res): List[GameCatalog.Clip[World.World]] = List.map(rule(res), GameCatalog.Entry.all())

    def rule(res: Res.Res, k: Kind): GameCatalog.Clip[World.World] =
        let walk = (x, input) -> GameCatalog.stepClip({ name = GameCatalog.idOf(k), seconds = 1.5,
            first = () -> World.placeHero({ x = x, y = 215.0 }, World.initial()),
            next = (_, w) -> World.step(res, input, 1.0 / 60.0, w) });
        match k {
            case Kind.Walk => walk(150.0, { x = 1.0, y = 0.0 })
            case Kind.Edge => walk(110.0, { x = -1.0, y = 0.0 })
        }
}
