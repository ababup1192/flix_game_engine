// DrawHash — 1 コマの「描く命令」と、命令に出ない描き出しの入力を、1 本の SHA-256 に畳む（純粋）。
//
// 鍵が同じなら SoftRaster が書く PNG は 1 バイトも違わない、を約束する物。RenderCache がこの鍵で
// 塗った PNG をキャッシュに入れ、同じ鍵のコマは塗らずに写す。鍵の中身の一覧は docs/render-cache.md。
//
// 命令（Drawable・PolygonRenderCmd・SurfaceCmd）が持つテクスチャやフォントは名前とパスだけなので、
// 命令だけを畳むと「画像を描き直したのに同じ」と言う。命令の外の入力は `Inputs`（ファイルの中身・
// pass の画像の画素・エンジンの fpkg・JVM と OS の指紋）として RenderCache が読んで渡す。
pub mod DrawHash {
    import java.util.Objects
    import java.io.BufferedOutputStream
    import java.io.ByteArrayOutputStream
    import java.io.DataOutputStream
    import java.io.OutputStream
    import java.lang.{Double => JDouble}
    import java.lang.{Object => JObject}
    import java.security.DigestOutputStream
    import java.security.MessageDigest
    import java.util.Collections
    import java.util.HexFormat
    import java.util.IdentityHashMap
    import java.util.{Map => JMap}

    /// 鍵の中身（SHA-256 の 16 進 64 字）。外から作らせない — 作れるのは computeKey だけ。
    enum Digest(String)

    /// 1 コマの鍵。比べるときは `toHex` の字で比べる。
    pub type alias Key = Digest

    /// 鍵を 16 進の字へ（キャッシュのファイル名・知らせに使う）。
    pub def toHex(key: Key): String = match key {
        case Digest.Digest(hex) => hex
    }

    /// PNG の書き方。同じ画素でも書き方でバイト列が違うので鍵に入れる。
    pub enum PngEncoding with Eq, ToString {
        /// SoftRaster.render* の書き方（いつもフルカラー）。
        case Plain
        /// Filmstrip.renderFrame の書き方（256 色以下なら PNG-8）。動画のコマ・GIF のコマ。
        case Filmstrip
    }

    /// 命令に出ない入力の指紋。RenderCache が IO で読んで渡す（ここでは読まない）。
    /// - engine: エンジンの fpkg の SHA-256。空なら鍵を作らない（SoftRaster の版が分からない）
    /// - runtime: JVM と OS（Java2D の文字と縁の塗りは JDK・OS で変わりうる）
    /// - files: パス → ファイルの中身の SHA-256（無いファイルは "missing"）。`filesOf` の全部が要る
    /// - images: pass などの描き出し済み画像（extraImages）の名前 → 画素の SHA-256
    pub type alias Inputs = {
        engine = String,
        runtime = String,
        files = Map[String, String],
        images = Map[String, String]
    }

    /// 1 コマの描き出しに入る、ファイル以外の全部（SoftRaster.renderToImage の引数と同じ物）。
    pub type alias Frame = {
        req = SoftRaster.RasterReq,
        surfaces = List[SoftRaster.SurfaceCmd],
        extraFonts = Map[String, SoftRaster.FontEntry],
        fontAntialias = SoftRaster.FontAntialias
    }

