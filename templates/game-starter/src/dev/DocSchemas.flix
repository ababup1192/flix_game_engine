// DocSchemas — 欄の宣言（DocSpec）で読む Doc と、その schema の表。
// TestDocs が checkFiles で照らし、doc-schema（project.json の tasks）が schema を書き直す。Doc の行は Res.docRows に足す。
mod DocSchemas {
    use fge::{DocSpec}

    /// (Doc, schema) の組。Res.docRows の DocSpec の行から作る。
    pub def files(): List[DocSpec.FileCheck] = DocRow.fileChecks(Res.docRows())

    /// schema を spec の出力で書き直す。
    pub def write(): Unit \ IO =
        let lines = run { DocSpec.writeSchemas(files()) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO;
        lines |> List.forEach(println)
}
