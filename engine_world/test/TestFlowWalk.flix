// TestFlowWalk — flow の walk・face・問い near を、CharacterBody3d で歩く小さな一人称のゲームで固定する（画面なし）。
// ゲーム: W で前へ 1.5 m/秒・Left / Right で 90 度/秒回る。yaw は 0 で +Z・右へ回ると +X の方へ増える。
// 体は半径 0.25・高さ 1.6・上れる段差 0.3 m。床は y = 0 の大きな板。fps 60。
mod TestFlowWalk {
    use GameEngine.Key

    type alias Walk = { boxes = CollisionWorld3d.CollisionWorld3d, body = CharacterBody3d.Body, yaw = Float64,
                        places = Map[String, Flow.Place] }

    def settings(): CharacterBody3d.Settings = CharacterBody3d.settings(0.25, 1.6)

    def box(cx: Float64, cy: Float64, cz: Float64, hx: Float64, hy: Float64, hz: Float64): CollisionShape3d.Box3d =
        CollisionShape3d.box3d(Vec3.v3(cx, cy, cz), Vec3.v3(hx, hy, hz))

    def floor(): CollisionShape3d.Box3d = box(0.0, -0.5, 0.0, 50.0, 0.5, 50.0)

    def place(x: Float64, y: Float64, z: Float64): Flow.Place = { at = Vec3.v3(x, y, z), radius = 0.5 }

    /// 足元 (x, y, z) に置いて床に合わせ、yaw 度を向いた World。
    def startOf(boxes: List[CollisionShape3d.Box3d], x: Float64, y: Float64, z: Float64, yawDeg: Float64,
                places: Map[String, Flow.Place]): Walk =
        let world = CollisionWorld3d.build(2.0, boxes);
        { boxes = world, body = CharacterBody3d.snapToFloor(world, Nil, settings(), CharacterBody3d.bodyAt(Vec3.v3(x, y, z))),
          yaw = yawDeg * Num.pi() / 180.0, places = places }

