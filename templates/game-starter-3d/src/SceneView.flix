// SceneView — 3D の場面 1 枚（空・太陽と影・霞・広場・主人公）を組む。World を読まず、View.inputOf が写した In だけを受ける。
mod SceneView {
    use fge::{Camera3d, Num, Scene3d, Vec3}

    /// 場面に要る値。pov = 主人公と歩きの姿・カメラの向き。level・hero は Res が 1 度だけ作った形。
    pub type alias In = { t = Float64, pov = World.Pov, look = LookDoc.Rec, walk = WalkDoc.Rec, level = Level.Built, hero = List[Hero.Part] }

    /// 見る点 = 主人公の足元の少し上。主人公の後ろを回り、壁があれば寄る。
    def cameraOf(v: In): Camera3d.Camera3d =
        let feet = v#pov#feet;
        OrbitCamera.follow(v#level#boxes, Vec3.v3(feet#x, feet#y + v#walk#targetHeight, feet#z), v#pov#yaw, v#pov#pitch, v#walk#distance, v#walk#fovDeg * Num.pi() / 180.0)

    /// 太陽。travel = 光の進む向き（太陽の向きの逆）。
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

    /// 1 コマの場面。PS1 風（psx）は画面の粗さだけを替える。
    pub def sceneOf(v: In): Scene3d.Scene3dCmd =
        let l = v#look;
        let pov = v#pov;
        let pose = { feet = pov#feet, heading = pov#heading, phase = pov#steps, walking = pov#walking, t = v#t };
        let sky = Scene3d.gradientSky(l#skyTop, l#skyHorizon, l#skyGround)
            |> Scene3d.withSkySun({ intensity = 3.0, angularDiameter = 4.0 | Scene3d.skySun(sunDirection(l)) });
        let scene = { instances = List.append(v#level#instances, Hero.instances(v#hero, pose)),
                      directionalLight = Some(sunOf(l)), sky = Some(sky), time = v#t,
                      environment = { ambient = l#ambient, hemisphere = l#hemisphere, toonSteps = 0,
                                      fog = Some({ color = l#fog, near = l#fogNear, far = l#fogFar }), background = Some(l#skyHorizon) }
                      | Scene3d.scene(cameraOf(v), { x = World.width(), y = World.height() }) };
        let coarse = { resolution = Scene3d.Resolution.Design | scene } |> Scene3d.withPsx(Scene3d.psxPreset());
        if (l#psx) coarse else scene
}
