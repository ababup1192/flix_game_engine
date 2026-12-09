// Plugin.Backlog — 出た行・選んだ選択肢の履歴・既読・そこへ戻る。Plugin.Conversation の hooks#line・hooks#chose から行を受ける。
// 描く物も矩形も持たない（view が行の一覧を返す。窓・スクロールはゲーム）。ゲームの World は欄 backlog と conversation を持てば足りる（row 型で受ける）。
//
// 例:
//   World:  { conversation = Conversation.empty(), backlog = Backlog.empty(200), ... }
//   hooks:  { line = Backlog.recordLine, chose = Backlog.recordChoice, ... }（ゲームの舞台の処理を足すなら (r, l, w) -> Backlog.recordLine(r, l, w) |> ...）
//   描く:   Backlog.view(w) の行（古い順）を UiScroll に載せる。canReturn の行だけ「ここへ戻る」を出す
//   戻る:   Backlog.rollbackTo(program, now, hooks, i, w)（i 行目へ）・Backlog.rollback(program, now, hooks, w)（1 つ前の台詞へ）
//   既読:   Backlog.isRead(line, w)（早送りで未読で止める）・保存は Backlog.readKeys(w) / Backlog.withRead(keys, w)
pub mod Plugin.Backlog {

    use fge::{Clock, Yarn}
    use Plugin.Conversation

    /// Said = 台詞・Chose = 選んだ選択肢。
    pub enum Kind with Eq, ToString {
        case Said
        case Chose
    }

    /// 履歴の 1 行。mark は台詞の行にだけ（その行へ戻る先）。
    pub type alias Row = { kind = Kind, speaker = String, text = String, serial = Int32, mark = Option[Conversation.Mark] }

    /// rows は新しい行が頭。read = 読んだ行の鍵（ファイル:行）。lastWasRead = 直前の行が表示前から既読だったか。limit を越えた古い行は捨てる。
    pub type alias State = { rows = List[Row], limit = Int32, read = Set[String], lastWasRead = Bool }

    /// 描く元の 1 行。i は古い順の番号（rollbackTo へ渡す）。
    pub type alias Item = { i = Int32, kind = Kind, speaker = String, text = String, canReturn = Bool }

    pub def empty(limit: Int32): State = { rows = Nil, limit = limit, read = Set.empty(), lastWasRead = false }

