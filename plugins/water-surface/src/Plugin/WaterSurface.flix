pub mod Plugin.WaterSurface {
    use fge::{Mat4, Mesh3d, Noise, Num, Scene3d, Texture3d, Vec2, Vec3, Water3d}

    // 縦横が同じ格子のノイズだけでは、低い視点で格子の方向が目立つ。
    // 整数の組で軸を傾けると、タイルの両端でも高さがつながる。
    def height(u: Float64, v: Float64): Float64 =
        let swell = Noise.fbmTile(9.0 * u + 3.0 * v, 8.0 * v - 4.0 * u, 3, {x = 3, y = 4}, 41);
        let ripple = Noise.fbmTile(14.0 * u - 7.0 * v, 10.0 * v + 15.0 * u, 3, {x = 7, y = 5}, 73);
        swell + 0.42 * ripple

    def normalMap(): Result[String, Texture3d.Texture3d] =
        let n = 128;
        let step = 1.0 / Int32.toFloat64(n);
        let h = Vector.range(0, n * n) |> Vector.map(i ->
            height(Int32.toFloat64(Int32.remainder(i, n)) * step, Int32.toFloat64(i / n) * step));
        let pixel = (x, y) -> Vector.get(Int32.modulo(y, n) * n + Int32.modulo(x, n), h);
        let pixels = Vector.range(0, n * n) |> Vector.map(i -> {
            let x = Int32.remainder(i, n);
            let y = i / n;
            let dx = pixel(x - 1, y) - pixel(x + 1, y);
            let dy = pixel(x, y - 1) - pixel(x, y + 1);
            let k = 127.0 / Num.sqrt(dx * dx + dy * dy + 1.0);
            let r = Num.roundInt(128.0 + dx * k);
            let g = Num.roundInt(128.0 + dy * k);
            let b = Num.roundInt(128.0 + k);
            -16777216 + r * 65536 + g * 256 + b
        });
        Texture3d.fromArgb(n, n, pixels)

    // 波を止めた池は四隅だけでよい。大きな海でも細分割でメモリを使い切らない。
    def segments(length: Float64, wavelength: Float64): Int32 =
        if (wavelength <= 0.0) 1
        else 1 + Num.floorInt(Num.clamp(0.0, 159.0, length * 12.0 / wavelength))

    def grid(center: Vec3.Vec3, size: Vec2.Vec2, meters: Float64, wavelength: Float64): Result[String, Mesh3d.Mesh3d] =
        let nx = segments(size#x, wavelength);
        let nz = segments(size#y, wavelength);
        let stride = nx + 1;
        let count = stride * (nz + 1);
        let x = i -> size#x * (Int32.toFloat64(Int32.remainder(i, stride)) / Int32.toFloat64(nx) - 0.5);
        let z = i -> size#y * (Int32.toFloat64(i / stride) / Int32.toFloat64(nz) - 0.5);
        let xyz = Vector.range(0, 3 * count);
        let positions = Vector.map(i -> match Int32.remainder(i, 3) {
            case 0 => x(i / 3)
            case 1 => 0.0
            case _ => z(i / 3)
        }, xyz);
        let normals = Vector.map(i -> if (Int32.remainder(i, 3) == 1) 1.0 else 0.0, xyz);
        let colors = Vector.map(_ -> 1.0, xyz);
        let offsets = Vector#{0, stride, stride + 1, 0, stride + 1, 1};
        let indices = Vector.range(0, 6 * nx * nz) |> Vector.map(i -> {
            let cell = i / 6;
            cell + cell / nx + Vector.get(Int32.remainder(i, 6), offsets)
        });
        // 隣接する板の境界で法線マップの位相がずれないようにする。
        let uvs = Vector.range(0, 2 * count) |> Vector.map(i ->
            (if (Int32.remainder(i, 2) == 0) center#x + x(i / 2) else center#z + z(i / 2)) / (64.0 * meters));
        Mesh3d.fromArrays({positions = positions, normals = normals, colors = colors, indices = indices, skin = None})
            |> Result.flatMap(m -> Mesh3d.withUvs(uvs, m))

    def finite(x: Float64): Bool = not Float64.isInfinite(x) and not Float64.isNan(x)

    /// 水平な水面を初期化時に一度作る。中心と幅・奥行きはシーンの単位。
    /// 幅・奥行きはそれぞれ160分割まで。広い海では波長に合わせて複数の面を並べる。
    /// normalTexture が既定のときはタイル可能な法線を生成。独自の名前なら呼び手が登録する。
    pub def build(center: Vec3.Vec3, size: Vec2.Vec2, settings: Water3d.Settings): Result[String, Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd] =
        let units = settings#unitsPerMeter;
        if (not (finite(center#x) and finite(center#y) and finite(center#z))) Err("WaterSurface: center must be finite")
        else if (not (finite(size#x) and finite(size#y) and size#x > 0.0 and size#y > 0.0))
            Err("WaterSurface: width and depth must be finite and positive")
        else if (not (finite(units) and units >= 1.0e-6)) Err("WaterSurface: unitsPerMeter must be finite and at least 1e-6")
        else {
            let w = settings#waves;
            let moving = w#amplitude > 0.0 and (w#direction#x != 0.0 or w#direction#y != 0.0);
            let length = if (moving) units * w#wavelength else 0.0;
            let auto = settings#normalTexture == (Water3d.defaults())#normalTexture;
            forM (
                mesh <- grid(center, size, units, length);
                texture <- if (auto) Result.map(Some, normalMap()) else Ok(None)
            ) yield {
                let s = match texture {
                    case None => settings
                    case Some(tex) => {normalTexture = Texture3d.name(tex) | settings}
                };
                let water = Scene3d.meshInstance(mesh, Mat4.translate(center))
                    |> Scene3d.withMaterial(Water3d.material(s))
                    |> Scene3d.withInstanceCastShadows(false);
                scene -> {
                    let textures = match texture {
                        case Some(t) if not List.exists(other -> Texture3d.name(other) == Texture3d.name(t), scene#textures) => t :: scene#textures
                        case _ => scene#textures
                    };
                    {instances = water :: scene#instances, textures = textures | scene}
                }
            }
        }
}
