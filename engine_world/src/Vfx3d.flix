/// 配置時に形を準備し、ローカル時刻から 3D VFX をサンプルする。
pub mod Vfx3d {

    /// 正規化ローカル座標と秒から、単位長さあたりの密度と発光マスクを返す。
    pub type alias VolumeField = Vfx3dVolume.Field

    /// 開始時のワールド位置、XYZ 軸回転（ラジアン）、所有者の ID と乱数種。
    pub type alias Placement = { id = String, position = Vec3.Vec3, rotation = Vec3.Vec3, seed = Int32 }

    /// 呼び手の元シーンと分離した 1 コマ分の描画要素。
    pub type alias Sample = { instances = List[Scene3d.Instance3d], pointLights = List[Scene3d.PointLight], cameraFacing = Set[String], volumes = List[Vfx3dVolume.Frame] }

    type alias Track = { groupId = String, layerId = String, start = Float64, life = Float64, draw = Float64 -> Sample }
    enum Prepared { case Prepared(Float64, List[Track]) }
    /// 配置と投影先を固定した再生データ。前のコマの状態を持たない。
    pub type alias Player = Prepared

    type alias Topology = { indices = Vector[Int32], uvs = Vector[Float64], colors = Vector[Float64], rows = List[(Float64, Float64)] }
    type alias PathFrame = { travel = Vec3.Vec3, radius = Float64, radialSpeed = Float64, angle = Float64, angularSpeed = Float64 }
    type alias Channels = { red = Vfx3dDoc.Scalar, green = Vfx3dDoc.Scalar, blue = Vfx3dDoc.Scalar }

