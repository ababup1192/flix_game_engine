mod Flight {
    use fge::{App, Camera3d, GameEngine, Num, PostStack, Render, Scene3d, Vec2, Vec3}

    type alias Flight = { mode = Crystal.Mode, time = Float64, wave = Float64, paused = Bool,
        yaw = Float64, pitch = Float64, distance = Float64, cursor = Vec2.Vec2, held = Bool, travel = Float64 }

    def initial(): Flight = {
        mode = Crystal.Mode.Galaxy, time = 0.0, wave = 2.0, paused = false,
        yaw = 0.0, pitch = 0.0, distance = 49.0, cursor = Vec2.zero(), held = false, travel = 0.0
    }

    def step(frame: App.Frame, w: Flight): Flight =
        let hit = k -> App.justPressed(k, frame);
        let mode = if (hit(GameEngine.Key.Digit1)) Crystal.Mode.Galaxy
            else if (hit(GameEngine.Key.Digit2)) Crystal.Mode.Braid
            else if (hit(GameEngine.Key.Digit3)) Crystal.Mode.Warp else w#mode;
        let reset = mode != w#mode or hit(GameEngine.Key.R);
        let drag = frame#mouseDown and w#held;
        let dx = if (drag) frame#cursor#x - w#cursor#x else 0.0;
        let dy = if (drag) frame#cursor#y - w#cursor#y else 0.0;
        let travel = if (frame#mouseClicked) 0.0 else w#travel + Float64.abs(dx) + Float64.abs(dy);
        let burst = hit(GameEngine.Key.Space) or (w#held and not frame#mouseDown and travel < 8.0);
        let paused = if (hit(GameEngine.Key.P)) not w#paused else w#paused;
        let dt = if (paused) 0.0 else frame#dt;
        { mode = mode, time = w#time + dt, paused = paused,
          wave = if (burst) -0.55 else Float64.min(2.0, w#wave + dt * 1.05),
          yaw = if (reset) 0.0 else w#yaw + dx * 0.0034,
          pitch = if (reset) 0.0 else Float64.min(1.6, Float64.max(-1.6, w#pitch - dy * 0.0034)),
          distance = if (reset) 49.0 else Float64.min(83.0, Float64.max(13.0, w#distance - 2.5 * frame#wheel)),
          cursor = frame#cursor, travel = travel, held = frame#mouseDown }

    def camera(w: Flight): Camera3d.Camera3d =
        let t = w#time;
        let warp = w#mode == Crystal.Mode.Warp;
        let yaw = w#yaw + (if (warp) 0.0 else t * 0.092);
        let pitch = Float64.min(1.52, Float64.max(-1.52, w#pitch + (if (warp) 0.0 else 0.59 + 0.19*Num.sin(t*0.31))));
        let d = w#distance + 3.0*Num.sin(t*0.42);
        let roll = if (warp) 0.17*t else 0.31 + 0.12*Num.sin(t*0.22);
        { eye = Vec3.v3(-d * Num.sin(yaw) * Num.cos(pitch), d * Num.sin(pitch), -d * Num.cos(yaw) * Num.cos(pitch)),
          pitch = pitch, yaw = yaw, roll = roll, near = 1.3, far = 260.0, fovY = 0.98, lensShift = Vec2.zero() }

    def view(field: Crystal.Field, w: Flight): List[Render.PlacedItem] =
        let flying = Crystal.fly(field, w#mode, w#time, w#wave);
        let scene = Scene3d.scene(camera(w), Vec2.v2(1920.0, 1080.0));
        let space = { instances = field#sky :: Nil, multiMeshes = flying :: field#stars :: Nil, time = w#time | scene };
        Render.scene3d(Vec2.zero(), space) :: Nil

    pub def app(): App.App[Flight, {}] =
        let field = Crystal.create();
        let look = PostStack.preset(PostStack.Preset.Neutral)
            |> PostStack.withExposure(1.35)
            |> PostStack.withBloom(Some({ threshold = 0.17, smoothness = 0.12, size = 0.049, strength = 1.85 | PostStack.bloom() }))
            |> PostStack.withColorGrade(Some({ contrast = 21.0, saturation = 1.12 | PostStack.colorGrade() }))
            |> PostStack.withFxaa(true)
            |> PostStack.withVignette(Some({ strength = 0.38 | PostStack.vignette() }));
        App.make(initial())
            |> App.addSystem(step)
            |> App.quitWhen((_, _) -> false)
            |> App.withView((_, w) -> view(field, w))
            |> App.withPostStack(_ -> look)
}
