/// 滑らかな頂点法線と UV を持つ曲面。生成はロード時に行い、同じ形はインスタンスで共有する。
pub mod Curve3d {
    pub enum Shape {
        /// Y 軸の周りの輪。radius は中心線まで、thickness は断面の半径。
        case Torus({radius = Float64, thickness = Float64, segments = Int32, sides = Int32})
        /// 開いた折れ線に沿った円管。両端は開く。
        case Tube({path = Vector[Vec3.Vec3], radius = Float64, sides = Int32})
        /// 開いた経路と反時計回りの閉断面（始点の再掲なし）。up は最初の断面の +Y の目安。
        case Sweep({path = Vector[Vec3.Vec3], section = Vector[Vec2.Vec2], up = Vec3.Vec3})
        /// 3D の閉断面を順に結ぶ。各断面は同じ頂点数・同じ巻き順で始点の再掲なし。進行方向を +Z とした XY 面で反時計回り。両端は開く。
        case Loft({sections = Vector[Vector[Vec3.Vec3]]})
        /// (半径, 高さ) を下から上に並べて Y 軸の周りに回転。縁の折り返し可。終点は始点以上の高さ。両端のみ半径 0 可。
        case Lathe({profile = Vector[Vec2.Vec2], segments = Int32})
        /// 原点中心、size は外寸。steps は各面の片側の丸みに割く分割数。
        case RoundedBox({size = Vec3.Vec3, radius = Float64, steps = Int32})
    }

    type alias Sample = {p = Vec3.Vec3, n = Vec3.Vec3}
    type alias Grid = {width = Int32, height = Int32, faces = Int32, poles = Int32, at = (Int32, Int32, Int32) -> Sample}

