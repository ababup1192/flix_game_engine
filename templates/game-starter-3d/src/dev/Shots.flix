// WhyNot: 描き出しの物（HeadlessRender・HeadlessFont・java.io）を引かない — Game.app から engine_tools へつながり、ブラウザ版で組めなくなる。
mod Shots {
    use fge::Vec3

    // WhyNot: 名前をここ・sceneOf・project.json の shots・assets/*.scenes.json の name で別々にしない（場面を足したら全部へ足す。make render と SHOT の当たりはこの並びを見る）。
    pub def names(): List[String] =
        "title" :: "main" :: "walk" :: "ramp" :: "quit" :: Nil

    pub def worldOf(name: String, res: Res.Res): Option[World.World] = sceneOf(name, res, initialWorld())

    def initialWorld(): World.World = { t = renderTime() | World.initial() }

    // WhyNot: 実時間を使わない。瞬きも表紙のカメラの回りもこの t だけで決まり、固定値なら何度生成しても同じ PNG が出る（スナップショットのバイト比較）。
    // WhyNot: 0・3 の倍数にしない — 瞬きの周期（3 秒）の頭で目が閉じた絵になる。表紙の案内の点滅が見える時刻でもある。
    def renderTime(): Float64 = 2.0

    def push(res: Res.Res, forward: Float64, strafe: Float64, dt: Float64, w: World.World): World.World =
        World.step(res, { forward = forward, strafe = strafe, turn = 0.0, look = { x = 0.0, y = 0.0 } }, dt, w)

    // WhyNot: 全場面の表にしない。名前で引くので、SHOT で 1 枚だけ生成するときに残りの場面を組まない。
    def sceneOf(name: String, res: Res.Res, w0: World.World): Option[World.World] =
        match name {
            case "title" => Some(w0)
            case "main"  => Some(push(res, 0.0, 0.0, 0.0, push(res, -1.0, 0.0, 0.25, World.placeAt(res, Vec3.v3(-1.45, 0.6, -1.8), 0.0, w0))))
            case "walk"  => Some(push(res, 0.0, 1.0, 0.12, World.placeAt(res, Vec3.v3(-2.5, 0.6, -1.0), 0.0, w0)))
            case "ramp"  => Some(World.placeAt(res, Vec3.v3(6.5, 0.3, 2.5), 0.0, w0))
            case "quit"  => Some(World.askQuit(World.begin(res, w0)))
            case _       => None
        }
}
