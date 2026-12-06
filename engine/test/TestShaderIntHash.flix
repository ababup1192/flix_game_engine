// シェーダーのノイズの hash が整数 hash（Noise.hash2Unit）と同じ値を返すかの期待値の表。
// 期待値は今の出力の貼り付けではなく Noise.hash2Unit から導く（GPU の WGSL・GLSL も同じ値を出す前提の表）。
// 格子点の上で評価するので、補間の重みは 0 になり hash の値がそのまま出る。

/// 表の点（格子 x・格子 y・seed）。負の格子・2^20 付近・seed が負・大きい seed を含む。
def intHashPoints(): List[(Int32, Int32, Int32)] =
    (0, 0, 0) :: (1, 0, 0) :: (0, 1, 0) :: (3, 5, 7) :: (-1, -1, 0) :: (-3, -5, 7) :: (-17, 40, 123) ::
    (1048575, 1048576, 5) :: (-1048576, -1048577, 5) :: (2, 2, -1) :: (2, 2, -2147483647) ::
    (9, -9, 2147483647) :: (100, 200, 1000003) :: (-2, 7, -90) :: (31, 31, 64) :: (5, 5, 6) :: Nil

def evalAtCell(field: ShaderDoc.Field, cx: Int32, cy: Int32): Float64 =
    ShaderEval.evalField(field, { x = Int32.toFloat64(cx) + 0.5, y = Int32.toFloat64(cy) + 0.5 }, 0.0)

def evalAtLattice(field: ShaderDoc.Field, cx: Int32, cy: Int32): Float64 =
    ShaderEval.evalField(field, { x = Int32.toFloat64(cx), y = Int32.toFloat64(cy) }, 0.0)

def closeTo(a: Float64, b: Float64): Bool = Float64.abs(a - b) < 0.000000001

def allClose(pairs: List[(Float64, Float64)]): Bool =
    List.forAll(match (a, b) -> closeTo(a, b), pairs)

/// Hash1 はセル (floor(uv*scale)) の Noise.hash2Unit そのもの。
@Test
def testHash1EqualsHash2Unit(): Unit \ Assert =
    let pairs = List.map(match (cx, cy, s) ->
        (evalAtCell(ShaderDoc.Field.Hash1({ scale = 1.0, seed = s, bucket = None }), cx, cy), Noise.hash2Unit(cx, cy, s)),
        intHashPoints());
    Assert.assertEq(expected = true, allClose(pairs))

/// Hash2 の U 成分は seed のまま・V 成分は seed ^ 0x5bd1e995 の hash2Unit。
@Test
def testHash2ComponentsUseSeparateSeeds(): Unit \ Assert =
    let pairs = List.flatMap(match (cx, cy, s) ->
        (evalAtCell(ShaderDoc.Field.Hash2({ scale = 1.0, seed = s, comp = ShaderDoc.Axis.U, bucket = None }), cx, cy), Noise.hash2Unit(cx, cy, s)) ::
        (evalAtCell(ShaderDoc.Field.Hash2({ scale = 1.0, seed = s, comp = ShaderDoc.Axis.V, bucket = None }), cx, cy),
         Noise.hash2Unit(cx, cy, Int32.bitwiseXor(s, 0x5bd1e995))) :: Nil,
        intHashPoints());
    Assert.assertEq(expected = true, allClose(pairs))

/// bucket は floor して整数にして足す: 整数の bucket は格子をその分ずらし、0.5 は 0 と同じ。
@Test
def testHashBucketIsFlooredIntoCell(): Unit \ Assert =
    let withB = (b: Float64) -> ShaderDoc.Field.Hash1({ scale = 1.0, seed = 5, bucket = Some(ShaderDoc.Field.Const(b)) });
    let shifted = evalAtCell(withB(3.0), -4, 2);
    let half = evalAtCell(withB(0.5), -4, 2);
    let negative = evalAtCell(withB(-0.5), -4, 2);
    Assert.assertEq(expected = true,
        allClose((shifted, Noise.hash2Unit(-1, 5, 5)) :: (half, Noise.hash2Unit(-4, 2, 5)) :: (negative, Noise.hash2Unit(-5, 1, 5)) :: Nil))

def fbmPair(cx: Int32, cy: Int32, s: Int32): (Float64, Float64) =
    let got = evalAtLattice(ShaderDoc.Field.Fbm({ octaves = 3, scale = 1.0, seed = s }), cx, cy);
    let want = 0.5 * Noise.hash2Unit(cx, cy, s)
             + 0.25 * Noise.hash2Unit(cx * 2, cy * 2, s + 13)
             + 0.125 * Noise.hash2Unit(cx * 4, cy * 4, s + 26);
    (got, want)

/// fbm の i 枚目は seed + i*13 の格子（座標は 2^i 倍）。重みは 1/2・1/4・1/8。
@Test
def testFbmUsesSeedPlusOctaveTimes13(): Unit \ Assert =
    let pairs = List.map(match (cx, cy, s) -> fbmPair(cx, cy, s), intHashPoints());
    Assert.assertEq(expected = true, allClose(pairs))

/// fbmTile は負の格子でも floor の剰余で折り返す（-3 mod 4 = 1・-5 mod 4 = 3。2 枚目は period 8 で -6 mod 8 = 2・-10 mod 8 = 6）。
@Test
def testFbmTileWrapsNegativeLatticeByFloorMod(): Unit \ Assert =
    let field = ShaderDoc.Field.FbmTile({ octaves = 2, scale = 1.0, period = { x = 4.0, y = 4.0 }, seed = 7 });
    let got = evalAtLattice(field, -3, -5);
    let want = 0.5 * Noise.hash2Unit(1, 3, 7) + 0.25 * Noise.hash2Unit(2, 6, 20);
    Assert.assertEq(expected = true, closeTo(got, want))

