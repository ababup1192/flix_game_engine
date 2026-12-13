use fge::{App, Color, Mat4, PostStack, Render, Scene3d, ShaderDoc, Vec2, Vec3}

// Separate eye-level material study. Only the camera moves.
def laneView(t: Float64, items: List[Scene3d.Instance3d]): List[Render.PlacedItem] =
    let camera = { eye = Vec3.v3(0.38-0.07*t,1.27,-0.43+t*0.77), pitch = -0.101, yaw = -0.037,
        roll = 0.0, near = 0.055, far = 90.0, fovY = 0.965, lensShift = Vec2.zero() };
    let scene = Scene3d.scene(camera,Vec2.v2(1920.0,1080.0));
    let sun = { intensity = 4.19, color = Color.rgb(1.0,0.935,0.82),
        shadow = Some({ distance = 32.0, casterReach = 36.0, normalBias = 0.54, bias = 0.009,
            softness = 0.008, strength = 1.0 | Scene3d.directionalShadow() })
        | Scene3d.directionalLight(Vec3.v3(-0.112,-1.0,-0.47)) };
    let sky = Color.rgb(0.68,0.82,0.98);
    let env = { ambient = Color.rgb(0.36,0.40,0.49), hemisphere = 0.27, background = Some(sky) | scene#environment };
    let warm = (x,y,z,p) -> { color = Color.rgb(1.0,0.71,0.39), intensity = p | Scene3d.pointLight(Vec3.v3(x,y,z),3.6) };
    let lights = warm(1.48,2.16,6.6,2.85) :: warm(1.64,2.02,9.1,2.33) ::
        warm(-1.88,2.73,11.62,1.55) :: warm(-0.23,2.27,18.98,3.0) ::
        { color = Color.rgb(0.72,0.91,1.0), intensity = 1.42 | Scene3d.pointLight(Vec3.v3(-1.24,1.54,4.23),2.44) } :: Nil;
    Render.scene3d(Vec2.zero(),{ instances = items, directionalLight = Some(sun), environment = env,
        pointShadows = Some({maxShadowedLights = 2 | Scene3d.pointShadowMap()}), time = t, pointLights = lights | scene }) :: Nil

def laneStack(): PostStack.Stack =
    PostStack.preset(PostStack.Preset.Neutral)
        |> PostStack.withAmbientOcclusion(Some({ gtao = true, radius = 0.32, intensity = 1.18, taps = 16 | PostStack.ambientOcclusion() }))
        |> PostStack.withBloom(Some({ threshold = 0.72, size = 0.042, smoothness = 0.29, strength = 0.79 | PostStack.bloom() }))
        |> PostStack.withHeightFog(Some({ color = Color.rgb(0.86,0.82,0.77), density = 0.012, heightFalloff = 0.027,
            sunScatter = 0.24, lightGlow = 0.11, startDistance = 1.4 | PostStack.heightFog() }))
        |> PostStack.withDepthOfField(Some(PostStack.DepthOfField.DepthBand({focusDistance=6.3,range=12.0,band=0.29,soft=0.52,blur=0.0046})))
        |> PostStack.withColorGrade(Some({ contrast = 13.0, saturation = 0.84 | PostStack.colorGrade() }))
        |> PostStack.withFxaa(true)
        |> PostStack.withVignette(Some({ strength = 0.34 | PostStack.vignette() }))

def alley(movie: Bool): App.App[Int32, IO] \ Fs.FileRead + IO =
    let id = Mat4.identity();
    let walls = build("lane",Scene3d.texturedMaterial("lane",ShaderDoc.FilterMode.Linear)
        |> Scene3d.withMaxMipLevels(5)
        |> Scene3d.withBumpField(ShaderDoc.Field.Tex({name="lane",chan=ShaderDoc.TexChan.G}),0.108));
    let metal = build("metal",Scene3d.texturedMaterial("alloy",ShaderDoc.FilterMode.Linear) |> Scene3d.withWrap(Scene3d.Wrap.Repeat) |> Scene3d.withMaxMipLevels(6));
    let signs = build("shops",litPanel("shops",0.67));
    let glass = build("shopglass",litPanel("lane",0.68));
    let bulbs = build("bulbs",lamps());
    let mist = build("mist",litPanel("mist",1.34) |> Scene3d.withAlphaBlend(true));
    let items = walls(id) :: metal(id) :: signs(id) :: glass(id) :: bulbs(id) :: mist(id) :: Nil;
    let clockAt = (i: Int32) -> if (movie) Int32.toFloat64(i)/30.0 else 1.5;
    let stack = laneStack();
    App.make(-1)
        |> App.addSystem((_,i) -> checked_ecast(i+1))
        |> App.quitWhen((_,i) -> checked_ecast(i >= (if (movie) 119 else 2)))
        |> App.withView((_,i) -> checked_ecast(laneView(clockAt(i),items)))
        |> App.withPostStack(_ -> checked_ecast(stack))