    /// 履歴を古い順の一覧で返す。
    pub def view(w: { backlog = State | r }): List[Item] =
        List.reverse(w#backlog#rows)
            |> List.mapWithIndex((i, row) -> { i = i, kind = row#kind, speaker = row#speaker, text = row#text, canReturn = Option.nonEmpty(row#mark) })

    // ── 受ける（hooks#line・hooks#chose に繋ぐ）──

    /// 行が出た。Live は履歴へ足す（同じ serial の行は 1 度だけ）。Silent の流し直しは履歴を足さず、既読だけ付ける。
    /// 同じ serial の重複呼び出し（known）では lastWasRead を上書きしない。
    pub def recordLine(replay: Conversation.Replay, line: Yarn.Line, w: { backlog = State, conversation = Conversation.State[c] | r }): { backlog = State, conversation = Conversation.State[c] | r } =
        let key = Yarn.sourceText(line#source);
        let wasRead = Set.memberOf(key, w#backlog#read);
        let read = Set.insert(key, w#backlog#read);
        let serial = Conversation.view(w)#serial;
        let row = { kind = Kind.Said, speaker = line#speaker, text = line#text, serial = serial, mark = Conversation.markOf(w) };
        let known = match w#backlog#rows { case r1 :: _ => r1#kind == Kind.Said and r1#serial == serial case Nil => false };
        if (replay == Conversation.Replay.Silent) { backlog = { read = read, lastWasRead = wasRead | w#backlog } | w }
        else if (known) { backlog = { read = read | w#backlog } | w }
        else { backlog = { rows = capped(w#backlog#limit, row :: w#backlog#rows), read = read, lastWasRead = wasRead | w#backlog } | w }

    /// 選択肢を選んだ。Live だけ履歴へ足す（戻る先は持たない — 戻るのは台詞の行へ）。
    pub def recordChoice(replay: Conversation.Replay, line: Yarn.Line, w: { backlog = State, conversation = Conversation.State[c] | r }): { backlog = State, conversation = Conversation.State[c] | r } =
        if (replay == Conversation.Replay.Silent) w
        else {
            let row = { kind = Kind.Chose, speaker = line#speaker, text = line#text, serial = Conversation.view(w)#serial, mark = None };
            { backlog = { rows = capped(w#backlog#limit, row :: w#backlog#rows) | w#backlog } | w }
        }

    def capped(limit: Int32, rows: List[Row]): List[Row] = List.take(limit, rows)

    /// 履歴を捨て、今出している台詞を最初の 1 行にする（ロードで別の所から始める時）。
    pub def restart(w: { backlog = State, conversation = Conversation.State[c] | r }): { backlog = State, conversation = Conversation.State[c] | r } =
        let v = Conversation.view(w);
        let cleared = { backlog = { rows = Nil | w#backlog } | w };
        if (v#line == "") cleared
        else {
            let row = { kind = Kind.Said, speaker = v#speaker, text = v#line, serial = v#serial, mark = Conversation.markOf(w) };
            { backlog = { rows = row :: Nil | w#backlog } | cleared }
        }

    // ── 戻る ──

    /// 古い順の i 行目の台詞へ戻る（その行より後の履歴は捨てる）。戻れない行・範囲の外は何もしない。
    pub def rollbackTo(program: Yarn.Program, now: Clock.Time[c], hooks: Conversation.Hooks[{ backlog = State, conversation = Conversation.State[c] | r }], i: Int32,
                       w: { backlog = State, conversation = Conversation.State[c] | r }): { backlog = State, conversation = Conversation.State[c] | r } =
        let n = List.length(w#backlog#rows);
        match List.nth(n - 1 - i, w#backlog#rows) |> Option.flatMap(row -> row#mark) {
            case Some(mark) =>
                let trimmed = { backlog = { rows = List.drop(n - 1 - i, w#backlog#rows) | w#backlog } | w };
                Conversation.restoreTo(program, now, hooks, mark, trimmed)
            case None => w
        }

    /// 1 つ前の台詞へ戻る（今の台詞とその間の選択肢は履歴から消える）。前が無ければ何もしない。
    pub def rollback(program: Yarn.Program, now: Clock.Time[c], hooks: Conversation.Hooks[{ backlog = State, conversation = Conversation.State[c] | r }],
                     w: { backlog = State, conversation = Conversation.State[c] | r }): { backlog = State, conversation = Conversation.State[c] | r } =
        let returnable = List.filter(item -> item#canReturn, view(w));
        match List.nth(List.length(returnable) - 2, returnable) {
            case Some(item) => rollbackTo(program, now, hooks, item#i, w)
            case None       => w
        }

    // ── 既読 ──

    pub def isRead(line: Yarn.Line, w: { backlog = State | r }): Bool = Set.memberOf(Yarn.sourceText(line#source), w#backlog#read)

    /// 直前に出た行が、表示前から既に既読だったか（既読色分け・未読スキップ停止用）。
    pub def lastWasRead(w: { backlog = State | r }): Bool = w#backlog#lastWasRead

    /// 保存する既読の鍵（並びは鍵の順）。
    pub def readKeys(w: { backlog = State | r }): List[String] = Set.toList(w#backlog#read)

    pub def withRead(keys: List[String], w: { backlog = State | r }): { backlog = State | r } =
        { backlog = { read = Set.union(List.toSet(keys), w#backlog#read) | w#backlog } | w }
}
