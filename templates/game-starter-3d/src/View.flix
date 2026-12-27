// WhyNot: この色や形を真似しない。画風はゲームごとに決める（engine の docs/art-ref/visual-dict.md）。
// WhyNot: 字や窓を frame に入れない。frame は後がけ（App.withPostStack）を通るので、画面の UI は MenuView に分ける。
mod View {

    use fge::{App, Render, Vec2}

    pub def sceneInOf(res: Res.Res, w: World.World): SceneView.In =
        { t = w#t, pov = World.povOf(res, w), look = LookDoc.rec(res#look), walk = Res.walkOf(res), level = res#level, hero = res#hero }

    /// 3D の場面。
    pub def frame(_ctx: App.ViewCtx, res: Res.Res, w: World.World): List[Render.PlacedItem] =
        Render.scene3d(Vec2.zero(), SceneView.sceneOf(sceneInOf(res, w))) :: Nil
}
