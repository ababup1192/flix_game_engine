mod TestPluginWaterSurface {
    use Plugin.WaterSurface
    use fge::{Camera3d, Mesh3d, Scene3d, Vec2, Vec3, Water3d}

    def scene(): Scene3d.Scene3dCmd =
        let camera = Camera3d.camera(Vec3.zero(), 0.0, 0.0, 1.0);
        Scene3d.scene(camera, Vec2.v2(100.0, 50.0))

    @Test
    def testTwoSurfacesKeepBothMeshesAndShareNormals(): Unit \ Assert =
        let size = Vec2.v2(10.0, 10.0);
        let pond = Water3d.defaults();
        let sea = {waves = Scene3d.waves(10.0, 0.1) | pond};
        let a = WaterSurface.build(Vec3.zero(), size, pond);
        let b = WaterSurface.build(Vec3.v3(10.0, 0.0, 0.0), size, sea);
        match (a, b) {
            case (Ok(first), Ok(second)) =>
                let s = second(first(scene()));
                let counts = List.map(i -> Mesh3d.triangleCount((Scene3d.instanceFieldsOf(i))#mesh), s#instances);
                match counts {
                    case waves :: flat :: Nil => Assert.assertEq(expected = (true, 2, 1), (waves > flat, flat, List.length(s#textures)))
                    case _ => bug!("expected two water surfaces")
                }
            case _ => bug!("valid water surfaces failed")
        }

    @Test
    def testNamedNormalIsNotReplaced(): Unit \ Assert =
        let s = {normalTexture = "lake" | Water3d.defaults()};
        match WaterSurface.build(Vec3.zero(), Vec2.v2(10.0, 10.0), s) {
            case Ok(layer) => Assert.assertEq(expected = 0, List.length((layer(scene()))#textures))
            case Err(message) => bug!(message)
        }

    @Test
    def testZeroWidthIsRejected(): Unit \ Assert =
        let result = WaterSurface.build(Vec3.zero(), Vec2.v2(0.0, 10.0), Water3d.defaults());
        Assert.assertEq(expected = true, match result { case Err(_) => true case Ok(_) => false })

    @Test
    def testAdjacentPatchesShareUvAtTheirBoundary(): Unit \ Assert =
        let s = {normalTexture = "canal", unitsPerMeter = 2.0 | Water3d.defaults()};
        let uAt = (x, index) -> match WaterSurface.build(Vec3.v3(x, 0.0, 0.0), Vec2.v2(10.0, 10.0), s) {
            case Err(message) => bug!(message)
            case Ok(layer) => match (layer(scene()))#instances {
                case item :: Nil => match Mesh3d.uvs((Scene3d.instanceFieldsOf(item))#mesh) {
                    case Some(uv) => Vector.get(index, uv)
                    case None => bug!("missing UVs")
                }
                case _ => bug!("expected one surface")
            }
        };
        let edge = uAt(0.0, 2);
        Assert.assertEq(expected = (true, edge), (edge > uAt(0.0, 0), uAt(10.0, 0)))
}
