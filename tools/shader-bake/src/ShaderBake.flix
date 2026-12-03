// ShaderBake — ブラウザ版の書き出し（bin/fge export-web）が流す道具。2 つの口を持つ。
// (1) シェーダーの表: ゲームの記録（web/shader-variants.json）から、3D の描き手のシェーダーの字の表を作る。
//     字は PC の描き手と同じ関数（Render3dShaders.makeRuntimeProvider）で作るので、作る道の違いで字はずれない。
//     環境変数 FGE_SHADER_BAKE_VARIANTS = 記録の道（無いファイルは空の記録 = 既定の一式だけ）・FGE_SHADER_BAKE_OUT = 表の JSON を書く道。
//     表は { "<言語>:<鍵の字>": 字 } の 1 つの object（鍵の字は Render3d.ShaderSourceKey.toKeyString）。
// (2) shader.json を木に開く: FGE_SHADER_TREE_LIST = ゲームの根から数えた shader.json の道を 1 行に 1 つ並べたファイル・
//     FGE_SHADER_TREE_IN = ゲームの根・FGE_SHADER_TREE_OUT = 開いた写しを同じ道で置く根。式も properties も無い文書は写さない。
//     開くのはデスクトップと同じ前段（ShaderJson.Internal.ExprRead.expand）。色票は渡さない（色票の名前の色に場を掛ける式は開けずに止まる）。
// WhyNot: 木に開く口を別の jar にしない — 書き出しが引く jar（置き場のエントリ・配る一式・道の検査）が 1 本増えるだけで、中身は同じ engine の木。
mod ShaderBake {
    import java.io.File
    import java.nio.file.Files
    import java.nio.file.Path
    import java.lang.System
    use Util.Json.Json.{JObject, JString}

    def main(): Unit \ IO =
        let env = run { Sys.Env.getEnv() } with Sys.Env.runWithIO;
        match Map.get("FGE_SHADER_TREE_LIST", env) {
            case Some(list) => openTrees(list, Map.get("FGE_SHADER_TREE_IN", env), Map.get("FGE_SHADER_TREE_OUT", env))
            case None       => bakeMain(Map.get("FGE_SHADER_BAKE_VARIANTS", env), Map.get("FGE_SHADER_BAKE_OUT", env))
        }

    def bakeMain(input: Option[String], output: Option[String]): Unit \ IO = match (input, output) {
        case (Some(i), Some(o)) => bake(i, o)
        case _ =>
            System.exit(Log.warnThen("使い方: FGE_SHADER_BAKE_VARIANTS=<web/shader-variants.json> FGE_SHADER_BAKE_OUT=<表.json> java -jar shader-bake.jar", 2))
    }

    def bake(input: String, output: String): Unit \ IO = match Render3d.ShaderLibrary.loadCollection(input) {
        case Err(e) =>
            System.exit(Log.warnThen("shader-bake: ${e}", 1))
        case Ok(collection) =>
            let table = Render3d.ShaderLibrary.bakeTableOf(Render3dShaders.makeRuntimeProvider(), collection);
            let json = JObject(table |> List.map(kt -> (fst(kt), JString(snd(kt)))) |> List.toMap);
            discard Files.writeString(Path.of(output), Util.Json.toPrettyString(0, json));
            let chars = table |> List.foldLeft((acc, kt) -> acc + String.length(snd(kt)), 0);
            println("shader-bake ${List.length(table)} ${chars}")
    }

    // ── shader.json を木に開く ─────────────────────────────────

    def openTrees(list: String, input: Option[String], output: Option[String]): Unit \ IO = match (input, output) {
        case (Some(i), Some(o)) => openAll(TextSplit.lines(Files.readString(Path.of(list))) |> List.filter(l -> not String.isEmpty(l)), i, o)
        case _ =>
            System.exit(Log.warnThen("使い方: FGE_SHADER_TREE_LIST=<道の一覧> FGE_SHADER_TREE_IN=<ゲームの根> FGE_SHADER_TREE_OUT=<写しの根> java -jar shader-bake.jar", 2))
    }

    /// 全部を開き、開いた本数を `shader-tree <開いた> <全部>` の 1 行で言う。開けない文書があれば道と理由を言って 1 で終わる。
    def openAll(rels: List[String], input: String, output: String): Unit \ IO =
        let results = List.map(rel -> (rel, treeOf(Files.readString(Path.of("${input}/${rel}")))), rels);
        match List.filterMap(r -> failureOf(fst(r), snd(r)), results) |> List.head {
            case Some(line) => System.exit(Log.warnThen(line, 1))
            case None       => writeAll(results, output, List.length(rels))
        }

    def failureOf(rel: String, r: Result[String, Option[String]]): Option[String] = match r {
        case Err(msg) => Some("shader-tree-error ${rel}: ${msg}")
        case Ok(_)    => None
    }

    def writeAll(results: List[(String, Result[String, Option[String]])], output: String, total: Int32): Unit \ IO =
        let opened = List.filterMap(r -> Result.toOption(snd(r)) |> Option.flatten |> Option.map(text -> (fst(r), text)), results);
        List.forEach(rt -> writeTree("${output}/${fst(rt)}", snd(rt)), opened);
        println("shader-tree ${List.length(opened)} ${Int32.toString(total)}")

    /// 文書を木の JSON の字にする。前段が何も変えない文書（木だけの文書）は None。
    def treeOf(text: String): Result[String, Option[String]] =
        Util.Json.parse(String.trim(text))
            |> Result.flatMap(json -> ShaderJson.Internal.ExprRead.expand(Map.empty(), json) |> Result.map(tree -> (json, tree)))
            |> Result.mapErr(describe)
            |> Result.map(pair -> {
                let (json, tree) = pair;
                if (tree == json) None else Some(Util.Json.toCompactString(tree))
            })

    def describe(e: Util.Json.JsonError): String = match e {
        case Util.Json.JsonError.JsonError.Decode(_, Util.Json.JsonError.DecodeErrorKind.TypeMismatch(msg)) => msg
        case other => "${other}"
    }

    def writeTree(path: String, text: String): Unit \ IO =
        discard new File(path).getParentFile().mkdirs();
        discard Files.writeString(Path.of(path), text)
}
