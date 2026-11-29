// App.Internal.RecFields — App.Rec の欄に置く関数と大きな record を包む enum と、中を取り出す def。ゲームからは呼ばない。
// WhyNot: 関数の型のまま Rec に並べない — ViewCtx・Frame の欄が Rec の型の木に何度も展開され、Rec を通す def の型検査と Monomorph が重くなる。
pub mod App.Internal.RecFields {
    /// App.Rec の欄に置く View の関数（view・hudView・letterboxView・parallaxLayers）。中の関数は viewFnOf で取り出す。
    pub enum ViewFn[w: Type, ef: Eff]((App.ViewCtx, w) -> List[Render.PlacedItem] \ ef)

    pub def viewFnOf(f: ViewFn[w, ef]): (App.ViewCtx, w) -> List[Render.PlacedItem] \ ef = match f { case ViewFn.ViewFn(g) => g }

    /// App.Rec の postStack の欄（withPostStack）。包む理由は ViewFn と同じ。
    pub enum PostStackFn[w: Type, ef: Eff](App.Internal.Paint.PostInput[w] -> App.Internal.Paint.FramePlan \ ef)

    pub def postStackFnOf(f: PostStackFn[w, ef]): App.Internal.Paint.PostInput[w] -> App.Internal.Paint.FramePlan \ ef = match f { case PostStackFn.PostStackFn(g) => g }

    /// App.Rec の preload3d の欄（withPreload3d）。包む理由は ViewFn と同じ。
    pub enum Preload3dOf[w](App.Preload3d[w])

    pub def preload3dPlanOf(p: Preload3dOf[w]): App.Preload3d[w] = match p { case Preload3dOf.Preload3dOf(plan) => plan }

    /// App.Rec の updateSystems の欄（addSystem）。包む理由は ViewFn と同じ（App.Frame の欄が展開される）。中は updateSystemsOf で取り出す。
    pub enum SystemsOf[w: Type, ef: Eff](List[(App.Frame, w) -> w \ ef])

    pub def updateSystemsOf(r: App.Rec[w, ef]): List[(App.Frame, w) -> w \ ef] = match r#updateSystems { case SystemsOf.SystemsOf(l) => l }

    /// App.Rec の quit の欄（quitWhen）。包む理由は SystemsOf と同じ。
    pub enum QuitFn[w: Type, ef: Eff]((App.Frame, w) -> Bool \ ef)

    pub def quitOf(r: App.Rec[w, ef]): (App.Frame, w) -> Bool \ ef = match r#quit { case QuitFn.QuitFn(f) => f }

    /// App.Rec の flow の欄（withFlow）。包む理由は ViewFn と同じ。
    pub enum FlowOf[w](Flow.Table[w])

    pub def flowOf(r: App.Rec[w, ef]): Flow.Table[w] = match r#flow { case FlowOf.FlowOf(t) => t }

    /// App.Rec の debugView の欄（withDebugView）。包む理由は ViewFn と同じ。
    pub enum DebugViewFn[w: Type, ef: Eff]((String, w -> (List[GameEngine.Drawable], List[GameEngine.TileMapRenderCmd], List[GameEngine.PolygonRenderCmd]) \ ef))

    pub def debugViewOf(r: App.Rec[w, ef]): Option[(String, w -> (List[GameEngine.Drawable], List[GameEngine.TileMapRenderCmd], List[GameEngine.PolygonRenderCmd]) \ ef)] =
        Option.map(match DebugViewFn.DebugViewFn(v) -> v, r#debugView)

    /// App.Rec の mixer の欄（withMixer）。包む理由は ViewFn と同じ。
    pub enum MixerFn[w: Type, ef: Eff](w -> AudioMixer.Mixer \ ef)

    pub def mixerOf(r: App.Rec[w, ef]): Option[w -> AudioMixer.Mixer \ ef] = Option.map(match MixerFn.MixerFn(f) -> f, r#mixer)

    /// App.Rec の annotationContext の欄（withAnnotationContext）。包む理由は ViewFn と同じ。
    pub enum AnnotationFn[w: Type, ef: Eff](w -> Annotate.Table \ ef)

    pub def annotationContextOf(r: App.Rec[w, ef]): Option[w -> Annotate.Table \ ef] = Option.map(match AnnotationFn.AnnotationFn(f) -> f, r#annotationContext)
}
