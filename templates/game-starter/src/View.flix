// View — World から「(置き場所, 見せたい物) のリスト」への投影（純粋）。
//
// 画風は 4 色のドット絵。色は ThemeDoc の 4 色だけで、グロー・アルファ・ふち光は使わない（中間色が混ざると 4 色でなくなる）。
// 真似してほしいのは「層に分けて、各層に役割を持たせる」組み方の方で、色や形ではない（画風の決め方は engine の `docs/art-ref/visual-dict.md`）。
//
// 重なりは根の SortingLayer.compose が決める（層の表は ZOrder）。場面（Layer.Scene）の中は
// ZStack.of に積んだ順（奥から手前）で、z の数は書かない。積んだ部品と、それが受け持つ性質:
//   backdrop … 空（宣言シェーダーの面。雲が流れる）       → 面に階調・時間が流れる
//   farLand  … 遠い丘と木                                → 層が分かれている・形が物として読める
//   ground   … 地面（草の縁・土・小石と花）                → 面に質感・時間が流れる（草と花が揺れる）
//   hero     … 主人公（影つき。idle・walk の clips）       → 主役が背景から分離（最も暗い色の輪郭）・時間が流れる
//   foreground … 手前の草むら（主人公より前）              → 層が分かれている
//   title    … 表紙の字
// 小石と花は足元の y が主人公より上なら主人公の後ろ・下なら前に積む（足元で前後が決まる）。
// 画面の縁の枠（frameBorder）は動かないので App.withStaticLayer で 1 度だけ GPU に作る（Game）。
// 押せる物の当たりは絵と同じ木に ZStack.hit で積む（layers）。描く compose と押した物を選ぶ
// SortingLayer.pickFrom（Controls）が同じ木を読むので、当たりの表を別に書かない。
mod View {

    use fge::{
        App, Fx, PxSprite, PxSpriteAtlas, PxSpriteDoc, RawDraw, Render, ShaderDoc,
        SortingLayer, Sway, TextDraw, Vec2, ZStack
    }
    use ZOrder.Layer

    /// 描くのに要る値。部品は World でなくこれを読む（lint/rules.flix の view-no-world）。
    pub type alias In = {
        t = Float64,
        // 主人公の中心（出ていない画面では None。hero は何も描かない）。
        hero = Option[Vec2.Vec2],
        heroClip = String,
        heroFlipped = Bool,
        onTitle = Bool,
        game = GameDoc.Rec,
        shader = ShaderDoc.Spec,
        theme = ThemeDoc.Doc,
        sprites = PxSpriteDoc.Doc,
        atlas = PxSpriteAtlas.Baked,
        heroBox = Vec2.Vec2,
        askingQuit = Bool
    }

