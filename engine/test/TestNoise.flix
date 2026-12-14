// Noise・Dither（PC とブラウザで同じ値になる 2D の画素の道具）

/// hash2 の値の表。期待値は PCG の式を別の言語（Python の整数）で書き直して出した物で、実装から写していない。
/// ブラウザ（wasm）の頁も同じ表を console へ出して照らす。
@Test
def testNoiseHash2MatchesTable(): Unit \ Assert =
    let actual = (Noise.hash2(0, 0, 0) :: Noise.hash2(1, 0, 0) :: Noise.hash2(0, 1, 0) :: Noise.hash2(5, 7, 3) :: Noise.hash2(-3, 4, 9)
        :: Noise.hash2(100, -200, 12345) :: Noise.hash2(2147483647, -2147483648, -1) :: Nil);
    Assert.assertEq(expected = 2145236065 :: -880059546 :: -919170025 :: -156614267 :: 1457577441 :: 1992665199 :: 364750458 :: Nil, actual)

/// value の値の表（符号つきの座標・格子の上でない点）。float の四則だけなので、別の言語の同じ式とビットまで一致する。
@Test
def testNoiseValueMatchesTable(): Unit \ Assert =
    let actual = (Noise.value(0.5, 0.5, 0) :: Noise.value(1.25, 3.75, 7) :: Noise.value(-2.3, 5.1, 7)
        :: Noise.value(10.5, -4.5, 42) :: Noise.value(0.3, 0.9, 1) :: Nil);
    Assert.assertEq(expected = 0.7223209887742996 :: 0.7610467377817258 :: 0.18075871279144273 :: 0.5880506783723831 :: 0.8049869345607757 :: Nil, actual)

/// fbm の値の表（枚数 2・3・4）。
@Test
def testNoiseFbmMatchesTable(): Unit \ Assert =
    let actual = (Noise.fbm(0.5, 0.5, 3, 0) :: Noise.fbm(1.25, 3.75, 4, 7) :: Noise.fbm(-2.3, 5.1, 2, 7) :: Nil);
    Assert.assertEq(expected = 0.6384603296007428 :: 0.6409413856143753 :: 0.16255316367212921 :: Nil, actual)

/// worley の値の表。
@Test
def testNoiseWorleyMatchesTable(): Unit \ Assert =
    let actual = (Noise.worley(0.5, 0.5, 0) :: Noise.worley(1.25, 3.75, 7) :: Noise.worley(-2.3, 5.1, 7)
        :: Noise.worley(10.5, -4.5, 42) :: Nil);
    Assert.assertEq(expected = 0.024274149861413956 :: 0.7267865772568329 :: 0.608729131896754 :: 0.2671061288687466 :: Nil, actual)

/// 整数の格子点の上の value は、その点の hash2Unit そのもの（補間が格子点でずれない）。
@Test
def testNoiseValueEqualsHashOnLattice(): Unit \ Assert =
    Assert.assertEq(expected = Noise.hash2Unit(3, -2, 5), Noise.value(3.0, -2.0, 5))

/// 0.37 刻みの点 i で、value・fbm・worley がどれも 0..1 に収まるか。
def isInUnitRangeAt(i: Int32): Bool =
    let x = Int32.toFloat64(Int32.remainder(i, 30) - 15) * 0.37;
    let y = Int32.toFloat64(i / 30 - 15) * 0.37;
    let inUnit = v -> v >= 0.0 and v <= 1.0;
    inUnit(Noise.value(x, y, 1)) and inUnit(Noise.fbm(x, y, 5, 1)) and inUnit(Noise.worley(x, y, 1))

/// 0.37 刻みの 900 点で、value・fbm・worley はどれも 0..1 に収まる。
@Test
def testNoiseStaysInUnitRange(): Unit \ Assert =
    Assert.assertTrue(List.range(0, 900) |> List.forAll(isInUnitRangeAt))

