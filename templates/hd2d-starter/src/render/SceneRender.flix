// SceneRender — ゲーム画面を画面なしで PNG に描き出す。
// 実行: make render SHOT=title → debug/title.png（見る 1 枚。GPU で実機と同じ道で塗る・GPU が無ければ CPU）
//       make render-all → build/shots/<場面>.png（比べる全場面。CPU（SoftRaster）で決定的に描く）
// CPU で描くのは実機と同じ View.frame（3D の場面）にポストプロセス（res#post と View.postParamsOf）を掛け、View.hud（終了の確認の窓）を重ねた物。
mod SceneRender {
    use fge::{App, Color, Filmstrip, GpuShot, HeadlessFont, HeadlessRender, PostStack, Render, Resources, Scene3d}

    import java.awt.image.BufferedImage
    import java.io.File
    import javax.imageio.ImageIO

    def ttf(): String = "assets/PixelMplus10-Regular.ttf"

    /// 描き出しの描き方の重さ（影の地図を 2048 に落とす。つまみは実機の SHADOW_MAP と同じ口）。
    // WhyNot: 実機と同じ 4096 で描かない — CPU の描き出しは影の地図の画素の数に比例して重く、4 枚で 1 分を超える。
    def knobs(): Knobs.Knobs = Map#{ "shadow" => "2048" }

    def loadRes(): Res.Res \ IO =
        Res.loadOrBugIo(knobs())

    // ── 決定的な場面（スナップショット） ──

    pub def all(): Unit \ IO = App.Headless.exitWith(allJob(App.Headless.requestFromProcess()))

    /// SceneRender.all の中身（常駐の /run からも呼ぶ）。戻り値は終了コード。
    def allJob(_req: App.Headless.Request): Int32 \ IO =
        discard allShots();
        0

    /// 常駐（App.Headless.serveJobs）が /run で流す入口の束。
    pub def jobs(): List[App.Headless.Job] =
        App.Headless.gpuJob("SceneRender", "one", req -> oneJob(req)) ::
        App.Headless.job("SceneRender", "all", req -> allJob(req)) :: Nil

    /// 全部の場面を比べる描き出しの置き場（HeadlessRender.shotsDir）へ生成し、PNG のパス列を返す — 走行中のゲームへの POST /render（Main の App.onRenderRequest）もこれを呼ぶ。
    pub def allShots(): List[String] \ IO = shotsInto(HeadlessRender.shotsDir(), _ -> true)

    /// SHOT で指した場面だけを debug/ へ生成する（スナップショットを汚さない）。
    pub def one(): Unit \ IO = App.Headless.exitWith(oneJob(App.Headless.requestFromProcess()))

    /// SceneRender.one の中身（常駐の /run からも呼ぶ）。env は要求の表（App.Headless.envOf）だけを読む。
    /// GPU（FGE_GPU。既定は GPU を試し、使えなければ CPU）で実機と同じ App の view を塗る。
    def oneJob(req: App.Headless.Request): Int32 \ IO =
        let env = App.Headless.envOf(req);
        let mode = GpuShot.modeOf(env);
        GpuShot.connect(mode);
        let wanted = Map.getWithDefault("SHOT", "", env) |> String.splitOn(substr = " ")
            |> List.map(String.trim) |> List.filter(n -> not String.isEmpty(n));
        let known = List.toSet(Shots.names());
        let unknown = wanted |> List.filter(n -> not Set.memberOf(n, known));
        if (List.isEmpty(wanted) or not List.isEmpty(unknown)) {
            println("[render] 描けない名前です: ${List.join(" ", unknown)}");
            println("[render] SHOT=<場面> に使えるのは: ${List.join(" ", Shots.names())}");
            1
        } else {
            let picked = List.toSet(wanted);
            let res = loadRes();
            discard (new File("debug")).mkdirs();
            let shots = Shots.names() |> List.filter(n -> Set.memberOf(n, picked))
                |> List.filterMap(name -> Shots.worldOf(name, res) |> Option.map(w -> (name, w)));
            let painted = GpuShot.renderShots(mode, 1, Game.app(res),
                shots |> List.map(nw -> { let (name, w) = nw; (Resources.of(res, w), "debug/${name}.png") }));
            match painted {
                case Some(paths) =>
                    shots |> List.forEach(nw -> { let (name, w) = nw; App.Headless.writeShotRecord("debug", name, Some(E2e.fingerprint(res, w))) });
                    paths |> List.forEach(path -> println("rendered: ${path}"))
                case None => discard shotsWith(res, "debug", n -> Set.memberOf(n, picked))
            };
            0
        }

