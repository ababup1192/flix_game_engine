// FrameStats — 実機の道（窓ありで遊ぶ時）の 1 コマの時間を測る。FLIX_GE_FRAME_STATS=1 で起動した時だけ数える（読むのは LwjglEnv）。
// 塗る（renderFrame が GL へ命令を出し終えるまで）と、コマの間隔（前のコマの renderCommands からこのコマまで。
// 状態更新・View・塗り・swap の全部）の 2 つを、WINDOW コマごとに平均と p99 で 1 行に出す。
// 同じ行の末尾に、行を出したコマの 2D の draw call の数と切れた理由（FrameDiagnostics.Draw2dCounts）も出す。
// 塗りのコアを触る前と後で、同じ場面・同じ機械のこの 1 行を比べる（docs/design/render-speed.md の段 4a）。
// 垂直同期で間隔が 16.7ms に張り付くので、間隔を比べる時は FLIX_GE_HIDDEN=1（隠し窓は vsync を待たない）で流す。
mod RenderFrameStats {

    /// 数えている途中の値（外からは start と record だけで触る）。
    /// paint・gap はナノ秒の控え。filled は今の窓に溜まったコマ数、lastAt は前のコマの時刻（0 = まだ無い）。
    /// waits は画面の描き先（WebGPU の getCurrentTexture）を待った時間の控え、pendingWait はまだ record していないコマの分（GL は測らないので 0 のまま）。
    pub enum Stats(Array[Int64, Static], Array[Int64, Static], Array[Int32, Static], Array[Int64, Static], Array[Int64, Static], Array[Int64, Static], Array[Int64, Static])

    /// 何コマごとに 1 行出すか（60fps で 10 秒）。
    def window(): Int32 = 600

    /// 数え始める。window = 600 コマごとの 1 行を出す（FLIX_GE_FRAME_STATS）・everySecond = 毎秒 `FPS <数>` を出す（FLIX_GE_FPS_EVERY_SECOND）。
    /// 最後の控えは [窓の始まりの時刻, 窓のコマ数, window を出すなら 1, 毎秒を出すなら 1]。
    pub def fresh(windowLine: Bool, everySecond: Bool): Stats \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Stats.Stats(Array.repeat(Static, window(), 0i64), Array.repeat(Static, window(), 0i64),
                    Array#{0} @ Static, Array#{0i64} @ Static, Array.repeat(Static, window(), 0i64), Array#{0i64} @ Static,
                    Array#{0i64, 0i64, if (windowLine) 1i64 else 0i64, if (everySecond) 1i64 else 0i64} @ Static)
    }

