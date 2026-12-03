// VideoRender — 1 周を縮めた紹介の動画を、画面なしで音つきで書く。
// 実行: make video → debug/video/rune.mp4（コマ・音・鳴った時刻の表は debug/video/rune/）
//
// 手順は e2e/video.flow（e2e と同じ flow の実行器）で、キーを実機と同じ 1 フレームずつ World に流す。撮るのは手順の mark in_<名前> から
// out_<名前> までの区間だけで、並んだ順につなぐ（間の手も流すが動画に入れない）。手順は 60 fps で流し、VIDEO_FPS ごとに間引いて描く。
//
// 環境変数: VIDEO_FPS（既定 30。60 を割り切る数）・VIDEO_SCALE（design 256×240 の何倍で描くか。既定 3 = 768×720）・
//           FGE_GPU / FGE_VIDEO_PAINT / FFMPEG（VideoOut.settingsOf）
mod VideoRender {
    use fge::{App, AudioMixdown, AudioMixer, Flow, FontAtlas, HeadlessFont, HeadlessRender, ProjectLoader,
              PxSpriteAtlas, Render, Resources, SfxSynth, VideoOut}

    import java.io.File

    /// App の w（描く元と World の組）。
    type alias AppState = Resources.With[Res.Res, World.World]

    def outDir(): String = "debug/video/rune"

    def flowPath(): String = "e2e/video.flow"

    /// 手順を流す速さ（e2e/video.flow の fps と同じ。音はこの刻みで混ぜる）。
    def playFps(): Int32 = 60

    def sampleRate(): Int32 = 44100

    pub def frames(): Unit \ IO = App.Headless.exitWith(framesJob(App.Headless.requestFromProcess()))

    def framesJob(req: App.Headless.Request): Int32 \ IO =
        let env = App.Headless.envOf(req);
        let settings = VideoOut.settingsOf(env);
        let fps = Map.get("VIDEO_FPS", env) |> Option.flatMap(Int32.fromString)
            |> Option.filter(n -> n > 0 and Int32.modulo(playFps(), n) == 0) |> Option.getWithDefault(30);
        let scale = Map.get("VIDEO_SCALE", env) |> Option.flatMap(Int32.fromString) |> Option.getWithDefault(3);
        let app = run { Game.app(Res.loadDocs(), None) } with Fs.FileRead.runWithIO;
        match VideoOut.flowTake(app, WindowView.design(), flowPath(), fps) {
            case Err(why) =>
                println("[video] ${why}");
                1
            case Ok(cut) =>
                discard (new File(outDir())).mkdirs();
                println("[video] ${Int32.toString(cut#segments)} 区間・${List.length(cut#painted)} コマを撮る（${Int32.toString(List.length(cut#painted) / fps)} 秒）");
                writeAudio(app, cut#played);
                writeVideo(settings, { fps = fps, scale = scale }, cut#painted);
                0
        }

    // ── 音 ──

    /// 撮る区間の音（一発の音・曲・ミキサーのバス）を 1 本の WAV に混ぜ、鳴った時刻の表を添える。
    def writeAudio(app: App.App[AppState, {}], shown: List[Flow.Played[AppState]]): Unit \ IO =
        let rate = sampleRate();
        let loaded = run { ProjectLoader.loadProject(".") } with Fs.FileRead.runWithIO;
        let manifest = match loaded {
            case Ok(found) => found#config#soundManifest
            case Err(why)  => bug!("[video] project.json を読めない: ${why}")
        };
        let sounds = manifest |> List.map(s -> (s#name, AudioMixdown.loadWav(rate, s#path))) |> List.toMap;
        let loopStarts = manifest |> List.filterMap(s -> AudioMixdown.loadLoopStart(rate, s#path) |> Option.map(at -> (s#name, at))) |> List.toMap;
        let mixerOf = App.mixerOf(app);
        let mixFrames = shown |> List.map(p -> {
            let step = p#step;
            { plays = step#sounds, sustained = step#sustained,
              mixer = mixerOf |> Option.map(f -> f(step#after)) |> Option.getWithDefault(AudioMixer.defaults()) }
        });
        let samples = AudioMixdown.mixdownLooped(rate, Int32.toFloat64(playFps()), sounds, loopStarts, mixFrames);
        SfxSynth.writeBytes("${outDir()}/audio.wav", SfxSynth.wavBytes({ sampleRate = rate }, Vector.toList(samples)));
        let table = shown |> List.zipWithIndex |> List.flatMap(p -> {
            let (index, played) = p;
            let at = Float64.round(Int32.toFloat64(index) / Int32.toFloat64(playFps()) * 1000.0) / 1000.0;
            played#step#sounds |> List.map(name -> "${Float64.toString(at)}\t${Int32.toString(index)}\t${name}")
        });
        writeText("${outDir()}/sfx.txt", String.unlines("# 秒\tフレーム\t音" :: table));
        println("[video] 音: ${outDir()}/audio.wav（一発の音 ${List.length(table)} 回）・時刻の表 ${outDir()}/sfx.txt")

    // ── 絵 ──

    def writeVideo(settings: VideoOut.Settings, size: { fps = Int32, scale = Int32 }, worlds: List[AppState]): Unit \ IO =
        let ttf = SceneRender.ttf();
        let atlas = HeadlessFont.buildUiAtlas(ttf, ttf);
        let first = match List.head(worlds) {
            case Some(w) => w
            case None    => bug!("[video] 撮るコマが無い")
        };
        let res = Resources.read((r, _) -> r, first);
        let design = WindowView.design();
        // ドット絵なので面の縁も字の縁もならさない（SceneRender と同じ設定）。
        let soft = { design = design, scale = size#scale, background = Palette.resolve(res#palette, "ink"),
                     fontTtf = ttf, fontAtlas = atlas, outDir = outDir(),
                     frameW = pixels(design#x, size#scale), frameH = pixels(design#y, size#scale),
                     generated = App.generatedOfAtlases(Res.atlases(res)),
                     shapeAntialias = false, textAntialias = false | HeadlessRender.defaults() };
        let painter = VideoOut.writeFrames(settings,
            { outDir = outDir(), fps = size#fps, soft = soft, softFonts = _ -> atlas, extraFonts = Map.empty(),
              images = Nil, scene = sceneOf, wanted = _ -> true, bakeSurfaces = false, encoders = Nil },
            worlds);
        println("[video] コマ: ${outDir()}（${painter}）")

    /// design の長さ（Float64）を scale 倍した画素の数。
    def pixels(length: Float64, scale: Int32): Int32 =
        Option.getWithDefault(0, Float64.tryToInt32(length)) * scale

    /// 1 コマの絵（描き出しと同じ: タイル層・カメラを掛けた world・HUD）。
    def sceneOf(fonts: String -> FontAtlas): AppState -> List[Render.PlacedItem] =
        Resources.read((res, w) -> SceneRender.worldItems(App.viewCtxOf(fonts("default"), WindowView.design()), res, w))

    /// 文字を書く。書けなければ 1 行言って続ける（時刻の表は動画の添え物）。
    def writeText(path: String, text: String): Unit \ IO =
        let written = run { Fs.WriteFile.write({str = text}, path) } with Fs.WriteFile.runWithFileWrite with Fs.FileWrite.runWithIO;
        match written {
            case Ok(_)    => ()
            case Err(why) => println("[video] ${path} を書けない: ${why}")
        }
}
