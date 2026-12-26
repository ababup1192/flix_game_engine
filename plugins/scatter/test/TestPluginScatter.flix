mod TestPluginScatter {
    use Plugin.Scatter
    use fge::{PortableMath, Vec2}

    def area(seed: Int32): Scatter.Area =
        { size = Vec2.v2(20.0, 12.0), sizes = (1.2, 0.6) :: (0.7, 0.8) :: (0.35, 1.0) :: Nil, spacing = 0.8, seed = seed }

    def everywhere(): Vec2.Vec2 -> Float64 = _ -> 1.0

    def distance(a: Vec2.Vec2, b: Vec2.Vec2): Float64 = PortableMath.sqrt((a#x - b#x) * (a#x - b#x) + (a#y - b#y) * (a#y - b#y))

    def seeds(): List[Int32] = List.range(1, 9)

    // (置いた物, 自分より後に置いた物) の組の全部。
    def pairs(layout: Scatter.Layout): List[(Scatter.Spot, Scatter.Spot)] =
        let spots = Vector.toList(Scatter.spotsOf(layout));
        spots |> List.flatMap(a -> spots |> List.filter(b -> a#id < b#id) |> List.map(b -> (a, b)))

    @Test
    def testKeepsTheSpacing(): Unit \ Assert =
        let isApart = e -> { let (a, b) = e; distance(a#at, b#at) > (a#radius + b#radius) * 0.8 };
        Assert.assertEq(expected = true, seeds() |> List.forAll(seed -> pairs(Scatter.place(everywhere(), area(seed))) |> List.forAll(isApart)))

    @Test
    def testFillsTheArea(): Unit \ Assert =
        let covered = seed -> Vector.foldLeft((sum, s) -> sum + 3.1416 * s#radius * s#radius, 0.0, Scatter.spotsOf(Scatter.place(everywhere(), area(seed)))) / 240.0;
        Assert.assertEq(expected = true, seeds() |> List.forAll(seed -> covered(seed) > 0.6))

    @Test
    def testNothingWhereTheDensityIsZero(): Unit \ Assert =
        let spots = Scatter.spotsOf(Scatter.place(p -> if (p#x < 10.0) 0.0 else 1.0, area(3)));
        Assert.assertEq(expected = (true, true), (Vector.length(spots) > 10, Vector.forAll(s -> s#at#x >= 10.0, spots)))

    @Test
    def testLowerDensityPlacesFewer(): Unit \ Assert =
        let count = d -> Vector.length(Scatter.spotsOf(Scatter.place(_ -> d, area(3))));
        Assert.assertEq(expected = true, count(0.1) > 0 and count(0.1) * 2 < count(1.0))

    @Test
    def testSameSeedSameResult(): Unit \ Assert =
        let positions = seed -> Scatter.spotsOf(Scatter.place(everywhere(), area(seed))) |> Vector.map(s -> (s#id, s#at#x, s#at#y));
        Assert.assertEq(expected = (true, false), (positions(5) == positions(5), positions(5) == positions(6)))

    @Test
    def testNearFindsTheSameSpotsAsLookingAtAll(): Unit \ Assert =
        let layout = Scatter.place(everywhere(), area(4));
        let ids = spots -> spots |> List.map(s -> s#id) |> List.toSet;
        let center = Vec2.v2(6.0, 5.0);
        let all = Vector.toList(Scatter.spotsOf(layout)) |> List.filter(s -> distance(s#at, center) <= 3.0);
        Assert.assertEq(expected = ids(all), ids(Scatter.near(center, 3.0, layout)))

    def cross(o: Vec2.Vec2, a: Vec2.Vec2, b: Vec2.Vec2): Float64 = (a#x - o#x) * (b#y - o#y) - (a#y - o#y) * (b#x - o#x)

    // 点が輪郭の内側（縁から margin より深い所）にあるか。
    def isInside(p: Vec2.Vec2, margin: Float64, corners: Vector[Vec2.Vec2]): Bool =
        let n = Vector.length(corners);
        n >= 3 and List.range(0, n) |> List.forAll(k -> {
            let a = Vector.get(k, corners);
            let b = Vector.get(Int32.modulo(k + 1, n), corners);
            cross(a, b, p) > margin * distance(a, b)
        })

    def outlines(seed: Int32): (Scatter.Layout, List[(Scatter.Spot, Vector[Vec2.Vec2])]) =
        let layout = Scatter.place(everywhere(), area(seed));
        let placed = Vector.toList(Scatter.spotsOf(layout)) |> List.map(s ->
            (s, Scatter.outlineOf({ gap = 0.04, spread = 2.0 }, s, layout) |> Vector.map(p -> Vec2.v2(p#x + s#at#x, p#y + s#at#y))));
        (layout, placed)

    /// 面を細かく調べ、2 つ以上の輪郭に入る点が無い。
    @Test
    def testOutlinesDoNotOverlap(): Unit \ Assert =
        let (_, placed) = outlines(2);
        let owners = p -> List.count(e -> isInside(p, 0.0, snd(e)), placed);
        let points = List.range(0, 66) |> List.flatMap(i -> List.range(0, 40) |> List.map(j -> Vec2.v2(Int32.toFloat64(i) * 0.3 + 0.1, Int32.toFloat64(j) * 0.3 + 0.1)));
        let counts = points |> List.map(owners);
        Assert.assertEq(expected = (0, true), (List.count(c -> c > 1, counts), List.count(c -> c == 1, counts) * 10 > List.length(counts) * 7))

    @Test
    def testOutlinesStayInTheArea(): Unit \ Assert =
        let isIn = p -> p#x > -1.0e-9 and p#x < 20.0 + 1.0e-9 and p#y > -1.0e-9 and p#y < 12.0 + 1.0e-9;
        Assert.assertEq(expected = true, seeds() |> List.forAll(seed -> snd(outlines(seed)) |> List.forAll(e -> Vector.forAll(isIn, snd(e)))))

    def neighborsWithSameKind(kinds: List[(Float64, String)], apart: Float64, layout: Scatter.Layout): Int32 =
        let named = Vector.zip(Scatter.spotsOf(layout), Scatter.assignKinds(kinds, apart, layout)) |> Vector.toList;
        let isTooClose = (one, other) -> {
            let (a, ka) = one;
            let (b, kb) = other;
            a#id < b#id and ka == kb and distance(a#at, b#at) < apart
        };
        named |> List.map(one -> List.count(other -> isTooClose(one, other), named)) |> List.sum

    @Test
    def testKeepsTheSameKindApart(): Unit \ Assert =
        let sparse = { sizes = (0.8, 1.0) :: Nil, spacing = 1.0 | area(7) };
        let layout = Scatter.place(everywhere(), sparse);
        let kinds = List.map(k -> (1.0, k), "a" :: "b" :: "c" :: "d" :: "e" :: "f" :: "g" :: "h" :: Nil);
        Assert.assertEq(expected = 0, neighborsWithSameKind(kinds, 2.0, layout))

    @Test
    def testAssignsAKindToEverySpotEvenWhenKindsRunOut(): Unit \ Assert =
        let layout = Scatter.place(everywhere(), area(7));
        Assert.assertEq(expected = Vector.length(Scatter.spotsOf(layout)), Vector.length(Scatter.assignKinds((1.0, "only") :: Nil, 5.0, layout)))

    @Test
    def testHeavierKindsAppearMoreOften(): Unit \ Assert =
        let layout = Scatter.place(everywhere(), area(7));
        let named = Scatter.assignKinds((9.0, "common") :: (1.0, "rare") :: Nil, 0.0, layout);
        Assert.assertEq(expected = true, Vector.count(k -> k == "common", named) > 4 * Vector.count(k -> k == "rare", named))

    @Test
    def testNothingToPlaceIsEmpty(): Unit \ Assert =
        let layout = Scatter.place(everywhere(), { sizes = Nil | area(1) });
        Assert.assertEq(expected = (0, 0), (Vector.length(Scatter.spotsOf(layout)), Vector.length(Scatter.assignKinds((1.0, "a") :: Nil, 1.0, layout))))
}
