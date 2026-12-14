// 中身の鍵で引き当てた物の確かめ（Render3d.ContentMatch）: 確かめた組の控えを持ち越しても捨てても答えが同じ・控えに当たれば中身を比べない。
mod Render3d.TestContentMatch {
    import java.lang.Object
    import java.lang.StringBuilder
    import java.util.Objects

    def valueOf(s: String): Object \ IO = checked_cast(new StringBuilder(s))

    /// 中身の比べ（字が同じなら同じ）。呼ばれた数を calls に足す。
    def sameText(calls: Ref[Int32, Static]): (Object, Object) -> Bool \ IO =
        (a, b) -> unsafe { Read[Global], Write[Global] } as IO {
            Ref.put(Ref.get(calls) + 1, calls);
            Objects.toString(a) == Objects.toString(b)
        }

    /// 毎コマ控えを捨てた道（世代を 2 つ進める）と、持ち越した道（1 つ進める）で、同じ値の組の答えが同じ。
    @Test
    def testSameAnswersWithAndWithoutRetainedPairs(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let rep = valueOf("a");
        let asked = (valueOf("a"), valueOf("b"));
        let answersOver = (forget: Bool) -> {
            let c = Render3d.ContentMatch.fresh();
            let calls = Ref.fresh(Static, 0);
            List.range(0, 4) |> List.map(_ -> {
                let same = Render3d.ContentMatch.isSame(c, rep, fst(asked), sameText(calls));
                let other = Render3d.ContentMatch.isSame(c, rep, snd(asked), sameText(calls));
                Render3d.ContentMatch.advance(c);
                if (forget) Render3d.ContentMatch.advance(c) else ();
                (same, other)
            })
        };
        Assert.assertEq(expected = answersOver(true), answersOver(false))
    }

    /// 同じと確かめた組は、次のコマでは中身を比べない。
    @Test
    def testRetainedPairSkipsContentCompare(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let c = Render3d.ContentMatch.fresh();
        let calls = Ref.fresh(Static, 0);
        let (rep, asked) = (valueOf("a"), valueOf("a"));
        discard Render3d.ContentMatch.isSame(c, rep, asked, sameText(calls));
        Render3d.ContentMatch.advance(c);
        discard Render3d.ContentMatch.isSame(c, rep, asked, sameText(calls));
        Assert.assertEq(expected = 1, Ref.get(calls))
    }
}
