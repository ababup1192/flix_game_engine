mod TestPluginBreakable3d {
    use Plugin.Breakable3d

    @Test
    def testOnlyOverloadBreaksInstantly(): Unit \ Assert =
        let s = { limit = 25.0, duration = 0.0 };
        Assert.assertTrue(not Breakable3d.step(s, 25.0, 0.01, 0.0)#broken);
        Assert.assertTrue(Breakable3d.step(s, -25.1, 0.01, 0.0)#broken)

    @Test
    def testOverloadMustContinue(): Unit \ Assert =
        let s = { limit = 4.0, duration = 0.5 };
        let a = Breakable3d.step(s, 8.0, 0.25, 0.0);
        let b = Breakable3d.step(s, 0.0, 0.25, a#elapsed);
        Assert.assertTrue(not a#broken and not b#broken and b#elapsed == 0.0);
        Assert.assertTrue(not Breakable3d.step(s, -8.0, 0.25, b#elapsed)#broken);
        Assert.assertTrue(Breakable3d.step(s, -8.0, 0.25, a#elapsed)#broken)
}
