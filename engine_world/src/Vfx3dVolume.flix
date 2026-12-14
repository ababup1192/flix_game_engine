mod Vfx3dVolume {
    import java.lang.Math

    /// 底を y=0、上端を y=1、水平を -1..1 とするローカル座標とレイヤーの秒。
    /// density は単位長さあたりの消散係数、emission は発光色の強度マスク（0..1）。
    pub type alias Field = (Vec3.Vec3, Float64) -> { density = Float64, emission = Float64 }

    pub type alias Grid = { mesh = Mesh3d.Mesh3d, coordinates = Vector[(Float64, Float64)] }

    pub type alias Frame = { id = String, name = String, seed = Int32, settings = Vfx3dDoc.Volume, grid = Grid,
        local = Mat4.Mat4, time = Float64, height = Float64, density = Float64, emission = Float64,
        field = Field, material = Scene3d.Material3d, tint = Color }

    // インデックスと UV は同じグリッドから作る。ずれは呼び手の入力エラーとして扱えない。
    def meshOrBug(result: Result[String, Mesh3d.Mesh3d]): Mesh3d.Mesh3d = match result {
        case Ok(mesh) => mesh
        case Err(why) => bug!(why)
    }

    pub def grid(resolution: Int32): Grid =
        let stride = resolution + 1;
        let coordinates = Vector.map(i -> (
            2.0 * Int32.toFloat64(Int32.remainder(i,stride)) / Int32.toFloat64(resolution) - 1.0,
            2.0 * Int32.toFloat64(i / stride) / Int32.toFloat64(resolution) - 1.0),
            Vector.range(0,stride*stride));
        let indices = List.flatMap(i -> {
            let a = i + i / resolution;
            a :: (a+stride) :: (a+1) :: (a+1) :: (a+stride) :: (a+stride+1) :: Nil
        },List.range(0,resolution*resolution)) |> List.toVector;
        let positions = Vector.map(i -> {
            let p = unsafe OutOfBounds { coordinates[i / 3] };
            match Int32.remainder(i,3) { case 0 => fst(p) case 1 => snd(p) case _ => 0.0 }
        },Vector.range(0,stride*stride*3));
        let normal = Vector.map(i -> if (Int32.remainder(i,3) == 2) -1.0 else 0.0,Vector.range(0,stride*stride*3));
        let result = Mesh3d.fromArrays({positions = positions, normals = normal, colors = Vector.map(_ -> 1.0,normal), indices = indices, skin = None});
        { coordinates = coordinates, mesh = meshOrBug(result) }

    /// 回転した局所座標から、同じ流れに沿う大きなひだと細い筋をサンプルする。
    pub def flowField(cfg: Vfx3dDoc.Volume, rotation: Float64, seed: Int32): Field =
        let phase = Int32.toFloat64(Int32.remainder(seed,257)) * 0.013;
        (p,time) -> {
            let h = p#y;
            let radius = Curve.piecewiseLinear(cfg#radius,h);
            let r = Num.sqrt(p#x*p#x + p#z*p#z);
            if (radius <= 1.0e-6 or r >= radius) {density = 0.0, emission = 0.0}
            else {
                let radial = r / radius;
                let turn = rotation + cfg#twist*h + phase;
                let x = (p#x * Num.cos(turn) + p#z * Num.sin(turn)) / radius;
                let z = (p#z * Num.cos(turn) - p#x * Num.sin(turn)) / radius;
                let freq = cfg#frequency;
                let bend = Num.sin(3.9*x + 2.1*z + 4.0*h - 0.7*time);
                let band = 0.5 + 0.5*Num.sin(freq*(2.3*x + 0.9*z) + 1.7*bend + 2.7*h);
                let fine = 0.5 + 0.5*Num.sin(freq*(6.5*x - 2.3*z) + 2.1*bend + 4.5*h - 0.55*time);
                let edge = Num.smoothFalloff((radial - (0.60 + 0.14*band + 0.08*fine)) / 0.20);
                let tip = 0.77 + 0.13*band + 0.10*fine;
                let top = Num.smoothFalloff((h-tip+0.24)/0.24);
                let density = edge * top * (0.08 + 0.72*band*band + 0.24*fine) * Curve.piecewiseLinear(cfg#densityByHeight,h);
                {density = density, emission = Num.clamp01(0.12 + 0.70*band*band + 0.24*fine*fine - 0.13*radial)}
            }
        }

    def extent(axis: Vec3.Vec3, half: Vec3.Vec3): Float64 =
        Float64.abs(axis#x)*half#x + Float64.abs(axis#y)*half#y + Float64.abs(axis#z)*half#z

    def alphaAt(density: Float64, step: Float64): Float64 =
        unchecked_cast(0.0 - Math.expm1(0.0-density*step) as _ \ {})

    pub def instances(frame: Frame, cam: Camera3d.Camera3d, frustum: Frustum.Frustum): List[Scene3d.Instance3d] =
        let size = frame#settings#size;
        let low = Vec3.v3(0.0-0.5*size#x,0.0,0.0-0.5*size#z);
        let high = Vec3.v3(0.5*size#x,frame#height,0.5*size#z);
        if (frame#height <= 1.0e-6 or frame#density <= 0.0 or not Frustum.intersectsBox(frustum,low,high,frame#local)) Nil else {
            let half = Vec3.v3(size#x*0.5,frame#height*0.5,size#z*0.5);
            let local = frame#local;
            let axisX = Mat4.applyDir(local,Vec3.v3(1.0,0.0,0.0));
            let axisY = Mat4.applyDir(local,Vec3.v3(0.0,1.0,0.0));
            let axisZ = Mat4.applyDir(local,Vec3.v3(0.0,0.0,1.0));
            let toLocal = v -> Vec3.v3(Vec3.dot(v,axisX),Vec3.dot(v,axisY),Vec3.dot(v,axisZ));
            let right = Camera3d.right(cam);
            let up = Camera3d.up(cam);
            let forward = Camera3d.forward(cam);
            let f = toLocal(forward);
            let r = toLocal(right);
            let u = toLocal(up);
            let ex = extent(r,half);
            let ey = extent(u,half);
            let center = Mat4.apply(local,Vec3.v3(0.0,half#y,0.0));
            let eyeToCenter = Vec3.sub(center,cam#eye);
            let depth = Vec3.dot(eyeToCenter,forward);
            let centerX = Vec3.dot(eyeToCenter,right);
            let centerY = Vec3.dot(eyeToCenter,up);
            let ez = extent(f,half);
            let nearFace = Float64.max(0.0-ez,cam#near-depth);
            let farFace = Float64.min(ez,cam#far-depth);
            let count = frame#settings#slices;
            let step = (farFace-nearFace)/Int32.toFloat64(count);
            let basis = Mat4.ofLinearRows(Vec3.v3(right#x*ex,up#x*ey,forward#x),
                                           Vec3.v3(right#y*ex,up#y*ey,forward#y),
                                           Vec3.v3(right#z*ex,up#z*ey,forward#z));
            let mat = Scene3d.withEmissionIntensity(frame#emission,frame#material);
            let grid = frame#grid;
            let field = frame#field;
            if (step <= 0.0) Nil else List.filterMap(i -> {
                let z = farFace - (Int32.toFloat64(i)+0.5)*step;
                let origin = Vec3.mul(f,z);
                let values = Vector.map(xy -> {
                    let p = Vec3.add(origin,Vec3.add(Vec3.mul(r,ex*fst(xy)),Vec3.mul(u,ey*snd(xy))));
                    let normalized = Vec3.v3(p#x/half#x,0.5+0.5*p#y/half#y,p#z/half#z);
                    if (normalized#y < 0.0 or normalized#y > 1.0 or Float64.abs(normalized#x)>1.0 or Float64.abs(normalized#z)>1.0) (0.0,0.0)
                    else {
                        let value = field(normalized,frame#time);
                        if (Float64.isNan(value#density) or Float64.isInfinite(value#density) or
                            Float64.isNan(value#emission) or Float64.isInfinite(value#emission)) (0.0,0.0) else {
                        let dx = (centerX+ex*fst(xy))/(depth+z);
                        let dy = (centerY+ey*snd(xy))/(depth+z);
                        let rayStep = step*Num.sqrt(1.0+dx*dx+dy*dy);
                        (alphaAt(Float64.max(0.0,value#density)*frame#density,rayStep),Num.clamp01(value#emission))
                        }
                    }
                },grid#coordinates);
                if (not Vector.exists(v -> fst(v) > 1.0e-6,values)) None else {
                    let uvs = Vector.map(k -> {
                        let v = unsafe OutOfBounds { values[k/2] };
                        if (Int32.remainder(k,2) == 0) fst(v) else snd(v)
                    },Vector.range(0,2*Vector.length(values)));
                    let mesh = meshOrBug(Mesh3d.withUvs(uvs,grid#mesh));
                    let world = Mat4.mul(Mat4.translate(Vec3.add(center,Vec3.mul(forward,z))),basis);
                    Some(Scene3d.meshInstance(mesh,world) |> Scene3d.withMaterial(mat) |> Scene3d.withTint(frame#tint) |> Scene3d.withInstanceCastShadows(false) |> Scene3d.withName("${frame#name}/${i}"))
                }
            },List.range(0,count))
        }
}
