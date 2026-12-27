// 起動確認の絵。作品の Scene に差し替えたら、このファイルごと削除できる。
mod StarterPreview {

    use fge::{
        App, Fx, NamedItems, PxSprite, PxSpriteAtlas, PxSpriteDoc, RawDraw, Render, ShaderDoc,
        SortingLayer, Sway, TextDraw, Vec2, ZStack
    }
    use ZOrder.Layer

    pub type alias In = {
        t = Float64,
        hero = Option[Vec2.Vec2],
        heroClip = String,
        heroFlipped = Bool,
        onTitle = Bool,
        game = GameDoc.Rec,
        shader = ShaderDoc.Spec,
        theme = ThemeDoc.Doc,
        sprites = PxSpriteDoc.Doc,
        atlas = PxSpriteAtlas.Baked,
        heroBox = Vec2.Vec2
    }

    /// 描く物に名前を付けた列（奥から手前の順）。
    pub def parts(ctx: App.ViewCtx, res: Res.Res, world: SceneInput.In): List[(List[Render.PlacedItem] -> NamedItems.Group, ZStack.Tree[Layer, World.Press])] =
        let w = inputOf(res, world);
        List#{
            (NamedItems.unnamed("空"), ZStack.leaf(backdrop(w) :: Nil)),
            (NamedItems.unnamed("遠くの丘と木"), ZStack.leaf(farLand(w))),
            (NamedItems.unnamed("地面"), ZStack.leaf(ground(w))),
            (NamedItems.unnamed("小石と花"), ZStack.leaf(scatter(w, false))),
            (NamedItems.named(ScreenPart.Kind.Hero), ZStack.leaf(hero(w))),
            (NamedItems.unnamed("小石と花"), ZStack.leaf(scatter(w, true))),
            (NamedItems.unnamed("手前の草"), ZStack.leaf(foreground(w))),
            (NamedItems.named(ScreenPart.Kind.Title), ZStack.leaf(title(ctx, w)))
        }

    def inputOf(res: Res.Res, w: SceneInput.In): In =
        let (hero, clip, flipped, title) = match w#screen {
            case World.Screen.Play(s) =>
                (Some({ x = s#x, y = s#y }), if (s#walking) "walk" else "idle", s#facing == World.Facing.Left, false)
            case World.Screen.Title => (None, "idle", false, true)
        };
        { t = w#t, hero = hero, heroClip = clip, heroFlipped = flipped,
          onTitle = title, game = GameDoc.rec(res#game), shader = res#shader, theme = res#theme,
          sprites = res#sprites, atlas = res#atlas, heroBox = World.heroBox() }

    def spriteScale(): Int32 = 2

    def groundTop(): Float64 = 120.0

    // WhyNot: 固定値にしない。草を描き替えたとき、右端の隙間や足が草に埋まる高さが静かにずれる。絵が読めていないときだけ 0。
    def grassSize(sprites: PxSpriteDoc.Doc): Vec2.Vec2 =
        PxSprite.sizeOf(sprites, "grass", "f0", spriteScale()) |> Option.getWithDefault(Vec2.zero())

    def colors(w: In): ThemeDoc.Rec = ThemeDoc.rec(w#theme)

    // WhyNot: 滑らかな座標のまま貼らない。ドットの大きさがコマごとに揺れる。
    def snap(p: Vec2.Vec2): Vec2.Vec2 =
        let cell = Int32.toFloat64(spriteScale());
        { x = cell * Float64.floor(p#x / cell), y = cell * Float64.floor(p#y / cell) }

    // WhyNot: anchor の位置にそのまま置かない。anchor は最下段のセルなので、足元（下の辺）に合わせるには 1 セルぶん上げる。
    def cell(): Float64 = Int32.toFloat64(spriteScale())

    // WhyNot: at を絵の左上と取り違えない。at は sprite.json の anchor のセルの左上（主人公と影は足元・丘と木は左下・草は左上）。
    def drawSprite(w: In, name: String, frameName: String, at: Vec2.Vec2, flipped: Bool): List[Render.PlacedItem] =
        PxSprite.drawQuad(w#sprites, w#atlas, Res.atlasName(), name, frameName, snap(at), flipped, spriteScale(), 0)

    def swayFrame(w: In, name: String, seconds: Float64): String =
        PxSpriteDoc.clipFrameAt(w#sprites, name, "sway", seconds) |> Option.getWithDefault("f0")

    def backdrop(w: In): Render.PlacedItem =
        Render.shaderFill(w#shader,
            { position = { x = 0.0, y = 0.0 },
              size = { x = World.width(), y = groundTop() + 8.0 } },
            w#t, 0)

    def farLand(w: In): List[Render.PlacedItem] =
        let base = groundTop() + 4.0 - cell();
        let hill = (name, x) -> drawSprite(w, name, "f0", { x = x, y = base }, false);
        let tree = (name, x) -> drawSprite(w, name, "f0", { x = x, y = base + 8.0 }, false);
        List.flatten(
            hill("hillC", -30.0) :: hill("hillA", 40.0) :: hill("hillB", 120.0) :: hill("hillC", 170.0)
                :: hill("hillA", 270.0) :: hill("hillB", 330.0) :: hill("hillC", 380.0)
                :: tree("treeRound", 64.0) :: tree("treePine", 214.0) :: tree("treeRound", 346.0) :: tree("treePine", 436.0) :: Nil)

    // WhyNot: 土を最も暗い色の 1 枚にしない。草の縁の下の市松（絵の中）と小石・花（scatter）で質感を出す。
    def ground(w: In): List[Render.PlacedItem] =
        let grass = grassSize(w#sprites);
        let count = if (grass#x <= 0.0) 0 else Float64.tryToInt32(Float64.ceil(World.width() / grass#x)) |> Option.getWithDefault(0);
        let soil = { at = { x = 0.0, y = groundTop() + grass#y },
                     item = RawDraw.box({ x = World.width(), y = World.height() - groundTop() - grass#y }, colors(w)#accentDark, 0) };
        let blade = i -> {
            let x = Int32.toFloat64(i) * grass#x;
            drawSprite(w, "grass", swayFrame(w, "grass", w#t + x * 0.026), { x = x, y = groundTop() }, false)
        };
        soil :: List.flatten(List.map(blade, List.range(0, count)))

    // WhyNot: 乱数で置かない。位置は番号だけから決める（巻き戻しても同じ絵）。
    def scatter(w: In, front: Bool): List[Render.PlacedItem] =
        let heroFoot = w#hero |> Option.map(p -> p#y + w#heroBox#y / 2.0) |> Option.getWithDefault(World.height() * 2.0);
        let grass = grassSize(w#sprites);
        Fx.derive(30, w#t, (_i, rand, t) -> {
            let x = rand(0) * (World.width() - grass#x);
            let y = groundTop() + grass#y * 2.0 + rand(1) * (World.height() - groundTop() - grass#y * 3.0);
            let isFlower = rand(2) > 0.55;
            let name = if (isFlower) "flower" else "pebble";
            let frameName = if (isFlower) swayFrame(w, "flower", t + rand(3) * 10.0) else "f0";
            if ((y > heroFoot) != front) Nil else drawSprite(w, name, frameName, { x = x, y = y }, false)
        }) |> List.flatten

    def hero(w: In): List[Render.PlacedItem] =
        w#hero |> Option.map(p -> heroAt(p, w)) |> Option.getWithDefault(Nil)

    def heroAt(p: Vec2.Vec2, w: In): List[Render.PlacedItem] =
        let foot = { x = p#x, y = p#y + w#heroBox#y / 2.0 - cell() };
        let frameName = PxSpriteDoc.clipFrameAt(w#sprites, "hero", w#heroClip, w#t) |> Option.getWithDefault("");
        let items = drawSprite(w, "hero", frameName, foot, w#heroFlipped);
        if (List.isEmpty(items))
            { at = { x = p#x - w#heroBox#x / 2.0, y = p#y - w#heroBox#y / 2.0 }, item = RawDraw.box(w#heroBox, colors(w)#accent, 0) } :: Nil
        else
            List.append(drawSprite(w, "shadow", "f0", { y = foot#y + cell() | foot }, false), items)

    def foreground(w: In): List[Render.PlacedItem] =
        Fx.derive(7, w#t, (i, rand, t) -> {
            let x = Int32.toFloat64(i) * 72.0 + rand(0) * 40.0;
            drawSprite(w, "tuft", swayFrame(w, "tuft", t + rand(1) * 10.0), { x = x, y = World.height() - 14.0 }, false)
        }) |> List.flatten

    // WhyNot: 字を絵の上へ直に置かない。最も暗い色の板を敷いて読めるようにする。
    def title(ctx: App.ViewCtx, w: In): List[Render.PlacedItem] =
        if (not w#onTitle) Nil
        else {
            let c = colors(w);
            let size = { x = 260.0, y = 92.0 };
            let at = { x = (World.width() - size#x) / 2.0, y = World.height() * 0.2 };
            let center = y -> { x = World.width() / 2.0, y = y };
            let hint = TextDraw.centeredAt({ text = w#game#hint, atlas = ctx#atlas, size = 14.0,
                                             color = c#accent, z = 3, center = center(at#y + 70.0) });
            // WhyNot: Render.outline にしない。縁の付き方が違い、表紙で約 9,000 画素・確認の窓で約 8,000 画素の絵が変わる（2 枚重ねの縁を保つ）。
            let panel = { at = { x = at#x - 4.0, y = at#y - 4.0 }, item = RawDraw.box({ x = size#x + 8.0, y = size#y + 8.0 }, c#accent, 0) }
                :: { at = at, item = RawDraw.box(size, c#bg, 1) } :: Nil;
            let blink = Sway.wave(w#t, 0.0, 1.2) > -0.7;
            List.append(panel,
                TextDraw.centeredAt({ text = w#game#title, atlas = ctx#atlas, size = 32.0, color = c#accentLight, z = 3, center = center(at#y + 32.0) })
                    :: (if (blink) hint :: Nil else Nil))
        }
}
