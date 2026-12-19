// IdentityCache — 値の参照（同一性）を鍵に、前に求めた答えを引く 2 世代の控え。描き手の「前に同じと確かめた組」（Render3d.ScenePlan の材質の組・
// Render3d.ContentMatch の形と絵）が使う。鍵も答えも Object で持ち、型は呼ぶ側が unchecked_cast で戻す。
// 値は作った後に変わらないので、同じ参照の鍵なら答えも同じ。世代を 2 つ進めるまでに 1 回も引かなかった組と、上限を超えた分の古い方の組は落ち、
// 落ちた組は呼ぶ側が中身を比べ直す（正しい側へ倒れる）。
// WhyNot: 鍵を equals で引かない（HashMap にしない）— Flix の値の equals は中身を辿る比べで、参照で引いて省きたい仕事と同じ重さになる。
// WhyNot: 型引数を持たせない — 呼ぶ側の型ごとに本文が写され、engine を使う全部のパッケージのコンパイルが重くなる。
// WhyNot: render_gl に置かない — engine_world（AutoPreload の鍵）も同じ控えを使い、engine_world は render_gl を見ない。
//   java.util.IdentityHashMap を import するのは engine の芯でここだけ（forbid の engine-contract-import の skip）。参照で引く表は Flix の標準に無く、
//   描き手の外の物（スレッド・ファイル・機種）には触れない。
pub mod IdentityCache {
    import java.lang.Object
    import java.util.IdentityHashMap

    /// now = 今の世代の組・before = 1 つ前の世代の組。
    enum IdentityCacheData {
        case IdentityCacheData({ now = Ref[IdentityHashMap[Object, Object], Global], before = Ref[IdentityHashMap[Object, Object], Global] })
    }

    /// 参照の鍵 → 答えの 2 世代の控え（fresh で作り、lookup・put・advance だけで触る）。
    pub type alias IdentityCache = IdentityCacheData

    pub def fresh(): IdentityCache \ IO = unsafe { Read[Global], Write[Global] } as IO {
        IdentityCacheData.IdentityCacheData({ now = Ref.fresh(Global, new IdentityHashMap()), before = Ref.fresh(Global, new IdentityHashMap()) })
    }

    /// key に控えた答え（1 つ前の世代にあれば今の世代へ移す）。無ければ None。
    pub def lookup(c: IdentityCache, key: Object): Option[Object] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let IdentityCacheData.IdentityCacheData(r) = c;
        let now = Ref.get(r#now);
        if (now.containsKey(key)) Some(now.get(key))
        else {
            let before = Ref.get(r#before);
            if (not before.containsKey(key)) None
            else {
                let old = before.get(key);
                putIn(r#now, r#before, key, old);
                Some(old)
            }
        }
    }

    /// key の答えを value にする（今の世代に置く）。
    pub def put(c: IdentityCache, key: Object, value: Object): Unit \ IO =
        let IdentityCacheData.IdentityCacheData(r) = c;
        putIn(r#now, r#before, key, value)

    /// 世代を 1 つ進める（1 つ前の世代を捨て、今の世代を 1 つ前にする）。描き手の画面のコマの終わりに 1 回。
    pub def advance(c: IdentityCache): Unit \ IO =
        let IdentityCacheData.IdentityCacheData(r) = c;
        rotate(r#now, r#before)

    /// 今の世代が generationLimit() に届いていたら世代を 1 つ進めてから置く（2 つの世代を合わせて 4,096 組まで）。
    // WhyNot: 上限で置くのを止めない — 毎コマ新しい値の来るゲームで控えが古い組で埋まったままになり、続けて使う組まで毎回比べ直す。
    // WhyNot: 古い組を 1 つずつ捨てない — IdentityHashMap は入れた順を持たず、LinkedHashMap は equals で引くので参照の鍵に使えない。
    def putIn(now: Ref[IdentityHashMap[Object, Object], Global], before: Ref[IdentityHashMap[Object, Object], Global], key: Object, value: Object): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let current = Ref.get(now);
        if (current.size() >= generationLimit() and not current.containsKey(key)) {
            rotate(now, before);
            discard Ref.get(now).put(key, value)
        } else discard current.put(key, value)
    }

    def rotate(now: Ref[IdentityHashMap[Object, Object], Global], before: Ref[IdentityHashMap[Object, Object], Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put(Ref.get(now), before);
        Ref.put(new IdentityHashMap(), now)
    }

    /// 1 つの世代に置く組の上限。
    def generationLimit(): Int32 = 2048
}
