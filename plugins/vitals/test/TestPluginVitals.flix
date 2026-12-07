// Plugin.Vitals の規則のテスト（ゲームの Mod を引かない。写したての骨組みに足しても緑になる）。
mod TestPluginVitals {

    use Plugin.Vitals
    use fge::Vec2

    def push(): Vec2.Vec2 = { x = 1.0, y = 0.0 }

    def hurtOnce(): (Vitals.Vitals, Bool) = Vitals.hurt(1, push(), 1.0, Vitals.init(3))

    @Test
    def testHurtLowersHp(): Unit \ Assert =
        Assert.assertEq(expected = 2, fst(hurtOnce())#hp)

    @Test
    def testHurtReportsHit(): Unit \ Assert =
        Assert.assertEq(expected = true, snd(hurtOnce()))

    @Test
    def testHurtKeepsTheKnock(): Unit \ Assert =
        Assert.assertEq(expected = push()#x, fst(hurtOnce())#knock#x)

    @Test
    def testHurtWhileInvulnerableChangesNothing(): Unit \ Assert =
        let (v1, _) = hurtOnce();
        Assert.assertEq(expected = (2, false), (fst(Vitals.hurt(1, push(), 1.0, v1))#hp, snd(Vitals.hurt(1, push(), 1.0, v1))))

    @Test
    def testInvulnerabilityEndsWithTime(): Unit \ Assert =
        let (v1, _) = hurtOnce();
        Assert.assertEq(expected = false, Vitals.isInvulnerable(Vitals.tick(1.0, v1)))

    @Test
    def testTickClearsTheKnockWhenInvulnerabilityEnds(): Unit \ Assert =
        let (v1, _) = hurtOnce();
        Assert.assertEq(expected = 0.0, Vitals.tick(1.5, v1)#knock#x)

    @Test
    def testZeroHpIsDead(): Unit \ Assert =
        Assert.assertEq(expected = true, Vitals.isDead(fst(Vitals.hurt(5, push(), 0.0, Vitals.init(3)))))

    @Test
    def testHealStopsAtMax(): Unit \ Assert =
        Assert.assertEq(expected = 3, Vitals.heal(5, Vitals.init(3))#hp)

    @Test
    def testBlinksOnlyWhileInvulnerable(): Unit \ Assert =
        Assert.assertEq(expected = false, Vitals.isBlinking(0.15, Vitals.init(3)))

    @Test
    def testBlinksInTheOddTenthOfASecond(): Unit \ Assert =
        let (v1, _) = hurtOnce();
        Assert.assertEq(expected = true, Vitals.isBlinking(0.15, v1))
}
