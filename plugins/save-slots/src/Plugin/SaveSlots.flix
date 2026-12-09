// Plugin.SaveSlots — セーブ枠の一覧（手動・オート・クイック）・ページ・上書きと削除の確認・最新枠取得・枠ごとの保存と削除。Plugin.Save を枠ごとに 1 つ持つ。
// 枠の中身は見せる字（日時・場所・見出し）＋サムネの鍵＋ゲームが入れる Json（payload。会話の戻る先なら Conversation.markToJson）。会話を知らない。
// 描く物も矩形も持たない（view が枠の一覧を返す。枠の絵・サムネの画像はゲーム）。
// 枠の番号: 0 = オート・1 = クイック・2〜(count+1) = 手動（ページに並ぶ）。
//
// 例:
//   起動:   Controls.loadDocs で slots = SaveSlots.loadAll(SaveSlots.codec(), 6, 3)（Res の欄へ）→ World.initial() の slots に持たせる
//   Main:   SaveSlots.outputs(SaveSlots.codec(), 6, w -> w#slots) の各出力を App.addOutput（Resources.liftOutput 越し）へ
//   保存:   let (w1, outcome) = SaveSlots.save(slot, meta, w)（outcome が Confirm なら確認の窓 → SaveSlots.confirm(w) か cancel(w)）
//   削除:   let (w1, outcome) = SaveSlots.delete(slot, w)（outcome が Confirm なら確認の窓 → confirm で本体 JSON とサムネ PNG を削除）
//   続き:   SaveSlots.hasAny(w) で「つづきから」の有効判定・SaveSlots.latestSlot(w) で最後に保存した枠を取得
//   オート: hooks#line など、いつ取るかはゲームが決める。SaveSlots.autosave(key, meta, w)（key が前と同じなら書かない）・クイックは SaveSlots.quicksave(meta, w)
//   描く:   SaveSlots.view(w) の cells（filled・stamp・place・excerpt・thumb の鍵）・askingKind（Overwrite / Delete）をゲームが貼る
pub mod Plugin.SaveSlots {

    use fge::{App, JsonCodec, SaveFormat}
    use Plugin.Save
    use Util.Json.Json

    pub type alias Entry = { stamp = String, place = String, excerpt = String, thumb = String, payload = Json, seq = Int32 }

    /// ゲームが保存のたびに渡す、見せる字（excerpt = 枠の見出し）と枠の中身。
    pub type alias Meta = { stamp = String, place = String, excerpt = String, payload = Json }

    /// 確認待ちの種類（上書きか削除か）。
    pub enum Ask with Eq, ToString {
        case Overwrite(Int32)
        case Delete(Int32)
    }

    enum PendingAsk {
        case Overwrite(Int32, Entry)
        case Delete(Int32)
    }

    /// held = 上書き・削除の確認待ち。lastKey = オートセーブした最後の key。nextSeq = 保存の通番（最新枠の判定に使う）。lastSaved = 直近に保存した (枠, seq)。
    type alias Data = {
        entries = Map[Int32, Entry],
        pendings = Map[Int32, Save.Pending[Entry]],
        count = Int32,
        pageSize = Int32,
        page = Int32,
        held = Option[PendingAsk],
        lastKey = String,
        nextSeq = Int32,
        lastSaved = Option[(Int32, Int32)]
    }

    // WhyNot: record をそのまま出さない — World の型に展開されて重くなる（lint の record-wrap）。
    enum SlotsData {
        case SlotsData(Data)
    }

    pub type alias State = SlotsData

    def dataOf(s: State): Data = match s { case SlotsData.SlotsData(d) => d }

    def stateOf(d: Data): State = SlotsData.SlotsData(d)

