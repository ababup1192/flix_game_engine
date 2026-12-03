// DocSpec — Doc 1 種の欄の宣言（DocField の並び）。読む（read・loadOr）・schema（toSchema・writeSchemas）・
// 出した Doc と schema の照らし（file・checkFiles）を、この並びからだけ作る。
// ゲームは file の組の表を 1 つ持ち、テストで checkFiles が Nil・schema を書き直すのは writeSchemas（project.json の tasks）。
//
//   pub def spec(): DocSpec.Spec[Rec] = DocSpec.make("look", List#{
//       DocField.float("topDeg", r -> r#topDeg, (v, r) -> { topDeg = v | r }) |> DocField.range(0.0, 60.0),
//       DocField.hex("sky", r -> r#sky, (v, r) -> { sky = v | r }) })
//   pub def load(path: String): Rec \ Fs.FileRead = DocSpec.loadOr(spec(), defaults(), path)
//
// 読み方: 書いていない欄は seed の値・読めない欄と範囲の外の欄は seed の値のまま 1 行・知らない鍵は 1 行
// （version・title・note・$schema と "//" で始まる鍵は Doc の外形なので言わない）。
// schema は Studio の sections 方言（欄ごとに kind "field" の section・order は並びの順・default は seed を書いた物）。
pub mod DocSpec {
    use IoError.IoError
    use IoError.ErrorKind
    use Util.Json.Json
    use Util.Json.Json.{JObject, JString, JNumber}
    use DocField.Internal.Row

    /// docName = 知らせる文に出す Doc の名前・fields = 欄の宣言（schema の order はこの順）。
    enum SpecOf[r]({ docName = String, fields = List[DocField.DocField[r]] })

    /// Doc 1 種の欄の宣言（make で作る）。
    pub type alias Spec[r] = SpecOf[r]

    /// linesOf = Doc の JSON を読んで言う行・schema = toSchema の出力（r は閉じ込めて消す）。
    enum FileCheckOf({ docPath = String, schemaPath = String, linesOf = Json -> List[String], schema = Json })

    /// 出した Doc とその schema の組（file で作り、checkFiles に並べる）。
    pub type alias FileCheck = FileCheckOf

    /// 欄の宣言を並べる。同じ鍵が 2 つあれば止める（宣言の誤り）。
    pub def make(docName: String, fields: List[DocField.DocField[r]]): Spec[r] =
        let repeated = repeatedKeys(fields |> List.map(keyOf));
        if (List.isEmpty(repeated)) SpecOf.SpecOf({ docName = docName, fields = fields })
        else bug!("DocSpec.make: ${docName} の鍵が重なっている: ${String.intercalate(", ", repeated)}")

    /// json を seed の上に読む。返すのは読んだ値と、既定値のままにした欄・知らない鍵の行。
    pub def read(spec: Spec[r], seed: r, json: Json): (r, List[String]) = match json {
        case JObject(m) => readObject(spec, seed, m)
        case _          => (seed, Log.fellBackLine("doc", docNameOf(spec), "丸ごと既定値", "JSON の object でない") :: Nil)
    }

    /// path の Doc を読む。無ければ黙って seed・読めなければ 1 行言って seed・読めない欄は 1 行ずつ言ってその欄だけ seed の値。
    pub def loadOr(spec: Spec[r], seed: r, path: String): r \ Fs.FileRead =
        let readResult = run { Fs.ReadFile.read(path) } with Fs.ReadFile.runWithFileRead;
        match readResult {
            case Err(IoError(ErrorKind.NotFound, _)) => seed
            case Err(error) => Log.fellBackThen("doc", path, "丸ごと既定値", "ファイルを読めません（${error}）", seed)
            case Ok(text)   => readText(spec, seed, path, text)
        }

