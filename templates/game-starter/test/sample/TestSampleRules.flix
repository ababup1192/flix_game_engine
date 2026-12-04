// 見本の主人公の規則のテスト（World の入口から Sample を通す）。期待値は Doc の既定値や絵から導く。
// res・w0 は骨組みのテスト（TestRules）と共用。
mod TestSampleRules {

    use fge::PxSpriteDoc

    def res(): Res.Res = TestRules.res()

    def w0(): World.World = TestRules.w0()

    def heroX(w: World.World): Option[Float64] = World.heroAt(w) |> Option.map(p -> p#x)

    def d(): SampleDoc.Doc = SampleDoc.defaults()

    /// 4×6 マスの絵を 1 体だけ持つ Doc（大きさが絵に追随することを見るため）。
    def spritesOf(): Option[PxSpriteDoc.Doc] =
        PxSpriteDoc.fromJson("{\"version\":1,\"legend\":{\"a\":\"accent\"},\"sprites\":"
            + "{\"hero\":{\"frames\":{\"idle\":[\"aaaa\",\"aaaa\",\"aaaa\","
            + "\"aaaa\",\"aaaa\",\"aaaa\"]}}}}")

    @Test
    def testStepMovesBySpeedFromDoc(): Unit \ Assert =
        // 1 秒右に押し続けると Doc の speed ぶんだけ進む（端に届かない範囲で）。
        let dt = 0.1;
        let w = World.step(res(), { x = 1.0, y = 0.0 }, dt, w0());
        Assert.assertEq(expected = Some(World.width() / 2.0 + SampleDoc.rec(d())#speed * dt), heroX(w))

    @Test
    def testHeroClampedInsideScreen(): Unit \ Assert =
        // 端で止まるのはルール。左上へどれだけ押しても主人公全体が画面内に残る。
        let w = World.step(res(), { x = -1.0, y = -1.0 }, 1000.0, w0());
        let box = World.heroBox(res());
        Assert.assertEq(expected = Some((box#x / 2.0, box#y / 2.0)), World.heroAt(w) |> Option.map(p -> (p#x, p#y)))

    @Test
    def testHeroBoxFollowsTheSprite(): Unit \ Assert =
        // 当たりの大きさは絵から導く（絵を描き替えたら可動域もついてくる）。
        // 縦横は別に測る — 正方形とは限らない。
        let scale = Int32.toFloat64(World.spriteScale());
        Assert.assertEq(expected = Some((4.0 * scale, 6.0 * scale)),
            spritesOf() |> Option.map(sprites -> World.heroBox(Res.withSprites(sprites, res())))
                        |> Option.map(box -> (box#x, box#y)))

    @Test
    def testHeroStaysWhileAskingQuit(): Unit \ Assert =
        // 確認の窓が出ている間は押しても動かない。
        let asked = World.askQuit(w0());
        Assert.assertEq(expected = heroX(asked), heroX(World.step(res(), { x = 1.0, y = 0.0 }, 0.1, asked)))
}
