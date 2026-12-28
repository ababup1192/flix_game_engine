<!-- engine v0.153.0 / 生成: 2026-12-28 -->
<!-- 生成物: bin/fge api-digest が作る。手で編集しない（make api-digest で作り直す） -->

# API ダイジェスト — engine_full

`engine_full/src/full` 配下の `pub def` / `pub enum` / `pub type alias` の一覧。索引は [api-digest.md](../api-digest.md)。

## CaptureSize — `engine_full/src/full/ShotOut.flix`
- `pub def scale(raw: String, w: Int32, h: Int32, fallback: Int32): Int32`

## CatalogOut — `engine_full/src/full/CatalogOut.flix`
- 書き先。bin/fge catalog と同じ字。
  `pub def path(): String`
- 項目の絵の置き場。名前は JSON の pictures の file。動く説明はフォルダに 000.png から並べる。
  `pub def picturesDir(): String`
- 一覧と絵を書く入口。groups は view が描く物と同じ、名前つきの列（まだ名前を付けていないゲームは (_, _) -> Nil）。
  `pub def write(book: GameCatalog.Book[w], groups: (App.ViewCtx, w) -> List[NamedItems.Group], app: App.App[w, {}]): Unit \ IO`
- measureAll の、project.json と字のファイルを読んだ後。組めない場面が 1 つでもあれば、その全部の理由を返す。
  `pub def measureShots(book: GameCatalog.Book[w], groups: (App.ViewCtx, w) -> List[NamedItems.Group], app: App.App[w, {}], design: Vec2.Vec2, ctx: App.ViewCtx, sizeOf: String -> Option[GameEngine.TextureInfo]): Result[List[String], List[GameCatalog.Measured]] \ IO`
- 絵の地の色。
  `pub def backColor(): Color`
- ゲームの画面と UI を外し、draw だけを描く app。
  `pub def drawingApp(size: Vec2.Vec2, draw: App.ViewCtx -> List[Render.PlacedItem], app: App.App[w, {}]): App.App[w, {}]`
- 動く説明のコマの World。
  `pub def framesOf(design: Vec2.Vec2, app: App.App[w, {}], clip: GameCatalog.Clip[w]): Result[String, List[w]] \ IO`

## CatalogOut.ModelShot — `engine_full/src/full/CatalogOut/ModelShot.flix`
- 絵の一辺（px）。
  `pub def size(): Int32`
- `pub def farCamera(): Camera3d.Camera3d`
- node とその子孫だけを、全体が入る距離から斜めに見た場面。形が 1 つも無ければ None。
  `pub def sceneOf(node: String, model: Model3d.Model3d): Option[Scene3d.Scene3dCmd]`
- コードで作った立体の場面。形が 1 つも無ければ None。
  `pub def sceneOfParts(m: GameCatalog.ModelParts): Option[Scene3d.Scene3dCmd]`

## FrameStream — `engine_full/src/full/FrameStream.flix`
- idle = 空いている置き場・pending = 写している途中の (置き場, 同じコマを書く回数)（古い順）・free = 書き終わって空いた入れ物・
  `pub type alias Stream = { idle = List[GlOffscreen.Readback], pending = List[(GlOffscreen.Readback, Int32)], outs = List[OutputStream], free = ArrayBlockingQueue[ByteBuffer], writer = ExecutorService, failure = AtomicReference[Throwable] }`
- 同時に写す数（置き場の数）。
  `pub def slotCount(): Int32`
- slots = 読み戻しの置き場（1 つ以上）・bytes = 1 コマのバイト数・outs = 同じ画素を流す先（close で閉じる）。
  `pub def open(slots: List[GlOffscreen.Readback], bytes: Int32, outs: List[OutputStream]): Stream \ IO`
- 最後に描いたコマを times 回ぶん送る。書き込みが失敗していれば、その例外を投げる。
  `pub def push(times: Int32, stream: Stream): Stream \ IO`
