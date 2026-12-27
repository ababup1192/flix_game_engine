// app() をそのまま起動するか、ゲームの App へ足す。State を World の欄 saves に持つ形（テーマは 1 回だけ組む。base はゲームのテーマ）:
//   let look = SaveSlotsExample.theme(base);
//   app |> App.withUi({ view = w -> SaveSlotsExample.view(w#saves),
//                       update = (m, w) -> { saves = SaveSlotsExample.update(metaOf(w), m, w#saves) | w } })
//       |> App.withUiTheme(_ -> look)
// metaOf は今の場面から Meta を作る関数（例の sampleMeta() の代わり）。
// ディスクへ保存するには出力を足す。6 は SaveSlots.empty と loadAll に渡した枠の数とそろえる:
//   let outputs = SaveSlots.outputs(SaveSlots.codec(), 6, w -> w#saves#slots);
//   List.foldLeft((a, o) -> App.addOutput(o, a), app, outputs)
// 起動時は SaveSlots.loadAll(SaveSlots.codec(), 6, 3) で読んだ物を slots へ渡す。
// タイトルの「つづきから」は resume が None なら無効にし、Some なら entry#payload を復元する。
pub mod SaveSlotsExample {
    use fge::{App, Color, JsonCodec, PxSpriteAtlas, Ui, UiTheme}
    use Plugin.SaveSlots

    pub enum Msg with Eq {
        case Mode(Bool)
        case Pick(Int32)
        case Delete(Int32)
        case Yes
        case No
        case Prev
        case Next
    }

    pub type alias State = { slots = SaveSlots.State, saving = Bool, loaded = Option[SaveSlots.Entry] }

    pub def initial(): State = { slots = SaveSlots.empty(6, 3), saving = true, loaded = None }

    pub def sampleMeta(): SaveSlots.Meta =
        { stamp = "2026/01/01 12:00", place = "町", excerpt = "第 1 章", payload = JsonCodec.encodeObject(Nil) }

    pub def app(): App.App[State, {}] =
        let art = pictures();
        // WhyNot: withUiTheme の関数の中でテーマを組まない — 毎コマ組み直す。
        let look = theme(UiTheme.development());
        App.make(initial())
            |> App.withUi({ view = view, update = (msg, s) -> update(sampleMeta(), msg, s) })
            |> App.withUiTheme(_ -> look)
            |> App.withGeneratedTextures(_ -> art)

    pub def theme(base: UiTheme.Theme): UiTheme.Theme = UiTheme.withBox("slot", { gap = Ui.Gap.Medium | UiTheme.box() }, base)

    pub def resume(slots: SaveSlots.State): Option[SaveSlots.Entry] =
        let world = { slots = slots };
        match SaveSlots.latestSlot(world) {
            case None => None
            case Some(slot) => SaveSlots.entryAt(slot, world)
        }

