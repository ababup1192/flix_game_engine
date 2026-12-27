// State は並びの写しだけを持つ。World をつかむ関数が残らず、並べ直しを重ねても大きくならない。

mod TestUiState {

    import java.lang.reflect.Field
    import java.lang.reflect.Modifier
    import java.util.IdentityHashMap
    import java.lang.{Class => JClass}
    import java.lang.{Object => JObject}
    import java.util.Objects

    use Ui.{Node, Role}
    use TestUiKit.{flat}

    type alias World = { ui = Ui.State, step = Int32 }

    def screenOf(w: World): Node[String] =
        Ui.column(Ui.rowHeight(30.0, Ui.list("l", 100, i -> Ui.text(Role.Body, "${w#step} ${i}"))) :: Nil)

    def cfg(): Ui.Config = TestUiKit.configOf(flat(), 400.0, 240.0)

    def advance(rounds: Int32, w: World): World =
        if (rounds <= 0) w
        else {
            let next = { step = Int32.modulo(w#step + 1, 10) | w };
            let ui = Ui.arrange(cfg(), screenOf(next), next#ui);
            advance(rounds - 1, { ui = ui | next })
        }

    def initial(): World = { ui = Ui.initial(), step = 0 }

    /// root からたどれる物の数と、その中の関数のクラス名。
    def reachable(root: a): (Int32, List[String]) = unsafe { IO, Read[Global] } {
        let seen: IdentityHashMap[JObject, JObject] = new IdentityHashMap();
        let found = walk(seen, unchecked_cast(root as JObject), Nil);
        (seen.size(), found)
    }

    def walk(seen: IdentityHashMap[JObject, JObject], o: JObject, found: List[String]): List[String] \ IO =
        if (Objects.isNull(o) or seen.containsKey(o)) found
        else {
            discard seen.put(o, o);
            let c: JClass[JObject] = unchecked_cast(o.getClass() as JClass[JObject]);
            let name = c.getName();
            if (String.startsWith(prefix = "java.", name) or String.startsWith(prefix = "[", name)) found
            else {
                let next = if (isFunction(c)) name :: found else found;
                walkFields(seen, o, c, next)
            }
        }

    def isFunction(c: JClass[JObject]): Bool \ IO =
        let name = c.getName();
        String.contains(substr = "Clo$", name) or String.contains(substr = "Def$", name)

    def walkFields(seen: IdentityHashMap[JObject, JObject], o: JObject, c: JClass[JObject], found: List[String]): List[String] \ IO =
        unsafe { Read[Global], Write[Global] } as IO {
            if (Objects.isNull(c) or c.getName() == "java.lang.Object") found
            else {
                let mine = Array.toList(c.getDeclaredFields()) |> List.foldLeft((acc, f) ->
                    if (Modifier.isStatic(f.getModifiers()) or f.getType().isPrimitive()) acc
                    else { f.setAccessible(true); walk(seen, f.get(o), acc) }, found);
                walkFields(seen, o, unchecked_cast(c.getSuperclass() as JClass[JObject]), mine)
            }
        }

    /// 関数を見つけられることの確かめ（これが見つからないなら下の 2 つは何も守らない）。
    @Test
    def testWalkFindsClosures(): Unit \ Assert =
        let n = List.length(1 :: 2 :: Nil);
        let f: Int32 -> Int32 = x -> x + n;
        Assert.assertEq(expected = false, List.isEmpty(snd(reachable((f, 1)))))

    @Test
    def testStateHoldsNoFunction(): Unit \ Assert =
        Assert.assertEq(expected = Nil, snd(reachable(advance(3, initial())#ui)))

    /// World に State を入れたまま 1000 回並べ直しても、たどれる物の数は同じ。
    @Test
    def testStateDoesNotGrow(): Unit \ Assert =
        let early = advance(10, initial());
        let late = advance(1000, early);
        Assert.assertEq(expected = fst(reachable(early)), fst(reachable(late)))

    @Test
    def testSameInputsHashTheSame(): Unit \ Assert =
        Assert.assertEq(expected = WorldHash.sha256Of(advance(3, initial())), WorldHash.sha256Of(advance(3, initial())))
}
