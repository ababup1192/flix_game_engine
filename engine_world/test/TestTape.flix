// TestTape — Tape の clipsOfTimeline（待ち・seek があっても流したフレームの秒で区間を作る）と、
// toJson が tracks を書く形（秒の丸め・並べ替え・同じ値の点を落とす・名前の重なりと空は Err）。
mod TestTape {

    use Util.Json.Json

    enum Cut with Eq, Order, ToString {
        case A
        case Hold
        case B
        case Z
    }

    /// 流す World。frame の番号 × 0.1 秒が壁の時刻（fps 10）。
    type alias World = { wall = Float64 }

    def tagOf(cut: Cut): Tape.ClipTag = { id = ToString.toString(cut), label = ToString.toString(cut), ref = "" }

    /// a 0.5 秒 → 決定キーを待つ → b 0.5 秒 → 長さ 0 の z。
    def withWait(): Timeline.Timeline[Cut] =
        Timeline.buildOrPanic("wait", Timeline.noTempo(), List#{
            Timeline.append(Cut.A, Timeline.Duration.Seconds(0.5)),
            Timeline.waitFor(Cut.Hold),
            Timeline.append(Cut.B, Timeline.Duration.Seconds(0.5)),
            Timeline.append(Cut.Z, Timeline.Duration.Seconds(0.0))
        })

    /// 待ちを抜いた同じ時刻表。
    def withoutWait(): Timeline.Timeline[Cut] =
        Timeline.buildOrPanic("nowait", Timeline.noTempo(), List#{
            Timeline.append(Cut.A, Timeline.Duration.Seconds(0.5)),
            Timeline.append(Cut.B, Timeline.Duration.Seconds(0.5)),
            Timeline.append(Cut.Z, Timeline.Duration.Seconds(0.0))
        })

    /// 壁の時刻 1.2 に決定キーを 1 回押した記録（押す前のフレームは空の記録）。
    def resumedAt(tl: Timeline.Timeline[Cut], world: World): Option[(Timeline.Timeline[Cut], Timeline.Playhead)] =
        let log = if (world#wall >= 1.2) Timeline.resumeOn(1.2, Timeline.playbackLog(), tl) else Timeline.playbackLog();
        Some((tl, Timeline.playheadOn(world#wall, log, tl)))

    def worldAt(i: Int32): World = { wall = Int32.toFloat64(i) / 10.0 }

    def runOf(count: Int32): Tape.Run[World] =
        let played = List.range(0, count) |> List.map(i -> {
            step = { frame = App.emptyFrame(), before = worldAt(i), after = worldAt(i), sounds = Nil, sustained = Nil },
            state = App.freshStepState()
        });
        { game = "g", flow = "f", fps = 10.0, design = { x = 1.0, y = 1.0 }, marks = Nil,
          outcome = { frames = played, marks = Map.empty(), starts = Nil, last = worldAt(count), state = App.freshStepState(), notes = Nil } }

    /// record は比べられないので (タグの id, start, dur) に射影する。
    def shape(c: Timeline.Clip[Tape.ClipTag]): (String, Float64, Float64) = (c#tag#id, c#start, c#dur)

    def clipOf(cut: Cut, clips: List[Timeline.Clip[Tape.ClipTag]]): Option[(String, Float64, Float64)] =
        clips |> List.find(c -> c#tag#id == ToString.toString(cut)) |> Option.map(shape)

    def waitedClips(): List[Timeline.Clip[Tape.ClipTag]] =
        let tl = withWait();
        Tape.clipsOfTimeline(tagOf, resumedAt(tl), runOf(25))

    // ── clipsOfTimeline ──

    @Test
    def testClipBeforeTheWaitStartsWhereItWasPlayed(): Unit \ Assert =
        Assert.assertEq(expected = Some(("A", 0.0, 0.5)), clipOf(Cut.A, waitedClips()))

    @Test
    def testClipAfterTheWaitStartsWhenTheWaitIsResumed(): Unit \ Assert =
        Assert.assertEq(expected = Some(("B", 1.2, 0.5)), clipOf(Cut.B, waitedClips()))

    @Test
    def testZeroLengthClipIsStillEmittedOnce(): Unit \ Assert =
        Assert.assertEq(expected = Some(("Z", 1.7, 0.0)), clipOf(Cut.Z, waitedClips()))

    @Test
    def testWithoutAWaitTheClipsAreTheTimelinesOwn(): Unit \ Assert =
        let tl = withoutWait();
        let own = Timeline.clipsOf(tl) |> List.map(c -> (ToString.toString(c#tag), c#start, c#dur));
        Assert.assertEq(expected = own, Tape.clipsOfTimeline(tagOf, resumedAt(tl), runOf(25)) |> List.map(shape))

    // ── toJson の tracks ──

    def trackOf(name: String, clips: List[Timeline.Clip[Tape.ClipTag]], series: List[Tape.Series]): Tape.Track =
        { name = name, version = 1, title = "", clips = clips, markers = Nil, series = series, data = Json.JNull }

    def clipAt(start: Float64): Timeline.Clip[Tape.ClipTag] =
        { tag = { id = "", label = "x", ref = "" }, start = start, dur = 1.0 }

    def tracksText(tracks: List[Tape.Track]): Result[String, String] =
        Tape.toJson({ tracks = tracks |> List.map(t -> _ -> Ok(t)) | Tape.emptyTable() }, runOf(0))

    /// tracks の 1 本目の欄（無ければ None）。
    def firstTrack(text: Result[String, String]): Option[Map[String, Json]] =
        text |> Result.toOption |> Option.flatMap(DocJson.parse) |> Option.flatMap(JsonCodec.expectObject)
            |> Option.flatMap(root -> Map.get("tracks", root))
            |> Option.flatMap(firstItem)
            |> Option.flatMap(JsonCodec.expectObject)

    def firstItem(array: Json): Option[Json] = match array {
        case Json.JArray(items) => Vector.head(items)
        case _                  => None
    }

    def itemsOf(key: String, track: Map[String, Json]): List[Json] = match Map.get(key, track) {
        case Some(Json.JArray(items)) => Vector.toList(items)
        case _                        => Nil
    }

    def numbersAt(key: String, field: String, track: Map[String, Json]): List[Float64] =
        itemsOf(key, track) |> List.filterMap(JsonCodec.expectObject) |> List.filterMap(Map.get(field)) |> List.filterMap(JsonCodec.expectFloat)

    /// 点 [秒, 値] の秒。
    def secondOf(point: Json): Option[Float64] = firstItem(point) |> Option.flatMap(JsonCodec.expectFloat)

    @Test
    def testToJsonRoundsClipSecondsToThreeDecimals(): Unit \ Assert =
        let text = tracksText(trackOf("t", clipAt(0.12345) :: Nil, Nil) :: Nil);
        Assert.assertEq(expected = Some(0.123 :: Nil), firstTrack(text) |> Option.map(numbersAt("clips", "start")))

    @Test
    def testToJsonSortsClipsByStart(): Unit \ Assert =
        let text = tracksText(trackOf("t", clipAt(2.0) :: clipAt(1.0) :: Nil, Nil) :: Nil);
        Assert.assertEq(expected = Some(1.0 :: 2.0 :: Nil), firstTrack(text) |> Option.map(numbersAt("clips", "start")))

    @Test
    def testToJsonDropsSeriesPointsThatRepeatTheValue(): Unit \ Assert =
        let points = (2.0, Json.JString("b")) :: (0.0, Json.JString("a")) :: (1.0, Json.JString("a")) :: Nil;
        let text = tracksText(trackOf("t", Nil, { name = "s", points = points } :: Nil) :: Nil);
        let times = firstTrack(text) |> Option.map(track -> itemsOf("series", track) |> List.filterMap(JsonCodec.expectObject)
            |> List.flatMap(s -> itemsOf("points", s) |> List.filterMap(secondOf)));
        Assert.assertEq(expected = Some(0.0 :: 2.0 :: Nil), times)

    @Test
    def testToJsonRejectsTrackNamesThatOverlap(): Unit \ Assert =
        Assert.assertEq(expected = true, Result.isErr(tracksText(trackOf("t", Nil, Nil) :: trackOf("t", Nil, Nil) :: Nil)))

    @Test
    def testToJsonRejectsAnEmptyTrackName(): Unit \ Assert =
        Assert.assertEq(expected = true, Result.isErr(tracksText(trackOf("", Nil, Nil) :: Nil)))

    @Test
    def testToJsonStopsAtATrackMakersErr(): Unit \ Assert =
        let table = { tracks = (_ -> Err("作れない")) :: Nil | Tape.emptyTable() };
        Assert.assertEq(expected = Err("作れない"), Tape.toJson(table, runOf(0)))
}
