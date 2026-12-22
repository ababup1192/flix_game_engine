// ShaderJson — シェーダー面の宣言（ShaderDoc.Spec）を JSON と相互変換する codec。
// これで「流れの速さ・網目サイズ・色」を engine を触らず *.shader.json の保存だけで即調整できる
// （App.watchFile によるホットリロードの受け皿）。手本は LightDoc（light.json）と同じ流儀:
//   - parse は純粋（Json -> Result[JsonError, Spec]）、IO は load だけ。
//   - 壊れた json は Err で返し、呼び側が getWithDefault でフォールバック（fail-open）。
//
// Field/Shade/Out は再帰 enum なので、タグ discriminant "kind" で分岐する再帰エンコード。
//   値の場: {"kind":"const","value":..} / {"kind":"uv","axis":"u"} /
//           {"kind":"worley","scale":..,"seed":..,"out":"f2mf1"} /
//           {"kind":"fbm","octaves":..,"scale":..,"seed":..} /
//           {"kind":"smoothstep","lo":..,"hi":..,"of":{..}} /
//           {"kind":"scaled","factor":..,"scroll":{"x":..,"y":..},"of":{..}} /
//           {"kind":"warp","amount":..,"scale":..,"seed":..,"of":{..}} /
//           {"kind":"mix","a":{..},"b":{..},"t":..} / {"kind":"blend","a":{..},"b":{..},"by":{..}} /
//           {"kind":"tex","name":"..","chan":"r"} / {"kind":"shift","dx":{..},"dy":{..},"of":{..}} /
//           {"kind":"blur","name":"..","chan":"r","radius":{"x":..,"y":..},"taps":24,"amount":{..}} /
//           {"kind":"sampler","filter":"linear","of":{..}}
//           {"kind":"param","name":"focus"}（値は面を置く時に Render.withShaderParams で渡す）
//           {"kind":"world","axis":"x"} / {"kind":"normal","axis":"y"}（3D の材質だけが値を持つ・2D の面では 0）
//           {"kind":"positionOffset","axis":"y"}（頂点シェーダーが動かした量。動かさない材質と 2D の面では 0）
//           {"kind":"vertexColor","chan":"r"}（3D の材質の頂点の色・2D の面では 1）
//   色:     {"kind":"solid","color":<color>} / {"kind":"ramp","lo":<color>,"hi":<color>,"field":{..}} /
//           {"kind":"rgb","r":{..},"g":{..},"b":{..}}
//   出力:   {"kind":"fill","shade":{..},"alpha":{..}}
//   トップ: {"name":..,"cycleRate":..,"out":{..}}
// 色は "#rrggbb" か {"r":..,"g":..,"b":..}（0..1）か "@名前"（色票引き・parseWith / loadWith で
// 色票を渡したときだけ解ける。UiDoc.colorOf と同じ語彙）。
// WorleyOut は "f1"/"f2"/"f2mf1"、Axis は "u"/"v"。

pub mod ShaderJson {
    import java.math.{BigDecimal => JBigDecimal}
    use Util.Json.Json
    use Util.Json.Json.{JObject, JArray, JNumber, JString, JBool}
    use Util.Json.JsonError
    use Util.Json.JsonError.JsonError.Decode
    use Util.Json.JsonError.DecodeErrorKind.TypeMismatch
    use Util.Json.JsonPath

    // ========================================================================
    // parse（純粋）
    // ========================================================================

    /// JSON をトップレベルの Spec へ読み取る。壊れていれば Err（パス付きの説明）。
    /// shared（bindings）は前方参照のみ・循環は Err・out や後の binding の未定義 Ref も Err。
    pub def parse(json: Json): Result[JsonError, ShaderDoc.Spec] =
        parseWith(Map.empty(), json)

    /// parse の「色を名前で書ける」版。palette は色票の名前 → 実色で、JSON 側は
    /// `"@sky"` のように `@` を付けて引く（UiDoc.colorOf と同じ語彙）。名前が色票に
    /// 無ければ Err — 黙って既定色にすると、theme を直したのに面だけ古い色のまま、
    /// という食い違いが絵の中に残る。`#rrggbb` と `{r,g,b}` はそのまま使える。
    pub def parseWith(palette: Map[String, Color], json: Json): Result[JsonError, ShaderDoc.Spec] =
        checkVersion(json)
            |> Result.flatMap(_ -> ShaderJson.Internal.ExprStage.expand(palette, json))
            |> Result.flatMap(tree -> parseTreeWith(palette, tree))

    /// この engine が読める ShaderDoc の版の上限（2 = 式の字を置ける版）。
    def maxVersion(): Int32 = 2

    def checkVersion(json: Json): Result[JsonError, Unit] =
        match json {
            case JObject(top) => checkVersionOf(Map.get("version", top))
            case _            => Ok()
        }

    def checkVersionOf(version: Option[Json]): Result[JsonError, Unit] =
        match version {
            case Some(JNumber(bd)) if (BigDecimal.tryToFloat64(bd) |> Option.getWithDefault(0.0)) > Int32.toFloat64(maxVersion()) =>
                Err(err("version ${BigDecimal.toPlainString(bd)} の ShaderDoc は新しい engine が要る（この engine が読めるのは version ${maxVersion()} まで）"))
            case _ => Ok()
        }

    /// 木の JSON（kind の物）だけを Spec へ読む。
    def parseTreeWith(palette: Map[String, Color], json: Json): Result[JsonError, ShaderDoc.Spec] =
        match json {
            case JObject(top) =>
                forM (
                    name      <- strOr("name", "surface", top);
                    cycleRate <- JsonCodec.requireFloatOr("cycleRate", 0.0, top);
                    bindings  <- parseBindings(top);
                    outJson   <- JsonCodec.requireKey("out", top);
                    out       <- parseOut(palette, outJson);
                    _         <- checkOutRefs(bindings, out)
                ) yield ({ name = name, cycleRate = cycleRate, bindings = bindings, out = out }: ShaderDoc.Spec)
            case _ => Err(err("ShaderDoc must be a JSON object"))
        }

    /// トップの "shared":[["name",{..field..}],..] を bindings へ（省略時 Nil）。
    /// 各 binding の Field 内の Ref は「自分より前に定義された名前」だけを指せる
    /// （後方参照・自己参照＝循環は Err・未定義 Ref も Err）。
    def parseBindings(top: Map[String, Json]): Result[JsonError, List[(String, ShaderDoc.Field)]] =
        match Map.get("shared", top) {
            case None => Ok(Nil)
            case Some(JArray(items)) => foldBindings(Vector.toList(items), Nil)
            case Some(_) => Err(err("'shared' must be an array of [name, field]"))
        }

    // 各要素を順に読み、その時点で定義済みの名前だけを Ref できることを検証しながらまとめる。
    def foldBindings(items: List[Json], acc: List[(String, ShaderDoc.Field)]):
            Result[JsonError, List[(String, ShaderDoc.Field)]] =
        match items {
            case Nil => Ok(List.reverse(acc))
            case item :: rest =>
                parseBindingEntry(item) |> Result.flatMap(entry ->
                    checkRefsDefined(entry, acc) |> Result.flatMap(_ ->
                        foldBindings(rest, entry :: acc)))
        }

    // ["name", {..field..}] を (name, Field) へ。
    def parseBindingEntry(item: Json): Result[JsonError, (String, ShaderDoc.Field)] =
        match item {
            case JArray(v) => match Vector.toList(v) {
                case JString(name) :: fieldJson :: Nil =>
                    parseField(fieldJson) |> Result.map(field -> (name, field))
                case _ => Err(err("shared entry must be [name(string), field]"))
            }
            case _ => Err(err("shared entry must be [name, field]"))
        }

