/// 3D VFX アセット（version 1）。位置と時刻を使って再サンプルできるレイヤーの設定。
pub mod Vfx3dDoc {
    use Util.Json.Json

    /// 定数はキー1点。寿命の進み（リボン幅のみ軌道上の進み）を0〜1で指定する。
    pub type alias Scalar = List[(Float64, Float64)]
    pub type alias Path = { travel = Vec3.Vec3, radius = Scalar, endRadius = Scalar, height = Scalar,
                            turns = Float64, spin = Float64, phase = Float64 }
    pub enum Blend with Eq { case Alpha case Emissive }
    pub enum Shape with Eq { case Quad case Box }
    pub enum Alignment with Eq { case Camera case Velocity case Axis }
    pub type alias VectorCurve = List[(Float64, Vec3.Vec3)]
    /// radius・densityByHeight の横軸は底からの高さ、heightScale・density・rotation・emission の横軸は寿命の進み。
    pub type alias Volume = { materialId = Option[String], size = Vec3.Vec3, radius = Scalar, density = Scalar, rotation = Scalar,
                              heightScale = Scalar, densityByHeight = Scalar, emission = Scalar, baseColor = Color, hotColor = Color, twist = Float64,
                              frequency = Float64, slices = Int32, resolution = Int32 }

    pub enum Kind {
        case Volume(Volume)
        case Ribbon({ width = Scalar, segments = Int32, centerOffset = VectorCurve, twist = Scalar, blend = Blend })
        case Particles({ shape = Shape, count = Int32, rate = Float64, particleLife = Float64, velocity = Vec3.Vec3,
                         accel = Vec3.Vec3, spread = Vec3.Vec3, width = Scalar, alignment = Alignment, axis = Vec3.Vec3,
                         rotation = Vec3.Vec3, angularVelocity = Vec3.Vec3, blend = Blend })
        case Mesh({ shape = Shape, scale = Vec3.Vec3, blend = Blend })
        case Decal({ size = Vec3.Vec3, normal = Vec3.Vec3 })
        case Light({ range = Float64, intensity = Scalar })
    }
    pub type alias Layer = { id = String, name = String, start = Float64, life = Float64, offset = Vec3.Vec3,
                             path = Path, color = List[(Float64, Color)], opacity = Scalar, material = Option[ShaderDoc.Spec], kind = Kind }
    pub type alias Group = { id = String, name = String, layers = List[Layer] }
    pub type alias Spec = { duration = Float64, groups = List[Group] }

    type alias Fields = Map[String, Json]

    /// グループIDとレイヤーIDは同じ名前空間。途中まで読めた場合も部分的なアセットは返さない。
    pub def parse(text: String): Result[String, Spec] =
        forM (
            json <- DocJson.parse(text) |> Option.toOk("vfx: invalid JSON");
            root <- objectOf(json);
            _ <- keys("version duration groups note", root);
            version <- required("version", numberOf, root);
            _ <- require(version == 1.0, "version: expected 1");
            duration <- required("duration", positive, root);
            groups <- entries("groups", 64, groupAt(duration), root);
            _ <- validateAsset(groups)
        ) yield {duration = duration, groups = groups}

    def groupAt(duration: Float64, at: String, json: Json): Result[String, Group] =
        forM (
            fields <- objectOf(json) |> context(at);
            id <- required("id", idOf, fields) |> context(at);
            group <- (forM (
                _ <- keys("id name layers", fields);
                name <- optional("name", id, stringOf, fields);
                layers <- entries("layers", 256, layerAt(duration), fields)
            ) yield ({id = id, name = name, layers = layers}: Group)) |> context("${at} (${id})")
        ) yield group

    def layerAt(duration: Float64, at: String, json: Json): Result[String, Layer] =
        forM (
            fields <- objectOf(json) |> context(at);
            id <- required("id", idOf, fields) |> context(at);
            layer <- layerOf(duration, id, fields) |> context("${at} (${id})")
        ) yield layer

    def layerOf(duration: Float64, id: String, fields: Fields): Result[String, Layer] =
        forM (
            name <- optional("name", id, stringOf, fields);
            start <- optional("start", 0.0, nonNegative, fields);
            life <- required("life", positive, fields);
            _ <- require(start + life <= duration, "start + life exceeds duration");
            offset <- optional("offset", Vec3.zero(), vec3Of, fields);
            path <- pathOf(fields);
            color <- optional("color", (0.0, Color.rgb(1.0, 1.0, 1.0)) :: Nil, curveOf(colorOf), fields);
            opacity <- optional("opacity", constant(1.0), curveOf(unitNumber), fields);
            kindName <- required("kind", stringOf, fields);
            kind <- kindOf(kindName, life, fields);
            material <- optional("material", None, json -> parseMaterial(kindName == "particles",json) |> Result.map(Some), fields)
        ) yield {id = id, name = name, start = start, life = life, offset = offset, path = path,
                 color = color, opacity = opacity, material = material, kind = kind}

