// ProjectLoader — project.json を読み込んで engine 起動用の設定 + scene ファイル列挙を提供する。
//
// project.json は engine / examples が共通で読む唯一の真実 (single source of truth)。
// engine（契約層）に置くことで、バックエンド（render_gl）やゲームのどこからも import できる。
//
// スキーマ (engine の `GameEngine.EngineConfig` と完全一致):
//
//   {
//     "title": String,
//     "designWidth": Int, "designHeight": Int,
//     "windowWidth": Int, "windowHeight": Int,
//     "clearColor": {"r": Float, "g": Float, "b": Float},
//     "maxDeltaTime": Float,
//     "scene3dTextureBudgetMB": Int,   （任意。3D の場面の絵を GPU に持つ量の上限。既定 256）
//     "scene3dTextureBudgetCount": Int,（任意。3D の場面の絵を GPU に持つ枚数の上限。既定 64）
//     "textures": [{"name": String, "path": String, "hasAlpha": Bool}, ...],
//     "fonts":    [{"name": String, "path": String, "fontSize": Float, "effectRange": Float（任意・0〜0.5）}, ...],
//     "sounds":   [{"name": String, "path": String, "looping": Bool}, ...],
//     "web": { "portraitDesign": {"width": Int, "minHeight": Int, "maxHeight": Int} }
//                                      （任意。縦に持って開いた時の design。Project#portraitDesign へ。ほかの web の欄は書き出しの道具が読む）
//     "gltf": {"pbr": Bool, "vertexColors": Bool, "occlusion": Bool, "maxTextureSide": Int, "maxNormalSide": Int}
//                                      （任意。glb の読み方。Project#gltf へ。無い欄は Gltf.defaultLoadOptions）
//   }
//
// 画像・フォント・サウンドのパスは project root からの相対で記述する。
// IDE は (Java 起動時の) CWD と無関係に動かしたいため、rootDir + relative の絶対パス
// 文字列に書き換えてから返す。examples は CWD = project root で動くので rootDir = "." を
// 渡す慣習。

pub mod ProjectLoader {
    use Util.Json.Json.{JObject, JArray, JString, JNumber, JBool}
    use Util.Json.JsonError
    use Util.Json.JsonError.JsonError.Decode
    use Util.Json.JsonError.DecodeErrorKind.TypeMismatch
    use Util.Json.JsonPath

    /// project.json から組み立てた、engine 起動に渡すための設定。
    /// shape は engine の `GameEngine.EngineConfig` と完全一致させてあり、
    /// Flix の structural record により `LwjglLayer.withLwjgl` 等にそのまま渡せる。
    /// project.json に任意キー `windowScale`(>0) があれば、windowWidth/windowHeight より
    /// 優先して window = design × scale をロード時に解決する（buildProject 参照）。
    pub type alias ProjectConfig = {
        rootDir         = String,
        glyphs          = String,
        designWidth     = Int32,
        designHeight    = Int32,
        windowWidth     = Int32,
        windowHeight    = Int32,
        title           = String,
        textureManifest = List[{name = String, path = String, hasAlpha = Bool}],
        fontManifest    = List[{name = String, path = String, fontSize = Float64, effectRange = Option[Float64], antialias = Bool}],
        soundManifest   = List[{name = String, path = String, looping = Bool}],
        clearColor      = Color,
        maxDeltaTime    = Float64,
        scene3dTextureBudgetMB = Int32,
        scene3dTextureBudgetCount = Int32
    }

    /// 読み込み結果。シーンは別途 `findSceneFiles` で列挙する。
    /// portraitDesign = web.portraitDesign（縦に持って開いた時の design の決め方。書いていなければ None = いつも横の design）・
    /// gltf = glb の読み方（"gltf" の欄。書いていなければ Gltf.defaultLoadOptions）。
    pub type alias Project = {
        rootDir = String,
        config  = ProjectConfig,
        portraitDesign = Option[PortraitDesign],
        landscapeDesign = Option[LandscapeDesign],
        gltf = Gltf.LoadOptions
    }

    pub type alias PortraitDesign = { width = Int32, minHeight = Int32, maxHeight = Int32 }

