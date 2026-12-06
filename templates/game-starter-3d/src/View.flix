// View — World から「(置き場所, 見せたい物) のリスト」への投影（純粋）。
//
// 画風は昼の低ポリ（面ごとに明るさをずらした多角形・太陽の影・空と霞）。色と太陽は LookDoc。画風の決め方は engine の `docs/art-ref/visual-dict.md`。
// 絵は 2 つに分かれる。3D の場面（frame。App.withPostStackParams の後がけを通る）と、その手前の HUD（hud。後がけを通らない）。
//   場面 … 空 → 地面と広場（段・坂・噴水・木・小物）→ 主人公（影つき）→ 霞              → 面に質感・層が分かれている・形が物として読める・時間が流れている（瞬き・歩き）
//   HUD  … 表紙の字（Layer.Hud）・遊んでいる間の操作の案内（Layer.Hud）・終了の確認の窓（Layer.Prompt）
// 押せる物の当たりは絵と同じ木に ZStack.hit で積む（hudLayers）。描く compose と押した物を選ぶ
// SortingLayer.pickFrom（Controls）が同じ木を読むので、当たりの表を別に書かない。
mod View {

    use fge::{App, Color, RawDraw, Render, Sway, SortingLayer, TextDraw, Vec2, Vec3, ZStack}
    use ZOrder.Layer

    /// HUD を描くのに要る値。部品は World でなくこれを読む（lint/rules.flix の view-no-world）。
    pub type alias In = { t = Float64, onTitle = Bool, game = GameDoc.Rec, askingQuit = Bool }

    /// World から場面に要る値だけを写す（View の中で World を読むのは入口の frame・hud とここだけ）。
    def sceneInOf(res: Res.Res, w: World.World): SceneView.In =
        { t = w#t, pov = World.povOf(res, w), look = LookDoc.rec(res#look), walk = Res.walkOf(res), level = res#level, hero = res#hero }

    pub def inputOf(res: Res.Res, w: World.World): In =
        { t = w#t, onTitle = World.isTitle(w), game = GameDoc.rec(res#game), askingQuit = World.isAskingQuit(w) }

    /// 3D の場面。
    pub def frame(_ctx: App.ViewCtx, res: Res.Res, w: World.World): List[Render.PlacedItem] =
        Render.scene3d(Vec2.zero(), SceneView.sceneOf(sceneInOf(res, w))) :: Nil

    /// HUD（後がけの手前）。
    pub def hud(ctx: App.ViewCtx, res: Res.Res, w: World.World): List[Render.PlacedItem] =
        SortingLayer.compose(ctx, hudLayers(ctx, inputOf(res, w)))

    /// 層ごとの木（絵と押せる物の当たり）。Controls.tapAt も同じ木から押した物を選ぶ。
    pub def hudLayers(ctx: App.ViewCtx, w: In): List[(Layer, ZStack.Tree[Layer, World.Press])] =
        (Layer.Hud, ZStack.leaf(List.append(title(ctx, w), controls(ctx, w)))) :: (Layer.Prompt, quitPrompt(ctx, w)) :: Nil

    def panelFill(): Color = Color.rgb(0.08, 0.17, 0.15)

    def panelEdge(): Color = Color.rgb(0.88, 0.97, 0.82)

    /// 窓 1 つ（縁の太さ 3 の 2 枚重ね）。
    def panel(at: Vec2.Vec2, size: Vec2.Vec2): List[Render.PlacedItem] =
        { at = { x = at#x - 3.0, y = at#y - 3.0 }, item = RawDraw.box({ x = size#x + 6.0, y = size#y + 6.0 }, panelEdge(), 0) }
            :: { at = at, item = RawDraw.box(size, panelFill(), 1) } :: Nil

    def text(ctx: App.ViewCtx, s: String, size: Float64, center: Vec2.Vec2): Render.PlacedItem =
        TextDraw.centeredAt({ text = s, atlas = ctx#atlas, size = size, color = panelEdge(), z = 3, center = center })

    // ── 表紙 ──

    /// 題と、始め方の案内（ゆっくり点滅する）。表紙以外では何も描かない。
    def title(ctx: App.ViewCtx, w: In): List[Render.PlacedItem] =
        if (not w#onTitle) Nil
        else {
            let size = { x = 260.0, y = 92.0 };
            let at = { x = (World.width() - size#x) / 2.0, y = World.height() * 0.1 };
            let hint = text(ctx, w#game#hint, 14.0, { x = World.width() / 2.0, y = at#y + 70.0 });
            let blink = Sway.wave(w#t, 0.0, 1.2) > -0.7;
            List.append(panel(at, size),
                text(ctx, w#game#title, 32.0, { x = World.width() / 2.0, y = at#y + 32.0 }) :: (if (blink) hint :: Nil else Nil))
        }

    // ── 遊んでいる間の案内 ──

    /// 画面の下の操作の案内（地面の上でも読めるよう暗い帯を敷く）。
    def controls(ctx: App.ViewCtx, w: In): List[Render.PlacedItem] =
        if (w#onTitle) Nil
        else { at = { x = 0.0, y = World.height() - 18.0 }, item = RawDraw.box({ x = World.width(), y = 18.0 }, panelFill(), 0) }
            :: text(ctx, w#game#controls, 12.0, { x = World.width() / 2.0, y = World.height() - 9.0 }) :: Nil

    // ── 終了の確認の窓（Layer.Prompt） ──

    /// Esc か閉じるボタンで出る確認。窓の中を押すと QuitYes・外を押すと QuitNo（blocking が奥の当たりを塞ぐ）。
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
