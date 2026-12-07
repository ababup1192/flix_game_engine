// TestContentHash — 中身の 64 bit の鍵（ContentHash）: 同じ並びは同じ鍵・1 つ違えば違う鍵・長さとビットの扱い・16 進の字。
// 形と絵の鍵（Mesh3d・Texture3d）の確かめ（isSameContent）と、鍵の同じ違う中身を取り違えないこと（make hash-collide-check で絞って流す）。

mod TestContentHash {

    def ints(n: Int32): Vector[Int32] = Vector.range(0, n) |> Vector.map(i -> i * 7 + 3)

    @Test
    def testSameIntsGiveSameKey(): Unit \ Assert =
        Assert.assertEq(expected = ContentHash.combineInt32s(ints(19), ContentHash.start()), ContentHash.combineInt32s(ints(19), ContentHash.start()))

    /// 4 つずつ混ぜる所（頭の 16 個）と、残りを 1 つずつ混ぜる所（17 番目から）のどちらの 1 つが違っても、長さが違っても鍵が違う。
    @Test
    def testOneChangedIntChangesKey(): Unit \ Assert =
        let key = (v: Vector[Int32]) -> ContentHash.combineInt32s(v, ContentHash.start());
        let base = key(ints(19));
        Assert.assertEq(expected = (false, false, false),
            (key(Vector.update(5, -1, ints(19))) == base, key(Vector.update(17, -1, ints(19))) == base, key(ints(20)) == base))

