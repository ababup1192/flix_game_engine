mod Sound {
    use fge::App

    // WhyNot: 名前を project.json の sounds と別にしない（音を足したら sounds にも書く）。
    pub enum Se with Eq, ToString {
        case Blip
        case Ok
    }

    pub def seName(se: Se): String = match se {
        case Se.Blip => "se_blip"
        case Se.Ok   => "se_ok"
    }

    /// 前後の World の差から、このフレームで鳴らし始める効果音。
    pub def cuesOf(ws: { before = World.World, after = World.World }): List[Se] =
        let began = World.isTitle(ws#before) and not World.isTitle(ws#after);
        let asked = not World.isAskingQuit(ws#before) and World.isAskingQuit(ws#after);
        (if (began) Se.Ok :: Nil else Nil) ++ (if (asked) Se.Blip :: Nil else Nil)

    pub def cueNames(ws: { before = World.World, after = World.World }): List[String] =
        cuesOf(ws) |> List.map(seName)

    // WhyNot: 仮の曲を置かない。残ったまま配られるので、BGM はこのゲームのために作ってから足す（bin/fge guide BGM）。
    /// このフレームで鳴り続けていてほしい音（BGM・環境音）。
    pub def sustainOf(_w: World.World): List[App.Sustain] = Nil

    pub def bedNamesOf(beds: List[App.Sustain]): List[String] =
        beds |> List.map(b -> b#name)
}