- 残りを全部書いて流し先を閉じる。書き込みが失敗していれば、その例外を投げる。
  `pub def close(stream: Stream): Unit \ IO`
- 途中で止める（描く仕事が例外で抜けた時）。流し先は閉じない。
  `pub def abort(stream: Stream): Unit \ IO`

## GpuShot — `engine_full/src/full/GpuShot.flix`
- 塗る物の選び方（環境変数 FGE_GPU）。Auto = GPU を試し、駄目なら SoftRaster（1 行知らせる）・
  `pub enum Mode with Eq, ToString { case Auto case On case Off }`
- 環境変数の表から（入口の頭で読んだ表を渡す）。知らない値は Auto。
  `pub def modeOf(env: Map[String, String]): Mode`
- 続けて塗る間に持ち回す物（作り置きのタイルなど）。同じ session の間だけ使える。
  `pub enum PaintCache(App.Internal.Paint.TileCache)`
- まだ何も塗っていない時の PaintCache。
  `pub def freshPaintCache(): PaintCache`
- world の 1 枚を session へ塗る（実機の 1 コマと同じ道）。画素は GpuOffscreen.readImage か readRgba で読む。
  `pub def paintWorld(session: GpuOffscreen.Session, app: App.App[w, ef], world: w, cache: PaintCache): PaintCache \ (ef - GpuOffscreen.HandledEffects) + IO`
- App.onShotRequest に渡す撮り方を作る。prepare = 撮る前に World を整える（時計を描き出しの時刻へ置くなど。
  `pub def shotOf(mode: Mode, app: App.App[w, ef], prepare: w -> w, soft: w -> String \ IO): (w -> String \ (ef - GpuOffscreen.HandledEffects) + IO) \ IO`
- 窓サーバへ先に繋ぐ（renderShots を使う入口の頭で、AWT を使う前に 1 回呼ぶ。Off では何もしない）。
  `pub def connect(mode: Mode): Unit \ IO`
- 場面の World と書く先の PNG のパスの組を、App の view で GPU に塗って書く（make render SHOT= の 1 枚・人と AI が見る絵）。
  `pub def renderShots(mode: Mode, scale: Int32, app: App.App[w, ef], shots: List[(w, String)]): Option[List[String]] \ (ef - GpuOffscreen.HandledEffects) + IO`
- renderShots と同じだが、project.json の design でなく size の大きさで塗る（素材の見本のような小さい絵）。
  `pub def renderShotsWith(size: { width = Int32, height = Int32 }, mode: Mode, scale: Int32, app: App.App[w, ef], shots: List[(w, String)]): Option[List[String]] \ (ef - GpuOffscreen.HandledEffects) + IO`
- 描き出す 1 場面。path = 書く先の PNG・record = 塗り終えた後に呼ぶ側へ返す物（World は返さない）。
  `pub type alias Shot[w, r] = { world = w, path = String, record = r }`
- renderShots と同じ塗り方で、場面を組ごとに作って塗る。groups は 1 組の場面を作る関数の列で、前の組を塗り終えてから次を呼ぶ。
  `pub def renderShotGroups(mode: Mode, scale: Int32, app: App.App[w, ef], groups: List[Unit -> Result[e, List[Shot[w, r]]] \ IO]): Option[Result[e, List[(String, r)]]] \ (ef - GpuOffscreen.HandledEffects) + IO`
- 続けて塗る World の列と、塗った絵の受け取り手（何枚目か, 絵）。
  `pub type alias Job[w] = { app = App.App[w, {}], worlds = List[w], write = (Int32, BufferedImage) -> Unit \ IO }`
- renderShots と同じ塗り方で、view の違う App や動きのコマの列を、1 つの session で続けて塗る。戻り値は塗った枚数。
  `pub def renderJobs(mode: Mode, scale: Int32, jobs: List[Job[w]]): Option[Int32] \ IO`
