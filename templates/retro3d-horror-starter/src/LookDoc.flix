// LookDoc — night_school.look.json（光と霧と画角）の宣言ドキュメント層。
// 持つのは「暗さの調整」だけ: 環境光・距離の霧・月明かり・非常口の灯り・懐中電灯・画角・画面の字の色。
// 光をどう置くか（どの窓の月明かりを使うか・懐中電灯を目のどこに持つか）はコード（SchoolScene）。
// 欄の鍵・JSON の形・範囲・見出しは spec() の 1 行ずつ。assets/look.schema.json は spec() から書く（TestDocs が照らす）。
// fail-open: 読めない・壊れているときは、その欄だけ既定値へ落とす。
mod LookDoc {
    use fge::{Color, DocField, DocSpec, PostStack, Scene3d}

    /// 点光源の種類ごとの値。every = 表の何個に 1 つを灯すか（1 で全部）。
    pub type alias Lamp = { color = Color, intensity = Float64, range = Float64, every = Int32 }

    /// 懐中電灯。fovDeg = 円錐の全体の角・innerDeg = 縁で暗くなり始める角・sway = 歩く時の揺れの大きさ（m）。
    pub type alias Flashlight = { color = Color, intensity = Float64, range = Float64, fovDeg = Float64, innerDeg = Float64, sway = Float64 }

    /// 会話の字幕。size = 字の高さ（design px。窓では 2 倍）・shadow = 右下の影の濃さ・outline = 縁取りの濃さ・band = 字の幅の帯の濃さ（0 で敷かない）・
    /// chroma = 赤と青を 1 窓 px ずらした色のにじみの濃さ・scanline = 字に掛ける走査線の濃さ・hintSize・hintAlpha = 「話す」の印の大きさ（design px）と濃さ・
    /// hintBox = 印の後ろの黒い半透明の箱の濃さ（0 で敷かない）・hintPad = 箱の字の周りの余白（design px）・
    /// maxChars = 字幕の 1 行の字数の上限（超えたら 2 行に折り返す）・lineGap = 2 行の間（design px）・bottom = 下の行の下の余白（design px）。
    pub type alias Subtitle = { size = Float64, shadow = Float64, outline = Float64, band = Float64, chroma = Float64, scanline = Float64, hintSize = Float64, hintAlpha = Float64,
                                hintBox = Float64, hintPad = Float64, maxChars = Float64, lineGap = Float64, bottom = Float64 }

    /// PS1 風の描き方（Scene3d.PsxLook）。colorDepth = 色の 1 成分のビット数（0 で切る・5 で 15 ビット）・dither = ディザの表（Doc の字は "psx" / "bayer" / "off"）・
    /// ditherStrength = ディザの強さ・vertexSnap = 頂点を丸める格子（design px・0 で切る）・affine = 床や壁の絵の歪み（0 = 遠近の補正どおり〜1 = アフィン）・
    /// compositeBlur・scanlines・chromaBleed = テレビに映したにじみ（PostStack.Crt。横のぼかし design px・走査線の濃さ・色だけの横のにじみ design px。全部 0 で掛けない）。
    pub type alias Psx = { colorDepth = Int32, dither = Scene3d.DitherPattern, ditherStrength = Float64, vertexSnap = Float64, affine = Float64,
                           compositeBlur = Float64, scanlines = Float64, chromaBleed = Float64 }

    /// 霧。目から near で掛かり始め、far で color に沈み切る。
    pub type alias Fog = { color = Color, near = Float64, far = Float64 }

