// Replay — 2D・3D 共通の決定論ライブ・リプレイ基盤。
// 毎フレームの入力ビット列とイベント名を純粋に記録し、巻き戻し・区間ループ・
// JsonDoc 即時再シミュレーション・外部フロー差し替えを提供する。
pub mod Replay {

    pub enum Mode with Eq, ToString {
        case Live
        case Paused
        case Replay
        case PunchIn
    }

    pub enum ExpectStatus with Eq, ToString {
        case Match
        case Missing
    }

    pub type alias Event = {
        frame = Int32,
        kind = String
    }

    pub type alias PathPoint = {
        x = Float64,
        y = Float64,
        hit = Bool
    }

    pub type alias Anchor[w] = {
        frame = Int32,
        world = w,
        oldPath = List[PathPoint],
        newPath = List[PathPoint]
    }

    pub type alias Spec[d, w] = {
        init = d -> w,
        step = (d, Int32, w) -> (w, List[String]),
        previewPoint = w -> Option[Vec2.Vec2]
    }

    enum InputLogData {
        case InputLog(List[Int32], Int32)
    }

    /// 入力履歴（逆順リストと長さを不透明型で一体保持し、件数のずれを構造的に防ぐ）。
    pub type alias InputLog = InputLogData

    def emptyLog(): InputLog = InputLogData.InputLog(Nil, 0)

    def logFromRev(revInputs: List[Int32]): InputLog =
        InputLogData.InputLog(revInputs, List.length(revInputs))

    def pushLog(bits: Int32, log: InputLog): InputLog = match log {
        case InputLogData.InputLog(xs, n) => InputLogData.InputLog(bits :: xs, n + 1)
    }

    def logLen(log: InputLog): Int32 = match log {
        case InputLogData.InputLog(_, n) => n
    }

    def logIsEmpty(log: InputLog): Bool = logLen(log) == 0

    def logForward(log: InputLog): List[Int32] = match log {
        case InputLogData.InputLog(xs, _) => List.reverse(xs)
    }

    def logSliceFrom(startFrame: Int32, log: InputLog): List[Int32] =
        List.drop(startFrame, logForward(log))

    def logTruncate(frames: Int32, log: InputLog): InputLog =
        let kept = List.reverse(List.take(frames, logForward(log)));
        logFromRev(kept)

    pub type alias State[w] = {
        frame = Int32,
        mode = Mode,
        world = w,
        inputs = InputLog,
        playQueue = List[Int32],
        events = List[Event],
        savedInputs = InputLog,
        savedFrame = Int32,
        anchor = Option[Anchor[w]],
        loopPlaying = Bool,
        loopFrames = Int32
    }

    def maxRecordFrames(): Int32 = 3600

    pub def make(doc: d, spec: Spec[d, w]): State[w] = {
        frame = 0,
        mode = Mode.Live,
        world = spec#init(doc),
        inputs = emptyLog(),
        playQueue = Nil,
        events = Nil,
        savedInputs = emptyLog(),
        savedFrame = 0,
        anchor = None,
        loopPlaying = false,
        loopFrames = 120
    }

