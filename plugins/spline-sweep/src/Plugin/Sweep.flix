pub mod Plugin.Sweep {
    use fge::{Vec3, Color, Mesh3d, Num}

    type alias Knot = (Vec3.Vec3, Float64)
    type alias Ring = { center = Vec3.Vec3, radius = Float64, axis = Vec3.Vec3, u = Vec3.Vec3 }

    def sample(a: Knot, b: Knot, c: Knot, d: Knot, t: Float64): Knot =
        let t2 = t*t;
        let t3 = t*t2;
        let x = Vec3.add(Vec3.mul(fst(a), (-t + 2.0*t2 - t3)*0.5), Vec3.mul(fst(b), 1.0 - 2.5*t2 + 1.5*t3));
        let y = Vec3.add(Vec3.mul(fst(c), (t + 4.0*t2 - 3.0*t3)*0.5), Vec3.mul(fst(d), (t3 - t2)*0.5));
        (Vec3.add(x, y), Float64.max(0.0, snd(b)*(1.0-t) + snd(c)*t))

    def initial(n: Vec3.Vec3): Vec3.Vec3 =
        let up = if (Float64.abs(n#y) < 0.9) Vec3.v3(0.0, 1.0, 0.0) else Vec3.v3(1.0, 0.0, 0.0);
        Vec3.normalized(Vec3.cross(up, n))

    def transport(prev: Ring, n: Vec3.Vec3): Vec3.Vec3 =
        let k = 1.0 + Vec3.dot(prev#axis, n);
        if (k < 0.000001) initial(n)
        else Vec3.normalized(Vec3.sub(prev#u, Vec3.mul(Vec3.add(prev#axis, n), Vec3.dot(prev#u, n)/k)))

    def strip(a: Ring, b: Ring, sides: Int32, c: Color): List[Mesh3d.Polygon] =
        if (a#radius == 0.0 and b#radius == 0.0) Nil else {
            let points = (r: Ring) -> {
                let v = Vec3.cross(r#axis, r#u);
                List.range(0, sides) |> List.map(i -> {
                    let t = 2.0*Num.pi()*Int32.toFloat64(i)/Int32.toFloat64(sides);
                    Vec3.add(r#center, Vec3.add(Vec3.mul(r#u, r#radius*Num.cos(t)), Vec3.mul(v, r#radius*Num.sin(t))))
                }) |> List.toVector
            };
            let p = points(a);
            let q = points(b);
            List.range(0, sides) |> List.map(i -> {
                let j = Int32.modulo(i+1, sides);
                let face = if (a#radius == 0.0) a#center :: Vector.get(j,q) :: Vector.get(i,q) :: Nil
                           else if (b#radius == 0.0) Vector.get(i,p) :: Vector.get(j,p) :: b#center :: Nil
                           else Vector.get(i,p) :: Vector.get(j,p) :: Vector.get(j,q) :: Vector.get(i,q) :: Nil;
                { points = face, color = c }
            })
        }

    def samples(path: List[Knot], steps: Int32): Vector[Knot] =
        let last = List.length(path)-1;
        if (last < 1 or steps < 1) Vector#{} else {
            let knots = List.toVector(path);
            let at = i -> Vector.get(Num.clampInt(0, last, i), knots);
            let endIndex = last*steps;
            List.range(0,endIndex+1) |> List.map(j -> {
                let i = j / steps;
                sample(at(i-1),at(i),at(i+1),at(i+2), Int32.toFloat64(Int32.modulo(j,steps))/Int32.toFloat64(steps))
            }) |> List.toVector
        }

    pub type alias Route = {length = Float64, at = Float64 -> {position = Vec3.Vec3, direction = Vec3.Vec3}}

    /// tube と同じ分割点を通る折れ線。at は全長に対する割合を受け取る。
    pub def route(path: List[(Vec3.Vec3, Float64)], steps: Int32): Option[Route] =
        let points = samples(path, steps);
        let (total, rev) = List.foldLeft((acc, i) -> {
            let (start, parts) = acc;
            let a = fst(Vector.get(i-1, points));
            let b = fst(Vector.get(i, points));
            let delta = Vec3.sub(b, a);
            let size = Vec3.length(delta);
            let finish = start + size;
            if (size == 0.0) acc else
                (finish, {a=a, b=b, direction=Vec3.mul(delta, 1.0/size), start=start, finish=finish} :: parts)
        }, (0.0, Nil), List.range(1, Vector.length(points)));
        if (total <= 0.0 or not Float64.isFinite(total)) None else {
            let parts = List.toVector(List.reverse(rev));
            let at = progress -> {
                let distance = Num.clamp(0.0, 1.0, progress) * total;
                def find(lo, hi) = {
                    let mid = lo + (hi-lo)/2;
                    if (lo == hi) Vector.get(lo, parts)
                    else if (Vector.get(mid, parts)#finish <= distance) find(mid+1, hi)
                    else find(lo, mid)
                };
                let seg = find(0, Vector.length(parts)-1);
                let pos = if (distance >= total) seg#b
                    else Vec3.add(seg#a, Vec3.mul(seg#direction, distance-seg#start));
                {position=pos, direction=seg#direction}
            };
            Some({length=total, at=at})
        }

    /// 各区間を steps 分割。半径は線形補間し、断面は接線に沿って平行移動する。
    pub def tube(path: List[(Vec3.Vec3, Float64)], steps: Int32, sides: Int32, c: Color): List[Mesh3d.Polygon] =
        if (sides < 3) Nil else {
            let seq = samples(path, steps);
            let endIndex = Vector.length(seq)-1;
            let pt = i -> fst(Vector.get(Num.clampInt(0,endIndex,i), seq));
            let rings = List.range(0,endIndex+1) |> List.foldLeft((acc, i) -> {
                let axis = Vec3.normalized(Vec3.sub(pt(i+1),pt(i-1)));
                if (Vec3.length(axis) < 0.5) acc else {
                    let u = match acc {
                        case Nil => initial(axis)
                        case prev :: _ => transport(prev,axis)
                    };
                    { center = pt(i), radius = snd(Vector.get(i,seq)), axis = axis, u = u } :: acc
                }
            }, Nil);
            match rings {
                case Nil => Nil
                case _ :: rest => List.zip(rest,rings) |> List.flatMap(pair -> strip(fst(pair),snd(pair),sides,c))
            }
        }

    /// 頂点ごとの変形。面の色と頂点順を保つ。
    pub def deform(f: Vec3.Vec3 -> Vec3.Vec3, faces: List[Mesh3d.Polygon]): List[Mesh3d.Polygon] =
        List.map(face -> { points = List.map(f, face#points) | face }, faces)

    /// 三角形上の位置を重心座標で指定する。u と v は第 2、第 3 頂点の重み。
    pub def onTriangle(a: Vec3.Vec3, b: Vec3.Vec3, c: Vec3.Vec3, u: Float64, v: Float64): Vec3.Vec3 =
        Vec3.add(Vec3.mul(a, 1.0-u-v), Vec3.add(Vec3.mul(b,u), Vec3.mul(c,v)))

    /// 開いた制御線を Chaikin 法で細分化する。両端は固定。
    def refine(row: List[Vec3.Vec3]): List[Vec3.Vec3] = match row {
        case a :: b :: rest =>
            let edge = (p: Vec3.Vec3, q: Vec3.Vec3) -> Vec3.add(Vec3.mul(p,0.75),Vec3.mul(q,0.25));
            a :: List.flatMap(pair -> {
                let (p,q) = pair;
                edge(p,q) :: edge(q,p) :: Nil
            }, List.zip(row,b :: rest)) |> (points -> List.append(points,List.take(1,List.reverse(row))))
        case _ => row
    }

    def transpose(rows: List[List[Vec3.Vec3]], width: Int32): List[List[Vec3.Vec3]] =
        let vs = List.map(List.toVector,rows);
        List.range(0,width) |> List.map(i -> List.map(row -> Vector.get(i,row),vs))

    def smoothGrid(rows: List[List[Vec3.Vec3]], w: Int32, h: Int32, depth: Int32): List[List[Vec3.Vec3]] =
        if (depth <= 0) rows else {
            let cols = transpose(List.map(refine,rows),w*2);
            smoothGrid(transpose(List.map(refine,cols),h*2),w*2,h*2,depth-1)
        }

    /// 長方形の制御格子から滑らかな面を作る。列方向 × 行方向が表。
    pub def patch(grid: List[List[Vec3.Vec3]], depth: Int32, c: Color): List[Mesh3d.Polygon] = match grid {
        case row :: _ :: _ =>
            let w = List.length(row);
            if (w < 2 or depth < 0 or depth > 6 or List.exists(r -> List.length(r) != w,grid)) Nil else {
                let rows = smoothGrid(grid,w,List.length(grid),depth) |> List.map(List.toVector) |> List.toVector;
                let p = (i: Int32, j: Int32) -> Vector.get(j,Vector.get(i,rows));
                List.range(1,Vector.length(rows)) |> List.flatMap(i ->
                    List.range(1,Vector.length(Vector.get(i,rows))) |> List.map(j ->
                        { points = p(i-1,j-1) :: p(i-1,j) :: p(i,j) :: p(i,j-1) :: Nil, color = c }))
            }
        case _ => Nil
    }

    /// 軸上の位置から隣接する 2 ボーンのウェイトを作る。4 要素形式で Mesh3d.fromArrays に渡せる。
    pub def axialSkin(points: List[Vec3.Vec3], a: Vec3.Vec3, b: Vec3.Vec3, joints: Int32): Option[Mesh3d.SkinWeights] =
        let axis = Vec3.sub(b,a);
        let len2 = Vec3.dot(axis,axis);
        if (len2 <= 1.0e-12 or joints < 2 or joints > 64) None else {
            let spans = points |> List.map(p -> {
                let t = Num.clamp(0.0,1.0,Vec3.dot(Vec3.sub(p,a),axis)/len2)*Int32.toFloat64(joints-1);
                let lo = Int32.min(joints-2,Float64.truncateToInt32(t));
                (lo,t-Int32.toFloat64(lo))
            });
            Some({ joints = List.flatMap(pair -> fst(pair) :: (fst(pair)+1) :: 0 :: 0 :: Nil,spans) |> List.toVector,
                   weights = List.flatMap(pair -> (1.0-snd(pair)) :: snd(pair) :: 0.0 :: 0.0 :: Nil,spans) |> List.toVector })
        }
}
