// View — World から「(置き場所, 見せたい物) のリスト」への投影（純粋）。
//
// ここの見た目は数ある画風の 1 つでしかない。真似してほしいのは「層に分けて、各層に役割を持たせる」組み方の方で、
// 色や効果ではない（画風の決め方は engine の `docs/art-ref/visual-dict.md`）。
//
// 重なりは根の SortingLayer.compose が決める（層の表は ZOrder）。場面（Layer.Scene）の中は
// ZStack.of に積んだ順（奥から手前）で、z の数は書かない。積んだ部品と、それが受け持つ性質:
//   backdrop … 背景（宣言シェーダーの面）        → 面に階調と質感・時間が流れる
//   halo     … 主人公のまわりの背景を沈める      → 主役が背景から分離
//   hero     … 主人公（ドット絵 + PxShade の仕上げ）→ 主役が背景から分離・時間が流れる
//   dust     … 舞う塵                            → 時間が流れる
//   title    … 表紙の字
// 画面の縁の枠（frameBorder）は動かないので App.withStaticLayer で 1 度だけ GPU に作る（Game）。
// 押せる物の当たりは絵と同じ木に ZStack.hit で積む（layers）。描く compose と押した物を選ぶ
// SortingLayer.pickFrom（Controls）が同じ木を読むので、当たりの表を別に書かない。
mod View {

    use fge::{
        App, Color, DrawCmd, Fx, Num, PxSprite, PxSpriteAtlas, PxSpriteDoc, RawDraw, Render, ShaderDoc,
        SortingLayer, Sway, TextDraw, Vec2, ZStack
    }
    use ZOrder.Layer

    /// 描くのに要る値。部品は World でなくこれを読む（lint/rules.flix の view-no-world）。
    pub type alias In = {
        t = Float64,
        // 主人公の中心（出ていない画面では None。halo と hero は何も描かない）。
        hero = Option[Vec2.Vec2],
        titling = Bool,
        shader = ShaderDoc.Spec,
        theme = ThemeDoc.Doc,
        sprites = PxSpriteDoc.Doc,
        atlas = PxSpriteAtlas.Baked,
        heroBox = Vec2.Vec2,
        askingQuit = Bool
    }

