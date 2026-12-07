mod E2e {
    use fge::{Flow, InputMap, Resources, Vec2}
    use fge::GameEngine.Key

    pub def play(): Unit \ IO =
        run { Flow.Cli.main(Game.app(Controls.loadDocs())) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO

    pub def vocab(): Unit \ IO =
        run { Flow.Cli.writeVocabOf(Game.app(Controls.loadDocs())) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO

    // WhyNot: player.keys.json の既定と別のキーにしない（表の先頭のキーを押す）。
    def roles(): InputMap.Table[String] =
        (Key.Left, "left") :: (Key.Right, "right") :: (Key.Up, "up") :: (Key.Down, "down") ::
        (Key.Enter, "confirm") :: (Key.Escape, "cancel") :: Nil

    def heroCoord(pick: Vec2.Vec2 -> Float64, w: World.World): Float64 =
        World.heroAt(w) |> Option.map(pick) |> Option.getWithDefault(-1.0)

    /// flow の表: 役と問い。
    pub def table(): Flow.Table[Resources.With[Res.Res, World.World]] =
        { roles = _ -> roles(),
          probes =
              { name = "x", doc = "主人公の中心の x（出ていない画面では -1）", read = Flow.Probe.Num(Resources.read((_, w) -> heroCoord(p -> p#x, w))) } ::
              { name = "y", doc = "主人公の中心の y（出ていない画面では -1）", read = Flow.Probe.Num(Resources.read((_, w) -> heroCoord(p -> p#y, w))) } ::
              { name = "screen", doc = "今の画面（Title・Play）", read = Flow.Probe.Text(Resources.read((_, w) -> World.screenName(w))) } ::
              { name = "quit", doc = "終了の確認（Playing・Asking・Confirmed）", read = Flow.Probe.Text(Resources.read((_, w) -> "${w#quit}")) } :: Nil
          | Flow.emptyTable() }

    // WhyNot: 時刻など進行に効かない欄を入れない。記録の再生が比べる指紋がぶれる。
    pub def fingerprint(_res: Res.Res, w: World.World): String =
        let at = World.heroAt(w) |> Option.map(p -> "${p#x},${p#y}") |> Option.getWithDefault("-");
        "hero=${at}|quit=${w#quit}"
}