/// 4 つの画素ずつの bayer4 は 4 画素周期で、負の座標も正の側の同じ位置と同じ値になる（bayer4(-1, -1) = bayer4(3, 3)）。
@Test
def testDitherBayer4WrapsNegativeCoordinates(): Unit \ Assert =
    let negative = (Dither.bayer4(-1, -1) :: Dither.bayer4(-4, 0) :: Dither.bayer4(-3, -2) :: Dither.bayer4(5, -7) :: Nil);
    let positive = (Dither.bayer4(3, 3) :: Dither.bayer4(0, 0) :: Dither.bayer4(1, 2) :: Dither.bayer4(1, 1) :: Nil);
    Assert.assertEq(expected = positive, negative)

/// bayer8 も同じに 8 画素周期で、負の座標が正の側と合う。
@Test
def testDitherBayer8WrapsNegativeCoordinates(): Unit \ Assert =
    let negative = (Dither.bayer8(-1, -1) :: Dither.bayer8(-8, 3) :: Dither.bayer8(-5, -6) :: Nil);
    let positive = (Dither.bayer8(7, 7) :: Dither.bayer8(0, 3) :: Dither.bayer8(3, 2) :: Nil);
    Assert.assertEq(expected = positive, negative)

/// bayer4Table は PS1 向けの表と同じ並び（Scene3d.Psx が持っていた 16 個）。
@Test
def testDitherBayer4TableKeepsOrder(): Unit \ Assert =
    Assert.assertEq(expected = 0 :: 8 :: 2 :: 10 :: 12 :: 4 :: 14 :: 6 :: 3 :: 11 :: 1 :: 9 :: 15 :: 7 :: 13 :: 5 :: Nil, Dither.Internal.bayer4Table())

/// bayer8 の 8×8 は 0〜63 のしきい値が 1 回ずつ（(値 + 0.5) ÷ 64 を昇順に並べると 64 個の等間隔になる）。
@Test
def testDitherBayer8UsesEveryLevelOnce(): Unit \ Assert =
    let actual = List.range(0, 64) |> List.map(i -> Dither.bayer8(Int32.remainder(i, 8), i / 8)) |> Sort.sortStable;
    Assert.assertEq(expected = List.range(0, 64) |> List.map(i -> (Int32.toFloat64(i) + 0.5) / 64.0), actual)

/// toLevels: 平らな 0.5 を 2 段へ丸めると、4×4 の半分が 1 になる。両端の値は模様にならない。
@Test
def testDitherToLevelsSplitsMidValue(): Unit \ Assert =
    let ones = List.range(0, 16) |> List.map(i -> Dither.toLevels(0.5, 2, Dither.BayerSize.Bayer4, Int32.remainder(i, 4), i / 4)) |> List.sum;
    let ends = (Dither.toLevels(0.0, 4, Dither.BayerSize.Bayer4, 2, 3) :: Dither.toLevels(1.0, 4, Dither.BayerSize.Bayer4, 2, 3) :: Dither.toLevels(-3.0, 4, Dither.BayerSize.Bayer4, 0, 0) :: Dither.toLevels(7.0, 4, Dither.BayerSize.Bayer4, 1, 1) :: Nil);
    Assert.assertEq(expected = (8, 0 :: 3 :: 0 :: 3 :: Nil), (ones, ends))

/// toLevels: 段が 2 未満なら 0。
@Test
def testDitherToLevelsBelowTwoIsZero(): Unit \ Assert =
    Assert.assertEq(expected = 0, Dither.toLevels(0.9, 1, Dither.BayerSize.Bayer4, 0, 0))

def opaque(r: Int32, g: Int32, b: Int32): Int32 =
    Int32.bitwiseOr(Int32.leftShift(255, 24), Int32.bitwiseOr(Int32.leftShift(r, 16), Int32.bitwiseOr(Int32.leftShift(g, 8), b)))