- 圧縮を軽くして PNG に書く（既定の強さだと 960×600 で数十ミリ秒かかり、1 枚の予算に入らない）。
  `pub def writeFastPng(image: BufferedImage, path: String): String \ IO`

## RawTexture3d — `engine_full/src/full/RawTexture3d.flix`
- `pub def read(path: String, width: Int32, height: Int32): Result[String, Vector[Int32]] \ IO`
- `pub def load(path: String, width: Int32, height: Int32): Result[String, Texture3d.Texture3d] \ IO`
- 法線の alpha に変位を詰め、POM と通常の法線描画で同じテクスチャを共有する。
  `pub def loadPbr(paths: {albedo = String, normal = String, arm = String, height = String}, w: Int32, h: Int32): Result[String, {albedo = Texture3d.Texture3d, normal = Texture3d.Texture3d, arm = Texture3d.Texture3d, height = Texture3d.Texture3d}] \ IO`

## SceneCapture3d — `engine_full/src/full/SceneCapture3d.flix`
- `pub type alias Image = {name = String, width = Int32, height = Int32, pixels = Vector[Int32]}`
- path が None のとき最後のフレームだけを読み戻して同期。所要時間はナノ秒。RGBA は下から上。
  `pub def record(cfg: {width = Int32, height = Int32, frames = Int32, images = List[Image], path = Option[String]}, stack: PostStack.Stack, frame: Int32 -> Scene): Result[String, Int64] \ IO`
- 静的な物だけを置いたシーンを 6 方向に描画し、箱投影付きの環境マップを適用する関数を返す。
  `pub def bakeProbe(cfg: {box = Scene3d.EnvironmentBox, faceSize = Int32, intensity = Float64}, scene: Scene): Result[String, Scene -> Scene] \ IO`

## ShaderVariants — `engine_full/src/full/ShaderVariants.flix`
- 場面 scenes を描く時に使う鍵のうち、記録 path に無い物の名前（全部あれば Nil）。記録が読めなければ理由の 1 行。
  `pub def missingFrom(path: String, scenes: List[Scene3d.Scene3dCmd]): List[String] \ IO`
- 環境変数 FLIX_GE_SHADER_VARIANTS（記録の道）があれば、場面 scenes を描く時に使う鍵をその記録へ書き足す（無ければ何もしない）。
  `pub def recordFromEnv(scenes: List[Scene3d.Scene3dCmd]): Unit \ IO`

## ShotOut — `engine_full/src/full/ShotOut.flix`
- loadApp = App の組み立て（Doc を読むので FileRead）・scale = 描き出しの倍率（窓の大きさ = design × 倍率）・
  `pub type alias Spec[w: Type] = { loadApp = Unit -> App.App[w, {}] \ Fs.FileRead + IO, scale = Int32, cfg = HeadlessRender.RenderConfig -> HeadlessRender.RenderConfig }`
- 場面を全部 build/shots/ へ書き（既定は GPU 優先、使えなければ / FGE_GPU=off なら CPU）、書いた PNG のパス列を返す。走行中のゲームへの POST /render（App.onRenderRequest）もこれを呼ぶ。
  `pub def writeAll(defaults: Spec[w]): List[String] \ IO`
- SHOT で指した場面だけを debug/ へ書く入口（スナップショットを汚さない）。終了コードで終わる。
  `pub def oneMain(spec: Spec[w]): Unit \ IO`
- 場面を全部 build/shots/ へ書く入口。
  `pub def allMain(spec: Spec[w]): Unit \ IO`
- withUi の画面がある App の、実機と同じ名前で描く書体（textureName → 本）。画面の無い App は空（今までの絵を変えない）。
  `pub def uiFontsOf(app: App.App[w, {}], manifest: List[GameEngine.FontEntry], world: w): Map[String, SoftRaster.FontEntry] \ IO`
