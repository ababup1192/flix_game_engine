mod TestPluginStudio3d {
    use Plugin.Studio3d
    use fge::{Camera3d, Mat4, Num, Scene3d, Vec3}

    def target(): Studio3d.Subject = { center = Vec3.v3(5.0, -1.0, 3.0), radius = 2.0 }
    def frame(): Studio3d.Frame = { x = 300.0, y = 10.0, width = 400.0, height = 200.0 }
    def view(): Studio3d.Orbit = { yaw = 1.2, pitch = 0.6, fovY = 0.8 }

    @Test
    def shiftedCenter(): Unit \ Assert =
        let size = { x = 800.0, y = 500.0 };
        let s = target();
        let screen = Studio3d.camera(s, size, frame(), view()) |> Option.flatMap(c -> Camera3d.worldToScreen(c, size, s#center));
        match screen {
            case Some(p) => Assert.assertTrue(Float64.abs(p#x - 500.0) < 0.001 and Float64.abs(p#y - 110.0) < 0.001)
            case None => bug!("target behind camera")
        }

    @Test
    def translatedBounds(): Unit \ Assert =
        let b = { min = Vec3.v3(-1.0, -2.0, -2.0), max = Vec3.v3(1.0, 2.0, 2.0) };
        let c = target()#center;
        let actual = Studio3d.subject(List#{(b, Mat4.translate(c))})
            |> Option.map(s -> (s#center#x, s#center#y, s#center#z, s#radius));
        Assert.assertEq(expected = Some((5.0, -1.0, 3.0, 3.0)), actual)

    @Test
    def outsideViewport(): Unit \ Assert =
        Assert.assertTrue(Option.isEmpty(Studio3d.camera(target(), { x = 640.0, y = 480.0 }, frame(), view())))

    @Test
    def lightingReplacesPreviewLights(): Unit \ Assert =
        let blank = Scene3d.scene(Camera3d.camera(Vec3.zero(), 0.0, 0.0, 0.8), { x = 240.0, y = 160.0 });
        let lit = Studio3d.lighting(target(), Studio3d.lighting(target(), blank));
        Assert.assertEq(expected = (2, true), (List.length(lit#pointLights), Option.nonEmpty(lit#directionalLight)))

    @Test
    def tangentOnTopEdge(): Unit \ Assert =
        let size = { x = 800.0, y = 500.0 };
        let s = target();
        let screen = Studio3d.camera(s, size, frame(), view()) |> Option.flatMap(cam -> {
            let d = Vec3.length(Vec3.sub(s#center, cam#eye));
            let a = s#radius / d;
            let tangent = Vec3.add(Vec3.mul(Camera3d.forward(cam), -a), Vec3.mul(Camera3d.up(cam), Num.sqrt(1.0 - a*a)));
            Camera3d.worldToScreen(cam, size, Vec3.add(s#center, Vec3.mul(tangent, s#radius)))
        });
        match screen {
            case Some(p) => Assert.assertTrue(Float64.abs(p#y - frame()#y) < 0.001)
            case None => bug!("tangent hidden")
        }

    @Test
    def invalidYaw(): Unit \ Assert =
        let v = { yaw = 0.0 / 0.0 | view() };
        Assert.assertTrue(Option.isEmpty(Studio3d.camera(target(), { x = 800.0, y = 500.0 }, frame(), v)))

    @Test
    def obliquePartsFit(): Unit \ Assert =
        let size = { x = 800.0, y = 500.0 };
        let b = { min = Vec3.v3(-4.0, -0.2, -1.0), max = Vec3.v3(4.0, 0.2, 1.0) };
        let points = Studio3d.corners(List#{(b, Mat4.identity())});
        let c = Studio3d.subjectOf(points) |> Option.flatMap(s -> Studio3d.fit(points, s, size, frame(), view()));
        let projected = List.filterMap(p -> Option.flatMap(cam -> Camera3d.worldToScreen(cam, size, p), c), points);
        Assert.assertTrue(List.length(projected) == 8 and List.forAll(p ->
            p#x >= 299.999 and p#x <= 700.001 and p#y >= 9.999 and p#y <= 210.001, projected))
}
