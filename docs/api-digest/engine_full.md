<!-- engine v0.146.0 / 生成: 2026-12-21 -->
<!-- 生成物: bin/fge api-digest が作る。手で編集しない（make api-digest で作り直す） -->

# API ダイジェスト — engine_full

`engine_full/src/full` 配下の `pub def` / `pub enum` / `pub type alias` の一覧。索引は [api-digest.md](../api-digest.md)。

## CaptureSize — `engine_full/src/full/ShotOut.flix`
- `pub def scale(raw: String, w: Int32, h: Int32, fallback: Int32): Int32`

## GpuShot — `engine_full/src/full/GpuShot.flix`
- 塗る物の選び方（環境変数 FGE_GPU）。Auto = GPU を試し、駄目なら SoftRaster（1 行知らせる）・
  `pub enum Mode with Eq, ToString { case Auto case On case Off }`
- 環境変数の表から（入口の頭で読んだ表を渡す）。知らない値は Auto。
  `pub def modeOf(env: Map[String, String]): Mode`
- App.onShotRequest に渡す撮り方を作る。prepare = 撮る前に World を整える（時計を描き出しの時刻へ置くなど。
  `pub def shotOf(mode: Mode, app: App.App[w, ef], prepare: w -> w, soft: w -> String \ IO): (w -> String \ (ef - GpuOffscreen.HandledEffects) + IO) \ IO`
- 窓サーバへ先に繋ぐ（renderShots を使う入口の頭で、AWT を使う前に 1 回呼ぶ。Off では何もしない）。
  `pub def connect(mode: Mode): Unit \ IO`
- 場面の World と書く先の PNG のパスの組を、App の view で GPU に塗って書く（make render SHOT= の 1 枚・人と AI が見る絵）。
  `pub def renderShots(mode: Mode, scale: Int32, app: App.App[w, ef], shots: List[(w, String)]): Option[List[String]] \ (ef - GpuOffscreen.HandledEffects) + IO`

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
- project.json の fonts の "default"（無ければ先頭）の字のパス。rootDir の "./" は落とす（ゲームが書く "assets/…" と同じ字にする）。
  `pub def fontPathOf(fonts: List[{ name = String, path = String, fontSize = Float64 }]): Option[String]`
- project.json の textures から CPU 描き出し用の texturePath マップを組む（先頭の "./" は落とす）。
  `pub def texturePathsOf(textures: List[{ name = String, path = String, hasAlpha = Bool }]): Map[String, String]`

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
  `pub type alias FlowTake[w] = { played = List[Flow.Played[w]], painted = List[w], heard = List[(Flow.Played[w], Bool, Int32)], segments = Int32, whole = Bool, playFps = Float64 }`
- flow（e2e と同じ実行器・同じ始まり）を新しく作った World から流し、mark in_<名前> / out_<名前> の区間を切り出して fps に間引く。
  `pub def flowTake(app: App.App[w, ef], design: Vec2.Vec2, flowPath: String, fps: Int32): Result[String, FlowTake[w]] \ ef + IO`
- flow を流して、全コマ（間引かない）・音（audio.f64・fps.txt）・tape.json を video#outDir へ書く。video#fps は flow の fps に置き換える。
  `pub def writeTape(settings: Settings, video: Video[w], app: App.App[w, ef], table: Tape.Table[w], flowPath: String): Result[String, Option[String]] \ ef + IO`
- tapeMain に渡す物。loadApp = App の組み立て・scale = 描き出しの倍率・title = 表の題（GameDoc の題。project.json の title とは別物）・
  `pub type alias TapeSpec[w: Type] = { loadApp = Unit -> App.App[w, {}] \ Fs.FileRead + IO, scale = Int32, title = String, cfg = HeadlessRender.RenderConfig -> HeadlessRender.RenderConfig, scene = Option[(String -> FontAtlas) -> w -> List[Render.PlacedItem]] }`
- flow（env の FLOW）を流して、全コマ・音・tape.json を FLOW_OUT（既定 debug/video/tape）へ書き、終了コードで終わる入口。
  `pub def tapeMain(spec: TapeSpec[w]): Unit \ IO`
