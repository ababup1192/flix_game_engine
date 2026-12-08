// View — 案 X: RawDraw と Render.textTinted で窓・字・選択肢を描く。Plugin.Conversation の view が返す論理の一覧を貼るだけ。
// 立ち絵と背景は画像を持たず、黒いシルエットと空・地面の色をシェーダー（Doc）で塗る。
// WhyNot: 押せる物の当たりの表を別に書かない。描く compose と押した物を選ぶ SortingLayer.pickFrom（Controls）が同じ木（layers）を読む。
mod View {

    use fge::{App, Color, Num, RawDraw, Rect2, Render, ShaderDoc, SortingLayer, Vec2, ZStack}
    use Plugin.Backlog
    use Plugin.Conversation
    use Plugin.SaveSlots
    use ZOrder.Layer

    pub enum Press with Eq {
        case Advance
        case Option(Int32)
    }

    // WhyNot: 部品から World を読まない（lint/rules.flix の view-no-world）。読むのはこの In だけ。
    pub type alias In = {
        t = Float64,
        shader = ShaderDoc.Spec,
        figure = ShaderDoc.Spec,
        looks = Map[String, ShaderDoc.Spec],
        theme = ThemeDoc.Doc,
        talk = Conversation.View,
        fx = { prev = String, next = String, mix = Float64, offset = Vec2.Vec2 },
        cast = List[String],
        backlog = Option[List[String]],
        saves = Option[(SaveSlots.View, Int32)]
    }

