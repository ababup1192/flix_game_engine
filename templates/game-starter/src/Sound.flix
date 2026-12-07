mod Sound {
    use fge::App

    // WhyNot: 名前を project.json の sounds と別にしない（音を足したら sounds にも書く）。
    pub enum Se with Eq, ToString {
        case Blip
        case Ok
    }

    pub enum Bgm with Eq, ToString {
        case Field
    }

    pub def seName(se: Se): String = match se {
        case Se.Blip => "se_blip"
        case Se.Ok   => "se_ok"
    }

    pub def bgmName(bgm: Bgm): String = match bgm {
        case Bgm.Field => "bgm_field"
    }

    /// 前後の World の差から、このフレームで鳴らし始める効果音。
    pub def cuesOf(ws: { before = World.World, after = World.World }): List[Se] =
        let began = World.isTitle(ws#before) and not World.isTitle(ws#after);
        let asked = not World.isAskingQuit(ws#before) and World.isAskingQuit(ws#after);
        (if (began) Se.Ok :: Nil else Nil) ++ (if (asked) Se.Blip :: Nil else Nil)

    pub def bgmOf(_w: World.World): List[Bgm] = Bgm.Field :: Nil

    def bgmVolume(): Float64 = 0.6

    pub def cueNames(ws: { before = World.World, after = World.World }): List[String] =
        cuesOf(ws) |> List.map(seName)

    pub def sustainOf(w: World.World): List[App.Sustain] =
        bgmOf(w) |> List.map(b -> { name = bgmName(b), volume = bgmVolume(), pitch = 1.0 })

    pub def bedNamesOf(beds: List[App.Sustain]): List[String] =
        beds |> List.map(b -> b#name)
}
