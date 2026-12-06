// ThemeDoc — mygame.theme.json（絵の見え方）の宣言ドキュメント層と、スプライトの意味色キーを実色に解決する resolver。
// assets/theme.schema.json は spec() から書く（TestDocs が照らす）。
// fail-open: 読めない・壊れているときは既定値へ落とす。
mod ThemeDoc {
    use fge::{Color, DocField, DocSpec}

    // 型検査が record を展開しないため enum で包む。
    pub type alias Rec = {
        // 画風は 4 色。bg が最も暗く（輪郭・影）、accentDark・accent・accentLight の順に明るい。
        bg = Color,
        accent = Color,
        accentLight = Color,
        accentDark = Color
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    pub def path(): String = "assets/mygame.theme.json"

    /// コード側の既定値（assets/mygame.theme.json と同じ値から出発する）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        { bg     = Color.rgb(0.031373, 0.094118, 0.125490),
          accent = Color.rgb(0.533333, 0.752941, 0.439216),
          accentLight = Color.rgb(0.878431, 0.972549, 0.815686),
          accentDark = Color.rgb(0.203922, 0.407843, 0.337255) }

    /// 欄の宣言（schema の並びもこの順）。
    pub def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("theme", List#{
            DocField.hex("bg", r -> r#bg, (v, r) -> { bg = v | r }) |> DocField.label("最も暗い色（輪郭・影・縁）"),
            DocField.hex("accentDark", r -> r#accentDark, (v, r) -> { accentDark = v | r }) |> DocField.label("暗い面"),
            DocField.hex("accent", r -> r#accent, (v, r) -> { accent = v | r }) |> DocField.label("明るい面"),
            DocField.hex("accentLight", r -> r#accentLight, (v, r) -> { accentLight = v | r }) |> DocField.label("最も明るい色")
        })

    /// path の Doc を読む。無い・壊れているときは既定値で続ける（読めない欄は 1 行言う）。
    pub def load(p: String): Doc \ Fs.FileRead = Doc.Doc(DocSpec.loadOr(spec(), defaultRec(), p))

    // ── resolver ──

    /// スプライトの意味色キー → 実色。未知のキーはマゼンタ（描き忘れが目に見える）。
    pub def resolver(doc: Doc, key: String): Color =
        let r = rec(doc);
        match key {
            case "bg"          => r#bg
            case "accent"      => r#accent
            case "accentLight" => r#accentLight
            case "accentDark"  => r#accentDark
            case _             => { r = 1.0, g = 0.0, b = 1.0 }
        }
}