    def withData(f: Data -> Data, w: { slots = State | r }): { slots = State | r } = { slots = stateOf(f(dataOf(w#slots))) | w }

    pub enum Outcome with Eq, ToString {
        case Saved
        case Confirm
        case Blocked
    }

    pub enum Kind with Eq, ToString {
        case Manual
        case Auto
        case Quick
    }

    pub type alias Cell = { slot = Int32, kind = Kind, filled = Bool, blocked = Bool, stamp = String, place = String, excerpt = String, thumb = String }

    pub type alias View = { page = Int32, pages = Int32, cells = List[Cell], auto = Cell, quick = Cell, asking = Option[Int32], askingKind = Option[Ask] }

    pub def autoSlot(): Int32 = 0
    pub def quickSlot(): Int32 = 1

    /// サムネの画像を書く鍵（枠ごと）。
    pub def thumbKey(slot: Int32): String = "saves/thumb${slot}.png"

    pub def empty(count: Int32, pageSize: Int32): State =
        stateOf({ entries = Map.empty(), pendings = Map.empty(), count = count, pageSize = pageSize, page = 0, held = None, lastKey = "", nextSeq = 1, lastSaved = None })

    // ── 保存の形 ──

    pub def codec(): Save.Codec[Entry] = Save.make(SaveFormat.make("save-slot", 2), toJson, fromJson)

    def toJson(e: Entry): Json =
        JsonCodec.encodeObject(("stamp", JsonCodec.encodeString(e#stamp)) :: ("place", JsonCodec.encodeString(e#place))
            :: ("excerpt", JsonCodec.encodeString(e#excerpt)) :: ("thumb", JsonCodec.encodeString(e#thumb))
            :: ("payload", e#payload) :: ("seq", JsonCodec.encodeInt(e#seq)) :: Nil)

    def fromJson(json: Json): Result[String, Entry] =
        JsonCodec.expectObject(json) |> Option.flatMap(o ->
            Map.get("payload", o) |> Option.map(payload ->
                { stamp = JsonCodec.stringOr("stamp", "", o), place = JsonCodec.stringOr("place", "", o),
                  excerpt = JsonCodec.stringOr("excerpt", "", o), thumb = JsonCodec.stringOr("thumb", "", o),
                  payload = payload, seq = JsonCodec.intOr("seq", 0, o) }))
            |> Option.toOk("save-slot の形が違う")

    // ── 起動・書き・削除 ──

    /// 起動で全部の枠を読む（無い枠は空き・読めない枠は書かない）。
    pub def loadAll(codec: Save.Codec[Entry], count: Int32, pageSize: Int32): State \ Fs.FileRead =
        let loaded = List.foldLeft((d, slot) -> loadOne(codec, slot, d), dataOf(empty(count, pageSize)), List.range(0, count + 2));
        let maxSeq = Map.foldLeft((mx, e) -> Int32.max(mx, e#seq), 0, loaded#entries);
        stateOf({ nextSeq = maxSeq + 1 | loaded })

    def loadOne(codec: Save.Codec[Entry], slot: Int32, s: Data): Data \ Fs.FileRead =
        let opened = Save.load(codec, slot);
        let entries = match opened#state {
            case Save.Loaded.Found(e) => Map.insert(slot, e, s#entries)
            case _                    => s#entries
        };
        { entries = entries, pendings = Map.insert(slot, opened#pending, s#pendings) | s }

    /// App.addOutput へ渡す出力（枠ごとに 1 つ）。削除の時は本体 JSON とサムネ PNG を両方消す。
    pub def outputs(codec: Save.Codec[Entry], count: Int32, slotsOf: w -> State): List[App.Output[w]] =
        List.map(slot -> Save.outputWithExtraDeletes(codec, thumbKey(slot) :: Nil, w -> pendingAt(slot, dataOf(slotsOf(w)))), List.range(0, count + 2))

    def pendingAt(slot: Int32, s: Data): Save.Pending[Entry] = Map.get(slot, s#pendings) |> Option.getWithDefault(Save.none(slot))

    def write(slot: Int32, e: Entry, s: Data): Data =
        let seq = s#nextSeq;
        let stamped = { seq = seq | e };
        { entries = Map.insert(slot, stamped, s#entries),
          pendings = Map.insert(slot, Save.request(stamped, pendingAt(slot, s)), s#pendings),
          nextSeq = seq + 1,
          lastSaved = Some((slot, seq)) | s }

    def removeEntry(slot: Int32, s: Data): Data =
        { entries = Map.remove(slot, s#entries),
          pendings = Map.insert(slot, Save.requestDelete(pendingAt(slot, s)), s#pendings) | s }

    def entryOf(slot: Int32, meta: Meta): Entry =
        { stamp = meta#stamp, place = meta#place, excerpt = meta#excerpt, thumb = thumbKey(slot), payload = meta#payload, seq = 0 }

    // ── 手動・クイック・オート・削除 ──

    /// 手動の枠へ保存する。埋まっていれば確認の要求（Confirm）を返して待つ（confirm で書く・cancel で捨てる）。
    pub def save(slot: Int32, meta: Meta, w: { slots = State | r }): ({ slots = State | r }, Outcome) =
        let d = dataOf(w#slots);
        let e = entryOf(slot, meta);
        if (Save.isBlocked(pendingAt(slot, d))) (w, Outcome.Blocked)
        else if (Map.memberOf(slot, d#entries)) (withData(x -> { held = Some(PendingAsk.Overwrite(slot, e)) | x }, w), Outcome.Confirm)
        else (withData(x -> write(slot, e, x), w), Outcome.Saved)

    /// 枠を削除する。埋まっていれば確認の要求（Confirm）を返して待つ（confirm で削除・cancel で取り消し）。未来版保護の枠は Blocked。
    pub def delete(slot: Int32, w: { slots = State | r }): ({ slots = State | r }, Outcome) =
        let d = dataOf(w#slots);
        if (Save.isBlocked(pendingAt(slot, d))) (w, Outcome.Blocked)
        else if (Map.memberOf(slot, d#entries)) (withData(x -> { held = Some(PendingAsk.Delete(slot)) | x }, w), Outcome.Confirm)
        else (w, Outcome.Saved)

    /// 確認待ちの上書きまたは削除を確定する。
    pub def confirm(w: { slots = State | r }): { slots = State | r } = match dataOf(w#slots)#held {
        case Some(PendingAsk.Overwrite(slot, e)) => withData(x -> { held = None | write(slot, e, x) }, w)
        case Some(PendingAsk.Delete(slot))       => withData(x -> { held = None | removeEntry(slot, x) }, w)
        case None                                => w
    }

    pub def cancel(w: { slots = State | r }): { slots = State | r } = withData(x -> { held = None | x }, w)

    def askSlotOf(h: PendingAsk): Int32 = match h {
        case PendingAsk.Overwrite(slot, _) => slot
        case PendingAsk.Delete(slot)       => slot
    }

    def askKindOf(h: PendingAsk): Ask = match h {
        case PendingAsk.Overwrite(slot, _) => Ask.Overwrite(slot)
        case PendingAsk.Delete(slot)       => Ask.Delete(slot)
    }

    /// 確認待ちの枠番号（上書き・削除の両方。区別したい時は askingKind を使う）。
    pub def asking(w: { slots = State | r }): Option[Int32] = dataOf(w#slots)#held |> Option.map(askSlotOf)

    /// 確認待ちの種類と枠番号（Overwrite / Delete）。
    pub def askingKind(w: { slots = State | r }): Option[Ask] = dataOf(w#slots)#held |> Option.map(askKindOf)

    /// クイックセーブ（確認なしで枠 1 へ）。
    pub def quicksave(meta: Meta, w: { slots = State | r }): { slots = State | r } = autoWrite(quickSlot(), meta, w)

    /// オートセーブ（枠 0 へ）。key が前に書いた時と同じなら書かない（ノードの名前を渡せば、ノードへ入るたびに 1 回だけ書く）。いつ呼ぶかはゲームの hook が決める。
    pub def autosave(key: String, meta: Meta, w: { slots = State | r }): { slots = State | r } =
        if (key == dataOf(w#slots)#lastKey) w
        else autoWrite(autoSlot(), meta, withData(x -> { lastKey = key | x }, w))

    def autoWrite(slot: Int32, meta: Meta, w: { slots = State | r }): { slots = State | r } =
        if (Save.isBlocked(pendingAt(slot, dataOf(w#slots)))) w
        else withData(x -> write(slot, entryOf(slot, meta), x), w)

    /// 枠の中身（戻る先は e#payload）。
    pub def entryAt(slot: Int32, w: { slots = State | r }): Option[Entry] = Map.get(slot, dataOf(w#slots)#entries)

    /// セーブが 1 つでもあるか（タイトルの「つづきから」の有効判定に）。
    pub def hasAny(w: { slots = State | r }): Bool = not Map.isEmpty(dataOf(w#slots)#entries)

    /// 最後に保存した枠の番号（起動を跨いでも seq から特定する。空きだけなら None）。
    pub def latestSlot(w: { slots = State | r }): Option[Int32] =
        let pick = (best, slot, e) -> match best {
            case None => Some((slot, e#seq))
            case Some((bSlot, bSeq)) =>
                if (e#seq > bSeq or (e#seq == bSeq and slot > bSlot)) Some((slot, e#seq))
                else best
        };
        Map.foldLeftWithKey(pick, None, dataOf(w#slots)#entries) |> Option.map(fst)

    /// App.withThumbnailCapture へそのまま渡す宣言。保存が起きたフレームに 1 回だけ実画面の縮小 PNG を thumbKey(slot) へ書く。
    pub def thumbCapture(width: Int32, height: Int32, w: { slots = State | r }): Option[{ key = String, path = String, width = Int32, height = Int32 }] =
        dataOf(w#slots)#lastSaved |> Option.map(p -> {
            let (slot, seq) = p;
            { key = "${slot}:${seq}", path = thumbKey(slot), width = width, height = height }
        })

    /// App.Frame#wallTimeMillis（UTC エポックミリ秒）を "YYYY/MM/DD HH:MM" へ整形する（JST = +540 分などの時差を指定）。
    /// wallTimeMillis <= 0（テスト・ヘッドレス・再生）の時は fallback を返す（決定性を保つ）。
    pub def formatStampAt(wallTimeMillis: Int64, tzOffsetMinutes: Int32, fallback: String): String =
        if (wallTimeMillis <= 0i64) fallback
        else {
            let toI32 = x -> Int64.tryToInt32(x) |> Option.getWithDefault(0);
            let totalMin = wallTimeMillis / 60000i64 + Int32.toInt64(tzOffsetMinutes);
            let daySecMin = 1440i64;
            let days = if (totalMin >= 0i64) totalMin / daySecMin else (totalMin - daySecMin + 1i64) / daySecMin;
            let minOfDay = totalMin - days * daySecMin;
            let hour = toI32(minOfDay / 60i64);
            let minute = toI32(minOfDay - Int32.toInt64(hour) * 60i64);
            // Howard Hinnant civil_from_days (1970-01-01 = day 0)
            let z = days + 719468i64;
            let era = (if (z >= 0i64) z else z - 146096i64) / 146097i64;
            let doe = z - era * 146097i64;
            let yoe = (doe - doe / 1460i64 + doe / 36524i64 - doe / 146096i64) / 365i64;
            let y0 = yoe + era * 400i64;
            let doy = doe - (365i64 * yoe + yoe / 4i64 - yoe / 100i64);
            let mp = (5i64 * doy + 2i64) / 153i64;
            let d = toI32(doy - (153i64 * mp + 2i64) / 5i64 + 1i64);
            let m = toI32(mp + (if (mp < 10i64) 3i64 else -9i64));
            let y = toI32(y0 + (if (m <= 2) 1i64 else 0i64));
            "${y}/${pad2(m)}/${pad2(d)} ${pad2(hour)}:${pad2(minute)}"
        }

    /// formatStampAt の日本時間（UTC+9）版。
    pub def formatStampJst(wallTimeMillis: Int64, fallback: String): String =
        formatStampAt(wallTimeMillis, 540, fallback)

    def pad2(n: Int32): String = if (n < 10) "0${n}" else "${n}"

    // ── ページ・描く元 ──

    pub def pages(s: State): Int32 = pagesOf(dataOf(s))

    def pagesOf(s: Data): Int32 = Int32.max(1, (s#count + s#pageSize - 1) / s#pageSize)

    pub def nextPage(w: { slots = State | r }): { slots = State | r } = turn(1, w)

    pub def prevPage(w: { slots = State | r }): { slots = State | r } = turn(-1, w)

    def turn(delta: Int32, w: { slots = State | r }): { slots = State | r } =
        withData(x -> { page = Int32.modulo(x#page + delta + pagesOf(x), pagesOf(x)) | x }, w)

    pub def view(w: { slots = State | r }): View =
        let s = dataOf(w#slots);
        let first = s#page * s#pageSize;
        let manual = List.range(first, Int32.min(first + s#pageSize, s#count))
            |> List.map(i -> cellOf(Kind.Manual, i + 2, s));
        { page = s#page, pages = pagesOf(s), cells = manual, auto = cellOf(Kind.Auto, autoSlot(), s), quick = cellOf(Kind.Quick, quickSlot(), s),
          asking = s#held |> Option.map(askSlotOf), askingKind = s#held |> Option.map(askKindOf) }

    def cellOf(kind: Kind, slot: Int32, s: Data): Cell =
        let blocked = Save.isBlocked(pendingAt(slot, s));
        match Map.get(slot, s#entries) {
            case Some(e) => { slot = slot, kind = kind, filled = true, blocked = blocked, stamp = e#stamp, place = e#place, excerpt = e#excerpt, thumb = e#thumb }
            case None    => { slot = slot, kind = kind, filled = false, blocked = blocked, stamp = "", place = "", excerpt = "", thumb = "" }
        }
}
