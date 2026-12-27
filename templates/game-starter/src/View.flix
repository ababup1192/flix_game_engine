mod View {

    use fge::{
        App, Fx, NamedItems, PxSprite, PxSpriteAtlas, PxSpriteDoc, RawDraw, Render, ShaderDoc,
        SortingLayer, Sway, TextDraw, Vec2, ZStack
    }
    use ZOrder.Layer

    use SceneInput.In

    pub def inputOf(w: World.World): In =
        { t = w#t, screen = w#screen, askingQuit = World.isAskingQuit(w) }

    pub def frame(ctx: App.ViewCtx, res: Res.Res, w: World.World): List[Render.PlacedItem] =
        SortingLayer.compose(ctx, layers(ctx, res, inputOf(w)))

    /// 場面の部品（奥から手前の順）。1 つ = (名前, 描く物と押す所)。作品の描画に差し替えるのはここだけ。
    // WhyNot: 描く列とカタログの名前の列を別に持たない。片方だけ直した時に、カタログが古い絵の数を数え続ける。
    def sceneParts(ctx: App.ViewCtx, res: Res.Res, w: In): List[(List[Render.PlacedItem] -> NamedItems.Group, ZStack.Tree[Layer, World.Press])] =
        StarterPreview.parts(ctx, res, w)

    /// 表示とクリック判定で同じ層を使う。
    pub def layers(ctx: App.ViewCtx, res: Res.Res, w: In): List[(Layer, ZStack.Tree[Layer, World.Press])] =
        (Layer.Scene, ZStack.of(List.map(snd, sceneParts(ctx, res, w)))) :: (Layer.Prompt, quitPrompt(ctx, res, w)) :: Nil

    /// 画面に描く物に名前を付けた列（カタログの枠を測る）。layers に層を足したら、ここにも足す。
    // WhyNot: frameBorder を入れない。1 度だけ作る層は、カタログが数える描画物に入らない。
    pub def groups(ctx: App.ViewCtx, res: Res.Res, w: In): List[NamedItems.Group] =
        let drawn = (layer, tree) -> SortingLayer.compose(ctx, (layer, tree) :: Nil);
        List.map(match (name, tree) -> name(drawn(Layer.Scene, tree)), sceneParts(ctx, res, w))
            ::: NamedItems.named(ScreenPart.Kind.QuitPrompt, drawn(Layer.Prompt, quitPrompt(ctx, res, w))) :: Nil

    // WhyNot: z を数で書かない。静的な層は compose を通らないので、層の表（Layer.Frame）から引く。
    pub def frameBorder(theme: ThemeDoc.Doc): List[Render.PlacedItem] =
        let color = ThemeDoc.rec(theme)#bg;
        let z = SortingLayer.bottom(Layer.Frame);
        let edge = 3.0;
        let rect = (x, y, rw, rh) -> { at = { x = x, y = y }, item = RawDraw.box({ x = rw, y = rh }, color, z) };
        rect(0.0, 0.0, World.width(), edge)
            :: rect(0.0, World.height() - edge, World.width(), edge)
            :: rect(0.0, 0.0, edge, World.height())
            :: rect(World.width() - edge, 0.0, edge, World.height()) :: Nil

    pub def staticKey(theme: ThemeDoc.Doc): String =
        let c = ThemeDoc.rec(theme)#bg;
        "border:${c#r},${c#g},${c#b}"

    def quitPrompt(ctx: App.ViewCtx, res: Res.Res, w: In): ZStack.Tree[Layer, World.Press] =
        if (not w#askingQuit) ZStack.leaf(Nil)
        else {
            let c = ThemeDoc.rec(res#theme);
            let size = { x = World.width() * 0.6, y = 48.0 };
            let at = { x = (World.width() - size#x) / 2.0, y = (World.height() - size#y) / 2.0 };
            let window =
                { at = { x = at#x - 3.0, y = at#y - 3.0 }, item = RawDraw.box({ x = size#x + 6.0, y = size#y + 6.0 }, c#accent, 0) }
                    :: { at = at, item = RawDraw.box(size, c#bg, 1) }
                    :: TextDraw.centeredAt({ text = GameDoc.rec(res#game)#quitPrompt, atlas = ctx#atlas, size = 16.0,
                                             color = c#accentLight, z = 2,
                                             center = { x = World.width() / 2.0, y = World.height() / 2.0 } })
                    :: Nil;
            ZStack.blocking(Some(World.Press.QuitNo),
                ZStack.of(ZStack.leaf(window) :: ZStack.hit(World.Press.QuitYes, { position = at, size = size }) :: Nil))
        }
}