    /// このコマの命令が名前で引く絵（Drawable と絵つきの多角形のテクスチャ名・シェーダー面の tex 場・3D の場面のビルボードと材質の tex 場）。
    /// texturePath と extraImages のうち、鍵に入れるのはこの名前の物だけ。
    // WhyNot: texturePath の全部を入れない — 画像 1 枚を描き直すと、その画像を使わない絵まで
    // 全部塗り直しになる。引かない絵は SoftRaster が読んでも画素に出ない。
    pub def usedTextures(frame: Frame): Set[String] =
        let fromPolys = frame#req#polygons |> List.flatMap(p -> match p#texture {
            case None    => Nil
            case Some(t) => match t#alphaMask {
                case None    => t#name :: Nil
                case Some(m) => t#name :: m#texture :: Nil
            }
        });
        let fromDrawables = frame#req#drawables |> List.map(DrawCmd.textureOf)
            |> List.append(fromPolys) |> List.toSet;
        let fromSurfaces = frame#surfaces |> List.flatMap(sc -> ShaderDoc.texNames(sc#spec)) |> List.toSet;
        let fromBillboards = frame#req#scenes
            |> List.flatMap(c -> c#scene#billboards |> List.map(b -> Scene3d.billboardFieldsOf(b)#texture))
            |> List.toSet;
        let fromMaterials = frame#req#scenes |> List.flatMap(c -> Scene3d.instancesOf({ multiMeshes = Nil | c#scene }) |> List.flatMap(Scene3d.Backend.textureNamesOf)) |> List.toSet;
        let fromMultiMeshes = frame#req#scenes |> List.flatMap(c -> c#scene#multiMeshes |> List.flatMap(MultiMesh3d.textureNamesOf)) |> List.toSet;
        let fromEnvironment = frame#req#scenes |> List.flatMap(c -> Scene3d.Backend.environmentTextureNamesOf(c#scene)) |> List.toSet;
        Set.union(fromDrawables, Set.union(fromSurfaces, Set.union(fromBillboards, Set.union(fromMaterials, Set.union(fromMultiMeshes, fromEnvironment)))))

    /// 鍵を作るのに中身の指紋が要るファイル（引く絵・既定の TTF・追加の TTF）。
    pub def filesOf(frame: Frame): List[String] =
        let used = usedTextures(frame);
        let textures = frame#req#texturePath |> Map.filterWithKey((name, _) -> Set.memberOf(name, used)) |> Map.valuesOf;
        let fonts = frame#extraFonts |> Map.valuesOf |> List.map(e -> e#ttf);
        (frame#req#fontTtf :: textures ::: fonts) |> List.distinct

    /// 字のアトラスを畳んだバイト列の覚え（同じアトラスの値 → そのバイト列）。1 回の描き出しの間だけ持ち、
    /// コマごとに同じアトラスを畳み直さない。中身は外から作らせない（freshAtlasCache だけ）。
    // WhyNot: アトラスの中身（グリフの表）で引かない — 引くための比較が畳むのと同じだけかかる。値は変わらない
    // （Flix の record と Map）ので、同じ参照なら同じバイト列になる。参照が違えば畳み直すだけで鍵は変わらない。
    enum AtlasMemo(JMap[JObject, Array[Int8, Global]])

    /// 字のアトラスを畳んだバイト列の覚え。RenderCache の Session が 1 つ持つ。
    pub type alias AtlasCache = AtlasMemo

    /// 空の覚え（糸をまたいで使ってよい）。
    pub def freshAtlasCache(): AtlasCache \ IO =
        AtlasMemo.AtlasMemo(Collections.synchronizedMap(new IdentityHashMap()))

    /// 覚えておくアトラスの数の上限。超えたら空にしてから入れる（コマごとにアトラスを作り直す呼び側で膨らませない）。
    def atlasCacheLimit(): Int32 = 64

    /// 1 コマの鍵。`inputs` に要るファイルの指紋が欠けている・エンジンの指紋が空なら None（塗るしかない）。
    // WhyNot: パスそのものは畳まない — compare の基準は別の場所の worktree で描くので、パスを
    // 入れると同じ絵でも鍵が揃わない。絵に効くのは中身なので、中身の指紋だけを入れる。
    // WhyNot: 座標を丸めない — 丸めた幅の中で画素が動いても同じ鍵になり、偽の緑になる。
    pub def computeKey(inputs: Inputs, encoding: PngEncoding, frame: Frame): Option[Key] =
        unsafe IO { keyWith(None, inputs, encoding, frame) }

    /// computeKey と同じ鍵（ビット単位で同じ）を、アトラスを畳んだバイト列を `cache` から引いて作る。
    pub def computeKeyCached(cache: AtlasCache, inputs: Inputs, encoding: PngEncoding, frame: Frame): Option[Key] \ IO =
        keyWith(Some(cache), inputs, encoding, frame)

    def keyWith(cache: Option[AtlasCache], inputs: Inputs, encoding: PngEncoding, frame: Frame): Option[Key] \ IO =
        let missing = filesOf(frame) |> List.exists(p -> not Map.memberOf(p, inputs#files));
        if (String.isEmpty(inputs#engine) or missing) None
        else Some(Digest.Digest(digestOf(cache, inputs, encoding, frame)))

    // ── 畳む ─────────────────────────────────────────────
    // 型ごとに全部の欄を名前つきで受ける（閉じた record の match・enum の全引数）。描き出しの入力に
    // 欄が増えるとここがコンパイルで止まり、鍵に入れ忘れたまま偽の緑になるのを防ぐ。

    def digestOf(cache: Option[AtlasCache], inputs: Inputs, encoding: PngEncoding, frame: Frame): String \ IO =
        let md = MessageDigest.getInstance("SHA-256");
        let buffered = new BufferedOutputStream(new DigestOutputStream(OutputStream.nullOutputStream(), md), 65536i32);
        let out = new DataOutputStream(buffered);
        putStr(out, "fge-drawhash/2");
        putStr(out, encodingName(encoding));
        putStr(out, inputs#engine);
        putStr(out, inputs#runtime);
        let used = usedTextures(frame);
        putFrame(out, cache, inputs, used, frame);
        let images = inputs#images |> Map.filterWithKey((name, _) -> Set.memberOf(name, used));
        putSize(out, Map.size(images));
        images |> Map.forEach((name, sha) -> { putStr(out, name); putStr(out, sha) });
        out.flush();
        HexFormat.of().formatHex(md.digest())

    def encodingName(encoding: PngEncoding): String = match encoding {
        case PngEncoding.Plain     => "plain"
        case PngEncoding.Filmstrip => "filmstrip"
    }

    def putFrame(out: DataOutputStream, cache: Option[AtlasCache], inputs: Inputs, used: Set[String], frame: Frame): Unit \ IO = match frame {
        case { req = req, surfaces = surfaces, extraFonts = extraFonts, fontAntialias = fontAntialias } =>
            putReq(out, cache, inputs, used, req);
            putSize(out, List.length(surfaces));
            surfaces |> List.forEach(putSurface(out));
            putSize(out, Map.size(extraFonts));
            extraFonts |> Map.forEach((name, entry) -> { putStr(out, name); putFontEntry(out, cache, inputs, entry) });
            // 本ごとの縁の表は空でない時だけ鍵に入れる（表を使わない絵の鍵は表を足す前と同じ）。
            if (Map.isEmpty(fontAntialias)) ()
            else {
                putStr(out, "fontAntialias");
                putSize(out, Map.size(fontAntialias));
                fontAntialias |> Map.forEach((name, smooth) -> { putStr(out, name); putBool(out, smooth) })
            }
    }

    def putReq(out: DataOutputStream, cache: Option[AtlasCache], inputs: Inputs, used: Set[String], req: SoftRaster.RasterReq): Unit \ IO = match req {
        case { drawables = drawables, polygons = polygons, design = design, scale = scale,
               background = background, texturePath = texturePath, fontTtf = fontTtf,
               fontAtlas = fontAtlas, outPath = _outPath, shapeAntialias = shapeAntialias,
               textAntialias = textAntialias, scenes = scenes, generated = generated } =>
            putVec2(out, design);
            out.writeInt(scale);
            putColor(out, background);
            let textures = texturePath |> Map.filterWithKey((name, _) -> Set.memberOf(name, used));
            putSize(out, Map.size(textures));
            textures |> Map.forEach((name, path) -> { putStr(out, name); putFile(out, inputs, path) });
            putFile(out, inputs, fontTtf);
            putAtlasCached(out, cache, fontAtlas);
            putBool(out, shapeAntialias);
            putBool(out, textAntialias);
            putSize(out, List.length(drawables));
            drawables |> List.forEach(putDrawable(out));
            putSize(out, List.length(polygons));
            polygons |> List.forEach(putPolygon(out));
            // 3D の場面は空でない時だけ鍵に入れる（場面の無い絵の鍵は場面の欄を足す前と同じ）。
            if (List.isEmpty(scenes)) ()
            else {
                putStr(out, "scenes");
                putSize(out, List.length(scenes));
                scenes |> List.forEach(putScene3d(out))
            };
            // 作った絵（App.withGeneratedTextures）は、引く名前の物だけ名前と key と大きさを鍵に入れる（key は呼び手が中身ごとに替える約束）。
            // 作った絵の無い絵の鍵は、欄を足す前と同じ。
            // WhyNot: 画素を畳まない — 1 コマごとに全画素を SHA に通すと、cache で省きたい費用が鍵づくりで先に出る。
            let usedGenerated = generated |> List.filter(g -> Set.memberOf(g#name, used)) |> Sort.sortStableBy(g -> g#name);
            if (List.isEmpty(usedGenerated)) ()
            else {
                putStr(out, "generated");
                putSize(out, List.length(usedGenerated));
                usedGenerated |> List.forEach(g -> {
                    putStr(out, g#name);
                    putStr(out, g#key);
                    out.writeInt(g#image#width);
                    out.writeInt(g#image#height)
                })
            }
    }

    def putScene3d(out: DataOutputStream, cmd: Scene3d.RenderCmd): Unit \ IO = match cmd {
        case { at = at, clip = clip, scene = scene } =>
            putVec2(out, at);
            putClip(out, clip);
            putSceneCmd(out, scene)
    }

    def putSceneCmd(out: DataOutputStream, scene: Scene3d.Scene3dCmd): Unit \ IO = match scene {
        // WhyNot: Legacy の光で unitsPerMeter を鍵に入れない — 描き方を変えない値（m で受ける後がけが読むだけ）で、同じ絵が別の鍵になる。Physical の光では逆二乗が読むので入れる。
        // WhyNot: 集まりを別の印で書かない — 集まりは instances と同じ絵なので、中の物を instances の後ろに並べた場面と同じ鍵にする。
        // WhyNot: MultiMesh を 1 体ずつに開いて書かない — 撮りの毎コマに全部の体の Instance3d を作ることになる。鍵は instances に開いた場面と別の値になるが、比べるのは同じ版どうし。
        case { size = size, camera = camera, instances = _, groups = _, multiMeshes = multiMeshes, billboards = billboards, rayVolumes = rayVolumes, volumeDivisor = volumeDivisor,
               pointLights = pointLights, spotLights = spotLights, directionalLight = _, environment = environment,
               resolution = resolution, output = output, zIndex = zIndex, time = time, textures = textures, sky = sky, environmentMap = environmentMap, unitsPerMeter = unitsPerMeter,
               pointShadows = pointShadows, lightUnits = lightUnits, psx = psx, screenInputs = screenInputs, bakedShadows = bakedShadows, maxPointLights = _, shaderParams = shaderParams } =>
            out.writeDouble(time);
            putVec2(out, size);
            putCamera(out, camera);
            let instances = Scene3d.instancesOf({ multiMeshes = Nil | scene });
            putSize(out, List.length(instances));
            instances |> List.forEach(i -> putInstance(out, Scene3d.instanceFieldsOf(i)));
            // WhyNot: MultiMesh の無い場面に数（0）を書かない — 今までの場面の鍵が全部変わり、前の版と比べる撮り（テープ）が全部食い違う。
            if (List.isEmpty(multiMeshes)) () else {
                putSize(out, List.length(multiMeshes));
                multiMeshes |> List.forEach(mm -> putMultiMesh(out, MultiMesh3d.fieldsOf(mm)))
            };
            putSize(out, List.length(billboards));
            billboards |> List.forEach(b -> putBillboard(out, Scene3d.billboardFieldsOf(b)));
            putSize(out, List.length(pointLights));
            pointLights |> List.forEach(putPointLight(out));
            putSize(out, List.length(spotLights));
            spotLights |> List.forEach(putSpotLight(out));
            putEnvironment(out, environment);
            match resolution {
                case Scene3d.Resolution.Native => out.writeByte(0i32)
                case Scene3d.Resolution.Design => out.writeByte(1i32)
            };
            match output {
                case Scene3d.Output.Color    => out.writeByte(0i32)
                case Scene3d.Output.Depth(d) => out.writeByte(1i32); putF(out, d#near); putF(out, d#range)
            };
            out.writeInt(zIndex);
            putSceneTextures(out, textures);
            sky |> Option.forEach(putSky(out));
            environmentMap |> Option.forEach(putEnvironmentMap(out));
            Scene3d.Backend.directionalLightOf(scene) |> Option.forEach(putDirectionalLight(out));
            pointShadows |> Option.forEach(putPointShadowMap(out));
            // 既定の上限では設定追加前と同じハッシュを保ち、範囲外の指定は描画時と同じ値にそろえる。
            let limit = Scene3d.Backend.effectiveMaxPointLights(scene);
            if (limit < Scene3d.maxPointLights()) { out.writeByte(0x57); out.writeInt(limit) } else ();
            if (lightUnits == Scene3d.LightUnits.Physical) { out.writeByte(0x55); putF(out, unitsPerMeter) } else ();
            if (Scene3d.Psx.isOn(psx)) putPsx(out, psx) else ();
            if (Map.isEmpty(shaderParams)) () else {
                out.writeByte(0x59);
                putSize(out, Map.size(shaderParams));
                Map.forEach((name, v) -> { putStr(out, name); putF(out, v) }, shaderParams)
            };
            screenInputs |> Option.forEach(i -> putScreenInputs(out, Scene3d.screenInputsFieldsOf(i)));
            bakedShadows |> Option.forEach(b -> { out.writeByte(0x56); putStr(out, Scene3d.Internal.Baked.uidOf(b)) });
            if (List.isEmpty(rayVolumes)) () else {
                out.writeByte(0x72);
                if (volumeDivisor > 1) { out.writeByte(0x73); out.writeInt(Int32.min(8, volumeDivisor)) } else ();
                putSize(out,List.length(rayVolumes));
                rayVolumes |> List.forEach(v -> {
                    if (v#language == Scene3d.RayLanguage.Wgsl) {
                        out.writeByte(0x77); out.writeInt(v#seed);
                        putSize(out,Vector.length(v#parameters));
                        Vector.forEach(putF(out),v#parameters)
                    } else ();
                    putStr(out,v#source);
                    Mat4.toColumns(v#world) |> Vector.forEach(putF(out));
                    putVec3(out,v#low); putVec3(out,v#high);
                    putF(out,v#time); putF(out,v#density); putF(out,v#emission);
                    putColor(out,v#tint); out.writeInt(v#steps)
                })
            }
    }

    // WhyNot: 技の無い場面に印を書かない — 欄を足す前の鍵の字を保ち、キャッシュの PNG を塗り直させない。
    def putScreenInputs(out: DataOutputStream, f: Scene3d.ScreenInputsFields): Unit \ IO =
        out.writeByte(0x41);
        out.writeUTF(f#depth);
        putF(out, f#depthRange);
        f#ambientOcclusion |> Option.forEach(ao -> {
            out.writeByte(0x4f);
            putF(out, ao#radius); putF(out, ao#intensity); putF(out, ao#power); out.writeInt(ao#taps);
            putF(out, ao#thickness); putF(out, ao#scale); putF(out, ao#lightAffect)
        });
        f#show |> Option.forEach(_ -> out.writeByte(0x53));
        // WhyNot: 映り込みを辿る時に何も書かない — 欄を足す前の場面の鍵の字を保つ。
        if (f#reflections) () else out.writeByte(0x52)

    // WhyNot: PS1 風を切った場面に印を書かない — 欄を足す前の鍵の字を保ち、キャッシュの PNG を塗り直させない。
    def putPsx(out: DataOutputStream, look: Scene3d.PsxLook): Unit \ IO =
        out.writeByte(0x58);
        out.writeInt(Scene3d.Psx.colorDepthOf(look));
        out.writeInt(Scene3d.Psx.patternCode(look#dither));
        putF(out, Scene3d.Psx.ditherStrengthOf(look));
        putF(out, Scene3d.Psx.vertexSnapOf(look));
        putF(out, Scene3d.Psx.affineOf(look))

    // WhyNot: 点光源の影の無い場面・Legacy の光の場面に印を書かない — 欄を足す前の鍵の字を保ち、キャッシュの PNG を塗り直させない。
    //   ある時は印を先に書き、後ろの欄の中身と同じバイト列にならないようにする。
    def putPointShadowMap(out: DataOutputStream, m: Scene3d.PointShadowMap): Unit \ IO =
        out.writeByte(0x50);
        out.writeInt(m#maxShadowedLights);
        out.writeInt(m#mapSize);
        putF(out, m#bias);
        putF(out, m#normalBias);
        out.writeInt(m#pcfRadius);
        putF(out, m#strength)

    // WhyNot: 太陽の無い場面に印を書かない — directionalLight の欄を足す前の鍵の字を保ち、太陽の無い場面のキャッシュの PNG を塗り直させない。
    // 使わない太陽（directionalLightOf が None）も書かない: 太陽なしと同じ絵なので、同じ鍵にして使い回す。
    def putDirectionalLight(out: DataOutputStream, l: Scene3d.DirectionalLight): Unit \ IO =
        out.writeByte(0x53);
        putVec3(out, l#direction);
        putColor(out, l#color);
        putF(out, l#intensity);
        match l#shadow {
            case None    => out.writeByte(0i32)
            case Some(s) =>
                out.writeByte(1i32);
                out.writeInt(s#mapSize);
                putF(out, s#bias);
                putF(out, s#normalBias);
                out.writeInt(s#pcfRadius);
                putF(out, s#strength);
                putF(out, s#distance);
                putF(out, s#casterReach);
                // WhyNot: 0（既定）の時に何も書かない — 欄を足す前の太陽の鍵の字を保ち、前からの描き出しのキャッシュを塗り直させない。
                if (s#snapCells != 0) { out.writeByte(0x47); out.writeInt(s#snapCells) } else ();
                if (s#softness > 0.0) { out.writeByte(0x53); putF(out, s#softness) } else ()
        }

    // WhyNot: 環境マップの無い場面に印を書かない — environmentMap の欄を足す前の鍵の字を保ち、環境マップの無い場面のキャッシュの PNG を塗り直させない。
    // 絵の名前は中身の指紋（Texture3d.contentHash）から決まるので、名前を書けば絵の中身まで鍵に入る。
    def putEnvironmentMap(out: DataOutputStream, e: Scene3d.EnvironmentMap): Unit \ IO =
        let f = Scene3d.environmentMapFieldsOf(e);
        out.writeByte(0x45);
        putStr(out, f#texture);
        putF(out, Scene3d.Backend.environmentIntensityOf(e));
        out.writeByte(if (f#asBackground) 1i32 else 0i32);
        match f#box {
            case None    => out.writeByte(0i32)
            case Some(b) => out.writeByte(1i32); putVec3(out, b#min); putVec3(out, b#max); putVec3(out, b#center)
        };
        putSkyIrradiance(out, e)

    /// 景色の拡散の光の割合と渡した係数（割合 0 は何も書かない）。絵から求めた係数は絵の中身の鍵で足りる。
    // WhyNot: 割合 0 の時も書かない — 景色の拡散を使わない場面の鍵の字を変えない（比べる描き出しの PNG を塗り直さない）。
    def putSkyIrradiance(out: DataOutputStream, e: Scene3d.EnvironmentMap): Unit \ IO =
        let fields = Scene3d.environmentMapFieldsOf(e);
        let k = fields#skyContribution;
        if (k <= 0.0) ()
        else {
            out.writeByte(0x53);
            putF(out, k);
            fields#irradiance |> Option.forEach(sh -> SphericalHarmonics.coefficientsOf(sh) |> List.forEach(c -> putVec3(out, c)))
        }

    // WhyNot: 空の無い場面に印を書かない — sky の欄を足す前の鍵の字を保ち、空の無い場面のキャッシュの PNG を塗り直させない。
    def putSky(out: DataOutputStream, sky: Scene3d.Sky3d): Unit \ IO =
        let f = Scene3d.skyFieldsOf(sky);
        out.writeByte(0x53);
        putColor(out, f#zenith);
        putColor(out, f#horizon);
        putColor(out, f#ground);
        putF(out, f#curve);
        // WhyNot: 太陽の無い空に何も書かない — 欄を足す前の空の鍵の字を保ち、前からの描き出しのキャッシュを塗り直させない。
        f#sun |> Option.forEach(sun -> {
            out.writeByte(0x55);
            putVec3(out, sun#direction);
            putF(out, sun#angularDiameter);
            putColor(out, sun#color);
            putF(out, sun#intensity);
            putF(out, sun#glow);
            putF(out, sun#glowSpread)
        })

    // WhyNot: 絵の無い場面にも数を書かない — textures の欄を足す前の鍵の字を保ち、絵の無い場面のキャッシュの PNG を塗り直させない。
    // WhyNot: 画素を畳まない — 中身の SHA-256（Texture3d.contentSha256）が中身の代わりになる。
    // WhyNot: Texture3d.contentHash を書かない — 64 bit のハッシュで、違う画素が同じ鍵になりうる（描き手の表は引き当てた後に画素を比べるが、この鍵には確かめの道が無い）。
    def putSceneTextures(out: DataOutputStream, textures: List[Texture3d.Texture3d]): Unit \ IO =
        if (List.isEmpty(textures)) ()
        else {
            out.writeByte(0x54);
            putSize(out, List.length(textures));
            textures |> List.forEach(t -> putStr(out, Texture3d.contentSha256(t)))
        }

    def putCamera(out: DataOutputStream, c: Camera3d.Camera3d): Unit \ IO = match c {
        case { eye = eye, yaw = yaw, pitch = pitch, fovY = fovY, near = near, far = far, lensShift = lensShift, roll = roll } =>
            putVec3(out, eye);
            (yaw :: pitch :: fovY :: near :: far :: Nil) |> List.forEach(putF(out));
            // WhyNot: 0 の時に書くと、レンズシフトを使わない場面の鍵が全部変わり、描き出しのキャッシュとテープの指紋が外れる。
            if (lensShift#x == 0.0 and lensShift#y == 0.0) ()
            else {
                out.writeByte(0x4c);
                putF(out, lensShift#x);
                putF(out, lensShift#y)
            };
            // WhyNot: レンズシフトと同じく、0 の時に書くと傾けない場面の鍵が全部変わる。
            if (roll == 0.0) ()
            else {
                out.writeByte(0x52);
                putF(out, roll)
            }
    }

    // WhyNot: メッシュの頂点を畳まない — 中身の SHA-256（Mesh3d.contentSha256）が中身の代わりになる（Mesh3d.contentHash は 64 bit で確かめの道が無い）。
    // WhyNot: 置いた物の名前（Scene3d.withName）を鍵に書かない — 絵に出ず、名前を付けただけで 3D の描き出しのキャッシュが全部描き直しになる。
    def putMultiMesh(out: DataOutputStream, r: MultiMesh3d.MultiMeshFields): Unit \ IO =
        putStr(out, Mesh3d.contentSha256(r#mesh));
        putSize(out, Vector.length(r#transforms));
        r#transforms |> Vector.forEach(putF(out));
        match r#colors {
            case None    => out.writeByte(0i32)
            case Some(c) => out.writeByte(1i32); putSize(out, Vector.length(c)); c |> Vector.forEach(putF(out))
        };
        match r#material {
            case None    => out.writeByte(0i32)
            case Some(m) => out.writeByte(1i32); putMaterial(out, m)
        };
        // WhyNot: 真の時は書かない — 今までの場面の鍵が全部変わり、前の版と比べる撮り（テープ）が全部食い違う（putSceneCmd の instance の castShadows と同じ）。
        if (r#castShadows) () else out.writeByte(0i32)

    def putInstance(out: DataOutputStream, i: Scene3d.InstanceFields): Unit \ IO = match i {
        case { mesh = mesh, world = world, tint = tint, material = material, pose = pose, lightmap = _, name = _, ditherOpacity = ditherOpacity, castShadows = castShadows } =>
            putStr(out, Mesh3d.contentSha256(mesh));
            Mat4.toColumns(world) |> Vector.forEach(putF(out));
            putColor(out, tint);
            match material {
                case None    => out.writeByte(0i32)
                case Some(m) => out.writeByte(1i32); putMaterial(out, m)
            };
            putPose(out, pose);
            putLightmap(out, Scene3d.Backend.lightmapOfFields(i));
            // WhyNot: 1（既定）の時に何も書かない — 欄を足す前の置いた物の鍵の字を保ち、前からの描き出しのキャッシュを塗り直させない。
            if (ditherOpacity != 1.0) { out.writeByte(0x64); putF(out, ditherOpacity) } else ();
            // WhyNot: 真（既定）の時に何も書かない — 欄を足す前の置いた物の鍵の字を保つ。偽は影の地図の絵が変わるので鍵を変える。
            if (castShadows) () else out.writeByte(0x73)
    }

    // WhyNot: None にも印のバイトを書かない — lightmap の欄を足す前の鍵の字を保ち、lightmap の無い場面のキャッシュの PNG を塗り直させない。
    // WhyNot: 付けた lightmap の欄でなく lightmapOfFields を書く — 使わない lightmap（骨つき・2 本目の uv 無し）は絵に出ないので鍵も変えない。
    def putLightmap(out: DataOutputStream, lightmap: Option[Scene3d.Lightmap]): Unit \ IO = match lightmap {
        case None => ()
        case Some({ texture = texture, colorSpace = colorSpace, intensity = intensity, maxLevels = maxLevels, uvRect = uvRect }) =>
            out.writeByte(0x4c);
            putStr(out, texture);
            putStr(out, ToString.toString(colorSpace));
            putF(out, intensity);
            out.writeInt(maxLevels);
            // WhyNot: 絵の全部の矩形（既定）を書かない — 矩形を足す前の lightmap の物の鍵の字を保つ（比べる描き出しの PNG を塗り直させない）。
            if (Scene3d.Internal.LightmapRect.isWhole(uvRect)) ()
            else { out.writeByte(0x52); putF(out, uvRect#position#x); putF(out, uvRect#position#y); putF(out, uvRect#size#x); putF(out, uvRect#size#y) }
    }

    // WhyNot: None にも印のバイトを書かない — pose の欄を足す前の鍵の字を保ち、ジョイントの無い場面のキャッシュの PNG を塗り直させない。
    // WhyNot: skinningOf で落とす（バインドポーズで描く）pose も行列のまま書く — 落とすかは形と照らす判定で、鍵が別になるだけで絵は誤らない。
    def putPose(out: DataOutputStream, pose: Option[Pose3d.Pose3d]): Unit \ IO = match pose {
        case None => ()
        case Some(p) =>
            out.writeByte(1i32);
            putSize(out, Pose3d.jointCount(p));
            Pose3d.jointMatrices(p) |> Vector.forEach(m -> Mat4.toColumns(m) |> Vector.forEach(putF(out)))
    }

    // WhyNot: 法線マップの無い材質と Repeat にも印を書かない — 欄を足す前の鍵の字を保ち、前からある材質のキャッシュの PNG を塗り直させない。
    // WhyNot: shaderHash と texReads を書かない — spec と emission から導く値で、その 2 つは下で全部書いている。書くと 3D の描き出しのキャッシュが全部描き直しになる。
    def putMaterial(out: DataOutputStream, m: Scene3d.Material3d): Unit \ IO = match Scene3d.materialFieldsOf(m) {
        case { spec = spec, params = params, cutout = cutout, emission = emission, normalMap = normalMap, heightDepth = heightDepth, wrap = wrap,
               blend = blend, doubleSided = doubleSided, emissionIntensity = emissionIntensity,
               metallicRoughness = metallicRoughness, metallicRoughnessShade = metallicRoughnessShade, shaderHash = _, texReads = _, maxMipLevels = maxMipLevels,
               screenAoOnBlend = screenAoOnBlend, decal = _, occlusion = _, cutoutThreshold = cutoutThreshold, worldPositionOffset = _, normalFlows = normalFlows, seesThrough = _, readsOffset = _, reflections = reflections, thinSheet = thinSheet, transmissionFresnel = transmissionFresnel, clearcoat = clearcoat, bumpField = bumpField } =>
            putStr(out, ToString.toString(ShaderJson.toJson(spec)));
            bumpField |> Option.forEach(bf -> { out.writeByte(0x42); putF(out, bf#strength); putStr(out, ToString.toString(ShaderJson.toJson(shadeSpec(ShaderDoc.Shade.Rgb({ r = bf#height, g = ShaderDoc.Field.Const(0.0), b = ShaderDoc.Field.Const(0.0) }))))) });
            putSize(out, Map.size(params));
            params |> Map.forEach((name, v) -> { putStr(out, name); putF(out, v) });
            putBool(out, cutout);
            // WhyNot: 既定の 0.5 と cutout でない材質に何も書かない — 欄を足す前の材質の鍵の字を保つ。
            if (cutout and cutoutThreshold != Scene3d.Backend.defaultCutoutThreshold()) { out.writeByte(0x54); putF(out, cutoutThreshold) } else ();
            match emission {
                case None        => out.writeByte(0i32)
                case Some(shade) => out.writeByte(1i32); putStr(out, ToString.toString(ShaderJson.toJson(shadeSpec(shade))))
            };
            if (heightDepth != 0.0) { out.writeByte(0x48); putF(out, heightDepth) } else ();
            normalMap |> Option.forEach(n -> { out.writeByte(0x4e); putStr(out, n#texture); putF(out, n#strength) });
            if (wrap == Scene3d.Wrap.Clamp) out.writeByte(0x43) else ();
            // WhyNot: 偽の時に何も書かない — 欄を足す前の材質の鍵の字を保つ（不透明・表だけの材質のキャッシュを塗り直させない）。
            if (blend) out.writeByte(0x42) else ();
            if (doubleSided) out.writeByte(0x44) else ();
            if (emissionIntensity != 1.0) { out.writeByte(0x45); putF(out, emissionIntensity) } else ();
            // WhyNot: 値（metallic・roughness）をここで書かない — params に入っていて上で書いてある。絵の有無と名前だけを足す。
            metallicRoughness |> Option.forEach(mr -> { out.writeByte(0x4d); putStr(out, Option.getWithDefault("", mr#texture)) });
            // WhyNot: 値や絵 1 枚から作った shade（metallicRoughness が Some）を書かない — 中身は上の値と絵の名前で決まり、前からの材質の鍵の字を保つ。
            //   withMetallicRoughnessShade の shade だけは metallicRoughness が None で、木を書かないと shade だけ替えた材質が塗り直されない。
            if (Option.isEmpty(metallicRoughness)) metallicRoughnessShade |> Option.forEach(shade -> { out.writeByte(0x6d); putStr(out, ToString.toString(ShaderJson.toJson(shadeSpec(shade)))) }) else ();
            if (maxMipLevels != Int32.maxValue()) { out.writeByte(0x4c); out.writeInt(maxMipLevels) } else ();
            // WhyNot: decal の旗を書かない — 旗を立てるのはデカールの板だけで、同じ板は screenAoOnBlend も立つので上の 1 バイトで区別が付く。書くと前からのデカールのキャッシュを塗り直させる。
            if (screenAoOnBlend) out.writeByte(0x61) else ();
            // WhyNot: 風の無い材質に何も書かない — 欄を足す前の材質の鍵の字を保つ。
            Scene3d.windOf(m) |> Option.forEach(w -> { out.writeByte(0x57); Scene3d.Internal.Wind.valuesOf(w) |> Vector.forEach(putF(out)) });
            Scene3d.wavesOf(m) |> Option.forEach(w -> { out.writeByte(0x77); Scene3d.Internal.Wind.waveValuesOf(w) |> Vector.forEach(putF(out)) });
            // WhyNot: 流れの無い材質に何も書かない — 欄を足す前の材質の鍵の字を保つ。時刻は場面の鍵が書くので、ここは scroll を含む時刻 0 の値の並びを書く。
            normalFlows |> Option.forEach(_ -> { out.writeByte(0x46); Scene3d.Internal.NormalLayers.keyOf(Scene3d.materialFieldsOf(m)) |> List.forEach(putF(out)) });
            // WhyNot: 環境マップの時に何も書かない — 欄を足す前の材質の鍵の字を保つ。
            if (reflections == Scene3d.Reflections.ScreenSpace and Option.nonEmpty(metallicRoughnessShade)) out.writeByte(0x53) else ();
            // WhyNot: 偽の時に何も書かない — 欄を足す前の材質の鍵の字を保つ。
            if (thinSheet) out.writeByte(0x73) else ();
            if (transmissionFresnel) out.writeByte(0x74) else ();
            // WhyNot: クリアコートの無い材質に何も書かない — 欄を足す前の材質の鍵の字を保つ。
            if (Option.nonEmpty(metallicRoughnessShade)) clearcoat |> Option.forEach(c -> if (c#strength > 0.0) { out.writeByte(0x63); putF(out, c#strength); putF(out, c#roughness) } else ()) else ()
    }

    /// Shade を 1 枚の Spec の Out に包む（JSON に書く口が Spec にしか無いため）。
    def shadeSpec(shade: ShaderDoc.Shade): ShaderDoc.Spec =
        { name = "emission", cycleRate = 0.0, bindings = Nil,
          out = ShaderDoc.Out.Fill({ shade = shade, alpha = ShaderDoc.Field.Const(1.0) }) }

    def putBillboard(out: DataOutputStream, b: Scene3d.BillboardFields): Unit \ IO = match b {
        case { texture = texture, sourceRect = sourceRect, position = position, size = size,
               anchor = anchor, tint = tint, lit = lit, castShadows = castShadows, receiveShadows = receiveShadows, shadowCasterScale = scale } =>
            putStr(out, texture);
            putRect(out, sourceRect);
            putVec3(out, position);
            putVec2(out, size);
            putVec2(out, anchor);
            putColor(out, tint);
            putBool(out, lit);
            // WhyNot: 偽の時に何も書かない — 欄を足す前のビルボードの鍵の字を保つ（影の欄の無い場面のキャッシュを塗り直させない）。
            if (castShadows) out.writeByte(0x63) else ();
            if (lit and receiveShadows) out.writeByte(0x72) else ();
            if (castShadows and (scale#x != 1.0 or scale#y != 1.0)) { out.writeByte(0x73); putVec2(out, scale) } else ()
    }

    def putPointLight(out: DataOutputStream, l: Scene3d.PointLight): Unit \ IO = match l {
        case { position = position, color = color, intensity = intensity, range = range } =>
            putVec3(out, position);
            putColor(out, color);
            putF(out, intensity);
            putF(out, range)
    }

    def putSpotLight(out: DataOutputStream, l: Scene3d.SpotLight): Unit \ IO = match l {
        case { position = position, target = target, fovY = fovY, innerFovY = innerFovY, color = color, intensity = intensity,
               range = range, shadow = shadow } =>
            putVec3(out, position);
            putVec3(out, target);
            putF(out, fovY);
            putColor(out, color);
            putF(out, intensity);
            putF(out, range);
            match shadow {
                case None => out.writeByte(0i32)
                case Some({ mapSize = mapSize, bias = bias, pcfRadius = pcfRadius, strength = strength }) =>
                    out.writeByte(1i32);
                    out.writeInt(mapSize);
                    putF(out, bias);
                    out.writeInt(pcfRadius);
                    putF(out, strength)
            };
            putSpotInner(out, innerFovY)
    }

    // WhyNot: None にも印のバイトを書かない — innerFovY の欄を足す前の鍵の字を保ち、使わない場面のキャッシュの PNG を塗り直させない。
    def putSpotInner(out: DataOutputStream, innerFovY: Option[Float64]): Unit \ IO = match innerFovY {
        case None    => ()
        case Some(a) =>
            out.writeByte(0x49);
            putF(out, a)
    }

    def putEnvironment(out: DataOutputStream, e: Scene3d.Environment3d): Unit \ IO = match e {
        case { ambient = ambient, hemisphere = hemisphere, toonSteps = toonSteps, fog = fog, background = background } =>
            putColor(out, ambient);
            putF(out, hemisphere);
            out.writeInt(toonSteps);
            match fog {
                case None    => out.writeByte(0i32)
                case Some({ color = color, near = near, far = far }) =>
                    out.writeByte(1i32); putColor(out, color); putF(out, near); putF(out, far)
            };
            match background {
                case None    => out.writeByte(0i32)
                case Some(c) => out.writeByte(1i32); putColor(out, c)
            }
    }

    def putVec3(out: DataOutputStream, v: Vec3.Vec3): Unit \ IO = match v {
        case { x = x, y = y, z = z } => putF(out, x); putF(out, y); putF(out, z)
    }

    def putFile(out: DataOutputStream, inputs: Inputs, path: String): Unit \ IO =
        putStr(out, Map.get(path, inputs#files) |> Option.getWithDefault("missing"))

    def putDrawable(out: DataOutputStream, d: GameEngine.Drawable): Unit \ IO =
        let DrawCmd.Drawable.Drawable(tex, px, py, sx, sy, rot,
                                      cr, cg, cb, a, cen,
                                      uox, uoy, usx, usy, z,
                                      style, clip, blend, mask, sq, layer) = d;
        putStr(out, tex);
        (px :: py :: sx :: sy :: rot :: cr :: cg :: cb :: a :: uox :: uoy :: usx :: usy :: Nil)
            |> List.forEach(putF(out));
        putBool(out, cen);
        out.writeInt(z);
        putStyle(out, style);
        putClip(out, clip);
        putBlend(out, blend);
        putPaths(out, mask);
        // WhyNot: 1.0 の時も書かない — 書くと squashY を使わない場面の鍵まで全部変わり、前の版の記録と比べられなくなる。
        if (sq != 1.0) { putStr(out, "squashY"); putF(out, sq) } else ();
        // 層の無い絵の鍵は変えない（squashY と同じ理由）。
        match DrawCmd.layerNumbers(layer) {
            case Nil     => ()
            case numbers => putStr(out, "layer"); List.forEach(putF(out), numbers)
        }

    def putStyle(out: DataOutputStream, style: Option[DrawCmd.BoxStyle]): Unit \ IO = match style {
        case None => out.writeByte(0i32)
        case Some(DrawCmd.BoxStyle.BoxStyle(rad, bw, br, bg, bb, ba,
                                            sr, sg, sb, sa, sw, sp, sd,
                                            kr, kg, kb, ka, kc)) =>
            out.writeByte(1i32);
            (rad :: bw :: br :: bg :: bb :: ba :: sr :: sg :: sb :: sa :: sw :: sp :: kr :: kg :: kb :: ka :: kc :: Nil)
                |> List.forEach(putF(out));
            out.writeInt(sd)
    }

    def putPolygon(out: DataOutputStream, p: GameEngine.PolygonRenderCmd): Unit \ IO = match p {
        case { vertices = vertices, color = color, alpha = alpha, zIndex = zIndex,
               clip = clip, blend = blend, grad = grad, triangles = triangles, texture = texture } =>
            putPath(out, vertices);
            putColor(out, color);
            putF(out, alpha);
            out.writeInt(zIndex);
            putClip(out, clip);
            putBlend(out, blend);
            // Some(Nil) と None は SoftRaster で縁の写りが違うので、別の字にする。
            match grad {
                case None        => out.writeByte(0i32)
                case Some(tints) =>
                    out.writeByte(1i32);
                    putSize(out, List.length(tints));
                    tints |> List.forEach(t -> match t {
                        case { color = c, alpha = ta } => putColor(out, c); putF(out, ta)
                    })
            };
            // 絵つきの時だけ、三角形の割り方も絵の貼り方を決めるので鍵に入れる（単色は割り方で絵が変わらない）。
            // WhyNot: 絵の無い時に 0 の字を書かない — 欄を足す前のコマの鍵が全部変わり、キャッシュの PNG を全部塗り直す。
            match texture {
                case None      => ()
                case Some(tex) =>
                    out.writeByte(2i32);
                    putStr(out, tex#name);
                    putPath(out, tex#uvs);
                    let order = Option.getWithDefault(Vector.empty(), triangles);
                    putSize(out, Vector.length(order));
                    Vector.forEach(i -> out.writeInt(i), order);
                    // 既定値（alphaOnly=false・alphaMask=None）は書かず、既存キャッシュの鍵を変えない。
                    if (tex#alphaOnly) { out.writeByte(3i32) } else ();
                    match tex#alphaMask {
                        case None    => ()
                        case Some(m) =>
                            out.writeByte(4i32);
                            putStr(out, m#texture);
                            putRect(out, m#uvRect);
                            out.writeByte(match m#channel {
                                case DrawCmd.MaskChannel.Red   => 0i32
                                case DrawCmd.MaskChannel.Green => 1i32
                                case DrawCmd.MaskChannel.Blue  => 2i32
                            });
                            out.writeByte(match m#mode {
                                case DrawCmd.MaskMode.Normal   => 0i32
                                case DrawCmd.MaskMode.Inverted => 1i32
                            })
                    }
            }
    }

    def putSurface(out: DataOutputStream, s: SoftRaster.SurfaceCmd): Unit \ IO = match s {
        case { rect = rect, spec = spec, time = time, mask = mask, zIndex = zIndex, blend = blend } =>
            putRect(out, rect);
            // WhyNot: Spec を自前で畳まない — Field は 40 近い case の再帰 enum で、写しを持つと
            // case が増えた時に鍵だけ置き去りになる。往復テストのある正規の JSON に任せる。
            putStr(out, ToString.toString(ShaderJson.toJson(spec)));
            putF(out, time);
            putPaths(out, mask);
            out.writeInt(zIndex);
            putBlend(out, blend)
    }

    def putFontEntry(out: DataOutputStream, cache: Option[AtlasCache], inputs: Inputs, entry: SoftRaster.FontEntry): Unit \ IO = match entry {
        case { ttf = ttf, atlas = atlas } => putFile(out, inputs, ttf); putAtlasCached(out, cache, atlas)
    }

    /// putAtlas と同じバイト列を書く。覚えにあればそのバイト列を、無ければ畳んでから覚えて書く。
    def putAtlasCached(out: DataOutputStream, cache: Option[AtlasCache], atlas: FontAtlas): Unit \ IO = match cache {
        case None                         => putAtlas(out, atlas)
        case Some(AtlasMemo.AtlasMemo(m)) =>
            let ref: JObject = unchecked_cast(atlas as JObject);
            let hit: Array[Int8, Global] = m.get(ref);
            let bytes = if (not Objects.isNull(hit)) hit else {
                let buf = new ByteArrayOutputStream();
                let tmp = new DataOutputStream(buf);
                putAtlas(tmp, atlas);
                tmp.flush();
                let fresh = buf.toByteArray();
                if (m.size() >= atlasCacheLimit()) m.clear() else ();
                discard m.put(ref, fresh);
                fresh
            };
            out.write(bytes, 0, Array.length(bytes))
    }

    def putAtlas(out: DataOutputStream, atlas: FontAtlas): Unit \ IO = match atlas {
        case { textureName = textureName, fontSize = fontSize, textureSize = textureSize,
               ascent = ascent, descent = descent, lineGap = lineGap, effectRange = _, glyphs = glyphs } =>
            putStr(out, textureName);
            (fontSize :: textureSize :: ascent :: descent :: lineGap :: Nil) |> List.forEach(putF(out));
            putSize(out, Map.size(glyphs));
            glyphs |> Map.forEach((codepoint, g) -> { out.writeInt(codepoint); putGlyph(out, g) })
    }

    def putGlyph(out: DataOutputStream, g: TextLayout.GlyphMetrics): Unit \ IO = match g {
        case { xOff = xOff, yOff = yOff, glyphW = glyphW, glyphH = glyphH, advance = advance,
               s0 = s0, t0 = t0, s1 = s1, t1 = t1 } =>
            (xOff :: yOff :: glyphW :: glyphH :: advance :: s0 :: t0 :: s1 :: t1 :: Nil) |> List.forEach(putF(out))
    }

    def putBlend(out: DataOutputStream, blend: DrawCmd.BlendMode): Unit \ IO = match blend {
        case DrawCmd.BlendMode.Normal   => out.writeByte(0i32)
        case DrawCmd.BlendMode.Add      => out.writeByte(1i32)
        case DrawCmd.BlendMode.Multiply => out.writeByte(2i32)
    }

    def putClip(out: DataOutputStream, clip: Option[Rect2.Rect2]): Unit \ IO = match clip {
        case None    => out.writeByte(0i32)
        case Some(r) => out.writeByte(1i32); putRect(out, r)
    }

    def putRect(out: DataOutputStream, r: Rect2.Rect2): Unit \ IO = match r {
        case { position = position, size = size } => putVec2(out, position); putVec2(out, size)
    }

    def putPaths(out: DataOutputStream, paths: List[List[Vec2.Vec2]]): Unit \ IO =
        putSize(out, List.length(paths));
        paths |> List.forEach(putPath(out))

    def putPath(out: DataOutputStream, path: List[Vec2.Vec2]): Unit \ IO =
        putSize(out, List.length(path));
        path |> List.forEach(putVec2(out))

    def putVec2(out: DataOutputStream, v: Vec2.Vec2): Unit \ IO = match v {
        case { x = x, y = y } => putF(out, x); putF(out, y)
    }

    def putColor(out: DataOutputStream, c: Color): Unit \ IO = match c {
        case { r = r, g = g, b = b } => putF(out, r); putF(out, g); putF(out, b)
    }

    // ── 基本の値 ─────────────────────────────────────────
    // 字と列は長さを先に書く（"ab"+"c" と "a"+"bc" を別の鍵にする）。

    def putF(out: DataOutputStream, x: Float64): Unit \ IO = out.writeLong(JDouble.doubleToLongBits(x))

    def putBool(out: DataOutputStream, b: Bool): Unit \ IO = out.writeByte(if (b) 1i32 else 0i32)

    def putSize(out: DataOutputStream, n: Int32): Unit \ IO = out.writeInt(n)

    def putStr(out: DataOutputStream, s: String): Unit \ IO =
        let bytes = s.getBytes("UTF-8");
        out.writeInt(Array.length(bytes));
        out.write(bytes, 0, Array.length(bytes))
}
