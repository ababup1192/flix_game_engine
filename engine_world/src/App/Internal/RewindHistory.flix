// App.Internal.RewindHistory — キーフレーム（3 秒ごと）＋入力ログによる無制限巻き戻し履歴。
// 直近 30 秒は既存の recent: List[w] で即座に参照し、30 秒より昔は最寄りキーフレームから
// 最大 179 フレームだけ純粋に再計算して再現・キャッシュする。本番ビルド（debug 無効）では空のまま無負荷。
pub mod App.Internal.RewindHistory {

    pub type alias Keyframe[w] = {
        frame = Int64,
        world = w,
        stepState = App.StepState
    }

    pub type alias FrameInput = {
        frame = Int64,
        input = App.Frame
    }

    type alias CachedScrub[w] = {
        back = Int32,
        world = w,
        stepState = App.StepState
    }

    type alias TapeRec[w] = {
        totalLen = Int32,
        headFrame = Int64,
        keyframes = List[Keyframe[w]],
        inputs = List[FrameInput],
        cached = Option[CachedScrub[w]]
    }

    enum TapeData[w: Type] {
        case Tape(TapeRec[w])
    }

    pub type alias Tape[w: Type] = TapeData[w]

    def recOf(t: Tape[w]): TapeRec[w] = match t {
        case TapeData.Tape(r) => r
    }

    /// キーフレーム間隔（60fps で 1 秒 = 60 フレーム）。再計算は最大 59 フレーム以内に収まる。
    pub def keyframeInterval(): Int32 = 60

    /// 空の巻き戻し履歴。
    pub def empty(): Tape[w] = TapeData.Tape({
        totalLen = 0,
        headFrame = 0i64,
        keyframes = Nil,
        inputs = Nil,
        cached = None
    })