    /// keep が真を返す場面だけを outDir へ生成し、そのファイルパス列を返す。
    def shotsInto(outDir: String, keep: String -> Bool): List[String] \ IO = shotsWith(loadRes(), outDir, keep)

    def shotsWith(res: Res.Res, outDir: String, keep: String -> Bool): List[String] \ IO =
        discard (new File(outDir)).mkdirs();
        let atlas = HeadlessFont.buildUiAtlas(ttf(), ttf());
        let cfg = { design = View.size(), scale = 1, background = Color.rgb(0.0, 0.0, 0.0), fontTtf = ttf(), fontAtlas = atlas,
                    outDir = outDir, frameW = Float64.round(View.size()#x) |> Float64.tryToInt32 |> Option.getWithDefault(1280),
                    frameH = Float64.round(View.size()#y) |> Float64.tryToInt32 |> Option.getWithDefault(720) | HeadlessRender.defaults() };
        let ctx = App.viewCtxOf(atlas, View.size());
        Shots.names() |> List.filter(keep) |> List.filterMap(name ->
            Shots.worldOf(name, res) |> Option.map(w -> {
                writeShot(cfg, sceneOf(ctx, res, w), name);
                App.Headless.writeShotRecord(outDir, name, Some(E2e.fingerprint(res, w)));
                let path = "${outDir}/${name}.png";
                println("rendered: ${path}");
                path
            }))

    /// Studio のジャンルカードの顔（reference/title.png・git に入る 1 枚）の大きさ。ほかの場面は View.size() のまま。
    // WhyNot: title も 1280×720 のまま入れない — 石畳と木の細かい絵は PNG で縮まず 1.9 MB になり、git に入れる絵の上限
    // （bin/fge images の 8 MB）を 1 枚で食う。カードは幅数百 px で見るので 960×540 で粗くならない。
    def titleSize(): (Int32, Int32) = (960, 540)

    /// 1 枚を outDir/<name>.png へ書く。title だけ View.size() で描いてから titleSize() へ面積の平均で縮める。
    // WhyNot: title の 1280×720 を renderImageFull（キャッシュを通さない口）で描かない — warm でも毎回塗り直しになる。
    // 作業用の置き場（build/）へ renderPngFull で書けば描き出しのキャッシュから写せる。比べる描き出しの置き場（HeadlessRender.shotsDir）へは置かない
    // （title だけ値段の記録（items.tsv）が増え、絵の値段の検査の対象が変わる）。
    def writeShot(cfg: HeadlessRender.RenderConfig, scene: HeadlessRender.Scene, name: String): Unit \ IO =
        if (name == "title") {
            let (w, h) = titleSize();
            let scratch = "build/render-scratch";
            discard (new File(scratch)).mkdirs();
            HeadlessRender.renderPngFull({ outDir = scratch | cfg }, scene, name);
            Filmstrip.renderFrame(shrinkByArea(ImageIO.read(new File("${scratch}/${name}.png")), w, h), "${cfg#outDir}/${name}.png")
        } else HeadlessRender.renderPngFull(cfg, scene, name)

    /// 縮める軸 1 本。先の o 番目に重なる元の画素の番号と重なる長さは、first(o) 〜 first(o + 1) - 1 番目。
    type alias Axis = { first = Vector[Int32], idx = Vector[Int32], weight = Vector[Float64] }

    /// img を w × h へ縮める。先の 1 画素は元の画像の重なる範囲の画素を、重なる面積で重みを付けて平均した色（ARGB の 4 つとも）。
    // WhyNot: 画素ごとに List とタプルを作らない — 約 52 万画素で毎回 2 分ほど払っていた。重みは軸ごとに先に求めて配列で引く。
    def shrinkByArea(img: BufferedImage, w: Int32, h: Int32): BufferedImage \ IO = region rc {
        let sw = img.getWidth();
        let sh = img.getHeight();
        let src: Array[Int32, rc] = Array.empty(rc, sw * sh);
        discard img.getRGB(0i32, 0i32, sw, sh, src, 0i32, sw);
        let cols = axisOf(w, sw);
        let rows = axisOf(h, sh);
        let area = Int32.toFloat64(sw) / Int32.toFloat64(w) * Int32.toFloat64(sh) / Int32.toFloat64(h);
        let out: Array[Int32, rc] = Array.empty(rc, w * h);
        let acc: Array[Float64, rc] = Array.repeat(rc, 4, 0.0);
        List.range(0, h) |> List.forEach(y ->
            List.range(0, w) |> List.forEach(x -> Array.put(pixelArgb(src, sw, rows, cols, y, x, area, acc), y * w + x, out)));
        let dest = new BufferedImage(w, h, 2i32);
        dest.setRGB(0i32, 0i32, w, h, out, 0i32, w);
        dest
    }

    /// 先の n 画素（元は srcN 画素）ぶんの軸。
    def axisOf(n: Int32, srcN: Int32): Axis =
        let spans = List.range(0, n) |> List.map(o -> coverageOf(o, n, srcN));
        let flat = List.flatten(spans);
        { first = List.toVector(List.scanLeft((acc, s) -> acc + List.length(s), 0, spans)),
          idx = List.toVector(List.map(fst, flat)), weight = List.toVector(List.map(snd, flat)) }

    /// 先の o 番目（全部で n）が重なる元の画素（全部で srcN）と、重なる長さ。
    def coverageOf(o: Int32, n: Int32, srcN: Int32): List[(Int32, Float64)] =
        let scale = Int32.toFloat64(srcN) / Int32.toFloat64(n);
        let lo = Int32.toFloat64(o) * scale;
        let hi = lo + scale;
        let first = Float64.floor(lo) |> Float64.tryToInt32 |> Option.getWithDefault(0);
        let last = Int32.min(srcN - 1, (Float64.ceil(hi) |> Float64.tryToInt32 |> Option.getWithDefault(srcN)) - 1);
        List.range(first, last + 1) |> List.map(i -> (i, Float64.min(hi, Int32.toFloat64(i + 1)) - Float64.max(lo, Int32.toFloat64(i))))
            |> List.filter(p -> snd(p) > 0.0)

    /// 先の (x, y) の 1 画素の ARGB。acc は 4 チャンネルぶんの足し込み先（呼ぶ側が使い回す）。足す順は行 → 列の昇順。
    @DontInline
    def pixelArgb(src: Array[Int32, r], sw: Int32, rows: Axis, cols: Axis, y: Int32, x: Int32, area: Float64,
                  acc: Array[Float64, r]): Int32 \ Read[r] + Write[r] =
        List.range(0, 4) |> List.forEach(c -> Array.put(0.0, c, acc));
        sumRows(src, sw, rows, cols, Vector.get(y, rows#first), Vector.get(y + 1, rows#first),
                Vector.get(x, cols#first), Vector.get(x + 1, cols#first), acc);
        List.foldLeft((packed, c) -> {
            let channel = Int32.max(0, Int32.min(255, Float64.round(Array.get(c, acc) / area) |> Float64.tryToInt32 |> Option.getWithDefault(0)));
            Int32.bitwiseOr(packed, Int32.leftShift(channel, 24 - 8 * c))
        }, 0, List.range(0, 4))

    def sumRows(src: Array[Int32, r], sw: Int32, rows: Axis, cols: Axis, row: Int32, rowEnd: Int32, c0: Int32, c1: Int32,
                acc: Array[Float64, r]): Unit \ Read[r] + Write[r] =
        if (row >= rowEnd) ()
        else {
            sumCols(src, sw, Vector.get(row, rows#idx), Vector.get(row, rows#weight), cols, c0, c1, acc);
            sumRows(src, sw, rows, cols, row + 1, rowEnd, c0, c1, acc)
        }

    def sumCols(src: Array[Int32, r], sw: Int32, rowIdx: Int32, rowWeight: Float64, cols: Axis, c: Int32, cEnd: Int32,
                acc: Array[Float64, r]): Unit \ Read[r] + Write[r] =
        if (c >= cEnd) ()
        else {
            let argb = Array.get(rowIdx * sw + Vector.get(c, cols#idx), src);
            let weight = rowWeight * Vector.get(c, cols#weight);
            List.range(0, 4) |> List.forEach(k -> {
                let shift = 24 - 8 * k;
                Array.put(Array.get(k, acc) + Int32.toFloat64(Int32.bitwiseAnd(Int32.logicalRightShift(dist = shift, argb), 255)) * weight, k, acc)
            });
            sumCols(src, sw, rowIdx, rowWeight, cols, c + 1, cEnd, acc)
        }

    /// ブラウザ版のシェーダーの記録（web/shader-variants.json）が覆うべき 3D の場面: 全部の場面の、描き出しと同じ道で組んだ面と Pass の中の 3D の場面
    /// （test/TestShaderVariants が読む）。
    pub def shaderScenes(): List[Scene3d.Scene3dCmd] \ IO =
        let res = loadRes();
        let ctx = App.viewCtxOf(HeadlessFont.buildUiAtlas(ttf(), ttf()), View.size());
        Shots.names() |> List.filterMap(name -> Shots.worldOf(name, res)) |> List.flatMap(w -> {
            let s = sceneOf(ctx, res, w);
            (s#scenes ::: List.flatMap(p -> p#scenes, s#passes)) |> List.map(cmd -> cmd#scene)
        })

    /// 1 枚の中身: View.frame にポストプロセス（explore.json の post が偽なら掛けない）を掛け、View.hud を重ねる。
    def sceneOf(ctx: App.ViewCtx, res: Res.Res, w: World.World): HeadlessRender.Scene =
        let world = View.frame(ctx, res, w);
        let hud = View.hud(ctx, res, w);
        if (res#quality#post) {
            // WhyNot: 描き出しだけ毎回 Stack を組まない — 実機（App.withPostStackParams）と同じ res#post と View.postParamsOf から組めば、
            //   毎コマの数を足した時に描き出しの PNG と実機の絵が食い違わない。
            let built = PostStack.buildReusing(None, ctx#display#sizeClass, { size = View.size(), clear = Color.rgb(0.0, 0.0, 0.0), world = world },
                                               res#post, View.postParamsOf(res, w));
            let specs = Render.passSpecsOf(_ -> None, built#plan)#specs
                |> List.map(s -> { name = s#name, clear = s#clear, drawables = s#drawables, polygons = s#polygons, surfaces = s#surfaces, scenes = s#scenes, target = s#target });
            let soft = Render.softSceneOf(_ -> None, built#present :: hud);
            { passes = specs, drawables = soft#drawables, polygons = soft#polygons, surfaces = soft#surfaces,
              scenes = soft#scenes, multiMeshCounts = soft#multiMeshCounts, fonts = Map.empty(), fontAntialias = Map.empty() }
        } else {
            let soft = Render.softSceneOf(_ -> None, List.append(world, hud));
            { passes = Nil, drawables = soft#drawables, polygons = soft#polygons, surfaces = soft#surfaces,
              scenes = soft#scenes, multiMeshCounts = soft#multiMeshCounts, fonts = Map.empty(), fontAntialias = Map.empty() }
        }
}
