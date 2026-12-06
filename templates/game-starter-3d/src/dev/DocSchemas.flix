// DocSchemas — 欄の宣言（DocSpec）で読む Doc と、その schema の表。
// TestDocs が checkFiles で照らし、doc-schema（project.json の tasks）が schema を書き直す。Doc を DocSpec へ移したらここに 1 行足す。
mod DocSchemas {
    use fge::{DocSpec}

    /// (Doc, schema) の組。
    pub def files(): List[DocSpec.FileCheck] = List#{
        DocSpec.file(GameDoc.spec(), GameDoc.rec(GameDoc.defaults()), GameDoc.path(), "assets/game.schema.json"),
        DocSpec.file(WalkDoc.spec(), WalkDoc.rec(WalkDoc.defaults()), WalkDoc.path(), "assets/walk.schema.json"),
        DocSpec.file(LookDoc.spec(), LookDoc.rec(LookDoc.defaults()), LookDoc.path(), "assets/look.schema.json"),
        DocSpec.file(KeysDoc.spec(), KeysDoc.rec(KeysDoc.defaults()), KeysDoc.path(), "assets/keys.schema.json")
    }

    /// schema を spec の出力で書き直す。
    pub def write(): Unit \ IO =
        let lines = run { DocSpec.writeSchemas(files()) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO;
        lines |> List.forEach(println)
}
