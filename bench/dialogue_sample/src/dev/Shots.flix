// WhyNot: 描き出しの物（HeadlessRender・HeadlessFont・java.io）を引かない — Game.app から engine_tools へつながり、ブラウザ版で組めなくなる。
mod Shots {
    // WhyNot: 場面の名前は project.json の shots（bin/fge render の使い方に出す写し）にもある。足したらそちらへも足す。
    pub def names(): List[String] = List.map(fst, table())

    pub def worldOf(name: String, res: Res.Res): Option[World.World] = sceneOf(name, res, initialWorld(res))

    // WhyNot: 実時間を使わない。固定値なら何度生成しても同じ PNG が出る。
    def initialWorld(res: Res.Res): World.World = World.begin(res, { t = 3.0 | World.initial() })

    def toChoice(res: Res.Res, w: World.World): World.World = World.readOnN(res, 2, w) |> World.settle(res)

    // 輪郭の確かめ用: 白地に elder だけ。
    def proofWorld(w: World.World): World.World = { cast = "proof" :: Nil | w }

    def table(): List[(String, (Res.Res, World.World) -> World.World)] =
        ("sil-elder", (_, w) -> proofWorld(w)) ::
        ("gate", (res, w) -> World.readOnN(res, 1, w) |> World.settle(res)) ::
        ("choice", (res, w) -> toChoice(res, w)) ::
        ("dusk", (res, w) -> World.readOnN(res, 1, World.pickOption(res, 0, toChoice(res, w)))) ::
        ("shop", (res, w) -> World.readOnN(res, 3, World.pickOption(res, 0, toChoice(res, w)))) ::
        ("log", (res, w) -> { backlogOpen = true | World.readOnN(res, 1, World.pickOption(res, 0, toChoice(res, w))) }) :: Nil

    def sceneOf(name: String, res: Res.Res, w0: World.World): Option[World.World] =
        List.find(p -> fst(p) == name, table()) |> Option.map(p -> snd(p)(res, w0))
}