    /// スマホ横持ち時のワイド design の決め方（project.json の web.landscapeDesign）。
    /// 高さは height に固定し、幅は開いた画面の縦横の比から決めて minWidth と maxWidth の間に切る。
    pub type alias LandscapeDesign = { height = Int32, minWidth = Int32, maxWidth = Int32 }

    /// 横のワイド design の大きさ（幅, 高さ）。view = 描き先の大きさ（CSS px など。比だけを使う）。
    pub def landscapeDesignOf(spec: LandscapeDesign, view: Vec2.Vec2): (Int32, Int32) =
        let fromView = if (view#x > 0.0 and view#y > 0.0)
            Float64.tryToInt32(Float64.round(Int32.toFloat64(spec#height) * view#x / view#y)) |> Option.getWithDefault(spec#minWidth)
            else spec#minWidth;
        (Int32.min(spec#maxWidth, Int32.max(spec#minWidth, fromView)), spec#height)

    /// 縦の design の大きさ（幅, 高さ）。view = 描き先の大きさ（CSS px など。比だけを使う）。view が 0 以下なら高さは minHeight。
    pub def portraitDesignOf(spec: PortraitDesign, view: Vec2.Vec2): (Int32, Int32) =
        let fromView = if (view#x > 0.0 and view#y > 0.0)
            Float64.tryToInt32(Float64.round(Int32.toFloat64(spec#width) * view#y / view#x)) |> Option.getWithDefault(spec#minHeight)
            else spec#minHeight;
        (spec#width, Int32.min(spec#maxHeight, Int32.max(spec#minHeight, fromView)))

    /// 縦で起動する時の設定: design を portraitDesignOf に替え、窓の大きさを view にした config。縦の指定が無ければ None（横のまま起動する）。
    pub def portraitConfigOf(proj: Project, view: Vec2.Vec2): Option[ProjectConfig] =
        proj#portraitDesign |> Option.map(spec -> {
            let (w, h) = portraitDesignOf(spec, view);
            let winW = Float64.tryToInt32(Float64.round(view#x)) |> Option.filter(v -> v > 0) |> Option.getWithDefault(w);
            let winH = Float64.tryToInt32(Float64.round(view#y)) |> Option.filter(v -> v > 0) |> Option.getWithDefault(h);
            { designWidth = w, designHeight = h, windowWidth = winW, windowHeight = winH | proj#config }
        })

    /// project.json を読んで Project を組み立てる。
    /// 読めない・JSON が崩れている・欄の型が違うときは Err(message) を返す
    /// (呼び出し側が dialog 表示・終了などを決める)。
    pub def loadProject(rootDir: String): Result[String, Project] \ {Fs.FileRead} =
        let projectJsonPath = joinPath(rootDir, "project.json");
        let readResult = run { Fs.ReadFile.read(projectJsonPath) }
            with Fs.ReadFile.runWithFileRead;
        match readResult {
            case Err(e) => Err("Failed to read ${projectJsonPath}: ${e}")
            case Ok(content) =>
                match (Util.Json.parse(String.trim(content)) |> Result.toOption) {
                    case None    => Err("JSON parse failed: ${projectJsonPath}")
                    case Some(j) =>
                        buildProject(rootDir, j)
                            |> Result.mapErr(e -> "${projectJsonPath}: ${describeErr(e)}")
                }
        }

    def buildProject(rootDir: String, json: Util.Json.Json): Result[JsonError, Project] =
        forM (
            root       <- matchObject(json, "root");
            title      <- getString(root, "title");
            designW    <- getInt(root, "designWidth");
            designH    <- getInt(root, "designHeight");
            window     <- resolveWindow(root, designW, designH);
            clearJson  <- getField(root, "clearColor");
            clearColor <- readColor(clearJson);
            maxDelta   <- getFloat(root, "maxDeltaTime");
            texJson    <- getField(root, "textures");
            textures   <- readTextures(rootDir, texJson);
            fontJson   <- getField(root, "fonts");
            fonts      <- readFonts(rootDir, fontJson);
            soundJson  <- getField(root, "sounds");
            sounds     <- readSounds(rootDir, soundJson);
            portrait   <- readPortraitDesign(root);
            landscape  <- readLandscapeDesign(root);
            gltf       <- Gltf.readLoadOptions(root)
        ) yield {
            let config: ProjectConfig = {
                rootDir         = rootDir,
                glyphs          = getGlyphs(root),
                designWidth     = designW,
                designHeight    = designH,
                windowWidth     = fst(window),
                windowHeight    = snd(window),
                title           = title,
                textureManifest = textures,
                fontManifest    = fonts,
                soundManifest   = sounds,
                clearColor      = clearColor,
                maxDeltaTime    = maxDelta,
                scene3dTextureBudgetMB = positiveIntOr("scene3dTextureBudgetMB", GameEngine.defaultScene3dTextureBudgetMB(), root),
                scene3dTextureBudgetCount = positiveIntOr("scene3dTextureBudgetCount", GameEngine.defaultScene3dTextureBudgetCount(), root)
            };
            { rootDir = rootDir, config = config, portraitDesign = portrait, landscapeDesign = landscape, gltf = gltf }
        }

    /// 任意の整数のキー key（scene3dTextureBudgetMB・scene3dTextureBudgetCount）。無い・数でない・1 未満は既定 fallback。
    def positiveIntOr(key: String, fallback: Int32, root: Map[String, Util.Json.Json]): Int32 =
        match Map.get(key, root) {
            case Some(JNumber(n)) if n.intValue() >= 1 => n.intValue()
            case _                                     => fallback
        }

    /// glyphs（任意）: 起動時にどの字を生成するか。
    ///   "auto"（既定）… 起動時は生成せず、出た字から順に生成する。起動が一番速い
    ///   "used"         … ソースとアセットに書いてある字を先に生成する。最初の画面で引っかからない
    ///   "all"          … フォントが持つ字を全部。日本語だと数十秒かかる
    /// どれでも、足りない字は出そうとしたときに追加生成される（消えることはない）。
    def getGlyphs(root: Map[String, Util.Json.Json]): String =
        match Map.get("glyphs", root) {
            case Some(JString(g)) => g
            case _                => "auto"
        }

    /// windowScale（任意）: あれば window = design × scale をここで解決し、
    /// windowWidth/windowHeight より優先する。アスペクト比を design に合わせたまま
    /// ウィンドウだけ拡大したいとき用（見た目そのままで画面を大きくする）。
    def resolveWindow(root: Map[String, Util.Json.Json], designW: Int32, designH: Int32):
                        Result[JsonError, (Int32, Int32)] =
        let scaleOpt = match Map.get("windowScale", root) {
            case Some(JNumber(n)) => Some(n.doubleValue())
            case _                => None
        };
        match scaleOpt {
            case Some(s) if s > 0.0 =>
                Ok((Float64.tryToInt32(Float64.round(Int32.toFloat64(designW) * s)) |> Option.getWithDefault(designW),
                    Float64.tryToInt32(Float64.round(Int32.toFloat64(designH) * s)) |> Option.getWithDefault(designH)))
            case _ =>
                forM (
                    w <- getInt(root, "windowWidth");
                    h <- getInt(root, "windowHeight")
                ) yield (w, h)
        }

    // ========================================================================

    // ========================================================================
    // JSON 抽出ヘルパー
    // ========================================================================

    def matchObject(elem: Util.Json.Json, ctx: String): Result[JsonError, Map[String, Util.Json.Json]] =
        match elem {
            case JObject(m) => Ok(m)
            case _          => Err(err("${ctx} is not a JSON object"))
        }

    def getField(map: Map[String, Util.Json.Json], key: String): Result[JsonError, Util.Json.Json] =
        match Map.get(key, map) {
            case Some(v) => Ok(v)
            case None    => Err(err("missing key '${key}'"))
        }

    def getString(map: Map[String, Util.Json.Json], key: String): Result[JsonError, String] =
        getField(map, key) |> Result.flatMap(v -> match v {
            case JString(s) => Ok(s)
            case _          => Err(err("'${key}' is not a string"))
        })

    def getInt(map: Map[String, Util.Json.Json], key: String): Result[JsonError, Int32] =
        getField(map, key) |> Result.flatMap(v -> match v {
            case JNumber(n) => Ok(n.intValue())
            case _          => Err(err("'${key}' is not a number"))
        })

    def getFloat(map: Map[String, Util.Json.Json], key: String): Result[JsonError, Float64] =
        getField(map, key) |> Result.flatMap(v -> match v {
            case JNumber(n) => Ok(n.doubleValue())
            case _          => Err(err("'${key}' is not a number"))
        })

    def getBool(map: Map[String, Util.Json.Json], key: String): Result[JsonError, Bool] =
        getField(map, key) |> Result.flatMap(v -> match v {
            case JBool(b) => Ok(b)
            case _        => Err(err("'${key}' is not a boolean"))
        })

    def readColor(elem: Util.Json.Json): Result[JsonError, Color] =
        forM (
            m <- matchObject(elem, "clearColor");
            r <- getFloat(m, "r");
            g <- getFloat(m, "g");
            b <- getFloat(m, "b")
        ) yield ({ r = r, g = g, b = b }: Color)

    def readTextures(rootDir: String, elem: Util.Json.Json):
                       Result[JsonError, List[{name = String, path = String, hasAlpha = Bool}]] =
        match elem {
            case JArray(v) =>
                Vector.toList(v) |> Result.traverse(item ->
                    forM (
                        m        <- matchObject(item, "texture entry");
                        name     <- getString(m, "name");
                        path     <- getString(m, "path");
                        hasAlpha <- getBool(m, "hasAlpha")
                    ) yield { name = name, path = joinPath(rootDir, path), hasAlpha = hasAlpha }
                )
            case _ => Err(err("'textures' is not an array"))
        }

    def readFonts(rootDir: String, elem: Util.Json.Json):
                    Result[JsonError, List[{name = String, path = String, fontSize = Float64, effectRange = Option[Float64], antialias = Bool}]] =
        match elem {
            case JArray(v) =>
                Vector.toList(v) |> Result.traverse(item ->
                    forM (
                        m        <- matchObject(item, "font entry");
                        name     <- getString(m, "name");
                        path     <- getString(m, "path");
                        fontSize <- getFloat(m, "fontSize");
                        range    <- readEffectRange(name, m);
                        smooth   <- readAntialias(m)
                    ) yield { name = name, path = joinPath(rootDir, path), fontSize = fontSize, effectRange = range, antialias = smooth }
                )
            case _ => Err(err("'fonts' is not an array"))
        }

    def readAntialias(m: Map[String, Util.Json.Json]): Result[JsonError, Bool] =
        match Map.get("antialias", m) {
            case None => Ok(true)
            case Some(_) => getBool(m, "antialias")
        }

    /// 書体の effectRange（任意）: 字の外側に影・光・縁を描ける幅。字の大きさに対する割合で、0 より大きく 0.5 以下。
    // WhyNot: 上限を外さない — 用意する 1 字の面積が幅の二乗で増え、日本語の書体では黙って小さく生成されて字がぼける。
    def readEffectRange(name: String, m: Map[String, Util.Json.Json]): Result[JsonError, Option[Float64]] =
        match Map.get("effectRange", m) {
            case None => Ok(None)
            case Some(_) =>
                getFloat(m, "effectRange") |> Result.flatMap(v ->
                    if (v > 0.0 and v <= 0.5) Ok(Some(v))
                    else Err(err("フォント '${name}' の effectRange は 0 より大きく 0.5 以下にする（今は ${v}）")))
        }

    def readSounds(rootDir: String, elem: Util.Json.Json):
                     Result[JsonError, List[{name = String, path = String, looping = Bool}]] =
        match elem {
            case JArray(v) =>
                Vector.toList(v) |> Result.traverse(item ->
                    forM (
                        m       <- matchObject(item, "sound entry");
                        name    <- getString(m, "name");
                        path    <- getString(m, "path");
                        looping <- getBool(m, "looping")
                    ) yield { name = name, path = joinPath(rootDir, path), looping = looping }
                )
            case _ => Err(err("'sounds' is not an array"))
        }

    /// web.portraitDesign（任意）。web か portraitDesign が無ければ None。有るのに形が違えば Err（ゲームの作者が直す物で、起動の時に止める）。
    def readPortraitDesign(root: Map[String, Util.Json.Json]): Result[JsonError, Option[PortraitDesign]] =
        let spec = Map.get("web", root) |> Option.flatMap(web -> match web {
            case JObject(m) => Map.get("portraitDesign", m)
            case _          => None
        });
        match spec {
            case None       => Ok(None)
            case Some(json) => readPortraitSpec(json) |> Result.map(Some)
        }

    def readPortraitSpec(json: Util.Json.Json): Result[JsonError, PortraitDesign] =
        forM (
            m      <- matchObject(json, "web.portraitDesign");
            width  <- getInt(m, "width");
            minH   <- getInt(m, "minHeight");
            maxH   <- optionalInt(m, "maxHeight", Int32.max(minH, width * 12 / 5));
            spec   <- checkPortraitSpec({ width = width, minHeight = minH, maxHeight = maxH })
        ) yield spec

    def optionalInt(map: Map[String, Util.Json.Json], key: String, fallback: Int32): Result[JsonError, Int32] =
        if (Map.memberOf(key, map)) getInt(map, key) else Ok(fallback)

    def checkPortraitSpec(spec: PortraitDesign): Result[JsonError, PortraitDesign] =
        if (spec#width < 1 or spec#minHeight < 1) Err(err("web.portraitDesign の width と minHeight は 1 以上"))
        else if (spec#minHeight <= spec#width) Err(err("web.portraitDesign の minHeight は width より大きい（縦長の design にする）"))
        else if (spec#maxHeight < spec#minHeight) Err(err("web.portraitDesign の maxHeight は minHeight 以上"))
        else Ok(spec)

    /// web.landscapeDesign（任意）。スマホ横持ち時に高さ固定・幅可変のワイド design で起動する。
    def readLandscapeDesign(root: Map[String, Util.Json.Json]): Result[JsonError, Option[LandscapeDesign]] =
        let spec = Map.get("web", root) |> Option.flatMap(web -> match web {
            case JObject(m) => Map.get("landscapeDesign", m)
            case _          => None
        });
        match spec {
            case None       => Ok(None)
            case Some(json) => readLandscapeSpec(json) |> Result.map(Some)
        }

    def readLandscapeSpec(json: Util.Json.Json): Result[JsonError, LandscapeDesign] =
        forM (
            m      <- matchObject(json, "web.landscapeDesign");
            height <- getInt(m, "height");
            minW   <- getInt(m, "minWidth");
            maxW   <- optionalInt(m, "maxWidth", Int32.max(minW, height * 12 / 5));
            spec   <- checkLandscapeSpec({ height = height, minWidth = minW, maxWidth = maxW })
        ) yield spec

    def checkLandscapeSpec(spec: LandscapeDesign): Result[JsonError, LandscapeDesign] =
        if (spec#height < 1 or spec#minWidth < 1) Err(err("web.landscapeDesign の height と minWidth は 1 以上"))
        else if (spec#minWidth < spec#height) Err(err("web.landscapeDesign の minWidth は height 以上"))
        else if (spec#maxWidth < spec#minWidth) Err(err("web.landscapeDesign の maxWidth は minWidth 以上"))
        else Ok(spec)

    def err(msg: String): JsonError =
        Decode(JsonPath.empty(), TypeMismatch(msg))

    /// err が詰めた説明文を、コンテナの定型句を剥がして返す。
    def describeErr(e: JsonError): String =
        match e {
            case Decode(_, TypeMismatch(msg)) => msg
            case other                        => "${other}"
        }

    /// パスを単純連結する (rootDir + "/" + relative)。
    /// 末尾スラッシュの重複は除去する。絶対パス化は OS の絶対パス化（java.io.File の toAbsolutePath）などに
    /// 委ねず、CWD ベースのパスで loadTexture/loadScene が動く前提。
    def joinPath(dir: String, rel: String): String =
        if (String.endsWith({suffix = "/"}, dir))
            "${dir}${rel}"
        else
            "${dir}/${rel}"

    /// flix.toml の依存の行 `"github:ababup1192/flix_game_engine" = { version = "x.y.z", … }` の版。
    pub def engineVersionOf(toml: String): Option[String] =
        TextSplit.lines(toml)
            |> List.find(line -> String.contains(substr = "\"github:ababup1192/flix_game_engine\"", line))
            |> Option.flatMap(line -> String.splitOn(substr = "version", line) |> List.drop(1) |> List.head)
            |> Option.flatMap(rest -> String.splitOn(substr = "\"", rest) |> List.drop(1) |> List.head)
            |> Option.filter(v -> not String.isEmpty(v))
}
