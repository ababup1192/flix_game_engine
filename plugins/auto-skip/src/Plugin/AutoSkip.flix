// Plugin.AutoSkip — 会話のオート送りと既読スキップ。Plugin.Conversation の上から毎フレーム進める。
// 描く物も矩形も持たない（modeOf / isAuto / isSkip をゲームがバッジ表示に使う）。
// 値（autoDelay・skipInterval・skipUnread）はプラグインへ直に書かず、ゲームの Doc・設定から Config で渡す。
//
// 例:
//   World:    { conversation = Conversation.empty(), autoSkip = AutoSkip.empty(), ... }
//   毎フレーム: Conversation.tick(...) |> AutoSkip.tick(program, cfg, dt, now, Backlog.lastWasRead(w), hooks)
//   切替:     AutoSkip.toggleAuto(w) / AutoSkip.toggleSkip(w)
//   停止:     手動で送った時・メニューを開いた時は AutoSkip.stop(w)
pub mod Plugin.AutoSkip {

    use fge::{Clock, Yarn}
    use Plugin.Conversation

    pub enum Mode with Eq, ToString {
        case Off
        case Auto
        case Skip
    }

    pub type alias Config = {
        autoDelay = Float64,
        skipInterval = Float64,
        skipUnread = Bool
    }

    pub type alias State = {
        mode = Mode,
        timer = Float64
    }

    pub def empty(): State = { mode = Mode.Off, timer = 0.0 }

    pub def modeOf(w: { autoSkip = State | r }): Mode = w#autoSkip#mode

    pub def isAuto(w: { autoSkip = State | r }): Bool = w#autoSkip#mode == Mode.Auto

    pub def isSkip(w: { autoSkip = State | r }): Bool = w#autoSkip#mode == Mode.Skip

    pub def toggleAuto(w: { autoSkip = State | r }): { autoSkip = State | r } =
        let next = if (w#autoSkip#mode == Mode.Auto) Mode.Off else Mode.Auto;
        { autoSkip = { mode = next, timer = 0.0 } | w }

    pub def toggleSkip(w: { autoSkip = State | r }): { autoSkip = State | r } =
        let next = if (w#autoSkip#mode == Mode.Skip) Mode.Off else Mode.Skip;
        { autoSkip = { mode = next, timer = 0.0 } | w }

    pub def stop(w: { autoSkip = State | r }): { autoSkip = State | r } =
        if (w#autoSkip#mode == Mode.Off and w#autoSkip#timer == 0.0) w
        else { autoSkip = { mode = Mode.Off, timer = 0.0 } | w }

    /// 毎フレーム 1 回、Conversation.tick の後に呼ぶ。
    /// - 選択肢が出た / 会話が閉じた → 自動で Mode.Off に戻す
    /// - Phase.Holding / isBlocked（<<wait>> や演出待ち中）→ Mode を維持したまま timer = 0.0 で待機
    /// - Mode.Skip: Phase.Typing / Phase.Typed の時、not cfg#skipUnread かつ not currentLineRead なら自動で Mode.Off、
    ///              そうでなければ skipInterval ごとに revealAll -> advance
    /// - Mode.Auto: Phase.Typed の時のみ timer を進め autoDelay 到達で advance（Typing 中は timer = 0.0）
    pub def tick(
        program: Yarn.Program,
        cfg: Config,
        dt: Float64,
        now: Clock.Time[c],
        currentLineRead: Bool,
        hooks: Conversation.Hooks[{ autoSkip = State, conversation = Conversation.State[c] | r }],
        w: { autoSkip = State, conversation = Conversation.State[c] | r }
    ): { autoSkip = State, conversation = Conversation.State[c] | r } =
        match w#autoSkip#mode {
            case Mode.Off => w
            case mode =>
                let v = Conversation.view(w);
                if (v#phase == Conversation.Phase.Closed or not List.isEmpty(v#options))
                    stop(w)
                else if (v#phase == Conversation.Phase.Holding or Conversation.isBlocked(w))
                    { autoSkip = { timer = 0.0 | w#autoSkip } | w }
                else match mode {
                    case Mode.Auto => tickAuto(program, cfg, dt, now, v#phase, hooks, w)
                    case Mode.Skip => tickSkip(program, cfg, dt, now, currentLineRead, hooks, w)
                    case Mode.Off  => w
                }
        }

    def tickAuto(
        program: Yarn.Program,
        cfg: Config,
        dt: Float64,
        now: Clock.Time[c],
        phase: Conversation.Phase,
        hooks: Conversation.Hooks[{ autoSkip = State, conversation = Conversation.State[c] | r }],
        w: { autoSkip = State, conversation = Conversation.State[c] | r }
    ): { autoSkip = State, conversation = Conversation.State[c] | r } =
        if (phase != Conversation.Phase.Typed)
            { autoSkip = { timer = 0.0 | w#autoSkip } | w }
        else {
            let nextT = w#autoSkip#timer + dt;
            if (nextT >= cfg#autoDelay) {
                let w1 = Conversation.advance(program, now, hooks, w);
                { autoSkip = { timer = 0.0 | w1#autoSkip } | w1 }
            } else {
                { autoSkip = { timer = nextT | w#autoSkip } | w }
            }
        }

    def tickSkip(
        program: Yarn.Program,
        cfg: Config,
        dt: Float64,
        now: Clock.Time[c],
        currentLineRead: Bool,
        hooks: Conversation.Hooks[{ autoSkip = State, conversation = Conversation.State[c] | r }],
        w: { autoSkip = State, conversation = Conversation.State[c] | r }
    ): { autoSkip = State, conversation = Conversation.State[c] | r } =
        if (not cfg#skipUnread and not currentLineRead) stop(w)
        else {
            let nextT = w#autoSkip#timer + dt;
            if (nextT >= cfg#skipInterval) {
                let w1 = Conversation.revealAll(w);
                let w2 = Conversation.advance(program, now, hooks, w1);
                { autoSkip = { timer = 0.0 | w2#autoSkip } | w2 }
            } else {
                { autoSkip = { timer = nextT | w#autoSkip } | w }
            }
        }
}
