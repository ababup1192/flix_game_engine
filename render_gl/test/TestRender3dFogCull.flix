// メイン Pass 不透明物専用の fog.far 遠距離カリングの単体テスト。
mod Render3d.TestFogCull {

    def boxAt(z: Float64): Scene3d.Instance3d =
        Scene3d.meshInstance(Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(1.0, 1.0, 1.0), Color.rgb(1.0, 1.0, 1.0))), Mat4.translate(Vec3.v3(0.0, 0.0, z)))

    @Test
    def testOpaqueBoxBeyondFogIsCulled(): Unit \ Assert =
        Assert.assertEq(expected = true, Render3d.ScenePlan.isBeyondFog(Vec3.v3(0.0, 0.0, 0.0), 10.0, boxAt(-20.0)))

    @Test
    def testOpaqueBoxStraddlingFogFarIsKept(): Unit \ Assert =
        Assert.assertEq(expected = false, Render3d.ScenePlan.isBeyondFog(Vec3.v3(0.0, 0.0, 0.0), 10.0, boxAt(-10.2)))

    @Test
    def testBlendedOrWindOrEmissiveIsNeverFogCulled(): Unit \ Assert =
        let blended = boxAt(-25.0) |> Scene3d.withMaterial(Scene3d.solidMaterial(Color.rgb(1.0, 1.0, 1.0)) |> Scene3d.withAlphaBlend(true));
        let windy = boxAt(-25.0) |> Scene3d.withMaterial(Scene3d.solidMaterial(Color.rgb(1.0, 1.0, 1.0)) |> Scene3d.withWind(Scene3d.defaultWind()));
        let emissive = boxAt(-25.0) |> Scene3d.withMaterial(Scene3d.emissiveMaterial(Color.rgb(1.0, 0.5, 0.2), 2.0));
        Assert.assertEq(
            expected = (false, false, false),
            (Render3d.ScenePlan.isBeyondFog(Vec3.v3(0.0, 0.0, 0.0), 10.0, blended),
             Render3d.ScenePlan.isBeyondFog(Vec3.v3(0.0, 0.0, 0.0), 10.0, windy),
             Render3d.ScenePlan.isBeyondFog(Vec3.v3(0.0, 0.0, 0.0), 10.0, emissive)))
}
