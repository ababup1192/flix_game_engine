// WarnSink — 知らせの出し先。純粋な関数の中から「同じ文は 1 回」「テストが集める」「黙る」を選んで知らせる口。
// 口は warnThen・warnAllThen・warnKeyedAllThen の 3 つだけで、知らせた後に返す値を一緒に渡す（Log.warnThen と同じ形）。
//
// WhyNot: 出し先を `String -> Unit` の関数で持たない — 戻り値が純粋な Unit なので、Flix は値を捨てる所
//   （`let _ =`・純粋な関数を渡した List.forEach・match の受け方）で呼び出しごと消し、知らせが黙って無くなる。
//   型検査は通り実行しても何も出ない。*Then の口は返す値が unsafe IO の中を通るので、消すと値が無くなり消されない。
//   `String -> Unit` へ戻す口も作らない（作ると穴が戻る）。型にすれば、口を関数として回す書き方は型が通らない。
// WhyNot: warnThen の続きに () を渡す・forEach や初期値 () の fold の中で呼ぶ形は型が通るので、forbid の
//   then-with-unit・warn-inside-foreach が止める。続きには使われる値を渡す。
// WhyNot: `let x = warnThen(..)` の x が通らない分岐でしか使われないと、その知らせは出ない。純粋な let が
//   closure の中へ動かされると呼ばれる回数が増えうる（Render.Internal.SpecFacts の記録）。
//   だから回数を数えるテストは deduplicating(collecting(buffer)) で書く（同じ文は 1 回なので件数が揺れない）。
// WhyNot: collecting は 1 本の糸だけで使う — 集める Ref は競るので、並行に呼ぶ口は deduplicating で包む。
// WhyNot: deduplicating の出す順は保証しない — 4 本の糸のどれが先に同じ文を通しても結果は同じなので、
//   書き出しのログを比べる門は順で比べない。
// WhyNot: engine（契約層）に置かない — 同じ文を 1 回にする並行安全な表（java.util.concurrent）は handler の側（engine_world）の物で、
//   VideoOut の書き出しの糸が同時に引くので、Ref の読み書きでは同じ文が複数回出る。並行安全な表は Flix の標準に無い。
pub mod WarnSink {
    import java.util.Objects
    import java.lang.System
    import java.util.concurrent.ConcurrentHashMap

    /// Print = 毎回 stderr へ・Dedup = 同じ文は 1 回だけ中の出し先へ・Collect = buffer へ足す・Quiet = 黙る。
    enum Sink {
        case Print
        case Dedup(ConcurrentHashMap[String, String], Sink)
        case Collect(Ref[List[String], Global])
        case Quiet
    }

    /// 知らせの出し先（構築子は printing・deduplicating・collecting・quiet だけ）。
    pub type alias WarnSink = Sink

    /// 毎回 stderr へ 1 行。
    pub def printing(): WarnSink = Sink.Print

    /// 同じ文は 1 回だけ inner へ渡す出し先。表は作る時に 1 つ（実機は deduplicating(printing())）。
    pub def deduplicating(inner: WarnSink): WarnSink \ IO =
        Sink.Dedup(new ConcurrentHashMap(), inner)

    /// buffer の先頭へ足して集める出し先（テスト・描き出し用。読むのは collected）。
    pub def collecting(buffer: Ref[List[String], Global]): WarnSink = Sink.Collect(buffer)

    /// collecting で集めた文を、出た順で返す。
    pub def collected(buffer: Ref[List[String], Global]): List[String] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        List.reverse(Ref.get(buffer))
    }

    /// 何も出さない出し先（知らせを見ない場面）。
    pub def quiet(): WarnSink = Sink.Quiet

    /// line を w へ知らせてから value を返す。
    pub def warnThen(w: WarnSink, line: String, value: a): a =
        unsafe IO {
            emit(w, line);
            value
        }

    /// lines を順に w へ知らせてから value を返す。空なら w を見ずに value。
    pub def warnAllThen(w: WarnSink, lines: List[String], value: a): a = match lines {
        case Nil => value
        case _   => unsafe IO {
            List.forEach(line -> emit(w, line), lines);
            value
        }
    }

    /// (鍵, 行) を順に w へ知らせてから value を返す。同じ鍵を 1 回にする出し先は、行の中身が違っても 2 回目を出さない。
    pub def warnKeyedAllThen(w: WarnSink, lines: List[(String, String)], value: a): a = match lines {
        case Nil => value
        case _   => unsafe IO {
            List.forEach(entry -> emitKeyed(w, fst(entry), snd(entry)), lines);
            value
        }
    }

    def emitKeyed(w: Sink, key: String, line: String): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match w {
        case Sink.Dedup(seen, inner) => if (isFirst(seen, key)) emit(inner, line) else ()
        case Sink.Print              => emit(w, line)
        case Sink.Collect(_)         => emit(w, line)
        case Sink.Quiet              => ()
    }
    }

    def emit(w: Sink, line: String): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match w {
        case Sink.Print              => System.err.println(line)
        case Sink.Dedup(seen, inner) => if (isFirst(seen, line)) emit(inner, line) else ()
        case Sink.Collect(buffer)    => Ref.put(line :: Ref.get(buffer), buffer)
        case Sink.Quiet              => ()
    }
    }

    /// 表へ初めて入れた文なら真（putIfAbsent は初めてなら null を返す）。
    def isFirst(seen: ConcurrentHashMap[String, String], line: String): Bool \ IO =
        Objects.isNull(seen.putIfAbsent(line, line))
}
