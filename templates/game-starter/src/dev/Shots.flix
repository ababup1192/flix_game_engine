// WhyNot: 描き出しの物（HeadlessRender・HeadlessFont・java.io）を引かない — Game.app から engine_tools へつながり、ブラウザ版で組めなくなる。
mod Shots {
    // WhyNot: 場面の名前は project.json の shots（bin/fge render の使い方に出す写し。Go が JVM を起こさず読む）と assets/*.scenes.json の name にもある。足したらそちらへも足す。
    pub def names(): List[String] = List.map(fst, table())

    pub def worldOf(name: String, res: Res.Res): Option[World.World] = sceneOf(name, res, initialWorld())

    def initialWorld(): World.World = { t = renderTime() | World.initial() }

    // WhyNot: 実時間を使わない。空の流れも草の揺れもこの t だけで決まり、固定値なら何度生成しても同じ PNG が出る（スナップショットのバイト比較）。
    def renderTime(): Float64 = 3.0

    // WhyNot: 各場面は World を組む関数のまま持つ。SHOT で 1 枚だけ生成するときに、選ばれなかった場面を組まない。
    def table(): List[(String, (Res.Res, World.World) -> World.World)] =
        ("title", (_, w) -> w) ::
        ("main", (_, w) -> World.begin(w)) ::
        ("walk", (res, w) -> World.step(res, { x = -1.0, y = 0.0 }, 0.0, World.placeHero(res, { x = 330.0, y = 215.0 }, w))) ::
        ("quit", (_, w) -> World.askQuit(World.begin(w))) ::
        Nil

    def sceneOf(name: String, res: Res.Res, w0: World.World): Option[World.World] =
        List.find(p -> fst(p) == name, table()) |> Option.map(p -> snd(p)(res, w0))
}