    /// 色カーブを 3 チャンネルに展開するのは配置時の 1 回。
    def channels(keys: List[(Float64, Color)]): Channels =
        { red = List.map(k -> (fst(k), snd(k)#r), keys),
          green = List.map(k -> (fst(k), snd(k)#g), keys),
          blue = List.map(k -> (fst(k), snd(k)#b), keys) }

    def colorAt(c: Channels, u: Float64): Color =
        Color.rgb(Curve.piecewiseLinear(c#red, u), Curve.piecewiseLinear(c#green, u), Curve.piecewiseLinear(c#blue, u))

    // WhyNot: JVM の既定の charset や String.hashCode に依存させない。新しく作った UTF-8 バイト列をその場で畳むだけ。
    def layerSeed(id: String, seed: Int32): Int32 = unsafe { IO, Read[Global] } {
        let bytes = id.getBytes("UTF-8") |> Array.toVector;
        Vector.foldLeft((hash, byte) -> Int32.bitwiseXor(hash, Int32.bitwiseAnd(Int8.toInt32(byte), 255)) * 16777619,
            Int32.bitwiseXor(-2128831035, seed), bytes)
    }

    def white(): Color = Color.rgb(1.0, 1.0, 1.0)
    def empty(): Sample = { instances = Nil, pointLights = Nil, cameraFacing = Set.empty(), volumes = Nil }
    def meshes(xs: List[Scene3d.Instance3d]): Sample = { instances = xs, pointLights = Nil, cameraFacing = Set.empty(), volumes = Nil }

    /// 材質の時計はシーンと独立し、巻き戻しでノイズも同じ位置に戻る。
    def defaultMaterial(mask: ShaderDoc.Field): ShaderDoc.Spec =
        let param = name -> ShaderDoc.Field.Param({ name = name });
        let noise = ShaderDoc.Field.Shift({ dx = param("driftX"), dy = param("driftY"),
            of = ShaderDoc.Field.Fbm({ octaves = 3, scale = 4.8, seed = 17 }) });
        let density = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = mask, b = noise });
        let alpha = ShaderDoc.Field.Smoothstep({ lo = 0.055, hi = 0.49, of = density });
        let shade = ShaderDoc.Shade.Gradient({ field = density, stops =
            (0.0, Color.rgb(0.24, 0.22, 0.21)) :: (0.42, Color.rgb(0.80, 0.76, 0.70)) :: (0.68, white()) :: Nil });
        { name = "vfx3d", cycleRate = 0.0, bindings = Nil, out = ShaderDoc.Out.Fill({ shade = shade, alpha = alpha }) }

    def product(a: ShaderDoc.Field, b: ShaderDoc.Field): ShaderDoc.Field =
        ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Mul, a = a, b = b})

    /// 発光色には instance tint が掛からないので、元の色とカーブを材質内で乗算する。
    def emissionOf(shade: ShaderDoc.Shade): ShaderDoc.Shade =
        let chan = (pick, field, param) -> {
            let scalar = color -> ShaderDoc.Field.Const(pick(color));
            let value = match shade {
                case ShaderDoc.Shade.Solid(c) => scalar(c)
                case ShaderDoc.Shade.Rgb(c) => field(c)
                case ShaderDoc.Shade.Ramp(r) => ShaderDoc.Field.Blend({ a = scalar(r#lo), b = scalar(r#hi),
                    by = ShaderDoc.Field.Un({op = ShaderDoc.UnOp.Sat, of = r#field})})
                case ShaderDoc.Shade.Gradient(g) => match g#stops {
                    case Nil => ShaderDoc.Field.Const(0.0)
                    case (start, first) :: rest =>
                        let f = ShaderDoc.Field.Un({op = ShaderDoc.UnOp.Sat, of = g#field});
                        snd(List.foldLeft((acc, stop) -> {
                            let (pos, c) = stop;
                            (pos, ShaderDoc.Field.Blend({a = snd(acc), b = scalar(c),
                                by = ShaderDoc.Field.Smoothstep({lo = fst(acc), hi = pos, of = f})}))
                        },(start,scalar(first)),rest))
                }
                case ShaderDoc.Shade.Cosine(c) =>
                    let add = (a,b) -> ShaderDoc.Field.Bin({op = ShaderDoc.BinOp.Add, a = a, b = b});
                    let phase = add(product(scalar(c#c),c#field),scalar(c#d));
                    let oscillation = ShaderDoc.Field.Un({op=ShaderDoc.UnOp.Cos, of=product(ShaderDoc.Field.Const(Num.tau()),phase)});
                    add(scalar(c#a),product(scalar(c#b),oscillation))
            };
            product(value, ShaderDoc.Field.Param({name = param}))
        };
        ShaderDoc.Shade.Rgb({r = chan(c -> c#r, f -> f#r, "red"), g = chan(c -> c#g, f -> f#g, "green"),
                             b = chan(c -> c#b, f -> f#b, "blue")})

    def material(custom: Option[ShaderDoc.Spec], blend: Vfx3dDoc.Blend, mask: ShaderDoc.Field): Scene3d.Material3d =
        let spec = match custom {
            case Some(s) => s
            case None => defaultMaterial(mask)
        };
        let ShaderDoc.Out.Fill(fill) = spec#out;
        let alpha = product(fill#alpha,ShaderDoc.Field.Param({name = "opacity"}));
        let m = Scene3d.material({ out = ShaderDoc.Out.Fill({alpha = alpha | fill}) | spec })
            |> Scene3d.withDoubleSided(true) |> Scene3d.withAlphaBlend(true);
        match blend {
            case Vfx3dDoc.Blend.Alpha => m
            case Vfx3dDoc.Blend.Emissive => Scene3d.withEmission(emissionOf(fill#shade),m)
        }

    /// 完全な長方形の端で急に途切れず、幅の指定を長さ方向へ二重に掛けない。
    def ribbonMask(): ShaderDoc.Field =
        let v = ShaderDoc.Field.Uv({axis = ShaderDoc.Axis.V});
        let edge = ShaderDoc.Field.Bin({op=ShaderDoc.BinOp.Min,a=v,b=ShaderDoc.Field.Un({op=ShaderDoc.UnOp.OneMinus,of=v})});
        ShaderDoc.Field.Smoothstep({lo=0.0,hi=0.22,of=edge})

    def disk(): ShaderDoc.Field = ShaderDoc.Field.Disk({ cx = 0.5, cy = 0.5, radius = 0.19, feather = 0.30 })

    def animate(base: Scene3d.Material3d, time: Float64, opacity: Float64, color: Color): Scene3d.Material3d =
        let params = animatedParams(time, opacity, color);
        Scene3d.withParams(params, base)

    def animatedParams(time: Float64, opacity: Float64, color: Color): Map[String, Float64] =
        Map#{ "vfxTime" => time, "driftX" => time * -0.39, "driftY" => time * 0.17, "opacity" => opacity,
                            "red" => color#r, "green" => color#g, "blue" => color#b }

    def meshOrBug(result: Result[String, Mesh3d.Mesh3d]): Mesh3d.Mesh3d = match result {
        case Ok(mesh) => mesh
        case Err(why) => bug!(why)
    }

    def quad(): Mesh3d.Mesh3d =
        let uv = (x, y) -> { x = x, y = y };
        let vertex = (x, y) -> Vec3.v3(x, y, 0.0);
        meshOrBug(Mesh3d.fromTexturedPolygons({ color = white(),
            points = vertex(-0.5,-0.5) :: vertex(0.5,-0.5) :: vertex(0.5,0.5) :: vertex(-0.5,0.5) :: Nil,
            uvs = uv(0.0,0.0) :: uv(1.0,0.0) :: uv(1.0,1.0) :: uv(0.0,1.0) :: Nil } :: Nil))

    /// 一つのリボンの全頂点は同じ時刻の高さ・半径を使う。
    def pathFrame(path: Vfx3dDoc.Path, progress: Float64, seconds: Float64): PathFrame =
        let first = Curve.piecewiseLinear(path#radius, progress);
        let last = Curve.piecewiseLinear(path#endRadius, progress);
        let height = Curve.piecewiseLinear(path#height, progress);
        { travel = Vec3.add(path#travel,Vec3.v3(0.0,height,0.0)), radius = first, radialSpeed = last-first,
          angle = Num.tau()*(path#phase + path#spin*seconds), angularSpeed = Num.tau()*path#turns }

    def radialAt(path: PathFrame, u: Float64): Vec3.Vec3 =
        let angle = path#angle + path#angularSpeed*u;
        Vec3.v3(Num.cos(angle),0.0,Num.sin(angle))

    def pathPoint(path: PathFrame, radial: Vec3.Vec3, u: Float64): Vec3.Vec3 =
        Vec3.add(Vec3.mul(path#travel, u),Vec3.mul(radial, path#radius + u*path#radialSpeed))

    def pathAt(path: Vfx3dDoc.Path, progress: Float64, seconds: Float64, u: Float64): Vec3.Vec3 =
        let frame = pathFrame(path,progress,seconds);
        pathPoint(frame,radialAt(frame,u),u)

    def topology(count: Int32, width: Vfx3dDoc.Scalar): Topology =
        let rows = List.range(0, count + 1) |> List.map(i -> {
            let u = Int32.toFloat64(i) / Int32.toFloat64(count);
            (u, 0.5 * Curve.piecewiseLinear(width, u))
        });
        let indices = List.range(0, count) |> List.flatMap(i -> {
            let a = 2 * i;
            a :: (a + 2) :: (a + 1) :: (a + 1) :: (a + 2) :: (a + 3) :: Nil
        }) |> List.toVector;
        let uvs = List.flatMap(row -> fst(row) :: 0.0 :: fst(row) :: 1.0 :: Nil, rows) |> List.toVector;
        { rows = rows, indices = indices, uvs = uvs, colors = Vector.map(_ -> 1.0, Vector.range(0,6 * (count + 1))) }

    def coords(v: Vec3.Vec3): List[Float64] = v#x :: v#y :: v#z :: Nil

    def nonzero(v: Vec3.Vec3): Bool = v#x != 0.0 or v#y != 0.0 or v#z != 0.0

    def leastParallel(v: Vec3.Vec3): Vec3.Vec3 =
        let x = Float64.abs(v#x); let y = Float64.abs(v#y); let z = Float64.abs(v#z);
        if (x <= y and x <= z) Vec3.v3(1.0,0.0,0.0)
        else if (y <= z) Vec3.v3(0.0,1.0,0.0) else Vec3.v3(0.0,0.0,1.0)

    def shortestRotation(a: Vec3.Vec3, b: Vec3.Vec3, reversal: Vec3.Vec3): Mat4.Mat4 =
        let cross = Vec3.cross(a, b);
        let w = 1.0 + Vec3.dot(a, b);
        if (w < 1.0e-10) Quat.toMat4(Quat.fromAxisAngle(reversal, Num.tau() * 0.5))
        else Quat.toMat4(Quat.normalized({x = cross#x, y = cross#y, z = cross#z, w = w}))

    def spatialOffsets(keys: Vfx3dDoc.VectorCurve, rows: List[(Float64, Float64)]): Option[Vector[Vec3.Vec3]] =
        let (changed, xs, ys, zs) = List.foldRight((key, curves) -> {
            let (u, v) = key;
            let (active, x, y, z) = curves;
            (active or nonzero(v), (u,v#x) :: x, (u,v#y) :: y, (u,v#z) :: z)
        }, (false, Nil, Nil, Nil), keys);
        if (not changed) None else Some(List.map(row -> {
            let u = fst(row);
            Vec3.v3(Curve.piecewiseLinear(xs,u), Curve.piecewiseLinear(ys,u), Curve.piecewiseLinear(zs,u))
        }, rows) |> List.toVector)

    def pathDerivative(frame: PathFrame, u: Float64, radial: Vec3.Vec3): Vec3.Vec3 =
        let angular = Vec3.v3(0.0-radial#z,0.0,radial#x);
        let radius = frame#radius + u*frame#radialSpeed;
        Vec3.add(frame#travel,Vec3.add(Vec3.mul(radial,frame#radialSpeed),Vec3.mul(angular,radius*frame#angularSpeed)))

    def deformedTangents(frame: PathFrame, offsets: Vector[Vec3.Vec3]): Vector[Vec3.Vec3] =
        let count = Vector.length(offsets)-1;
        Vector.map(i -> {
            let u = Int32.toFloat64(i)/Int32.toFloat64(count);
            let left = Int32.max(0,i-1); let right = Int32.min(i+1,count);
            let du = Int32.toFloat64(count)/Int32.toFloat64(right-left);
            let bend = unsafe OutOfBounds { Vec3.mul(Vec3.sub(offsets[right],offsets[left]),du) };
            let d = Vec3.add(pathDerivative(frame,u,radialAt(frame,u)),bend);
            if (Vec3.length(d) < 1.0e-7) Vec3.zero() else Vec3.normalized(d)
        },Vector.range(0,count+1))

    def nearestTangent(xs: Vector[Vec3.Vec3], left: Int32, right: Int32): Vec3.Vec3 =
        if (left < 0 and right >= Vector.length(xs)) Vec3.v3(0.0,1.0,0.0)
        else if (left >= 0 and nonzero(unsafe OutOfBounds { xs[left] })) unsafe OutOfBounds { xs[left] }
        else if (right < Vector.length(xs) and nonzero(unsafe OutOfBounds { xs[right] })) unsafe OutOfBounds { xs[right] }
        else nearestTangent(xs,left-1,right+1)

    def ribbon(top: Topology, offsets: Option[Vector[Vec3.Vec3]], twists: Vector[Float64], path: Vfx3dDoc.Path, progress: Float64, seconds: Float64): Mesh3d.Mesh3d =
        let frame = pathFrame(path,progress,seconds);
        let deformed = Option.map(values -> (values,deformedTangents(frame,values)),offsets);
        let pairs = List.map(entry -> {
            let (i, row) = entry;
            let (u, half) = row;
            let radial = radialAt(frame,u);
            let center = pathPoint(frame,radial,u);
            let angular = Vec3.v3(0.0-radial#z,0.0,radial#x);
            let tangent = Vec3.normalized(pathDerivative(frame,u,radial));
            let up = Vec3.v3(0.0,1.0,0.0);
            let normalHint = if (Float64.abs(frame#travel#y) < 1.0e-7) up else radial;
            let hint = if (Float64.abs(Vec3.dot(tangent,normalHint)) < 0.999999) normalHint else angular;
            let side = Vec3.normalized(Vec3.cross(tangent, hint));
            let (p, direction, widthAxis) = match deformed {
                case None => (center, tangent, side)
                case Some((values,tangents)) =>
                    let baseline = if (Vec3.length(tangent) < 1.0e-7) up else tangent;
                    let directed = nearestTangent(tangents,i,i);
                    let restSide = if (Vec3.length(side) < 1.0e-7)
                        Vec3.normalized(Vec3.cross(baseline, leastParallel(baseline))) else side;
                    let turned = Mat4.applyDir(shortestRotation(baseline, directed, restSide), restSide);
                    (Vec3.add(center,unsafe OutOfBounds { values[i] }), directed, turned)
            };
            let angle = unsafe OutOfBounds { twists[i] };
            let turned = if (angle == 0.0) widthAxis else
                Vec3.add(Vec3.mul(widthAxis,Num.cos(angle)),Vec3.mul(Vec3.cross(direction,widthAxis),Num.sin(angle)));
            let delta = Vec3.mul(turned, half);
            let normal = Vec3.normalized(Vec3.cross(direction, turned));
            (List.append(coords(Vec3.sub(p,delta)), coords(Vec3.add(p,delta))),
             List.append(coords(normal), coords(normal)))
        }, List.zipWithIndex(top#rows));
        let shape = Mesh3d.fromArrays({ positions = List.flatMap(fst, pairs) |> List.toVector,
            normals = List.flatMap(snd, pairs) |> List.toVector, colors = top#colors, indices = top#indices, skin = None });
        meshOrBug(Result.flatMap(Mesh3d.withUvs(top#uvs), shape))

    def placed(mesh: Mesh3d.Mesh3d, transform: Mat4.Mat4, m: Scene3d.Material3d, color: Color, name: String): Scene3d.Instance3d =
        Scene3d.meshInstance(mesh, transform) |> Scene3d.withTint(color) |> Scene3d.withMaterial(m) |> Scene3d.withName(name)

    /// 法線が真上をまたいでも、投影模様の U 軸は配置の回転に従う。
    def decalRight(normal: Vec3.Vec3): Vec3.Vec3 =
        let hint = if (Float64.abs(normal#y) > 0.999) Vec3.v3(0.0,0.0,-1.0) else Vec3.v3(0.0,1.0,0.0);
        Vec3.normalized(Vec3.cross(normal, hint))

    def decalRotation(normal: Vec3.Vec3, world: Mat4.Mat4): Float64 =
        let worldNormal = Vec3.normalized(Mat4.applyDir(world,normal));
        let transformed = Mat4.applyDir(world, decalRight(normal));
        let refRight = decalRight(worldNormal);
        Num.atan2(Vec3.dot(transformed, Vec3.cross(refRight, worldNormal)), Vec3.dot(transformed, refRight)) * 180.0 / Num.pi()

    /// 所有者・配置・投影先を受け取り、静的形状と粒子の出生表を一度だけ作る。
    pub def prepare(spec: Vfx3dDoc.Spec, placement: Placement, targets: List[Scene3d.Instance3d]): Player =
        prepareWithVolumes(spec,placement,targets,Map.empty())

    /// レイヤー ID ごとに独自の密度・発光マスクを渡す。未指定の層は JSON の設定を読む。
    pub def prepareWithVolumes(spec: Vfx3dDoc.Spec, placement: Placement, targets: List[Scene3d.Instance3d],
                               fields: Map[String,VolumeField]): Player =
        let world = Mat4.trs(placement#position, placement#rotation, Vec3.one());
        let plane = quad();
        let box = Mesh3dShapes.box(Vec3.one(), white()) |> Mesh3d.fromPolygons |> Mesh3d.withBoxUvs(1.0);
        let tracks = List.flatMap(group -> List.map(layer -> {
            let local = Mat4.mul(world, Mat4.translate(layer#offset));
            let id = layer#id;
            let name = "${placement#id}/${id}";
            {groupId = group#id, layerId = id, start = layer#start, life = layer#life,
             draw = prepareLayer(layer, local, name, layerSeed(id,placement#seed), targets, plane, box, Map.get(id,fields))}
        }, group#layers), spec#groups);
        Prepared.Prepared(spec#duration, tracks)

    def prepareLayer(layer: Vfx3dDoc.Layer, local: Mat4.Mat4, name: String, seed: Int32,
                     targets: List[Scene3d.Instance3d], plane: Mesh3d.Mesh3d, box: Mesh3d.Mesh3d, field: Option[Vfx3dVolume.Field]): Float64 -> Sample =
        let colors = channels(layer#color);
        let opacityAt = Curve.piecewiseLinear(layer#opacity);
        let position = (time, u) -> pathAt(layer#path, time / layer#life, time, u);
        match layer#kind {
            case Vfx3dDoc.Kind.Volume(cfg) =>
                let grid = Vfx3dVolume.grid(cfg#resolution);
                let stepAlpha = ShaderDoc.Field.Uv({axis = ShaderDoc.Axis.U});
                let heat = ShaderDoc.Field.Uv({axis = ShaderDoc.Axis.V});
                let scatter = ShaderDoc.Shade.Gradient({field = heat, stops =
                    (0.0,Color.darken(cfg#baseColor,0.72)) :: (0.42,Color.darken(cfg#baseColor,0.36)) ::
                    (0.68,cfg#baseColor) :: (1.0,Color.lighten(cfg#baseColor,0.32)) :: Nil});
                let custom = Option.getWithDefault({name = "volume", cycleRate = 0.0, bindings = Nil,
                    out = ShaderDoc.Out.Fill({shade = scatter, alpha = ShaderDoc.Field.Const(1.0)})},layer#material);
                let ShaderDoc.Out.Fill(fill) = custom#out;
                let emission = ShaderDoc.Shade.Gradient({field = heat, stops =
                    (0.0,Color.rgb(0.0,0.0,0.0)) :: (0.52,cfg#hotColor) :: (1.0,Color.rgb(
                        Num.sqrt(cfg#hotColor#r),Num.sqrt(cfg#hotColor#g),Num.sqrt(cfg#hotColor#b))) :: Nil});
                let mat = Scene3d.material({out = ShaderDoc.Out.Fill({alpha = product(fill#alpha,stepAlpha) | fill}) | custom})
                    |> Scene3d.withDoubleSided(true) |> Scene3d.withAlphaBlend(true) |> Scene3d.withEmission(emissionOf(emission));
                time -> {
                    let u = time / layer#life;
                    let tint = colorAt(colors,u);
                    let volume = {id = layer#id, name = name, seed = seed, settings = cfg, grid = grid, time = time,
                        local = Mat4.mul(local,Mat4.translate(position(time,u))), height = cfg#size#y*Curve.piecewiseLinear(cfg#heightScale,u),
                        density = opacityAt(u)*Curve.piecewiseLinear(cfg#density,u), emission = Curve.piecewiseLinear(cfg#emission,u),
                        field = match field {
                            case Some(read) => read
                            case None => Vfx3dVolume.flowField(cfg,Curve.piecewiseLinear(cfg#rotation,u),seed)
                        }, material = animate(mat,time,1.0,tint), tint = tint};
                    {volumes = volume :: Nil | empty()}
                }
            case Vfx3dDoc.Kind.Ribbon(cfg) =>
                let top = topology(cfg#segments, cfg#width);
                let offsets = spatialOffsets(cfg#centerOffset,top#rows);
                let twists = List.map(k -> Curve.piecewiseLinear(cfg#twist,fst(k)),top#rows) |> List.toVector;
                let mat = material(layer#material, cfg#blend, ribbonMask());
                time -> {
                    let u = time / layer#life;
                    let color = colorAt(colors,u);
                    meshes(placed(ribbon(top,offsets,twists,layer#path,u,time), local, animate(mat,time,opacityAt(u),color), color, name) :: Nil)
                }
            case Vfx3dDoc.Kind.Mesh(cfg) =>
                let (shape, mask) = match cfg#shape {
                    case Vfx3dDoc.Shape.Quad => (plane, disk())
                    case Vfx3dDoc.Shape.Box  => (box, ShaderDoc.Field.Const(1.0))
                };
                let mat = material(layer#material, cfg#blend, mask);
                time -> {
                    let u = time / layer#life;
                    let trs = Mat4.trs(position(time,u), Vec3.zero(), cfg#scale);
                    let color = colorAt(colors,u);
                    meshes(placed(shape,Mat4.mul(local,trs),animate(mat,time,opacityAt(u),color),color,name) :: Nil)
                }
            case Vfx3dDoc.Kind.Particles(cfg) =>
                let (shape, mask) = match cfg#shape {
                    case Vfx3dDoc.Shape.Quad => (plane,disk())
                    case Vfx3dDoc.Shape.Box => (box,ShaderDoc.Field.Const(1.0))
                };
                let mat = material(layer#material,cfg#blend,mask);
                let params = Option.map(ShaderDoc.paramNames,layer#material) |> Option.getWithDefault(Nil);
                let (readAge, readRand) = List.foldLeft((used, key) ->
                    (fst(used) or key == "vfxParticleAge", snd(used) or key == "vfxParticleRandom"), (false, false), params);
                let faceCamera = cfg#alignment == Vfx3dDoc.Alignment.Camera;
                let up = Vec3.v3(0.0,1.0,0.0);
                let orient = nonzero(cfg#rotation) or nonzero(cfg#angularVelocity)
                    or cfg#alignment == Vfx3dDoc.Alignment.Velocity or (not faceCamera and nonzero(Vec3.sub(cfg#axis,up)));
                let births = List.range(0,cfg#count) |> List.filterMap(i -> {
                    let born = if (cfg#rate > 0.0) Int32.toFloat64(i) / cfg#rate else 0.0;
                    let life = Float64.min(cfg#particleLife, layer#life - born);
                    if (life <= 0.0) None else {
                        let keyed = ContentHash.fnv1aStep(Int32.toInt64(seed),Int32.toInt64(i));
                        let rand = channel -> {
                            let key = ContentHash.finalize(ContentHash.fnv1aStep(keyed,Int32.toInt64(channel)));
                            Int64.toFloat64(Int64.logicalRightShift(dist = 11,key)) / 4503599627370496.0 - 1.0
                        };
                        let velocity = Vec3.add(cfg#velocity, Vec3.v3(cfg#spread#x * rand(0), cfg#spread#y * rand(1), cfg#spread#z * rand(2)));
                        Some({random = if (readRand) (rand(3) + 1.0) * 0.5 else 0.0, born = born, life = life, origin = position(born,born/layer#life), velocity = velocity, name = "${name}/${i}"})
                    }
                });
                time -> {
                    let items = List.filterMap(p -> {
                    let age = time - p#born;
                    if (age < 0.0 or age >= p#life) None else {
                        let u = age / p#life;
                        let size = Curve.piecewiseLinear(cfg#width,u);
                        let offset = Vec3.add(p#origin, Vec3.add(Vec3.mul(p#velocity, age), Vec3.mul(cfg#accel, 0.5*age*age)));
                        let scale = Vec3.v3(size,size,size);
                        let matrix = if (faceCamera) {
                            let roll = cfg#rotation#z + cfg#angularVelocity#z * age;
                            Mat4.trs(Mat4.apply(local,offset),Vec3.v3(0.0,0.0,roll),scale)
                        } else {
                            let trs = if (not orient) Mat4.trs(offset,Vec3.zero(),scale) else {
                                let v = Vec3.add(p#velocity,Vec3.mul(cfg#accel,age));
                                let direction = if (cfg#alignment == Vfx3dDoc.Alignment.Axis) cfg#axis
                                    else if (Vec3.length(v) >= 1.0e-7) Vec3.normalized(v)
                                    else if (Vec3.length(p#velocity) >= 1.0e-7) Vec3.normalized(p#velocity) else cfg#axis;
                                let basis = shortestRotation(up,direction,Vec3.v3(1.0,0.0,0.0));
                                let initial = Mat4.trs(Vec3.zero(),cfg#rotation,Vec3.one());
                                let spin = Mat4.trs(Vec3.zero(),Vec3.mul(cfg#angularVelocity,age),scale);
                                Mat4.mul(Mat4.translate(offset),Mat4.mul(basis,Mat4.mul(initial,spin)))
                            };
                            Mat4.mul(local,trs)
                        };
                        let color = colorAt(colors,u);
                        let shader = if (not readAge and not readRand) animate(mat,time,opacityAt(u),color) else {
                            let values = animatedParams(time,opacityAt(u),color);
                            let ages = if (readAge) Map.insert("vfxParticleAge",u,values) else values;
                            Scene3d.withParams(if (readRand) Map.insert("vfxParticleRandom",p#random,ages) else ages,mat)
                        };
                        Some(placed(shape,matrix,shader,color,p#name))
                    }
                    },births);
                    let facing = if (faceCamera) List.toSet(List.map(item -> Scene3d.instanceFieldsOf(item)#name,items)) else Set.empty();
                    {cameraFacing = facing | meshes(items)}
                }
            case Vfx3dDoc.Kind.Decal(cfg) =>
                let mat = material(layer#material, Vfx3dDoc.Blend.Alpha, disk());
                let center = Mat4.apply(local,position(0.0,0.0));
                let normal = Vec3.normalized(cfg#normal);
                let decal = {size = cfg#size, rotation = decalRotation(normal,local)
                    | Decal3d.decal(mat,center, Mat4.applyDir(local,normal))};
                let receivers = Decal3d.buildInstances(decal :: Nil,targets) |> List.map(item -> {
                    let fields = Scene3d.instanceFieldsOf(item);
                    (Scene3d.withName("${name}/${fields#name}",item), Option.getWithDefault(mat,fields#material))
                });
                time -> {
                    let u = time / layer#life;
                    let color = colorAt(colors,u);
                    meshes(List.map(pair -> fst(pair) |> Scene3d.withTint(color)
                        |> Scene3d.withMaterial(animate(snd(pair),time,opacityAt(u),color)), receivers))
                }
            case Vfx3dDoc.Kind.Light(cfg) =>
                time -> {
                    let u = time / layer#life;
                    let light = Scene3d.pointLight(Mat4.apply(local,position(time,u)),cfg#range);
                    {pointLights = {color = colorAt(colors,u),
                        intensity = Curve.piecewiseLinear(cfg#intensity,u)*opacityAt(u) | light} :: Nil | empty()}
                }
        }

    /// ローカル秒と任意のグループまたはレイヤー ID でサンプル。区間は [start,end)。
    pub def sampleAt(player: Player, time: Float64, solo: Option[String]): Sample =
        let Prepared.Prepared(duration, tracks) = player;
        if (not (time >= 0.0 and time < duration)) empty() else
            List.foldRight((track, acc) -> {
                let age = time - track#start;
                if (age >= 0.0 and time < track#start + track#life and
                    (match solo { case None => true case Some(id) => id == track#groupId or id == track#layerId })) {
                    let draw = track#draw;
                    let sampled = draw(age);
                    {instances = List.append(sampled#instances,acc#instances), pointLights = List.append(sampled#pointLights,acc#pointLights),
                     cameraFacing = Set.union(sampled#cameraFacing,acc#cameraFacing), volumes = List.append(sampled#volumes,acc#volumes)}
                } else acc
            }, empty(), tracks)

    /// Timeline から対象のレイヤーの発光倍率を差し替える。
    pub def withVolumeEmission(layerId: String, emission: Float64, sample: Sample): Sample =
        {volumes = List.map(v -> if (v#id == layerId) {emission = Float64.max(0.0,emission) | v} else v,sample#volumes) | sample}

    /// ゲーム側の GLSL と最大サンプル数。実際の刻み数は 1〜192。
    pub type alias RayMaterial = { source = String, steps = Int32 }

    /// WebGPUのボリューム材質。parameters はレイヤーごとの2組のvec4。省略成分は0。
    pub type alias WebGpuRayMaterial = { source = String, steps = Int32, parameters = Vector[Float64] }

    /// 明示された材質をロード時に照合する。材質IDを省いたレイヤーはスライスだけでも再生できる。
    pub def validateWebGpuVolumes(spec: Vfx3dDoc.Spec, registered: Set[String]): Result[String,Unit] =
        let layers = List.flatMap(group -> group#layers,spec#groups);
        List.foldLeft((status, layer) -> Result.flatMap(_ -> match layer#kind {
            case Vfx3dDoc.Kind.Volume(volume) => match volume#materialId {
                case Some(id) if not Set.memberOf(id,registered) => Err("WebGPU volume '${layer#id}': unknown materialId '${id}'")
                case _ => Ok(())
            }
            case _ => Ok(())
        },status),Ok(()),layers)

    /// 登録したレイヤーをWGSLで描画し、他のレイヤーは既存のスライスで描画する。
    pub def applyToWithWebGpuVolumes(sample: Sample, scene: Scene3d.Scene3dCmd, materials: Map[String,WebGpuRayMaterial]): Scene3d.Scene3dCmd =
        applyRayMaterials(sample, scene, Scene3d.RayLanguage.Wgsl, id ->
            Map.get(id,materials) |> Option.map(m -> {
                let values = m#parameters;
                let count = Vector.length(values);
                if (count == 8) m else
                    { parameters = Vector.map(i -> if (i < count) unsafe OutOfBounds { values[i] } else 0.0,Vector.range(0,8)) | m }
            }))

    /// 登録したボリュームだけを OpenGL のレイマーチに渡す。未登録のボリュームは通常のスライスを使う。
    pub def applyToWithRayVolumes(sample: Sample, scene: Scene3d.Scene3dCmd, materials: Map[String,RayMaterial]): Scene3d.Scene3dCmd =
        applyRayMaterials(sample, scene, Scene3d.RayLanguage.Glsl, id ->
            Map.get(id,materials) |> Option.map(m -> { source = m#source, steps = m#steps, parameters = List.toVector(Nil) }))

    def applyRayMaterials(sample: Sample, scene: Scene3d.Scene3dCmd, language: Scene3d.RayLanguage,
                          materialOf: String -> Option[WebGpuRayMaterial]): Scene3d.Scene3dCmd =
        if (List.isEmpty(sample#volumes)) applyTo(sample,scene) else {
            let frustum = Scene3d.frustumOf(scene);
            let (slices, rays) = List.foldRight((v, acc) -> {
                let (rest, draws) = acc;
                match materialOf(Option.getWithDefault(v#id,v#settings#materialId)) {
                    case None => (v :: rest,draws)
                    case Some(material) =>
                        let size = v#settings#size;
                        let low = Vec3.v3(-0.5*size#x,0.0,-0.5*size#z);
                        let high = Vec3.v3(0.5*size#x,v#height,0.5*size#z);
                        if (v#density <= 0.0 or v#height <= 1.0e-6 or not Frustum.intersectsBox(frustum,low,high,v#local)) (rest,draws)
                        else (rest,{name = v#name, source = material#source, language = language, seed = v#seed, parameters = material#parameters, steps = Num.clampInt(1,192,material#steps),
                                    low = low, high = high, world = v#local, time = v#time,
                                    density = v#density, emission = v#emission, tint = v#tint} :: draws)
                }
            },(Nil,Nil),sample#volumes);
            applyTo({volumes = slices | sample},{rayVolumes = List.append(scene#rayVolumes,rays) | scene})
        }

    /// 元シーンの要素を保って 1 コマを合成する。再生位置ごとに元シーンへ適用する。
    pub def applyTo(sample: Sample, scene: Scene3d.Scene3dCmd): Scene3d.Scene3dCmd =
        let items = if (Set.isEmpty(sample#cameraFacing)) sample#instances else {
            let r = Camera3d.right(scene#camera);
            let u = Camera3d.up(scene#camera);
            let f = Camera3d.forward(scene#camera);
            let basis = Mat4.ofLinearRows(Vec3.v3(r#x,u#x,f#x),Vec3.v3(r#y,u#y,f#y),Vec3.v3(r#z,u#z,f#z));
            List.map(item -> {
                let fields = Scene3d.instanceFieldsOf(item);
                if (not Set.memberOf(fields#name,sample#cameraFacing)) item else {
                    let center = Mat4.apply(fields#world,Vec3.zero());
                    let follow = Mat4.mul(Mat4.translate(center),Mat4.mul(basis,Mat4.translate(Vec3.mul(center,-1.0))));
                    Scene3d.withParent(follow,item)
                }
            },sample#instances)
        };
        let composed = if (List.isEmpty(sample#volumes)) items else {
            let frustum = Scene3d.frustumOf(scene);
            List.append(items,List.flatMap(v -> Vfx3dVolume.instances(v,scene#camera,frustum),sample#volumes))
        };
        {instances = List.append(scene#instances,composed), pointLights = List.append(scene#pointLights,sample#pointLights) | scene}
}