    def step(frame: App.Frame, w: Walk): Walk =
        let turn = (if (Set.memberOf(Key.Right, frame#down)) 1.0 else 0.0) - (if (Set.memberOf(Key.Left, frame#down)) 1.0 else 0.0);
        let yaw = w#yaw + turn * Num.pi() / 2.0 * frame#dt;
        let speed = if (Set.memberOf(Key.W, frame#down)) 1.5 else 0.0;
        let motion = Vec3.v3(Num.sin(yaw) * speed, 0.0, Num.cos(yaw) * speed);
        { yaw = yaw, body = CharacterBody3d.moveAndSlide(w#boxes, Nil, settings(), motion, frame#dt, w#body) | w }

    def poseOf(w: Walk): Flow.Pose =
        { feet = w#body#feet, facing = Vec3.v3(Num.sin(w#yaw), 0.0, Num.cos(w#yaw)), onFloor = CharacterBody3d.isOnFloor(w#body) }

    def table(): Flow.Table[Walk] =
        { roles = _ -> (Key.W, "forward") :: (Key.Left, "turnLeft") :: (Key.Right, "turnRight") :: Nil,
          probes = { name = "yaw", doc = "向き（度）", read = Flow.Probe.Num(w -> Float64.round(w#yaw * 180.0 / Num.pi())) } :: Nil,
          walker = Some({ pose = poseOf, places = w -> w#places, forward = "forward", turn = Flow.Turn.Keys("turnLeft", "turnRight") })
          | Flow.emptyTable() }

    def appFrom(start: Walk): App.App[Walk, {}] =
        App.make(start) |> App.addSystem(step) |> App.withFlow(table())

    /// 本文を start の World から流した結果: 成功なら notes、失敗なら (行, 理由)。
    def played(start: Walk, text: String): Result[(Int32, String), List[String]] \ Fs.FileRead =
        let app = appFrom(start);
        match Flow.Parse.parseText(Flow.vocabOf(app, start), "body", text) {
            case Err(problems) => Err((0, Flow.Parse.problemsText(problems)))
            case Ok(script) => match Flow.play(app, { design = Vec2.zero(), limit = 10000 }, script, { world = start, state = App.freshStepState() }) {
                case Ok(outcome)  => Ok(outcome#notes)
                case Err(failure) => Err((failure#at#number, failure#why))
            }
        }

    /// 失敗の理由の先頭（「（」の前まで。秒や足元の数を比べない）。
    def failHead(r: Result[(Int32, String), List[String]]): String = match r {
        case Err((n, why)) => "${n}: " + (String.indexOf(substr = "（", why) |> Option.map(i -> String.takeLeft(i, why)) |> Option.getWithDefault(why))
        case Ok(_)         => "（通った）"
    }

    def openField(): Walk =
        startOf(floor() :: Nil, 0.0, 0.0, 0.0, 0.0,
                Map#{"door" => place(3.0, 0.0, 4.0), "east" => place(5.0, 0.0, 0.0), "home" => place(0.0, 0.0, 0.0)})

    // ════════════════════════════════════════════════════════════════════
    // 着く・向く・near
    // ════════════════════════════════════════════════════════════════════

    /// 右前の場所へ歩くと着いて、near がその名前になる。
    @Test
    def testWalkArrivesAndNearNamesThePlace(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = "（通った）", failHead(played(openField(), "walk door\nexpect near=door")))

    /// 着いた walk は notes に秒・道のり・上った高さを残す。
    @Test
    def testWalkLeavesANote(): Unit \ Assert + Fs.FileRead =
        let note = played(openField(), "walk door") |> Result.toOption |> Option.flatMap(List.head) |> Option.getWithDefault("");
        Assert.assertTrue(String.startsWith(prefix = "walk door ", note) and String.contains(substr = "上った高さ +0.0 m", note))

    /// face は歩かずに向きだけ合わせる（+X の場所へ 90 度右）。
    @Test
    def testFaceTurnsWithoutWalking(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = "（通った）", failHead(played(openField(), "face east\nexpect yaw>=87&yaw<=93&near=home")))

    /// どの場所にも入っていなければ near は -。
    @Test
    def testNearIsDashOutsideEveryPlace(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = "（通った）", failHead(played(openField(), "hold forward 1\nexpect near=-")))

    // ════════════════════════════════════════════════════════════════════
    // 詰まった・落ちた・max
    // ════════════════════════════════════════════════════════════════════

    /// 上れる段差（0.3 m）より高い 0.6 m の台の上の場所へは上れず、詰まったで止まる。
    @Test
    def testWalkStopsWhenStuckOnATallStep(): Unit \ Assert + Fs.FileRead =
        let start = startOf(floor() :: box(0.0, 0.3, 4.0, 3.0, 0.3, 1.0) :: Nil, 0.0, 0.0, 0.0, 0.0,
                            Map#{"top" => place(0.0, 0.6, 4.0)});
        Assert.assertEq(expected = "1: walk top: 詰まった", failHead(played(start, "walk top")))

    /// 高い台（上面 y = 5）のふちの先の場所へ歩くと、落ちたで止まる。
    @Test
    def testWalkStopsWhenFallingOffAnEdge(): Unit \ Assert + Fs.FileRead =
        let start = startOf(floor() :: box(0.0, 2.5, 0.0, 3.0, 2.5, 2.0) :: Nil, 0.0, 5.0, 0.0, 0.0,
                            Map#{"air" => place(0.0, 5.0, 6.0)});
        Assert.assertEq(expected = "1: walk air: 落ちた", failHead(played(start, "walk air")))

    /// 3 m 上の場所の真下まで来ると、高さが違うと言って止まる（下で回り続けない）。
    @Test
    def testWalkStopsUnderAPlaceAtAnotherHeight(): Unit \ Assert + Fs.FileRead =
        let start = startOf(floor() :: Nil, 0.0, 0.0, 0.0, 0.0, Map#{"loft" => place(0.0, 3.0, 2.0)});
        Assert.assertEq(expected = "1: walk loft: 真上か真下に来たが高さが 3.0 m 違う", failHead(played(start, "walk loft")))

    /// max の秒で着かなければ max で止まる。
    @Test
    def testWalkStopsAtMax(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = "1: walk door: max", failHead(played(openField(), "walk door max 0.5")))

    // ════════════════════════════════════════════════════════════════════
    // 読み手
    // ════════════════════════════════════════════════════════════════════

    /// 知らない場所の名前には近い名前の案が付く。
    @Test
    def testUnknownPlaceSuggestsTheName(): Unit \ Assert + Fs.FileRead =
        Assert.assertEq(expected = Err((0, "body:1: 場所 'dor' は無い（もしかして: door）\n    walk dor")), played(openField(), "walk dor"))

    /// walker を宣言していないゲームの walk は読めない。
    @Test
    def testWalkNeedsAWalker(): Unit \ Assert =
        let app = App.make(openField()) |> App.addSystem(step) |> App.withFlow(Flow.emptyTable());
        let why = match Flow.Parse.parseText(Flow.vocabOf(app, openField()), "body", "walk door") {
            case Err(p :: _) => p#why
            case _           => "（読めた）"
        };
        Assert.assertEq(expected = "walk はゲームの flow の表（App.withFlow）に walker が無い（宣言済みなら make flow-vocab）", why)
}
