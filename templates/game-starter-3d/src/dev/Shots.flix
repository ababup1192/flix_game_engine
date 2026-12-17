// WhyNot: 描き出しの物（HeadlessRender・HeadlessFont・java.io）を引かない — Game.app から engine_tools へつながり、ブラウザ版で組めなくなる。
mod Shots {
    use fge::Vec3

    // WhyNot: 場面の名前は project.json の shots（bin/fge render の使い方に出す写し。Go が JVM を起こさず読む）と assets/*.scenes.json の name にもある。足したらそちらへも足す。
    pub def names(): List[String] = List.map(fst, table())

    pub def worldOf(name: String, res: Res.Res): Option[World.World] = sceneOf(name, res, initialWorld())

    def initialWorld(): World.World = { t = renderTime() | World.initial() }

    // WhyNot: 実時間を使わない。瞬きも表紙のカメラの回りもこの t だけで決まり、固定値なら何度生成しても同じ PNG が出る（スナップショットのバイト比較）。
    // WhyNot: 0・3 の倍数にしない — 瞬きの周期（3 秒）の頭で目が閉じた絵になる。表紙の案内の点滅が見える時刻でもある。
    def renderTime(): Float64 = 2.0

    def push(res: Res.Res, forward: Float64, strafe: Float64, dt: Float64, w: World.World): World.World =
        World.step(res, { jump = false, forward = forward, strafe = strafe, turn = 0.0, look = { x = 0.0, y = 0.0 } }, dt, w)

    // WhyNot: 各場面は World を組む関数のまま持つ。SHOT で 1 枚だけ生成するときに、選ばれなかった場面を組まない。
    def table(): List[(String, (Res.Res, World.World) -> World.World)] =
        ("title", (_, w) -> w) ::
        ("main", (res, w) -> push(res, 0.0, 0.0, 0.0, push(res, -1.0, 0.0, 0.25, World.placeAt(res, Vec3.v3(-1.45, Stage.height(0.6), -1.8), 0.0, w)))) ::
        ("walk", (res, w) -> push(res, 0.0, 1.0, 0.12, World.placeAt(res, Vec3.v3(-2.5, Stage.height(0.6), -1.0), 0.0, w))) ::
        ("ramp", (res, w) -> World.placeAt(res, Vec3.v3(6.5, Stage.height(0.3), 2.5), 0.0, w)) ::
        ("quit", (res, w) -> World.askQuit(World.begin(res, w))) ::
        Nil

    def sceneOf(name: String, res: Res.Res, w0: World.World): Option[World.World] =
        List.find(p -> fst(p) == name, table()) |> Option.map(p -> snd(p)(res, w0))
}
