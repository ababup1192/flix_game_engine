// 画面の知らせの列。毎コマ呼ぶ物は無い — 時刻を渡すと、その時に見える物を返す。列はセーブに入れない。
pub mod Plugin.ToastQueue {
    use fge::{Clock, Ui}

    enum QueueValue[a: Type, c: Type] {
        case QueueValue({ name = String, visible = Int32, seconds = Float64, nextId = Int32, items = List[Item[a, c]] })
    }

    type alias Item[a: Type, c: Type] = { id = Int32, key = String, payload = a, count = Int32,
        shownAt = Clock.Time[c], bumpedAt = Clock.Time[c], isSticky = Bool, sound = Option[String] }

    pub type alias Queue[a: Type, c: Type] = QueueValue[a, c]

    pub type alias Toast[a: Type] = { key = String, payload = a, isSticky = Bool, sound = Option[String] }

    /// age = 出てからの秒・sinceBump = 最後に足されてからの秒・remaining = 残り時間の 1 → 0（sticky はいつも 1）。
    pub type alias Entry[a: Type] = { id = Int32, key = String, payload = a, count = Int32,
        age = Float64, sinceBump = Float64, remaining = Float64 }

    /// name は部品の鍵に使う。見えるのは 3 件・1 件は 3 秒。
    pub def empty(name: String): Queue[a, c] =
        QueueValue.QueueValue({ name = name, visible = 3, seconds = 3.0, nextId = 0, items = Nil })

    pub def withVisible(n: Int32, q: Queue[a, c]): Queue[a, c] = match q {
        case QueueValue.QueueValue(r) => QueueValue.QueueValue({ visible = Int32.max(1, n) | r })
    }

    pub def withSeconds(s: Float64, q: Queue[a, c]): Queue[a, c] = match q {
        case QueueValue.QueueValue(r) => QueueValue.QueueValue({ seconds = s | r })
    }

    pub def toast(key: String, payload: a): Toast[a] = { key = key, payload = payload, isSticky = false, sound = None }

    pub def withSound(name: String, t: Toast[a]): Toast[a] = { sound = Some(name) | t }

    /// 閉じる（dismiss・clear）まで消えない。
    pub def withSticky(t: Toast[a]): Toast[a] = { isSticky = true | t }

    /// 同じ key の知らせが見えていれば数を足して寿命を数え直す。上限を超える時は sticky でない一番古い物と入れ替える。
    pub def push(now: Clock.Time[c], t: Toast[a], q: Queue[a, c]): Queue[a, c] = match q {
        case QueueValue.QueueValue(r) =>
            let live = List.filter(x -> isAlive(now, r#seconds, x), r#items);
            if (List.exists(x -> x#key == t#key, live)) {
                let bumped = List.map(x ->
                    if (x#key == t#key)
                        { payload = t#payload, count = x#count + 1, bumpedAt = now, isSticky = t#isSticky, sound = t#sound | x }
                    else x, live);
                QueueValue.QueueValue({ items = bumped | r })
            } else {
                let item = { id = r#nextId, key = t#key, payload = t#payload, count = 1, shownAt = now, bumpedAt = now,
                             isSticky = t#isSticky, sound = t#sound };
                let kept = if (List.length(live) < r#visible) live else withoutOldest(live);
                QueueValue.QueueValue({ nextId = r#nextId + 1, items = List.append(kept, item :: Nil) | r })
            }
    }

    def withoutOldest(items: List[Item[a, c]]): List[Item[a, c]] = match items {
        case Nil => Nil
        case x :: rest => if (x#isSticky) x :: withoutOldest(rest) else rest
    }

    // WhyNot: 時計が戻った物を残さない — 読み込みや巻き戻しの後に、まだ起きていない知らせが出る。
    def isAlive(now: Clock.Time[c], seconds: Float64, item: Item[a, c]): Bool =
        let e = Clock.since(item#bumpedAt, now);
        e >= 0.0 and (item#isSticky or e < seconds)

    pub def dismiss(id: Int32, q: Queue[a, c]): Queue[a, c] = match q {
        case QueueValue.QueueValue(r) => QueueValue.QueueValue({ items = List.filter(x -> x#id != id, r#items) | r })
    }

    // WhyNot: id を 0 へ戻さない — 同じ鍵の部品が、前の知らせの続きに見える。
    pub def clear(q: Queue[a, c]): Queue[a, c] = match q {
        case QueueValue.QueueValue(r) => QueueValue.QueueValue({ items = Nil | r })
    }

    /// 今見える知らせ（古い順）。
    pub def entries(now: Clock.Time[c], q: Queue[a, c]): List[Entry[a]] = match q {
        case QueueValue.QueueValue(r) =>
            r#items
                |> List.filter(x -> isAlive(now, r#seconds, x))
                |> List.map(x -> {
                    let sinceBump = Clock.since(x#bumpedAt, now);
                    let remaining = if (x#isSticky or r#seconds <= 0.0) 1.0 else 1.0 - sinceBump / r#seconds;
                    { id = x#id, key = x#key, payload = x#payload, count = x#count,
                      age = Clock.since(x#shownAt, now), sinceBump = sinceBump, remaining = remaining }
                })
    }

    /// 新しく出た知らせと、数が増えた知らせの音。1 コマの間に出て消えた物は鳴らない。
    pub def cuesOf(ws: { before = Queue[a, c], after = Queue[a, c] }): List[String] =
        match (ws#before, ws#after) {
            case (QueueValue.QueueValue(before), QueueValue.QueueValue(after)) =>
                // WhyNot: id が戻った列は鳴らさない — 読み込みや巻き戻しで、昔の知らせの音がまとめて鳴る。
                if (after#nextId < before#nextId) Nil
                else {
                    let counts = before#items |> List.map(y -> (y#id, y#count)) |> List.toMap;
                    let isGrown = x -> Map.get(x#id, counts) |> Option.exists(n -> n < x#count);
                    List.filterMap(x -> if (x#id >= before#nextId or isGrown(x)) x#sound else None, after#items)
                }
        }

    /// 知らせを縦に並べる。置く所は呼ぶ側（Ui.anchor など）。
    pub def view(now: Clock.Time[c], q: Queue[a, c], item: Entry[a] -> Ui.Node[msg]): Ui.Node[msg] = match q {
        case QueueValue.QueueValue(r) =>
            Ui.column(entries(now, q) |> List.map(e -> item(e) |> Ui.key(Ui.Key.Item(r#name, e#id))))
    }
}
