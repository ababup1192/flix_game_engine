// Texture3d — 3D の場面（Scene3d）の部品。座標の約束は scene3d/Scene3d.flix の頭。

/// 3D の材質が読む絵（閉じた型 — 作る関数からだけ作り、画素と contentHash が食い違わない）。
/// 場面の textures に入れると、材質の Tex が name の名前で読む。GL は同じ画素の絵を 1 回だけ GPU へ上げる（contentHash で引いて画素を比べる）。
pub mod Texture3d {
    import java.lang.Math
    import java.nio.ByteBuffer
    import java.security.MessageDigest

    /// 絵の画素の在りか。Argb = ARGB の並び（行優先・行 0 が絵の上）・PlatformImage(key) = 機種の側に解いて持つ絵
    /// （ブラウザの ImageBitmap。ImageData.PlatformImage の key。画素は GL の描き手だけが GPU へ上げられる）・
    /// Rgba16Float = 1 を超える明るさを持つ絵の half（16bit の浮動小数）の bit（1 画素 r, g, b, α の 4 つ・行優先・行 0 が絵の上・線形の量）。
    pub enum Source with Eq, ToString {
        case Argb(Vector[Int32])
        case PlatformImage(String)
        case Rgba16Float(Vector[Int16])
    }

    /// 絵の画素の形式（RenderTarget.Format と同じ字）。Rgba8Unorm = 8bit の絵（ARGB と機種の側の絵）・Rgba16Float = half の絵（decodeHdr・fromRgba16Float）。
    pub enum Format with Eq, ToString {
        case Rgba8Unorm
        case Rgba16Float
    }

    /// width × height・source = 画素の在りか・key = 中身の 64 bit の鍵（ContentHash。寸法と画素・PlatformImage は寸法と key の字）・
    /// hash = contentHash の答え（key の 16 進）・sha = contentSha256 の答え・name = name の答え・
    /// irradiance = 正距円筒の景色として求めた拡散の光（SphericalHarmonics.fromEquirectangular）。どれも初めて読んだ時に 1 回だけ求める。
    // WhyNot: 拡散の光を環境マップ（Scene3d.EnvironmentMap）の値に持たせない — ゲームは環境マップを毎コマ作り直すので、絵（読み込みで 1 回作る）に持たせないと毎コマ求め直す。
    // WhyNot: 鍵を作る時に求めない — 縮めて捨てる絵（limitSize の元）と、描かれずに終わる絵の分まで画素を舐める。
    /// WebGPU の固定刻みの 2D 計算。step と project は 8×8 の WGSL。ほかの描画先では元の画像を使う。
    pub type alias ComputeGrid = { hz = Int32, step = String, resolve = String, a = Float64, b = Float64, c = Float64 }

    type alias Texture3dRec = { grid = Option[ComputeGrid], gridParams = Vector[Float64], gridInputs = Vector[Float64],
                                width = Int32, height = Int32, source = Source, key = Lazy[Int64], hash = Lazy[String], sha = Lazy[String], name = Lazy[String],
                                irradiance = Lazy[Option[SphericalHarmonics.SphericalHarmonics]] }

    enum Texture3dData { case Texture3dData(Texture3dRec) }

    pub type alias Texture3d = Texture3dData

    def recOf(t: Texture3d): Texture3dRec = let Texture3dData.Texture3dData(r) = t; r

    /// 作る口は全部ここを通す（鍵から name を作る）。
    // WhyNot: name を呼ぶたびに字をつながない — 描き手が場面の textures の Map を作るたびに、絵の数だけ作り直す。
    def made(width: Int32, height: Int32, source: Source): Texture3d =
        madeWith(width, height, source, lazy Texture3d.Internal.equirectangularIrradianceOf(width, height, source))

