// Flow.Internal.Input — 流す 1 フレームの入力の組み立てと、記録の再生で読ませるファイル。ゲームからは使わない。
pub mod Flow.Internal.Input {
    use GameEngine.Key
    use Flow.{File, Opt, noOpt, padKindOf, roundToNanos}
    use Flow.Internal.Rest.{RestOf, restRec}

    /// 行の手の付け足し（Opt）。
    // WhyNot: Opt の record のまま frames・advance・press に渡さない — 17 欄の型が w に多相な def の Monomorph に載る。
    pub enum OptOf(Opt)

    pub def optRec(o: OptOf): Opt = match o { case OptOf.OptOf(x) => x }

    pub def noOptOf(): OptOf = OptOf.OptOf(noOpt())

    /// ns（フレームごとの経過ナノ秒）を書いた行か。
    pub def isRaw(o: OptOf): Bool = not List.isEmpty(optRec(o)#ns)

    /// 2 フレーム目からの付け足し（押した瞬間・クリック・動きは 1 フレーム目だけ）。
    pub def laterOpt(o: OptOf): OptOf = OptOf.OptOf({ pressed = None, click = None, moved = None | optRec(o) })

    /// index 番目のフレームの経過秒（ns・dt が無ければ fallback）。
    pub def dtAt(o: OptOf, index: Int32, fallback: Float64): Float64 =
        let opt = optRec(o);
        match List.nth(index, opt#ns) {
            case Some(nanos) => Int64.toFloat64(nanos) / 1000000000.0
            case None        => opt#dt |> Option.map(roundToNanos) |> Option.getWithDefault(fallback)
        }

    pub enum FrameOf(App.Frame)

    /// 手の様子と opt から 1 フレームの Frame と、そのフレームの後の手の様子にした rest を組む。
    // WhyNot: advance の中で組まない — advance は w に多相で、App.Frame の record の式が w ごとに Monomorph で作り直される。
    pub def frameOf(design: Vec2.Vec2, dt: Float64, extra: Set[Key], o: OptOf, r: RestOf): (FrameOf, RestOf) =
            let opt = optRec(o);
            let rec = restRec(r);
            let hand = rec#hand;
            let down = opt#keys |> Option.getWithDefault(Set.union(hand#held, extra));
            let cursor = opt#at |> Option.getWithDefault(hand#cursor);
            let button = opt#mouse or Set.memberOf(GameEngine.MouseButton.Left, hand#buttons);
            let others = Set.union(opt#otherButtons, Set.remove(GameEngine.MouseButton.Left, hand#buttons));
            let derivedClicks = Set.difference(others, hand#prevOtherButtons);
            let leftClicked = opt#click |> Option.getWithDefault(button and not hand#prevButton);
            let otherClicks = opt#otherClicks |> Option.getWithDefault(derivedClicks);
            let moved = hand#prevCursor |> Option.exists(p -> p#x != cursor#x or p#y != cursor#y);
            let focused = opt#focus |> Option.getWithDefault(hand#focused);
            let padKind = if (Option.nonEmpty(opt#padKind)) opt#padKind else hand#padKind;
            let frame = { down = down,
                          justPressed = opt#pressed |> Option.getWithDefault(Set.difference(down, hand#prevDown)),
                          dt = dt, viewport = design, cursor = cursor,
                          mouseDown = button,
                          mouseClicked = leftClicked,
                          mouseButtons = withLeft(button, others),
                          mouseClickedButtons = withLeft(leftClicked, otherClicks),
                          mouseMoved = opt#moved |> Option.getWithDefault(moved),
                          wheel = opt#wheel, padTouched = opt#pad,
                          leftStick = opt#lstick, rightStick = opt#rstick,
                          padKind = padKind |> Option.getWithDefault(padKindOf(opt#pad)),
                          windowFocused = focused,
                          mouseDelta = opt#look |> Option.getWithDefault(App.Internal.Frame.cursorDelta(hand#prevCursor, cursor))
                          | App.emptyFrame() };
            let nextHand = { cursor = cursor, prevDown = down, prevButton = button, prevOtherButtons = others, prevCursor = Some(cursor),
                             held = opt#keys |> Option.getWithDefault(hand#held), focused = focused, padKind = padKind | hand };
            (FrameOf.FrameOf(frame), RestOf.RestOf({ hand = nextHand | rec }))

    /// others（右と中）に、left が真なら左を足した集合。
    pub def withLeft(left: Bool, others: Set[GameEngine.MouseButton]): Set[GameEngine.MouseButton] =
        if (left) Set.insert(GameEngine.MouseButton.Left, others) else others

    /// files を読ませる Fs.FileRead で f を流す（記録の再生。載っていないパスは本物のファイルを読む）。
    pub def withServedFiles(files: Map[String, File], f: Unit -> a \ ef): a \ ef + Fs.FileRead =
        if (Map.isEmpty(files)) f()
        else run { f() } with handler Fs.FileRead {
            def read(path, k) = match Map.get(path, files) {
                case Some(File.Text(text)) => k(Ok(text))
                case Some(File.Missing)    => k(Err(IoError.IoError(IoError.ErrorKind.NotFound, path)))
                case None                  => k(Fs.FileRead.read(path))
            }
            def readLines(path, k) = match Map.get(path, files) {
                case Some(File.Text(text)) => k(Ok(TextSplit.lines(text)))
                case Some(File.Missing)    => k(Err(IoError.IoError(IoError.ErrorKind.NotFound, path)))
                case None                  => k(Fs.FileRead.readLines(path))
            }
            def readBytes(path, k) = match Map.get(path, files) {
                case Some(File.Text(text)) => k(Ok(String.toBytes(text)))
                case Some(File.Missing)    => k(Err(IoError.IoError(IoError.ErrorKind.NotFound, path)))
                case None                  => k(Fs.FileRead.readBytes(path))
            }
        }
}