    /// 描く元と World から描くのに要る値だけを写す（View の中で World を読むのは入口の frame とここだけ）。
    pub def inputOf(res: Res.Res, w: World.World): In =
        { t = w#t, hero = World.heroAt(w), heroClip = World.heroClip(w), heroFlipped = World.heroFlipped(w),
          onTitle = World.isTitle(w), game = GameDoc.rec(res#game), shader = res#shader, theme = res#theme,
          sprites = res#sprites, atlas = res#atlas, heroBox = World.heroBox(res), askingQuit = World.isAskingQuit(w) }

    pub def frame(ctx: App.ViewCtx, res: Res.Res, w: World.World): List[Render.PlacedItem] =
        SortingLayer.compose(ctx, layers(ctx, inputOf(res, w)))

    /// 層ごとの木（絵と押せる物の当たり）。Controls.tapAt も同じ木から押した物を選ぶ。
    pub def layers(ctx: App.ViewCtx, w: In): List[(Layer, ZStack.Tree[Layer, World.Press])] =
        let scene = ZStack.of(
            ZStack.leaf(backdrop(w) :: Nil)
                :: ZStack.leaf(farLand(w))
                :: ZStack.leaf(ground(w))
                :: ZStack.leaf(scatter(w, false))
                :: ZStack.leaf(hero(w))
                :: ZStack.leaf(scatter(w, true))
                :: ZStack.leaf(foreground(w))
                :: ZStack.leaf(title(ctx, w)) :: Nil);
        (Layer.Scene, scene) :: (Layer.Prompt, quitPrompt(ctx, w)) :: Nil

    def colors(w: In): ThemeDoc.Rec = ThemeDoc.rec(w#theme)

    // ── ドット絵を置く（セルの格子に吸わせる） ──

    /// 1 セル（= scale px）の格子へ座標を丸める。滑らかな座標のまま貼ると、ドットの大きさがコマごとに揺れる。
    def snap(p: Vec2.Vec2): Vec2.Vec2 =
        let cell = Int32.toFloat64(World.spriteScale());
        { x = cell * Float64.floor(p#x / cell), y = cell * Float64.floor(p#y / cell) }

    /// 1 セルの大きさ（px）。anchor は最下段のセルなので、足元（下の辺）に合わせるには 1 セルぶん上げて置く。
    def cell(): Float64 = Int32.toFloat64(World.spriteScale())

    /// at は絵の anchor（sprite.json）のセルの左上。主人公と影は足元・丘と木は左下・草は左上。
    def drawSprite(w: In, name: String, frameName: String, at: Vec2.Vec2, flipped: Bool): List[Render.PlacedItem] =
        PxSprite.drawQuad(w#sprites, w#atlas, Res.atlasName(), name, frameName, snap(at), flipped, World.spriteScale(), 0)

    /// 揺れの clip（sway）の、seconds 秒目のコマの名前。clips が読めないときは f0。
    def swayFrame(w: In, name: String, seconds: Float64): String =
        PxSpriteDoc.clipFrameAt(w#sprites, name, "sway", seconds) |> Option.getWithDefault("f0")

    /// 空だけを塗る（地面より下は ground が覆う）。上は accent・地平線の近くは accentLight で、境が雲の形に流れる。
    /// 何がどう効くかは Doc の note と engine の `docs/shader-doc.md` を参照。
    def backdrop(w: In): Render.PlacedItem =
        Render.shaderFill(w#shader,
            { position = { x = 0.0, y = 0.0 },
              size = { x = World.width(), y = World.groundTop() + 8.0 } },
            w#t, 0)

    // ── 遠景（丘と木） ──

    /// 丘は後ろから大きさをずらして並べる。木は足元が地面の縁に埋まる位置に立てる（地面の草が足元を隠す）。
    def farLand(w: In): List[Render.PlacedItem] =
        let base = World.groundTop() + 4.0 - cell();
        let hill = (name, x) -> drawSprite(w, name, "f0", { x = x, y = base }, false);
        let tree = (name, x) -> drawSprite(w, name, "f0", { x = x, y = base + 8.0 }, false);
        List.flatten(
            hill("hillC", -30.0) :: hill("hillA", 40.0) :: hill("hillB", 120.0) :: hill("hillC", 170.0)
                :: hill("hillA", 270.0) :: hill("hillB", 330.0) :: hill("hillC", 380.0)
                :: tree("treeRound", 64.0) :: tree("treePine", 214.0) :: tree("treeRound", 346.0) :: tree("treePine", 436.0) :: Nil)

    // ── 地面 ──

    /// 草の縁（風で左右に揺れる。位相をずらして端から端へ波が渡る）と、その下の土。土は最も暗い色の 1 枚でなく、
    /// 草の縁の下の市松（絵の中）と小石・花（scatter）で質感を出す。
    def ground(w: In): List[Render.PlacedItem] =
        let grass = World.grassSize(w#sprites);
        let count = if (grass#x <= 0.0) 0 else Float64.tryToInt32(Float64.ceil(World.width() / grass#x)) |> Option.getWithDefault(0);
        let soil = { at = { x = 0.0, y = World.groundTop() + grass#y },
                     item = RawDraw.box({ x = World.width(), y = World.height() - World.groundTop() - grass#y }, colors(w)#accentDark, 0) };
        let blade = i -> {
            let x = Int32.toFloat64(i) * grass#x;
            drawSprite(w, "grass", swayFrame(w, "grass", w#t + x * 0.026), { x = x, y = World.groundTop() }, false)
        };
        soil :: List.flatten(List.map(blade, List.range(0, count)))

    /// 土に散らす小石と花。位置は番号だけから決める（巻き戻しても同じ絵）。花は個体ごとに位相をずらして揺れる。
    /// 足元の y が主人公より下（front）か上かで、積む層を分ける。
    def scatter(w: In, front: Bool): List[Render.PlacedItem] =
        let heroFoot = w#hero |> Option.map(p -> p#y + w#heroBox#y / 2.0) |> Option.getWithDefault(World.height() * 2.0);
        let grass = World.grassSize(w#sprites);
        Fx.derive(30, w#t, (_i, rand, t) -> {
            let x = rand(0) * (World.width() - grass#x);
            let y = World.groundTop() + grass#y * 2.0 + rand(1) * (World.height() - World.groundTop() - grass#y * 3.0);
            let isFlower = rand(2) > 0.55;
            let name = if (isFlower) "flower" else "pebble";
            let frameName = if (isFlower) swayFrame(w, "flower", t + rand(3) * 10.0) else "f0";
            if ((y > heroFoot) != front) Nil else drawSprite(w, name, frameName, { x = x, y = y }, false)
        }) |> List.flatten

    // ── 主人公 ──

    /// 主人公（ドット絵）。足元に影を敷いて地面に載せる。立ち・歩きのコマは sprite.json の clips が決める（World.heroClip）。
    def hero(w: In): List[Render.PlacedItem] =
        w#hero |> Option.map(p -> heroAt(p, w)) |> Option.getWithDefault(Nil)

    def heroAt(p: Vec2.Vec2, w: In): List[Render.PlacedItem] =
        let foot = { x = p#x, y = p#y + w#heroBox#y / 2.0 - cell() };
        let frameName = PxSpriteDoc.clipFrameAt(w#sprites, World.heroSprite(), w#heroClip, w#t) |> Option.getWithDefault("");
        let items = drawSprite(w, World.heroSprite(), frameName, foot, w#heroFlipped);
        if (List.isEmpty(items))
            // fail-open: スプライトが無い・読めないときは明るい面の四角。
            { at = { x = p#x - w#heroBox#x / 2.0, y = p#y - w#heroBox#y / 2.0 }, item = RawDraw.box(w#heroBox, colors(w)#accent, 0) } :: Nil
        else
            List.append(drawSprite(w, "shadow", "f0", { y = foot#y + cell() | foot }, false), items)

    /// 主人公より手前の草むら（画面の下の縁にだけ置く）。風で揺れる。
    def foreground(w: In): List[Render.PlacedItem] =
        Fx.derive(7, w#t, (i, rand, t) -> {
            let x = Int32.toFloat64(i) * 72.0 + rand(0) * 40.0;
            drawSprite(w, "tuft", swayFrame(w, "tuft", t + rand(1) * 10.0), { x = x, y = World.height() - 14.0 }, false)
        }) |> List.flatten

    // ── 表紙 ──

    /// 題と、始め方の案内（ゆっくり点滅する）。表紙以外では何も描かない。
    /// 字の下に最も暗い色の板を敷く（絵の上の字を読めるようにする）。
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

    // ── 画面の縁の枠（静的な層） ──

    /// 画面の四辺に敷く細い枠（最も暗い色）。動かないので App.withStaticLayer で 1 度だけ GPU に作り、毎フレームは組まない
    /// （作り直すのは鍵 staticKey が変わった時 = 色を変えた時だけ）。
    /// 静的な層は compose を通らないので、z は層の表から引く（Layer.Frame = 場面のどれよりも手前・窓より奥）。
    pub def frameBorder(theme: ThemeDoc.Doc): List[Render.PlacedItem] =
        let color = ThemeDoc.rec(theme)#bg;
        let z = SortingLayer.bottom(Layer.Frame);
        let edge = 3.0;
        let rect = (x, y, rw, rh) -> { at = { x = x, y = y }, item = RawDraw.box({ x = rw, y = rh }, color, z) };
        rect(0.0, 0.0, World.width(), edge)
            :: rect(0.0, World.height() - edge, World.width(), edge)
            :: rect(0.0, 0.0, edge, World.height())
            :: rect(World.width() - edge, 0.0, edge, World.height()) :: Nil

    /// 静的な層の鍵。枠の中身を決める入力（色）を 1 つの文字列にまとめる。
    pub def staticKey(theme: ThemeDoc.Doc): String =
        let c = ThemeDoc.rec(theme)#bg;
        "border:${c#r},${c#g},${c#b}"

    // ── 終了の確認の窓（Layer.Prompt） ──

    /// Esc か閉じるボタンで出る確認。窓と文言（アルファで場面を沈める幕は 4 色に混ざるので敷かない）。
    /// 窓の中を押すと QuitYes・外を押すと QuitNo（blocking が奥の当たりを塞ぐ）。
    def quitPrompt(ctx: App.ViewCtx, w: In): ZStack.Tree[Layer, World.Press] =
        if (not w#askingQuit) ZStack.leaf(Nil)
        else {
            let c = colors(w);
            let size = { x = World.width() * 0.6, y = 48.0 };
            let at = { x = (World.width() - size#x) / 2.0, y = (World.height() - size#y) / 2.0 };
            let window =
                { at = { x = at#x - 3.0, y = at#y - 3.0 }, item = RawDraw.box({ x = size#x + 6.0, y = size#y + 6.0 }, c#accent, 0) }
                    :: { at = at, item = RawDraw.box(size, c#bg, 1) }
                    :: TextDraw.centeredAt({ text = w#game#quitPrompt, atlas = ctx#atlas, size = 16.0,
                                             color = c#accentLight, z = 2,
                                             center = { x = World.width() / 2.0, y = World.height() / 2.0 } })
                    :: Nil;
            ZStack.blocking(Some(World.Press.QuitNo),
                ZStack.of(ZStack.leaf(window) :: ZStack.hit(World.Press.QuitYes, { position = at, size = size }) :: Nil))
        }
}