    /// 描く元と World から描くのに要る値だけを写す（View の中で World を読むのは入口の frame とここだけ）。
    pub def inputOf(res: Res.Res, w: World.World): In =
        { t = w#t, hero = World.heroAt(w), titling = World.isTitle(w), shader = res#shader, theme = res#theme,
          sprites = res#sprites, atlas = res#atlas, heroBox = World.heroBox(res), askingQuit = World.isAskingQuit(w) }

    pub def frame(ctx: App.ViewCtx, res: Res.Res, w: World.World): List[Render.PlacedItem] =
        SortingLayer.compose(ctx, layers(ctx, inputOf(res, w)))

    /// 層ごとの木（絵と押せる物の当たり）。Controls.tapAt も同じ木から押した物を選ぶ。
    pub def layers(ctx: App.ViewCtx, w: In): List[(Layer, ZStack.Tree[Layer, World.Press])] =
        let scene = ZStack.of(
            ZStack.leaf(backdrop(w) :: Nil)
                :: ZStack.leaf(halo(w))
                :: ZStack.leaf(hero(w))
                :: ZStack.leaf(dust(w))
                :: ZStack.leaf(title(ctx, w)) :: Nil);
        (Layer.Scene, scene) :: (Layer.Prompt, quitPrompt(ctx, w)) :: Nil

    /// 表紙に出す題。
    pub def titleText(): String = "My Game"

    def hintText(): String = "Press Enter or tap"

    def quitPromptText(): String = "Quit?  Enter: yes  /  Esc: no"

    // ── 背景（宣言シェーダーの面） ──

    /// 画素ごとの計算で塗る面。単色の box の代わりで、上下の色の移り変わりに雲のムラが混ざり、ゆっくり流れる。
    /// 何がどう効くかは Doc の note と engine の `docs/shader-doc.md` を参照。
    def backdrop(w: In): Render.PlacedItem =
        Render.shaderFill(w#shader,
            { position = { x = 0.0, y = 0.0 },
              size = { x = World.width(), y = World.height() } },
            w#t, 0)

    // ── 主人公 ──

    /// 主役の後ろだけ背景を乗算で暗く落とす。主役そのものを明るくするより、周りを沈めたほうが背景の絵を殺さずに輪郭が立つ。
    /// 色は黒でなく寒色へ近づけた暗い色にする（黒で沈めると絵が濁る）。
    def halo(w: In): List[Render.PlacedItem] =
        let color = Color.cool(Color.darken(ThemeDoc.rec(w#theme)#bg, 0.3), 0.1);
        w#hero |> Option.map(p -> Render.glowAt(p, w#heroBox#x * 1.7, color,
            { alpha = 0.45, blend = DrawCmd.BlendMode.Multiply }, 0))
            |> Option.getWithDefault(Nil)

    /// 主人公（ドット絵）。立ち止まっていても少し上下する — 画面を完全に静止させないため。
    /// 絵は差し色 1 色で平らに塗ってあり、ふち光と影は Res が読み込み時に PxShade で乗せている。
    /// 作るアトラスから 1 コマ = 1 クアッドで貼る（作る所と、なぜ作るかは Res.bakedOf）。
    def hero(w: In): List[Render.PlacedItem] =
        w#hero |> Option.map(p -> heroAt(p, w)) |> Option.getWithDefault(Nil)

    def heroAt(p: Vec2.Vec2, w: In): List[Render.PlacedItem] =
        let bob = Sway.wave(w#t, 0.0, 1.7) * 1.5;
        let topLeft = { x = p#x - w#heroBox#x / 2.0, y = p#y - w#heroBox#y / 2.0 + bob };
        let items = PxSprite.drawQuad(w#sprites, w#atlas, Res.atlasName(), "hero", "idle", topLeft, false, World.spriteScale(), 0);
        if (List.isEmpty(items))
            // fail-open: スプライトが無い・読めないときは差し色の四角。
            { at = topLeft, item = RawDraw.box(w#heroBox, ThemeDoc.rec(w#theme)#accent, 0) } :: Nil
        else
            items

    // ── 舞う塵 ──

    /// 粒はどこにも保存せず、番号と時刻だけから計算する（巻き戻しても同じ絵）。
    /// 数や速さを Doc から調整したくなったら fx.json（FxDoc）へ移す。
    def dust(w: In): List[Render.PlacedItem] =
        let color = ThemeDoc.lighten(ThemeDoc.rec(w#theme)#accent, 0.6);
        Fx.derive(22, w#t, (_i, rand, t) -> {
            let speed = 5.0 + rand(1) * 12.0;
            let x = Num.wrapTo(World.width(), rand(0) * World.width() + t * speed);
            let y = rand(2) * World.height() + Sway.wave(t, rand(3), 0.35) * 7.0;
            RawDraw.circleAt({ x = x, y = y }, 0.8 + rand(4) * 1.3, color, 0)
                |> Render.overItem(Render.fade(0.20 + rand(5) * 0.30))
        })

    // ── 表紙 ──

    /// 題と、始め方の案内（ゆっくり明滅する）。表紙以外では何も描かない。
    def title(ctx: App.ViewCtx, w: In): List[Render.PlacedItem] =
        if (not w#titling) Nil
        else {
            let accent = ThemeDoc.rec(w#theme)#accent;
            let center = y -> { x = World.width() / 2.0, y = World.height() * y };
            let hint = TextDraw.centeredAt({ text = hintText(), atlas = ctx#atlas, size = 14.0,
                                             color = ThemeDoc.lighten(accent, 0.6), z = 1, center = center(0.65) })
                |> Render.overItem(Render.fade(0.7 + 0.3 * Sway.wave(w#t, 0.0, 1.2)));
            TextDraw.centeredAt({ text = titleText(), atlas = ctx#atlas, size = 32.0, color = accent, z = 1, center = center(0.4) })
                :: hint :: Nil
        }

    // ── 画面の縁の枠（静的な層） ──

    /// 画面の四辺に敷く細い枠。動かないので App.withStaticLayer で 1 度だけ GPU に作り、毎フレームは組まない
    /// （作り直すのは鍵 staticKey が変わった時 = 色を変えた時だけ）。
    /// 静的な層は compose を通らないので、z は層の表から引く（Layer.Frame = 場面のどれよりも手前・窓より奥）。
    pub def frameBorder(theme: ThemeDoc.Doc): List[Render.PlacedItem] =
        let color = Color.darken(ThemeDoc.rec(theme)#bg, 0.4);
        let z = SortingLayer.bottom(Layer.Frame);
        let edge = 3.0;
        let rect = (x, y, rw, rh) -> { at = Vec2.zero(), item = RawDraw.polygon(
            { x = x, y = y } :: { x = x + rw, y = y } :: { x = x + rw, y = y + rh } :: { x = x, y = y + rh } :: Nil, color, z) };
        rect(0.0, 0.0, World.width(), edge)
            :: rect(0.0, World.height() - edge, World.width(), edge)
            :: rect(0.0, 0.0, edge, World.height())
            :: rect(World.width() - edge, 0.0, edge, World.height()) :: Nil

    /// 静的な層の鍵。枠の中身を決める入力（色）を 1 つの文字列にまとめる。
    pub def staticKey(theme: ThemeDoc.Doc): String =
        let c = ThemeDoc.rec(theme)#bg;
        "border:${c#r},${c#g},${c#b}"

    // ── 終了の確認の窓（Layer.Prompt） ──

    /// Esc か閉じるボタンで出る確認。場面を薄く沈める幕・窓・文言。
    /// 窓の中を押すと QuitYes・外を押すと QuitNo（blocking が奥の当たりを塞ぐ）。
    def quitPrompt(ctx: App.ViewCtx, w: In): ZStack.Tree[Layer, World.Press] =
        if (not w#askingQuit) ZStack.leaf(Nil)
        else {
            let theme = ThemeDoc.rec(w#theme);
            let size = { x = World.width() * 0.6, y = 48.0 };
            let at = { x = (World.width() - size#x) / 2.0, y = (World.height() - size#y) / 2.0 };
            let window =
                { at = Vec2.zero(), item = RawDraw.box({ x = World.width(), y = World.height() }, theme#bg, 0)
                                             |> Render.fade(0.6) }
                    :: { at = at, item = RawDraw.box(size, Color.darken(theme#bg, 0.2), 1) }
                    :: TextDraw.centeredAt({ text = quitPromptText(), atlas = ctx#atlas, size = 16.0,
                                             color = theme#accent, z = 2,
                                             center = { x = World.width() / 2.0, y = World.height() / 2.0 } })
                    :: Nil;
            ZStack.blocking(Some(World.Press.QuitNo),
                ZStack.of(ZStack.leaf(window) :: ZStack.hit(World.Press.QuitYes, { position = at, size = size }) :: Nil))
        }
}
