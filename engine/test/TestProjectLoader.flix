// ProjectLoader.loadProject が project.json の任意キー scene3dTextureBudgetCount を読む・既定へ倒す。
mod TestProjectLoader {
    /// project.json の中身 json を、どのパスにも答える Fs.FileRead で読んだ時の枚数の上限。読めなければ -1。
    def budgetCountOf(json: String): Int32 =
        let config = run { ProjectLoader.loadProject("game") } with handler Fs.FileRead {
            def read(_path, k)      = k(Ok(json))
            def readLines(_path, k) = k(Ok(String.lines(json)))
            def readBytes(_path, k) = k(Ok(String.toBytes(json)))
        };
        config |> Result.map(p -> p#config#scene3dTextureBudgetCount) |> Result.getWithDefault(-1)

    /// 必須のキーだけの project.json に、extra（`, "キー": 値` の形）を足した字。
    pub def projectJson(extra: String): String =
        "{\"title\": \"t\", \"designWidth\": 320, \"designHeight\": 180, \"windowWidth\": 640, \"windowHeight\": 360,"
            + " \"clearColor\": {\"r\": 0.0, \"g\": 0.0, \"b\": 0.0}, \"maxDeltaTime\": 0.1,"
            + " \"textures\": [], \"fonts\": [], \"sounds\": []${extra}}"

    // ── 枚数の上限 ──

    /// キーが無ければ既定（64）。
    @Test
    def testBudgetCountDefaultsWhenMissing(): Unit \ Assert =
        Assert.assertEq(expected = GameEngine.defaultScene3dTextureBudgetCount(), budgetCountOf(projectJson("")))

    /// 書いた値がそのまま入る。
    @Test
    def testBudgetCountReadsValue(): Unit \ Assert =
        Assert.assertEq(expected = 128, budgetCountOf(projectJson(", \"scene3dTextureBudgetCount\": 128")))

    /// 1 未満（0・負）と数でない値は既定へ倒す。
    @Test
    def testBudgetCountBelowOneFallsBackToDefault(): Unit \ Assert =
        let fallback = GameEngine.defaultScene3dTextureBudgetCount();
        Assert.assertEq(expected = (fallback, fallback, fallback),
                        (budgetCountOf(projectJson(", \"scene3dTextureBudgetCount\": 0")),
                         budgetCountOf(projectJson(", \"scene3dTextureBudgetCount\": -5")),
                         budgetCountOf(projectJson(", \"scene3dTextureBudgetCount\": \"many\""))))

    // ── 書体の effectRange ──

    /// fonts に 1 本だけ書いた project.json を読んだ時の effectRange。読めなければ Err。
    def effectRangeOf(extra: String): Result[String, Option[Float64]] =
        let font = "{\"name\": \"default\", \"path\": \"a.ttf\", \"fontSize\": 48.0${extra}}";
        let json = projectJson("") |> String.replace(src = "\"fonts\": []", dst = "\"fonts\": [${font}]");
        projectOf(json) |> Result.map(p -> p#config#fontManifest |> List.head |> Option.flatMap(f -> f#effectRange))

    /// 書かなければ None（既定の幅）。
    @Test
    def testEffectRangeAbsentIsNone(): Unit \ Assert =
        Assert.assertEq(expected = Ok(None), effectRangeOf(""))

    /// 書いた割合がそのまま入る。
    @Test
    def testEffectRangeReadsValue(): Unit \ Assert =
        Assert.assertEq(expected = Ok(Some(0.12)), effectRangeOf(", \"effectRange\": 0.12"))

    /// 0 以下・0.5 を超える値・数でない値は読めない。
    @Test
    def testEffectRangeRejectsOutOfRange(): Unit \ Assert =
        let bad = v -> Result.isErr(effectRangeOf(", \"effectRange\": ${v}"));
        Assert.assertEq(expected = (true, true, true), (bad("0.0"), bad("0.6"), bad("\"wide\"")))

    def antialiasOf(extra: String): Result[String, Option[Bool]] =
        let font = "{\"name\": \"default\", \"path\": \"a.ttf\", \"fontSize\": 48.0${extra}}";
        let json = projectJson("") |> String.replace(src = "\"fonts\": []", dst = "\"fonts\": [${font}]");
        projectOf(json) |> Result.map(p -> p#config#fontManifest |> List.head |> Option.map(f -> f#antialias))

    /// 書かなければ字の縁をならす。false と書けばならさない。
    @Test
    def testAntialiasReadsValueAndDefaultsToTrue(): Unit \ Assert =
        Assert.assertEq(expected = (Ok(Some(true)), Ok(Some(false))), (antialiasOf(""), antialiasOf(", \"antialias\": false")))

    /// 真偽でない値は読めない。
    @Test
    def testAntialiasRejectsNonBool(): Unit \ Assert =
        Assert.assertEq(expected = true, Result.isErr(antialiasOf(", \"antialias\": \"off\"")))

    // ── 縦の design（web.portraitDesign）──

    /// project.json の中身 json を読んだ結果。
    def projectOf(json: String): Result[String, ProjectLoader.Project] =
        run { ProjectLoader.loadProject("game") } with handler Fs.FileRead {
            def read(_path, k)      = k(Ok(json))
            def readLines(_path, k) = k(Ok(String.lines(json)))
            def readBytes(_path, k) = k(Ok(String.toBytes(json)))
        }

    def spec(): ProjectLoader.PortraitDesign = { width = 540, minHeight = 960, maxHeight = 1296 }

    def shapeOf(p: ProjectLoader.PortraitDesign): (Int32, Int32, Int32) = (p#width, p#minHeight, p#maxHeight)

    /// web が無い・web に portraitDesign が無いなら None。
    @Test
    def testPortraitDesignAbsentIsNone(): Unit \ Assert =
        Assert.assertEq(expected = (Ok(None), Ok(None)),
                        (projectOf(projectJson("")) |> Result.map(p -> p#portraitDesign |> Option.map(shapeOf)),
                         projectOf(projectJson(", \"web\": {\"orientation\": \"any\"}")) |> Result.map(p -> p#portraitDesign |> Option.map(shapeOf))))

    /// maxHeight を書かなければ width × 2.4。
    @Test
    def testPortraitDesignReadsWithDefaultMax(): Unit \ Assert =
        Assert.assertEq(expected = Ok(Some(shapeOf(spec()))),
                        projectOf(projectJson(", \"web\": {\"portraitDesign\": {\"width\": 540, \"minHeight\": 960}}")) |> Result.map(p -> p#portraitDesign |> Option.map(shapeOf)))

    /// 1 未満・minHeight の欠け・maxHeight < minHeight は読めない。
    @Test
    def testPortraitDesignRejectsBadShape(): Unit \ Assert =
        let bad = body -> Result.isErr(projectOf(projectJson(", \"web\": {\"portraitDesign\": ${body}}")));
        Assert.assertEq(expected = (true, true, true, true),
                        (bad("{\"width\": 0, \"minHeight\": 960}"), bad("{\"width\": 540}"),
                         bad("{\"width\": 540, \"minHeight\": 960, \"maxHeight\": 959}"), bad("{\"width\": 540, \"minHeight\": 540}")))

    /// maxHeight を書かず、minHeight が width × 2.4 より大きい時は、既定の maxHeight を minHeight に上げて読める。
    @Test
    def testPortraitDesignDefaultMaxFollowsMinHeight(): Unit \ Assert =
        Assert.assertEq(expected = Ok(Some((300, 800, 800))),
                        projectOf(projectJson(", \"web\": {\"portraitDesign\": {\"width\": 300, \"minHeight\": 800}}")) |> Result.map(p -> p#portraitDesign |> Option.map(shapeOf)))

    /// 幅は固定、高さは画面の比から（390×844 → 1169）。
    @Test
    def testPortraitDesignHeightFollowsView(): Unit \ Assert =
        Assert.assertEq(expected = (540, 1169), ProjectLoader.portraitDesignOf(spec(), { x = 390.0, y = 844.0 }))

    /// 9:16 より太い画面は minHeight、極端に細い画面は maxHeight で切る。
    @Test
    def testPortraitDesignHeightIsClamped(): Unit \ Assert =
        Assert.assertEq(expected = ((540, 960), (540, 1296), (540, 960)),
                        (ProjectLoader.portraitDesignOf(spec(), { x = 768.0, y = 1024.0 }),
                         ProjectLoader.portraitDesignOf(spec(), { x = 300.0, y = 2000.0 }),
                         ProjectLoader.portraitDesignOf(spec(), { x = 0.0, y = 0.0 })))

    /// 縦の指定があれば design と窓を差し替え、無ければ None。
    @Test
    def testPortraitConfigReplacesDesignAndWindow(): Unit \ Assert =
        let withSpec = projectOf(projectJson(", \"web\": {\"portraitDesign\": {\"width\": 540, \"minHeight\": 960}}"));
        let without = projectOf(projectJson(""));
        let view = { x = 390.0, y = 844.0 };
        let shape = c -> (c#designWidth, c#designHeight, c#windowWidth, c#windowHeight);
        Assert.assertEq(expected = (Ok(Some((540, 1169, 390, 844))), Ok(None)),
                        (withSpec |> Result.map(p -> ProjectLoader.portraitConfigOf(p, view) |> Option.map(shape)),
                         without |> Result.map(p -> ProjectLoader.portraitConfigOf(p, view) |> Option.map(shape))))

    // ── glb の読み方（gltf）──

    def gltfShapeOf(o: Gltf.LoadOptions): (Bool, Bool, Int32, Int32) = (o#pbr, o#vertexColors, o#limits#baseColor, o#limits#normal)

    /// gltf が無ければ Gltf.defaultLoadOptions。
    @Test
    def testGltfAbsentIsDefault(): Unit \ Assert =
        Assert.assertEq(expected = Ok(gltfShapeOf(Gltf.defaultLoadOptions())),
                        projectOf(projectJson("")) |> Result.map(p -> gltfShapeOf(p#gltf)))

    /// 書いた欄だけが替わり、書かない欄は既定のまま。
    @Test
    def testGltfReadsOnlyWrittenFields(): Unit \ Assert =
        let base = Gltf.defaultLoadOptions();
        Assert.assertEq(expected = Ok((false, true, 512, base#limits#normal)),
                        projectOf(projectJson(", \"gltf\": {\"vertexColors\": true, \"maxTextureSide\": 512}")) |> Result.map(p -> gltfShapeOf(p#gltf)))

    /// occlusion は既定で偽・書けば読む（pbr と一緒に書く）。
    @Test
    def testGltfReadsOcclusion(): Unit \ Assert =
        Assert.assertEq(expected = (Ok(false), Ok(true)),
                        (projectOf(projectJson(", \"gltf\": {\"pbr\": true}")) |> Result.map(p -> p#gltf#occlusion),
                         projectOf(projectJson(", \"gltf\": {\"pbr\": true, \"occlusion\": true}")) |> Result.map(p -> p#gltf#occlusion)))

    /// 型の違う欄・1 未満の上限・オブジェクトでない gltf は読めない。
    @Test
    def testGltfRejectsBadShape(): Unit \ Assert =
        let bad = body -> Result.isErr(projectOf(projectJson(", \"gltf\": ${body}")));
        Assert.assertEq(expected = (true, true, true),
                        (bad("{\"pbr\": 1}"), bad("{\"maxNormalSide\": 0}"), bad("true")))

}