    /// 画面の描き先を待った時間（ナノ秒）を、次の record のコマの分として控える。
    pub def noteScreenWait(stats: Stats, waitNs: Int64): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let Stats.Stats(_, _, _, _, _, pendingWait, _) = stats;
        Array.put(waitNs, 0, pendingWait)
    }

    /// 1 コマ分を記録する。paintFrom・paintTo はそのコマの塗りの始まりと終わり（System.nanoTime）。
    /// 窓が埋まったら 1 行出して数え直す。draw2d = 今塗ったコマの 2D の draw call の数（行を出す時だけ呼ぶ）。
    /// tail = 行の終わりに足す字（描き手ごとの数。WebGPU は submit の回数）。行を出す時だけ呼ぶ。
    pub def record(stats: Stats, paintFrom: Int64, paintTo: Int64, draw2d: Unit -> FrameDiagnostics.Draw2dCounts \ IO,
                   tail: Unit -> String \ ef): Unit \ ef + IO =
        let Stats.Stats(paints, gaps, filled, lastAt, waits, pendingWait, fps) = stats;
        tickFps(fps, paintFrom);
        if (unsafe { Read[Global], Write[Global] } as IO { Array.get(2, fps) } == 0i64) () else recordWindow(paints, gaps, filled, lastAt, waits, pendingWait, paintFrom, paintTo, draw2d, tail)

    /// 毎秒の FPS。窓の始まりから 1 秒たったら、その間のコマ数 ÷ 実際の秒数を 1 行出して数え直す（出さない設定では何もしない）。
    // WhyNot: コマごとの割り当てを増やさない — 控えの Array に Int64 を置くだけ。字を作るのは 1 秒に 1 回。
    def tickFps(fps: Array[Int64, Static], now: Int64): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Array.get(3, fps) == 0i64) ()
        else {
            let start = Array.get(0, fps);
            if (start == 0i64) Array.put(now, 0, fps)
            else {
                Array.put(Array.get(1, fps) + 1i64, 1, fps);
                if (now - start < 1000000000i64) ()
                else {
                    let perSecond = Int64.toFloat64(Array.get(1, fps)) * 1000000000.0 / Int64.toFloat64(now - start);
                    println("FPS ${fmt1(perSecond)}");
                    Array.put(now, 0, fps);
                    Array.put(0i64, 1, fps)
                }
            }
        }
    }

    def recordWindow(paints: Array[Int64, Static], gaps: Array[Int64, Static], filled: Array[Int32, Static], lastAt: Array[Int64, Static],
                     waits: Array[Int64, Static], pendingWait: Array[Int64, Static], paintFrom: Int64, paintTo: Int64,
                     draw2d: Unit -> FrameDiagnostics.Draw2dCounts \ IO, tail: Unit -> String \ ef): Unit \ ef + IO =
        let shouldPrint = unsafe { Read[Global], Write[Global] } as IO {
            let wait = Array.get(0, pendingWait);
            Array.put(0i64, 0, pendingWait);
            let prev = Array.get(0, lastAt);
            Array.put(paintFrom, 0, lastAt);
            if (prev == 0i64) false
            else {
                let n = Array.get(0, filled);
                Array.put(paintTo - paintFrom, n, paints);
                Array.put(paintFrom - prev, n, gaps);
                Array.put(wait, n, waits);
                if (n + 1 < window()) { Array.put(n + 1, 0, filled); false }
                else { Array.put(0, 0, filled); true }
            }
        };
        if (shouldPrint) {
            println("[frame-stats] ${Int32.toString(window())} コマ: 塗り ${summary(paints)}・間隔 ${summary(gaps)}${waitText(waits)}・${draw2dText(draw2d())}${tail()}");
            waitNotice(gaps, waits)
        } else ()

    /// 画面待ちの平均と p99（測っていない描き手では空）。
    def waitText(waits: Array[Int64, Static]): String \ IO =
        if (total(waits) == 0i64) "" else "・画面待ち ${summary(waits)}"

    /// 画面待ちが 1 コマの間隔の半分を超えた窓だけ、fps が engine の重さでなく表示の間隔だと 1 行知らせる。
    // WhyNot: GL の swap の待ちは測らない — swapBuffers は GPU が仕事を終えるまでの時間も含み、描き先の待ちだけを切り出せない。
    def waitNotice(gaps: Array[Int64, Static], waits: Array[Int64, Static]): Unit \ IO =
        let gap = total(gaps);
        let wait = total(waits);
        if (wait * 2i64 <= gap) ()
        else {
            let work = Float64.round(Int64.toFloat64(gap - wait) / Int32.toFloat64(window()) / 10000.0) / 100.0;
            println("[frame-stats] 画面の描き先を待っている（engine の仕事は約 ${Float64.toString(work)}ms・残りは表示の間隔）")
        }

    def total(samples: Array[Int64, Static]): Int64 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        List.foldLeft((acc, v) -> acc + v, 0i64, Array.toList(samples))
    }

    /// 2D の draw call の数と、切れた理由ごとの数。
    pub def draw2dText(counts: FrameDiagnostics.Draw2dCounts): String =
        "2D draw ${Int32.toString(counts#drawCalls)}（${FrameDiagnostics.breaksText(FrameDiagnostics.draw2dBreakList(counts#batchBreaks))}）"

    /// 平均と p99（ミリ秒・小数 2 桁）。
    def summary(samples: Array[Int64, Static]): String \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let sorted = Array.toList(samples) |> Sort.sortStable;
        let total = List.foldLeft((acc, v) -> acc + v, 0i64, sorted);
        let ms = (v: Int64) -> Int64.toFloat64(v) / 1000000.0;
        let p99 = List.drop(window() * 99 / 100, sorted) |> List.head |> Option.getWithDefault(0i64);
        "avg ${fmt(ms(total) / Int32.toFloat64(window()))}ms / p99 ${fmt(ms(p99))}ms"
    }

    def fmt1(v: Float64): String = Float64.toString(Float64.round(v * 10.0) / 10.0)

    def fmt(v: Float64): String = Float64.toString(Float64.round(v * 100.0) / 100.0)
}