    @Test
    def testFloatKeyTellsNegativeZero(): Unit \ Assert =
        let negativeZero = 0.0 * -1.0;
        Assert.assertFalse(ContentHash.combineFloat64s(Vector#{ 0.0 }, ContentHash.start()) == ContentHash.combineFloat64s(Vector#{ negativeZero }, ContentHash.start()))

    @Test
    def testInt16KeyFollowsEveryValue(): Unit \ Assert =
        let key = (v: Vector[Int16]) -> ContentHash.combineInt16s(v, ContentHash.start());
        let base = Vector.range(0, 11) |> Vector.map(i -> Int32.clampToInt16(min = -32768i16, max = 32767i16, i * 300));
        Assert.assertEq(expected = (false, false), (key(Vector.update(2, 1i16, base)) == key(base), key(Vector.update(9, 1i16, base)) == key(base)))

    @Test
    def testStringKeyFollowsText(): Unit \ Assert =
        Assert.assertFalse(ContentHash.combineString("ab", ContentHash.start()) == ContentHash.combineString("ba", ContentHash.start()))

    @Test
    def testHexIsSixteenDigitsWithLeadingZeros(): Unit \ Assert =
        Assert.assertEq(expected = ("0000000000000000", "ffffffffffffffff", "00000000000000ff"),
            (ContentHash.toHex(0i64), ContentHash.toHex(-1i64), ContentHash.toHex(255i64)))

    /// 並びの比べ: 長さ・値・-0.0 と 0.0 を分け、同じ NaN は同じ。
    @Test
    def testSameArraysCompareBits(): Unit \ Assert =
        let negativeZero = 0.0 * -1.0;
        let nan = 0.0 / 0.0;
        Assert.assertEq(expected = (true, false, false, false, true, true),
            (ContentHash.isSameInt32s(ints(9), ints(9)), ContentHash.isSameInt32s(ints(9), ints(10)), ContentHash.isSameInt32s(ints(9), Vector.update(8, 0, ints(9))),
             ContentHash.isSameFloat64s(Vector#{ 0.0 }, Vector#{ negativeZero }), ContentHash.isSameFloat64s(Vector#{ nan }, Vector#{ nan }),
             ContentHash.isSameInt16s(Vector#{ 1i16, 2i16 }, Vector#{ 1i16, 2i16 })))

    // ── 形の中身の確かめ ──

    def tri(side: Float64, color: Color): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(side, 0.0, 0.0) :: Vec3.v3(0.0, side, 0.0) :: Nil, color = color } :: Nil)

    @Test
    def testMeshBuiltTwiceIsSameContent(): Unit \ Assert =
        Assert.assertEq(expected = (true, true),
            (Mesh3d.isSameContent(tri(1.0, Color.rgb(1.0, 0.0, 0.0)), tri(1.0, Color.rgb(1.0, 0.0, 0.0))),
             Mesh3d.contentHash(tri(1.0, Color.rgb(1.0, 0.0, 0.0))) == Mesh3d.contentHash(tri(1.0, Color.rgb(1.0, 0.0, 0.0)))))

    /// 鍵を差し替えて同じ鍵にした 2 つの形も、頂点が違えば違う中身。
    @Test
    def testSameContentKeyWithOtherVerticesIsNotSameContent(): Unit \ Assert =
        let a = Mesh3d.withContentKey("same", tri(1.0, Color.rgb(1.0, 0.0, 0.0)));
        let b = Mesh3d.withContentKey("same", tri(2.0, Color.rgb(0.0, 1.0, 0.0)));
        Assert.assertEq(expected = (true, false), (Mesh3d.contentHash(a) == Mesh3d.contentHash(b), Mesh3d.isSameContent(a, b)))

    @Test
    def testUvChangesMeshContent(): Unit \ Assert =
        let plain = tri(1.0, Color.rgb(1.0, 1.0, 1.0));
        Assert.assertEq(expected = (false, false),
            (Mesh3d.isSameContent(plain, Mesh3d.withBoxUvs(1.0, plain)), Mesh3d.contentSha256(plain) == Mesh3d.contentSha256(Mesh3d.withBoxUvs(1.0, plain))))

    @Test
    def testMeshSha256IsSixtyFourDigits(): Unit \ Assert =
        Assert.assertEq(expected = 64, String.length(Mesh3d.contentSha256(tri(1.0, Color.rgb(1.0, 1.0, 1.0)))))

    // ── uv つきの形のタンジェントの比べ ──

    def uvTri(): Mesh3d.Mesh3d =
        match Mesh3d.withUvs(Vector#{ 0.0, 0.0, 1.0, 0.0, 0.0, 1.0 }, tri(1.0, Color.rgb(1.0, 1.0, 1.0))) {
            case Ok(m)  => m
            case Err(_) => tri(1.0, Color.rgb(1.0, 1.0, 1.0))
        }

    def givenTangents(x: Float64, m: Mesh3d.Mesh3d): Mesh3d.Mesh3d =
        match Mesh3d.withTangents(Vector#{ x, 0.0, 0.0, 1.0, x, 0.0, 0.0, 1.0, x, 0.0, 0.0, 1.0 }, m) {
            case Ok(t)  => t
            case Err(_) => m
        }

    @Test
    def testDerivedTangentsBuiltTwiceAreSameContent(): Unit \ Assert =
        Assert.assertTrue(Mesh3d.isSameContent(uvTri(), uvTri()))

    /// 同じ uv でタンジェントだけ違う 2 つは違う中身（描く法線マップの向きが変わる）。
    @Test
    def testGivenTangentsThatDifferAreNotSameContent(): Unit \ Assert =
        Assert.assertFalse(Mesh3d.isSameContent(givenTangents(1.0, uvTri()), givenTangents(-1.0, uvTri())))

    @Test
    def testGivenTangentsThatMatchAreSameContent(): Unit \ Assert =
        Assert.assertTrue(Mesh3d.isSameContent(givenTangents(1.0, uvTri()), givenTangents(1.0, uvTri())))

    /// 求めた値と渡した値は、値が同じなら同じ中身・違えば違う中身。
    @Test
    def testDerivedAndGivenTangentsCompareByValue(): Unit \ Assert =
        let derived = Option.getWithDefault(Vector.empty(), Mesh3d.tangents(uvTri()));
        let same = match Mesh3d.withTangents(derived, uvTri()) {
            case Ok(t)  => t
            case Err(_) => uvTri()
        };
        Assert.assertEq(expected = (true, false), (Mesh3d.isSameContent(uvTri(), same), Mesh3d.isSameContent(uvTri(), givenTangents(-1.0, uvTri()))))

    /// 求めた同士の比べはタンジェントを求めない: 番号が範囲の外の形（求めると例外）でも例外なしで比べられる。
    @Test
    def testDerivedTangentsAreNotComputedByComparison(): Unit \ Assert =
        let broken = () -> Mesh3d.Internal.fromTrusted({
            positions = Vector#{ 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0 }, normals = Vector#{ 0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0 },
            colors = Vector#{ 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0 }, indices = Vector#{ 0, 1, 99 }, skin = None,
            uvs = Some(Vector#{ 0.0, 0.0, 1.0, 0.0, 0.0, 1.0 }), tangents = None, uvs2 = None,
            low = Vec3.zero(), high = Vec3.zero(), maxJoint = None });
        Assert.assertTrue(Mesh3d.isSameContent(broken(), broken()))
}
