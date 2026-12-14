/// PixelBuffer — 2D の画素の道具。コードで絵を作る時の、書き換えられる描き先（ARGB・行優先・行 0 が上）。
/// 出来た絵は toImage で ImageData にする。Scene3d の DitherPattern・NormalMap や CanvasItem の描画とは別の物で、
/// 画面へ描く物ではなく「テクスチャの元の画素」を作る道具。
/// 寿命は region（rc）で閉じる。region の外へ持ち出すのは toImage で出した ImageData だけ。
/// WhyNot: set は混ぜずに上書きする — 混ぜる式は呼ぶ側の絵ごとに違い、alpha を 1 通りに決めると使い道を狭める。
pub mod PixelBuffer {

    /// width × height の画素。範囲の外への書き込みは捨て、読むと 0 を返す（はみ出す線や円をそのまま描けるように）。
    pub type alias PixelBuffer[r: Region] = { width = Int32, height = Int32, pixels = Array[Int32, r] }

    /// 整数の座標。
    pub type alias Point = { x = Int32, y = Int32 }

    /// 左上 (x, y) から幅 width・高さ height の長方形。
    pub type alias Rect = { x = Int32, y = Int32, width = Int32, height = Int32 }

    /// 中心 center・半径 radius（画素の数）の円。
    pub type alias Disk = { center = Point, radius = Int32 }

    /// 全画素が 0（透明な黒）の w × h の描き先。w か h が 0 以下なら空。
    pub def empty[r: Region](rc: Region[r], w: Int32, h: Int32): PixelBuffer[r] \ Write[r] =
        let width = Int32.max(0, w);
        let height = Int32.max(0, h);
        { width = width, height = height, pixels = Array.repeat(rc, width * height, 0) }

