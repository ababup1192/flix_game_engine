// Shots — 描き出しの場面（make render-all の 1 枚）の World を組む。描き出し（SceneRender）と実機（Game の App.withShots。
// START=shot:<場面>）が同じ関数で組むので、実機で開いた場面は描き出しの絵と同じ World から始まる。
// WhyNot: 描き出しの物（HeadlessRender・HeadlessFont・java.io）を引かない — Game.app から engine_tools へつながり、ブラウザ版で組めなくなる。
mod Shots {
    use fge::Vec3

    /// 描き出せる場面の名前。make render の使い方も SHOT の当たり判定も、この並びが source of truth。
    /// 場面の題と一言（Studio のギャラリーに出るラベル）は assets/*.scenes.json 側で、name をここの名前とそろえる。
    /// 場面を足したら、ここと sceneOf と project.json の shots を一緒に足す。
    pub def names(): List[String] =
        "title" :: "main" :: "walk" :: "ramp" :: "quit" :: Nil

    /// 名前 → 描き出しと同じ初めの World（initialWorld）から組んだ場面の World。描き出しはこの World をそのまま描く。
    pub def worldOf(name: String, res: Res.Res): Option[World.World] = sceneOf(name, res, initialWorld())

    /// 描き出しの初めの World（時刻は renderTime）。
    def initialWorld(): World.World = { t = renderTime() | World.initial() }

    /// 生成するときの時刻（秒）。実時間でなく固定値を使う — 瞬きも表紙のカメラの回りもこの t
    /// だけで決まるので、何度生成しても同じ PNG が出る（スナップショットのバイト比較が成り立つ）。
    /// WhyNot: 0・3 の倍数にしない — 瞬きの周期（3 秒）の頭で目が閉じた絵になる。表紙の案内の点滅が見える時刻でもある。
    def renderTime(): Float64 = 2.0

    /// 入力 1 コマ（前後 forward・左右 strafe）を dt 秒だけ進める。
    def push(res: Res.Res, forward: Float64, strafe: Float64, dt: Float64, w: World.World): World.World =
        World.step(res, { forward = forward, strafe = strafe, turn = 0.0, look = { x = 0.0, y = 0.0 } }, dt, w)

    /// 名前 → その場面の World。names と対で保つ。名前で引く形にしてあるので、
    /// SHOT で 1 枚だけ生成するときに残りの場面は組まない。
    def sceneOf(name: String, res: Res.Res, w0: World.World): Option[World.World] =
        match name {
            case "title" => Some(w0)
            case "main"  => Some(push(res, 0.0, 0.0, 0.0, push(res, -1.0, 0.0, 0.25, World.placeAt(res, Vec3.v3(-1.45, 0.6, -1.8), 0.0, w0))))   // カメラの方へ振り向いて立つ（体は歩く向きへ回る）
            case "walk"  => Some(push(res, 0.0, 1.0, 0.12, World.placeAt(res, Vec3.v3(-2.5, 0.6, -1.0), 0.0, w0)))   // 右へ 0.5 歩ぶん進んだ横向きの姿（手足が最も振れる）
            case "ramp"  => Some(World.placeAt(res, Vec3.v3(6.5, 0.3, 2.5), 0.0, w0))   // 東の坂の途中（坂の横から見て傾きが読める）
            case "quit"  => Some(World.askQuit(World.begin(res, w0)))   // Esc・閉じるボタンで出る終了の確認（Layer.Prompt）
            case _       => None
        }
}
