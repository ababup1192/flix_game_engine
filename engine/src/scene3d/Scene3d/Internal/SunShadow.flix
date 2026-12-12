// Scene3d.Internal.SunShadow — 太陽を使えるかの判定と、太陽の影の地図の箱の組み立て（Scene3d.Backend.directionalLightOf・directionalShadowOf の中身）。

/// 太陽の中身。ゲームは呼ばない（Scene3d.Backend.directionalLightOf・Scene3d.Backend.directionalShadowOf を呼ぶ）。
pub mod Scene3d.Internal.SunShadow {
    use Scene3d.{Output, Scene3dCmd, SunShadowSetup, scene}
    use Scene3d.Backend.{directionalLightOf, hasDrawnInstance}

    /// 太陽を使わない理由（1 行）。使える時は None。
    pub def problemOf(l: Scene3d.DirectionalLight): Option[String] =
        let d = l#direction;
        let length = Vec3.length(d);
        if (not (Float64.isFinite(length)) or length < 0.000001) Some("scene3d: 太陽の direction の長さが 0 か有限でない — 太陽なしで描く")
        else if (not (Float64.isFinite(l#intensity)) or l#intensity <= 0.0) Some("scene3d: 太陽の intensity が 0 以下か有限でない — 太陽なしで描く")
        else if (not (l#color#r > 0.0 or l#color#g > 0.0 or l#color#b > 0.0)) Some("scene3d: 太陽の色が黒 — 太陽なしで描く")
        else None

    /// 光の進む向き direction（長さ 1）と影の設定 s から、太陽の影の地図の材料（式は Scene3d.Backend.directionalShadowOf の doc）。distance が near 以下なら None。
    pub def setupOf(scene: Scene3d.Scene3dCmd, direction: Vec3.Vec3, s: Scene3d.DirectionalShadow): Option[Scene3d.SunShadowSetup] =
        let cam = scene#camera;
        let distance = Float64.min(s#distance, cam#far);
        if (not (Float64.isFinite(distance) and Float64.isFinite(cam#near) and cam#near > 0.0 and distance > cam#near)) None
        else {
            let (center, sphereRadius) = frustumSphereOf(cam, Scene3d.aspectOf(scene), distance);
            let limits = Scene3d.shadowLimits();
            let size = Int32.min(s#mapSize, limits#mapSize);
            let view = sunViewMatrix(direction);
            let c = Mat4.apply(view, center);
            let (radius, texel, cell) = boxOf(sphereRadius, size, s#snapCells);
            let snappedX = Float64.floor(c#x / cell) * cell;
            let snappedY = Float64.floor(c#y / cell) * cell;
            let depth = if (s#snapCells > 0) 0.0 - Float64.floor(c#z / cell) * cell else 0.0 - c#z;
            let reach = Float64.max(0.0, s#casterReach);
            let proj = Mat4.orthographic({ left = snappedX - radius, right = snappedX + radius, bottom = snappedY - radius, top = snappedY + radius,
                                           near = depth - radius - reach, far = depth + radius });
            let matrix = Mat4.mul(proj, view);
            let depthRange = reach + 2.0 * radius;
            let softnessScale = if (Float64.isFinite(s#softness) and s#softness > 0.0 and texel > 0.0) (depthRange * s#softness) / texel else 0.0;
            Some({ matrix = matrix, frustum = Frustum.ofClipMatrix(matrix), mapSize = size,
                   pcfRadius = Int32.max(0, Int32.min(s#pcfRadius, limits#pcfRadius)), strength = s#strength,
                   depthBias = Float64.max(0.0, s#bias) / depthRange, normalShift = Float64.max(0.0, s#normalBias) * texel,
                   forward = Camera3d.forward(cam), distance = distance, fadeWidth = Float64.max(distance * 0.1, 0.000001),
                   radius = radius, softnessScale = softnessScale })
        }

    /// 視錐台を囲む球の半径 r・地図の一辺 size・格子の細かさ n から、箱の半分の幅・地図の 1 画素の world の幅・中心を丸める格子の幅。
    /// n = 0: 箱は r・格子は 1 画素。n > 0: r を段階（2 の累乗の 1/8 刻み）へ切り上げた r0 に、格子 r0 / n を 1 画素の整数倍へ切り下げた幅を足して箱にする
    /// （中心が格子 1 つぶんずれても球が箱から出ない・中心は画素の整数倍だけ動くので影のふちが揺れない）。
    // WhyNot: n > 0 で r をそのまま使わない — 寄り引きで distance や画角が少し動くたびに箱の幅が替わり、光の行列が毎コマ替わる。
    pub def boxOf(r: Float64, size: Int32, n: Int32): (Float64, Float64, Float64) =
        let pixels = Int32.toFloat64(size);
        if (n <= 0) { let texel = 2.0 * r / pixels; (r, texel, texel) }
        else {
            let r0 = radiusStepOf(r);
            let texel = 2.0 * r0 * (1.0 + 1.0 / Int32.toFloat64(n)) / pixels;
            let cell = texel * Float64.max(1.0, Float64.floor(r0 / Int32.toFloat64(n) / texel));
            (r0 + cell, texel, cell)
        }

    /// r 以上で一番小さい段階（2^k の 1/8 刻み: 2^k × (1 + j / 8)）。
    pub def radiusStepOf(r: Float64): Float64 =
        if (not (Float64.isFinite(r)) or r <= 0.0) r
        else {
            let step = powerOfTwoAtMost(r, 1.0) / 8.0;
            Float64.ceil(r / step) * step
        }

    /// r 以下で一番大きい 2 の累乗（p から倍か半分にして探す）。
    // WhyNot: log と pow で求めない — JVM と wasm で最下位ビットがずれうり、段階の境の r で光の行列が描き手ごとに分かれる。倍と半分は丸めが無い。
    def powerOfTwoAtMost(r: Float64, p: Float64): Float64 =
        if (p * 2.0 <= r) powerOfTwoAtMost(r, p * 2.0)
        else if (p > r) powerOfTwoAtMost(r, p / 2.0)
        else p

    /// カメラの視錐台のうち、前の向きの奥行きが near..far の部分を囲む球（中心, 半径）。式は Scene3d.Backend.directionalShadowOf の doc。
    def frustumSphereOf(cam: Camera3d.Camera3d, aspect: Float64, far: Float64): (Vec3.Vec3, Float64) =
        if (Camera3d.hasLensShift(cam)) shiftedFrustumSphereOf(cam, aspect, far) else centeredFrustumSphereOf(cam, aspect, far)

    /// レンズシフトのある視錐台の near..far の 8 つの角を囲む球（角の平均を中心に、一番遠い角まで）。
    /// 半径はカメラの位置と向きによらない（角の並びは目から見て同じ形のまま回るだけ）ので、影の地図の画素は動いても揺れない。
    def shiftedFrustumSphereOf(cam: Camera3d.Camera3d, aspect: Float64, far: Float64): (Vec3.Vec3, Float64) =
        let half = cam#fovY / 2.0;
        let tanHalf = Num.sin(half) / Num.cos(half);
        let f = Camera3d.forward(cam);
        let r = Camera3d.right(cam);
        let u = Camera3d.up(cam);
        let sx = cam#lensShift#x;
        let sy = cam#lensShift#y;
        let cornerAt = (d, kx, ky) -> Vec3.add(cam#eye, Vec3.add(Vec3.mul(f, d),
            Vec3.add(Vec3.mul(r, (kx + 2.0 * sx) * tanHalf * aspect * d), Vec3.mul(u, (ky + 2.0 * sy) * tanHalf * d))));
        let corners = List.flatMap(d -> List.flatMap(kx -> List.map(ky -> cornerAt(d, kx, ky), -1.0 :: 1.0 :: Nil), -1.0 :: 1.0 :: Nil),
                                   cam#near :: far :: Nil);
        let center = Vec3.mul(List.foldLeft(Vec3.add, Vec3.zero(), corners), 1.0 / 8.0);
        let radius = List.foldLeft((acc, p) -> Float64.max(acc, Vec3.length(Vec3.sub(p, center))), 0.0, corners);
        (center, radius)

    def centeredFrustumSphereOf(cam: Camera3d.Camera3d, aspect: Float64, far: Float64): (Vec3.Vec3, Float64) =
        let half = cam#fovY / 2.0;
        let tanHalf = Num.sin(half) / Num.cos(half);
        let k2 = (1.0 + aspect * aspect) * tanHalf * tanHalf;
        let near = cam#near;
        let (reach, radius) = if (k2 >= (far - near) / (far + near)) (far, far * Num.sqrt(k2))
            else ((far + near) / 2.0 * (1.0 + k2),
                  Num.sqrt((far - near) * (far - near) + 2.0 * (far * far + near * near) * k2 + (far + near) * (far + near) * k2 * k2) / 2.0);
        (Vec3.add(cam#eye, Vec3.mul(Camera3d.forward(cam), reach)), radius)

    /// 光の進む向き direction（長さ 1）を前にした、原点の目の行列（world → 光の目の座標。回転だけ）。
    // WhyNot: 光の目を箱の中心に置かない — 中心が動くたびに目の座標の原点が動き、地図の画素の丸め（Scene3d.Backend.directionalShadowOf の doc）が効かなくなる。
    def sunViewMatrix(direction: Vec3.Vec3): Mat4.Mat4 =
        let flat = Num.sqrt(direction#x * direction#x + direction#z * direction#z);
        Camera3d.viewMatrix({ eye = Vec3.zero(), yaw = Num.atan2(direction#x, direction#z), pitch = Num.atan2(0.0 - direction#y, flat),
                              fovY = 1.0, near = 1.0, far = 2.0, lensShift = Vec2.zero(), roll = 0.0 })

    pub def directionalShadowOf(scene: Scene3dCmd): Option[SunShadowSetup] =
        let castsShadow = match scene#output {
            case Output.Color    => hasDrawnInstance(scene)
            case Output.Depth(_) => false
        };
        if (not castsShadow) None
        else directionalLightOf(scene) |> Option.flatMap(l ->
            l#shadow |> Option.filter(s -> s#mapSize > 0) |> Option.flatMap(Scene3d.Internal.SunShadow.setupOf(scene, l#direction)))
}
