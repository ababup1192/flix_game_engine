// WhyNot: この色や形を真似しない。画風はゲームごとに決める（engine の docs/art-ref/visual-dict.md）。
// WhyNot: 字や窓を frame に入れない。frame は後がけ（App.withPostStack）を通るので、HUD は hud に分ける。
// WhyNot: 押せる物の当たりの表を別に書かない。描く compose と押した物を選ぶ SortingLayer.pickFrom（Controls）が同じ木（hudLayers）を読む。
mod View {

    use fge::{App, Color, NamedItems, RawDraw, Render, Sway, SortingLayer, TextDraw, Vec2, Vec3, ZStack}
    use ZOrder.Layer

    // WhyNot: 部品から World を読まない（lint/rules.flix の view-no-world）。読むのはこの In だけ。
    pub type alias In = { t = Float64, onTitle = Bool, game = GameDoc.Rec, askingQuit = Bool }

    pub def sceneInOf(res: Res.Res, w: World.World): SceneView.In =
        { t = w#t, pov = World.povOf(res, w), look = LookDoc.rec(res#look), walk = Res.walkOf(res), level = res#level, hero = res#hero }

    pub def inputOf(res: Res.Res, w: World.World): In =
        { t = w#t, onTitle = World.isTitle(w), game = GameDoc.rec(res#game), askingQuit = World.isAskingQuit(w) }

    /// 3D の場面。
    pub def frame(_ctx: App.ViewCtx, res: Res.Res, w: World.World): List[Render.PlacedItem] =
        Render.scene3d(Vec2.zero(), SceneView.sceneOf(sceneInOf(res, w))) :: Nil

    /// HUD（後がけの手前）。
    pub def hud(ctx: App.ViewCtx, res: Res.Res, w: World.World): List[Render.PlacedItem] =
        SortingLayer.compose(ctx, hudLayers(ctx, inputOf(res, w)))

    pub def hudLayers(ctx: App.ViewCtx, w: In): List[(Layer, ZStack.Tree[Layer, World.Press])] =
        (Layer.Hud, ZStack.leaf(NamedItems.itemsOf(hudParts(ctx, w)))) :: (Layer.Prompt, quitPrompt(ctx, w)) :: Nil

    /// HUD に名前を付けた列（カタログの枠を測る）。HUD に描く物を足したら、hudParts かここに足す。
    pub def groups(ctx: App.ViewCtx, w: In): List[NamedItems.Group] =
        hudParts(ctx, w) ::: NamedItems.named(ScreenPart.Kind.QuitPrompt, SortingLayer.compose(ctx, (Layer.Prompt, quitPrompt(ctx, w)) :: Nil)) :: Nil

    def hudParts(ctx: App.ViewCtx, w: In): List[NamedItems.Group] =
        NamedItems.named(ScreenPart.Kind.Title, title(ctx, w)) :: NamedItems.named(ScreenPart.Kind.Controls, controls(ctx, w)) :: Nil

    def panelFill(): Color = Color.rgb(0.08, 0.17, 0.15)

    def panelEdge(): Color = Color.rgb(0.88, 0.97, 0.82)

    def panel(at: Vec2.Vec2, size: Vec2.Vec2): List[Render.PlacedItem] =
        { at = { x = at#x - 3.0, y = at#y - 3.0 }, item = RawDraw.box({ x = size#x + 6.0, y = size#y + 6.0 }, panelEdge(), 0) }
            :: { at = at, item = RawDraw.box(size, panelFill(), 1) } :: Nil

    def text(ctx: App.ViewCtx, s: String, size: Float64, center: Vec2.Vec2): Render.PlacedItem =
        TextDraw.centeredAt({ text = s, atlas = ctx#atlas, size = size, color = panelEdge(), z = 3, center = center })

    def title(ctx: App.ViewCtx, w: In): List[Render.PlacedItem] =
        if (not w#onTitle) Nil
        else {
            let size = { x = 260.0, y = 92.0 };
            let at = { x = (World.width() - size#x) / 2.0, y = World.height() * 0.1 };
            // 翻訳や長い題名でも、左右に12pxずつ空けて実際の字幅で収める。
            let fit = (label: String, preferred: Float64) -> {
                let width = TextDraw.width(label, ctx#atlas, preferred);
                let available = size#x - 24.0;
                if (width > available) preferred * available / width else preferred
            };
            let hint = text(ctx, w#game#hint, fit(w#game#hint, 14.0), { x = World.width() / 2.0, y = at#y + 70.0 });
            let blink = Sway.wave(w#t, 0.0, 1.2) > -0.7;
            List.append(panel(at, size),
                text(ctx, w#game#title, fit(w#game#title, 32.0), { x = World.width() / 2.0, y = at#y + 32.0 }) :: (if (blink) hint :: Nil else Nil))
        }

    // WhyNot: 字を地面の上へ直に置かない。暗い帯を敷いて読めるようにする。
    def controls(ctx: App.ViewCtx, w: In): List[Render.PlacedItem] =
        if (w#onTitle) Nil
        else { at = { x = 0.0, y = World.height() - 18.0 }, item = RawDraw.box({ x = World.width(), y = 18.0 }, panelFill(), 0) }
            :: text(ctx, w#game#controls, 12.0, { x = World.width() / 2.0, y = World.height() - 9.0 }) :: Nil

    def quitPrompt(ctx: App.ViewCtx, w: In): ZStack.Tree[Layer, World.Press] =
        if (not w#askingQuit) ZStack.leaf(Nil)
        else {
            let size = { x = World.width() * 0.6, y = 48.0 };
            let at = { x = (World.width() - size#x) / 2.0, y = (World.height() - size#y) / 2.0 };
            let window = panel(at, size) ::: text(ctx, w#game#quitPrompt, 16.0, { x = World.width() / 2.0, y = World.height() / 2.0 }) :: Nil;
            ZStack.blocking(Some(World.Press.QuitNo),
                ZStack.of(ZStack.leaf(window) :: ZStack.hit(World.Press.QuitYes, { position = at, size = size }) :: Nil))
        }
}
