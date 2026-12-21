pub mod Plugin.Studio3d {
    use fge::{Camera3d, Color, Mat4, Mesh3d, Num, Scene3d, Vec2, Vec3}

    pub enum Finish {
        case Abs(Color), Rubber, Aluminum, Brass, Carbon, Painted(Color)
    }

    pub def material(f: Finish): Scene3d.Material3d =
        let pbr = (c, metal, rough) -> Scene3d.solidMaterial(c) |> Scene3d.withMetallicRoughness(metal, rough);
        match f {
            case Finish.Abs(c) => pbr(c, 0.0, 0.29) |> Scene3d.withClearcoat(0.12, 0.28)
            case Finish.Rubber => pbr(Color.rgb8(33, 35, 40), 0.0, 0.76)
            case Finish.Aluminum => pbr(Color.rgb8(208, 212, 221), 0.96, 0.26)
            case Finish.Brass => pbr(Color.rgb8(219, 164, 73), 0.92, 0.25)
            case Finish.Carbon => pbr(Color.rgb8(43, 48, 57), 0.12, 0.44)
            case Finish.Painted(c) => pbr(c, 0.34, 0.24) |> Scene3d.withClearcoat(0.62, 0.15)
        }

    pub type alias Subject = { center = Vec3.Vec3, radius = Float64 }
    pub type alias Frame = { x = Float64, y = Float64, width = Float64, height = Float64 }
    pub type alias Orbit = { yaw = Float64, pitch = Float64, fovY = Float64 }

    def finite(x: Float64): Bool = not Float64.isNan(x) and not Float64.isInfinite(x)

    def validPoint(p: Vec3.Vec3): Bool = finite(p#x) and finite(p#y) and finite(p#z)

    /// 選択したメッシュのローカル境界をワールド座標へ変換。組み替え時だけ計算する。
    pub def subject(parts: List[(Mesh3d.Bounds, Mat4.Mat4)]): Option[Subject] =
        subjectOf(corners(parts))

    pub def corners(parts: List[(Mesh3d.Bounds, Mat4.Mat4)]): List[Vec3.Vec3] =
        List.flatMap(pair -> {
            let (bounds, world) = pair;
            List.map(p -> Mat4.apply(world, p), Mesh3d.cornersOf(bounds))
        }, parts)

    pub def subjectOf(points: List[Vec3.Vec3]): Option[Subject] =
        if (List.isEmpty(points) or List.exists(p -> not validPoint(p), points)) None
        else {
            let b = Mesh3d.boundsOfPoints(points);
            let center = Vec3.mul(Vec3.add(b#min, b#max), 0.5);
            let radius = List.foldLeft((r, p) -> Float64.max(r, Vec3.length(Vec3.sub(p, center))), 0.0, points);
            if (radius > 0.0 and finite(radius) and validPoint(center)) Some({ center = center, radius = radius }) else None
        }

    /// 画面左上を原点とするピクセル矩形に、全方向から対象の球が収まるカメラ。
    pub def camera(s: Subject, size: Vec2.Vec2, area: Frame, view: Orbit): Option[Camera3d.Camera3d] =
        if (not (validPoint(s#center) and finite(view#yaw) and finite(view#pitch) and
                 finite(size#x) and finite(size#y) and s#radius > 0.0 and area#x >= 0.0 and area#y >= 0.0 and
                 area#width > 0.0 and area#height > 0.0 and area#x + area#width <= size#x and
                 area#y + area#height <= size#y and view#fovY > 0.0 and view#fovY < Num.pi())) None
        else {
            let half = view#fovY * 0.5;
            let slope = Float64.min(area#width, area#height) / size#y * Num.sin(half) / Num.cos(half);
            // WhyNot: 平面の幅だけで距離を決めると、手前にある球の輪郭が切れる。
            let distance = s#radius * Num.sqrt(1.0 + 1.0 / (slope * slope));
            let shift = { x = 0.5 - (area#x + area#width * 0.5) / size#x,
                          y = (area#y + area#height * 0.5) / size#y - 0.5 };
            let cam = Camera3d.camera(Vec3.zero(), view#yaw, view#pitch, view#fovY);
            let eye = Vec3.sub(s#center, Vec3.mul(Camera3d.forward(cam), distance));
            let front = (distance - s#radius) * 0.5;
            let back = distance + 4.0 * s#radius;
            if (front > 0.0 and finite(back) and validPoint(eye))
                Some({ eye = eye, near = front, far = back, lensShift = shift | cam })
            else None
        }

    /// 横長の組み立てモデルを大きく表示する。部品ごとの境界の各頂点が画角に入る最短距離を求める。
    pub def fit(points: List[Vec3.Vec3], s: Subject, size: Vec2.Vec2, area: Frame, view: Orbit): Option[Camera3d.Camera3d] =
        camera(s, size, area, view) |> Option.flatMap(cam -> {
            let forward = Camera3d.forward(cam);
            let right = Camera3d.right(cam);
            let up = Camera3d.up(cam);
            let half = view#fovY * 0.5;
            let focal = size#y * Num.cos(half) / Num.sin(half);
            let distance = List.foldLeft((d, p) -> {
                let v = Vec3.sub(p, s#center);
                let x = Float64.abs(Vec3.dot(v, right)) / area#width;
                let y = Float64.abs(Vec3.dot(v, up)) / area#height;
                Float64.max(d, Float64.max(x, y) * focal - Vec3.dot(v, forward))
            }, 1.01 * s#radius, points);
            let eye = Vec3.sub(s#center, Vec3.mul(forward, distance));
            if (List.isEmpty(points) or not validPoint(eye)) None
            else Some({ eye = eye, near = (distance - s#radius) * 0.5, far = distance + 4.0 * s#radius | cam })
        })

    /// 近接撮影で床の奥や空が映り込まないよう、背景を単色にする。反射用の環境マップは残す。
    pub def backdrop(color: Color, scene: Scene3d.Scene3dCmd): Scene3d.Scene3dCmd =
        { sky = None, environment = { background = Some(color), fog = None | scene#environment } | scene }

    /// プレビュー専用シーンのライトを置き換える。環境マップと主光の影設定は保持する。
    pub def lighting(s: Subject, scene: Scene3d.Scene3dCmd): Scene3d.Scene3dCmd =
        let cam = scene#camera;
        let right = Camera3d.right(cam);
        let up = Camera3d.up(cam);
        let forward = Camera3d.forward(cam);
        let local = (x, y, z) -> Vec3.add(Vec3.mul(right, x), Vec3.add(Vec3.mul(up, y), Vec3.mul(forward, z)));
        let key = match scene#directionalLight {
            case Some(light) => light
            case None => Scene3d.directionalLight(forward)
        };
        let sun = { direction = Vec3.normalized(local(0.65, -0.9, 0.48)), color = Color.rgb8(255, 244, 229), intensity = 0.86 | key };
        let point = (offset, c, power) -> {
            let pos = Vec3.add(s#center, Vec3.mul(offset, s#radius));
            { color = c, intensity = power | Scene3d.pointLight(pos, 4.0 * s#radius) }
        };
        let fill = point(local(-1.6, 0.38, -1.2), Color.rgb8(197, 215, 255), 0.54);
        let rim = point(local(1.25, 1.05, 1.18), Color.rgb8(161, 194, 255), 2.4);
        let env = { ambient = Color.rgb8(49, 60, 83), hemisphere = 0.4 | scene#environment };
        { environment = env, directionalLight = Some(sun), pointLights = List#{fill, rim},
          pointShadows = None, spotLights = Nil | scene }
}
