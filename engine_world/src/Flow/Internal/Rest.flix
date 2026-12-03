// Flow.Internal.Rest — flow の実行器が World に依らずに持つ様子（手・固定刻みの持ち越し・フレーム数・印・返事待ち・知らせ）。
// 読み書きは多相でない小さな def に閉じる（w に多相な実行器の Monomorph に record の型の木を載せない）。
pub mod Flow.Internal.Rest {
    use GameEngine.Key
    use Flow.Line

    /// フレームをまたいで持つ手の様子。held = 押しっぱなしのキー・button = 左ボタンを押しっぱなし・cursor = マウスの位置・
    /// prev* = 前のフレームで実際に押していた物（押した瞬間・クリック・動きを出す。prevOtherButtons は右と中）。
    /// focused・padKind = 最後に書いた focus= と padkind=（padKind が None の間は pad から出す）。
    pub type alias Hand = { held = Set[Key], button = Bool, cursor = Vec2.Vec2,
                        prevDown = Set[Key], prevButton = Bool, prevOtherButtons = Set[GameEngine.MouseButton], prevCursor = Option[Vec2.Vec2],
                        focused = Bool, padKind = Option[GamepadMap.PadKind] }

    pub def freshHand(): Hand =
        { held = Set.empty(), button = false, cursor = { x = -100.0, y = -100.0 },
          prevDown = Set.empty(), prevButton = false, prevOtherButtons = Set.empty(), prevCursor = None,
          focused = true, padKind = None }


    /// World に依らない流れの様子。state = 固定刻みの持ち越し・count = それまでのフレーム数・awaiting = 返事を待っている押し方。
    pub type alias Rest = { state = App.StepState, hand = Hand, count = Int32, marks = Map[String, Int32],
                        starts = List[(Int32, String)], awaiting = Option[Awaiting], notes = List[String] }

    pub enum RestOf(Rest)

    pub def restRec(r: RestOf): Rest = match r { case RestOf.RestOf(x) => x }

    pub def restFrom(state: App.StepState): RestOf =
        RestOf.RestOf({ state = state, hand = freshHand(), count = 0, marks = Map.empty(), starts = Nil, awaiting = None, notes = Nil })

    pub def stateIn(r: RestOf): App.StepState = restRec(r)#state
    pub def countIn(r: RestOf): Int32 = restRec(r)#count
    pub def marksIn(r: RestOf): Map[String, Int32] = restRec(r)#marks

