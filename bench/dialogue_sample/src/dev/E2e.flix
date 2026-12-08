mod E2e {
    use fge::{Flow, InputMap, Resources}
    use fge::GameEngine.Key
    use Plugin.Conversation
    use Plugin.SaveSlots

    pub def play(): Unit \ IO =
        run { Flow.Cli.main(Game.app(Controls.loadDocs())) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO

    pub def vocab(): Unit \ IO =
        run { Flow.Cli.writeVocabOf(Game.app(Controls.loadDocs())) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO

    def roles(): InputMap.Table[String] =
        (Key.Up, "up") :: (Key.Down, "down") :: (Key.Enter, "confirm") :: (Key.Escape, "cancel") :: (Key.Backspace, "back") :: (Key.Tab, "log") :: (Key.F2, "slots") :: (Key.F5, "quicksave") :: (Key.F9, "quickload") :: Nil

    /// flow の表: 役と問い。
    pub def table(): Flow.Table[Resources.With[Res.Res, World.World]] =
        { roles = _ -> roles(),
          probes =
              { name = "line", doc = "今の台詞の字（全文）", read = Flow.Probe.Text(Resources.read((_, w) -> Conversation.view(w)#line)) } ::
              { name = "speaker", doc = "今の話し手", read = Flow.Probe.Text(Resources.read((_, w) -> Conversation.view(w)#speaker)) } ::
              { name = "options", doc = "選択肢の数", read = Flow.Probe.Num(Resources.read((_, w) -> Int32.toFloat64(List.length(Conversation.view(w)#options)))) } ::
              { name = "bg", doc = "背景の鍵", read = Flow.Probe.Text(Resources.read((_, w) -> w#fx#bg)) } ::
              { name = "filled", doc = "埋まっているセーブ枠の数（オート・クイック・手動）", read = Flow.Probe.Num(Resources.read((_, w) -> Int32.toFloat64(filledCount(w)))) } ::
              { name = "cast", doc = "立ち絵の数", read = Flow.Probe.Num(Resources.read((_, w) -> Int32.toFloat64(List.length(w#cast)))) } :: Nil
          | Flow.emptyTable() }

    def filledCount(w: World.World): Int32 =
        let v = SaveSlots.view(w);
        List.length(List.filter(c -> c#filled, v#auto :: v#quick :: v#cells))

    // WhyNot: 時刻など進行に効かない欄を入れない。記録の再生が比べる指紋がぶれる。
    pub def fingerprint(_res: Res.Res, w: World.World): String =
        "${Conversation.view(w)#line}|bg=${w#fx#bg}|cast=${List.length(w#cast)}"
}
