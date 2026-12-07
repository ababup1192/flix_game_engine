// WhyNot: 描き出しの物（HeadlessRender・HeadlessFont・java.io）を引かない — Game.app から engine_tools へつながり、ブラウザ版で組めなくなる。
mod Shots {
    // WhyNot: 名前をここ・sceneOf・project.json の shots・assets/*.scenes.json の name で別々にしない（場面を足したら全部へ足す。make render と SHOT の当たりはこの並びを見る）。
    pub def names(): List[String] =
        "title" :: "main" :: "walk" :: "quit" :: Nil

    pub def worldOf(name: String, res: Res.Res): Option[World.World] = sceneOf(name, res, initialWorld())

    def initialWorld(): World.World = { t = renderTime() | World.initial() }

    // WhyNot: 実時間を使わない。空の流れも草の揺れもこの t だけで決まり、固定値なら何度生成しても同じ PNG が出る（スナップショットのバイト比較）。
    def renderTime(): Float64 = 3.0

    // WhyNot: 全場面の表にしない。名前で引くので、SHOT で 1 枚だけ生成するときに残りの場面を組まない。
    def sceneOf(name: String, res: Res.Res, w0: World.World): Option[World.World] =
        match name {
            case "title" => Some(w0)
            case "main"  => Some(World.begin(w0))
            case "walk"  => Some(World.step(res, { x = -1.0, y = 0.0 }, 0.0, World.placeHero(res, { x = 330.0, y = 215.0 }, w0)))
            case "quit"  => Some(World.askQuit(World.begin(w0)))
            case _       => None
        }
}