/// fbmTile の整数でない period は floor・1 未満は 1 になる。
@Test
def testFbmTilePeriodIsFlooredAndAtLeastOne(): Unit \ Assert =
    let tile = (px: Float64) -> ShaderDoc.Field.FbmTile({ octaves = 2, scale = 1.0, period = { x = px, y = px }, seed = 7 });
    let at = (px: Float64) -> ShaderEval.evalField(tile(px), { x = -2.25, y = 5.6 }, 0.0);
    Assert.assertEq(expected = (at(4.0), at(1.0), at(1.0)), (at(4.7), at(0.0), at(0.4)))

/// Warp の y 方向のずれは seed + 91 の fbm（of = Uv V・amount = 1・octaves 3）。
@Test
def testWarpUsesSeedPlus91(): Unit \ Assert =
    let warp = ShaderDoc.Field.Warp({ amount = 1.0, scale = 1.0, seed = 5, of = ShaderDoc.Field.Uv({ axis = ShaderDoc.Axis.V }) });
    let plus91 = ShaderDoc.Field.Fbm({ octaves = 3, scale = 1.0, seed = 96 });
    let got = evalAtLattice(warp, -3, 4);
    let want = 4.0 + evalAtLattice(plus91, -3, 4) - 0.5;
    Assert.assertEq(expected = true, closeTo(got, want))

def worleyDist(gx: Int32, gy: Int32, px: Float64, py: Float64): Float64 =
    let ox = Int32.toFloat64(gx) + Noise.hash2Unit(gx, gy, 7) - px;
    let oy = Int32.toFloat64(gy) + Noise.hash2Unit(gx, gy, Int32.bitwiseXor(7, 0x5bd1e995)) - py;
    Num.sqrt(ox * ox + oy * oy)

/// Worley の点は x が seed・y が seed ^ 0x5bd1e995 の hash2Unit（隣 9 セルの最近点までの距離）。
@Test
def testWorleyF1UsesIntHashPoints(): Unit \ Assert =
    let field = ShaderDoc.Field.Worley({ scale = 1.0, seed = 7, out = ShaderDoc.WorleyOut.F1 });
    let px = -2.3;
    let py = 4.6;
    let cx = -3;
    let cy = 4;
    let cells = List.flatMap(dx -> List.map(dy -> worleyDist(cx + dx, cy + dy, px, py), -1 :: 0 :: 1 :: Nil), -1 :: 0 :: 1 :: Nil);
    let want = List.foldLeft(Float64.min, 8.0, cells);
    Assert.assertEq(expected = true, closeTo(ShaderEval.evalField(field, { x = px, y = py }, 0.0), want))

/// Glints（density 1・セルの中心）は max(0, sin(t*rate + 2π * hash2Unit(セル, seed + 7)))。
@Test
def testGlintsPhaseUsesSeedPlus7(): Unit \ Assert =
    let field = ShaderDoc.Field.Glints({ scale = 1.0, rate = 1.0, density = 1.0, seed = 11 });
    let want = (cx: Int32, cy: Int32) -> Float64.max(0.0, Num.sin(Noise.hash2Unit(cx, cy, 18) * 6.2831853));
    let pairs = List.map(match (cx, cy) -> (evalAtCell(field, cx, cy), want(cx, cy)),
                         (0, 0) :: (-3, 5) :: (-7, -2) :: (12, -9) :: (4, 4) :: Nil);
    Assert.assertEq(expected = true, allClose(pairs))

def sparklePoint(cx: Int32, cy: Int32, seed: Int32): Float64 =
    let hx = Noise.hash2Unit(cx, cy, seed);
    let hy = Noise.hash2Unit(cx, cy, Int32.bitwiseXor(seed, 0x5bd1e995));
    let d = Float64.abs(0.5 - (0.15 + 0.7 * hx)) + Float64.abs(0.5 - (0.15 + 0.7 * hy));
    let k = Float64.min(1.0, Float64.max(0.0, (d - 0.04) / 0.22));
    1.0 - k * k * (3.0 - 2.0 * k)

/// Sparkle の位相は seed + 3・位置は seed + 11（y は seed + 11 の ^ 0x5bd1e995）。
/// 位相がちょうど π/2 になる時刻を選ぶと明滅の強さが 1 になり、残りは点の近さだけになる。cyc = 1 の時はセルが 1 つ斜めへずれる。
@Test
def testSparkleUsesSeedPlus3AndPlus11(): Unit \ Assert =
    let field = ShaderDoc.Field.Sparkle({ scale = 1.0, rate = 1.0, density = 1.0, seed = 20 });
    let sampleAt = (cx: Int32, cy: Int32, turns: Float64) ->
        ShaderEval.evalField(field, { x = Int32.toFloat64(cx) + 0.5, y = Int32.toFloat64(cy) + 0.5 },
                             turns * 6.2831853 + 1.5707963267948966 - Noise.hash2Unit(cx, cy, 23) * 6.2831853);
    let pairs = (sampleAt(-3, 5, 0.0), sparklePoint(-3, 5, 31)) :: (sampleAt(6, -2, 0.0), sparklePoint(6, -2, 31)) ::
                (sampleAt(-3, 5, 1.0), sparklePoint(-2, 6, 31)) :: (sampleAt(0, 0, 1.0), sparklePoint(1, 1, 31)) :: Nil;
    Assert.assertEq(expected = true, List.forAll(match (a, b) -> Float64.abs(a - b) < 0.0000001, pairs))
