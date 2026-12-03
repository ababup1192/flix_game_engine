// Water3d.Internal.Doc — *.water.json（schema は docs/water.schema.json）を Water3d.Settings に読む。
// ゲームからは呼ばない（入口は Water3d.loadOr）。
//
// 欄が無ければ欄ごとに fallback の値で読む（古い Doc を、欄の増えた版でも読み続けるため）。flowA・flowB は中の欄も欄ごとに混ぜる。
// 型の違う欄・範囲の外の値（unitsPerMeter・tiling が 0 以下・absorption が負）は Err。
pub mod Water3d.Internal.Doc {

    use IoError.IoError
    use IoError.ErrorKind
    use Util.Json.Json
    use Util.Json.Json.{JObject, JArray}
    use Util.Json.JsonError
    use Scene3d.NormalLayer
    use Water3d.Settings

    pub def load(fallback: Settings, path: String): Result[JsonError, Settings] \ Fs.FileRead =
        DocJson.readJson(path) |> Result.flatMap(fromJson(fallback))

    pub def loadOr(fallback: Settings, path: String): Settings \ Fs.FileRead =
        let readResult = run { Fs.ReadFile.read(path) } with Fs.ReadFile.runWithFileRead;
        match readResult {
            case Err(IoError(ErrorKind.NotFound, _)) => fallback
            case Err(error) => Log.fellBackThen("water", path, "既定値", "ファイルを読めません（${error}）", fallback)
            case Ok(text)   => parseOr(fallback, path, text)
        }

    /// 読めなければ fallback で続けて 1 行知らせる（path は知らせる行に出す名前）。
    pub def parseOr(fallback: Settings, path: String, text: String): Settings =
        match orFallback(fallback, path, parse(fallback, text)) {
            case (s, None)       => s
            case (s, Some(line)) => Log.warnThen(line, s)
        }

    /// 読めた値か、読めない時の fallback と知らせる 1 行。純粋なので、知らせる行ごとテストで確かめられる。
    pub def orFallback(fallback: Settings, path: String, result: Result[JsonError, Settings]): (Settings, Option[String]) =
        match result {
            case Ok(s)  => (s, None)
            case Err(e) => (fallback, Some(Log.fellBackLine("water", path, "既定値", "${e}")))
        }

    pub def parse(fallback: Settings, text: String): Result[JsonError, Settings] =
        DocJson.parse(String.trim(text))
            |> Option.toOk(err("JSON として読めません"))
            |> Result.flatMap(fromJson(fallback))

