// E2e — e2e/<名前>.flow の語彙（App.withFlow の表と指紋）と、画面なしで流す入口。
// roles・probes・fingerprint はゲームを作る人が書く。src/dev/ はゲームの遊びを直す時は読まない物（出荷はされる）。
// flow の書き方は engine の engine_world/src/Flow.flix 冒頭。名前の一覧は流すたびに e2e/vocab.json へ書き出す。
//   make flow FLOW=e2e/quit.flow   画面なしで最後まで流す
mod E2e {
    use fge::{Flow, InputMap, Resources, Vec2}
    use fge::GameEngine.Key

    /// make flow（bin/fge flow run|check）が流す入口。
    pub def play(): Unit \ IO =
        run { Flow.Cli.main(Game.app(Controls.loadDocs())) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO

    /// 語彙 e2e/vocab.json だけを書く入口（bin/headless-run が jar を作った時に流す・make flow-vocab）。
    pub def vocab(): Unit \ IO =
        run { Flow.Cli.writeVocabOf(Game.app(Controls.loadDocs())) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO

    /// 役の名前 → キー（表の先頭のキーを押す。player.keys.json の既定と同じ）。
    def roles(): InputMap.Table[String] =
        (Key.Left, "left") :: (Key.Right, "right") :: (Key.Up, "up") :: (Key.Down, "down") ::
        (Key.Enter, "confirm") :: (Key.Escape, "cancel") :: Nil

    /// 主人公の中心（出ていない画面では -1）。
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

    /// 指紋の元（記録の再生が比べる）: 進行に効く欄だけ。
    pub def fingerprint(_res: Res.Res, w: World.World): String =
        let at = World.heroAt(w) |> Option.map(p -> "${p#x},${p#y}") |> Option.getWithDefault("-");
        "hero=${at}|quit=${w#quit}"
}
