mod TestSurface {
    use fge::{Scene3d}

    @Test
    def testTranslucentKeepsGlow(): Unit \ Assert =
        let m = Scene3d.materialFieldsOf(Surface.make(Surface.neutral(), Surface.Finish.Translucent(0.42), 1.8));
        Assert.assertEq(expected = (true, Some(true), 1.8), (m#blend, Option.map(_ -> true, m#emission), m#emissionIntensity))

    @Test
    def testMetalIsOpaque(): Unit \ Assert =
        let m = Scene3d.materialFieldsOf(Surface.make(Surface.neutral(), Surface.Finish.Metal(0.37), 0.0));
        Assert.assertEq(expected = (false, Some((1.0, 0.37)), None),
            (m#blend, Option.map(r -> (r#metallic, r#roughness), m#metallicRoughness), Option.map(_ -> true, m#emission)))
}
