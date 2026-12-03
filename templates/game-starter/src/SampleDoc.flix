// SampleDoc — sample.kind.json（手触りの数値）の宣言ドキュメント層。
// Doc は「初期値の宣言」まで: 規則（動き方）はコード（World）側。
// 欄の鍵・JSON の形・範囲・見出しは spec() の 1 行ずつ。assets/sample.schema.json は spec() から書く（TestDocs が照らす）。
// fail-open — 読めない・壊れているときは既定値へ落ち、ゲームは必ず起動する。
mod SampleDoc {
    use fge::{DocField, DocJson, DocSpec}

    // World が持つ record は enum で包む（型検査が record を展開しないため）。
    pub type alias Rec = {
        speed = Float64,
        quitPrompt = String
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    pub def path(): String = "assets/sample.kind.json"

    /// コード側の既定値（assets/sample.kind.json と同じ値から出発する）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec = { speed = 120.0, quitPrompt = "Quit?  Enter: yes  /  Esc: no" }

    /// 欄の宣言（schema の並びもこの順）。
    pub def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("sample", List#{
            DocField.float("speed", r -> r#speed, (v, r) -> { speed = v | r }) |> DocField.range(10.0, 600.0)
                |> DocField.label("主人公の速さ（px/秒）"),
            DocField.text("quitPrompt", r -> r#quitPrompt, (v, r) -> { quitPrompt = v | r })
                |> DocField.label("終了の確認の文言（Esc・閉じるボタンで出る窓）")
        })

    /// テキストから Doc へ。JSON でなければ None・読めない欄はその欄だけ既定値。
    pub def fromJson(text: String): Option[Doc] =
        DocJson.parse(String.trim(text)) |> Option.map(json -> Doc.Doc(fst(DocSpec.read(spec(), defaultRec(), json))))

    /// path の Doc を読む。無い・壊れているときは既定値で続ける（読めない欄は 1 行言う）。
    pub def load(p: String): Doc \ Fs.FileRead = Doc.Doc(DocSpec.loadOr(spec(), defaultRec(), p))
}
