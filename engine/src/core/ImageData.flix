/// ImageData — 解いた絵の画素（幅・高さ・ARGB）と、PNG / JPEG のバイトを画素に戻す口（デコーダー）の型。
/// 2D と 3D のどちらでも使う。3D の材質の絵にするなら Texture3d.fromImage で包む。
/// デコーダーは機種の物（デスクトップは javax.imageio・ブラウザは createImageBitmap）なので engine では作らず、
/// 読み込みの handler が LoadProgress.imageDecoder() で渡す。
pub mod ImageData {

    /// width × height・argb = ARGB（行優先・行 0 が絵の上）。数の食い違いは使う側（Texture3d.fromImage など）が確かめる。
    pub type alias ImageData = { width = Int32, height = Int32, argb = Vector[Int32] }

    /// 機種が自分の側に解いて持つ絵（ブラウザの ImageBitmap）。key = 描き手が GPU へ上げる時に渡す字（同じ key なら同じ画素）。
    pub type alias PlatformImage = { key = String, width = Int32, height = Int32 }

    /// 絵を解く口の組。スレッドをまたいで使える（並列の仕事の中から呼んでよい）。
    /// decode = PNG / JPEG のバイトを画素に戻す（読めないバイトは Err）。
    /// platformImage = 道の絵を機種の側に解いて持ち、その key を返す。持てない機種（デスクトップ）・道に絵が無い時は None。
    /// versionedKey = 道の中身が変わらない間だけ同じ字を返す鍵（ブラウザは道と書き出しの版）。読み直すと中身が変わりうる機種
    /// （デスクトップの開発中の読み直し）は None。
    /// platformImageOfBytes = PNG / JPEG のバイトを機種の側に解いて持ち、その絵を返す（id = 同じ id なら同じバイトだと呼ぶ側が約束できる字・
    /// versionedKey から作る）。画素を wasm へ運ばない。持てない機種（デスクトップ）・解けないバイトは None。
    pub type alias ImageDecoder = { decode = Vector[Int8] -> Result[String, ImageData] \ IO,
                                    platformImage = String -> Option[PlatformImage] \ IO,
                                    versionedKey = String -> Option[String] \ IO,
                                    platformImageOfBytes = (String, Vector[Int8]) -> Option[PlatformImage] \ IO }

    /// decode だけを持つデコーダー（platformImage・versionedKey・platformImageOfBytes はいつも None）。デスクトップ・画面なし・テストの handler 用。
    pub def decoderOf(decode: Vector[Int8] -> Result[String, ImageData] \ IO): ImageDecoder =
        { decode = decode, platformImage = _ -> checked_ecast(None), versionedKey = _ -> checked_ecast(None),
          platformImageOfBytes = (_, _) -> checked_ecast(None) }

    /// 何も解かず、いつも Err を返すデコーダー（絵を読まないテストの handler 用）。
    pub def failingDecoder(reason: String): ImageDecoder = decoderOf(_ -> checked_ecast(Err(reason)))

    /// w × h の全画素を f(x, y)（ARGB・x が右・y が下）で決めた絵。コードで作る絵（地形のむら・型紙・ミニマップ）の入口。w か h が 0 以下なら空の絵。
    /// 画素は f の 1 回きりの評価で決まる（描き足す形は PixelBuffer）。
    pub def generate(w: Int32, h: Int32, f: (Int32, Int32) -> Int32): ImageData =
        let width = Int32.max(0, w);
        let height = Int32.max(0, h);
        region rc {
            let pixels = Array.repeat(rc, width * height, 0);
            generateRows(0, height, width, f, pixels);
            { width = width, height = height, argb = Array.toVector(pixels) }
        }

    /// 行 y 以上 height 未満を埋める。
    /// WhyNot: 番号の Vector を作って map しない — 画素の数だけ Vector と余りと割り算が増え、ブラウザ版（wasm）で時間に出る。自分への末尾再帰は JIT を妨げない。
    def generateRows[r: Region](y: Int32, height: Int32, width: Int32, f: (Int32, Int32) -> Int32, pixels: Array[Int32, r]): Unit \ Write[r] =
        if (y >= height) ()
        else {
            generateSpan(y, 0, width, f, pixels);
            generateRows(y + 1, height, width, f, pixels)
        }

    def generateSpan[r: Region](y: Int32, x: Int32, width: Int32, f: (Int32, Int32) -> Int32, pixels: Array[Int32, r]): Unit \ Write[r] =
        if (x >= width) ()
        else {
            Array.put(f(x, y), y * width + x, pixels);
            generateSpan(y, x + 1, width, f, pixels)
        }

    /// w × h を 1 色（ARGB）で塗った絵。w か h が 0 以下なら空の絵。
    pub def fill(w: Int32, h: Int32, argb: Int32): ImageData =
        let width = Int32.max(0, w);
        let height = Int32.max(0, h);
        region rc {
            { width = width, height = height, argb = Array.toVector(Array.repeat(rc, width * height, argb)) }
        }

    /// 画素 at の ARGB。絵の外は 0（透明な黒）で、PixelBuffer.get と同じ。
    pub def get(at: {x = Int32, y = Int32}, image: ImageData): Int32 =
        if (at#x < 0 or at#y < 0 or at#x >= image#width or at#y >= image#height) 0
        else Vector.get(at#y * image#width + at#x, image#argb)
}