    def pathOf(fields: Fields): Result[String, Path] =
        forM (
            p <- optional("path", Map.empty(), objectOf, fields);
            path <- readPath(p) |> context("path")
        ) yield path

    def readPath(p: Fields): Result[String, Path] =
        forM (
            _ <- keys("travel radius endRadius height turns spin phase", p);
            travel <- optional("travel", Vec3.zero(), vec3Of, p);
            radius <- optional("radius", constant(0.0), curveOf(nonNegative), p);
            endRadius <- optional("endRadius", radius, curveOf(nonNegative), p);
            height <- optional("height", constant(0.0), curveOf(numberOf), p);
            turns <- optional("turns", 0.0, numberOf, p);
            spin <- optional("spin", 0.0, numberOf, p);
            phase <- optional("phase", 0.0, numberOf, p)
        ) yield {travel = travel, radius = radius, endRadius = endRadius, height = height,
                 turns = turns, spin = spin, phase = phase}

    def layerKeys(extra: String, fields: Fields): Result[String, Unit] =
        keys("id name start life offset path color opacity kind ${extra}", fields)

    def kindOf(name: String, life: Float64, fields: Fields): Result[String, Kind] =
        match name {
            case "volume" => volumeOf(fields) |> Result.map(Kind.Volume)
            case "ribbon" => forM (
                _ <- layerKeys("width segments centerOffset twist blend material", fields);
                width <- optional("width", constant(0.1), curveOf(nonNegative), fields);
                centerOffset <- optional("centerOffset", Nil, vectorCurveOf, fields);
                twist <- optional("twist", constant(0.0), curveOf(numberOf), fields);
                segments <- optional("segments", 24, integerIn(1, 256), fields);
                blend <- blendOf(fields)
            ) yield Kind.Ribbon({width = width, segments = segments, centerOffset = centerOffset, twist = twist, blend = blend})
            case "particles" => forM (
                _ <- layerKeys("shape count rate particleLife velocity accel spread width alignment axis rotation angularVelocity blend material", fields);
                shape <- optional("shape", Shape.Quad, meshShape, fields);
                alignment <- optional("alignment", if (shape == Shape.Quad) Alignment.Camera else Alignment.Axis, alignmentOf, fields);
                axis <- optional("axis", Vec3.v3(0.0,1.0,0.0), normalOf, fields);
                rotation <- optional("rotation", Vec3.zero(), vec3Of, fields);
                angularVelocity <- optional("angularVelocity", Vec3.zero(), vec3Of, fields);
                count <- optional("count", 1, integerIn(1, 4096), fields);
                rate <- optional("rate", 0.0, nonNegative, fields);
                particleLife <- optional("particleLife", life, positive, fields);
                velocity <- optional("velocity", Vec3.zero(), vec3Of, fields);
                accel <- optional("accel", Vec3.zero(), vec3Of, fields);
                spread <- optional("spread", Vec3.zero(), vec3Of, fields);
                _ <- require(spread#x >= 0.0 and spread#y >= 0.0 and spread#z >= 0.0, "spread must be non-negative");
                width <- optional("width", constant(0.1), curveOf(nonNegative), fields);
                blend <- blendOf(fields)
            ) yield Kind.Particles({shape = shape, count = count, rate = rate, particleLife = particleLife, velocity = velocity,
                                    accel = accel, spread = spread, width = width, alignment = alignment, axis = axis,
                                    rotation = rotation, angularVelocity = angularVelocity, blend = blend})
            case "mesh" => forM (
                _ <- layerKeys("shape scale blend material", fields);
                shape <- optional("shape", Shape.Quad, meshShape, fields);
                scale <- optional("scale", Vec3.one(), sizeOf, fields);
                blend <- blendOf(fields)
            ) yield Kind.Mesh({shape = shape, scale = scale, blend = blend})
            case "decal" => forM (
                _ <- layerKeys("size normal material", fields);
                _ <- require(Option.isEmpty(Map.get("path", fields)), "path: use offset for a static projected decal");
                size <- optional("size", Vec3.one(), sizeOf, fields);
                normal <- optional("normal", Vec3.v3(0.0, 1.0, 0.0), normalOf, fields)
            ) yield Kind.Decal({size = size, normal = normal})
            case "light" => forM (
                _ <- layerKeys("range intensity", fields);
                range <- optional("range", 1.0, positive, fields);
                intensity <- optional("intensity", constant(1.0), curveOf(nonNegative), fields)
            ) yield Kind.Light({range = range, intensity = intensity})
            case _ => Err("kind: unknown layer kind '${name}'")
        }

    def volumeOf(fields: Fields): Result[String, Volume] =
        forM (
            _ <- layerKeys("materialId size radius heightScale densityByHeight density rotation emission baseColor hotColor twist frequency slices resolution material", fields);
            materialId <- optional("materialId", None, json -> idOf(json) |> Result.map(id -> Some(id)), fields);
            size <- optional("size", Vec3.one(), sizeOf, fields);
            radius <- optional("radius", constant(1.0), curveOf(unitNumber), fields);
            heightScale <- optional("heightScale", constant(1.0), curveOf(nonNegative), fields);
            densityByHeight <- optional("densityByHeight", constant(1.0), curveOf(nonNegative), fields);
            density <- optional("density", constant(1.0), curveOf(nonNegative), fields);
            rotation <- optional("rotation", constant(0.0), curveOf(numberOf), fields);
            emission <- optional("emission", constant(0.0), curveOf(nonNegative), fields);
            baseColor <- optional("baseColor", Color.rgb(1.0, 1.0, 1.0), colorOf, fields);
            hotColor <- optional("hotColor", Color.rgb(1.0, 1.0, 1.0), colorOf, fields);
            twist <- optional("twist", 0.0, numberOf, fields);
            frequency <- optional("frequency", 1.0, positive, fields);
            slices <- optional("slices", 16, integerIn(2, 64), fields);
            resolution <- optional("resolution", 24, integerIn(2, 64), fields)
        ) yield {materialId = materialId, size = size, radius = radius, density = density, rotation = rotation, emission = emission,
                 heightScale = heightScale, densityByHeight = densityByHeight,
                 baseColor = baseColor, hotColor = hotColor, twist = twist, frequency = frequency,
                 slices = slices, resolution = resolution}

    /// ShaderDoc の時計はシーンが所有する。スクラブできる素材は vfxTime から時間を得る。
    def parseMaterial(particles: Bool, json: Json): Result[String, ShaderDoc.Spec] =
        forM (
            spec <- ShaderJson.parse(json) |> Result.mapErr(DocJson.describe);
            _ <- require(spec#cycleRate == 0.0, "cycleRate uses scene time; animate from param vfxTime");
            _ <- List.foldLeft(ShaderDoc.foldField(materialField(particles)), Ok(()), ShaderDoc.fieldsOf(spec))
        ) yield spec

    def materialField(particles: Bool, previous: Result[String, Unit], field: ShaderDoc.Field): Result[String, Unit] =
        Result.flatMap(_ -> match field {
            case ShaderDoc.Field.Param(p) if p#name != "vfxTime" and not (particles and (p#name == "vfxParticleAge" or p#name == "vfxParticleRandom")) => Err("unknown material param '${p#name}'")
            case ShaderDoc.Field.Time(_) => clockError("time")
            case ShaderDoc.Field.Scaled(s) if s#scroll#x != 0.0 or s#scroll#y != 0.0 => clockError("scaled.scroll")
            case ShaderDoc.Field.Swirl(s) if s#rate != 0.0 => clockError("swirl.rate")
            case ShaderDoc.Field.Rotate(s) if s#rate != 0.0 => clockError("rotate.rate")
            case ShaderDoc.Field.Glints(s) if s#rate != 0.0 => clockError("glints.rate")
            case ShaderDoc.Field.Ripples(s) if s#speed != 0.0 => clockError("ripples.speed")
            case ShaderDoc.Field.Sparkle(s) if s#rate != 0.0 => clockError("sparkle.rate")
            case ShaderDoc.Field.Tex(s) => Err("external texture '${s#name}' is not bound")
            case ShaderDoc.Field.TexSize(s) => Err("external texture '${s#name}' is not bound")
            case ShaderDoc.Field.TexBlur(s) => Err("external texture '${s#name}' is not bound")
            case ShaderDoc.Field.RectSize(_) => Err("rectSize requires a 2D surface")
            case _ => Ok(())
        }, previous)

    def clockError(field: String): Result[String, Unit] =
        Err("${field} uses scene time; animate from param vfxTime")

    def meshShape(json: Json): Result[String, Shape] =
        match JsonCodec.expectString(json) {
            case Some("quad") => Ok(Shape.Quad)
            case Some("box") => Ok(Shape.Box)
            case _ => Err("expected 'quad' or 'box'")
        }

    def blendOf(fields: Fields): Result[String, Blend] =
        match optional("blend", "alpha", stringOf, fields) {
            case Ok("alpha") => Ok(Blend.Alpha)
            case Ok("emissive") => Ok(Blend.Emissive)
            case Ok(_) => Err("blend: expected 'alpha' or 'emissive'")
            case Err(e) => Err(e)
        }

    def constant(value: Float64): Scalar = (0.0, value) :: Nil

    def curveOf(read: Json -> Result[String, a], json: Json): Result[String, List[(Float64, a)]] =
        match JsonCodec.expectArray(json) {
            case None => read(json) |> Result.map(value -> (0.0, value) :: Nil)
            case Some(arr) => forM (
                _ <- require(Vector.length(arr) >= 1 and Vector.length(arr) <= 256, "expected 1..256 keys");
                points <- Result.traverse(entry -> {
                    let (i, point) = entry;
                    keyOf(read, point) |> context("[${i}]")
                }, List.zipWithIndex(Vector.toList(arr)));
                _ <- increasing(-1.0, points)
            ) yield points
        }

    def keyOf(read: Json -> Result[String, a], json: Json): Result[String, (Float64, a)] =
        match JsonCodec.expectArray(json) |> Option.map(Vector.toList) {
            case Some(time :: value :: Nil) => forM (
                t <- unitNumber(time); v <- read(value)
            ) yield (t, v)
            case _ => Err("expected [time, value]")
        }

    def increasing(last: Float64, points: List[(Float64, a)]): Result[String, Unit] =
        match points {
            case Nil => Ok(())
            case (time, _) :: rest =>
                if (time > last) increasing(time, rest) else Err("curve times must be strictly increasing")
        }

    def colorOf(json: Json): Result[String, Color] =
        match JsonCodec.expectString(json) {
            case Some(s) => Color.hex(s) |> Option.toOk("expected hex RGB color")
            case None => Err("expected hex RGB color")
        }

    def vec3Of(json: Json): Result[String, Vec3.Vec3] =
        match JsonCodec.expectArray(json) |> Option.map(Vector.toList) {
            case Some(x :: y :: z :: Nil) => forM (
                a <- numberOf(x); b <- numberOf(y); c <- numberOf(z)
            ) yield Vec3.v3(a, b, c)
            case _ => Err("expected [x, y, z]")
        }

    def vectorCurveOf(json: Json): Result[String, VectorCurve] = match vec3Of(json) {
        case Ok(v) => Ok((0.0, v) :: Nil)
        case Err(_) => curveOf(vec3Of, json)
    }

    def alignmentOf(json: Json): Result[String, Alignment] =
        match JsonCodec.expectString(json) {
            case Some("camera") => Ok(Alignment.Camera)
            case Some("velocity") => Ok(Alignment.Velocity)
            case Some("axis") => Ok(Alignment.Axis)
            case _ => Err("expected camera, velocity, or axis")
        }

    def normalOf(json: Json): Result[String, Vec3.Vec3] =
        forM (
            v <- vec3Of(json);
            normal <- {
                // WhyNot: 有限な座標でも長さの二乗はオーバーフロー・アンダーフローする。
                let scale = Float64.max(Float64.abs(v#x), Float64.max(Float64.abs(v#y), Float64.abs(v#z)));
                if (scale == 0.0) Err("expected a nonzero normal")
                else Ok(Vec3.normalized(Vec3.v3(v#x / scale, v#y / scale, v#z / scale)))
            }
        ) yield normal

    def sizeOf(json: Json): Result[String, Vec3.Vec3] =
        forM (
            v <- vec3Of(json);
            _ <- require(v#x > 0.0 and v#y > 0.0 and v#z > 0.0, "size components must be positive")
        ) yield v

    def numberOf(json: Json): Result[String, Float64] =
        match JsonCodec.expectFloat(json) {
            case Some(x) if not Float64.isNan(x) and not Float64.isInfinite(x) => Ok(x)
            case _ => Err("expected a finite number")
        }

    def positive(json: Json): Result[String, Float64] =
        forM (x <- numberOf(json); _ <- require(x > 0.0, "expected a positive number")) yield x

    def nonNegative(json: Json): Result[String, Float64] =
        forM (x <- numberOf(json); _ <- require(x >= 0.0, "expected a non-negative number")) yield x

    def unitNumber(json: Json): Result[String, Float64] =
        forM (x <- numberOf(json); _ <- require(x >= 0.0 and x <= 1.0, "expected 0..1")) yield x

    def integerIn(lo: Int32, hi: Int32, json: Json): Result[String, Int32] =
        forM (
            x <- numberOf(json);
            _ <- require(x >= Int32.toFloat64(lo) and x <= Int32.toFloat64(hi) and Float64.floor(x) == x,
                         "expected an integer in ${lo}..${hi}");
            i <- Float64.tryToInt32(x) |> Option.toOk("expected an integer")
        ) yield i

    def idOf(json: Json): Result[String, String] =
        forM (s <- stringOf(json); _ <- require(String.trim(s) != "", "empty id")) yield s
    def stringOf(json: Json): Result[String, String] = JsonCodec.expectString(json) |> Option.toOk("expected a string")
    def objectOf(json: Json): Result[String, Fields] = JsonCodec.expectObject(json) |> Option.toOk("expected an object")

    def required(key: String, read: Json -> Result[String, a], fields: Fields): Result[String, a] =
        match Map.get(key, fields) {
            case None => Err("${key}: missing field")
            case Some(json) => read(json) |> context(key)
        }

    def optional(key: String, fallback: a, read: Json -> Result[String, a], fields: Fields): Result[String, a] =
        match Map.get(key, fields) {
            case None => Ok(fallback)
            case Some(json) => read(json) |> context(key)
        }

    def context(label: String, result: Result[String, a]): Result[String, a] =
        Result.mapErr(e -> "${label}: ${e}", result)

    def require(ok: Bool, why: String): Result[String, Unit] =
        if (ok) Ok(()) else Err(why)

    def keys(allowed: String, fields: Fields): Result[String, Unit] =
        let names = List.toSet(TextSplit.split(" ", allowed));
        match Map.toList(fields) |> List.find(entry -> not Set.memberOf(fst(entry), names)) {
            case None => Ok(())
            case Some((unknown, _)) => Err("${unknown}: unknown field")
        }

    def entries(key: String, limit: Int32, read: (String, Json) -> Result[String, a], fields: Fields): Result[String, List[a]] =
        match Map.get(key, fields) |> Option.flatMap(JsonCodec.expectArray) {
            case Some(arr) if Vector.length(arr) > 0 and Vector.length(arr) <= limit =>
                Result.traverse(entry -> {
                    let (i, json) = entry;
                    read("${key}[${i}]", json)
                }, List.zipWithIndex(Vector.toList(arr)))
            case _ => Err("${key}: expected 1..${limit} entries")
        }

    def validateAsset(groups: List[Group]): Result[String, Unit] =
        let layers = List.flatMap(g -> g#layers, groups);
        let named = List.flatMap(g -> (g#id, "groups (${g#id})") ::
            List.map(l -> (l#id, "groups (${g#id}).layers (${l#id})"), g#layers), groups);
        let counts = List.foldLeft((acc, l) -> match l#kind {
            case Kind.Particles(p) => {particles = acc#particles + p#count | acc}
            case Kind.Ribbon(r) => {segments = acc#segments + r#segments | acc}
            case Kind.Light(_) => {lights = acc#lights + 1 | acc}
            case Kind.Volume(v) => {volumeCells = acc#volumeCells + v#slices * v#resolution * v#resolution | acc}
            case _ => acc
        }, {particles = 0, segments = 0, lights = 0, volumeCells = 0}, layers);
        forM (
            _ids <- List.foldLeft((acc, pair) -> {
                let (id, path) = pair;
                Result.flatMap(seen -> if (Set.memberOf(id, seen)) Err("${path}.id: duplicate '${id}'")
                    else Ok(Set.insert(id, seen)), acc)
            }, Ok(Set.empty()), named);
            _ <- require(List.length(layers) <= 256, "groups.layers: at most 256 layers per asset");
            _ <- require(counts#particles <= 16384, "groups.layers.count: at most 16384 particles per asset");
            _ <- require(counts#segments <= 8192, "groups.layers.segments: at most 8192 ribbon segments per asset");
            _ <- require(counts#lights <= 64, "groups.layers: at most 64 point lights per asset");
            _ <- require(counts#volumeCells <= 262144, "groups.layers: at most 262144 volume cells per asset")
        ) yield ()
}