    pub def inputOf(res: Res.Res, w: World.World): In =
        { t = w#t, shader = res#shader, figure = res#figure, looks = Map#{ "elder" => res#elder, "clerk" => res#clerk, "traveler" => res#traveler }, theme = res#theme, talk = Conversation.view(w), fx = ScreenFx.view(w),
          cast = w#cast,
          backlog = if (w#screen == World.Screen.Log) Some(List.reverse(Backlog.view(w)) |> List.take(8) |> List.map(rowText)) else None,
          saves = match w#screen { case World.Screen.Saves(i) => Some((SaveSlots.view(w), i)) case _ => None } }

    def rowText(item: Backlog.Item): String = if (item#kind == Backlog.Kind.Chose) "> ${item#text}" else "${item#speaker}  ${item#text}"

    pub def frame(ctx: App.ViewCtx, res: Res.Res, w: World.World): List[Render.PlacedItem] =
        SortingLayer.compose(ctx, layers(ctx, inputOf(res, w)))

    pub def layers(ctx: App.ViewCtx, w: In): List[(Layer, ZStack.Tree[Layer, Press])] =
        let scene = ZStack.of(ZStack.leaf(backdrop(w) :: Nil) :: ZStack.leaf(figures(w)) :: Nil);
        let prompt = if (Option.nonEmpty(proofKey(w))) ZStack.leaf(Nil) else talkWindow(ctx, w);
        (Layer.Scene, scene) :: (Layer.Prompt, prompt) :: Nil

    def colors(w: In): ThemeDoc.Rec = ThemeDoc.rec(w#theme)

    // ── 背景 ──

    /// 背景の鍵 → (空の rgb, 地面の rgb)。
    def paletteOf(key: String): ((Float64, Float64, Float64), (Float64, Float64, Float64)) = match key {
        case "dusk" => ((0.85, 0.48, 0.34), (0.16, 0.13, 0.2))
        case _      => ((0.52, 0.70, 0.90), (0.28, 0.45, 0.25))
    }

    def lerp(a: Float64, b: Float64, t: Float64): Float64 = a + (b - a) * t

    def backdrop(w: In): Render.PlacedItem =
        let (skyA, gndA) = paletteOf(w#fx#prev);
        let (skyB, gndB) = paletteOf(w#fx#next);
        let m = w#fx#mix;
        let mixed = (a, b) -> { let (ar, ag, ab) = a; let (br, bg, bb) = b; (lerp(ar, br, m), lerp(ag, bg, m), lerp(ab, bb, m)) };
        let (sr, sg, sb) = mixed(skyA, skyB);
        let (gr, gg, gb) = mixed(gndA, gndB);
        let pad = 10.0;
        Render.withShaderParams(Map#{ "skyR" => sr, "skyG" => sg, "skyB" => sb, "gndR" => gr, "gndG" => gg, "gndB" => gb },
            Render.shaderFill(w#shader,
                { position = { x = w#fx#offset#x - pad, y = w#fx#offset#y - pad },
                  size = { x = World.width() + pad * 2.0, y = World.height() + pad * 2.0 } },
                w#t, 0))

    // ── 立ち絵 ──

    def slotX(key: String): Float64 = match key {
        case "elder" => 330.0
        case "clerk" => 60.0
        case "traveler" => 185.0
        case _       => 190.0
    }

    /// 立ち絵の枠: 下絵なぞりの Spec は縦 4 : 横 3、ほかは仮の細い枠。
    def figureRect(key: String, bob: Float64, traced: Bool): Rect2.Rect2 =
        if (traced) { position = { x = slotX(key) - 20.0, y = 40.0 + bob }, size = { x = 142.5, y = 190.0 } }
        else { position = { x = slotX(key), y = 54.0 + bob }, size = { x = 100.0, y = 190.0 } }

    // 輪郭の確かめ用: cast が `proof:<名前>` 1 つなら、白地にその立ち絵だけを 225×300 で描く（下絵と同じ比）。
    def proofKey(w: In): Option[String] = match w#cast {
        case k :: Nil if String.take(6, k) == "proof:" => Some(String.drop(6, k))
        case _                                        => None
    }

    def proof(w: In, key: String): List[Render.PlacedItem] =
        let white = Color.hex("#ffffff") |> Option.getWithDefault({ r = 1.0, g = 1.0, b = 1.0 });
        let spec = Map.get(key, w#looks) |> Option.getWithDefault(w#figure);
        { at = { x = 0.0, y = 0.0 }, item = RawDraw.box({ x = World.width(), y = World.height() }, white, 0) }
            :: Render.withShaderParams(Map#{ "tone" => 0.0 },
                Render.shaderFill(spec, { position = { x = 0.0, y = 0.0 }, size = { x = 225.0, y = 300.0 } }, w#t, 1)) :: Nil

    def figures(w: In): List[Render.PlacedItem] =
        match proofKey(w) {
            case Some(key) => proof(w, key)
            case None      => w#cast |> List.map(key -> {
                let speaking = w#talk#speaker == key;
                let bob = Num.sin(w#t * 1.6 + slotX(key)) * 1.5;
                let traced = Map.get(key, w#looks);
                Render.withShaderParams(Map#{ "tone" => if (speaking) 1.0 else 0.0 },
                    Render.shaderFill(Option.getWithDefault(w#figure, traced), figureRect(key, bob, Option.nonEmpty(traced)), w#t, 1))
            })
        }

    // ── 窓・字・選択肢 ──

    def textAt(_w: In, ctx: App.ViewCtx, at: Vec2.Vec2, size: Float64, color: Color, text: String): Render.PlacedItem =
        { at = at, item = Render.textTinted(text, ctx#atlas, size, color, 6) }

    def chunks(n: Int32, s: String): List[String] =
        if (String.isEmpty(s)) Nil
        else String.take(n, s) :: chunks(n, String.drop(n, s))

    def wrapped(w: In, ctx: App.ViewCtx, at: Vec2.Vec2, text: String): List[Render.PlacedItem] =
        chunks(28, text) |> List.mapWithIndex((i, row) ->
            textAt(w, ctx, { x = at#x, y = at#y + Int32.toFloat64(i) * 16.0 }, 14.0, colors(w)#accentLight, row))

    def talkWindow(ctx: App.ViewCtx, w: In): ZStack.Tree[Layer, Press] =
        let c = colors(w);
        let choosing = not List.isEmpty(w#talk#options);
        let top = if (choosing) 150.0 else 196.0;
        let rect = { position = { x = 16.0, y = top }, size = { x = 448.0, y = 284.0 - top } };
        let panel = { at = { x = rect#position#x - 2.0, y = top - 2.0 }, item = RawDraw.box({ x = 452.0, y = rect#size#y + 4.0 }, c#accent, 0) }
            :: { at = rect#position, item = RawDraw.box(rect#size, c#bg, 1) } :: Nil;
        let name = if (w#talk#speaker == "") Nil else textAt(w, ctx, { x = 26.0, y = top + 4.0 }, 12.0, c#accent, w#talk#speaker) :: Nil;
        let body = wrapped(w, ctx, { x = 26.0, y = top + 20.0 }, w#talk#shown);
        let options = w#talk#options |> List.map(o -> optionRow(w, ctx, top, o));
        let optionHits = w#talk#options |> List.map(o -> ZStack.hit(Press.Option(o#i), optionRect(top, o#i)));
        let advance = if (w#talk#phase == Conversation.Phase.Closed) Nil else ZStack.hit(Press.Advance, rect) :: Nil;
        let log = match w#backlog {
            case Some(rows) => backlogPanel(w, ctx, rows)
            case None       => Nil
        };
        let saves = match w#saves {
            case Some((v, cursor)) => savesPanel(w, ctx, v, cursor)
            case None              => Nil
        };
        ZStack.of(ZStack.leaf(List.flatten(panel :: name :: body :: log :: saves :: Nil))
            :: ZStack.leaf(List.flatten(options)) :: List.append(advance, optionHits))

    def optionRect(top: Float64, i: Int32): Rect2.Rect2 =
        { position = { x = 30.0, y = top + 52.0 + Int32.toFloat64(i) * 20.0 }, size = { x = 420.0, y = 18.0 } }

    def optionRow(w: In, ctx: App.ViewCtx, top: Float64, o: Conversation.Option1): List[Render.PlacedItem] =
        let c = colors(w);
        let r = optionRect(top, o#i);
        let color = if (not o#available) c#accentDark else if (o#selected) c#bg else c#accentLight;
        let back = if (o#selected) { at = r#position, item = RawDraw.box(r#size, c#accent, 2) } :: Nil else Nil;
        List.append(back, textAt(w, ctx, { x = r#position#x + 6.0, y = r#position#y + 2.0 }, 13.0, color, o#text) :: Nil)

    def backlogPanel(w: In, ctx: App.ViewCtx, rows: List[String]): List[Render.PlacedItem] =
        let c = colors(w);
        { at = { x = 8.0, y = 8.0 }, item = RawDraw.box({ x = 464.0, y = 130.0 }, c#bg, 4) }
            :: (rows |> List.mapWithIndex((i, row) -> textAt(w, ctx, { x = 16.0, y = 14.0 + Int32.toFloat64(i) * 14.0 }, 11.0, c#accentLight, String.take(40, row))))

    // ── セーブの画面 ──

    def cellText(label: String, c: SaveSlots.Cell): String =
        if (c#filled) "${label}  ${c#stamp}  ${c#place}  ${String.take(16, c#excerpt)}" else "${label}  （空き）"

    def savesPanel(w: In, ctx: App.ViewCtx, v: SaveSlots.View, cursor: Int32): List[Render.PlacedItem] =
        let c = colors(w);
        let rowAt = (i, color, text) -> textAt(w, ctx, { x = 16.0, y = 14.0 + Int32.toFloat64(i) * 16.0 }, 12.0, color, text);
        let fixed = (cellText("オート", v#auto) :: cellText("クイック", v#quick) :: Nil)
            |> List.mapWithIndex((i, text) -> rowAt(i, c#accentDark, text));
        let manual = v#cells |> List.mapWithIndex((i, cell) -> rowAt(i + 2, if (i == cursor) c#accent else c#accentLight,
            "${if (i == cursor) ">" else " "} ${cellText("枠 ${cell#slot - 1}", cell)}"));
        let foot = rowAt(6, c#accent, if (Option.nonEmpty(v#asking)) "上書きしますか？ Enter = はい / Esc = やめる" else "ページ ${v#page + 1}/${v#pages}  Enter 保存  L ロード  Esc 閉じる");
        { at = { x = 8.0, y = 8.0 }, item = RawDraw.box({ x = 464.0, y = 130.0 }, c#bg, 4) } :: foot :: List.append(fixed, manual)
}
