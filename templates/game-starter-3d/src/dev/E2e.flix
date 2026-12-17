mod E2e {
    use fge::{Flow, HeadlessLoad, InputMap, Num, Resources, Vec3}
    use fge::GameEngine.Key

    pub def play(): Unit \ IO =
        run { Flow.Cli.main(Game.app(HeadlessLoad.handle(Controls.loadDocs))) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO

    pub def vocab(): Unit \ IO =
        run { Flow.Cli.writeVocabOf(Game.app(HeadlessLoad.handle(Controls.loadDocs))) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO

    // WhyNot: player.keys.json の既定と別のキーにしない（表の先頭のキーを押す）。
    def roles(): InputMap.Table[String] =
        (Key.W, "forward") :: (Key.S, "back") :: (Key.A, "left") :: (Key.D, "right") ::
        (Key.Q, "turnLeft") :: (Key.E, "turnRight") :: (Key.Space, "jump") :: (Key.Enter, "confirm") :: (Key.Escape, "cancel") :: Nil

    def feetCoord(pick: Vec3.Vec3 -> Float64, w: World.World): Float64 =
        World.feetOf(w) |> Option.map(pick) |> Option.getWithDefault(-1.0)

    /// flow の表: 役と問い。
    pub def table(): Flow.Table[Resources.With[Res.Res, World.World]] =
        { roles = _ -> roles(),
          probes =
              { name = "x", doc = "足元の x（m。出ていない画面では -1）", read = Flow.Probe.Num(Resources.read((_, w) -> feetCoord(p -> p#x, w))) } ::
              { name = "y", doc = "足元の高さ（m。段と坂で変わる）", read = Flow.Probe.Num(Resources.read((_, w) -> feetCoord(p -> p#y, w))) } ::
              { name = "z", doc = "足元の z（m。出ていない画面では -1）", read = Flow.Probe.Num(Resources.read((_, w) -> feetCoord(p -> p#z, w))) } ::
              { name = "grounded", doc = "床に立っているか", read = Flow.Probe.Text(Resources.read((_, w) -> if (World.isOnFloor(w)) "yes" else "no")) } ::
              { name = "screen", doc = "今の画面（Title・Play）", read = Flow.Probe.Text(Resources.read((_, w) -> World.screenName(w))) } ::
              { name = "quit", doc = "終了の確認（Playing・Asking・Confirmed）", read = Flow.Probe.Text(Resources.read((_, w) -> "${w#quit}")) } :: Nil,
          walker = Some({ pose = Resources.read((_, w) -> poseOf(w)), places = Resources.read((res, _) -> PlacesDoc.placesOf(res#places)),
                          forward = "forward", turn = Flow.Turn.Keys("turnLeft", "turnRight") })
          | Flow.emptyTable() }

    def poseOf(w: World.World): Flow.Pose =
        let yaw = World.yawOf(w);
        { feet = World.feetOf(w) |> Option.getWithDefault(Vec3.zero()), facing = Vec3.v3(Num.sin(yaw), 0.0, Num.cos(yaw)), onFloor = World.isOnFloor(w) }

    // WhyNot: 時刻など進行に効かない欄を入れない。記録の再生が比べる指紋がぶれる（足元は cm に丸める）。
    pub def fingerprint(_res: Res.Res, w: World.World): String =
        let cm = (v: Float64) -> Int32.toString(Float64.round(v * 100.0) |> Float64.tryToInt32 |> Option.getWithDefault(0));
        let at = World.feetOf(w) |> Option.map(p -> "${cm(p#x)},${cm(p#y)},${cm(p#z)}") |> Option.getWithDefault("-");
        "feet=${at}|quit=${w#quit}"
}