    /// 始まりの一覧（古い順）。
    pub def startsIn(r: RestOf): List[(Int32, String)] = List.reverse(restRec(r)#starts)

    /// start の行の後: 持ち越し・手・返事待ちを初めに戻し、始まりを足す。
    pub def restarted(r: RestOf, name: String): RestOf =
        let rec = restRec(r);
        RestOf.RestOf({ state = App.freshStepState(), hand = freshHand(), awaiting = None, starts = (rec#count, name) :: rec#starts | rec })

    pub def marked(r: RestOf, name: String): RestOf =
        let rec = restRec(r);
        RestOf.RestOf({ marks = Map.insert(name, rec#count, rec#marks) | rec })

    pub def noted(r: RestOf, note: String): RestOf =
        let rec = restRec(r);
        RestOf.RestOf({ notes = note :: rec#notes | rec })

    pub def notesIn(r: RestOf): List[String] = List.reverse(restRec(r)#notes)

    pub def jumped(r: RestOf): RestOf =
        let rec = restRec(r);
        RestOf.RestOf({ state = App.Internal.Physics.afterJump(rec#state) | rec })

    pub def cutAwaiting(r: RestOf): RestOf = RestOf.RestOf({ awaiting = None | restRec(r) })

    /// 1 フレーム進めた後: 持ち越しを差し替えてフレーム数を 1 つ足す。
    pub def framed(r: RestOf, state: App.StepState): RestOf =
        let rec = restRec(r);
        RestOf.RestOf({ state = state, count = rec#count + 1 | rec })

    /// 押しっぱなしの物があるか。
    pub def isHolding(r: RestOf): Bool =
        let hand = restRec(r)#hand;
        not Set.isEmpty(hand#held) or hand#button

    /// keys を離す（clicking なら左ボタンも）。
    pub def releasedKeys(r: RestOf, keys: Set[Key], clicking: Bool): RestOf =
        let rec = restRec(r);
        let hand = rec#hand;
        RestOf.RestOf({ hand = { held = Set.difference(hand#held, keys), button = hand#button and not clicking | hand } | rec })

    /// keys を押しっぱなしにする（clicking なら左ボタンも）。
    pub def heldKeys(r: RestOf, keys: Set[Key], clicking: Bool): RestOf =
        let rec = restRec(r);
        let hand = rec#hand;
        RestOf.RestOf({ hand = { held = Set.union(hand#held, keys), button = hand#button or clicking | hand } | rec })

    /// 長さのある hold の後: 押しっぱなしの物を、押す前の手（prior）から keys を離した物へ戻す。
    pub def restored(done: RestOf, prior: RestOf, keys: Set[Key], clicking: Bool): RestOf =
        let rec = restRec(done);
        let was = restRec(prior)#hand;
        RestOf.RestOf({ hand = { held = Set.difference(was#held, keys), button = was#button and not clicking | rec#hand } | rec })

    /// 前のフレームで keys のどれか（clicking なら左ボタン）を押していたか。
    pub def downBefore(r: RestOf, keys: Set[Key], clicking: Bool): Bool =
        let hand = restRec(r)#hand;
        not Set.isEmpty(Set.intersection(keys, hand#prevDown)) or (clicking and hand#prevButton)

    pub def awaitRelease(r: RestOf, line: Line, seq: Int64, keys: Set[Key], clicking: Bool): RestOf =
        RestOf.RestOf({ awaiting = Some({ line = line, seq = seq, release = Some({ keys = keys, button = clicking }) }) | restRec(r) })

    pub def awaitedSeq(r: RestOf): Option[Int64] = restRec(r)#awaiting |> Option.map(wait -> wait#seq)

    /// 離すのがまだで、固定刻みの持ち越しも残っていない返事待ちの行と、手がまだ押しっぱなしにしているか。
    pub def outstandingRelease(r: RestOf): Option[(Line, Bool)] =
        let rec = restRec(r);
        match rec#awaiting {
            case Some(wait) if Option.nonEmpty(wait#release) and isSettled(rec#state) => Some((wait#line, isHeld(wait, rec#hand)))
            case _ => None
        }

    /// 離し終えた返事待ちの行。
    pub def releasedWait(r: RestOf): Option[Line] = match restRec(r)#awaiting {
        case Some(wait) if Option.isEmpty(wait#release) => Some(wait#line)
        case _ => None
    }

    /// まだ離していない返事待ちの行。
    pub def unreleasedWait(r: RestOf): Option[Line] = match restRec(r)#awaiting {
        case Some(wait) if Option.nonEmpty(wait#release) => Some(wait#line)
        case _ => None
    }

    /// このフレームの後の返事待ち（answered = 番号が進んだ）。Err は受け付けられなかった押し方の行。
    /// 押した物がまだどれか下りている間は見ない。離したフレームの後に番号が進まず、固定刻みで持ち越した押した瞬間も残っていなければ失敗。
    pub def judged(r: RestOf, answered: Bool): Result[Line, RestOf] =
        let rec = restRec(r);
        match rec#awaiting {
            case None => Ok(r)
            case Some(wait) =>
                let hand = rec#hand;
                let stillDown = wait#release |> Option.exists(p -> not Set.isEmpty(Set.intersection(p#keys, hand#prevDown)) or (p#button and hand#prevButton));
                if (answered) Ok(RestOf.RestOf({ awaiting = None | rec }))
                else if (stillDown) Ok(r)
                else if (isSettled(rec#state)) Err(wait#line)
                else Ok(RestOf.RestOf({ awaiting = Some({ release = None | wait }) | rec }))
        }

    pub def unjudgedNote(line: Line): String =
        "${line#file}:${Int32.toString(line#number)}: 離す前に手順が終わったので、返事を確かめていない（${line#text}）"

    /// 返事を待っている押し方: 押した行・押す前の番号・まだ離していない物（None = 離し終えて、固定刻みで持ち越した押した瞬間が消化されるのを待つ）。
    pub type alias Awaiting = { line = Line, seq = Int64, release = Option[Pressed] }

    /// 押した物（キーと左ボタン）。どれも離れたフレームが「離したフレーム」。
    pub type alias Pressed = { keys = Set[Key], button = Bool }

    /// 返事を待っている押し方の物を、手がまだ押しっぱなしにしているか（hold <対象> の release 前）。
    def isHeld(wait: Awaiting, hand: Hand): Bool =
        wait#release |> Option.exists(p -> not Set.isEmpty(Set.intersection(p#keys, hand#held)) or (p#button and hand#button))

    /// 固定刻みで取り置いた押した瞬間が残っていないか（残っている間は、次のフレームで系に届く）。
    def isSettled(state: App.StepState): Bool =
        Set.isEmpty(state#pending#justPressed) and not state#pending#mouseClicked and Set.isEmpty(state#pending#mouseClickedButtons)
}