    // entry の Field 内の Ref が全て「既に定義された名前」（priorNames）に含まれることを検証。
    def checkRefsDefined(entry: (String, ShaderDoc.Field),
                         prior: List[(String, ShaderDoc.Field)]): Result[JsonError, Unit] =
        let (_, field) = entry;
        let priorNames = List.foldLeft((s, nf) -> Set.insert(fst(nf), s), Set.empty(), prior);
        let unknown = List.filter(r -> not Set.memberOf(r, priorNames), collectRefs(field));
        match unknown {
            case Nil     => Ok()
            case bad :: _ => Err(err("shared binding refs undefined/forward name '${bad}'"))
        }

    // out（shade/alpha）内の Ref が全 binding 名のどれかであることを検証。
    def checkOutRefs(bindings: List[(String, ShaderDoc.Field)], out: ShaderDoc.Out): Result[JsonError, Unit] =
        let names = List.foldLeft((s, nf) -> Set.insert(fst(nf), s), Set.empty(), bindings);
        let refs = match out {
            case ShaderDoc.Out.Fill(f) =>
                let shadeRefs = match f#shade {
                    case ShaderDoc.Shade.Solid(_)    => Nil
                    case ShaderDoc.Shade.Ramp(r)     => collectRefs(r#field)
                    case ShaderDoc.Shade.Gradient(g) => collectRefs(g#field)
                    case ShaderDoc.Shade.Cosine(c)   => collectRefs(c#field)
                    case ShaderDoc.Shade.Rgb(c)      => List.append(collectRefs(c#r),
                                                          List.append(collectRefs(c#g), collectRefs(c#b)))
                };
                List.append(shadeRefs, collectRefs(f#alpha))
        };
        let unknown = List.filter(r -> not Set.memberOf(r, names), refs);
        match unknown {
            case Nil      => Ok()
            case bad :: _ => Err(err("out refs undefined shared name '${bad}'"))
        }

    /// Field の木を走査して現れる Ref 名を集める（検証用の薄いヘルパ）。
    /// 走査は ShaderDoc.foldField に一本化 — ノードが増えてもここは触らない。
    def collectRefs(field: ShaderDoc.Field): List[String] =
        ShaderDoc.foldField((acc, f) -> match f {
            case ShaderDoc.Field.Ref(name) => name :: acc
            case _                         => acc
        }, Nil, field) |> List.reverse

    def parseOut(palette: Map[String, Color], json: Json): Result[JsonError, ShaderDoc.Out] =
        asObjKind(json, "out") |> Result.flatMap(km -> {
            let (kind, m) = km;
            match kind {
                case "fill" =>
                    forM (
                        shadeJson <- JsonCodec.requireKey("shade", m);
                        shade     <- parseShade(palette, shadeJson);
                        alphaJson <- JsonCodec.requireKey("alpha", m);
                        alpha     <- parseField(alphaJson)
                    ) yield ShaderDoc.Out.Fill({ shade = shade, alpha = alpha })
                case other => Err(err("unknown out kind: '${other}' (want 'fill')"))
            }
        })

    def parseShade(palette: Map[String, Color], json: Json): Result[JsonError, ShaderDoc.Shade] =
        asObjKind(json, "shade") |> Result.flatMap(km -> {
            let (kind, m) = km;
            match kind {
                case "solid" =>
                    forM (
                        colorJson <- JsonCodec.requireKey("color", m);
                        color     <- parseColorWith(palette, colorJson)
                    ) yield ShaderDoc.Shade.Solid(color)
                case "ramp" =>
                    forM (
                        loJson    <- JsonCodec.requireKey("lo", m);
                        lo        <- parseColorWith(palette, loJson);
                        hiJson    <- JsonCodec.requireKey("hi", m);
                        hi        <- parseColorWith(palette, hiJson);
                        fieldJson <- JsonCodec.requireKey("field", m);
                        field     <- parseField(fieldJson)
                    ) yield ShaderDoc.Shade.Ramp({ lo = lo, hi = hi, field = field })
                case "gradient" =>
                    forM (
                        stopsJson <- JsonCodec.requireKey("stops", m);
                        stops     <- parseStops(palette, stopsJson);
                        fieldJson <- JsonCodec.requireKey("field", m);
                        field     <- parseField(fieldJson)
                    ) yield ShaderDoc.Shade.Gradient({ stops = stops, field = field })
                case "cosine" =>
                    forM (
                        aJson     <- JsonCodec.requireKey("a", m);
                        a         <- parseColorWith(palette, aJson);
                        bJson     <- JsonCodec.requireKey("b", m);
                        b         <- parseColorWith(palette, bJson);
                        cJson     <- JsonCodec.requireKey("c", m);
                        c         <- parseColorWith(palette, cJson);
                        dJson     <- JsonCodec.requireKey("d", m);
                        d         <- parseColorWith(palette, dJson);
                        fieldJson <- JsonCodec.requireKey("field", m);
                        field     <- parseField(fieldJson)
                    ) yield ShaderDoc.Shade.Cosine({ a = a, b = b, c = c, d = d, field = field })
                case "rgb" =>
                    forM (
                        rJson <- JsonCodec.requireKey("r", m);
                        r     <- parseField(rJson);
                        gJson <- JsonCodec.requireKey("g", m);
                        g     <- parseField(gJson);
                        bJson <- JsonCodec.requireKey("b", m);
                        b     <- parseField(bJson)
                    ) yield ShaderDoc.Shade.Rgb({ r = r, g = g, b = b })
                case other => Err(err("unknown shade kind: '${other}' (want 'solid'/'ramp'/'gradient'/'cosine'/'rgb')"))
            }
        })

    /// gradient の stops = [[位置, 色], ...] を (Float64, Color) のリストへ（位置は数・色は #rrggbb か {r,g,b}）。
    def parseStops(palette: Map[String, Color], json: Json): Result[JsonError, List[(Float64, Color)]] =
        match json {
            case JArray(items) => foldStops(palette, Vector.toList(items), Nil)
            case _             => Err(err("gradient 'stops' must be an array of [pos, color]"))
        }

    def foldStops(palette: Map[String, Color], items: List[Json], acc: List[(Float64, Color)]):
            Result[JsonError, List[(Float64, Color)]] =
        match items {
            case Nil          => Ok(List.reverse(acc))
            case item :: rest =>
                parseStop(palette, item) |> Result.flatMap(stop -> foldStops(palette, rest, stop :: acc))
        }

    def parseStop(palette: Map[String, Color], item: Json): Result[JsonError, (Float64, Color)] =
        match item {
            case JArray(v) => match Vector.toList(v) {
                case JNumber(bd) :: colorJson :: Nil =>
                    forM (
                        pos   <- (match BigDecimal.tryToFloat64(bd) {
                                    case Some(p) => Ok(p)
                                    case None    => Err(err("gradient stop pos is not a finite number")) });
                        color <- parseColorWith(palette, colorJson)
                    ) yield (pos, color)
                case _ => Err(err("gradient stop must be [pos(number), color]"))
            }
            case _ => Err(err("gradient stop must be [pos, color]"))
        }

    def parseField(json: Json): Result[JsonError, ShaderDoc.Field] =
        asObjKind(json, "field") |> Result.flatMap(km -> parseFieldOfKind(fst(km), snd(km)))

    /// kind の欄を m から読む（前半の kind。残りは parseFieldMore）。
    // WhyNot: 1 つの match に全部の kind を並べない — case ごとの forM が 1 つの def に集まり、型推論が 1 つの def の予算を超える。
    def parseFieldOfKind(kind: String, m: Map[String, Json]): Result[JsonError, ShaderDoc.Field] =
        match kind {
            case "const" =>
                forM (v <- JsonCodec.requireFloat("value", m)) yield ShaderDoc.Field.Const(v)
            case "uv" =>
                forM (axis <- parseAxis(m)) yield ShaderDoc.Field.Uv({ axis = axis })
            case "worley" =>
                forM (
                    scale <- JsonCodec.requireFloat("scale", m);
                    seed  <- JsonCodec.requireInt("seed", m);
                    out   <- parseWorleyOut(m)
                ) yield ShaderDoc.Field.Worley({ scale = scale, seed = seed, out = out })
            case "fbm" =>
                forM (
                    octaves <- forM (n <- JsonCodec.requireInt("octaves", m)) yield capOctaves(n);
                    scale   <- JsonCodec.requireFloat("scale", m);
                    seed    <- JsonCodec.requireInt("seed", m)
                ) yield ShaderDoc.Field.Fbm({ octaves = octaves, scale = scale, seed = seed })
            case "fbmTile" =>
                forM (
                    octaves <- forM (n <- intOr("octaves", 3, m)) yield capOctaves(n);
                    scale   <- JsonCodec.requireFloatOr("scale", 4.0, m);
                    period  <- parseVec2("period", m) |> Result.map(wholePeriod);
                    seed    <- intOr("seed", 0, m)
                ) yield ShaderDoc.Field.FbmTile({ octaves = octaves, scale = scale,
                                                  period = period, seed = seed })
            case "smoothstep" =>
                forM (
                    lo     <- JsonCodec.requireFloat("lo", m);
                    hi     <- JsonCodec.requireFloat("hi", m);
                    ofJson <- JsonCodec.requireKey("of", m);
                    of     <- parseField(ofJson)
                ) yield ShaderDoc.Field.Smoothstep({ lo = lo, hi = hi, of = of })
            case "scaled" =>
                forM (
                    factor    <- JsonCodec.requireFloat("factor", m);
                    scroll    <- parseVec2("scroll", m);
                    ofJson    <- JsonCodec.requireKey("of", m);
                    of        <- parseField(ofJson)
                ) yield ShaderDoc.Field.Scaled({ factor = factor, scroll = scroll, of = of })
            case "warp" =>
                forM (
                    amount <- JsonCodec.requireFloat("amount", m);
                    scale  <- JsonCodec.requireFloat("scale", m);
                    seed   <- JsonCodec.requireInt("seed", m);
                    ofJson <- JsonCodec.requireKey("of", m);
                    of     <- parseField(ofJson)
                ) yield ShaderDoc.Field.Warp({ amount = amount, scale = scale, seed = seed, of = of })
            case "swirl" =>
                forM (
                    cx       <- JsonCodec.requireFloatOr("cx", 0.5, m);
                    cy       <- JsonCodec.requireFloatOr("cy", 0.5, m);
                    strength <- JsonCodec.requireFloatOr("strength", 0.3, m);
                    rate     <- JsonCodec.requireFloatOr("rate", 0.2, m);
                    ofJson   <- JsonCodec.requireKey("of", m);
                    of       <- parseField(ofJson)
                ) yield ShaderDoc.Field.Swirl({ cx = cx, cy = cy, strength = strength, rate = rate, of = of })
            case "angle" =>
                forM (
                    cx <- JsonCodec.requireFloatOr("cx", 0.5, m);
                    cy <- JsonCodec.requireFloatOr("cy", 0.5, m)
                ) yield ShaderDoc.Field.Angle({ cx = cx, cy = cy })
            case "rotate" =>
                forM (
                    cx     <- JsonCodec.requireFloatOr("cx", 0.5, m);
                    cy     <- JsonCodec.requireFloatOr("cy", 0.5, m);
                    turns  <- JsonCodec.requireFloatOr("turns", 0.0, m);
                    rate   <- JsonCodec.requireFloatOr("rate", 0.1, m);
                    ofJson <- JsonCodec.requireKey("of", m);
                    of     <- parseField(ofJson)
                ) yield ShaderDoc.Field.Rotate({ cx = cx, cy = cy, turns = turns, rate = rate, of = of })
            case "mix" =>
                forM (
                    aJson <- JsonCodec.requireKey("a", m);
                    a     <- parseField(aJson);
                    bJson <- JsonCodec.requireKey("b", m);
                    b     <- parseField(bJson);
                    t     <- JsonCodec.requireFloat("t", m)
                ) yield ShaderDoc.Field.Mix({ a = a, b = b, t = t })
            case "blend" =>
                forM (
                    aJson  <- JsonCodec.requireKey("a", m);
                    a      <- parseField(aJson);
                    bJson  <- JsonCodec.requireKey("b", m);
                    b      <- parseField(bJson);
                    byJson <- JsonCodec.requireKey("by", m);
                    by     <- parseField(byJson)
                ) yield ShaderDoc.Field.Blend({ a = a, b = b, by = by })
            case other => parseFieldMore(other, m)
        }

    /// kind の欄を m から読む（parseFieldOfKind の後半の kind）。
    def parseFieldMore(kind: String, m: Map[String, Json]): Result[JsonError, ShaderDoc.Field] =
        match kind {
            case "disk" =>
                forM (
                    cx      <- JsonCodec.requireFloat("cx", m);
                    cy      <- JsonCodec.requireFloat("cy", m);
                    radius  <- JsonCodec.requireFloat("radius", m);
                    feather <- JsonCodec.requireFloat("feather", m)
                ) yield ShaderDoc.Field.Disk({ cx = cx, cy = cy, radius = radius, feather = feather })
            case "radial" =>
                forM (
                    cx <- JsonCodec.requireFloatOr("cx", 0.5, m);
                    cy <- JsonCodec.requireFloatOr("cy", 0.5, m)
                ) yield ShaderDoc.Field.Radial({ cx = cx, cy = cy })
            case "radialAspect" =>
                forM (
                    cx     <- JsonCodec.requireFloatOr("cx", 0.5, m);
                    cy     <- JsonCodec.requireFloatOr("cy", 0.5, m);
                    aspect <- JsonCodec.requireFloatOr("aspect", 1.0, m)
                ) yield ShaderDoc.Field.RadialAspect({ cx = cx, cy = cy, aspect = aspect })
            case "quantize" =>
                forM (
                    ofJson <- JsonCodec.requireKey("of", m);
                    of     <- parseField(ofJson);
                    steps  <- intOr("steps", 4, m)
                ) yield ShaderDoc.Field.Quantize({ of = of, steps = steps })
            case "scales" =>
                forM (
                    scale   <- JsonCodec.requireFloat("scale", m);
                    stagger <- JsonCodec.requireFloatOr("stagger", 0.5, m)
                ) yield ShaderDoc.Field.Scales({ scale = scale, stagger = stagger })
            case "glints" =>
                forM (
                    scale   <- JsonCodec.requireFloat("scale", m);
                    rate    <- JsonCodec.requireFloatOr("rate", 1.0, m);
                    density <- JsonCodec.requireFloatOr("density", 0.3, m);
                    seed    <- JsonCodec.requireInt("seed", m)
                ) yield ShaderDoc.Field.Glints({ scale = scale, rate = rate, density = density, seed = seed })
            case "ripples" =>
                forM (
                    freq  <- JsonCodec.requireFloat("freq", m);
                    amp   <- JsonCodec.requireFloatOr("amp", 0.1, m);
                    speed <- JsonCodec.requireFloatOr("speed", 0.1, m);
                    seed  <- JsonCodec.requireInt("seed", m)
                ) yield ShaderDoc.Field.Ripples({ freq = freq, amp = amp, speed = speed, seed = seed })
            case "sparkle" =>
                forM (
                    scale   <- JsonCodec.requireFloat("scale", m);
                    rate    <- JsonCodec.requireFloatOr("rate", 1.0, m);
                    density <- JsonCodec.requireFloatOr("density", 0.3, m);
                    seed    <- JsonCodec.requireInt("seed", m)
                ) yield ShaderDoc.Field.Sparkle({ scale = scale, rate = rate, density = density, seed = seed })
            case "hash1" =>
                forM (
                    scale  <- JsonCodec.requireFloatOr("scale", 8.0, m);
                    seed   <- intOr("seed", 0, m);
                    bucket <- parseBucket(m)
                ) yield ShaderDoc.Field.Hash1({ scale = scale, seed = seed, bucket = bucket })
            case "hash2" =>
                forM (
                    scale  <- JsonCodec.requireFloatOr("scale", 8.0, m);
                    seed   <- intOr("seed", 0, m);
                    comp   <- parseComp(m);
                    bucket <- parseBucket(m)
                ) yield ShaderDoc.Field.Hash2({ scale = scale, seed = seed, comp = comp, bucket = bucket })
            case "math2" =>
                forM (
                    op    <- parseBinOp(m);
                    aJson <- JsonCodec.requireKey("a", m);
                    a     <- parseField(aJson);
                    bJson <- JsonCodec.requireKey("b", m);
                    b     <- parseField(bJson)
                ) yield ShaderDoc.Field.Bin({ op = op, a = a, b = b })
            case "math1" =>
                forM (
                    op     <- parseUnOp(m);
                    ofJson <- JsonCodec.requireKey("of", m);
                    of     <- parseField(ofJson)
                ) yield ShaderDoc.Field.Un({ op = op, of = of })
            case "pow" =>
                forM (
                    ofJson <- JsonCodec.requireKey("of", m);
                    of     <- parseField(ofJson);
                    p      <- forM (x <- JsonCodec.requireFloat("p", m)) yield capPowExponent(x)
                ) yield ShaderDoc.Field.Pow({ of = of, p = p })
            case "time" =>
                forM (
                    scale      <- JsonCodec.requireFloat("scale", m);
                    offsetJson <- JsonCodec.requireKey("offset", m);
                    offset     <- parseField(offsetJson)
                ) yield ShaderDoc.Field.Time({ scale = scale, offset = offset })
            case "tile" =>
                forM (
                    tiles  <- parseVec2("tiles", m);
                    ofJson <- JsonCodec.requireKey("of", m);
                    of     <- parseField(ofJson)
                ) yield ShaderDoc.Field.Tiling({ tiles = tiles, of = of })
            case "snap" =>
                forM (
                    cells  <- vec2Or("cells", { x = 8.0, y = 8.0 }, m);
                    ofJson <- JsonCodec.requireKey("of", m);
                    of     <- parseField(ofJson)
                ) yield ShaderDoc.Field.Snap({ cells = cells, of = of })
            case "use" =>
                forM (name <- JsonCodec.requireString("name", m)) yield ShaderDoc.Field.Ref(name)
            case "tex" =>
                forM (
                    name <- JsonCodec.requireString("name", m);
                    chan <- parseChan(m)
                ) yield ShaderDoc.Field.Tex({ name = name, chan = chan })
            case "shift" =>
                forM (
                    dxJson <- JsonCodec.requireKey("dx", m);
                    dx     <- parseField(dxJson);
                    dyJson <- JsonCodec.requireKey("dy", m);
                    dy     <- parseField(dyJson);
                    ofJson <- JsonCodec.requireKey("of", m);
                    of     <- parseField(ofJson)
                ) yield ShaderDoc.Field.Shift({ dx = dx, dy = dy, of = of })
            case "blur" =>
                forM (
                    name   <- JsonCodec.requireString("name", m);
                    chan   <- parseChan(m);
                    radius <- vec2Or("radius", { x = 0.01, y = 0.01 }, m);
                    taps   <- intOr("taps", 24, m);
                    amount <- match Map.get("amount", m) {
                        case None    => Ok(ShaderDoc.Field.Const(1.0))
                        case Some(j) => parseField(j)
                    }
                ) yield ShaderDoc.Field.TexBlur({ name = name, chan = chan, radius = radius, taps = taps, amount = amount })
            case "texSize" =>
                forM (
                    name <- JsonCodec.requireString("name", m);
                    axis <- parseAxis(m)
                ) yield ShaderDoc.Field.TexSize({ name = name, axis = axis })
            case "sampler" =>
                forM (
                    filter <- parseFilter(m);
                    ofJson <- JsonCodec.requireKey("of", m);
                    of     <- parseField(ofJson)
                ) yield ShaderDoc.Field.Sampler({ filter = filter, of = of })
            case "param" =>
                forM (
                    name <- JsonCodec.requireString("name", m);
                    ok   <- if (ShaderDoc.paramNameOk(name)) Ok(name)
                            else Err(err("param name must be letters, digits or '_' (got '${name}')"))
                ) yield ShaderDoc.Field.Param({ name = ok })
            case "rectSize" =>
                forM (axis <- parseAxis(m)) yield ShaderDoc.Field.RectSize({ axis = axis })
            case "world" =>
                forM (axis <- parseAxis3(m)) yield ShaderDoc.Field.World({ axis = axis })
            case "positionOffset" =>
                forM (axis <- parseAxis3(m)) yield ShaderDoc.Field.PositionOffset({ axis = axis })
            case "normal" =>
                forM (axis <- parseAxis3(m)) yield ShaderDoc.Field.Normal({ axis = axis })
            case "vertexColor" =>
                forM (chan <- parseChan(m)) yield ShaderDoc.Field.VertexColor({ chan = chan })
            case "sceneColor" =>
                forM (
                    chan       <- parseChan(m);
                    refraction <- JsonCodec.requireFloat("refraction", m);
                    dxJson     <- JsonCodec.requireKey("dx", m);
                    dx         <- parseField(dxJson);
                    dyJson     <- JsonCodec.requireKey("dy", m);
                    dy         <- parseField(dyJson)
                ) yield ShaderDoc.Field.SceneColor({ chan = chan, refraction = refraction, dx = dx, dy = dy })
            case "sceneDepthDifference" =>
                forM (vertical <- JsonCodec.requireKey("vertical", m) |> Result.flatMap(j -> match j {
                    case JBool(b) => Ok(b)
                    case _        => Err(err("'vertical' must be a boolean"))
                })) yield ShaderDoc.Field.SceneDepthDifference({ vertical = vertical })
            case "at" =>
                forM (
                    uJson  <- JsonCodec.requireKey("u", m);
                    u      <- parseField(uJson);
                    vJson  <- JsonCodec.requireKey("v", m);
                    v      <- parseField(vJson);
                    ofJson <- JsonCodec.requireKey("of", m);
                    of     <- parseField(ofJson)
                ) yield ShaderDoc.Field.At({ u = u, v = v, of = of })
            case "triplanar" =>
                forM (
                    scale     <- JsonCodec.requireFloatOr("scale", 1.0, m);
                    sharpness <- JsonCodec.requireFloatOr("sharpness", 4.0, m);
                    ofJson    <- JsonCodec.requireKey("of", m);
                    of        <- parseField(ofJson)
                ) yield ShaderDoc.Field.Triplanar({ scale = scale, sharpness = sharpness, of = of })
            case other => Err(err("unknown field kind: '${other}'"))
        }

    def parseAxis(m: Map[String, Json]): Result[JsonError, ShaderDoc.Axis] =
        forM (s <- JsonCodec.requireString("axis", m); a <- match s {
            case "u" => Ok(ShaderDoc.Axis.U)
            case "v" => Ok(ShaderDoc.Axis.V)
            case other => Err(err("axis must be 'u'/'v' (got '${other}')"))
        }) yield a

    // world / normal の軸は "axis":"x"/"y"/"z"（uv の "u"/"v" とは別の語彙 — 3D の軸は 3 つある）。
    def parseAxis3(m: Map[String, Json]): Result[JsonError, ShaderDoc.Axis3] =
        forM (s <- JsonCodec.requireString("axis", m); a <- match s {
            case "x" => Ok(ShaderDoc.Axis3.X)
            case "y" => Ok(ShaderDoc.Axis3.Y)
            case "z" => Ok(ShaderDoc.Axis3.Z)
            case other => Err(err("axis must be 'x'/'y'/'z' (got '${other}')"))
        }) yield a

    // hash2 の成分（x か y）は "comp":"u"/"v"。Axis を共有（Uv の axis と同じ語彙）。
    def parseComp(m: Map[String, Json]): Result[JsonError, ShaderDoc.Axis] =
        forM (s <- JsonCodec.requireString("comp", m); a <- match s {
            case "u" => Ok(ShaderDoc.Axis.U)
            case "v" => Ok(ShaderDoc.Axis.V)
            case other => Err(err("comp must be 'u'/'v' (got '${other}')"))
        }) yield a

    // tex のチャンネルは "chan":"r"/"g"/"b"/"a"（省略時 r）。
    def parseChan(m: Map[String, Json]): Result[JsonError, ShaderDoc.TexChan] =
        match Map.get("chan", m) {
            case None => Ok(ShaderDoc.TexChan.R)
            case Some(_) => forM (s <- JsonCodec.requireString("chan", m); c <- match s {
                case "r" => Ok(ShaderDoc.TexChan.R)
                case "g" => Ok(ShaderDoc.TexChan.G)
                case "b" => Ok(ShaderDoc.TexChan.B)
                case "a" => Ok(ShaderDoc.TexChan.A)
                case other => Err(err("tex chan must be 'r'/'g'/'b'/'a' (got '${other}')"))
            }) yield c
        }

    // hash の bucket は省略可（無ければ None）。在れば Field として読む。
    def parseBucket(m: Map[String, Json]): Result[JsonError, Option[ShaderDoc.Field]] =
        match Map.get("bucket", m) {
            case None    => Ok(None)
            case Some(j) => parseField(j) |> Result.map(Some)
        }

    def parseBinOp(m: Map[String, Json]): Result[JsonError, ShaderDoc.BinOp] =
        forM (s <- JsonCodec.requireString("op", m); o <- match s {
            case "add"  => Ok(ShaderDoc.BinOp.Add)
            case "sub"  => Ok(ShaderDoc.BinOp.Sub)
            case "mul"  => Ok(ShaderDoc.BinOp.Mul)
            case "min"  => Ok(ShaderDoc.BinOp.Min)
            case "max"  => Ok(ShaderDoc.BinOp.Max)
            case "step" => Ok(ShaderDoc.BinOp.Step)
            case "div"  => Ok(ShaderDoc.BinOp.Div)
            case "powPositive" => Ok(ShaderDoc.BinOp.PowPositive)
            case other  => Err(err("math2 op must be add/sub/mul/min/max/step/div/powPositive (got '${other}')"))
        }) yield o

    def parseUnOp(m: Map[String, Json]): Result[JsonError, ShaderDoc.UnOp] =
        forM (s <- JsonCodec.requireString("op", m); o <- match s {
            case "neg"      => Ok(ShaderDoc.UnOp.Neg)
            case "abs"      => Ok(ShaderDoc.UnOp.Abs)
            case "fract"    => Ok(ShaderDoc.UnOp.Fract)
            case "floor"    => Ok(ShaderDoc.UnOp.Floor)
            case "sin"      => Ok(ShaderDoc.UnOp.Sin)
            case "cos"      => Ok(ShaderDoc.UnOp.Cos)
            case "sat"      => Ok(ShaderDoc.UnOp.Sat)
            case "oneMinus" => Ok(ShaderDoc.UnOp.OneMinus)
            case "sqrt"     => Ok(ShaderDoc.UnOp.Sqrt)
            case "fwidth"   => Ok(ShaderDoc.UnOp.Fwidth)
            case "log2"     => Ok(ShaderDoc.UnOp.Log2)
            case other      => Err(err("math1 op must be neg/abs/fract/floor/sin/cos/sat/oneMinus/sqrt/log2/fwidth (got '${other}')"))
        }) yield o

    def parseWorleyOut(m: Map[String, Json]): Result[JsonError, ShaderDoc.WorleyOut] =
        forM (s <- JsonCodec.requireString("out", m); o <- match s {
            case "f1"    => Ok(ShaderDoc.WorleyOut.F1)
            case "f2"    => Ok(ShaderDoc.WorleyOut.F2)
            case "f2mf1" => Ok(ShaderDoc.WorleyOut.F2mF1)
            case other   => Err(err("worley out must be 'f1'/'f2'/'f2mf1' (got '${other}')"))
        }) yield o

    /// "scroll": {"x":.., "y":..} を Vec2 へ。
    /// fbmTile の period を格子のマス数（1 以上の整数）にする。直したら 1 行知らせる（使う所の ShaderEval.periodCells は黙って直す）。
    // WhyNot: 整数でない period を Err にしない — 前の版の shader.json は小数の period で読めていたので、起動を止めずに近い模様で描く。
    def wholePeriod(p: Vec2.Vec2): Vec2.Vec2 =
        let w: Vec2.Vec2 = { x = Float64.max(1.0, Float64.floor(p#x)), y = Float64.max(1.0, Float64.floor(p#y)) };
        if (w#x == p#x and w#y == p#y) p
        else Log.fellBackThen("shader", "fbmTile の period (${p#x}, ${p#y})", "(${w#x}, ${w#y})", "period は格子のマス数なので 1 以上の整数", w)

    def parseVec2(key: String, m: Map[String, Json]): Result[JsonError, Vec2.Vec2] =
        JsonCodec.requireKey(key, m) |> Result.flatMap(json -> match json {
            case JObject(vm) => forM (x <- JsonCodec.requireFloat("x", vm); y <- JsonCodec.requireFloat("y", vm)) yield ({ x = x, y = y }: Vec2.Vec2)
            case _           => Err(err("'${key}' must be {x, y}"))
        })

    /// 省略できる {x, y}（無ければ fallback）。在れば parseVec2 と同じ厳しさで読む。
    def vec2Or(key: String, fallback: Vec2.Vec2, m: Map[String, Json]): Result[JsonError, Vec2.Vec2] =
        match Map.get(key, m) {
            case None    => Ok(fallback)
            case Some(_) => parseVec2(key, m)
        }

    /// 色: "#rrggbb" か {"r":..,"g":..,"b":..}（0..1）か "@名前"（palette 引き）。
    /// palette が空なら "@名前" は必ず Err になる — 解けない名前を灰色などに落とすと、
    /// 色票の綴り違いが絵の中に隠れてしまう。
    def parseColorWith(palette: Map[String, Color], json: Json): Result[JsonError, Color] =
        match json {
            case JString(s)  =>
                if (String.startsWith(prefix = "@", s))
                    Map.get(String.drop(1, s), palette)
                        |> Option.toOk(err("unknown palette color '${s}' (defined: ${paletteNames(palette)})"))
                else parseHexColor(s)
            case JObject(m)  =>
                forM (r <- JsonCodec.requireFloat("r", m); g <- JsonCodec.requireFloat("g", m); b <- JsonCodec.requireFloat("b", m))
                    yield ({ r = unit01(r), g = unit01(g), b = unit01(b) }: Color)
            case _ => Err(err("color must be \"#rrggbb\", \"@name\" or {r,g,b}"))
        }

    /// 色票に載っている名前を読みやすく並べる（空なら "none"）。
    def paletteNames(palette: Map[String, Color]): String =
        let names = Map.keysOf(palette) |> Set.toList;
        if (List.isEmpty(names)) "none" else String.intercalate(", ", names)

    def parseHexColor(s: String): Result[JsonError, Color] =
        let hex = if (String.startsWith({ prefix = "#" }, s)) String.drop(1, s) else s;
        if (String.length(hex) != 6) Err(err("color hex must be #rrggbb (got '${s}')"))
        else match (hexByte(String.slice({ start = 0 }, { end = 2 }, hex)),
                    hexByte(String.slice({ start = 2 }, { end = 4 }, hex)),
                    hexByte(String.slice({ start = 4 }, { end = 6 }, hex))) {
            case (Some(r), Some(g), Some(b)) =>
                Ok({ r = Int32.toFloat64(r) / 255.0,
                     g = Int32.toFloat64(g) / 255.0,
                     b = Int32.toFloat64(b) / 255.0 })
            case _ => Err(err("color hex has non-hex digits: '${s}'"))
        }

    def hexByte(two: String): Option[Int32] =
        Int32.parse(16, two) |> Result.toOption

    // ── Util.Json 小道具（engine 契約層に閉じるため DocJson/UiDoc に頼らない）──

    def asObjKind(json: Json, label: String): Result[JsonError, (String, Map[String, Json])] =
        match json {
            case JObject(m) => forM (kind <- JsonCodec.requireString("kind", m)) yield (kind, m)
            case _          => Err(err("${label} must be an object with a 'kind'"))
        }

    def strOr(key: String, fallback: String, m: Map[String, Json]): Result[JsonError, String] =
        match Map.get(key, m) {
            case None    => Ok(fallback)
            case Some(_) => JsonCodec.requireString(key, m)
        }

    def intOr(key: String, fallback: Int32, m: Map[String, Json]): Result[JsonError, Int32] =
        match Map.get(key, m) {
            case None    => Ok(fallback)
            case Some(_) => JsonCodec.requireInt(key, m)
        }

    def err(msg: String): JsonError =
        Decode(JsonPath.empty(), TypeMismatch(msg))

    /// fbm・fbmTile の octaves を 1..12 に丸める（読み込みで 1 回だけ。GLSL・WGSL の輪と CPU の評価は丸めた数を読む）。
    /// 12 は今の Doc の最大（4）の 3 倍で、8 オクターブ目から先は 1 画素より細かく見た目が変わらない。
    // WhyNot: 丸めず Err にしない — 範囲外の 1 欄で Doc ごと既定へ落とすより、上限で描けた方が作者に優しい（blurTaps と同じ）。
    def capOctaves(n: Int32): Int32 = Int32.max(1, Int32.min(12, n))

    /// pow の指数を -256..256 に丸める（読み込みで 1 回だけ。GLSL の積の字と WGSL の sg_powi の輪の長さがこの数で頭打ちになる）。
    /// 256 は今の最大（海の照り返しの 180）より上で、WGSL の輪は 1 画素 256 回の掛け算で済む。
    // WhyNot: 小数の指数も同じ幅で丸める — 整数でない指数は GLSL の pow 1 回だが、float32 では 256 を超えると 0 か inf に張り付くだけで意味が無い。
    def capPowExponent(p: Float64): Float64 = Float64.max(-256.0, Float64.min(256.0, p))

    def unit01(x: Float64): Float64 =
        Float64.max(0.0, Float64.min(1.0, x))

    // ========================================================================
    // toJson（Spec → Json・往復テスト用）
    // ========================================================================

    pub def toJson(spec: ShaderDoc.Spec): Json =
        // bindings が空なら "shared" を出さない（既存 JSON の round-trip を 1 バイトも変えない）。
        let base = Map#{
            "name"      => JString(spec#name),
            "cycleRate" => num(spec#cycleRate),
            "out"       => outToJson(spec#out)
        };
        let full = if (List.isEmpty(spec#bindings)) base
                   else Map.insert("shared", bindingsToJson(spec#bindings), base);
        JObject(full)

    def bindingsToJson(bindings: List[(String, ShaderDoc.Field)]): Json =
        JArray(List.toVector(List.map(nf -> {
            let (name, field) = nf;
            JArray(Vector#{ JString(name), fieldToJson(field) })
        }, bindings)))

    def outToJson(out: ShaderDoc.Out): Json =
        match out {
            case ShaderDoc.Out.Fill(f) =>
                JObject(Map#{ "kind" => JString("fill"),
                              "shade" => shadeToJson(f#shade),
                              "alpha" => fieldToJson(f#alpha) })
        }

    def shadeToJson(shade: ShaderDoc.Shade): Json =
        match shade {
            case ShaderDoc.Shade.Solid(c) =>
                JObject(Map#{ "kind" => JString("solid"), "color" => colorToJson(c) })
            case ShaderDoc.Shade.Ramp(r) =>
                JObject(Map#{ "kind" => JString("ramp"),
                              "lo" => colorToJson(r#lo), "hi" => colorToJson(r#hi),
                              "field" => fieldToJson(r#field) })
            case ShaderDoc.Shade.Gradient(g) =>
                JObject(Map#{ "kind" => JString("gradient"),
                              "stops" => stopsToJson(g#stops),
                              "field" => fieldToJson(g#field) })
            case ShaderDoc.Shade.Cosine(cs) =>
                JObject(Map#{ "kind" => JString("cosine"),
                              "a" => colorToJson(cs#a), "b" => colorToJson(cs#b),
                              "c" => colorToJson(cs#c), "d" => colorToJson(cs#d),
                              "field" => fieldToJson(cs#field) })
            case ShaderDoc.Shade.Rgb(c) =>
                JObject(Map#{ "kind" => JString("rgb"), "r" => fieldToJson(c#r),
                              "g" => fieldToJson(c#g), "b" => fieldToJson(c#b) })
        }

    // stops を [[位置, 色], ..] の配列へ（色は {r,g,b}・parse は hex/{r,g,b} どちらも受ける）。
    def stopsToJson(stops: List[(Float64, Color)]): Json =
        JArray(List.toVector(List.map(sc -> {
            let (pos, color) = sc;
            JArray(Vector#{ num(pos), colorToJson(color) })
        }, stops)))

    def fieldToJson(field: ShaderDoc.Field): Json =
        match field {
            case ShaderDoc.Field.Const(v) =>
                JObject(Map#{ "kind" => JString("const"), "value" => num(v) })
            case ShaderDoc.Field.Uv(u) =>
                JObject(Map#{ "kind" => JString("uv"), "axis" => JString(axisStr(u#axis)) })
            case ShaderDoc.Field.Worley(w) =>
                JObject(Map#{ "kind" => JString("worley"), "scale" => num(w#scale),
                              "seed" => inum(w#seed), "out" => JString(worleyOutStr(w#out)) })
            case ShaderDoc.Field.Fbm(b) =>
                JObject(Map#{ "kind" => JString("fbm"), "octaves" => inum(b#octaves),
                              "scale" => num(b#scale), "seed" => inum(b#seed) })
            case ShaderDoc.Field.FbmTile(b) =>
                JObject(Map#{ "kind" => JString("fbmTile"), "octaves" => inum(b#octaves),
                              "scale" => num(b#scale), "period" => vec2ToJson(b#period),
                              "seed" => inum(b#seed) })
            case ShaderDoc.Field.Smoothstep(s) =>
                JObject(Map#{ "kind" => JString("smoothstep"), "lo" => num(s#lo),
                              "hi" => num(s#hi), "of" => fieldToJson(s#of) })
            case ShaderDoc.Field.Scaled(s) =>
                JObject(Map#{ "kind" => JString("scaled"), "factor" => num(s#factor),
                              "scroll" => vec2ToJson(s#scroll), "of" => fieldToJson(s#of) })
            case ShaderDoc.Field.Warp(wp) =>
                JObject(Map#{ "kind" => JString("warp"), "amount" => num(wp#amount),
                              "scale" => num(wp#scale), "seed" => inum(wp#seed),
                              "of" => fieldToJson(wp#of) })
            case ShaderDoc.Field.Mix(m) =>
                JObject(Map#{ "kind" => JString("mix"), "a" => fieldToJson(m#a),
                              "b" => fieldToJson(m#b), "t" => num(m#t) })
            case ShaderDoc.Field.Blend(bl) =>
                JObject(Map#{ "kind" => JString("blend"), "a" => fieldToJson(bl#a),
                              "b" => fieldToJson(bl#b), "by" => fieldToJson(bl#by) })
            case ShaderDoc.Field.Disk(d) =>
                JObject(Map#{ "kind" => JString("disk"), "cx" => num(d#cx), "cy" => num(d#cy),
                              "radius" => num(d#radius), "feather" => num(d#feather) })
            case ShaderDoc.Field.Radial(rd) =>
                JObject(Map#{ "kind" => JString("radial"), "cx" => num(rd#cx), "cy" => num(rd#cy) })
            case ShaderDoc.Field.RadialAspect(ra) =>
                JObject(Map#{ "kind" => JString("radialAspect"), "cx" => num(ra#cx),
                              "cy" => num(ra#cy), "aspect" => num(ra#aspect) })
            case ShaderDoc.Field.Quantize(q) =>
                JObject(Map#{ "kind" => JString("quantize"), "of" => fieldToJson(q#of),
                              "steps" => inum(q#steps) })
            case ShaderDoc.Field.Scales(sc) =>
                JObject(Map#{ "kind" => JString("scales"), "scale" => num(sc#scale),
                              "stagger" => num(sc#stagger) })
            case ShaderDoc.Field.Glints(g) =>
                JObject(Map#{ "kind" => JString("glints"), "scale" => num(g#scale),
                              "rate" => num(g#rate), "density" => num(g#density),
                              "seed" => inum(g#seed) })
            case ShaderDoc.Field.Ripples(rp) =>
                JObject(Map#{ "kind" => JString("ripples"), "freq" => num(rp#freq),
                              "amp" => num(rp#amp), "speed" => num(rp#speed),
                              "seed" => inum(rp#seed) })
            case ShaderDoc.Field.Sparkle(sp) =>
                JObject(Map#{ "kind" => JString("sparkle"), "scale" => num(sp#scale),
                              "rate" => num(sp#rate), "density" => num(sp#density),
                              "seed" => inum(sp#seed) })
            case ShaderDoc.Field.Hash1(h) =>
                withBucket(Map#{ "kind" => JString("hash1"), "scale" => num(h#scale),
                                 "seed" => inum(h#seed) }, h#bucket)
            case ShaderDoc.Field.Hash2(h) =>
                withBucket(Map#{ "kind" => JString("hash2"), "scale" => num(h#scale),
                                 "seed" => inum(h#seed), "comp" => JString(axisStr(h#comp)) }, h#bucket)
            case ShaderDoc.Field.Bin(bn) =>
                JObject(Map#{ "kind" => JString("math2"), "op" => JString(binOpStr(bn#op)),
                              "a" => fieldToJson(bn#a), "b" => fieldToJson(bn#b) })
            case ShaderDoc.Field.Un(un) =>
                JObject(Map#{ "kind" => JString("math1"), "op" => JString(unOpStr(un#op)),
                              "of" => fieldToJson(un#of) })
            case ShaderDoc.Field.Pow(pw) =>
                JObject(Map#{ "kind" => JString("pow"), "of" => fieldToJson(pw#of), "p" => num(pw#p) })
            case ShaderDoc.Field.Time(tm) =>
                JObject(Map#{ "kind" => JString("time"), "scale" => num(tm#scale),
                              "offset" => fieldToJson(tm#offset) })
            case ShaderDoc.Field.Tiling(tl) =>
                JObject(Map#{ "kind" => JString("tile"), "tiles" => vec2ToJson(tl#tiles),
                              "of" => fieldToJson(tl#of) })
            case ShaderDoc.Field.Snap(sn) =>
                JObject(Map#{ "kind" => JString("snap"), "cells" => vec2ToJson(sn#cells),
                              "of" => fieldToJson(sn#of) })
            case ShaderDoc.Field.Swirl(sw) =>
                JObject(Map#{ "kind" => JString("swirl"), "cx" => num(sw#cx), "cy" => num(sw#cy),
                              "strength" => num(sw#strength), "rate" => num(sw#rate),
                              "of" => fieldToJson(sw#of) })
            case ShaderDoc.Field.Angle(an) =>
                JObject(Map#{ "kind" => JString("angle"), "cx" => num(an#cx), "cy" => num(an#cy) })
            case ShaderDoc.Field.Rotate(rt) =>
                JObject(Map#{ "kind" => JString("rotate"), "cx" => num(rt#cx), "cy" => num(rt#cy),
                              "turns" => num(rt#turns), "rate" => num(rt#rate),
                              "of" => fieldToJson(rt#of) })
            case ShaderDoc.Field.Ref(name) =>
                JObject(Map#{ "kind" => JString("use"), "name" => JString(name) })
            case ShaderDoc.Field.Tex(tx) =>
                JObject(Map#{ "kind" => JString("tex"), "name" => JString(tx#name),
                              "chan" => JString(chanStr(tx#chan)) })
            case ShaderDoc.Field.Shift(sh) =>
                JObject(Map#{ "kind" => JString("shift"), "dx" => fieldToJson(sh#dx),
                              "dy" => fieldToJson(sh#dy), "of" => fieldToJson(sh#of) })
            case ShaderDoc.Field.TexBlur(bl) =>
                JObject(Map#{ "kind" => JString("blur"), "name" => JString(bl#name),
                              "chan" => JString(chanStr(bl#chan)), "radius" => vec2ToJson(bl#radius),
                              "taps" => num(Int32.toFloat64(bl#taps)), "amount" => fieldToJson(bl#amount) })
            case ShaderDoc.Field.TexSize(ts) =>
                JObject(Map#{ "kind" => JString("texSize"), "name" => JString(ts#name),
                              "axis" => JString(axisStr(ts#axis)) })
            case ShaderDoc.Field.Sampler(sm) =>
                JObject(Map#{ "kind" => JString("sampler"), "filter" => JString(filterStr(sm#filter)),
                              "of" => fieldToJson(sm#of) })
            case ShaderDoc.Field.Param(pm) =>
                JObject(Map#{ "kind" => JString("param"), "name" => JString(pm#name) })
            case ShaderDoc.Field.RectSize(rs) =>
                JObject(Map#{ "kind" => JString("rectSize"), "axis" => JString(axisStr(rs#axis)) })
            case ShaderDoc.Field.World(w) =>
                JObject(Map#{ "kind" => JString("world"), "axis" => JString(axis3Str(w#axis)) })
            case ShaderDoc.Field.PositionOffset(po) =>
                JObject(Map#{ "kind" => JString("positionOffset"), "axis" => JString(axis3Str(po#axis)) })
            case ShaderDoc.Field.Normal(n) =>
                JObject(Map#{ "kind" => JString("normal"), "axis" => JString(axis3Str(n#axis)) })
            case ShaderDoc.Field.VertexColor(vc) =>
                JObject(Map#{ "kind" => JString("vertexColor"), "chan" => JString(chanStr(vc#chan)) })
            case ShaderDoc.Field.SceneColor(sc) =>
                JObject(Map#{ "kind" => JString("sceneColor"), "chan" => JString(chanStr(sc#chan)), "refraction" => num(sc#refraction),
                              "dx" => fieldToJson(sc#dx), "dy" => fieldToJson(sc#dy) })
            case ShaderDoc.Field.SceneDepthDifference(sd) =>
                JObject(Map#{ "kind" => JString("sceneDepthDifference"), "vertical" => JBool(sd#vertical) })
            case ShaderDoc.Field.At(at) =>
                JObject(Map#{ "kind" => JString("at"), "u" => fieldToJson(at#u), "v" => fieldToJson(at#v), "of" => fieldToJson(at#of) })
            case ShaderDoc.Field.Triplanar(tp) =>
                JObject(Map#{ "kind" => JString("triplanar"), "scale" => num(tp#scale), "sharpness" => num(tp#sharpness), "of" => fieldToJson(tp#of) })
        }

    def filterStr(f: ShaderDoc.FilterMode): String =
        match f {
            case ShaderDoc.FilterMode.Nearest => "nearest"
            case ShaderDoc.FilterMode.Linear  => "linear"
        }

    // sampler の補間は "filter":"nearest"/"linear"（必須 — 書かない sampler は意味が無い）。
    def parseFilter(m: Map[String, Json]): Result[JsonError, ShaderDoc.FilterMode] =
        forM (s <- JsonCodec.requireString("filter", m); f <- match s {
            case "nearest" => Ok(ShaderDoc.FilterMode.Nearest)
            case "linear"  => Ok(ShaderDoc.FilterMode.Linear)
            case other     => Err(err("sampler filter must be 'nearest'/'linear' (got '${other}')"))
        }) yield f

    // bucket が None なら "bucket" キーを出さない（省略時の JSON を 1 バイトも増やさない）。
    def withBucket(base: Map[String, Json], bucket: Option[ShaderDoc.Field]): Json =
        match bucket {
            case None    => JObject(base)
            case Some(b) => JObject(Map.insert("bucket", fieldToJson(b), base))
        }

    def binOpStr(op: ShaderDoc.BinOp): String =
        match op {
            case ShaderDoc.BinOp.Add  => "add"
            case ShaderDoc.BinOp.Sub  => "sub"
            case ShaderDoc.BinOp.Mul  => "mul"
            case ShaderDoc.BinOp.Min  => "min"
            case ShaderDoc.BinOp.Max  => "max"
            case ShaderDoc.BinOp.Step => "step"
            case ShaderDoc.BinOp.Div  => "div"
            case ShaderDoc.BinOp.PowPositive => "powPositive"
        }

    def unOpStr(op: ShaderDoc.UnOp): String =
        match op {
            case ShaderDoc.UnOp.Neg      => "neg"
            case ShaderDoc.UnOp.Abs      => "abs"
            case ShaderDoc.UnOp.Fract    => "fract"
            case ShaderDoc.UnOp.Floor    => "floor"
            case ShaderDoc.UnOp.Sin      => "sin"
            case ShaderDoc.UnOp.Cos      => "cos"
            case ShaderDoc.UnOp.Sat      => "sat"
            case ShaderDoc.UnOp.OneMinus => "oneMinus"
            case ShaderDoc.UnOp.Sqrt     => "sqrt"
            case ShaderDoc.UnOp.Fwidth   => "fwidth"
            case ShaderDoc.UnOp.Log2     => "log2"
        }

    def colorToJson(c: Color): Json =
        JObject(Map#{ "r" => num(c#r), "g" => num(c#g), "b" => num(c#b) })

    def vec2ToJson(v: Vec2.Vec2): Json =
        JObject(Map#{ "x" => num(v#x), "y" => num(v#y) })

    def chanStr(c: ShaderDoc.TexChan): String =
        match c {
            case ShaderDoc.TexChan.R => "r"
            case ShaderDoc.TexChan.G => "g"
            case ShaderDoc.TexChan.B => "b"
            case ShaderDoc.TexChan.A => "a"
        }

    def axisStr(a: ShaderDoc.Axis): String =
        match a { case ShaderDoc.Axis.U => "u" case ShaderDoc.Axis.V => "v" }

    def axis3Str(a: ShaderDoc.Axis3): String =
        match a {
            case ShaderDoc.Axis3.X => "x"
            case ShaderDoc.Axis3.Y => "y"
            case ShaderDoc.Axis3.Z => "z"
        }

    def worleyOutStr(o: ShaderDoc.WorleyOut): String =
        match o {
            case ShaderDoc.WorleyOut.F1    => "f1"
            case ShaderDoc.WorleyOut.F2    => "f2"
            case ShaderDoc.WorleyOut.F2mF1 => "f2mf1"
        }

    def num(x: Float64): Json =
        JNumber(JBigDecimal.valueOf(x))

    def inum(n: Int32): Json =
        JNumber(JBigDecimal.valueOf(Int32.toFloat64(n)))

    // ========================================================================
    // load（IO はここだけ・parse は純粋のまま）
    // ========================================================================

    /// path を読んで Spec にする（読めない・崩れているときは Err）。フォールバックは呼び側が
    /// getWithDefault で与える（fail-open）。
    pub def load(path: String): Result[JsonError, ShaderDoc.Spec] \ Fs.FileRead =
        loadWith(Map.empty(), path)

    /// load の「色を名前で書ける」版（parseWith を通す）。theme から作った色票を渡す。
    pub def loadWith(palette: Map[String, Color], path: String):
            Result[JsonError, ShaderDoc.Spec] \ Fs.FileRead =
        let content = run { Fs.ReadFile.read(path) } with Fs.ReadFile.runWithFileRead;
        content
            |> Result.mapErr(readErr -> err("failed to read '${path}': ${readErr}"))
            |> Result.flatMap(text -> Util.Json.parse(String.trim(text)))
            |> Result.flatMap(json -> parseWith(palette, json))

    /// path を読み、読めない・語彙が違うときは fallback の面へ落とす（fail-open）。
    /// 知らない kind で黙って落とすと「絵だけ別物」になって原因が追えないので、
    /// 落ちた理由を標準エラーへ 1 行知らせる。呼ばれるのは読み込み・リロード時だけで
    /// 毎フレームは通らない。stdout は描き出しのログが使うので混ぜない。
    pub def loadOr(fallback: ShaderDoc.Spec, path: String): ShaderDoc.Spec \ Fs.FileRead =
        loadOrWith(Map.empty(), fallback, path)

    /// loadOr の「色を名前で書ける」版。
    pub def loadOrWith(palette: Map[String, Color], fallback: ShaderDoc.Spec, path: String):
            ShaderDoc.Spec \ Fs.FileRead =
        match loadWith(palette, path) {
            case Ok(spec) => spec
            case Err(e)   => warnFellBack(fallback, path, e)
        }

    /// 落ちた理由を知らせてから fallback を返す。
    def warnFellBack(fallback: ShaderDoc.Spec, path: String, e: JsonError): ShaderDoc.Spec =
        Log.fellBackThen("shader", path, "既定の面", describeErr(e), fallback)

    /// err が詰めた説明文を、コンテナの定型句（"type mismatch: expected"）を剥がして返す。
    def describeErr(e: JsonError): String =
        match e {
            case Decode(_, TypeMismatch(msg)) => msg
            case other                        => "${other}"
        }
}