    pub def update(meta: SaveSlots.Meta, msg: Msg, s: State): State = match msg {
        case Msg.Mode(saving) => { saving = saving, loaded = None | s }
        case Msg.Pick(slot) =>
            if (s#saving) fst(SaveSlots.save(slot, meta, s))
            else { loaded = SaveSlots.entryAt(slot, s) | s }
        case Msg.Delete(slot) => fst(SaveSlots.delete(slot, s))
        case Msg.Yes => SaveSlots.confirm(s)
        case Msg.No => SaveSlots.cancel(s)
        case Msg.Prev => SaveSlots.prevPage(s)
        case Msg.Next => SaveSlots.nextPage(s)
    }

    pub def view(s: State): Ui.Node[Msg] =
        let v = SaveSlots.view(s);
        let tab = (label, saving) -> Ui.button(label, Msg.Mode(saving))
            |> Ui.selected(s#saving == saving)
            |> Ui.key(Ui.Key.Name(label));
        let cells = list -> Ui.row(List.map(c -> cell(s#saving, c), list)) |> Ui.align(Ui.Align.Start);
        let ask = q -> Ui.confirm({ question = q, yes = ("はい", Msg.Yes), no = ("いいえ", Msg.No) });
        Ui.panel(Ui.Surface.Window, Ui.column(
            Ui.row(tab("セーブ", true) :: tab("ロード", false) :: Ui.spacer() ::
                Ui.text(Ui.Role.Caption, s#loaded |> Option.map(e -> "読み込み: ${e#excerpt}") |> Option.getWithDefault("")) :: Nil) ::
            cells(v#auto :: v#quick :: Nil) ::
            cells(v#cells) ::
            (Ui.row(
                (Ui.button("◀", Msg.Prev) |> Ui.key(Ui.Key.Name("prev"))) ::
                Ui.text(Ui.Role.Numeric, "${v#page + 1} / ${v#pages}") ::
                (Ui.button("▶", Msg.Next) |> Ui.key(Ui.Key.Name("next"))) :: Nil)
                |> Ui.justify(Ui.Justify.Center)) ::
            (match v#askingKind {
                case Some(SaveSlots.Ask.Overwrite(_)) => ask("上書きしますか")
                case Some(SaveSlots.Ask.Delete(_)) => ask("削除しますか")
                case None => Ui.none()
            }) :: Nil))
            |> Ui.width(Ui.Size.Percent(1.0))
            |> Ui.maxWidth(960.0)

    /// 中身の無い枠に出す字。
    pub def placeholderOf(c: SaveSlots.Cell): String = if (c#blocked) "読み込めません" else "空き"

    def cell(saving: Bool, c: SaveSlots.Cell): Ui.Node[Msg] =
        // WhyNot: セーブの時はオートとクイックを押せなくする — 手で上書きすると、戻り先にしていた自動の記録が消える。
        let isLocked = saving and c#kind != SaveSlots.Kind.Manual;
        let canPick = not c#blocked and not isLocked and (saving or c#filled);
        let name = match c#kind {
            case SaveSlots.Kind.Auto => "オート"
            case SaveSlots.Kind.Quick => "クイック"
            case SaveSlots.Kind.Manual => "スロット ${c#slot - 1}"
        };
        let mark = if (isLocked) Ui.image("save_lock", { x = 20.0, y = 20.0 }) else Ui.none();
        let title = Ui.row(mark :: Ui.text(Ui.Role.Body, name) :: Nil);
        let body =
            if (c#filled and not c#blocked) Ui.column(Ui.text(Ui.Role.Body, c#excerpt) :: Ui.text(Ui.Role.Caption, "${c#place}  ${c#stamp}") :: Nil)
            else Ui.column(Ui.text(Ui.Role.Caption, placeholderOf(c)) :: Nil)
                |> Ui.align(Ui.Align.Center) |> Ui.justify(Ui.Justify.Center) |> Ui.height(Ui.Size.Grow(1.0));
        let card = Ui.card("slot", Ui.column(title :: body :: Nil))
            |> Ui.onPress(Msg.Pick(c#slot))
            |> Ui.enabled(canPick)
            |> Ui.height(Ui.Size.Px(if (c#kind == SaveSlots.Kind.Manual) 160.0 else 130.0))
            |> Ui.key(Ui.Key.Item("slot", c#slot))
            |> Ui.anchor(Ui.Align.Stretch, Ui.Align.Start);
        let delete =
            if (c#filled and c#kind == SaveSlots.Kind.Manual)
                // WhyNot: ボタンを直に anchor しない — 枠の角に張り付く。
                Ui.row((Ui.button("削除", Msg.Delete(c#slot)) |> Ui.key(Ui.Key.Item("delete", c#slot))) :: Nil)
                    |> Ui.padding(Ui.Gap.Medium)
                    |> Ui.anchor(Ui.Align.End, Ui.Align.Start)
            else Ui.none();
        Ui.stack(card :: delete :: Nil) |> Ui.width(Ui.Size.Grow(1.0))

    // ── ドット絵。自分のテクスチャ名に替えれば、ここから下と app() の withGeneratedTextures は消せる ──

    def pictures(): List[App.GeneratedTexture] =
        picture("save_lock",
            "....kkkk...." ::
            "...kaaaak..." ::
            "..kak..kak.." ::
            "..kak..kak.." ::
            ".kkkkkkkkkk." ::
            ".kyyyyyyyyk." ::
            ".kyyykkyyyk." ::
            ".kyyykkyyyk." ::
            ".kyyyykyyyk." ::
            ".kyyyyyyyyk." ::
            ".kkkkkkkkkk." ::
            "............" :: Nil) :: Nil

    /// 1 文字 = 1 画素の小さな絵。同じ名前で Ui.image から引く。
    def picture(name: String, rows: List[String]): App.GeneratedTexture =
        let width = List.head(rows) |> Option.map(String.length) |> Option.getWithDefault(0);
        let argb = rows |> List.flatMap(String.toList) |> List.map(ink) |> List.toVector;
        { name = name, key = name, image = { width = width, height = List.length(rows), argb = argb } }

    def ink(c: Char): Int32 =
        let of = (r, g, b) -> PxSpriteAtlas.argbOf(Color.rgb8(r, g, b));
        match c {
            case 'k' => of(30, 24, 32)
            case 'y' => of(236, 190, 80)
            case 'a' => of(148, 156, 170)
            case _ => 0
        }
}