- App の view（無ければ何も描かない）。
  `pub def viewOf(app: App.App[w, {}]): (App.ViewCtx, w) -> List[Render.PlacedItem]`
- defaultFontOf の字のパス。rootDir の "./" は落とす（ゲームが書く "assets/…" と同じ字にする）。
  `pub def fontPathOf(fonts: List[GameEngine.FontEntry]): Option[String]`
- project.json で antialias = false の書体を、CPU の描き出しの本ごとの表にする。font_ui は既定の字（fontPathOf の 1 本）。
  `pub def fontAntialiasOf(fonts: List[GameEngine.FontEntry]): SoftRaster.FontAntialias`
- project.json の textures から CPU 描き出し用の texturePath マップを組む（先頭の "./" は落とす）。
  `pub def texturePathsOf(textures: List[{ name = String, path = String, hasAlpha = Bool }]): Map[String, String]`

## TimelineVideo — `engine_full/src/full/TimelineVideo.flix`
- 描く時刻 1 つ。offset は画面の幅・高さを 1 とした、画素の中のずらし（1 コマを何枚か重ねる時だけ 0 でない。カメラの投影をずらすと輪郭がなめらかになる）。
  `pub type alias Sample = { time = Float64, offset = Vec2.Vec2 }`
- 1 本の映像。seconds = 長さ・worldAt = その時刻の World・isStill = その時刻の絵が動かないか（真のコマは 1 枚だけ描いて使い回す）。
  `pub type alias Clip[w: Type] = { app = App.App[w, {}], seconds = Float64, worldAt = Sample -> w, isStill = Float64 -> Bool }`
- 標準入力の 1 行を読んだ物。
  `pub enum Job { case Segment({ id = String, start = Int32, stop = Int32, fps = Int32, samples = Int32, encoder = List[String] }) case Still({ id = String, time = Float64, path = String }) case Quit case Unknown(String) }`
- 映像を描く入口。仕事が quit で終われば 0、GPU が使えない・project.json が読めない時は 1 で終わる。
  `pub def main(load: Unit -> Clip[w] \ Fs.FileRead + IO): Unit \ IO`
- 仕事の 1 行を読む。
  `pub def jobOf(line: String): Job`
- frame 番目のコマを作るのに描く時刻の列（続けて samples 枚を平均すると 1 コマ）。シャッターはコマの半分の間だけ開く。
  `pub def samplesAt(frame: Int32, clock: { fps = Int32, samples = Int32 }, size: (Int32, Int32)): List[Sample]`

## VideoOut — `engine_full/src/full/VideoOut.flix`
- 何で塗ったか（frames.json の painter）。
  `pub enum Painter with Eq, ToString { case Gl case Soft case WebGpu case KeysOnly }`
- 連番の PNG を塗る描き手（FGE_PNG_PAINTER）。
  `pub enum PngPainter with Eq, ToString { case Soft case WebGpu }`
- `webgpu` は WebGpu、ほかは Soft。
  `pub def pngPainterOf(text: String): PngPainter`
- 塗るコマ（FGE_VIDEO_PAINT）。
  `pub enum PaintRange with Eq { case All case Nothing case Frames(List[(Int32, Int32)]) }`
- 入口の頭で環境変数から作る設定。gl = GPU で塗る回に、入口の頭から別の糸で始めた GL の用意（文脈・テクスチャ・字。
  `pub type alias Settings = { gpu = GpuShot.Mode, paint = PaintRange, ffmpeg = String, gl = Option[GlOffscreen.Pending], png = PngPainter }`
- 環境変数の表から。**入口の頭（AWT を使う前）で呼ぶ** —— GPU で塗る回は、ここで窓サーバへの繋がりを先に取る
  `pub def settingsOf(env: Map[String, String]): Settings \ IO`
- `all`・`none`・`frames:227-640,700-710`。読めない字は all。
  `pub def paintRangeOf(text: String): PaintRange`