    /// 画素 at を argb にする。範囲の外は何もしない。
    pub def set[r: Region](at: Point, argb: Int32, buffer: PixelBuffer[r]): Unit \ Write[r] =
        if (isInside(at#x, at#y, buffer)) Array.put(argb, at#y * buffer#width + at#x, buffer#pixels) else ()

    /// 画素 at の ARGB。範囲の外は 0。
    pub def get[r: Region](at: Point, buffer: PixelBuffer[r]): Int32 \ Read[r] =
        if (isInside(at#x, at#y, buffer)) Array.get(at#y * buffer#width + at#x, buffer#pixels) else 0

    /// rect を argb で塗る。範囲の外にはみ出した分は捨てる。
    pub def fillRect[r: Region](rect: Rect, argb: Int32, buffer: PixelBuffer[r]): Unit \ Write[r] =
        fillRows(Int32.max(0, rect#y), Int32.min(buffer#height, rect#y + rect#height),
                 Int32.max(0, rect#x), Int32.min(buffer#width, rect#x + rect#width), argb, buffer)

    /// 中心からの距離が radius 以下の画素を argb で塗る（radius が 0 なら中心の 1 画素・負なら何もしない）。
    pub def disk[r: Region](shape: Disk, argb: Int32, buffer: PixelBuffer[r]): Unit \ Write[r] =
        let center = shape#center;
        let radius = shape#radius;
        if (radius < 0) ()
        else diskRows(Int32.max(0, center#y - radius), Int32.min(buffer#height, center#y + radius + 1),
                      Int32.max(0, center#x - radius), Int32.min(buffer#width, center#x + radius + 1),
                      center#x, center#y, radius * radius, argb, buffer)

    /// startAt から endAt までの 1 画素幅の線を argb で引く（両端を含む・範囲の外の画素は捨てる）。
    pub def line[r: Region](startAt: Point, endAt: Point, argb: Int32, buffer: PixelBuffer[r]): Unit \ Write[r] =
        let dx = endAt#x - startAt#x;
        let dy = endAt#y - startAt#y;
        lineSteps(startAt#x, startAt#y, dx, dy, Int32.max(Int32.abs(dx), Int32.abs(dy)), 0, argb, buffer)

    /// いまの画素を ImageData に写す（以後 buffer を書き換えても出した絵は変わらない）。
    pub def toImage[r: Region](buffer: PixelBuffer[r]): ImageData.ImageData \ Read[r] =
        { width = buffer#width, height = buffer#height, argb = Array.toVector(buffer#pixels) }

    def isInside[r: Region](x: Int32, y: Int32, buffer: PixelBuffer[r]): Bool =
        x >= 0 and y >= 0 and x < buffer#width and y < buffer#height

    /// 行 y0 以上 y1 未満の x0 以上 x1 未満を argb にする（呼び手が範囲に収めてある）。
    /// WhyNot: List.range を回さない — 画素の数だけ cons を作り、ブラウザ版（wasm）で時間に出る。自分への末尾再帰は JIT を妨げない。
    def fillRows[r: Region](y: Int32, y1: Int32, x0: Int32, x1: Int32, argb: Int32, buffer: PixelBuffer[r]): Unit \ Write[r] =
        if (y >= y1) ()
        else {
            fillSpan(y, x0, x1, argb, buffer);
            fillRows(y + 1, y1, x0, x1, argb, buffer)
        }

    def fillSpan[r: Region](y: Int32, x: Int32, x1: Int32, argb: Int32, buffer: PixelBuffer[r]): Unit \ Write[r] =
        if (x >= x1) ()
        else {
            Array.put(argb, y * buffer#width + x, buffer#pixels);
            fillSpan(y, x + 1, x1, argb, buffer)
        }

    /// 行 y 以上 y1 未満の円の内側の画素を塗る（r2 = 半径の 2 乗・cx・cy = 中心）。
    def diskRows[r: Region](y: Int32, y1: Int32, x0: Int32, x1: Int32, cx: Int32, cy: Int32, r2: Int32, argb: Int32, buffer: PixelBuffer[r]): Unit \ Write[r] =
        if (y >= y1) ()
        else {
            diskSpan(y, x0, x1, cx, cy, r2, argb, buffer);
            diskRows(y + 1, y1, x0, x1, cx, cy, r2, argb, buffer)
        }

    def diskSpan[r: Region](y: Int32, x: Int32, x1: Int32, cx: Int32, cy: Int32, r2: Int32, argb: Int32, buffer: PixelBuffer[r]): Unit \ Write[r] =
        if (x >= x1) ()
        else {
            let dx = x - cx;
            let dy = y - cy;
            if (dx * dx + dy * dy <= r2) Array.put(argb, y * buffer#width + x, buffer#pixels) else ();
            diskSpan(y, x + 1, x1, cx, cy, r2, argb, buffer)
        }

    /// 線の i 番目（0〜steps）の画素を塗って次へ。record を作らず、範囲の外は捨てる。
    def lineSteps[r: Region](x0: Int32, y0: Int32, dx: Int32, dy: Int32, steps: Int32, i: Int32, argb: Int32, buffer: PixelBuffer[r]): Unit \ Write[r] =
        if (i > steps) ()
        else {
            let x = lerpRounded(x0, dx, i, steps);
            let y = lerpRounded(y0, dy, i, steps);
            if (isInside(x, y, buffer)) Array.put(argb, y * buffer#width + x, buffer#pixels) else ();
            lineSteps(x0, y0, dx, dy, steps, i + 1, argb, buffer)
        }

    /// start + delta × i ÷ steps を四捨五入した整数（steps が 0 なら start）。正負で対称に丸め、i = steps で start + delta ちょうどになる。
    def lerpRounded(start: Int32, delta: Int32, i: Int32, steps: Int32): Int32 =
        if (steps == 0) start
        else {
            let magnitude = (2 * Int32.abs(delta) * i + steps) / (2 * steps);
            if (delta < 0) start - magnitude else start + magnitude
        }
}
