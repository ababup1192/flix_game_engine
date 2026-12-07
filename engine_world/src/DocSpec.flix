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
    use Util.Json.Json
    use Util.Json.Json.{JObject, JString, JNumber}
    use DocField.Internal.{Row, erase, restore}
    import java.lang.Object

    /// docName = 知らせる文に出す Doc の名前・rows = 欄の宣言の中身（schema の order はこの順・Doc の型は Object に消してある）・known = rows の鍵。
    /// 読む・schema の本文はこれだけを受ける（DocField.Internal の頭の WhyNot）。
    type alias Body = { docName = String, rows = List[Row[Object]], known = Set[String] }

    /// Body の型を消す前の形（rows の Doc の型が r）。
    enum SpecOf[r]({ docName = String, rows = List[Row[r]], known = Set[String] })

    /// Doc 1 種の欄の宣言（make で作る）。
    pub type alias Spec[r] = SpecOf[r]

    /// linesOf = Doc の JSON を読んで言う行・schema = toSchema の出力・seedDoc = toJson の出力（r は閉じ込めて消す）。
    enum FileCheckOf({ docPath = String, schemaPath = String, linesOf = Json -> List[String], schema = Json, seedDoc = Json })

    /// 出した Doc とその schema の組（file で作り、checkFiles に並べる）。
    pub type alias FileCheck = FileCheckOf

    /// 欄の宣言を並べる。同じ鍵が 2 つあれば止める（宣言の誤り）。
    pub def make(docName: String, fields: List[DocField.DocField[r]]): Spec[r] =
        let rows = fields |> List.map(DocField.Internal.rowOf);
        SpecOf.SpecOf({ docName = docName, rows = rows, known = knownKeysOf(docName, DocField.Internal.eraseRows(rows)) })

    def knownKeysOf(docName: String, rows: List[Row[Object]]): Set[String] =
        let keys = rows |> List.map(row -> row#key);
        let repeated = repeatedKeys(keys);
        if (List.isEmpty(repeated)) List.toSet(keys)
        else bug!("DocSpec.make: ${docName} の鍵が重なっている: ${String.intercalate(", ", repeated)}")

    /// json を seed の上に読む。返すのは読んだ値と、既定値のままにした欄・知らない鍵の行。
    pub def read(spec: Spec[r], seed: r, json: Json): (r, List[String]) =
        let (value, lines) = readAt(bodyIn(spec), erase(seed), json);
        (restore(value), lines)

    /// path の Doc を読む。無ければ黙って seed・読めなければ 1 行言って seed・読めない欄は 1 行ずつ言ってその欄だけ seed の値。
    pub def loadOr(spec: Spec[r], seed: r, path: String): r \ Fs.FileRead = restore(loadAt(bodyIn(spec), erase(seed), path))

    def bodyIn(spec: Spec[r]): Body =
        let SpecOf.SpecOf(s) = spec;
        { docName = s#docName, rows = DocField.Internal.eraseRows(s#rows), known = s#known }

    def readAt(body: Body, seed: Object, json: Json): (Object, List[String]) = match json {
        case JObject(m) => readObject(body, seed, m)
        case _          => (seed, Log.fellBackLine("doc", body#docName, "丸ごと既定値", "JSON の object でない") :: Nil)
    }

    def loadAt(body: Body, seed: Object, path: String): Object \ Fs.FileRead = match loadJsonOf(path) {
        case None       => seed
        case Some(json) =>
            let (value, lines) = readAt(body, seed, json);
            Log.warnAllThen(lines |> List.map(line -> "${path}: ${line}"), value)
    }

    /// path の JSON。無ければ黙って None・読めない・JSON でなければ 1 行言って None。
    def loadJsonOf(path: String): Option[Json] \ Fs.FileRead =
        DocJson.readOr("doc", "丸ごと既定値", text -> DocJson.parse(String.trim(text)) |> Option.toOk("JSON として読めない") |> Result.map(Some), None, path)

    /// 宣言した hex の欄 key の、rec での色。key が無い・hex の欄でないなら None。
    pub def colorOf(spec: Spec[r], rec: r, key: String): Option[Color] = colorAt(bodyIn(spec), erase(rec), key)

    def colorAt(body: Body, rec: Object, key: String): Option[Color] =
        body#rows |> List.find(row -> row#key == key) |> Option.flatMap(row -> hexAt(row, rec))

    def hexAt(row: Row[Object], rec: Object): Option[Color] = match row#access {
        case DocField.Internal.Access.Hex(get, _) => Some(get(rec))
        case _                                    => None
    }

    /// sections 方言の schema。default は seed を書いた物。
    pub def toSchema(spec: Spec[r], seed: r): Json = schemaAt(bodyIn(spec), erase(seed))

    def schemaAt(body: Body, seed: Object): Json =
        let sections = body#rows |> List.zipWithIndex |> List.map(match (i, row) -> (row#key, DocField.Internal.sectionAt(row, i + 1, seed, false)));
        JObject(Map#{
            "//" => JString("生成物: ${body#docName} の欄の宣言（DocSpec.make）から DocSpec.writeSchemas が書く。手で直さない"),
            "version" => JNumber(JsonCodec.intToBd(1)),
            "sections" => JObject(List.toMap(sections))
        })

    /// 組ごとに schema のファイルを toSchema の出力で書き直す（中身が同じなら書かない）。返すのは書いた・書けなかった行。
    // WhyNot: Doc の方は書き直さない（無い時だけ writeMissingDocs）— Doc は人と Studio が書く値で、spec から作れるのは既定値だけ。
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

    /// seed を Doc の JSON にした物（鍵 version は 1・あとは欄ごとの値）。loadOr で読むと seed に戻る。
    pub def toJson(spec: Spec[r], seed: r): Json = docJsonAt(bodyIn(spec), erase(seed))

    def docJsonAt(body: Body, seed: Object): Json =
        match DocField.Internal.encodeRows(body#rows, seed) {
            case JObject(m) => JObject(Map.insert("version", JNumber(JsonCodec.intToBd(1)), m))
            case other      => other
        }

    /// 組ごとに Doc のファイルが無ければ toJson の出力で書く。あれば（読めなくても）触らない。返すのは書いた・書けなかった行。
    // WhyNot: あるファイルは直さない — 人と Studio が直した値を消さないため。
    pub def writeMissingDocs(entries: List[FileCheck]): List[String] \ {Fs.FileRead, Fs.FileWrite} =
        entries |> List.filterMap(writeMissingDoc)

    def writeMissingDoc(entry: FileCheck): Option[String] \ {Fs.FileRead, Fs.FileWrite} =
        let FileCheckOf.FileCheckOf(c) = entry;
        match (run { Fs.ReadFile.read(c#docPath) } with Fs.ReadFile.runWithFileRead) {
            case Ok(_)  => None
            case Err(_) => match (run { Fs.WriteFile.write({ str = pretty(c#seedDoc) + "\n" }, c#docPath) } with Fs.WriteFile.runWithFileWrite) {
                case Ok(_)      => Some("書いた: ${c#docPath}")
                case Err(error) => Some("${c#docPath}: 書けない（${error}）")
            }
        }

    /// docPath の Doc と schemaPath の schema を spec で照らす組。seed は既定値（defaults()）。
    pub def file(spec: Spec[r], seed: r, docPath: String, schemaPath: String): FileCheck = fileAt(bodyIn(spec), erase(seed), docPath, schemaPath)

    def fileAt(body: Body, seed: Object, docPath: String, schemaPath: String): FileCheck =
        FileCheckOf.FileCheckOf({ docPath = docPath, schemaPath = schemaPath,
                                  linesOf = json -> snd(readAt(body, seed, json)), schema = schemaAt(body, seed), seedDoc = docJsonAt(body, seed) })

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

    def readObject(body: Body, seed: Object, m: Map[String, Json]): (Object, List[String]) =
        let (value, lines) = body#rows |> List.foldLeft((acc, row) -> readField(m, acc, row), (seed, Nil));
        let unknown = Map.keysOf(m) |> Set.toList
            |> List.filter(k -> not Set.memberOf(k, body#known) and not isOutline(k))
            |> List.map(k -> "doc: ${body#docName} の知らない鍵 ${k} を読まなかった");
        (value, versionLines(body#docName, m) ::: List.reverse(lines) ::: unknown)

    def readField(m: Map[String, Json], acc: (Object, List[String]), row: Row[Object]): (Object, List[String]) = match Map.get(row#key, m) {
        case None       => acc
        case Some(json) => readValue(row, json, acc)
    }

    def readValue(row: Row[Object], json: Json, acc: (Object, List[String])): (Object, List[String]) =
        let (r, lines) = acc;
        match DocField.Internal.decodeAt(row, json, r) {
            case Ok(next) => (next, List.reverse(DocField.Internal.notesAt(row, json)) ::: lines)
            case Err(why) => (r, Log.fellBackLine("doc", row#key, "既定値", why) :: lines)
        }

    def versionLines(docName: String, m: Map[String, Json]): List[String] =
        match Map.get("version", m) |> Option.map(JsonCodec.expectInt) {
            case None          => Nil
            case Some(Some(1)) => Nil
            case _             => "doc: ${docName} の version は 1 だけ読める（欄は 1 として読んだ）" :: Nil
        }

    def readJsonAt(path: String): Result[String, Json] \ Fs.FileRead =
        DocJson.readJsonWith(error -> "${path}: 読めない（${error}）", "${path}: JSON として読めない", path)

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

    def repeatedKeys(keys: List[String]): List[String] =
        let (_, repeated) = keys |> List.foldLeft((acc, k) -> {
            let (seen, dups) = acc;
            if (Set.memberOf(k, seen)) (seen, k :: dups) else (Set.insert(k, seen), dups)
        }, (Set.empty(), Nil));
        List.reverse(repeated)
}