- ファイルの無い絵（ドット絵のアトラス）。SoftRaster へは PNG に落として texturePath で、GPU へは画素で載せる。
  `pub type alias Image = { name = String, width = Int32, height = Int32, pixelAt = (Int32, Int32) -> Int32 }`
- 1 本の動画。soft = SoftRaster の設定（design・scale・地の色・字・絵のパス）、softFonts = SoftRaster の字のアトラス
  `pub type alias Video[w] = { outDir = String, fps = Int32, soft = HeadlessRender.RenderConfig, softFonts = String -> FontAtlas, extraFonts = Map[String, SoftRaster.FontEntry], images = List[Image], scene = (String -> FontAtlas) -> w -> List[Render.PlacedItem], wanted = Int32 -> Bool, bakeSurfaces = Bool, encoders = List[Encoder] }`
- GPU で塗る時に、コマの生の画素を直に流して最後の mp4 を書く ffmpeg 1 本。rate = コマの速さ（ffmpeg の -r に渡す字。
  `pub type alias Encoder = { rate = String, inputs = List[String], outputs = List[String] }`
- コマを書き、frames.json と drawhash.txt を添える。何で塗ったかを返す。
  `pub def writeFrames(settings: Settings, video: Video[w], worlds: List[w]): Painter \ IO`
- writeFrames の、本編より先に Pass を描く形。passes = 字のアトラスの引き口 → World → Pass の計画（実機の App.withPassPlan と同じ物を渡す）。
  `pub def writeFramesWithPasses(settings: Settings, video: Video[w], passes: (String -> FontAtlas) -> w -> Render.PassPlan, worlds: List[w]): Painter \ IO`
- flow を流して撮る区間。played = mark in_<名前> から out_<名前> までのフレーム（区間を始まりの順につないだ物・flow の fps のまま・
  `pub type alias FlowTake[w] = { played = List[Flow.Played[w]], painted = List[w], shown = List[Flow.Played[w]], heard = List[(Flow.Played[w], Bool, Int32)], segments = Int32, whole = Bool, playFps = Float64, frames = List[Flow.Played[w]] }`
- flow（e2e と同じ実行器・同じ始まり）を新しく作った World から流し、mark in_<名前> / out_<名前> の区間を切り出して fps に間引く。
  `pub def flowTake(app: App.App[w, ef], design: Vec2.Vec2, flowPath: String, fps: Int32): Result[String, FlowTake[w]] \ ef + IO`
- flow を流して、全コマ（間引かない）・音（audio.f64・fps.txt）・tape.json を video#outDir へ書く。video#fps は flow の fps に置き換える。
  `pub def writeTape(settings: Settings, video: Video[w], app: App.App[w, ef], table: Tape.Table[w], flowPath: String): Result[String, Option[String]] \ ef + IO`
- sizedConfig の、画素の幅と高さを偶数にそろえた形（ffmpeg へ流す描き先）。奇数の辺は design を 1 足し、右か下に 1 列を足す（design の外へはみ出して描いた背景か、無ければ地の色が入る）。
  `pub def evenSizedConfig(design: Vec2.Vec2, scale: Int32, config: GameEngine.EngineConfig): GameEngine.EngineConfig`
- tapeMain に渡す物。loadApp = App の組み立て・scale = 描き出しの倍率・title = 表の題（GameDoc の題。project.json の title とは別物）・
  `pub type alias TapeSpec[w: Type] = { loadApp = Unit -> App.App[w, {}] \ Fs.FileRead + IO, scale = Int32, title = String, cfg = HeadlessRender.RenderConfig -> HeadlessRender.RenderConfig, scene = Option[(String -> FontAtlas) -> w -> List[Render.PlacedItem]] }`
- flow（env の FLOW）を流して、全コマ・音・tape.json を FLOW_OUT（既定 debug/video/tape）へ書き、終了コードで終わる入口。
  `pub def tapeMain(spec: TapeSpec[w]): Unit \ IO`
