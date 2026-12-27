// RenderFrame.Internal.LayerTable — 層の値（LayerStyle の row）を GPU の表へ置く番号を決め、増えた行の画素を溜める（GL と WebGPU が同じ物を使う）。
// 表は RGBA32F のテクスチャ 1 枚で、1 行 = row 1 つ（1 texel = float 4 個・行の余りは 0）。同じ中身の row は同じ行を使う。
// 行は足すだけで書き替えない。backend は draw の前に takePending で増えた行を上げ、描き始める前に needsReset なら（溜めた pass を submit してから）reset する。
// WhyNot: 層の値を instance に載せない — 層を使わない字と箱まで 1 体の float が増え、物量の画面で送る量が太る。
pub mod RenderFrame.Internal.LayerTable {
    import java.lang.Object
    import java.lang.ref.WeakReference
    import java.nio.ByteBuffer
    import java.nio.ByteOrder
    import java.nio.DoubleBuffer
    import java.util.HashMap

    /// byContent = row の中身 → 行の番号・last = 前に引いた row の参照と、その番号・
    /// counts: 0=行の数 1=backend が上げ終えた行の数 2=表が一杯で断った回数・staging = 画素（初めて行が増えた時に作る）。
    enum TableData {
        case TableData({
            byContent = HashMap[Object, Object],
            last = Array[WeakReference[Object], Global],
            lastIndex = Array[Int32, Global],
            counts = Array[Int32, Global],
            staging = Array[Option[ByteBuffer], Global]
        })
    }

    pub type alias LayerTable = TableData

    pub def fresh(): LayerTable \ IO = unsafe { Read[Global], Write[Global] } as IO {
        TableData.TableData({
            byContent = new HashMap(),
            last = Array#{noRow()} @ Global, lastIndex = Array#{0} @ Global, counts = Array#{0, 0, 0} @ Global,
            staging = Array#{(None: Option[ByteBuffer])} @ Global })
    }

    /// 表の幅（texel）と高さ（行）。
    pub def width(): Int32 = LayerStyle.rowTexels()
    pub def height(): Int32 = 1024

    /// 1 行のバイト数。
    pub def rowBytes(): Int32 = width() * 16

    // WhyNot: null を入れない — ブラウザの WeakRef は null を受け取らず、起動で止まる。
    def noRow(): WeakReference[Object] \ IO =
        let notARow: Object = new Object();
        new WeakReference(notARow)

    /// row の行の番号と、この参照を今初めて引いたか。続けて同じ参照を引く間は中身を比べない。
    /// 表が一杯なら 0 番を返す（isFull が真になる）。
    // WhyNot: 参照の表（IdentityHashMap）を持たない — 1 行の字は続けて並ぶので直前の 1 つで足り、毎コマ作り直す row が表に溜まらない。
    pub def indexOf(table: LayerTable, row: Vector[Float64]): (Int32, Bool) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let TableData.TableData(t) = table;
        let ref = unchecked_cast(row as Object);
        if (Array.get(0, t#last).refersTo(ref)) (Array.get(0, t#lastIndex), false)
        else {
            let index = internRow(table, row);
            Array.put(new WeakReference(ref), 0, t#last);
            Array.put(index, 0, t#lastIndex);
            (index, true)
        }
    }

    def internRow(table: LayerTable, row: Vector[Float64]): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let TableData.TableData(t) = table;
        let key: Object = unchecked_cast(DoubleBuffer.wrap(unchecked_cast(row as Array[Float64, Global])) as Object);
        if (t#byContent.containsKey(key)) unchecked_cast(t#byContent.get(key) as Int32Box) |> unboxed
        else {
            let index = Array.get(0, t#counts);
            if (index >= height()) {
                Array.put(Array.get(2, t#counts) + 1, 2, t#counts);
                0
            } else {
                writeRow(stagingOf(table), index, row);
                discard t#byContent.put(key, unchecked_cast(Int32Box.Int32Box(index) as Object));
                Array.put(index + 1, 0, t#counts);
                index
            }
        }
    }

    enum Int32Box(Int32)

    def unboxed(b: Int32Box): Int32 = let Int32Box.Int32Box(n) = b; n

    def stagingOf(table: LayerTable): ByteBuffer \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let TableData.TableData(t) = table;
        match Array.get(0, t#staging) {
            case Some(held) => held
            case None       =>
                let made = ByteBuffer.allocateDirect(rowBytes() * height()).order(ByteOrder.LITTLE_ENDIAN);
                Array.put(Some(made), 0, t#staging);
                made
        }
    }

    def writeRow(staging: ByteBuffer, index: Int32, row: Vector[Float64]): Unit \ IO =
        let floats = Int32.min(Vector.length(row), width() * 4);
        def loop(i) =
            if (i >= width() * 4) ()
            else {
                discard staging.putFloat(index * rowBytes() + i * 4, if (i < floats) RenderUtil.f32(Vector.get(i, row)) else 0.0f32);
                loop(i + 1)
            };
        loop(0)

    /// まだ上げていない行を send(画素の入れ物, 初めの行, 行の数) へ渡す（無ければ呼ばない）。
    pub def takePending(table: LayerTable, send: (ByteBuffer, Int32, Int32) -> Unit \ IO): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let TableData.TableData(t) = table;
        let count = Array.get(0, t#counts);
        let sent = Array.get(1, t#counts);
        if (count == sent) ()
        else {
            send(stagingOf(table), sent, count - sent);
            Array.put(count, 1, t#counts)
        }
    }

    /// 半分より多く埋まったか（毎コマ色を変える層は行を使い続けるので、一杯になる前に空へ戻す）。
    pub def needsReset(table: LayerTable): Bool \ IO = rowCountOf(table) > height() / 2

    /// 表を空に戻す。前の番号を使う draw が GPU に届いてから呼ぶ。
    pub def reset(table: LayerTable): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let TableData.TableData(t) = table;
        t#byContent.clear();
        Array.put(noRow(), 0, t#last);
        Array.put(0, 0, t#counts);
        Array.put(0, 1, t#counts);
        Array.put(0, 2, t#counts)
    }

    pub def rowCountOf(table: LayerTable): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let TableData.TableData(t) = table;
        Array.get(0, t#counts)
    }

    /// 前の reset の後に、入りきらない row があったか。
    pub def isFull(table: LayerTable): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let TableData.TableData(t) = table;
        Array.get(2, t#counts) > 0
    }
}
