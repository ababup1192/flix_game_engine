// Gltf.Internal.ProjectOptions — project.json の任意キー "gltf" を Gltf.LoadOptions に読む。
// ProjectLoader（platform）・Model3d.loader・ブラウザの Worker が同じ読み方を使うので、読み方は glb の側（ここ）に 1 つだけ置く。

/// project.json の "gltf" の読み方。ゲームからは呼ばない。
pub mod Gltf.Internal.ProjectOptions {
    use Util.Json.Json.{JObject, JNumber, JBool}
    use Util.Json.JsonError
    use Util.Json.JsonError.JsonError.Decode
    use Util.Json.JsonError.DecodeErrorKind.TypeMismatch
    use Util.Json.JsonPath

    /// project.json の根の object root の "gltf"（任意）。無ければ Gltf.defaultLoadOptions。有るのに形が違えば Err（起動の時に止める）。
    pub def readRoot(root: Map[String, Util.Json.Json]): Result[JsonError, Gltf.LoadOptions] =
        let base = Gltf.defaultLoadOptions();
        match Map.get("gltf", root) {
            case None       => Ok(base)
            case Some(json) =>
                forM (
                    m            <- matchObject(json);
                    pbr          <- optionalBool(m, "pbr", base#pbr);
                    vertexColors <- optionalBool(m, "vertexColors", base#vertexColors);
                    occlusion    <- optionalBool(m, "occlusion", base#occlusion);
                    baseSide     <- optionalInt(m, "maxTextureSide", base#limits#baseColor);
                    normalSide   <- optionalInt(m, "maxNormalSide", base#limits#normal);
                    _            <- if (baseSide >= 1 and normalSide >= 1) Ok(()) else Err(err("gltf の maxTextureSide と maxNormalSide は 1 以上"))
                ) yield { limits = { baseColor = baseSide, normal = normalSide }, pbr = pbr, vertexColors = vertexColors, occlusion = occlusion }
        }

    /// "gltf" の値の JSON の字 text（無ければ空の字）を Gltf.LoadOptions にする。Worker は project.json を読めないので字で受け取る。
    pub def readText(text: String): Result[String, Gltf.LoadOptions] =
        if (String.isEmpty(String.trim(text))) Ok(Gltf.defaultLoadOptions())
        else match Util.Json.parse(text) {
            case Ok(json) => readRoot(Map#{ "gltf" => json }) |> Result.mapErr(e -> ToString.toString(e))
            case Err(e)   => Err("gltf が JSON として読めない（${e}）")
        }

    /// 作業フォルダの project.json の "gltf" を読む。project.json のほかの欄は見ない（Model3d.loader 用）。
    pub def loadFile(): Result[String, Gltf.LoadOptions] \ {Fs.FileRead} =
        let path = "./project.json";
        let readResult = run { Fs.ReadFile.read(path) }
            with Fs.ReadFile.runWithFileRead;
        match readResult {
            case Err(e) => Err("Failed to read ${path}: ${e}")
            case Ok(content) =>
                match (Util.Json.parse(String.trim(content)) |> Result.toOption) {
                    case Some(JObject(root)) => readRoot(root) |> Result.mapErr(e -> "${path}: ${describeErr(e)}")
                    case Some(_)             => Err("${path}: root is not a JSON object")
                    case None                => Err("JSON parse failed: ${path}")
                }
        }

    def matchObject(elem: Util.Json.Json): Result[JsonError, Map[String, Util.Json.Json]] =
        match elem {
            case JObject(m) => Ok(m)
            case _          => Err(err("gltf is not a JSON object"))
        }

    def optionalBool(map: Map[String, Util.Json.Json], key: String, fallback: Bool): Result[JsonError, Bool] =
        match Map.get(key, map) {
            case None           => Ok(fallback)
            case Some(JBool(b)) => Ok(b)
            case Some(_)        => Err(err("'${key}' is not a boolean"))
        }

    def optionalInt(map: Map[String, Util.Json.Json], key: String, fallback: Int32): Result[JsonError, Int32] =
        match Map.get(key, map) {
            case None             => Ok(fallback)
            case Some(JNumber(n)) => Ok(n.intValue())
            case Some(_)          => Err(err("'${key}' is not a number"))
        }

    def err(msg: String): JsonError =
        Decode(JsonPath.empty(), TypeMismatch(msg))

    def describeErr(e: JsonError): String =
        match e {
            case Decode(_, TypeMismatch(msg)) => msg
            case other                        => "${other}"
        }
}