    /// 1 フレーム分の入力と進行前スナップショットを記録する（O(1)）。
    pub def record(frameIdx: Int64, input: App.Frame, worldBefore: w, stepBefore: App.StepState, tape: Tape[w]): Tape[w] =
        let r = recOf(tape);
        let needKf = match r#keyframes {
            case Nil      => true
            case kf :: _  => frameIdx - kf#frame >= Int32.toInt64(keyframeInterval())
        };
        let nextKfs =
            if (needKf) { frame = frameIdx, world = worldBefore, stepState = stepBefore } :: r#keyframes
            else r#keyframes;
        TapeData.Tape({
            totalLen = r#totalLen + 1,
            headFrame = frameIdx + 1i64,
            keyframes = nextKfs,
            inputs = { frame = frameIdx, input = input } :: r#inputs,
            cached = None
        })

    /// 巻き戻し可能な総フレーム数（recent と tape の大きい方）。
    pub def totalLength(recent: List[w], tape: Tape[w]): Int32 =
        Int32.max(List.length(recent), recOf(tape)#totalLen)

    /// キーフレーム数（テスト・診断用）。
    pub def keyframeCount(tape: Tape[w]): Int32 =
        List.length(recOf(tape)#keyframes)

    /// 直近 maxFrames コマ分の入力履歴を時系列順で返す（GET /state の inputs= 出力用）。
    pub def recentInputs(maxFrames: Int32, tape: Tape[w]): List[FrameInput] =
        List.take(maxFrames, recOf(tape)#inputs) |> List.reverse

    def findKeyframeAtOrBefore(targetFrame: Int64, kfs: List[Keyframe[w]]): Option[Keyframe[w]] =
        match kfs {
            case Nil     => None
            case kf :: rest =>
                if (kf#frame <= targetFrame) Some(kf)
                else findKeyframeAtOrBefore(targetFrame, rest)
        }

    def collectInputsInRange(fromFrame: Int64, toFrame: Int64, revInputs: List[FrameInput], acc: List[App.Frame]): List[App.Frame] =
        match revInputs {
            case Nil => acc
            case x :: rest =>
                if (x#frame >= toFrame) collectInputsInRange(fromFrame, toFrame, rest, acc)
                else if (x#frame >= fromFrame) collectInputsInRange(fromFrame, toFrame, rest, x#input :: acc)
                else acc
        }

    def replayForward(app: App.App[w, ef], inputs: List[App.Frame], world: w, step: App.StepState): (w, App.StepState) \ ef =
        match inputs {
            case Nil => (world, step)
            case inp :: rest =>
                let (traced, nextStep) = App.traceFrame(app, inp, step, world);
                replayForward(app, rest, traced#after, nextStep)
        }

    /// back に最も近いキーフレームの back 値（0ms スナップ用。キーフレームが無ければ back をそのまま返す）。
    pub def nearestKeyframeBack(back: Int32, tape: Tape[w]): Int32 =
        let r = recOf(tape);
        let targetFrame = Int64.max(0i64, r#headFrame - Int32.toInt64(back));
        match findKeyframeAtOrBefore(targetFrame, r#keyframes) {
            case None     => back
            case Some(kf) =>
                let diff = r#headFrame - kf#frame;
                Int64.tryToInt32(diff) |> Option.getWithDefault(back)
        }

    /// back フレーム前の World を返す。
    /// 直近 30 秒は recent から即座に返し、それより古い時刻は最寄りキーフレーム（または直前キャッシュからの前方増分）で純粋再計算する。
    pub def resolveAt(app: App.App[w, ef], back: Int32, fallback: w, fallbackStep: App.StepState,
                      recent: List[w], tape: Tape[w]): (w, App.StepState, Tape[w]) \ ef =
        if (back <= 0) (fallback, fallbackStep, tape)
        else if (back < List.length(recent)) (App.worldAt(recent, back, fallback), fallbackStep, tape)
        else {
            let r = recOf(tape);
            match r#cached {
                case Some(c) if c#back == back => (c#world, c#stepState, tape)
                case _ =>
                    let targetFrame = Int64.max(0i64, r#headFrame - Int32.toInt64(back));
                    match findKeyframeAtOrBefore(targetFrame, r#keyframes) {
                        case None => (App.worldAt(recent, back, fallback), fallbackStep, tape)
                        case Some(kf) =>
                            // 直前キャッシュが kf より新しく targetFrame 以前なら、キャッシュから前方増分だけ再計算する
                            let (startFrame, startW, startS) = match r#cached {
                                case Some(c) =>
                                    let cf = Int64.max(0i64, r#headFrame - Int32.toInt64(c#back));
                                    if (cf > kf#frame and cf <= targetFrame) (cf, c#world, c#stepState)
                                    else (kf#frame, kf#world, kf#stepState)
                                case None => (kf#frame, kf#world, kf#stepState)
                            };
                            let sliced = collectInputsInRange(startFrame, targetFrame, r#inputs, Nil);
                            let (w, s) = replayForward(app, sliced, startW, startS);
                            let nextTape = TapeData.Tape({ cached = Some({ back = back, world = w, stepState = s }) | r });
                            (w, s, nextTape)
                    }
            }
        }

    /// 巻き戻した位置から再開する際、未来側のキーフレームと入力ログを切り落とす。
    pub def truncateAt(back: Int32, tape: Tape[w]): Tape[w] =
        let r = recOf(tape);
        if (back <= 0) TapeData.Tape({ cached = None | r })
        else {
            let newHead = Int64.max(0i64, r#headFrame - Int32.toInt64(back));
            let nextInputs = r#inputs |> List.dropWhile(x -> x#frame >= newHead);
            let nextKfs = r#keyframes |> List.dropWhile(kf -> kf#frame > newHead);
            let nextLen = Int32.max(0, r#totalLen - back);
            TapeData.Tape({
                totalLen = nextLen,
                headFrame = newHead,
                keyframes = nextKfs,
                inputs = nextInputs,
                cached = None
            })
        }
}
