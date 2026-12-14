// 空の円盤と平行光を同じ向きにそろえる。環境マップを背景に使うときはそちらが優先される。
pub mod Plugin.Daylight {
    use fge::{Color, Scene3d, Vec3}

    pub enum Time { case Dawn, Day }

    pub type alias Settings = { ray = Vec3.Vec3, top = Color, horizon = Color, ground = Color,
                                ambient = Color, tint = Color, power = Float64, hemisphere = Float64 }

    /// 初期値。ゲームの配色や太陽の向きで上書きできる。
    pub def preset(time: Time): Settings =
        let (ray, top, horizon, ground, ambient, tint, power) = match time {
            case Time.Dawn =>
                (Vec3.v3(0.28, -0.12, -1.0), Color.rgb8(45, 48, 100), Color.rgb8(252, 159, 112),
                 Color.rgb8(53, 44, 66), Color.rgb8(104, 113, 161), Color.rgb8(255, 182, 124), 0.85)
            case Time.Day =>
                (Vec3.v3(0.4, -0.85, -0.55), Color.rgb8(62, 131, 204), Color.rgb8(203, 226, 245),
                 Color.rgb8(112, 118, 114), Color.rgb8(163, 184, 206), Color.rgb8(255, 248, 228), 1.4)
        };
        {ray = ray, top = top, horizon = horizon, ground = ground, ambient = ambient,
         tint = tint, power = power, hemisphere = 0.5}

    /// 平行光と環境光を設定する。既存の影・霧・背景は保持し、背景がないときだけ空を補う。
    /// 既存の空に太陽がある場合は、影が別方向に伸びないよう、その方向を優先する。
    pub def lighting(settings: Settings): Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd =
        let dir = Vec3.normalized(settings#ray);
        let sky = Scene3d.gradientSky(settings#top, settings#horizon, settings#ground)
            |> Scene3d.withSkySun({color = settings#tint, intensity = settings#power * 4.0 | Scene3d.skySun(dir)});
        let sun = {color = settings#tint, intensity = settings#power | Scene3d.directionalLight(dir)};
        scene -> {
            let shadow = Option.flatMap(l -> l#shadow, scene#directionalLight);
            let direction = match Option.flatMap(s -> Scene3d.skyFieldsOf(s)#sun, scene#sky) {
                case Some(disk) => disk#direction
                case None => dir
            };
            let panorama = match scene#environmentMap {
                case Some(m) => Scene3d.environmentMapFieldsOf(m)#asBackground
                case None => false
            };
            let keep = panorama or Option.nonEmpty(scene#environment#background) or Option.nonEmpty(scene#sky);
            { sky = if (keep) scene#sky else Some(sky), directionalLight = Some({shadow = shadow, direction = direction | sun}),
              environment = {ambient = settings#ambient, hemisphere = settings#hemisphere | scene#environment} | scene }
        }
}