    // WhyNot: name を HashCollisionTest.maskHash を通した鍵から作らない — 名前は材質の Tex が絵を引く唯一の目印で、確かめの道が無い（絞ると別の絵を同じ名前で引く）。
    def madeWith(width: Int32, height: Int32, source: Source, irradiance: Lazy[Option[SphericalHarmonics.SphericalHarmonics]]): Texture3d =
        let key = lazy keyOf(width, height, source);
        Texture3dData.Texture3dData({ grid = None, gridParams = Vector#{}, gridInputs = Vector#{},
                                      width = width, height = height, source = source, key = key,
                                      hash = lazy ContentHash.toHex(HashCollisionTest.maskHash(force key)),
                                      sha = lazy shaOf(width, height, source),
                                      name = lazy (namePrefix() + ContentHash.toHex(force key)),
                                      irradiance = irradiance })

    /// 辺の上限（GL 3.3 が約束する大きさより大きいが、今の GPU なら作れる）。
    pub def maxSide(): Int32 = 8192

    /// 繰り返し貼れる高さ（行優先、単位は画素）から接空間の法線マップを作る。
    /// 左右と上下をつないで中央差分を取る。ロード時に一度作り、強さと流れは材質で指定する。
    pub def normalFromHeights(width: Int32, height: Int32, heights: Vector[Float64]): Result[String, Texture3d] =
        checkSides("Texture3d.normalFromHeights", width, height) |> Result.flatMap(_ ->
            if (Vector.length(heights) != width * height) Err("Texture3d.normalFromHeights: 高さの数が ${width} × ${height} でない")
            else {
                let sample = (x, y) -> Vector.get(Int32.modulo(y, height) * width + Int32.modulo(x, width), heights);
                let pixels = Vector.mapWithIndex((i, _) -> {
                    let x = Int32.remainder(i, width);
                    let y = i / width;
                    let dx = (sample(x - 1, y) - sample(x + 1, y)) * 0.5;
                    let dy = (sample(x, y - 1) - sample(x, y + 1)) * 0.5;
                    let k = 127.0 / Num.sqrt(dx * dx + dy * dy + 1.0);
                    let r = Num.roundInt(128.0 + dx * k);
                    let g = Num.roundInt(128.0 + dy * k);
                    -16777216 + r * 65536 + g * 256 + Num.roundInt(128.0 + k)
                }, heights);
                fromArgb(width, height, pixels)
            })

    /// ARGB（行優先・行 0 が絵の上）から作る。数の食い違い・辺が 0 以下・辺が maxSide() を超える、は Err。
    pub def fromArgb(width: Int32, height: Int32, argb: Vector[Int32]): Result[String, Texture3d] =
        checkSides("Texture3d.fromArgb", width, height) |> Result.flatMap(_ ->
            if (Vector.length(argb) != width * height) Err("Texture3d.fromArgb: argb の数が ${width} × ${height} でない")
            else Ok(made(width, height, Source.Argb(argb))))

