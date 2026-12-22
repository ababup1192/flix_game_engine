// WhyNot: 2D の描き手に 3D の描き手の名前を書かせない — 3D を持たない入口（ブラウザ）から 3D の GL の呼び出しへ静的に届かせないため。
mod Scene3dRenderer {

    /// 3D の場面を描くインターフェース。1 コマの使い方: 溜めた場面を 2D の並びを描き始める前に prepare へ渡す（Design の解像度の場面と
    /// 影の地図はここで描き終える）。返った Prepared を 2D の z の並びへ番号で混ぜ、その位置で draw(vp, 番号) を呼ぶ。
    /// 画面のコマを描き終えたら endFrame を 1 回。
    /// prepare の引数 = (画面のコマの世代, 2D の絵の登録を名前で引く関数, 描き終えた後に戻す描き先, 積んだ順の場面)。
    /// endFrame の引数 = 世代。takeCounts = 前に呼んでからの 3D の数を返して 0 に戻す。
    /// setDiagnostics = 診断を集めているかを渡す（偽の間は、診断を読む人のためだけの集計を止める。起動と設定の切り替えで呼ぶ）。
    /// readsTexture(isName, scenes) = 場面のどれかのビルボードが、名前が isName に当たる絵を貼るか（材質の Tex は数えない。Pass が自分の前のコマの写しを読むかを決める）。
    /// preload の引数 = (世代, 2D の絵の登録を名前で引く関数, 先に上げる物の宣言)。その場で上げ（前と同じ key なら上げ直さない）、集まりの作りかけを進めて
    /// 進み具合を返す。コマの描き始めの前に呼ぶ。
    /// 置き場と世代を持つので、1 つの値は 1 つの RenderPaint にだけ渡す（Render3d.GlRenderer.makeRenderer を RenderPaint ごとに呼ぶ）。
    pub type alias Renderer = {
        prepare = (Int64, String -> Option[RegisteredTexture] \ IO, Dest, List[Scene3d.RenderCmd]) -> Prepared \ IO,
        endFrame = Int64 -> Unit \ IO,
        takeCounts = Unit -> FrameDiagnostics.Scene3dCounts \ IO,
        setDiagnostics = Bool -> Unit \ IO,
        readsTexture = (String -> Bool, List[Scene3d.RenderCmd]) -> Bool,
        preload = (Int64, String -> Option[RegisteredTexture] \ IO, Scene3d.PreloadCmd) -> Scene3d.PreloadProgress \ IO,
        preloadWithin = (Int64, String -> Option[RegisteredTexture] \ IO, Scene3d.PreloadCmd, Int32) -> Scene3d.PreloadProgress \ IO
    }

    /// そのコマ（か Pass）に準備した場面の並び。zIndexes の i 番目 = 番号 i の場面の z。
    /// draw(vp, i) = 番号 i の場面を 2D の並びの中で描く。描き終えたら viewport を vp へ、scissor を切り、blend を Normal へ戻す。
    pub type alias Prepared = { zIndexes = Vector[Int32], draw = (Viewport, Int32) -> Unit \ IO }

    /// 描き先の中の design 領域（GL の左下原点の画素）と、design px → 画素の倍率。
    pub type alias Viewport = { x = Int32, y = Int32, width = Int32, height = Int32, scaleX = Float64, scaleY = Float64 }

    /// 3D の場面を描く描き先。framebuffer = 描き終えた後に戻す FBO（今開いているレンダーターゲットの描く FBO か画面）・
    /// format = その形式・samples = その標本の数（1 なら MSAA なし）・measure(name, f) = f の GPU の時間を区間 name として測る（診断を集めていない間は f だけ呼ぶ）。
    pub type alias Dest = { framebuffer = Int32, format = RenderTarget.Format, samples = Int32, measure = (String, Unit -> Unit \ IO) -> Unit \ IO }

    /// 2D の絵の登録にある絵（ビルボードと 3D の材質が貼る）。renderTarget = レンダーターゲットの絵（中身が毎コマ替わりうる。写しを作らずに直に読み、影の控えに入れない）・
    /// flipped = 行 0 が下に入っている絵（GL のレンダーターゲットだけ。WebGPU は行 0 が上）で、v を上下反転して読む。
    /// version = 中身の版（実行中に画素を差し替えた絵は字が変わる。3D の材質が mip を作り直す合図）。
    pub type alias RegisteredTexture = { texId = Int32, width = Float64, height = Float64, renderTarget = Bool, flipped = Bool, version = String }

    /// 何も描かない描き手。積んだ場面は捨てる。
    pub def none(): Renderer =
        { prepare = (_, _, _, _) -> checked_ecast(noScenes()),
          endFrame = _ -> checked_ecast(()),
          takeCounts = () -> checked_ecast(FrameDiagnostics.emptyScene3dCounts()),
          setDiagnostics = _ -> checked_ecast(()),
          readsTexture = (_, _) -> false,
          preload = (_, _, _) -> checked_ecast(Scene3d.noPreload()),
          preloadWithin = (_, _, _, _) -> checked_ecast(Scene3d.noPreload()) }

    /// renderer の、先に上げる物の宣言を捨てる版。
    pub def withoutPreload(renderer: Renderer): Renderer =
        { preload = none()#preload, preloadWithin = none()#preloadWithin | renderer }

    /// 場面の無い並び。
    pub def noScenes(): Prepared = { zIndexes = Vector.empty(), draw = (_, _) -> checked_ecast(()) }
}