    /// sections 方言の schema。default は seed を書いた物。
    pub def toSchema(spec: Spec[r], seed: r): Json =
        let SpecOf.SpecOf(s) = spec;
        let sections = s#fields |> List.zipWithIndex |> List.map(match (i, f) -> {
            let row = DocField.Internal.rowOf(f);
            (row#key, sectionOf(row, i + 1, seed))
        });
        JObject(Map#{
            "//" => JString("生成物: ${s#docName} の欄の宣言（DocSpec.make）から DocSpec.writeSchemas が書く。手で直さない"),
            "version" => JNumber(JsonCodec.intToBd(1)),
            "sections" => JObject(List.toMap(sections))
        })

    /// 組ごとに schema のファイルを toSchema の出力で書き直す（中身が同じなら書かない）。返すのは書いた・書けなかった行。
    // WhyNot: Doc の方は書き直さない — Doc は人と Studio が書く値で、spec から作れるのは既定値だけ。
    pub def writeSchemas(entries: List[FileCheck]): List[String] \ {Fs.FileRead, Fs.FileWrite} =
        entries |> List.filterMap(writeSchema)

    def writeSchema(entry: FileCheck): Option[String] \ {Fs.FileRead, Fs.FileWrite} =
        let FileCheckOf.FileCheckOf(c) = entry;
        let text = pretty(c#schema) + "\n";
        if (PaletteExport.isSameAsOnDisk(c#schemaPath, text)) None
        else match (run { Fs.WriteFile.write({ str = text }, c#schemaPath) } with Fs.WriteFile.runWithFileWrite) {
            case Ok(_)      => Some("書いた: ${c#schemaPath}")
            case Err(error) => Some("${c#schemaPath}: 書けない（${error}）")
        }

    /// docPath の Doc と schemaPath の schema を spec で照らす組。seed は既定値（defaults()）。
    pub def file(spec: Spec[r], seed: r, docPath: String, schemaPath: String): FileCheck =
        FileCheckOf.FileCheckOf({ docPath = docPath, schemaPath = schemaPath,
                                  linesOf = json -> snd(read(spec, seed, json)), schema = toSchema(spec, seed) })

    /// 出した Doc が 1 行も言わずに読めるか・schema のファイルが toSchema の出力と同じか。違う所を 1 行ずつ返す（揃っていれば Nil）。
    /// schema の最上位の "//" で始まる鍵は注釈なので比べない。
    pub def checkFiles(entries: List[FileCheck]): List[String] \ Fs.FileRead =
        entries |> List.flatMap(checkFile)

    def checkFile(entry: FileCheck): List[String] \ Fs.FileRead =
        let FileCheckOf.FileCheckOf(c) = entry;
        docLines(c#docPath, c#linesOf) ::: schemaLines(c#schemaPath, c#schema)

    def docLines(path: String, linesOf: Json -> List[String]): List[String] \ Fs.FileRead = match readJsonAt(path) {
        case Err(why) => why :: Nil
        case Ok(json) => linesOf(json) |> List.map(line -> "${path}: ${line}")
    }

    def schemaLines(path: String, expected: Json): List[String] \ Fs.FileRead = match readJsonAt(path) {
        case Err(why) => why :: Nil
        case Ok(json) => schemaDiff(path, withoutNotes(json), withoutNotes(expected))
    }

    def schemaDiff(path: String, actual: Json, expected: Json): List[String] =
        if (pretty(actual) == pretty(expected)) Nil
        else {
            let a = sectionsOf(actual);
            let e = sectionsOf(expected);
            let differing = Set.union(Map.keysOf(a), Map.keysOf(e)) |> Set.toList
                |> List.filter(k -> Option.map(pretty, Map.get(k, a)) != Option.map(pretty, Map.get(k, e)));
            let place = if (List.isEmpty(differing)) "最上位" else "欄 ${String.intercalate(", ", differing)}";
            "${path}: schema が spec と違う（${place}）— DocSpec.writeSchemas で書き直す" :: Nil
        }

    def readObject(spec: Spec[r], seed: r, m: Map[String, Json]): (r, List[String]) =
        let SpecOf.SpecOf(s) = spec;
        let known = s#fields |> List.map(keyOf) |> List.toSet;
        let unknown = Map.keysOf(m) |> Set.toList
            |> List.filter(k -> not Set.memberOf(k, known) and not isOutline(k))
            |> List.map(k -> "doc: ${s#docName} の知らない鍵 ${k} を読まなかった");
        let (value, lines) = s#fields |> List.foldLeft((acc, f) -> readField(m, acc, DocField.Internal.rowOf(f)), (seed, Nil));
        (value, versionLines(s#docName, m) ::: List.reverse(lines) ::: unknown)

    def readField(m: Map[String, Json], acc: (r, List[String]), row: Row[r]): (r, List[String]) = match Map.get(row#key, m) {
        case None       => acc
        case Some(json) => readValue(row, json, acc)
    }

    def readValue(row: Row[r], json: Json, acc: (r, List[String])): (r, List[String]) =
        let (r, lines) = acc;
        match (row#decode(json, r) |> Result.flatMap(inRange(row))) {
            case Ok(next) => (next, lines)
            case Err(why) => (r, Log.fellBackLine("doc", row#key, "既定値", why) :: lines)
        }

    def inRange(row: Row[r], next: r): Result[String, r] = match row#range {
        case None           => Ok(next)
        case Some((lo, hi)) =>
            let values = row#numbers(next);
            if (List.forAll(v -> v >= lo and v <= hi, values)) Ok(next)
            else Err("範囲 ${lo}〜${hi} の外（${String.intercalate(", ", List.map(Float64.toString, values))}）")
    }

    def versionLines(docName: String, m: Map[String, Json]): List[String] =
        match Map.get("version", m) |> Option.map(JsonCodec.expectInt) {
            case None          => Nil
            case Some(Some(1)) => Nil
            case _             => "doc: ${docName} の version は 1 だけ読める（欄は 1 として読んだ）" :: Nil
        }

    def readText(spec: Spec[r], seed: r, path: String, text: String): r = match DocJson.parse(String.trim(text)) {
        case None       => Log.fellBackThen("doc", path, "丸ごと既定値", "JSON として読めない", seed)
        case Some(json) =>
            let (value, lines) = read(spec, seed, json);
            Log.warnAllThen(lines |> List.map(line -> "${path}: ${line}"), value)
    }

    def sectionOf(row: Row[r], order: Int32, seed: r): Json =
        Map#{ "kind" => JString("field"), "type" => row#typeJson, "order" => JNumber(JsonCodec.intToBd(order)), "default" => row#encode(seed) }
            |> insertSome("label", Option.map(JString, row#label))
            |> insertSome("group", Option.map(JString, row#group))
            |> insertSome("min", Option.map(match (lo, _) -> JNumber(JsonCodec.floatToBd(lo)), row#range))
            |> insertSome("max", Option.map(match (_, hi) -> JNumber(JsonCodec.floatToBd(hi)), row#range))
            |> JObject

    def insertSome(key: String, value: Option[Json], m: Map[String, Json]): Map[String, Json] = match value {
        case Some(json) => Map.insert(key, json, m)
        case None       => m
    }

    def readJsonAt(path: String): Result[String, Json] \ Fs.FileRead =
        let content = run { Fs.ReadFile.read(path) } with Fs.ReadFile.runWithFileRead;
        content
            |> Result.mapErr(error -> "${path}: 読めない（${error}）")
            |> Result.flatMap(text -> DocJson.parse(String.trim(text)) |> Option.toOk("${path}: JSON として読めない"))

    def withoutNotes(json: Json): Json = match json {
        case JObject(m) => JObject(Map.filterWithKey((k, _) -> not String.startsWith(prefix = "//", k), m))
        case other      => other
    }

    def sectionsOf(json: Json): Map[String, Json] =
        JsonCodec.expectObject(json) |> Option.flatMap(Map.get("sections")) |> Option.flatMap(JsonCodec.expectObject)
            |> Option.getWithDefault(Map.empty())

    def pretty(json: Json): String = Util.Json.toPrettyString(2, json)

    def isOutline(key: String): Bool =
        key == "version" or key == "title" or key == "note" or key == "$schema" or String.startsWith(prefix = "//", key)

    def keyOf(f: DocField.DocField[r]): String = DocField.Internal.rowOf(f)#key

    def docNameOf(spec: Spec[r]): String =
        let SpecOf.SpecOf(s) = spec;
        s#docName

    def repeatedKeys(keys: List[String]): List[String] =
        let (_, repeated) = keys |> List.foldLeft((acc, k) -> {
            let (seen, dups) = acc;
            if (Set.memberOf(k, seen)) (seen, k :: dups) else (Set.insert(k, seen), dups)
        }, (Set.empty(), Nil));
        List.reverse(repeated)
}