    def ratio(i: Int32, n: Int32): Float64 = Int32.toFloat64(i) / Int32.toFloat64(n)
    def finite(x: Float64): Bool = not Float64.isNan(x) and not Float64.isInfinite(x)
    def valid(v: Vec3.Vec3): Bool = finite(v#x) and finite(v#y) and finite(v#z)
    def fits(n: Int32, m: Int32): Bool = n >= 3 and m >= 1 and n < 131072 and m < 131072 and n + 1 <= 131072 / (m + 1)

    // WhyNot: 2π の sin の誤差でも継ぎ目の頂点が一致しなくなる。UV だけ 1 にする。
    def circle(i: Int32, n: Int32): Vec2.Vec2 =
        let a = Num.tau() * ratio(Int32.remainder(i, n), n);
        {x = Num.cos(a), y = Num.sin(a)}

    /// 不正な寸法、退化、反転する経路、131072 頂点を超える分割は Err。自己交差の検出はしない。
    pub def build(shape: Shape, color: Color): Result[String, Mesh3d.Mesh3d] =
        match shape {
            case Shape.Torus(t) =>
                if (not fits(t#segments, t#sides) or t#sides < 3 or not (t#radius > t#thickness and t#thickness > 0.0)) Err("Curve3d.Torus: radius > thickness > 0, segments/sides >= 3")
                else grid({width = t#segments, height = t#sides, faces = 1, poles = 0, at = (i, j, _) -> {
                    let a = circle(i, t#segments);
                    let b = circle(j, t#sides);
                    let n = Vec3.v3(a#x * b#x, b#y, a#y * b#x);
                    {p = Vec3.add(Vec3.v3(a#x * t#radius, 0.0, a#y * t#radius), Vec3.mul(n, t#thickness)), n = n}
                }}, color)
            case Shape.Tube(t) =>
                if (not fits(t#sides, Vector.length(t#path) - 1) or not (t#radius > 0.0)) Err("Curve3d.Tube: radius > 0, sides >= 3, path >= 2")
                else {
                    let section = Vector.range(0, t#sides) |> Vector.map(i -> {
                        let c = circle(i, t#sides);
                        {x = t#radius * c#x, y = t#radius * c#y}
                    });
                    sweep({path = t#path, section = section, up = None}, color)
                }
            case Shape.Sweep(s) => sweep({path = s#path, section = s#section, up = Some(s#up)}, color)
            case Shape.Loft(l) =>
                let last = Vector.length(l#sections) - 1;
                let n = if (last < 1) 0 else Vector.length(Vector.get(0, l#sections));
                if (not fits(n, last) or Vector.exists(row -> Vector.length(row) != n, l#sections))
                    Err("Curve3d.Loft: expected at least two sections with equal vertex counts >= 3 within grid limit")
                else {
                    let point = (i, j) -> Vector.get(Int32.remainder(i, n), Vector.get(j, l#sections));
                    grid({width = n, height = last, faces = 1, poles = 0, at = (i, j, _) -> {
                        let around = Vec3.sub(point(i + 1, j), point(i + n - 1, j));
                        let along = Vec3.sub(point(i, Int32.min(last, j + 1)), point(i, Int32.max(0, j - 1)));
                        {p = point(i, j), n = Vec3.normalized(Vec3.cross(around, along))}
                    }}, color)
                }
            case Shape.Lathe(l) =>
                let last = Vector.length(l#profile) - 1;
                let point = i -> Vector.get(i, l#profile);
                let pole = i -> { let p = point(i); if (p#x == 0.0) 1 else 0 };
                if (not fits(l#segments, last) or (point(last))#y < (point(0))#y or Vector.exists(i -> {
                    let a = point(i);
                    let b = point(i + 1);
                    a#x < 0.0 or b#x < 0.0 or (i > 0 and a#x == 0.0) or (a#x == b#x and a#y == b#y)
                }, Vector.range(0, last))) Err("Curve3d.Lathe: invalid profile or segments")
                else grid({width = l#segments, height = last, faces = 1, poles = pole(0) + pole(last), at = (i, j, _) -> {
                    let c = circle(i, l#segments);
                    let a = point(Int32.max(0, j - 1));
                    let b = point(Int32.min(last, j + 1));
                    let q = point(j);
                    let dy = if (q#x == 0.0) 0.0 else b#y - a#y;
                    {p = Vec3.v3(c#x * q#x, q#y, c#y * q#x), n = Vec3.normalized(Vec3.v3(c#x * dy, a#x - b#x, c#y * dy))}
                }}, color)
            case Shape.RoundedBox(b) =>
                let h = Vec3.mul(b#size, 0.5);
                let r = b#radius;
                let k = b#steps;
                if (k < 1 or k > 72 or not (r > 0.0 and h#x > r and h#y > r and h#z > r)) Err("Curve3d.RoundedBox: 0 < radius < min(size)/2, steps 1..72")
                else {
                    let d = 2 * k + 1;
                    let axis = (i, a) -> if (i <= k) r * ratio(i, k) - a else a - r * ratio(d - i, k);
                    let clamp = (x, a) -> Float64.max(r - a, Float64.min(a - r, x));
                    grid({width = d, height = d, faces = 6, poles = 0, at = (i, j, f) -> {
                        let s = if (Int32.remainder(f, 2) == 0) 1.0 else -1.0;
                        let p = if (f < 2) Vec3.v3(s * h#x, axis(i, h#y), axis(j, h#z))
                            else if (f < 4) Vec3.v3(axis(j, h#x), s * h#y, axis(i, h#z))
                            else Vec3.v3(axis(i, h#x), axis(j, h#y), s * h#z);
                        let core = Vec3.v3(clamp(p#x, h#x), clamp(p#y, h#y), clamp(p#z, h#z));
                        let n = Vec3.normalized(Vec3.sub(p, core));
                        {p = Vec3.add(core, Vec3.mul(n, r)), n = n}
                    }}, color)
                }
        }

    def sweep(s: {path = Vector[Vec3.Vec3], section = Vector[Vec2.Vec2], up = Option[Vec3.Vec3]}, color: Color): Result[String, Mesh3d.Mesh3d] =
        let last = Vector.length(s#path) - 1;
        let n = Vector.length(s#section);
        if (not fits(n, last)) Err("Curve3d.Sweep: invalid grid size")
        else {
            let path = j -> Vector.get(j, s#path);
            let q = i -> Vector.get(Int32.remainder(i, n), s#section);
            let edge = i -> Vec3.normalized(Vec3.sub(path(i + 1), path(i)));
            let t = Vector.range(0, last + 1) |> Vector.map(j ->
                if (j == 0) edge(0) else if (j == last) edge(last - 1) else Vec3.normalized(Vec3.add(edge(j - 1), edge(j))));
            let first = Vector.get(0, t);
            let up = match s#up {
                case Some(v) => v
                case None => if (first#y * first#y < 0.81) Vec3.v3(0.0, 1.0, 0.0) else Vec3.v3(1.0, 0.0, 0.0)
            };
            let u = Vec3.normalized(Vec3.cross(up, first));
            let area = Vector.range(0, n) |> Vector.foldLeft((acc, i) -> {
                let a = q(i);
                let b = q(i + 1);
                acc + (a#x * b#y - a#y * b#x)
            }, 0.0);
            if (not (area > 0.0) or Vector.exists(i -> { let a = q(i); let b = q(i + 1); a#x == b#x and a#y == b#y }, Vector.range(0, n)) or
                Vector.exists(i -> Vec3.length(edge(i)) < 0.5 or Vec3.dot(Vector.get(i, t), Vector.get(i + 1, t)) < -0.999999, Vector.range(0, last)) or
                Vector.exists(v -> Vec3.length(v) < 0.5, t) or Vec3.length(u) < 0.5) Err("Curve3d.Sweep: invalid path, up or section")
            else {
                // 最小回転でフレームを運ぶ。毎回 up を使うと垂直な区間で断面が裏返る。
                let (_, _, rev) = Vector.foldLeft((state, b) -> {
                    let (a, x, xs) = state;
                    let v = Vec3.cross(a, b);
                    let w = Vec3.cross(v, x);
                    let y = Vec3.normalized(Vec3.add(Vec3.add(x, w), Vec3.mul(Vec3.cross(v, w), 1.0 / (1.0 + Vec3.dot(a, b)))));
                    (b, y, y :: xs)
                }, (first, u, Nil), t);
                let frames = List.toVector(List.reverse(rev));
                grid({width = n, height = last, faces = 1, poles = 0, at = (i, j, _) -> {
                    let x = Vector.get(j, frames);
                    let y = Vec3.cross(Vector.get(j, t), x);
                    let local = (a, b) -> Vec3.add(Vec3.mul(x, a), Vec3.mul(y, b));
                    let c = q(i);
                    let prev = q(i + n - 1);
                    let next = q(i + 1);
                    {p = Vec3.add(path(j), local(c#x, c#y)), n = Vec3.normalized(local(next#y - prev#y, prev#x - next#x))}
                }}, color)
            }
        }

    def grid(g: Grid, color: Color): Result[String, Mesh3d.Mesh3d] =
        let stride = g#width + 1;
        let count = stride * (g#height + 1);
        let size = count * g#faces;
        let col = i -> Int32.remainder(i, stride);
        let row = i -> Int32.remainder(i, count) / stride;
        let samples = Vector.range(0, size) |> Vector.map(i -> (g#at)(col(i), row(i), i / count));
        let at = i -> Vector.get(i, samples);
        let xyz = f -> Vector.range(0, size * 3) |> Vector.map(i -> {
            let v = f(at(i / 3));
            let k = Int32.remainder(i, 3);
            if (k == 0) v#x else if (k == 1) v#y else v#z
        });
        let tri = (a, b, c) -> {
            let p = at(a);
            let q = at(b);
            let r = at(c);
            let face = Vec3.cross(Vec3.sub(q#p, p#p), Vec3.sub(r#p, p#p));
            let dot = Vec3.dot(face, Vec3.add(p#n, Vec3.add(q#n, r#n)));
            if (dot == 0.0 or not finite(dot)) Nil else if (dot > 0.0) a :: b :: c :: Nil else a :: c :: b :: Nil
        };
        if (Vector.exists(s -> not valid(s#p) or not valid(s#n) or Vec3.length(s#n) < 0.999, samples)) Err("Curve3d: invalid vertex")
        else {
            let indices = List.range(0, size) |> List.flatMap(i ->
                if (col(i) == g#width or row(i) == g#height) Nil
                else List.append(tri(i, i + 1, i + stride), tri(i + stride, i + 1, i + stride + 1))) |> List.toVector;
            let uv = Vector.range(0, size * 2) |> Vector.map(i ->
                if (Int32.remainder(i, 2) == 0) ratio(col(i / 2), g#width) else ratio(row(i / 2), g#height));
            // 回転軸上の端では各区画の片方だけが三角形になる。それ以外の欠落は穴になる。
            let expected = g#width * (2 * g#height * g#faces - g#poles);
            if (expected == 0 or Vector.length(indices) != 3 * expected) Err("Curve3d: degenerate surface")
            else Mesh3d.fromArrays({positions = xyz(s -> s#p), normals = xyz(s -> s#n), colors = xyz(_ -> Vec3.v3(color#r, color#g, color#b)), indices = indices, skin = None})
                |> Result.flatMap(Mesh3d.withUvs(uv))
        }
}
