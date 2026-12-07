// DocRow — Doc 1 種のファイルの宣言（DocFile）と、描く元（Res）を読み直す行の表（DocRow）。
// 起動時の読み込み・保存即反映・F1・Studio の「表示中」・schema の照らしを、Res.docRows の 1 枚から作る。
// このファイルは game-starter と game-starter-3d で同じ中身（engine の make lint がバイトで比べる）。
mod DocRow {
    use fge::{DocSpec, DocTable, Resources}

    // 外から欄を直に読ませないため、非 pub の enum を pub type alias で見せる。
    enum DocFileOf[d]({ path = String, load = Unit -> d \ Fs.FileRead, check = DocSpec.FileCheck })
    enum DocRowOf[res]({ docId = String, path = String, load = res -> res \ Fs.FileRead, check = Option[DocSpec.FileCheck] })

    /// Doc 1 種のファイルの宣言（欄の宣言・既定値・包む関数・Doc の置き場・schema の置き場）。
    pub type alias DocFile[d] = DocFileOf[d]

    /// Doc 1 つぶんの、描く元（res）だけを読み直す行。World は出てこない。
    pub type alias DocRow[res] = DocRowOf[res]

    /// wrap は読んだ record を Doc へ包む関数。後処理が要る Doc は r -> Doc.Doc(fixUp(r)) のようにここへ入れる。
    pub def docFile(spec: DocSpec.Spec[r], seed: r, wrap: r -> d, paths: { doc = String, schema = String }): DocFile[d] =
        DocFileOf.DocFileOf({ path = paths#doc, load = () -> wrap(DocSpec.loadOr(spec, seed, paths#doc)),
                              check = DocSpec.file(spec, seed, paths#doc, paths#schema) })

    def pathOf(f: DocFile[d]): String = { let DocFileOf.DocFileOf(r) = f; r#path }

    def loadFile(f: DocFile[d]): d \ Fs.FileRead = { let DocFileOf.DocFileOf(r) = f; let load = r#load; load() }

    def checkOf(f: DocFile[d]): DocSpec.FileCheck = { let DocFileOf.DocFileOf(r) = f; r#check }

    /// schema の照らしに載る行（DocSpec で宣言した Doc）。
    pub def docFileRow(docId: String, f: DocFile[d], set: (d, res) -> res): DocRow[res] =
        DocRowOf.DocRowOf({ docId = docId, path = pathOf(f), load = res -> set(loadFile(f), res), check = Some(checkOf(f)) })

    /// schema の照らしに載らない行（手書きの loader）。path は 1 回だけ渡し、監視する path と読む path をそろえる。
    pub def docRow(docId: String, path: String, load: String -> d \ Fs.FileRead, set: (d, res) -> res): DocRow[res] =
        DocRowOf.DocRowOf({ docId = docId, path = path, load = res -> set(load(path), res), check = None })

    /// 起動時の読み込み。seed の上に、表の全行を並びの順に 1 回ずつ掛ける（保存即反映・F1 のどちらに載る行かは見ない）。
    pub def loadAll(rows: List[DocRow[res]], seed: res): res \ Fs.FileRead =
        rows |> List.foldLeft((acc, row) -> { let DocRowOf.DocRowOf(r) = row; let f = r#load; f(acc) }, seed)

    /// App.withDocTable へ渡す表。読み直しで替わるのは描く元だけなので settle は (_, w) -> w。
    pub def toDocTable(rows: List[DocRow[res]]): List[DocTable.Entry[Resources.With[res, w]]] =
        rows |> List.map(row -> { let DocRowOf.DocRowOf(r) = row; Resources.reloadRow(r#docId, r#path, r#load, (_, w) -> w) })

    /// DocSpec で宣言した行だけの照らしの組（TestDocs の checkFiles と doc-schema の writeSchemas へ）。
    pub def fileChecks(rows: List[DocRow[res]]): List[DocSpec.FileCheck] =
        rows |> List.filterMap(row -> { let DocRowOf.DocRowOf(r) = row; r#check })
}
