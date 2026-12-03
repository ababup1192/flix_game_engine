// ShaderJson.Internal.ExprJson — 式の前段が JSON の形を見る小物（物・列・2 つ組・数・字・kind）。
// 形が違えば None か元のまま返すので、呼ぶ側は match を重ねずに Option.map で畳める。

pub mod ShaderJson.Internal.ExprJson {
    use Util.Json.Json
    use Util.Json.Json.{JObject, JArray, JNumber, JString}

    pub def objectOf(j: Json): Option[Map[String, Json]] = match j {
        case JObject(m) => Some(m)
        case _          => None
    }

    pub def arrayOf(j: Json): Option[Vector[Json]] = match j {
        case JArray(v) => Some(v)
        case _         => None
    }

    pub def stringOf(j: Json): Option[String] = match j {
        case JString(s) => Some(s)
        case _          => None
    }

    pub def numberOf(j: Json): Option[Float64] = match j {
        case JNumber(bd) => BigDecimal.tryToFloat64(bd)
        case _           => None
    }

    /// 2 つだけの列 `[a, b]`。
    pub def pairOf(j: Json): Option[(Json, Json)] =
        arrayOf(j) |> Option.flatMap(v -> if (Vector.length(v) == 2) Some((Vector.get(0, v), Vector.get(1, v))) else None)

    /// shared の 1 つ `["名前", 値]`。
    pub def namedPairOf(j: Json): Option[(String, Json)] =
        pairOf(j) |> Option.flatMap(p -> stringOf(fst(p)) |> Option.map(n -> (n, snd(p))))

    pub def pairJson(a: Json, b: Json): Json = JArray(Vector#{ a, b })

    pub def kindOf(m: Map[String, Json]): String =
        Map.get("kind", m) |> Option.flatMap(stringOf) |> Option.getWithDefault("")

    pub def stringAt(key: String, m: Map[String, Json]): Option[String] =
        Map.get(key, m) |> Option.flatMap(stringOf)

    /// 物なら中身を f で替え、物でなければそのまま。
    pub def mapObject(f: Map[String, Json] -> Map[String, Json], j: Json): Json = match j {
        case JObject(m) => JObject(f(m))
        case other      => other
    }

    /// 列なら 1 つずつ f で替え、列でなければそのまま。
    pub def mapArray(f: Json -> Json, j: Json): Json = match j {
        case JArray(v) => JArray(Vector.map(f, v))
        case other     => other
    }

    /// `[a, b]` なら b を f で替え、そうでなければそのまま。
    pub def mapSecond(f: Json -> Json, j: Json): Json =
        pairOf(j) |> Option.map(p -> pairJson(fst(p), f(snd(p)))) |> Option.getWithDefault(j)

    /// m の keys の欄を f で替える（無い欄は飛ばす）。
    pub def adjustKeys(f: Json -> Json, keys: List[String], m: Map[String, Json]): Map[String, Json] =
        List.foldLeft((acc, k) -> Map.adjust(f, k, acc), m, keys)

    /// 値が有る時だけ欄を差し替える。
    pub def insertSome(key: String, v: Option[Json], m: Map[String, Json]): Map[String, Json] =
        v |> Option.map(j -> Map.insert(key, j, m)) |> Option.getWithDefault(m)

    /// 列のどれかが None なら None。
    pub def allSome(f: a -> Option[b], xs: List[a]): Option[List[b]] = allSomeFrom(f, xs, Nil)

    def allSomeFrom(f: a -> Option[b], xs: List[a], acc: List[b]): Option[List[b]] = match xs {
        case Nil       => Some(List.reverse(acc))
        case x :: rest => f(x) |> Option.flatMap(y -> allSomeFrom(f, rest, y :: acc))
    }

}
