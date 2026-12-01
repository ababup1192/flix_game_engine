/// PixelBuffer — 2D の画素の道具。コードで絵を作る時の、書き換えられる描き先（ARGB・行優先・行 0 が上）。
/// 出来た絵は toImage で ImageData にする。Scene3d の DitherPattern・NormalMap や CanvasItem の描画とは別の物で、
/// 画面へ描く物ではなく「テクスチャの元の画素」を作る道具。
/// 寿命は region（rc）で閉じる。region の外へ持ち出すのは toImage で出した ImageData だけ。
/// WhyNot: set は混ぜずに上書きする — 混ぜる式は呼ぶ側の絵ごとに違い、alpha を 1 通りに決めると使い道を狭める。
pub mod PixelBuffer {

    /// width × height の画素。範囲の外への書き込みは捨て、読むと 0 を返す（はみ出す線や円をそのまま描けるように）。
    pub type alias PixelBuffer[r: Eff] = { width = Int32, height = Int32, pixels = Array[Int32, r] }

    /// 整数の座標。
    pub type alias Point = { x = Int32, y = Int32 }

    /// 左上 (x, y) から幅 width・高さ height の長方形。
    pub type alias Rect = { x = Int32, y = Int32, width = Int32, height = Int32 }

    /// 中心 center・半径 radius（画素の数）の円。
    pub type alias Disk = { center = Point, radius = Int32 }

    /// 全画素が 0（透明な黒）の w × h の描き先。w か h が 0 以下なら空。
    pub def empty[r: Eff](rc: Region[r], w: Int32, h: Int32): PixelBuffer[r] \ r =
        let width = Int32.max(0, w);
        let height = Int32.max(0, h);
        { width = width, height = height, pixels = Array.repeat(rc, width * height, 0) }

    /// 画素 at を argb にする。範囲の外は何もしない。
    pub def set[r: Eff](at: Point, argb: Int32, buffer: PixelBuffer[r]): Unit \ r =
        if (isInside(at#x, at#y, buffer)) Array.put(argb, at#y * buffer#width + at#x, buffer#pixels) else ()

    /// 画素 at の ARGB。範囲の外は 0。
    pub def get[r: Eff](at: Point, buffer: PixelBuffer[r]): Int32 \ r =
        if (isInside(at#x, at#y, buffer)) Array.get(at#y * buffer#width + at#x, buffer#pixels) else 0

    /// rect を argb で塗る。範囲の外にはみ出した分は捨てる。
    pub def fillRect[r: Eff](rect: Rect, argb: Int32, buffer: PixelBuffer[r]): Unit \ r =
        let x0 = Int32.max(0, rect#x);
        let x1 = Int32.min(buffer#width, rect#x + rect#width);
        List.range(Int32.max(0, rect#y), Int32.min(buffer#height, rect#y + rect#height))
            |> List.forEach(y -> fillSpan(y, x0, x1, argb, buffer))

    /// 中心からの距離が radius 以下の画素を argb で塗る（radius が 0 なら中心の 1 画素・負なら何もしない）。
    pub def disk[r: Eff](shape: Disk, argb: Int32, buffer: PixelBuffer[r]): Unit \ r =
        let center = shape#center;
        let radius = shape#radius;
        if (radius < 0) ()
        else {
            let x0 = Int32.max(0, center#x - radius);
            let x1 = Int32.min(buffer#width, center#x + radius + 1);
            List.range(Int32.max(0, center#y - radius), Int32.min(buffer#height, center#y + radius + 1))
                |> List.forEach(y -> {
                    let dy = y - center#y;
                    List.range(x0, x1)
                        |> List.forEach(x -> {
                            let dx = x - center#x;
                            if (dx * dx + dy * dy <= radius * radius) Array.put(argb, y * buffer#width + x, buffer#pixels) else ()
                        })
                })
        }

    /// startAt から endAt までの 1 画素幅の線を argb で引く（両端を含む・範囲の外の画素は捨てる）。
    pub def line[r: Eff](startAt: Point, endAt: Point, argb: Int32, buffer: PixelBuffer[r]): Unit \ r =
        let dx = endAt#x - startAt#x;
        let dy = endAt#y - startAt#y;
        let steps = Int32.max(Int32.abs(dx), Int32.abs(dy));
        List.range(0, steps + 1)
            |> List.forEach(i -> set({ x = lerpRounded(startAt#x, dx, i, steps), y = lerpRounded(startAt#y, dy, i, steps) }, argb, buffer))

    /// いまの画素を ImageData に写す（以後 buffer を書き換えても出した絵は変わらない）。
    pub def toImage[r: Eff](buffer: PixelBuffer[r]): ImageData.ImageData \ r =
        { width = buffer#width, height = buffer#height, argb = Array.toVector(buffer#pixels) }

    def isInside[r: Eff](x: Int32, y: Int32, buffer: PixelBuffer[r]): Bool =
        x >= 0 and y >= 0 and x < buffer#width and y < buffer#height

    /// 行 y の x0 以上 x1 未満を argb にする（呼び手が範囲に収めてある）。
    def fillSpan[r: Eff](y: Int32, x0: Int32, x1: Int32, argb: Int32, buffer: PixelBuffer[r]): Unit \ r =
        List.range(x0, x1) |> List.forEach(x -> Array.put(argb, y * buffer#width + x, buffer#pixels))

    /// start + delta × i ÷ steps を四捨五入した整数（steps が 0 なら start）。正負で対称に丸め、i = steps で start + delta ちょうどになる。
    def lerpRounded(start: Int32, delta: Int32, i: Int32, steps: Int32): Int32 =
        if (steps == 0) start
        else {
            let magnitude = (2 * Int32.abs(delta) * i + steps) / (2 * steps);
            if (delta < 0) start - magnitude else start + magnitude
        }
}
