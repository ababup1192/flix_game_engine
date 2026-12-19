// SoftRaster.Internal.Texture — 描き物が読む絵を集める: ファイルのテクスチャ・組み込みの放射テクスチャ・
// 3D の場面の材質と lightmap の絵の段（Mip）と、その欠けの知らせ。SoftRaster の中身。
// ゲームからは呼ばない（SoftRaster の中身。ゲーム向けの関数は SoftRaster にある）。
pub mod SoftRaster.Internal.Texture {
    import java.util.Objects
    import java.awt.image.BufferedImage
    import java.io.File
    use SoftRaster.{TexWarnLog, TextureCache, cachedTexture, loadTexture, texDataOf, warnMissingTexture}

    /// 3D の場面のビルボードと材質が引く絵（(名前, 段の平均の色空間) → 段の列。段 0 が元の絵）。無い名前は Drawable と同じ文面で 1 度だけ知らせ、
    /// そのビルボードは描かない（材質の Tex は 0 で読む）。"tex3d:" の名前は場面の textures から引く。
    /// 材質・法線マップ・lightmap の絵は Mip.build の段まで作る（描き出したばかりの絵 = レンダーターゲットは段を作らない。GL と同じ）。
    /// 色空間は使い方から Texture3d.mipSpaceOf で決める（同じ名前を色の絵と法線マップに使うと 2 本の段になる）。
    /// ビルボードだけが読む絵は段 0 だけ（材質の絵の鍵に入れる）。材質の絵の組が Scene3d.Backend.maxMaterialTextures() を超えたら、材質の名前ごとに 1 度だけ知らせる。
    // WhyNot: 画素の Vector を場面ごとに作り直さない — 同じ絵を何枚ものビルボードと場面が引くので、名前ごとに 1 回だけ写す。
    pub def sceneTexturesOf(textures: Map[String, BufferedImage], mipSource: MipSource, warnLog: TexWarnLog,
                        scenes: List[Scene3d.RenderCmd]): Map[(String, Texture3d.ColorSpace), Vector[ShaderEval.TexData]] \ IO =
        let sceneCmds = scenes |> List.map(c -> c#scene);
        let instances = sceneCmds |> List.flatMap(Scene3d.instancesOf);
        let ownTextures = sceneCmds |> List.flatMap(s -> s#textures) |> List.map(t -> (Texture3d.name(t), t)) |> List.toMap;
        warnSceneProblems(warnLog, sceneCmds, instances);
        let mipped = mippedKeysOf(warnLog, ownTextures, sceneCmds, instances);
        let mippedKeys = mipped#keys;
        let environmentOnly = mipped#environmentOnly;
        let lightmapOnly = mipped#lightmapOnly;
        // WhyNot: ベイクした影の絵に mip のレベルを作らない — GPU の描き手はレベル 0 だけを読む（Render3dShaders.pointShadowsBaked）。
        let billboardKeys = sceneCmds |> List.flatMap(s -> List.append(
            s#billboards |> List.map(b -> sceneTexKeyOf(Scene3d.billboardFieldsOf(b)#texture, Texture3d.TextureUse.MaterialTexture)),
            s#bakedShadows |> Option.map(d -> Scene3d.Internal.Baked.texturesOf(d) |> List.map(t -> sceneTexKeyOf(Texture3d.name(t), Texture3d.TextureUse.MaterialTexture))) |> Option.getWithDefault(Nil)));
        let lookup = (name: String) ->
            if (String.startsWith(prefix = Texture3d.namePrefix(), name))
                Map.get(name, ownTextures) |> Option.map(t -> (sceneTexDataOf(warnLog, t), Some("tex3d:" + Texture3d.contentSha256(t))))
            else Map.get(name, textures) |> Option.map(img -> (texDataOf(img), fileMipKey(mipSource, name)));
        let mippedSet = List.toSet(mippedKeys);
        let withMaterials = mippedKeys |> List.foldLeft((acc, key) -> match lookup(fst(key)) {
            case Some((td, cacheKey)) =>
                let rendered = Set.memberOf(fst(key), mipSource#rendered);
                Map.insert(key, if (rendered) Vector#{ td } else mipChainOf(mipSource#cache, cacheKey, Texture3d.mipAverageOf(snd(key)), td), acc)
            case None =>
                let label = if (Set.memberOf(fst(key), lightmapOnly)) "lightmap の絵" else if (Set.memberOf(fst(key), environmentOnly)) "環境マップの絵" else "材質の絵";
                warnMissingSceneTexture(warnLog, label, fst(key));
                acc
        }, Map.empty());
        billboardKeys |> List.distinct |> List.filter(key -> not Set.memberOf(key, mippedSet)) |> List.foldLeft((acc, key) -> match lookup(fst(key)) {
            case Some((td, _)) => Map.insert(key, Vector#{ td }, acc)
            case None          => warnMissingTexture(warnLog, fst(key)); acc
        }, withMaterials)

    /// 場面の絵の表の鍵（名前と、使い方から決まる段の平均の色空間）。
    def sceneTexKeyOf(name: String, textureUse: Texture3d.TextureUse): (String, Texture3d.ColorSpace) = (name, Texture3d.mipSpaceOf(textureUse))

    /// 場面の形・光・空の知らせ（法線マップの uv・使わない lightmap・落とした光・空の放射・太陽の向き）を 1 度ずつ出す。
    // WhyNot: sceneTexturesOf の本文に書かない — 型の付かないラムダが 1 つの def に集まり、型推論が 1 つの def の予算を超える。mippedKeysOf も同じ。
    def warnSceneProblems(warnLog: TexWarnLog, sceneCmds: List[Scene3d.Scene3dCmd], instances: List[Scene3d.Instance3d]): Unit \ IO =
        instances |> List.map(Scene3d.instanceFieldsOf) |> List.forEach(warnNormalMapWithoutUv(warnLog));
        instances |> List.forEach(warnUnusedLightmap(warnLog));
        sceneCmds |> List.flatMap(s -> Scene3d.Backend.droppedLightsWarnings(s) ::: Scene3d.Internal.SkyIrradiance.warningsOf(s)) |> List.forEach(kl -> warnSceneOnce(warnLog, fst(kl), snd(kl)));
        sceneCmds |> List.filterMap(Scene3d.Backend.directionalLightWarning) |> List.forEach(line -> warnSceneOnce(warnLog, "@sun:direction", line))

    /// 段まで作る絵の鍵（重ねなし）と、環境マップの鍵にしか無い名前・lightmap の鍵にしか無い名前（無い時の知らせの文面を分ける）。
    type alias MippedKeys = { keys = List[(String, Texture3d.ColorSpace)], environmentOnly = Set[String], lightmapOnly = Set[String] }

    /// 材質・法線マップ・lightmap・環境マップが読む絵の鍵。材質の絵の組が上限を超えたら材質の名前ごとに 1 度だけ知らせる。
    def mippedKeysOf(warnLog: TexWarnLog, ownTextures: Map[String, Texture3d.Texture3d], sceneCmds: List[Scene3d.Scene3dCmd],
                     instances: List[Scene3d.Instance3d]): MippedKeys \ IO =
        let materials = instances
            |> List.filterMap(i -> Scene3d.instanceFieldsOf(i)#material)
            |> List.map(Scene3d.materialFieldsOf);
        // WhyNot: half の絵の環境マップと lightmap を 8bit の段の表に入れない — 描き手は場面の textures から half の段を作って読む（SoftRaster3d.Internal.halfChainsOf）。
        let isHalf = (name: String) -> Map.get(name, ownTextures) |> Option.exists(t -> Texture3d.formatOf(t) == Texture3d.Format.Rgba16Float);
        let lightmapKeys = instances |> List.filterMap(Scene3d.lightmapOf)
            |> List.filter(lm -> not isHalf(lm#texture))
            |> List.map(lm -> sceneTexKeyOf(lm#texture, Texture3d.TextureUse.Lightmap(lm#colorSpace)));
        let materialKeys = materials |> List.flatMap(f -> {
            let reads = Scene3d.Backend.materialTexReadsOf(f);
            warnTooManyMaterialTextures(warnLog, f#spec#name, List.length(reads));
            List.append(List.take(Scene3d.Backend.maxMaterialTextures(), reads) |> List.map(r -> sceneTexKeyOf(fst(r), Texture3d.TextureUse.MaterialTexture)),
                        f#normalMap |> Option.toList |> List.map(n -> sceneTexKeyOf(n#texture, Texture3d.TextureUse.NormalMap)))
        });
        let environmentKeys = sceneCmds |> List.flatMap(Scene3d.Backend.environmentTextureNamesOf) |> List.filter(name -> not isHalf(name))
            |> List.map(name -> sceneTexKeyOf(name, Texture3d.TextureUse.MaterialTexture));
        // WhyNot: 材質も読む名前を lightmap の絵と呼ばない — GL は名前ごとに 1 回だけ知らせ、材質の絵として先に引く。
        { keys = List.append(materialKeys, List.append(lightmapKeys, environmentKeys)) |> List.distinct,
          environmentOnly = Set.difference(List.toSet(List.map(fst, environmentKeys)), List.toSet(List.map(fst, List.append(materialKeys, lightmapKeys)))),
          lightmapOnly = Set.difference(List.toSet(List.map(fst, lightmapKeys)), List.toSet(List.map(fst, materialKeys))) }

    /// 場面の絵 t の画素。機種の側の絵（Texture3d.Source.PlatformImage）は画素を持たないので 1 × 1 の透明な黒（無い絵と同じ 0 で読む）にし、
    /// 絵ごとに 1 度だけ知らせる。
    def sceneTexDataOf(warnLog: TexWarnLog, t: Texture3d.Texture3d): ShaderEval.TexData \ IO =
        match Texture3d.sourceOf(t) {
            case Texture3d.Source.Argb(pixels) => { width = Texture3d.width(t), height = Texture3d.height(t), pixels = pixels }
            case Texture3d.Source.PlatformImage(key) =>
                warnSceneOnce(warnLog, "@platform-texture:" + key, "scene3d: 場面の絵 '${Texture3d.name(t)}' は機種の側の絵（${key}）で、"
                    + "CPU の描き手は画素を読めない — 0（黒・透明）で読む（画面なしで描くなら ImageData.decoderOf のデコーダーで読む）");
                { width = 1, height = 1, pixels = Vector#{ 0 } }
            case Texture3d.Source.Rgba16Float(_) =>
                warnSceneOnce(warnLog, "@hdr-texture-in-material:" + Texture3d.name(t), Texture3d.Internal.hdrInMaterialLine(Texture3d.name(t)));
                { width = 1, height = 1, pixels = Vector#{ 0 } }
        }

    /// 段を作る元の絵の出どころ。paths = 名前 → ファイル・rendered = 描き出したばかりの絵の名前（段を作らない）・cache = 書き出し 1 回の間の控え。
    // WhyNot: 場面の絵の段の控えを Texture3d.contentHash で引かない — 64 bit のハッシュで、引き当てた後に画素を比べる道が無い（控えは書き出し 1 回をまたぐ）。
    pub type alias MipSource = { paths = Map[String, String], rendered = Set[String], cache = Option[TextureCache] }

    /// ファイルの絵の段の控えの鍵（パスと更新時刻。保存し直した絵は別の鍵になる）。ファイルでない絵は None（控えない）。
    def fileMipKey(mipSource: MipSource, name: String): Option[String] \ IO =
        Map.get(name, mipSource#paths) |> Option.map(path -> "file:" + path + ":" + Int64.toString(new File(path).lastModified()))

    /// td の段の列（average で平均する。cache と key があれば控えから引き、無ければ作って控える）。
    def mipChainOf(cache: Option[TextureCache], key: Option[String], average: Mip.Average, td: ShaderEval.TexData): Vector[ShaderEval.TexData] \ IO =
        match (cache, key) {
            case (Some(TextureCache.TextureCache(_, _, _, mips, _, _)), Some(k)) =>
                let averagedKey = k + ":" + ToString.toString(average);
                let hit: Vector[ShaderEval.TexData] = mips.get(averagedKey);
                if (not Objects.isNull(hit)) hit
                else {
                    let chain = List.toVector(Mip.build(average, td));
                    discard mips.putIfAbsent(averagedKey, chain);
                    chain
                }
            case _ => List.toVector(Mip.build(average, td))
        }

    /// 3D の場面の材質・法線マップ・lightmap の絵 name が無いことを、名前ごとに 1 度だけ知らせる（label = 何の絵か。GL と同じ文面）。
    def warnMissingSceneTexture(warnLog: TexWarnLog, label: String, name: String): Unit \ IO =
        warnSceneOnce(warnLog, "@material-texture:" + name, "scene3d: ${label} '${name}' が見つからない — 0（黒・透明）で読む"
            + "（tex3d: の名前は場面の textures に、ほかは project.json の textures に同名の宣言があるか確認）")

    /// 付けたのに使わない lightmap（Scene3d.Backend.lightmapWarning）を、理由と形ごとに 1 度だけ知らせる（lightmap を使わず今の式で描く。GL と同じ）。
    def warnUnusedLightmap(warnLog: TexWarnLog, i: Scene3d.Instance3d): Unit \ IO =
        Scene3d.Backend.lightmapWarning(i) |> Option.forEach(line ->
            warnSceneOnce(warnLog, "@lightmap:" + line + Mesh3d.contentHash(Scene3d.instanceFieldsOf(i)#mesh), line))

    /// uv の無い形に法線マップの材質が付いていたら、形ごとに 1 度だけ知らせる（法線マップは当てずに描く。GL と同じ）。
    def warnNormalMapWithoutUv(warnLog: TexWarnLog, f: Scene3d.InstanceFields): Unit \ IO =
        let wants = f#material |> Option.exists(m -> Option.nonEmpty(Scene3d.materialFieldsOf(m)#normalMap));
        if (not wants or Option.nonEmpty(Mesh3d.uvs(f#mesh))) ()
        else warnSceneOnce(warnLog, "@normal-map-uv:" + Mesh3d.contentHash(f#mesh),
            "scene3d: uv の無い形に法線マップの材質が付いている — 法線マップを当てずに描く（Mesh3d.withUvs か withBoxUvs で uv を付ける）")

    /// 鍵 key の知らせを 1 度だけ出す（文面は GL と同じ物を呼ぶ側が渡す）。3D の場面の知らせはどれもここを通す。
    def warnSceneOnce(warnLog: TexWarnLog, key: String, line: String): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Set.memberOf(key, Ref.get(warnLog))) ()
        else {
            Ref.put(Set.insert(key, Ref.get(warnLog)), warnLog);
            Log.warn(line)
        }
    }

    def warnTooManyMaterialTextures(warnLog: TexWarnLog, specName: String, count: Int32): Unit \ IO =
        if (count <= Scene3d.Backend.maxMaterialTextures()) ()
        else warnSceneOnce(warnLog, "@material-textures:" + specName,
            "scene3d: 材質 '${specName}' が読む絵の組が ${count} 組ある — ${Scene3d.Backend.maxMaterialTextures()} 組目より後ろは 0 で描く（材質の AO の絵が落ちると AO は 1 − strength の暗さになる）")

    /// 組み込みの放射テクスチャ（Render.lightAt / darkAt が引く）の表。作るのは
    /// drawables がその名前を実際に使うときだけ — 256×256 の画素計算を毎フレームの
    /// 描き出しに無条件で払わせない（描き出しの画素ループは既知の性能の池）。
    pub def builtinRadialImages(drawables: List[GameEngine.Drawable]): Map[String, BufferedImage] \ IO =
        let usedOf = name -> List.exists(d -> DrawCmd.textureOf(d) == name, drawables);
        let withEntry = (name: String, pixelsOf: Unit -> Vector[Int32],
                         acc: Map[String, BufferedImage]) ->
            if (usedOf(name)) Map.insert(name, imageOfArgb(RadialBuiltin.size(), pixelsOf()), acc)
            else acc;
        withEntry(RadialBuiltin.darkName(), _ -> RadialBuiltin.darkPixels(),
            withEntry(RadialBuiltin.lightName(), _ -> RadialBuiltin.lightPixels(), Map.empty()))

    /// ARGB 画素列（行優先・size×size）を BufferedImage へ敷き詰める。
    def imageOfArgb(size: Int32, pixels: Vector[Int32]): BufferedImage \ IO = region rc {
        let s = Int32.max(1i32, size);
        let image = new BufferedImage(s, s, 2i32);
        let buf: Array[Int32, rc] = Array.empty(rc, s * s);
        Array.forEachWithIndex((i, _) -> Array.put(Vector.get(i, pixels), i, buf), buf);
        image.setRGB(0i32, 0i32, s, s, buf, 0i32, s);
        image
    }

    /// texturePath の各エントリを ImageIO で読み込む。読めないものは飛ばす。
    /// indexed / grayscale 等の色モデルは RescaleOp（drawTextured の tint）が扱えないため、
    /// 一律 ARGB へ正規化する。
    pub def loadTextures(paths: Map[String, String]): Map[String, BufferedImage] \ IO =
        Map.foldLeftWithKey((acc, name, path) -> match loadTexture(path) {
            case Some(img) => Map.insert(name, img, acc)
            case None      => acc
        }, (Map.empty(): Map[String, BufferedImage]), paths)

    /// loadTextures のキャッシュ版。同じパスは 1 回だけ読む（読み方は loadTextures と同じ）。
    pub def loadTexturesCached(cache: TextureCache, paths: Map[String, String]): Map[String, BufferedImage] \ IO =
        Map.foldLeftWithKey((acc, name, path) -> match cachedTexture(cache, path) {
            case Some(img) => Map.insert(name, img, acc)
            case None      => acc
        }, (Map.empty(): Map[String, BufferedImage]), paths)
}