    pub type alias Rec = {
        ambient = Color,
        fog = Fog,
        moon = Lamp,
        exit = Lamp,
        exitGlow = Float64,
        flashlight = Flashlight,
        fovDeg = Float64,
        hudText = Color,
        subtitle = Subtitle,
        psx = Psx
    }
    pub enum Doc(Rec)
    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }

    pub def path(): String = "assets/night_school.look.json"

    /// コード側の既定値（assets/night_school.look.json と同じ値から出発する）。
    pub def defaults(): Doc = Doc.Doc(defaultRec())

    def defaultRec(): Rec =
        ({                   ambient = Color.rgb(1.0, 1.0, 1.0),
                  fog = { color = Color.rgb(0.012, 0.012, 0.008), near = 5.0, far = 12.0 },
                  moon = { color = Color.rgb(0.62, 0.7, 1.0), intensity = 0.35, range = 4.5, every = 3 },
                  exit = { color = Color.rgb(0.2, 1.0, 0.45), intensity = 0.7, range = 3.5, every = 1 },
                  exitGlow = 2.5,
                  flashlight = { color = Color.rgb(1.0, 0.93, 0.8), intensity = 0.0, range = 11.0, fovDeg = 46.0, innerDeg = 16.0, sway = 0.03 },
                  fovDeg = 50.0,
                  hudText = Color.rgb(0.86, 0.84, 0.76),
                  subtitle = { size = 11.0, shadow = 0.85, outline = 0.7, band = 0.0, chroma = 0.15, scanline = 0.06, hintSize = 8.0, hintAlpha = 0.9, hintBox = 0.55, hintPad = 3.0, maxChars = 24.0, lineGap = 4.0, bottom = 10.0 },
                  psx = { colorDepth = 0, dither = Scene3d.DitherPattern.Psx, ditherStrength = 1.0, vertexSnap = 0.0, affine = 0.0,
                          compositeBlur = 0.0, scanlines = 0.0, chromaBleed = 0.0 } })

    /// 欄の宣言（schema の並びもこの順）。
    pub def spec(): DocSpec.Spec[Rec] =
        DocSpec.make("look", List#{
            DocField.hex("ambient", r -> r#ambient, (v, r) -> { ambient = v | r }) |> DocField.label("環境光"),
            DocField.record("fog", r -> r#fog, (v, r) -> { fog = v | r }, fogFields()) |> DocField.label("距離の霧"),
            DocField.record("moon", r -> r#moon, (v, r) -> { moon = v | r }, lampFields()) |> DocField.label("窓の月明かり"),
            DocField.record("exit", r -> r#exit, (v, r) -> { exit = v | r }, lampFields()) |> DocField.label("非常口の灯り"),
            DocField.float("exitGlow", r -> r#exitGlow, (v, r) -> { exitGlow = v | r }) |> DocField.range(0.0, 10.0) |> DocField.label("非常口のプレートの光る強さ"),
            DocField.record("flashlight", r -> r#flashlight, (v, r) -> { flashlight = v | r }, flashlightFields()) |> DocField.label("懐中電灯"),
            DocField.float("fovDeg", r -> r#fovDeg, (v, r) -> { fovDeg = v | r }) |> DocField.range(40.0, 90.0) |> DocField.label("縦の画角（度）"),
            DocField.hex("hudText", r -> r#hudText, (v, r) -> { hudText = v | r }) |> DocField.label("部屋の名前の字の色"),
            DocField.record("subtitle", r -> r#subtitle, (v, r) -> { subtitle = v | r }, subtitleFields()) |> DocField.label("会話の字幕"),
            DocField.record("psx", r -> r#psx, (v, r) -> { psx = v | r }, psxFields()) |> DocField.label("PS1 風の描き方")
        })

    def fogFields(): List[DocField.DocField[Fog]] = List#{
        DocField.hex("color", r -> r#color, (v, r) -> { color = v | r }) |> DocField.label("沈む色"),
        DocField.float("near", r -> r#near, (v, r) -> { near = v | r }) |> DocField.range(0.0, 30.0) |> DocField.label("掛かり始める距離（m）"),
        DocField.float("far", r -> r#far, (v, r) -> { far = v | r }) |> DocField.range(1.0, 60.0) |> DocField.label("沈み切る距離（m）")
    }

    def lampFields(): List[DocField.DocField[Lamp]] = List#{
        DocField.hex("color", r -> r#color, (v, r) -> { color = v | r }) |> DocField.label("色"),
        DocField.float("intensity", r -> r#intensity, (v, r) -> { intensity = v | r }) |> DocField.range(0.0, 5.0) |> DocField.label("強さ（線形）"),
        DocField.float("range", r -> r#range, (v, r) -> { range = v | r }) |> DocField.range(0.5, 20.0) |> DocField.label("届く距離（m）"),
        DocField.int("every", r -> r#every, (v, r) -> { every = v | r }) |> DocField.range(1.0, 10.0) |> DocField.label("何個に 1 つ灯すか")
    }

    def flashlightFields(): List[DocField.DocField[Flashlight]] = List#{
        DocField.hex("color", r -> r#color, (v, r) -> { color = v | r }) |> DocField.label("色"),
        DocField.float("intensity", r -> r#intensity, (v, r) -> { intensity = v | r }) |> DocField.range(0.0, 6.0) |> DocField.label("強さ（線形）"),
        DocField.float("range", r -> r#range, (v, r) -> { range = v | r }) |> DocField.range(1.0, 30.0) |> DocField.label("届く距離（m）"),
        DocField.float("fovDeg", r -> r#fovDeg, (v, r) -> { fovDeg = v | r }) |> DocField.range(10.0, 120.0) |> DocField.label("円錐の角（度）"),
        DocField.float("innerDeg", r -> r#innerDeg, (v, r) -> { innerDeg = v | r }) |> DocField.range(0.0, 120.0) |> DocField.label("縁がぼけ始める角（度）"),
        DocField.float("sway", r -> r#sway, (v, r) -> { sway = v | r }) |> DocField.range(0.0, 0.2) |> DocField.label("歩く時の揺れ（m）")
    }

    def subtitleFields(): List[DocField.DocField[Subtitle]] = List#{
        DocField.float("size", r -> r#size, (v, r) -> { size = v | r }) |> DocField.range(6.0, 24.0) |> DocField.label("字の高さ（design px・窓では 2 倍）"),
        DocField.float("shadow", r -> r#shadow, (v, r) -> { shadow = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("影の濃さ"),
        DocField.float("outline", r -> r#outline, (v, r) -> { outline = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("縁取りの濃さ"),
        DocField.float("band", r -> r#band, (v, r) -> { band = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("字の幅の帯の濃さ（0 で敷かない）"),
        DocField.float("chroma", r -> r#chroma, (v, r) -> { chroma = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("色のにじみ（赤と青のずれ）"),
        DocField.float("scanline", r -> r#scanline, (v, r) -> { scanline = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("走査線の濃さ"),
        DocField.float("hintSize", r -> r#hintSize, (v, r) -> { hintSize = v | r }) |> DocField.range(5.0, 16.0) |> DocField.label("「話す」の印の大きさ（design px）"),
        DocField.float("hintAlpha", r -> r#hintAlpha, (v, r) -> { hintAlpha = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("「話す」の印の濃さ"),
        DocField.float("hintBox", r -> r#hintBox, (v, r) -> { hintBox = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("「話す」の印の後ろの箱の濃さ（0 で敷かない）"),
        DocField.float("hintPad", r -> r#hintPad, (v, r) -> { hintPad = v | r }) |> DocField.range(0.0, 10.0) |> DocField.label("「話す」の印の箱の余白（design px）"),
        DocField.float("maxChars", r -> r#maxChars, (v, r) -> { maxChars = v | r }) |> DocField.range(8.0, 40.0) |> DocField.label("字幕の 1 行の字数の上限"),
        DocField.float("lineGap", r -> r#lineGap, (v, r) -> { lineGap = v | r }) |> DocField.range(0.0, 12.0) |> DocField.label("字幕の 2 行の間（design px）"),
        DocField.float("bottom", r -> r#bottom, (v, r) -> { bottom = v | r }) |> DocField.range(0.0, 60.0) |> DocField.label("字幕の下の余白（design px）")
    }

    def psxFields(): List[DocField.DocField[Psx]] = List#{
        DocField.int("colorDepth", r -> r#colorDepth, (v, r) -> { colorDepth = v | r }) |> DocField.range(0.0, 8.0) |> DocField.label("色のビット数（0 で切る・5 で 15 ビット）"),
        DocField.choice("dither", r -> r#dither, (v, r) -> { dither = v | r }, ditherName, List#{ Scene3d.DitherPattern.Psx, Scene3d.DitherPattern.Bayer4x4, Scene3d.DitherPattern.Off }) |> DocField.label("ディザの表"),
        DocField.float("ditherStrength", r -> r#ditherStrength, (v, r) -> { ditherStrength = v | r }) |> DocField.range(0.0, 2.0) |> DocField.label("ディザの強さ"),
        DocField.float("vertexSnap", r -> r#vertexSnap, (v, r) -> { vertexSnap = v | r }) |> DocField.range(0.0, 4.0) |> DocField.label("頂点の揺れ（格子 design px・0 で切る）"),
        DocField.float("affine", r -> r#affine, (v, r) -> { affine = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("絵の歪み（0〜1）"),
        DocField.float("compositeBlur", r -> r#compositeBlur, (v, r) -> { compositeBlur = v | r }) |> DocField.range(0.0, 4.0) |> DocField.label("テレビの横のにじみ（design px・0 で切る）"),
        DocField.float("scanlines", r -> r#scanlines, (v, r) -> { scanlines = v | r }) |> DocField.range(0.0, 1.0) |> DocField.label("走査線の濃さ"),
        DocField.float("chromaBleed", r -> r#chromaBleed, (v, r) -> { chromaBleed = v | r }) |> DocField.range(0.0, 6.0) |> DocField.label("色だけの横のにじみ（design px）")
    }

    def ditherName(p: Scene3d.DitherPattern): String = match p {
        case Scene3d.DitherPattern.Psx     => "psx"
        case Scene3d.DitherPattern.Bayer4x4 => "bayer"
        case Scene3d.DitherPattern.Off     => "off"
    }

    /// path の Doc を読む。無い・壊れているときは既定値で続ける（読めない欄は 1 行言う）。
    pub def load(p: String): Doc \ Fs.FileRead = Doc.Doc(DocSpec.loadOr(spec(), defaultRec(), p))

    /// テレビに映したにじみ（全部 0 以下なら None）。
    pub def crtOf(p: Psx): Option[PostStack.Crt] =
        if (p#compositeBlur <= 0.0 and p#scanlines <= 0.0 and p#chromaBleed <= 0.0) None
        else Some({ compositeBlur = p#compositeBlur, scanlines = p#scanlines, chromaBleed = p#chromaBleed })

    /// Doc の値を場面の PS1 風の描き方へ。
    pub def psxLookOf(p: Psx): Scene3d.PsxLook =
        { colorDepth = p#colorDepth, dither = p#dither, ditherStrength = p#ditherStrength, vertexSnap = p#vertexSnap, affineTextureMapping = p#affine | Scene3d.psxOff() }
}
