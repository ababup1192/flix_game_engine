// Plugin.SaveSlots — セーブ枠の一覧（手動・オート・クイック）・ページ・上書きの確認の要求・枠ごとの保存。Plugin.Save を枠ごとに 1 つ持つ。
// 枠の中身は見せる字（日時・場所・見出し）＋サムネの鍵＋ゲームが入れる Json（payload。会話の戻る先なら Conversation.markToJson）。会話を知らない。
// 描く物も矩形も持たない（view が枠の一覧を返す。枠の絵・サムネの画像はゲーム）。
// 枠の番号: 0 = オート・1 = クイック・2〜(count+1) = 手動（ページに並ぶ）。
//
// 例:
//   起動:   Controls.loadDocs で slots = SaveSlots.loadAll(SaveSlots.codec(), 6, 3)（Res の欄へ）→ World.initial() の slots に持たせる
//   Main:   SaveSlots.outputs(SaveSlots.codec(), 6, w -> w#slots) の各出力を App.addOutput（Resources.liftOutput 越し）へ
//   保存:   let (w1, outcome) = SaveSlots.save(slot, meta, w)（outcome が Confirm なら確認の窓 → SaveSlots.confirm(w) か cancel(w)）
//   オート: hooks#line など、いつ取るかはゲームが決める。SaveSlots.autosave(key, meta, w)（key が前と同じなら書かない。ノードの名前など）・クイックは SaveSlots.quicksave(meta, w)
//   meta:   { stamp = 日時, place = 場所, excerpt = 見出し, payload = Conversation.markToJson(mark) }（見出しは Conversation.view(w)#line など）
//   描く:   SaveSlots.view(w) の cells（filled・stamp・place・excerpt・thumb の鍵）をゲームが貼る。サムネの画像は Outcome.Saved の時にゲームが thumb の鍵へ書く
//   会話の外（歩いている間）: payload は Json なら何でもよい。例: let meta = { stamp = 日時, place = "村", excerpt = "村を歩いている", payload = JsonCodec.encodeObject(("x", JsonCodec.encodeFloat(w#x)) :: ("flag", JsonCodec.encodeBool(w#metGate)) :: Nil) }
//                SaveSlots.quicksave(meta, w)（手動は save(slot, meta, w)）。戻る時は SaveSlots.entryAt(slot, w) の e#payload から JsonCodec.floatOr("x", 0.0, …)・boolOr("flag", false, …) で x・flag を読んで World へ戻す（会話の Mark は要らない）
//   戻る:   SaveSlots.entryAt(slot, w) が Some(e) なら Conversation.markFromJson(e#payload) の Mark を Conversation.restoreTo(program, now, hooks, mark, w)
pub mod Plugin.SaveSlots {

    use fge::{App, JsonCodec, SaveFormat}
    use Plugin.Save
    use Util.Json.Json

    pub type alias Entry = { stamp = String, place = String, excerpt = String, thumb = String, payload = Json }

    /// ゲームが保存のたびに渡す、見せる字（excerpt = 枠の見出し）と枠の中身。
    pub type alias Meta = { stamp = String, place = String, excerpt = String, payload = Json }

