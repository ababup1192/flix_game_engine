// Sound — 音の名前と、World からそれを導く純粋な関数。鳴らす配線は Game.app（App.withAudio・App.withSustained）。
// 音の元は art/sound.snd.star（bin/fge snd build で atelier/ へ WAV）。足した音は project.json の sounds にも書く。
mod Sound {
    use fge::App

    /// 効果音。名前は project.json の sounds と同じ。
    pub enum Se with Eq, ToString {
        case Blip
        case Ok
    }

    /// 曲（鳴り続ける音）。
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
    /// 始める（表紙から遊びへ）で Ok・終了の確認の窓を開くで Blip。
    pub def cuesOf(ws: { before = World.World, after = World.World }): List[Se] =
        let began = World.isTitle(ws#before) and not World.isTitle(ws#after);
        let asked = not World.isAskingQuit(ws#before) and World.isAskingQuit(ws#after);
        (if (began) Se.Ok :: Nil else Nil) ++ (if (asked) Se.Blip :: Nil else Nil)

    /// 今流し続ける曲（起動から鳴らし、止めない）。
    pub def bgmOf(_w: World.World): List[Bgm] = Bgm.Field :: Nil

    /// 曲の音量。
    def bgmVolume(): Float64 = 0.6

    /// App.withAudio へ渡す形（鳴らす名前の並び）。
    pub def cueNames(ws: { before = World.World, after = World.World }): List[String] =
        cuesOf(ws) |> List.map(seName)

    /// App.withSustained へ渡す形。
    pub def sustainOf(w: World.World): List[App.Sustain] =
        bgmOf(w) |> List.map(b -> { name = bgmName(b), volume = bgmVolume(), pitch = 1.0 })

    /// 宣言の名前の並び（テストが配線を見る時に使う）。
    pub def bedNamesOf(beds: List[App.Sustain]): List[String] =
        beds |> List.map(b -> b#name)
}