    /// 機種の側に解いて持つ絵から作る（ImageData.ImageDecoder の platformImage が返した物）。辺の決まりは fromArgb と同じ。
    /// 画素を読まないので、中身の鍵は key から作る（同じ key なら同じ画素、という機種の約束に頼る）。
    pub def fromPlatformImage(image: ImageData.PlatformImage): Result[String, Texture3d] =
        checkSides("Texture3d.fromPlatformImage", image#width, image#height)
            |> Result.map(_ -> made(image#width, image#height, Source.PlatformImage(image#key)))

    def checkSides(label: String, width: Int32, height: Int32): Result[String, Unit] =
        if (width <= 0 or height <= 0) Err("${label}: 辺が 0 以下（${width} × ${height}）")
        else if (width > maxSide() or height > maxSide()) Err("${label}: 辺が ${maxSide()} を超える（${width} × ${height}）")
        else Ok(())

    /// rgba（1 画素 r, g, b, α の 4 つ・行優先・行 0 が絵の上・線形の量）を half に丸めて作る（作った HDR の絵・空の色から作る景色）。
    /// 数の食い違い・辺の決まり（fromArgb と同じ）・NaN は Err。65504 を超える値は 65504 で頭打ち。
    pub def fromRgba16Float(width: Int32, height: Int32, rgba: Vector[Float64]): Result[String, Texture3d] =
        checkSides("Texture3d.fromRgba16Float", width, height) |> Result.flatMap(_ ->
            if (Vector.length(rgba) != width * height * 4) Err("Texture3d.fromRgba16Float: rgba の数が ${width} × ${height} × 4 でない")
            else if (Vector.exists(Float64.isNan, rgba)) Err("Texture3d.fromRgba16Float: NaN がある")
            else Ok(madeHalves(width, height, Vector.map(Texture3d.Internal.toHalfBits, rgba))))

    /// Radiance の .hdr（Poly Haven・Blender が書く RGBE）のバイトから、1 を超える明るさのまま half の絵を作る（three.js の HDRLoader）。
    /// 読むのは #?RADIANCE か #?RGBE の見出し・FORMAT=32-bit_rle_rgbe・向き -Y 高さ +X 幅・新しい RLE の行と平らな行。EXR は読まない（Blender か oiiotool で .hdr に替える）。
    /// 向きは並べ替えない（Blender・Poly Haven のパノラマは engine と左右が鏡なので、渡す前に `oiiotool in.hdr --flop -o out.hdr` で反転する）。
    /// 解いた時に景色の拡散の光（SphericalHarmonics.fromEquirectangular）も求めておく。読めない・辺が決まりの外、は 1 行の理由の Err。
    pub def decodeHdr(bytes: Vector[Int8]): Result[String, Texture3d] =
        Texture3d.Internal.decodeRadiance(bytes) |> Result.map(decoded -> {
            let (w, h, halves) = decoded;
            let source = Source.Rgba16Float(halves);
            let irradiance = Texture3d.Internal.equirectangularIrradianceOf(w, h, source);
            madeWith(w, h, source, lazy irradiance)
        })

    def madeHalves(width: Int32, height: Int32, halves: Vector[Int16]): Texture3d =
        made(width, height, Source.Rgba16Float(halves))

    /// 絵の画素の形式（機種の側の絵は Rgba8Unorm）。
    pub def formatOf(t: Texture3d): Format = match recOf(t)#source {
        case Source.Rgba16Float(_) => Format.Rgba16Float
        case _                     => Format.Rgba8Unorm
    }

    /// 解いた絵から作る（決まりは fromArgb と同じ）。
    pub def fromImage(image: ImageData.ImageData): Result[String, Texture3d] = fromArgb(image#width, image#height, image#argb)

    /// PNG / JPEG のバイトを decoder で画素に戻して作る（decoder は LoadProgress.imageDecoder() で受け取る）。
    /// 読めない・辺が fromArgb の決まりの外、は Err。
    pub def decodeUsing(decoder: ImageData.ImageDecoder, bytes: Vector[Int8]): Result[String, Texture3d] \ IO =
        (decoder#decode)(bytes) |> Result.mapErr(e -> "Texture3d.decodeUsing: ${e}") |> Result.flatMap(fromImage)

    /// 道 path から読んだバイト bytes の絵。機種が道の絵を自分の側に持てるなら（decoder の platformImage）それを使い、
    /// 持てなければ decodeUsing で bytes を解く。読めない・辺が決まりの外、は Err。
    // WhyNot: ブラウザでいつも bytes を解かない — 解いた画素を GPU から wasm へ読み戻し、中身の鍵も画素から取るので、
    //   1 枚数十 ms 止まる。機種の側の絵は GL の描き手がそのまま GPU へ上げる。
    pub def decodeAtUsing(decoder: ImageData.ImageDecoder, path: String, bytes: Vector[Int8]): Result[String, Texture3d] \ IO =
        match (decoder#platformImage)(path) {
            case Some(image) => fromPlatformImage(image)
            case None        => decodeUsing(decoder, bytes)
        }

    pub def width(t: Texture3d): Int32 = recOf(t)#width

    pub def height(t: Texture3d): Int32 = recOf(t)#height

    /// 計算結果を材質から読めるようにする。初期画像の寸法が計算の解像度になる。
    pub def withComputeGrid(grid: ComputeGrid, t: Texture3d): Texture3d =
        attachGrid(grid, Vector#{}, t)

    /// WGSL の binding 2 を array<vec4f,16> として読む時の追加値の上限。先頭は (時刻,a,b,c)。
    pub def maxGridInputs(): Int32 = 60

    def validGridInputs(values: Vector[Float64]): Bool =
        Vector.length(values) <= maxGridInputs() and
        not Vector.exists(v -> Float64.isNan(v) or Float64.abs(v) > 3.4028234663852886e38, values)

    /// 固定値を先頭の vec4f に続けて送る。未指定の末尾は 0。固定値が違う格子は同じ画像でも別に計算する。
    pub def withComputeGridParams(grid: ComputeGrid, values: Vector[Float64], t: Texture3d): Result[String, Texture3d] =
        if (validGridInputs(values)) Ok(attachGrid(grid, values, t))
        else Err("Texture3d.withComputeGridParams: 追加値は f32 の有限値で最大 ${maxGridInputs()} 個")

    def attachGrid(grid: ComputeGrid, values: Vector[Float64], t: Texture3d): Texture3d =
        let r = recOf(t);
        let prefix = if (Vector.length(values) == 0) "" else
            "grid|${Vector.length(values)}|" + String.unlines(Vector.toList(Vector.map(v -> "${v}", values))) + "|";
        let spec = prefix + "${grid#hz}|${grid#a}|${grid#b}|${grid#c}|${String.length(grid#step)}|${grid#step}${grid#resolve}";
        let key = lazy (keyOf(r#width, r#height, r#source) |> ContentHash.combineString(spec));
        Texture3dData.Texture3dData({ grid = Some(grid), gridParams = values, gridInputs = values, key = key,
            name = lazy (namePrefix() + ContentHash.toHex(force key)),
            hash = lazy ContentHash.toHex(HashCollisionTest.maskHash(force key)),
            sha = lazy keyHashOf(r#width, r#height, shaOf(r#width,r#height,r#source) + spec) | r })

    /// 格子の状態を保ち、追加値を全て置き換える。次に進める全ステップで同じ値を使い、同じ時刻の描画では更新しない。
    /// 巻き戻すと現在の入力で再計算する。過去の入力を再現する場合は呼び手が各時刻の値を渡し直す。
    // WhyNot: 毎フレーム変わる値を鍵に含めると、同じシミュレーションを毎回初期化してしまう。
    pub def withGridInputs(values: Vector[Float64], t: Texture3d): Result[String, Texture3d] =
        let r = recOf(t);
        match r#grid {
            case None => Err("Texture3d.withGridInputs: 格子が未設定")
            case Some(_) if not validGridInputs(values) => Err("Texture3d.withGridInputs: 追加値は f32 の有限値で最大 ${maxGridInputs()} 個")
            case Some(_) => Ok(Texture3dData.Texture3dData({ gridInputs = values | r }))
        }

    /// 次に送る追加値。格子がない場合は空。
    pub def gridInputsOf(t: Texture3d): Vector[Float64] = recOf(t)#gridInputs

    /// 計算で更新する材質テクスチャの設定。
    pub def computeGridOf(t: Texture3d): Option[ComputeGrid] = recOf(t)#grid

    /// 画素の在りか。
    pub def sourceOf(t: Texture3d): Source = recOf(t)#source

    /// 中身の鍵（64 bit の 16 進 16 字・ContentHash）。同じ画素なら同じ字になる。違う画素が同じ字になることはありうるので、
    /// 鍵で引き当てた後は isSameContent で確かめる（描き手の絵の表）。初めて読む時に 1 回だけ画素を舐める。
    pub def contentHash(t: Texture3d): String = force recOf(t)#hash

    /// 中身の SHA-256（16 進 64 字。Argb は寸法と画素・PlatformImage は寸法と key の字・Rgba16Float は寸法と half のビット）。
    /// 引き当てた後に画素を比べる道の無い鍵（ディスクに残す鍵）に使う。初めて読む時に 1 回だけ求める。
    pub def contentSha256(t: Texture3d): String = force recOf(t)#sha

    /// a と b が同じ中身か（寸法と在りかの種類が同じで、画素・half のビット・機種の側の絵の key が同じ）。
    pub def isSameContent(a: Texture3d, b: Texture3d): Bool =
        let (ra, rb) = (recOf(a), recOf(b));
        let sameGrid = match (ra#grid, rb#grid) {
            case (None, None) => true
            case (Some(x), Some(y)) => x#hz == y#hz and x#a == y#a and x#b == y#b and x#c == y#c and x#step == y#step and x#resolve == y#resolve and
                                       ContentHash.isSameFloat64s(ra#gridParams, rb#gridParams)
            case _ => false
        };
        sameGrid and ra#width == rb#width and ra#height == rb#height and (match (ra#source, rb#source) {
            case (Source.Argb(x), Source.Argb(y))               => ContentHash.isSameInt32s(x, y)
            case (Source.PlatformImage(x), Source.PlatformImage(y)) => x == y
            case (Source.Rgba16Float(x), Source.Rgba16Float(y)) => ContentHash.isSameInt16s(x, y)
            case _                                              => false
        })

    /// 材質の Tex の読み先の名前（"tex3d:" + 中身の 64 bit の鍵の 16 進 16 字）。場面の textures に入れた絵はこの名前で引く。
    pub def name(t: Texture3d): String = force recOf(t)#name

    /// 場面の textures から引く名前の頭（GL と CPU が名前の引き分けに使う）。
    pub def namePrefix(): String = "tex3d:"

    /// 長い辺が maxSide 以下になるまで半分にした絵（mip の段を作るのと同じ縮め方。もう収まっていれば t のまま）。
    /// 大きすぎる絵を読み込みの時に縮め、場面の絵の上限（project.json の scene3dTextureBudgetMB）に収めるのに使う。
    /// 機種の側の絵（PlatformImage）は縮めずに t のまま返して 1 行言う。
    // WhyNot: 機種の側の絵を読み戻して縮めない — 読み戻しを避けるための絵なので、縮めるなら書き出しの時に小さくする。
    pub def limitSize(maxSide: Int32, t: Texture3d): Texture3d =
        let r = recOf(t);
        if (Int32.max(r#width, r#height) <= maxSide) t
        else match r#source {
            case Source.Argb(argb) =>
                let small = Mip.shrinkTo(maxSide, { width = r#width, height = r#height, pixels = argb });
                made(small#width, small#height, Source.Argb(small#pixels))
            case Source.PlatformImage(key) =>
                Log.warnThen("Texture3d.limitSize: 機種の側の絵 ${key}（${r#width} × ${r#height}）は ${maxSide} へ縮めない", t)
            case Source.Rgba16Float(halves) =>
                let fits = (level: (Int32, Int32, Vector[Int16])) -> { let (w, h, _) = level; Int32.max(w, h) <= Int32.max(1, maxSide) };
                match Mip.buildRgba16Float(r#width, r#height, halves) |> List.find(fits) {
                    case Some((w, h, small)) => madeHalves(w, h, small)
                    case None                => t
                }
        }

    // ── 色空間（8bit の絵の値の意味）──

    /// 8bit の絵の値の意味。Srgb = sRGB の曲線で書いた値（Blender の PNG・色の絵）・Linear = 値がそのまま量（法線マップ・数値の絵）。
    pub enum ColorSpace with Eq, Order, Hash, ToString {
        case Srgb
        case Linear
    }

    /// 3D の描き手が絵を貼る使い方（段の平均の仕方を決める）。MaterialTexture = 材質の色の絵（Srgb として平均する）・
    /// NormalMap = 法線マップ（Linear）・Lightmap = ベイクした光（その色空間）。
    // WhyNot: 絵ごとに色空間を持たせない — 材質の色は Spec の出口でまとめて線形へ戻すので、絵ごとの色空間を読むのは段の平均と lightmap だけ。
    //   数の絵（mask・ノイズ・metallicRoughnessTexture・材質の AO の絵）を材質に貼った時は遠くの段が少し変わる（AO は遠くで少し明るい側へ寄る）。
    //   Linear で平均したい使い手が出たら、ここに使い方を足す。
    pub enum TextureUse with Eq, Order, Hash, ToString {
        case MaterialTexture
        case NormalMap
        case Lightmap(ColorSpace)
    }

    /// 3D の色を線形の量で計算する描き手が、使い方 textureUse の絵の段を平均する時の色空間（GL と CPU が同じ判定を使う）。
    /// 画素の値のまま計算する描き手はこれを呼ばず、全部 Linear で平均する。
    pub def mipSpaceOf(textureUse: TextureUse): ColorSpace = match textureUse {
        case TextureUse.MaterialTexture => ColorSpace.Srgb
        case TextureUse.NormalMap       => ColorSpace.Linear
        case TextureUse.Lightmap(space) => space
    }

    /// 色空間 space の絵の段の平均の仕方（Mip.build に渡す）。
    pub def mipAverageOf(space: ColorSpace): Mip.Average = match space {
        case ColorSpace.Srgb   => Mip.Average.SrgbCurve
        case ColorSpace.Linear => Mip.Average.Raw
    }

    /// sRGB の曲線で書いた値 s（0〜1）を線形の量へ戻す（区分の式: s ≦ 0.04045 は s / 12.92、ほかは ((s + 0.055) / 1.055)^2.4）。
    // WhyNot: Float64.pow({ base = .. }, ..) で書かない — 中身は同じ Math.pow だが、呼ぶたびに { base } のレコードと返す値の箱を作る。
    //   3D の描き手は板 1 枚ごとに 3 回呼ぶ（hd2d で 1 コマ約 1,500 回。plans の frame-alloc）。
    pub def srgbToLinear(s: Float64): Float64 =
        if (s <= srgbEdge()) s / srgbSlope()
        else unchecked_cast(Math.pow((s + srgbOffset()) / (1.0 + srgbOffset()), srgbGamma()) as _ \ {})

    /// 線形の量 l を sRGB の曲線の値へ（l ≦ 0.0031308 は 12.92 l、ほかは 1.055 l^(1/2.4) − 0.055）。1 を超えても同じ式で返し、負は 0。
    pub def linearToSrgb(l: Float64): Float64 =
        let x = Float64.max(0.0, l);
        if (x <= linearEdge()) x * srgbSlope()
        else (1.0 + srgbOffset()) * Float64.pow({ base = x }, 1.0 / srgbGamma()) - srgbOffset()

    /// 色の 3 成分をそれぞれ srgbToLinear で線形の量へ戻した色（1 を超える成分も同じ式で伸ばす）。
    /// 3D の描き手が場面ごと・物ごとの色（光の color・ambient・tint・かすみ・空）を線形の量で計算する時に通す。
    pub def srgbToLinearColor(c: Color): Color =
        Color.rgb(srgbToLinear(c#r), srgbToLinear(c#g), srgbToLinear(c#b))

    /// srgbToLinear と linearToSrgb を、0〜1 を lutSteps() 段に刻んだ表と隣り合う 2 点の間の直線で近づけた物（閉じた型。colorLut で作る）。
    /// CPU の描き手が画素ごとに色を変換する時に使う（式との差は 8bit の 1 段の 1/100 未満）。
    // WhyNot: 画素ごとに式（pow）を呼ばない — 材質の画素は albedo・emission・出口で最大 9 回変換し、CPU の 3D の描き出しが 1 割を超えて遅くなる。
    enum ColorLutData { case ColorLutData(Vector[Float64], Vector[Float64]) }

    pub type alias ColorLut = ColorLutData

    /// 表の段の数（表の点は 0 から 1 まで lutSteps() + 1 個）。
    pub def lutSteps(): Int32 = 4096

    /// srgbToLinear と linearToSrgb の表を作る（場面を描く前に 1 回）。
    pub def colorLut(): ColorLut =
        let n = lutSteps();
        let at = (k: Int32) -> Int32.toFloat64(k) / Int32.toFloat64(n);
        ColorLutData.ColorLutData(Vector.range(0, n + 1) |> Vector.map(k -> srgbToLinear(at(k))),
                                  Vector.range(0, n + 1) |> Vector.map(k -> linearToSrgb(at(k))))

    /// srgbToLinear の表の版（0〜1 の外は式のまま）。
    pub def srgbToLinearLut(lut: ColorLut, s: Float64): Float64 =
        let ColorLutData.ColorLutData(toLinear, _) = lut;
        if (s >= 0.0 and s <= 1.0) lerpTable(toLinear, s) else srgbToLinear(s)

    /// linearToSrgb の表の版（0〜1 の外は式のまま。負は 0・1 を超えても切らない）。
    pub def linearToSrgbLut(lut: ColorLut, l: Float64): Float64 =
        let ColorLutData.ColorLutData(_, toSrgb) = lut;
        if (l >= 0.0 and l <= 1.0) lerpTable(toSrgb, l) else linearToSrgb(l)

    /// 0〜1 の x の、表 table（lutSteps() + 1 個）の隣り合う 2 点の間の直線の値。
    def lerpTable(table: Vector[Float64], x: Float64): Float64 =
        let n = lutSteps();
        let scaled = x * Int32.toFloat64(n);
        // WhyNot: Float64.clampToInt32 や tryToInt32 で整数にしない — 画素ごとにレコードか Option を作る。x は 0〜1 なので Java の切り捨てで足りる。
        let i = Int32.min(n - 1, unchecked_cast(Math.toIntExact(Math.round(Math.floor(scaled))) as _ \ {}));
        let t = scaled - Int32.toFloat64(i);
        let a = Vector.get(i, table);
        a + (Vector.get(i + 1, table) - a) * t

    /// srgbToLinear と同じ式の GLSL の関数（float → float）。名前は呼ぶ側が決める（ShaderGen の sg_ と重ねない）。
    // WhyNot: この関数を vec3 の版にしない — 光の式の木（LightModel3d）は成分ごとに書くので、vec3 で呼ぶと 1 成分のために 3 成分を計算する。
    //   木の外の色の変換（材質の出口・頂点の色）は render_gl の Render3dGlsl がこの関数を成分ごとに呼ぶ vec3 の版を持つ。
    pub def srgbToLinearGlsl(name: String): String =
        "float ${name}(float s) {\n" +
        "    return s <= ${glslFloat(srgbEdge())} ? s / ${glslFloat(srgbSlope())}\n" +
        "                                   : pow((s + ${glslFloat(srgbOffset())}) / ${glslFloat(1.0 + srgbOffset())}, ${glslFloat(srgbGamma())});\n" +
        "}\n"

    /// linearToSrgb と同じ式の GLSL の関数（float → float。負は 0・1 を超えても切らない）。
    pub def linearToSrgbGlsl(name: String): String =
        "float ${name}(float l) {\n" +
        "    float x = max(l, 0.0);\n" +
        "    return x <= ${glslFloat(linearEdge())} ? x * ${glslFloat(srgbSlope())}\n" +
        "                                   : ${glslFloat(1.0 + srgbOffset())} * pow(x, 1.0 / ${glslFloat(srgbGamma())}) - ${glslFloat(srgbOffset())};\n" +
        "}\n"

    /// srgbToLinearGlsl の WGSL の版（f32 → f32。式は同じ）。
    // WhyNot: 三項の代わりの select の両側の計算を避けない — 選ばない側の pow が NaN でも、select は選んだ側の値だけを返す。
    pub def srgbToLinearWgsl(name: String): String =
        "fn ${name}(s: f32) -> f32 {\n" +
        "    return select(pow((s + ${glslFloat(srgbOffset())}) / ${glslFloat(1.0 + srgbOffset())}, ${glslFloat(srgbGamma())}), s / ${glslFloat(srgbSlope())},\n" +
        "                  s <= ${glslFloat(srgbEdge())});\n" +
        "}\n"

    /// linearToSrgbGlsl の WGSL の版（f32 → f32。式は同じ）。
    pub def linearToSrgbWgsl(name: String): String =
        "fn ${name}(l: f32) -> f32 {\n" +
        "    let x = max(l, 0.0);\n" +
        "    return select(${glslFloat(1.0 + srgbOffset())} * pow(x, 1.0 / ${glslFloat(srgbGamma())}) - ${glslFloat(srgbOffset())}, x * ${glslFloat(srgbSlope())},\n" +
        "                  x <= ${glslFloat(linearEdge())});\n" +
        "}\n"

    def srgbEdge(): Float64 = 0.04045
    def linearEdge(): Float64 = 0.0031308
    def srgbSlope(): Float64 = 12.92
    def srgbOffset(): Float64 = 0.055
    def srgbGamma(): Float64 = 2.4

    /// GLSL の float の字（整数に見える数にも小数点を付ける）。
    def glslFloat(x: Float64): String =
        let s = Float64.toString(x);
        if (String.contains(substr = ".", s) or String.contains(substr = "E", s)) s else s + ".0"

    /// 中身の 64 bit の鍵（在りかの種類の印・寸法・中身）。
    def keyOf(width: Int32, height: Int32, source: Source): Int64 =
        let sized = (tag: Int64) -> ContentHash.start() |> ContentHash.combine(tag) |> ContentHash.combine(Int32.toInt64(width)) |> ContentHash.combine(Int32.toInt64(height));
        match source {
            case Source.Argb(argb)          => sized(1i64) |> ContentHash.combineInt32s(argb)
            case Source.PlatformImage(key)  => sized(2i64) |> ContentHash.combineString(key)
            case Source.Rgba16Float(halves) => sized(3i64) |> ContentHash.combineInt16s(halves)
        }

    def shaOf(width: Int32, height: Int32, source: Source): String = match source {
        case Source.Argb(argb)          => hashOf(width, height, argb)
        case Source.PlatformImage(key)  => keyHashOf(width, height, key)
        case Source.Rgba16Float(halves) => halvesHashOf(width, height, halves)
    }

    def keyHashOf(width: Int32, height: Int32, key: String): String =
        unsafe { IO, Read[Global] } {
            let digest = MessageDigest.getInstance("SHA-256").digest(unchecked_cast(String.toBytes("platform|${width}x${height}|${key}") as Array[Int8, Global]));
            Util.Codec.encodeHex(Array.toVector(digest))
        }

    def halvesHashOf(width: Int32, height: Int32, halves: Vector[Int16]): String =
        unsafe { IO, Read[Global] } {
            let buffer = ByteBuffer.allocate(9 + Vector.length(halves) * 2);
            discard buffer.putInt(width);
            discard buffer.putInt(height);
            discard buffer.put(72i8);
            discard buffer.asShortBuffer().put(unchecked_cast(halves as Array[Int16, Global]));
            let digest = MessageDigest.getInstance("SHA-256").digest(buffer.array());
            Util.Codec.encodeHex(Array.toVector(digest))
        }

    // WhyNot: 画素を文字列につないでから SHA を取らない — 1024² の絵で数十 MB の字を作ることになる。
    def hashOf(width: Int32, height: Int32, argb: Vector[Int32]): String =
        unsafe { IO, Read[Global] } {
            let buffer = ByteBuffer.allocate(8 + Vector.length(argb) * 4);
            discard buffer.putInt(width);
            discard buffer.putInt(height);
            discard buffer.asIntBuffer().put(unchecked_cast(argb as Array[Int32, Global]));
            let digest = MessageDigest.getInstance("SHA-256").digest(buffer.array());
            Util.Codec.encodeHex(Array.toVector(digest))
        }
}
