// WalkDoc — mygame.walk.json（歩きとカメラの手触り）の宣言ドキュメント層。
// 歩く速さ・1 歩の長さは 2D の骨組みの主人公（身長 48 px・毎秒 120 px・歩きの絵が毎秒 4 歩）を身長 1 m に写した値
// （身長の 2.5 倍を毎秒歩く = 2.5 m/s・1 歩 0.6 m）。向きの速さ・マウスの感度は retro3d の WalkDoc と同じ値。
// fail-open: 読めない・壊れているときは既定値へ落とす。
mod WalkDoc {
    use fge::{DocField, DocSpec}

    pub type alias Rec = {
        speed = Float64,
        stride = Float64,
        radius = Float64,
        height = Float64,
        turnRate = Float64,
        turnDegPerSec = Float64,
        mouseDegPerPx = Float64,
        distance = Float64,
        targetHeight = Float64,
        pitchStartDeg = Float64,
        pitchMinDeg = Float64,
        pitchMaxDeg = Float64,
        fovDeg = Float64
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    /// 置き場と schema の置き場。読むのも照らすのもここから（Res.docRows）。
    pub def file(): DocRow.DocFile[Doc] =
        DocRow.docFile(spec(), defaultRec(), Doc.Doc, { doc = "assets/mygame.walk.json", schema = "assets/walk.schema.json" })

    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        { speed = 2.5, stride = 0.6, radius = 0.25, height = 0.95, turnRate = 14.0, turnDegPerSec = 80.0, mouseDegPerPx = 0.15,
          distance = 3.6, targetHeight = 0.8, pitchStartDeg = 22.0, pitchMinDeg = 4.0, pitchMaxDeg = 70.0, fovDeg = 50.0 }

    /// 欄の宣言（schema の並びもこの順）。歩きとカメラは別のタブに分ける。
    def spec(): DocSpec.Spec[Rec] =
        let walk = DocField.group("歩き");
        let cam = DocField.group("カメラ");
        DocSpec.make("walk", List#{
            DocField.float("speed", r -> r#speed, (v, r) -> { speed = v | r }) |> DocField.range(0.3, 8.0) |> DocField.label("歩く速さ（m/秒）") |> walk,
            DocField.float("stride", r -> r#stride, (v, r) -> { stride = v | r }) |> DocField.range(0.2, 2.0) |> DocField.label("1 歩の長さ（m。手足の振りの周期）") |> walk,
            DocField.float("radius", r -> r#radius, (v, r) -> { radius = v | r }) |> DocField.range(0.1, 0.5) |> DocField.label("体の半径（m）") |> walk,
            DocField.float("height", r -> r#height, (v, r) -> { height = v | r }) |> DocField.range(0.5, 1.9) |> DocField.label("体の高さ（m）") |> walk,
            DocField.float("turnRate", r -> r#turnRate, (v, r) -> { turnRate = v | r }) |> DocField.range(1.0, 40.0) |> DocField.label("歩く向きへ体が回る速さ（ラジアン/秒）") |> walk,
            DocField.float("turnDegPerSec", r -> r#turnDegPerSec, (v, r) -> { turnDegPerSec = v | r }) |> DocField.range(20.0, 240.0) |> DocField.label("キーでカメラを回す速さ（度/秒）") |> cam,
            DocField.float("mouseDegPerPx", r -> r#mouseDegPerPx, (v, r) -> { mouseDegPerPx = v | r }) |> DocField.range(0.02, 1.0) |> DocField.label("マウス 1 px で回る角（度）") |> cam,
            DocField.float("distance", r -> r#distance, (v, r) -> { distance = v | r }) |> DocField.range(1.0, 15.0) |> DocField.label("主人公からカメラまでの距離（m。壁があれば手前へ寄る）") |> cam,
            DocField.float("targetHeight", r -> r#targetHeight, (v, r) -> { targetHeight = v | r }) |> DocField.range(0.0, 2.0) |> DocField.label("カメラが見る点の足元からの高さ（m）") |> cam,
            DocField.float("pitchStartDeg", r -> r#pitchStartDeg, (v, r) -> { pitchStartDeg = v | r }) |> DocField.range(0.0, 85.0) |> DocField.label("始めの見下ろしの角（度）") |> cam,
            DocField.float("pitchMinDeg", r -> r#pitchMinDeg, (v, r) -> { pitchMinDeg = v | r }) |> DocField.range(-20.0, 60.0) |> DocField.label("見下ろしの最小（度。下がると見上げる）") |> cam,
            DocField.float("pitchMaxDeg", r -> r#pitchMaxDeg, (v, r) -> { pitchMaxDeg = v | r }) |> DocField.range(10.0, 85.0) |> DocField.label("見下ろしの最大（度）") |> cam,
            DocField.float("fovDeg", r -> r#fovDeg, (v, r) -> { fovDeg = v | r }) |> DocField.range(20.0, 100.0) |> DocField.label("縦の視野角（度）") |> cam
        })
}
