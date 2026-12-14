mod VfxVolumeDepthCheck {
    use fge::{Camera3d, Color, HeadlessRender, Mat4, Mesh3d, ProcessEnv, Render, Scene3d, Vec2, Vec3, Vfx3d, Vfx3dDoc}
    import java.awt.image.BufferedImage

    def cfg(): HeadlessRender.RenderConfig =
        { design = Vec2.v2(96.0,72.0), frameW = 96, frameH = 72, scale = 1,
          fontTtf = "assets/Xolonium-Regular.ttf" | HeadlessRender.defaults() }

    def player(): Vfx3d.Player =
        let json = "{\"version\":1,\"duration\":1,\"groups\":[{\"id\":\"body\",\"layers\":["
            + "{\"id\":\"fog\",\"kind\":\"volume\",\"life\":1,\"size\":[2,2,2],\"radius\":1,"
            + "\"density\":4,\"baseColor\":\"#231020\",\"slices\":16,\"resolution\":18}]}]}";
        match Vfx3dDoc.parse(json) {
            case Err(e) => bug!(e)
            case Ok(spec) => Vfx3d.prepare(spec, { id = "test", position = Vec3.zero(), rotation = Vec3.zero(), seed = 7 }, Nil)
        }

    pub def wall(): Scene3d.Instance3d =
        let p = (x,y) -> Vec3.v3(x,y,-1.3);
        let points = p(-2.0,-1.0) :: p(-2.0,3.0) :: p(2.0,3.0) :: p(2.0,-1.0) :: Nil;
        let face = { points = points, color = Color.rgb8(20,120,40) };
        Scene3d.meshInstance(Mesh3d.fromPolygons(face :: {points = List.reverse(points) | face} :: Nil),Mat4.identity())

    def draw(sample: Option[Vfx3d.Sample], eyeZ: Float64, hasWall: Bool): BufferedImage \ IO =
        let config = cfg();
        let camera = Camera3d.camera(Vec3.v3(0.0,1.0,eyeZ),0.0,0.0,0.9);
        let base = Scene3d.scene(camera, config#design);
        let scene = { instances = if (hasWall) wall() :: Nil else Nil,
                      environment = { ambient = Color.rgb8(255,255,255), background = Some(Color.rgb8(230,235,240)) | base#environment } | base };
        let result = match sample { case None => scene case Some(v) => Vfx3d.applyTo(v,scene) };
        let items = Render.scene3d(Vec2.zero(), result) :: Nil;
        HeadlessRender.renderImageSoft(config, Render.softSceneOf(_ -> None, items))

    def differences(a: BufferedImage, b: BufferedImage): Int32 \ IO =
        List.range(0,a.getHeight()) |> List.foldLeft((n,y) ->
            List.range(0,a.getWidth()) |> List.foldLeft((m,x) -> if (a.getRGB(x,y) == b.getRGB(x,y)) m else m+1, n), 0)

    pub def runCheck(): Unit \ IO =
        let sample = Some(Vfx3d.sampleAt(player(),0.5,None));
        let clear = draw(None,-3.0,false);
        let wallOnly = draw(None,-3.0,true);
        let visible = differences(clear,draw(sample,-3.0,false));
        let wallPixels = differences(clear,wallOnly);
        let occluded = differences(wallOnly,draw(sample,-3.0,true));
        let inside = differences(draw(None,-0.35,false),draw(sample,-0.35,false));
        println("volume pixels: outside=${visible}, wall=${wallPixels}, obscured=${occluded}, cameraInside=${inside}");
        if (visible < 32 or wallPixels < 32 or occluded != 0 or inside < 32)
            ProcessEnv.exitWith(1) else ()
}
