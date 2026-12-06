// E2e — e2e/<名前>.flow の語彙（App.withFlow の表と指紋）と、画面なしで流す入口。
// flow の書き方は engine の engine_world/src/Flow.flix 冒頭。名前の一覧は流すたびに e2e/vocab.json へ書き出す。
//   make flow FLOW=e2e/quit.flow   画面なしで最後まで流す
mod E2e {
    use fge::{App, Flow, HeadlessLoad, InputMap, Num, Resources, Vec3}
    use fge::GameEngine.Key

    /// make flow（bin/fge flow run|check）が流す入口。
    pub def play(): Unit \ IO = App.Headless.exitWith(playJob(App.Headless.requestFromProcess()))

    def playJob(req: App.Headless.Request): Int32 \ IO =
        run { Flow.Cli.mainOf(Game.app(HeadlessLoad.handle(Controls.loadDocs)), App.Headless.envOf(req)) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO

    /// 語彙 e2e/vocab.json だけを書く入口（bin/headless-run が jar を作った時に流す・make flow-vocab）。
    pub def vocab(): Unit \ IO = App.Headless.exitWith(vocabJob(App.Headless.requestFromProcess()))

    def vocabJob(req: App.Headless.Request): Int32 \ IO =
        run { Flow.Cli.vocabMainOf(Game.app(HeadlessLoad.handle(Controls.loadDocs)), App.Headless.envOf(req)) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO

    /// 常駐（App.Headless.serveJobs）が /run で流す E2e の入口の束。
    pub def jobs(): List[App.Headless.Job] =
        App.Headless.job("E2e", "play", req -> playJob(req)) ::
        App.Headless.job("E2e", "vocab", req -> vocabJob(req)) :: Nil

    /// 役の名前 → キー（表の先頭のキーを押す。player.keys.json の既定と同じ）。
    def roles(): InputMap.Table[String] =
        (Key.W, "forward") :: (Key.S, "back") :: (Key.A, "left") :: (Key.D, "right") ::
        (Key.Q, "turnLeft") :: (Key.E, "turnRight") :: (Key.Enter, "confirm") :: (Key.Escape, "cancel") :: Nil

    /// 足元の 1 つの値（出ていない画面では -1）。
    def feetCoord(pick: Vec3.Vec3 -> Float64, w: World.World): Float64 =
        World.feetOf(w) |> Option.map(pick) |> Option.getWithDefault(-1.0)

    /// flow の表: 役と問い。walk・face の行き先は場所の Doc（mygame.places.json）。
    pub def table(): Flow.Table[Resources.With[Res.Res, World.World]] =
        { roles = _ -> roles(),
          probes =
              { name = "x", doc = "足元の x（m。出ていない画面では -1）", read = Flow.Probe.Num(Resources.read((_, w) -> feetCoord(p -> p#x, w))) } ::
              { name = "y", doc = "足元の高さ（m。段と坂で変わる）", read = Flow.Probe.Num(Resources.read((_, w) -> feetCoord(p -> p#y, w))) } ::
              { name = "z", doc = "足元の z（m。出ていない画面では -1）", read = Flow.Probe.Num(Resources.read((_, w) -> feetCoord(p -> p#z, w))) } ::
              { name = "screen", doc = "今の画面（Title・Play）", read = Flow.Probe.Text(Resources.read((_, w) -> World.screenName(w))) } ::
              { name = "quit", doc = "終了の確認（Playing・Asking・Confirmed）", read = Flow.Probe.Text(Resources.read((_, w) -> "${w#quit}")) } :: Nil,
          walker = Some({ pose = Resources.read((_, w) -> poseOf(w)), places = Resources.read((res, _) -> PlacesDoc.placesOf(res#places)),
                          forward = "forward", turn = Flow.Turn.Keys("turnLeft", "turnRight") })
          | Flow.emptyTable() }

    /// walk・face が読む体の様子（歩く向きはカメラの向き）。
    def poseOf(w: World.World): Flow.Pose =
        let yaw = World.yawOf(w);
        { feet = World.feetOf(w) |> Option.getWithDefault(Vec3.zero()), facing = Vec3.v3(Num.sin(yaw), 0.0, Num.cos(yaw)), onFloor = World.isOnFloor(w) }

    /// 指紋の元（記録の再生が比べる）: 進行に効く欄だけ（足元は cm に丸める）。
    pub def fingerprint(_res: Res.Res, w: World.World): String =
        let cm = (v: Float64) -> Int32.toString(Float64.round(v * 100.0) |> Float64.tryToInt32 |> Option.getWithDefault(0));
        let at = World.feetOf(w) |> Option.map(p -> "${cm(p#x)},${cm(p#y)},${cm(p#z)}") |> Option.getWithDefault("-");
        "feet=${at}|quit=${w#quit}"
}
