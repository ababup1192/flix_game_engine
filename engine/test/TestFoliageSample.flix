// TestFoliageSample — 草原・揺れる物の guide（agents-pack/guide/3d-material.md「草原・揺れる物」）の片と同じコードを置き、型検査と値を門で確かめる。
// `// snippet:foliage` から `// end-snippet:foliage` までの字は guide のコードブロックと一致していなければならない（make check-docs-sync ONLY=foliage-snippet）。
// プリセット（docs/presets/foliage・docs/presets/tree）は engine のリポの実ファイルで、ゲームへは配られない。
mod TestFoliageSample {
    import java.io.File
    import java.nio.file.Files

    // snippet:foliage
    /// プリセットの wind の束から Wind を作る。向きと重みは defaultWind() の値のまま（欄を足しても片は壊れない）。
    def windOfPreset(w: { strength = Float64, frequency = Float64, wavelength = Float64 }): Scene3d.Wind =
        { strength = w#strength, frequency = w#frequency, wavelength = w#wavelength | Scene3d.defaultWind() }

    /// 草の材質（風つき・両面）。全区画で同じ 1 つを使う（値の違う風を 1 回の draw に混ぜない）。
    def grassMaterial(spec: ShaderDoc.Spec, wind: Scene3d.Wind): Scene3d.Material3d =
        Scene3d.material(spec) |> Scene3d.withDoubleSided(true) |> Scene3d.withWind(wind)

    /// 番号 k・i と種類 salt から 0 以上 1 未満の数（同じ引数なら同じ数）。
    def hash01(k: Int32, i: Int32, salt: Int32): Float64 =
        let x = Num.sin(Int32.toFloat64(i) * 12.9898 + Int32.toFloat64(k) * 78.233 + Int32.toFloat64(salt) * 37.719) * 43758.5453;
        x - Float64.floor(x)

    /// 草を chunks × chunks の区画に分け、区画ごとに MultiMesh3d を 1 つ作る（視錐台の外を区画ごとに間引くため）。
    def grassChunks(blade: Mesh3d.Mesh3d, material: Scene3d.Material3d,
                    p: { grassCount = Int32, chunks = Int32, fieldSize = Float64 }): List[MultiMesh3d.MultiMesh3d] =
        let n = Int32.max(1, p#chunks);
        let side = p#fieldSize / Int32.toFloat64(n);
        List.range(0, n * n) |> List.filterMap(k -> {
            let count = p#grassCount / (n * n) + (if (k < Int32.modulo(p#grassCount, n * n)) 1 else 0);
            let x0 = Int32.toFloat64(Int32.modulo(k, n)) * side - p#fieldSize / 2.0;
            let z0 = Int32.toFloat64(k / n) * side - p#fieldSize / 2.0;
            if (count <= 0) None
            else Some(MultiMesh3d.build(blade, count, i -> Mat4.translate(Vec3.v3(x0 + hash01(k, i, 1) * side, 0.0, z0 + hash01(k, i, 2) * side)))
                |> MultiMesh3d.withMaterial(material))
        })
    // end-snippet:foliage

    // ════════════════════════════════════════════════════════════════════
    // 道具（片の外）
    // ════════════════════════════════════════════════════════════════════

    /// 色だけの草の塗り。
    def plainSpec(): ShaderDoc.Spec =
        { name = "grass", cycleRate = 0.0, bindings = Nil,
          out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(0.3, 0.7, 0.2)), alpha = ShaderDoc.Field.Const(1.0) }) }

    /// 三角 1 枚の草の葉。
    def blade(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(-0.1, 0.0, 0.0) :: Vec3.v3(0.1, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = Color.rgb(1.0, 1.0, 1.0) } :: Nil)

    /// engine のリポの docs/presets の中のファイルを読む（テストは engine/ の中で走るので 1 つ上から）。
    def readPreset(path: String): String \ IO =
        let root = new File("flix.toml").getCanonicalFile().getParentFile().getParentFile();
        Files.readString(new File(root, "docs/presets/${path}").toPath())

    /// 文字列の JSON の keys をたどった先の Json。
    def jsonAt(keys: List[String], j: Util.Json.Json): Option[Util.Json.Json] =
        match keys {
            case Nil     => Some(j)
            case k :: ks => match j {
                case Util.Json.Json.JObject(m) => Map.get(k, m) |> Option.flatMap(jsonAt(ks))
                case _                         => None
            }
        }

    /// JSON の keys の先の数。
    def numAt(keys: List[String], text: String): Option[Float64] =
        Util.Json.parse(text) |> Result.toOption |> Option.flatMap(jsonAt(keys))
            |> Option.flatMap(j -> (Util.Json.FromJson.decodeAtKey("", Util.Json.Json.JObject(Map#{"" => j})): Result[Util.Json.JsonError, Float64]) |> Result.toOption)

    /// プリセットの wind の束（無ければ None）。
    def windPreset(name: String): Option[Scene3d.Wind] \ IO =
        let text = readPreset("foliage/${name}.json");
        match (numAt("wind" :: "strength" :: Nil, text), numAt("wind" :: "frequency" :: Nil, text), numAt("wind" :: "wavelength" :: Nil, text)) {
            case (Some(s), Some(f), Some(w)) => Some(windOfPreset({ strength = s, frequency = f, wavelength = w }))
            case _                           => None
        }

    def windFields(name: String): Option[(Float64, Float64, Float64)] \ IO =
        windPreset(name) |> Option.map(w -> (w#strength, w#frequency, w#wavelength))

    /// プリセットの scale の束から区画つきの草を作る。
    def chunksOf(name: String): List[MultiMesh3d.MultiMesh3d] \ IO =
        let text = readPreset("foliage/${name}.json");
        let at = (k: String) -> Option.getWithDefault(0.0, numAt("scale" :: k :: Nil, text));
        let wind = Option.getWithDefault(Scene3d.defaultWind(), windPreset(name));
        grassChunks(blade(), grassMaterial(plainSpec(), wind),
            { grassCount = Option.getWithDefault(0, Float64.tryToInt32(at("grassCount"))), chunks = Option.getWithDefault(0, Float64.tryToInt32(at("chunks"))), fieldSize = at("fieldSize") })

    // ════════════════════════════════════════════════════════════════════
    // 草のプリセット
    // ════════════════════════════════════════════════════════════════════

    def isRead(w: Option[Scene3d.Wind]): Bool = Option.getWithDefault(false, Option.map(_ -> true, w))

    @Test
    def testUnityPresetIsReadable(): Unit \ Assert + IO = Assert.assertTrue(isRead(windPreset("unity")))

    @Test
    def testToonPresetIsReadable(): Unit \ Assert + IO = Assert.assertTrue(isRead(windPreset("toon")))

    @Test
    def testPsxPresetIsReadable(): Unit \ Assert + IO = Assert.assertTrue(isRead(windPreset("psx")))

    @Test
    def testUnityWindMatchesJson(): Unit \ Assert + IO = Assert.assertEq(expected = Some((0.45, 0.22, 40.0)), windFields("unity"))

    @Test
    def testToonWindMatchesJson(): Unit \ Assert + IO = Assert.assertEq(expected = Some((0.6, 0.4, 22.0)), windFields("toon"))

    @Test
    def testPsxWindMatchesJson(): Unit \ Assert + IO = Assert.assertEq(expected = Some((0.35, 0.3, 30.0)), windFields("psx"))

    /// 向きと重みは defaultWind() のまま（プリセットの欄から落ちた所が既定へ落ちる）。
    @Test
    def testPresetKeepsDefaultWeight(): Unit \ Assert + IO =
        Assert.assertTrue(Option.getWithDefault(false, windPreset("unity") |> Option.map(w -> w#weight == Scene3d.defaultWind()#weight)))

    // ════════════════════════════════════════════════════════════════════
    // 区画
    // ════════════════════════════════════════════════════════════════════

    @Test
    def testChunkCountIsChunksSquared(): Unit \ Assert + IO = Assert.assertEq(expected = 100, List.length(chunksOf("unity")))

    @Test
    def testChunksHoldAllBlades(): Unit \ Assert + IO =
        Assert.assertEq(expected = 50000, chunksOf("unity") |> List.foldLeft((n, mm) -> n + MultiMesh3d.countOf(mm), 0))

    /// 風の材質は全区画で 1 つ（値の違う風を 1 回の draw に混ぜない）。
    @Test
    def testOneWindAcrossChunks(): Unit \ Assert + IO =
        let winds = chunksOf("unity") |> List.map(mm -> MultiMesh3d.fieldsOf(mm)#material |> Option.flatMap(Scene3d.windOf) |> Option.map(Scene3d.Internal.Wind.valuesOf));
        Assert.assertEq(expected = 1, List.length(List.toSet(winds) |> Set.toList))
}
