mod DocSchemas {
    use fge::{DocSpec}

    pub def files(): List[DocSpec.FileCheck] = DocRow.fileChecks(Res.docRows())

    pub def write(): Unit \ IO =
        let lines = run { DocSpec.writeMissingDocs(files()) ::: DocSpec.writeSchemas(files()) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO;
        lines |> List.forEach(println)
}
