// WhyNot: 片方のスターターだけ直さない。game-starter と game-starter-3d で同じ中身（engine の make lint がバイトで比べる）。
mod DocRow {
    use fge::{DocSpec, DocTable, Resources}

    // WhyNot: 欄を外から直に読ませない。非 pub の enum を pub type alias で見せる。
    enum DocFileOf[d]({ path = String, load = Unit -> d \ Fs.FileRead, check = DocSpec.FileCheck })
    enum DocRowOf[res]({ docId = String, path = String, load = res -> res \ Fs.FileRead, check = Option[DocSpec.FileCheck] })

    pub type alias DocFile[d] = DocFileOf[d]

    pub type alias DocRow[res] = DocRowOf[res]

    pub def docFile(spec: DocSpec.Spec[r], seed: r, wrap: r -> d, paths: { doc = String, schema = String }): DocFile[d] =
        DocFileOf.DocFileOf({ path = paths#doc, load = () -> wrap(DocSpec.loadOr(spec, seed, paths#doc)),
                              check = DocSpec.file(spec, seed, paths#doc, paths#schema) })

    def pathOf(f: DocFile[d]): String = { let DocFileOf.DocFileOf(r) = f; r#path }

    def loadFile(f: DocFile[d]): d \ Fs.FileRead = { let DocFileOf.DocFileOf(r) = f; let load = r#load; load() }

    def checkOf(f: DocFile[d]): DocSpec.FileCheck = { let DocFileOf.DocFileOf(r) = f; r#check }

    pub def docFileRow(docId: String, f: DocFile[d], set: (d, res) -> res): DocRow[res] =
        DocRowOf.DocRowOf({ docId = docId, path = pathOf(f), load = res -> set(loadFile(f), res), check = Some(checkOf(f)) })

    // WhyNot: path を 2 回渡させない。監視する path と読む path がずれる。
    pub def docRow(docId: String, path: String, load: String -> d \ Fs.FileRead, set: (d, res) -> res): DocRow[res] =
        DocRowOf.DocRowOf({ docId = docId, path = path, load = res -> set(load(path), res), check = None })

    pub def loadAll(rows: List[DocRow[res]], seed: res): res \ Fs.FileRead =
        rows |> List.foldLeft((acc, row) -> { let DocRowOf.DocRowOf(r) = row; let f = r#load; f(acc) }, seed)

    // WhyNot: settle で World を触らない。読み直しで替わるのは描く元だけ。
    pub def toDocTable(rows: List[DocRow[res]]): List[DocTable.Entry[Resources.With[res, w]]] =
        rows |> List.map(row -> { let DocRowOf.DocRowOf(r) = row; Resources.reloadRow(r#docId, r#path, r#load, (_, w) -> w) })

    pub def fileChecks(rows: List[DocRow[res]]): List[DocSpec.FileCheck] =
        rows |> List.filterMap(row -> { let DocRowOf.DocRowOf(r) = row; r#check })
}
