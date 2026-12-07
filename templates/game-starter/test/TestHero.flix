// 主人公の規則のテスト（World の入口から）。期待値は絵から導く。
// res・w0 は骨組みのテスト（TestRules）と共用。
mod TestHero {

    use fge::PxSpriteDoc

    def res(): Res.Res = TestRules.res()

    def w0(): World.World = TestRules.w0()

    def heroX(w: World.World): Option[Float64] = World.heroAt(w) |> Option.map(p -> p#x)

    /// 4×6 マスの絵を 1 体だけ持つ Doc（大きさが絵に追随することを見るため）。
    def spritesOf(): Option[PxSpriteDoc.Doc] =
        PxSpriteDoc.fromJson("{\"version\":1,\"legend\":{\"a\":\"accent\"},\"sprites\":"
            + "{\"hero\":{\"frames\":{\"idle\":[\"aaaa\",\"aaaa\",\"aaaa\","
            + "\"aaaa\",\"aaaa\",\"aaaa\"]}}}}")

    @Test
    def testStepMovesRightWhenPushedRight(): Unit \ Assert =
        // 右に押すと進む（端に届かない範囲で）。
        let w = World.step(res(), { x = 1.0, y = 0.0 }, 0.1, w0());
        Assert.assertEq(expected = Some(true), heroX(w) |> Option.map(x -> x > World.width() / 2.0))

    @Test
    def testHeroClampedInsideScreen(): Unit \ Assert =
        // 端で止まるのはルール。左上へどれだけ押しても主人公全体が画面内（と地面の上）に残る。
        let w = World.step(res(), { x = -1.0, y = -1.0 }, 1000.0, w0());
        let box = World.heroBox(res());
        Assert.assertEq(expected = Some((box#x / 2.0, World.minCenterY(res(), box))), World.heroAt(w) |> Option.map(p -> (p#x, p#y)))

    @Test
    def testHeroBoxFollowsTheSprite(): Unit \ Assert =
        // 当たりの大きさは絵から導く（絵を描き替えたら可動域もついてくる）。
        // 縦横は別に測る — 正方形とは限らない。
        let scale = Int32.toFloat64(World.spriteScale());
        Assert.assertEq(expected = Some((4.0 * scale, 6.0 * scale)),
            spritesOf() |> Option.map(sprites -> World.heroBox(Res.withSprites(sprites, res())))
                        |> Option.map(box -> (box#x, box#y)))

    @Test
    def testHeroWalksTheDocSpeedInOneSecond(): Unit \ Assert =
        // 速さは Doc（heroSpeed）の値。1 秒押し続けると、その px だけ進む。
        let speed = GameDoc.rec(res()#game)#heroSpeed;
        let moved = World.step(res(), { x = 1.0, y = 0.0 }, 1.0, w0());
        Assert.assertEq(expected = Some(speed), Option.map2((a, b) -> a - b, heroX(moved), heroX(w0())))

    @Test
    def testHeroWalksTheFixtureSpeed(): Unit \ Assert =
        // テストが値を自分で置く（60.0）。出荷した JSON を調整しても落ちない。
        let fixture = { game = GameDoc.Doc.Doc({ heroSpeed = 60.0 | GameDoc.rec(GameDoc.defaults()) }) | res() };
        let moved = World.step(fixture, { x = 1.0, y = 0.0 }, 1.0, w0());
        Assert.assertEq(expected = Some(60.0), Option.map2((a, b) -> a - b, heroX(moved), heroX(w0())))

    @Test
    def testHeroStaysWhileAskingQuit(): Unit \ Assert =
        // 確認の窓が出ている間は押しても動かない。
        let asked = World.askQuit(w0());
        Assert.assertEq(expected = heroX(asked), heroX(World.step(res(), { x = 1.0, y = 0.0 }, 0.1, asked)))
}
