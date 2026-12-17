// WhyNot: World を読まない。View が写した In だけを受ける。
mod SceneView {
    use Plugin.Occlusion
    use fge::{Num, Scene3d, Vec3}

    pub type alias In = { t = Float64, pov = World.Pov, look = LookDoc.Rec, walk = WalkDoc.Rec, level = Level.Built, hero = List[Hero.Part] }

    // WhyNot: 太陽の向きと取り違えない。travel は光の進む向き（太陽の向きの逆）。
    def sunDirection(l: LookDoc.Rec): Vec3.Vec3 =
        let el = l#sunElevation * Num.pi() / 180.0;
        let az = l#sunAzimuth * Num.pi() / 180.0;
        Vec3.v3(0.0 - Num.cos(el) * Num.sin(az), 0.0 - Num.sin(el), Num.cos(el) * Num.cos(az))

    def sunOf(l: LookDoc.Rec): Scene3d.DirectionalLight =
        { intensity = l#sunIntensity, color = l#sunColor,
          shadow = if (l#shadowMapSize <= 0) None
                   else Some({ mapSize = l#shadowMapSize, strength = l#shadowStrength, pcfRadius = 1, distance = l#shadowDistance,
                               bias = 0.03, normalBias = 1.0 | Scene3d.directionalShadow() })
          | Scene3d.directionalLight(sunDirection(l)) }

    /// 1 コマの場面（psx は画面の粗さだけを替える）。
    pub def sceneOf(v: In): Scene3d.Scene3dCmd =
        let l = v#look;
        let pov = v#pov;
        let pose = { feet = pov#feet, heading = pov#heading, phase = pov#steps, walking = pov#walking, t = v#t };
        let sky = Scene3d.gradientSky(l#skyTop, l#skyHorizon, l#skyGround)
            |> Scene3d.withSkySun({ intensity = Stage.sunDiscIntensity(), angularDiameter = 4.0 | Scene3d.skySun(sunDirection(l)) });
        let feet = pov#feet;
        let target = Vec3.v3(feet#x, feet#y + v#walk#targetHeight, feet#z);
        let cam = Occlusion.camera(v#level#objects, v#level#walls, target, pov#yaw, pov#pitch, v#walk#distance, v#walk#fovDeg * Num.pi() / 180.0, pov#visibility);
        let hero = if (Stage.showHero()) Hero.instances(v#hero, pose) else Nil;
        let scene = { instances = Occlusion.draw(v#level#objects, cam, target, hero, pov#visibility),
                      directionalLight = Some(sunOf(l)), sky = Some(sky), time = v#t,
                      environment = { ambient = l#ambient, hemisphere = l#hemisphere, toonSteps = 0,
                                      fog = Some({ color = l#fog, near = l#fogNear, far = l#fogFar }), background = None }
                      | Scene3d.scene(cam, { x = World.width(), y = World.height() }) };
        let composed = List.foldLeft((s, layer) -> layer(s), scene, v#level#layers);
        let coarse = { resolution = Scene3d.Resolution.Design, psx = Scene3d.psxPreset() | composed };
        if (l#psx) coarse else composed
}