/// nearest: 一番近い色・同じ近さなら先・空の palette は元の色。
@Test
def testDitherNearestPicksClosest(): Unit \ Assert =
    let palette = Vector#{opaque(0, 0, 0), opaque(255, 0, 0), opaque(255, 255, 255)};
    let tied = Vector#{opaque(0, 0, 0), opaque(0, 0, 2)};
    let picked = (Dither.nearest(palette, opaque(32, 0, 0)) :: Dither.nearest(palette, opaque(224, 48, 48)) :: Dither.nearest(palette, opaque(240, 240, 240))
        :: Dither.nearest(tied, opaque(0, 0, 1)) :: Dither.nearest(Vector#{}, opaque(18, 52, 86)) :: Nil);
    Assert.assertEq(expected = opaque(0, 0, 0) :: opaque(255, 0, 0) :: opaque(255, 255, 255) :: opaque(0, 0, 0) :: opaque(18, 52, 86) :: Nil, picked)

/// toLevels（8×8）: 平らな 0.5 を 2 段へ丸めると、8×8 の半分（32 画素）が 1 になる。
@Test
def testDitherToLevelsEightByEightSplitsMidValue(): Unit \ Assert =
    Assert.assertEq(expected = 32, List.range(0, 64) |> List.map(i -> Dither.toLevels(0.5, 2, Dither.BayerSize.Bayer8, Int32.remainder(i, 8), i / 8)) |> List.sum)

/// fbmTile / valueTile: 周期の両端（x と x + period）が同じ値で、負の座標も同じ周期で巡る。
@Test
def testNoiseTileWrapsAtPeriod(): Unit \ Assert =
    let p = { x = 4, y = 3 };
    let pts = List.range(0, 12) |> List.map(i -> (Int32.toFloat64(i) * 0.375 - 1.5, Int32.toFloat64(i) * 0.25 - 1.0));
    let at = (x, y) -> Noise.fbmTile(x, y, 4, p, 7);
    let base = pts |> List.map(t -> at(fst(t), snd(t)));
    let sameX = pts |> List.map(t -> at(fst(t) + 4.0, snd(t)));
    let sameY = pts |> List.map(t -> at(fst(t), snd(t) - 3.0));
    let negative = pts |> List.map(t -> at(fst(t) - 8.0, snd(t) + 6.0));
    Assert.assertEq(expected = base, sameX);
    Assert.assertEq(expected = base, sameY);
    Assert.assertEq(expected = base, negative);
    Assert.assertEq(expected = Noise.valueTile(0.25, 0.5, p, 3), Noise.valueTile(-3.75, 0.5, p, 3))

/// fbmTile / valueTile: 周期の中（0 以上 period 未満）では周期が十分大きければ fbm・value と同じ値。
@Test
def testNoiseTileMatchesPlainInsidePeriod(): Unit \ Assert =
    let big = { x = 1024, y = 1024 };
    let pts = (0.5, 0.5) :: (1.25, 3.75) :: (10.5, 4.5) :: (100.3, 200.9) :: Nil;
    let tile = pts |> List.map(t -> Noise.fbmTile(fst(t), snd(t), 3, big, 7));
    let plain = pts |> List.map(t -> Noise.fbm(fst(t), snd(t), 3, 7));
    let tileValue = pts |> List.map(t -> Noise.valueTile(fst(t), snd(t), big, 9));
    let plainValue = pts |> List.map(t -> Noise.value(fst(t), snd(t), 9));
    Assert.assertEq(expected = plain, tile);
    Assert.assertEq(expected = plainValue, tileValue)

/// fbmTile: 周期の中では位置で値が変わる（全部が同じ値に潰れていない）。
@Test
def testNoiseTileVariesInsidePeriod(): Unit \ Assert =
    let p = { x = 4, y = 4 };
    let values = List.range(0, 8) |> List.map(i -> Noise.fbmTile(Int32.toFloat64(i) * 0.5 + 0.25, 0.25, 2, p, 1));
    Assert.assertTrue(List.length(List.distinct(values)) > 4)

/// 点 i（0..399）の座標。負・格子の上（16 分の 1 刻み）・大きい座標（i >= 300 は 1000 倍）を含む。
def sweepX(i: Int32): Float64 =
    let base = Int32.toFloat64(Int32.remainder(i * 7919, 4001) - 2000) / 16.0;
    if (i >= 300) base * 1000.0 else base

def sweepY(i: Int32): Float64 =
    let base = Int32.toFloat64(Int32.remainder(i * 104729, 3001) - 1500) / 16.0;
    if (i >= 300) base * 1000.0 else base

/// 値（0..1）を 2^60 倍して整数にし（2 の冪の倍なので誤差なし）、400 点ぶんを 1 つの Int64 に畳む。1 ビットの違いで変わる。
def sweepDigest(f: Int32 -> Float64): Int64 =
    List.foldLeft((acc, i) -> acc * 1000003i64 + Float64.truncateToInt64(f(i) * 1152921504606846976.0), 7i64, List.range(0, 400))

/// 以下の 6 本の期待値は、手で展開する前の実装の出力（400 点の 2^60 倍の整数の畳み込み）。
@Test
def testNoiseValueSweepDigest(): Unit \ Assert =
    Assert.assertEq(expected = 2090477472038033607i64, sweepDigest(i -> Noise.value(sweepX(i), sweepY(i), i)))

@Test
def testNoiseFbmSweepDigest(): Unit \ Assert =
    Assert.assertEq(expected = 2582647090467015495i64, sweepDigest(i -> Noise.fbm(sweepX(i), sweepY(i), 1 + Int32.remainder(i, 5), i)))

@Test
def testNoiseValueTileSweepDigest(): Unit \ Assert =
    Assert.assertEq(expected = 3909564965595912391i64, sweepDigest(i -> Noise.valueTile(sweepX(i), sweepY(i), { x = 1 + Int32.remainder(i, 7), y = 1 + Int32.remainder(i, 5) }, i)))

@Test
def testNoiseFbmTileSweepDigest(): Unit \ Assert =
    Assert.assertEq(expected = 3215361722424748567i64, sweepDigest(i -> Noise.fbmTile(sweepX(i), sweepY(i), 1 + Int32.remainder(i, 4), { x = 1 + Int32.remainder(i, 7), y = 1 + Int32.remainder(i, 5) }, i)))

@Test
def testNoiseWorleySweepDigest(): Unit \ Assert =
    Assert.assertEq(expected = -5678163252595678009i64, sweepDigest(i -> Noise.worley(sweepX(i), sweepY(i), i)))

/// buildField の場の画素と、同じ座標を 1 点版へ渡した値が一致しない画素の数。
def fieldMismatches(kind: Noise.FieldKind, one: (Float64, Float64) -> Float64, w: Int32, h: Int32, fx: Int32 -> Float64, fy: Int32 -> Float64): Int32 =
    region rc {
        let xs = Array.init(rc, fx, w);
        let ys = Array.init(rc, fy, h);
        let field = Noise.buildField(rc, kind, xs, ys, 7);
        fieldBad(field, one, fx, fy, w, 0, 0)
    }

def fieldBad[r: Region](field: Array[Float64, r], one: (Float64, Float64) -> Float64, fx: Int32 -> Float64, fy: Int32 -> Float64, w: Int32, k: Int32, bad: Int32): Int32 \ Read[r] =
    if (k >= Array.length(field)) bad
    else {
        let same = Array.get(k, field) == one(fx(Int32.remainder(k, w)), fy(k / w));
        fieldBad(field, one, fx, fy, w, k + 1, if (same) bad else bad + 1)
    }

/// 座標の並びの型（昇順でない・細かい・格子の上・格子より粗い・1 行だけ・1 列だけ）を表にして、種類ごとに全部の不一致を足す。
def fieldMismatchesAll(kind: Noise.FieldKind, one: (Float64, Float64) -> Float64): Int32 =
    fieldMismatches(kind, one, 20, 20, i -> sweepX(i * 13), i -> sweepY(i * 13))
        + fieldMismatches(kind, one, 60, 45, i -> Int32.toFloat64(i) * 0.05 - 2.0, i -> Int32.toFloat64(i) * 0.05 - 1.5)
        + fieldMismatches(kind, one, 15, 13, i -> Int32.toFloat64(i) * 3.3 - 20.0, i -> Int32.toFloat64(i) * 3.3 - 17.0)
        + fieldMismatches(kind, one, 41, 33, i -> Int32.toFloat64(i - 10) / 4.0, i -> Int32.toFloat64(i - 8) / 4.0)
        + fieldMismatches(kind, one, 23, 1, i -> Int32.toFloat64(i) * 0.37 - 3.0, _ -> 0.5)
        + fieldMismatches(kind, one, 1, 17, _ -> -0.25, i -> Int32.toFloat64(i) * 0.37 - 3.0)

@Test
def testNoiseBuildFieldValueMatchesPoints(): Unit \ Assert =
    Assert.assertEq(expected = 0, fieldMismatchesAll(Noise.FieldKind.Value, (x, y) -> Noise.value(x, y, 7)))

@Test
def testNoiseBuildFieldFbmMatchesPoints(): Unit \ Assert =
    Assert.assertEq(expected = 0, fieldMismatchesAll(Noise.FieldKind.Fbm(3), (x, y) -> Noise.fbm(x, y, 3, 7)))

@Test
def testNoiseBuildFieldFbmSingleOctaveMatchesPoints(): Unit \ Assert =
    Assert.assertEq(expected = 0, fieldMismatchesAll(Noise.FieldKind.Fbm(1), (x, y) -> Noise.fbm(x, y, 1, 7)))

@Test
def testNoiseBuildFieldFbmFiveOctavesMatchesPoints(): Unit \ Assert =
    Assert.assertEq(expected = 0, fieldMismatchesAll(Noise.FieldKind.Fbm(5), (x, y) -> Noise.fbm(x, y, 5, 7)))

@Test
def testNoiseBuildFieldWorleyMatchesPoints(): Unit \ Assert =
    Assert.assertEq(expected = 0, fieldMismatchesAll(Noise.FieldKind.Worley, (x, y) -> Noise.worley(x, y, 7)))

/// 周期 3 本（小さい・1・縦横で違う）の ValueTile。負の座標・周期の境・周期 1 を含む。
@Test
def testNoiseBuildFieldValueTileMatchesPoints(): Unit \ Assert =
    Assert.assertEq(expected = 0, fieldMismatchesAll(Noise.FieldKind.ValueTile({ x = 4, y = 3 }), (x, y) -> Noise.valueTile(x, y, { x = 4, y = 3 }, 7))
        + fieldMismatchesAll(Noise.FieldKind.ValueTile({ x = 1, y = 1 }), (x, y) -> Noise.valueTile(x, y, { x = 1, y = 1 }, 7))
        + fieldMismatchesAll(Noise.FieldKind.ValueTile({ x = 7, y = 2 }), (x, y) -> Noise.valueTile(x, y, { x = 7, y = 2 }, 7)))

/// 周期が 0 と負の時は 1（1 点版と同じ）。
@Test
def testNoiseBuildFieldValueTileNonPositivePeriodMatchesPoints(): Unit \ Assert =
    Assert.assertEq(expected = 0, fieldMismatchesAll(Noise.FieldKind.ValueTile({ x = 0, y = -3 }), (x, y) -> Noise.valueTile(x, y, { x = 0, y = -3 }, 7)))

@Test
def testNoiseBuildFieldFbmTileMatchesPoints(): Unit \ Assert =
    Assert.assertEq(expected = 0, fieldMismatchesAll(Noise.FieldKind.FbmTile(3, { x = 4, y = 3 }), (x, y) -> Noise.fbmTile(x, y, 3, { x = 4, y = 3 }, 7))
        + fieldMismatchesAll(Noise.FieldKind.FbmTile(5, { x = 3, y = 5 }), (x, y) -> Noise.fbmTile(x, y, 5, { x = 3, y = 5 }, 7)))

/// octaves が 0 と負・周期が 1 の FbmTile。
@Test
def testNoiseBuildFieldFbmTileDegenerateMatchesPoints(): Unit \ Assert =
    Assert.assertEq(expected = 0, fieldMismatchesAll(Noise.FieldKind.FbmTile(0, { x = 4, y = 3 }), (x, y) -> Noise.fbmTile(x, y, 0, { x = 4, y = 3 }, 7))
        + fieldMismatchesAll(Noise.FieldKind.FbmTile(-1, { x = 1, y = 1 }), (x, y) -> Noise.fbmTile(x, y, -1, { x = 1, y = 1 }, 7)))

/// 座標が昇順で 1 つずつセルを越える（step 1・負から正）並びと、セルを飛ぶ並び（step 2.5・逆順）。
@Test
def testNoiseBuildFieldWorleyCellStepsMatchPoints(): Unit \ Assert =
    Assert.assertEq(expected = 0, fieldMismatches(Noise.FieldKind.Worley, (x, y) -> Noise.worley(x, y, 7), 30, 25, i -> Int32.toFloat64(i) - 12.5, i -> Int32.toFloat64(i) - 9.5)
        + fieldMismatches(Noise.FieldKind.Worley, (x, y) -> Noise.worley(x, y, 7), 20, 20, i -> 40.0 - Int32.toFloat64(i) * 2.5, i -> 30.0 - Int32.toFloat64(i) * 2.5))

/// octaves が 0 と負の時は 1 枚（1 点版と同じ）。
@Test
def testNoiseBuildFieldFbmZeroAndNegativeOctavesMatchPoints(): Unit \ Assert =
    Assert.assertEq(expected = 0, fieldMismatchesAll(Noise.FieldKind.Fbm(0), (x, y) -> Noise.fbm(x, y, 0, 7)) + fieldMismatchesAll(Noise.FieldKind.Fbm(-2), (x, y) -> Noise.fbm(x, y, -2, 7)))

/// width か height が 0 なら空の配列。
@Test
def testNoiseBuildFieldEmptyAxisIsEmpty(): Unit \ Assert =
    let lengths = region rc {
        let none = Array.init(rc, _ -> 0.0, 0);
        let some = Array.init(rc, _ -> 0.0, 5);
        (Array.length(Noise.buildField(rc, Noise.FieldKind.Value, none, some, 1)), Array.length(Noise.buildField(rc, Noise.FieldKind.Value, some, none, 1)))
    };
    Assert.assertEq(expected = (0, 0), lengths)

@Test
def testNoiseHash2UnitSweepDigest(): Unit \ Assert =
    Assert.assertEq(expected = 8869329638485268679i64, sweepDigest(i -> Noise.hash2Unit(i * 31 - 5000, 7 * i - 900, i)))

/// hash2 の 2,000 点（負の座標・大きい座標・seed が負を含む）を 1 つの Int64 へ畳んだ値。期待値は PCG の式を Python の整数で書き直して出した物。
@Test
def testNoiseHash2WideSweepDigest(): Unit \ Assert =
    let digest = List.foldLeft((acc, i) -> acc * 1000003i64 + Int32.toInt64(Noise.hash2(i * 7919 - 300000, 104729 * i - 70000000, i * i - 1000)), 7i64, List.range(0, 2000));
    Assert.assertEq(expected = 3245847177447272490i64, digest)
