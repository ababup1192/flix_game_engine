// AudioBlend の境界ケース（空・単層・非昇順・重複 center・等電力クロスフェード・全層 volume=0 維持）テスト。
mod TestAudioBlend {

    def layer(name: String, center: Float64): AudioBlend.Layer =
        { name = name, center = center, minPitch = 0.5, maxPitch = 2.0 }

    @Test
    def testEmptyLayersReturnsNil(): Unit \ Assert =
        Assert.assertEq(expected = true, List.isEmpty(AudioBlend.blend(2000.0, 0.8, Nil)))

    @Test
    def testMidpointEqualPowerCrossfadeAndKeepsInactiveAtZero(): Unit \ Assert =
        let layers = layer("high", 4000.0) :: layer("idle", 1000.0) :: layer("mid", 2000.0) :: Nil;
        let out = AudioBlend.blend(1500.0, 1.0, layers);
        let vols = out |> List.map(s -> (s#name, Float64.abs(s#volume - 0.70710678) < 0.01, s#volume == 0.0));
        Assert.assertEq(
            expected = ("idle", true, false) :: ("mid", true, false) :: ("high", false, true) :: Nil,
            vols)

    @Test
    def testDuplicateCenterDoesNotProduceNaN(): Unit \ Assert =
        let layers = layer("a", 1000.0) :: layer("b", 1000.0) :: layer("c", 2000.0) :: Nil;
        let out = AudioBlend.blend(1000.0, 1.0, layers);
        let allFinite = out |> List.forAll(s -> not Float64.isNan(s#volume) and not Float64.isNan(s#pitch));
        Assert.assertEq(expected = (3, true), (List.length(out), allFinite))

    @Test
    def testOutOfRangeClampsPitchAndUsesEdgeLayer(): Unit \ Assert =
        let layers = layer("low", 1000.0) :: layer("high", 4000.0) :: Nil;
        let out = AudioBlend.blend(12000.0, 0.5, layers);
        Assert.assertEq(
            expected = (("low", 0.0, 2.0) :: ("high", 0.5, 2.0) :: Nil),
            out |> List.map(s -> (s#name, s#volume, s#pitch)))
}