    pub def lengthOf(st: State[w]): Int32 = logLen(st#inputs)

    def addEvents(frame: Int32, kinds: List[String], existing: List[Event]): List[Event] =
        List.foldLeft((acc, k) -> { frame = frame, kind = k } :: acc, existing, kinds)

    pub def predictPath(doc: d, spec: Spec[d, w], startWorld: w, forwardInputs: List[Int32], steps: Int32): List[PathPoint] =
        def loop(i, remIn, curW, acc) =
            if (i >= steps) List.reverse(acc)
            else {
                let (bits, nextIn) = match remIn {
                    case b :: rest => (b, rest)
                    case Nil       => (0, Nil)
                };
                let (nextW, kinds) = spec#step(doc, bits, curW);
                let hit = not List.isEmpty(kinds);
                let keep = hit or (Int32.modulo(i, 2) == 0);
                let nextAcc =
                    if (keep) {
                        match spec#previewPoint(nextW) {
                            case Some(pt) => { x = pt#x, y = pt#y, hit = hit } :: acc
                            case None     => acc
                        }
                    } else acc;
                loop(i + 1, nextIn, nextW, nextAcc)
            };
        loop(0, forwardInputs, startWorld, Nil)

    def makeAnchor(doc: d, spec: Spec[d, w], frame: Int32, world: w, log: InputLog, loopFrames: Int32): Anchor[w] =
        let steps = Num.clampInt(30, 240, loopFrames);
        let path = predictPath(doc, spec, world, logSliceFrom(frame, log), steps);
        { frame = frame, world = world, oldPath = path, newPath = path }

    pub def seekTo(doc: d, spec: Spec[d, w], targetFrame: Int32, st: State[w]): State[w] =
        let forward = logForward(st#inputs);
        let total = logLen(st#inputs);
        let clamped = Num.clampInt(0, total, targetFrame);
        def replay(idx, rem, curW, targetW, evs) = match rem {
            case Nil =>
                let finW = if (idx == clamped) curW else targetW;
                (finW, evs)
            case bits :: rest =>
                let curTarget = if (idx == clamped) curW else targetW;
                let (nextW, kinds) = spec#step(doc, bits, curW);
                let nextTarget = if (idx + 1 == clamped) nextW else curTarget;
                replay(idx + 1, rest, nextW, nextTarget, addEvents(idx + 1, kinds, evs))
        };
        let initW = spec#init(doc);
        let (wAt, evs) = replay(0, forward, initW, initW, Nil);
        {
            frame = clamped,
            mode = Mode.Paused,
            world = wAt,
            anchor = Some(makeAnchor(doc, spec, clamped, wAt, st#inputs, st#loopFrames)),
            loopPlaying = false,
            events = evs | st
        }

    pub def reSimulate(doc: d, spec: Spec[d, w], st: State[w]): State[w] =
        let nextAnchor = match st#anchor {
            case Some(a) =>
                let steps = Num.clampInt(30, 240, st#loopFrames);
                let newP = predictPath(doc, spec, a#world, logSliceFrom(a#frame, st#inputs), steps);
                Some({ newPath = newP | a })
            case None => None
        };
        match st#anchor {
            case Some(_) => { anchor = nextAnchor | st }
            case None    =>
                let s = seekTo(doc, spec, st#frame, st);
                { mode = st#mode, anchor = None | s }
        }

    pub def setLoopFrames(doc: d, spec: Spec[d, w], frames: Int32, st: State[w]): State[w] =
        let clamped = Num.clampInt(30, 600, frames);
        let nextAnchor = match st#anchor {
            case Some(a) =>
                let steps = Num.clampInt(30, 240, clamped);
                let newP = predictPath(doc, spec, a#world, logSliceFrom(a#frame, st#inputs), steps);
                Some({ newPath = newP | a })
            case None => None
        };
        { loopFrames = clamped, anchor = nextAnchor | st }

    pub def setMode(doc: d, spec: Spec[d, w], modeName: String, st: State[w]): State[w] = match modeName {
        case "toggle_pause" =>
            if (st#mode == Mode.Paused or st#loopPlaying) setMode(doc, spec, "punchin", st)
            else setMode(doc, spec, "pause", st)
        case "pause" =>
            {
                mode = Mode.Paused,
                loopPlaying = false,
                anchor = match st#anchor {
                    case Some(a) => Some(a)
                    case None    => Some(makeAnchor(doc, spec, st#frame, st#world, st#inputs, st#loopFrames))
                } | st
            }
        case "play" =>
            { mode = Mode.Live, anchor = None, loopPlaying = false | st }
        case "replay" =>
            let startF = if (st#frame >= lengthOf(st)) 0 else st#frame;
            let s = seekTo(doc, spec, startF, st);
            { mode = Mode.Replay, loopPlaying = false, playQueue = logSliceFrom(startF, s#inputs) | s }
        case "anchor_loop" =>
            match st#anchor {
                case Some(a) =>
                    { frame = a#frame, world = a#world, mode = Mode.Replay, loopPlaying = true,
                      playQueue = logSliceFrom(a#frame, st#inputs) | st }
                case None =>
                    let a = makeAnchor(doc, spec, st#frame, st#world, st#inputs, st#loopFrames);
                    { anchor = Some(a), mode = Mode.Replay, loopPlaying = true,
                      playQueue = logSliceFrom(st#frame, st#inputs) | st }
            }
        case "punchin" =>
            let kept = logTruncate(st#frame, st#inputs);
            let keptEvs = List.filter(e -> e#frame <= st#frame, st#events);
            {
                mode = Mode.PunchIn,
                anchor = None,
                loopPlaying = false,
                playQueue = Nil,
                savedInputs = if (logIsEmpty(st#savedInputs)) st#inputs else st#savedInputs,
                savedFrame = if (logIsEmpty(st#savedInputs)) st#frame else st#savedFrame,
                inputs = kept,
                events = keptEvs | st
            }
        case "revert" =>
            if (logIsEmpty(st#savedInputs)) seekTo(doc, spec, st#frame, st)
            else {
                let restored = { inputs = st#savedInputs, playQueue = Nil, savedInputs = emptyLog() | st };
                seekTo(doc, spec, st#savedFrame, restored)
            }
        case "rec"   => make(doc, spec)
        case "reset" => make(doc, spec)
        case _       => st
    }

    pub def step(doc: d, spec: Spec[d, w], bits: Int32, st: State[w]): State[w] = match st#mode {
        case Mode.Paused => st
        case Mode.Replay =>
            match (st#loopPlaying, st#anchor) {
                case (true, Some(a)) =>
                    if (st#frame >= a#frame + st#loopFrames)
                        { frame = a#frame, world = a#world, playQueue = logSliceFrom(a#frame, st#inputs) | st }
                    else {
                        let (b, nextQ) = match st#playQueue {
                            case x :: xs => (x, xs)
                            case Nil     => (0, Nil)
                        };
                        let (nextW, _) = spec#step(doc, b, st#world);
                        { frame = st#frame + 1, world = nextW, playQueue = nextQ | st }
                    }
                case _ =>
                    if (st#frame >= lengthOf(st)) { mode = Mode.Paused, playQueue = Nil | st }
                    else {
                        let (b, nextQ) = match st#playQueue {
                            case x :: xs => (x, xs)
                            case Nil     => (0, Nil)
                        };
                        let (nextW, _) = spec#step(doc, b, st#world);
                        { frame = st#frame + 1, world = nextW, playQueue = nextQ | st }
                    }
            }
        case Mode.Live =>
            if (st#frame == 0 and bits == 0) st
            else if (st#frame >= maxRecordFrames()) st
            else {
                let (nextW, kinds) = spec#step(doc, bits, st#world);
                let nextF = st#frame + 1;
                {
                    frame = nextF,
                    world = nextW,
                    inputs = pushLog(bits, st#inputs),
                    events = addEvents(nextF, kinds, st#events) | st
                }
            }
        case Mode.PunchIn =>
            if (st#frame >= maxRecordFrames()) st
            else {
                let (nextW, kinds) = spec#step(doc, bits, st#world);
                let nextF = st#frame + 1;
                {
                    frame = nextF,
                    world = nextW,
                    inputs = pushLog(bits, st#inputs),
                    events = addEvents(nextF, kinds, st#events) | st
                }
            }
    }

    /// RLE 文字列（"bits:count,..."）からフレーム入力列（逆順）を展開する。
    pub def parseFlowRuns(runs: String): List[Int32] =
        if (String.isEmpty(String.trim(runs))) Nil
        else {
            let parts = String.splitOn({ substr = "," }, runs);
            def expand(rem, acc) = match rem {
                case Nil => acc
                case part :: rest =>
                    match String.splitOn({ substr = ":" }, String.trim(part)) {
                        case bStr :: cStr :: Nil =>
                            let bits = Int32.fromString(bStr) |> Option.getWithDefault(0);
                            let cnt = Num.clampInt(0, 600, Int32.fromString(cStr) |> Option.getWithDefault(0));
                            def pushN(n, a) = if (n <= 0) a else pushN(n - 1, bits :: a);
                            expand(rest, pushN(cnt, acc))
                        case _ => expand(rest, acc)
                    }
            };
            expand(parts, Nil)
        }

    pub def loadFlow(doc: d, spec: Spec[d, w], runs: String, seekFrame: Int32): State[w] =
        let log = logFromRev(parseFlowRuns(runs));
        let target = Num.clampInt(0, logLen(log), seekFrame);
        let base = { inputs = log | make(doc, spec) };
        seekTo(doc, spec, target, base)

    /// 期待するイベント名（expect.events）が現在のフロー内にすべて発生しているかを判定する。
    pub def checkExpect(expectedEvents: List[String], st: State[w]): ExpectStatus =
        let actual = st#events |> List.map(e -> e#kind) |> List.toSet;
        let allPresent = List.forAll(k -> Set.memberOf(k, actual), expectedEvents);
        if (allPresent) ExpectStatus.Match else ExpectStatus.Missing

    /// 直近 80 件のイベントを時系列順（古→新）で返す。
    pub def eventsSummary(st: State[w]): String =
        st#events
            |> List.take(80)
            |> List.reverse
            |> List.map(e -> "${e#frame}:${e#kind}")
            |> String.intercalate(",")

    pub def statusLine(extra: String, st: State[w]): String =
        let anchorFrame = match st#anchor {
            case Some(a) => a#frame
            case None    => -1
        };
        let suffix = if (String.isEmpty(extra)) "" else " ${extra}";
        "frame=${st#frame} len=${lengthOf(st)} mode=${st#mode} canRevert=${not logIsEmpty(st#savedInputs)} anchor=${anchorFrame} looping=${st#loopPlaying} loopLen=${st#loopFrames} events=${eventsSummary(st)}${suffix}"
}
