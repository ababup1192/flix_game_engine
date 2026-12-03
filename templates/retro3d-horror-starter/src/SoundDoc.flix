// SoundDoc — sound.kind.json（音の大きさと、音を出す物からの距離での聞こえ方）の宣言ドキュメント層。
// 足音を主役にして、ほかの音（空気・風・戸・時計・紙）は足音より小さく置く。時計・戸・風は音を出す物に近いほど大きい。
// どの音をいつ鳴らすか・距離から音量を出す式はコード（Sounds）。
// 欄の鍵・JSON の形・範囲・見出しは spec() の 1 行ずつ。assets/sound.schema.json は spec() から書く（TestDocs が照らす）。
// fail-open — 読めない・壊れているときは既定値へ落とす。
mod SoundDoc {
    use fge::{DocField, DocSpec}

    /// 距離での聞こえ方: near m までは最大・far m で消える・curve = 間の落ち方（1 で真っすぐ・大きいほど近くを離れるとすぐ小さくなる）。
    pub type alias Falloff = { near = Float64, far = Float64, curve = Float64 }

    /// step〜paper = 音の大きさ（0〜1・近くで鳴った時）。dashStep = 走っている間の足音の大きさ。clock・door・wind = 距離での聞こえ方。
    pub type alias Rec = { step = Float64, dashStep = Float64, ambience = Float64, wind = Float64, door = Float64, clock = Float64, paper = Float64,
                           clockFalloff = Falloff, doorFalloff = Falloff, windFalloff = Falloff }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    pub def path(): String = "assets/sound.kind.json"

    /// コード側の既定値（assets/sound.kind.json と同じ値から出発する）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        ({ step = 0.6, dashStep = 0.85, ambience = 0.12, wind = 0.09, door = 0.18, clock = 0.18, paper = 0.3,
                  clockFalloff = { near = 1.0, far = 9.0, curve = 1.5 }, doorFalloff = { near = 1.5, far = 10.0, curve = 1.5 },
                  windFalloff = { near = 2.0, far = 12.0, curve = 1.5 } })

    /// 欄の宣言（schema の並びもこの順）。
    pub def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("sound", List#{
            DocField.float("step", r -> r#step, (v, r) -> { step = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("足音の大きさ（主役）"),
            DocField.float("dashStep", r -> r#dashStep, (v, r) -> { dashStep = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("走っている間の足音の大きさ"),
            DocField.float("ambience", r -> r#ambience, (v, r) -> { ambience = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("校舎の空気の大きさ"),
            DocField.float("wind", r -> r#wind, (v, r) -> { wind = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("風の大きさ（窓の近くで）"),
            DocField.float("door", r -> r#door, (v, r) -> { door = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("戸の大きさ（戸口で）"),
            DocField.float("clock", r -> r#clock, (v, r) -> { clock = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("時計の大きさ（すぐ近くで）"),
            DocField.float("paper", r -> r#paper, (v, r) -> { paper = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("紙のマップの音の大きさ"),
            DocField.record("clockFalloff", r -> r#clockFalloff, (v, r) -> { clockFalloff = v | r }, falloffFields()) |> DocField.label("壁の時計からの距離"),
            DocField.record("doorFalloff", r -> r#doorFalloff, (v, r) -> { doorFalloff = v | r }, falloffFields()) |> DocField.label("鳴らした戸口からの距離"),
            DocField.record("windFalloff", r -> r#windFalloff, (v, r) -> { windFalloff = v | r }, falloffFields()) |> DocField.label("窓からの距離")
        })

    def falloffFields(): List[DocField.DocField[Falloff]] = List#{
        DocField.float("near", r -> r#near, (v, r) -> { near = v | r }) |> DocField.range(0.0, 10.0) |> DocField.label("最大のまま聞こえる距離（m）"),
        DocField.float("far", r -> r#far, (v, r) -> { far = v | r }) |> DocField.range(1.0, 40.0) |> DocField.label("消える距離（m）"),
        DocField.float("curve", r -> r#curve, (v, r) -> { curve = v | r }) |> DocField.range(0.2, 4.0) |> DocField.label("間の落ち方（1 で真っすぐ・大きいほど近くを離れるとすぐ小さく）")
    }

    /// path の Doc を読む。無い・壊れているときは既定値で続ける（読めない欄は 1 行言う）。
    pub def load(p: String): Doc \ Fs.FileRead = Doc.Doc(DocSpec.loadOr(spec(), defaultRec(), p))
}