    def err(why: String): JsonError = DocJson.jsonError(DocJson.PathTag.Root, Set#{ "water.json: " + why })

    def fromJson(fallback: Settings, json: Json): Result[JsonError, Settings] =
        forM (top <- DocJson.asObject("water.json", json);
              _ <- DocJson.checkVersion("water", top);
              s <- settingsFrom(fallback, top))
        yield s

    def settingsFrom(base: Settings, top: Map[String, Json]): Result[JsonError, Settings] =
        forM (texture <- stringOr("normalTexture", base#normalTexture, top);
              flowA <- layerOr("flowA", base#flowA, top);
              flowB <- layerOr("flowB", base#flowB, top);
              shallow <- rgbOr("shallowColor", base#shallowColor, top);
              deep <- rgbOr("deepColor", base#deepColor, top);
              absorption <- absorptionOr(base#absorption, top);
              refraction <- numOr("refraction", "refraction", base#refraction, top);
              roughness <- numOr("roughness", "roughness", base#roughness, top);
              foamWidth <- numOr("foamWidth", "foamWidth", base#foamWidth, top);
              foam <- rgbOr("foamColor", base#foamColor, top);
              upm <- unitsPerMeterOr(base#unitsPerMeter, top);
              waves <- wavesOr(base#waves, top);
              crestFoam <- numOr("crestFoam", "crestFoam", base#crestFoam, top);
              crestStart <- numOr("crestStart", "crestStart", base#crestStart, top))
        yield { normalTexture = texture, flowA = flowA, flowB = flowB, shallowColor = shallow, deepColor = deep, absorption = absorption,
                refraction = refraction, roughness = roughness, foamWidth = foamWidth, foamColor = foam, unitsPerMeter = upm,
                waves = waves, crestFoam = crestFoam, crestStart = crestStart }

    /// waves の欄。無ければ fallback・null なら None（揺らさない）・object なら中の欄を欄ごとに、fallback か無ければ Scene3d.waves(18, 0.35) の値で読む。
    /// wavelength と amplitude は m（場面の長さへは Water3d.material が直す）。wavelength が 0 以下は読めない。
    def wavesOr(fallback: Option[Scene3d.Waves], top: Map[String, Json]): Result[JsonError, Option[Scene3d.Waves]] = match Map.get("waves", top) {
        case None                => Ok(fallback)
        case Some(Json.JNull)    => Ok(None)
        case Some(JObject(m))    =>
            let base = Option.getWithDefault(Scene3d.waves(18.0, 0.35), fallback);
            forM (direction <- pairOr("waves.direction", "direction", base#direction, m);
                  wavelength <- numOr("waves.wavelength", "wavelength", base#wavelength, m);
                  amplitude <- numOr("waves.amplitude", "amplitude", base#amplitude, m);
                  speed <- numOr("waves.speed", "speed", base#speed, m);
                  choppiness <- numOr("waves.choppiness", "choppiness", base#choppiness, m);
                  weight <- boolOr("waves.vertexColorWeight", "vertexColorWeight", base#vertexColorWeight, m);
                  _ <- if (wavelength > 0.0) Ok(()) else Err(err("waves.wavelength は 0 より大きい数で書く")))
            yield Some({ direction = direction, wavelength = wavelength, amplitude = amplitude, speed = speed, choppiness = choppiness, vertexColorWeight = weight })
        case Some(_)             => Err(err("waves は { direction, wavelength, amplitude, speed, choppiness, vertexColorWeight } の object か null で書く"))
    }

    /// label は断る文に出す名前（waves.vertexColorWeight）・key は m の中の鍵。
    def boolOr(label: String, key: String, fallback: Bool, m: Map[String, Json]): Result[JsonError, Bool] = match Map.get(key, m) {
        case None                 => Ok(fallback)
        case Some(Json.JBool(b))  => Ok(b)
        case Some(_)              => Err(err("${label} は true か false で書く"))
    }

    def layerOr(key: String, base: NormalLayer, top: Map[String, Json]): Result[JsonError, NormalLayer] = match Map.get(key, top) {
        case None             => Ok(base)
        case Some(JObject(m)) =>
            forM (strength <- numOr("${key}.strength", "strength", base#strength, m);
                  tiling <- tilingOr(key, base#tiling, m);
                  scroll <- scrollOr(key, base#scroll, m))
            yield { strength = strength, tiling = tiling, scroll = scroll }
        case Some(_)          => Err(err("${key} は { strength, tiling, scroll } の object で書く"))
    }

    def tilingOr(key: String, fallback: Float64, m: Map[String, Json]): Result[JsonError, Float64] =
        numOr("${key}.tiling", "tiling", fallback, m) |> Result.flatMap(t ->
            if (t > 0.0) Ok(t) else Err(err("${key}.tiling は 0 より大きい数で書く")))

    def scrollOr(key: String, fallback: Vec2.Vec2, m: Map[String, Json]): Result[JsonError, Vec2.Vec2] = pairOr("${key}.scroll", "scroll", fallback, m)

    /// m の key の [x, y]（label は断る文に出す名前）。
    def pairOr(label: String, key: String, fallback: Vec2.Vec2, m: Map[String, Json]): Result[JsonError, Vec2.Vec2] = match Map.get(key, m) {
        case None            => Ok(fallback)
        case Some(JArray(v)) => match Vector.toList(v) |> List.map(JsonCodec.expectFloat) {
            case Some(x) :: Some(y) :: Nil => Ok(Vec2.v2(x, y))
            case _                         => Err(err("${label} は [x, y] の数 2 つで書く"))
        }
        case Some(_)         => Err(err("${label} は [x, y] の数 2 つで書く"))
    }

    def absorptionOr(fallback: Color, top: Map[String, Json]): Result[JsonError, Color] =
        rgbOr("absorption", fallback, top) |> Result.flatMap(c ->
            if (c#r >= 0.0 and c#g >= 0.0 and c#b >= 0.0) Ok(c) else Err(err("absorption は 0 以上の数で書く")))

    def unitsPerMeterOr(fallback: Float64, top: Map[String, Json]): Result[JsonError, Float64] =
        numOr("unitsPerMeter", "unitsPerMeter", fallback, top) |> Result.flatMap(u ->
            if (u > 0.0) Ok(u) else Err(err("unitsPerMeter は 0 より大きい数で書く")))

    def stringOr(key: String, fallback: String, m: Map[String, Json]): Result[JsonError, String] = match Map.get(key, m) {
        case None    => Ok(fallback)
        case Some(j) => JsonCodec.expectString(j) |> Option.toOk(err("${key} は字で書く"))
    }

    /// label は断る文に出す名前（flowA.strength）・key は m の中の鍵（strength）。
    def numOr(label: String, key: String, fallback: Float64, m: Map[String, Json]): Result[JsonError, Float64] = match Map.get(key, m) {
        case None    => Ok(fallback)
        case Some(j) => JsonCodec.expectFloat(j) |> Option.toOk(err("${label} は数で書く"))
    }

    def rgbOr(key: String, fallback: Color, m: Map[String, Json]): Result[JsonError, Color] = match Map.get(key, m) {
        case None            => Ok(fallback)
        case Some(JArray(v)) => match Vector.toList(v) |> List.map(JsonCodec.expectFloat) {
            case Some(r) :: Some(g) :: Some(b) :: Nil => Ok({ r = r, g = g, b = b })
            case _                                    => Err(err("${key} は [r, g, b] の数 3 つで書く"))
        }
        case Some(_)         => Err(err("${key} は [r, g, b] の数 3 つで書く"))
    }
}