    /// held = 上書きの確認待ちの（枠・中身）。lastKey = オートセーブした最後の key。
    type alias Data = {
        entries = Map[Int32, Entry],
        pendings = Map[Int32, Save.Pending[Entry]],
        count = Int32,
        pageSize = Int32,
        page = Int32,
        held = Option[(Int32, Entry)],
        lastKey = String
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

    pub type alias View = { page = Int32, pages = Int32, cells = List[Cell], auto = Cell, quick = Cell, asking = Option[Int32] }

    pub def autoSlot(): Int32 = 0
    pub def quickSlot(): Int32 = 1

    /// サムネの画像を書く鍵（枠ごと）。
    pub def thumbKey(slot: Int32): String = "saves/thumb${slot}.png"

    pub def empty(count: Int32, pageSize: Int32): State =
        stateOf({ entries = Map.empty(), pendings = Map.empty(), count = count, pageSize = pageSize, page = 0, held = None, lastKey = "" })

    // ── 保存の形 ──

    pub def codec(): Save.Codec[Entry] = Save.make(SaveFormat.make("save-slot", 2), toJson, fromJson)

    def toJson(e: Entry): Json =
        JsonCodec.encodeObject(("stamp", JsonCodec.encodeString(e#stamp)) :: ("place", JsonCodec.encodeString(e#place))
            :: ("excerpt", JsonCodec.encodeString(e#excerpt)) :: ("thumb", JsonCodec.encodeString(e#thumb))
            :: ("payload", e#payload) :: Nil)

    def fromJson(json: Json): Result[String, Entry] =
        JsonCodec.expectObject(json) |> Option.flatMap(o ->
            Map.get("payload", o) |> Option.map(payload ->
                { stamp = JsonCodec.stringOr("stamp", "", o), place = JsonCodec.stringOr("place", "", o),
                  excerpt = JsonCodec.stringOr("excerpt", "", o), thumb = JsonCodec.stringOr("thumb", "", o), payload = payload }))
            |> Option.toOk("save-slot の形が違う")

    // ── 起動・書き ──

    /// 起動で全部の枠を読む（無い枠は空き・読めない枠は書かない）。
    pub def loadAll(codec: Save.Codec[Entry], count: Int32, pageSize: Int32): State \ Fs.FileRead =
        stateOf(List.foldLeft((d, slot) -> loadOne(codec, slot, d), dataOf(empty(count, pageSize)), List.range(0, count + 2)))

    def loadOne(codec: Save.Codec[Entry], slot: Int32, s: Data): Data \ Fs.FileRead =
        let opened = Save.load(codec, slot);
        let entries = match opened#state {
            case Save.Loaded.Found(e) => Map.insert(slot, e, s#entries)
            case _                    => s#entries
        };
        { entries = entries, pendings = Map.insert(slot, opened#pending, s#pendings) | s }

    /// App.addOutput へ渡す出力（枠ごとに 1 つ）。slotsOf は World から State を取り出す関数。
    pub def outputs(codec: Save.Codec[Entry], count: Int32, slotsOf: w -> State): List[App.Output[w]] =
        List.map(slot -> Save.output(codec, w -> pendingAt(slot, dataOf(slotsOf(w)))), List.range(0, count + 2))

    def pendingAt(slot: Int32, s: Data): Save.Pending[Entry] = Map.get(slot, s#pendings) |> Option.getWithDefault(Save.none(slot))

    def write(slot: Int32, e: Entry, s: Data): Data =
        { entries = Map.insert(slot, e, s#entries), pendings = Map.insert(slot, Save.request(e, pendingAt(slot, s)), s#pendings) | s }

    def entryOf(slot: Int32, meta: Meta): Entry =
        { stamp = meta#stamp, place = meta#place, excerpt = meta#excerpt, thumb = thumbKey(slot), payload = meta#payload }

    // ── 手動・クイック・オート ──

    /// 手動の枠へ保存する。埋まっていれば確認の要求（Confirm）を返して待つ（confirm で書く・cancel で捨てる）。
    pub def save(slot: Int32, meta: Meta, w: { slots = State | r }): ({ slots = State | r }, Outcome) =
        let d = dataOf(w#slots);
        let e = entryOf(slot, meta);
        if (Save.isBlocked(pendingAt(slot, d))) (w, Outcome.Blocked)
        else if (Map.memberOf(slot, d#entries)) (withData(x -> { held = Some((slot, e)) | x }, w), Outcome.Confirm)
        else (withData(x -> write(slot, e, x), w), Outcome.Saved)

    /// 確認待ちの上書きを書く。
    pub def confirm(w: { slots = State | r }): { slots = State | r } = match dataOf(w#slots)#held {
        case Some((slot, e)) => withData(x -> { held = None | write(slot, e, x) }, w)
        case None            => w
    }

    pub def cancel(w: { slots = State | r }): { slots = State | r } = withData(x -> { held = None | x }, w)

    /// 確認待ちの枠（確認の窓を出す元）。
    pub def asking(w: { slots = State | r }): Option[Int32] = dataOf(w#slots)#held |> Option.map(fst)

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
          asking = s#held |> Option.map(fst) }

    def cellOf(kind: Kind, slot: Int32, s: Data): Cell =
        let blocked = Save.isBlocked(pendingAt(slot, s));
        match Map.get(slot, s#entries) {
            case Some(e) => { slot = slot, kind = kind, filled = true, blocked = blocked, stamp = e#stamp, place = e#place, excerpt = e#excerpt, thumb = e#thumb }
            case None    => { slot = slot, kind = kind, filled = false, blocked = blocked, stamp = "", place = "", excerpt = "", thumb = "" }
        }
}
