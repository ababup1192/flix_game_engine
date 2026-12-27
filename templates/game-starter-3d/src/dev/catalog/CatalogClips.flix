/// カタログに載せる動く説明。1 本で 1 つの事だけを見せる。
mod CatalogClips {
    use RuleCatalog.Kind
    use fge::GameCatalog

    pub def all(res: Res.Res): List[GameCatalog.Clip[World.World]] = List.map(rule(res), GameCatalog.Entry.all())

    def rule(res: Res.Res, k: Kind): GameCatalog.Clip[World.World] =
        let still = { jump = false, forward = 0.0, strafe = 0.0, turn = 0.0, look = { x = 0.0, y = 0.0 } };
        let play = input -> GameCatalog.stepClip({ name = GameCatalog.idOf(k), seconds = 1.5,
            first = () -> World.begin(res, World.initial()),
            next = (tick, w) -> World.step(res, input(tick), 1.0 / 60.0, w) });
        match k {
            case Kind.Walk   => play(_ -> { strafe = 1.0 | still })
            case Kind.Jump   => play(tick -> { jump = tick == 15 | still })
            case Kind.Camera => play(_ -> { turn = 1.0 | still })
        }
}
