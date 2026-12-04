// DocSchemas — 欄の宣言（DocSpec）で読む Doc と、その schema の表。
// TestDocs が checkFiles で照らし、doc-schema（project.json の tasks）が schema を書き直す。Doc を DocSpec へ移したらここに 1 行足す。
mod DocSchemas {
    use fge::{DocSpec}

    /// (Doc, schema) の組。
    pub def files(): List[DocSpec.FileCheck] = List#{
        // 見本: SampleDoc の行（見本を消すとこの行も消し、make doc-schema で schema を書き直す）
        DocSpec.file(SampleDoc.spec(), SampleDoc.rec(SampleDoc.defaults()), SampleDoc.path(), "assets/sample.schema.json"),
        DocSpec.file(ThemeDoc.spec(), ThemeDoc.rec(ThemeDoc.defaults()), ThemeDoc.path(), "assets/theme.schema.json")
    }

    /// schema を spec の出力で書き直す。
    pub def write(): Unit \ IO =
        let lines = run { DocSpec.writeSchemas(files()) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO;
        lines |> List.forEach(println)
}
