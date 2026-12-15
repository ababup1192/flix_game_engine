// Mesh3dShapes — 箱・円柱・円錐・床の板を、多角形の列（Mesh3d.fromPolygons へ渡す形）で作る（純粋）。座標の約束は scene3d/Scene3d.flix の頭。
// 形は原点が中心（y も真ん中で、底ではない）・Y 上・左手系・外から見て時計回りが表。置き場所は呼ぶ側が transformed か Transform3d で決める。

/// 組み込みの形（プリミティブ）の多角形の列。Unity の CreatePrimitive・Godot の BoxMesh / CylinderMesh / PlaneMesh・Bevy の Cuboid / Cylinder / Cone に当たる。
pub mod Mesh3dShapes {

    /// 外向きの面 1 枚。c = 面の真ん中・a と b = 面の中で真ん中から辺の真ん中へ向かう半分の長さのベクトル。b × a が外を向くように渡す。
    def face(c: Vec3.Vec3, a: Vec3.Vec3, b: Vec3.Vec3, color: Color): Mesh3d.Polygon =
        { points = Vec3.sub(Vec3.sub(c, a), b) :: Vec3.add(Vec3.sub(c, a), b) :: Vec3.add(Vec3.add(c, a), b) :: Vec3.sub(Vec3.add(c, a), b) :: Nil,
          color = color }

    /// 箱（size = x・y・z の長さ）。原点が中心で、x は ±size.x/2・y は ±size.y/2・z は ±size.z/2。
    /// 底を地面（y = 0）に置くなら `Mesh3dShapes.transformed(Mat4.translate(Vec3.v3(0.0, size.y / 2.0, 0.0)), Mesh3dShapes.box(size, color))`。
    pub def box(size: Vec3.Vec3, color: Color): List[Mesh3d.Polygon] =
        let hx = Vec3.v3(size#x / 2.0, 0.0, 0.0);
        let hy = Vec3.v3(0.0, size#y / 2.0, 0.0);
        let hz = Vec3.v3(0.0, 0.0, size#z / 2.0);
        face(hy, hx, hz, color) ::
        face(Vec3.mul(hy, -1.0), hz, hx, color) ::
        face(hx, hz, hy, color) ::
        face(Vec3.mul(hx, -1.0), hy, hz, color) ::
        face(hz, hy, hx, color) ::
        face(Vec3.mul(hz, -1.0), hx, hy, color) :: Nil

    /// 円周の i 番目（0 以上 n 未満）の点。y = 高さ・r = 半径。i が増えると +X から +Z へ回る。
    def ringPoint(r: Float64, y: Float64, n: Int32, i: Int32): Vec3.Vec3 =
        let angle = Num.tau() * Int32.toFloat64(i) / Int32.toFloat64(n);
        Vec3.v3(r * Num.cos(angle), y, r * Num.sin(angle))

    /// 円柱（下の半径 radius・上の半径 radiusTop・高さ height・横の分割 segments で、3 より小さければ 3）。原点が中心で y は ±height/2。
    /// radiusTop = 0 なら円錐（上が尖る）・radius と radiusTop が違えば円錐台。0 でない側には蓋が付く。多角形は横が segments 枚と、蓋が 1 枚ずつ。
    /// 下向きの錐は radius = 0 にするか、cone を 180° 回して使う（transformed に Mat4.rotateX の半周。鏡（scale -1）は巻きが反るので使わない）。
    /// 底を地面（y = 0）に置くなら `Mesh3dShapes.transformed(Mat4.translate(Vec3.v3(0.0, height / 2.0, 0.0)), Mesh3dShapes.cylinder(...))`。
    pub def cylinder(radius: Float64, radiusTop: Float64, height: Float64, segments: Int32, color: Color): List[Mesh3d.Polygon] =
        let n = if (segments < 3) 3 else segments;
        let rb = if (radius < 0.0) 0.0 else radius;
        let rt = if (radiusTop < 0.0) 0.0 else radiusTop;
        let h = height / 2.0;
        let next = i -> if (i + 1 == n) 0 else i + 1;
        let low = i -> ringPoint(rb, 0.0 - h, n, i);
        let high = i -> ringPoint(rt, h, n, i);
        let steps = List.range(0, n);
        if (rb <= 0.0 and rt <= 0.0) Nil
        else {
            let sides = List.map(i -> {
                let pts = if (rt <= 0.0) low(i) :: Vec3.v3(0.0, h, 0.0) :: low(next(i)) :: Nil
                          else if (rb <= 0.0) Vec3.v3(0.0, 0.0 - h, 0.0) :: high(i) :: high(next(i)) :: Nil
                          else low(i) :: high(i) :: high(next(i)) :: low(next(i)) :: Nil;
                { points = pts, color = color }
            }, steps);
            let top = if (rt <= 0.0) Nil else { points = List.reverse(List.map(high, steps)), color = color } :: Nil;
            let bottom = if (rb <= 0.0) Nil else { points = List.map(low, steps), color = color } :: Nil;
            List.append(sides, List.append(top, bottom))
        }

    /// 円錐（底の半径 radius・高さ height）。cylinder の radiusTop = 0。原点が中心で、先が +height/2・底が -height/2。
    pub def cone(radius: Float64, height: Float64, segments: Int32, color: Color): List[Mesh3d.Polygon] =
        cylinder(radius, 0.0, height, segments, color)

    /// 床の板（上向き・y = 0・size.x が X の長さ・size.y が Z の長さ）。原点が中心。上からだけ見える（裏は描かれない）。
    pub def plane(size: Vec2.Vec2, color: Color): List[Mesh3d.Polygon] =
        face(Vec3.zero(), Vec3.v3(size#x / 2.0, 0.0, 0.0), Vec3.v3(0.0, 0.0, size#y / 2.0), color) :: Nil

    /// 多角形の列を行列 m で動かす（移動・回転・拡大縮小。塔 = 箱 + 錐のように、複数の形を 1 つの Mesh3d にまとめる時に使う）。
    /// 行列式が負（鏡。scale の 1 つが負）の時は、頂点の並びを逆にして外向きを保つ。
    pub def transformed(m: Mat4.Mat4, polys: List[Mesh3d.Polygon]): List[Mesh3d.Polygon] =
        let ex = Mat4.applyDir(m, Vec3.v3(1.0, 0.0, 0.0));
        let ey = Mat4.applyDir(m, Vec3.v3(0.0, 1.0, 0.0));
        let ez = Mat4.applyDir(m, Vec3.v3(0.0, 0.0, 1.0));
        let isMirror = Vec3.dot(ex, Vec3.cross(ey, ez)) < 0.0;
        List.map(p -> {
            let moved = List.map(q -> Mat4.apply(m, q), p#points);
            { points = if (isMirror) List.reverse(moved) else moved, color = p#color }
        }, polys)

    type alias Rim = { a = Vec3.Vec3, b = Vec3.Vec3, start = Vec3.Vec3, end = Vec3.Vec3, color = Color, id = Int32 }

    def centerOf(points: List[Vec3.Vec3]): Vec3.Vec3 =
        Vec3.mul(List.foldLeft(Vec3.add, Vec3.v3(0.0, 0.0, 0.0), points), 1.0 / Int32.toFloat64(List.length(points)))

    def samePoint(a: Vec3.Vec3, b: Vec3.Vec3): Bool =
        a#x == b#x and a#y == b#y and a#z == b#z

    def oppositeOf(e: Rim, edges: List[Rim]): List[Rim] =
        List.filter(o -> samePoint(e#a, o#b) and samePoint(e#b, o#a), edges)

    /// 閉じた凸多面体 1 個の全辺を面取りする。各面を中心へ縮める割合 amount は 0〜1 未満（例 0.05）。
    /// 共有頂点は同じ座標に揃え、外から見て時計回りで渡す。開いた形・範囲外は元のまま。
    /// 辺数の 2 乗に比例するため、小物を作るときに一度だけ呼び、配置には生成したメッシュを使い回す。
    pub def bevel(amount: Float64, faces: List[Mesh3d.Polygon]): List[Mesh3d.Polygon] =
        if (not (amount > 0.0 and amount < 1.0) or not List.forAll(p -> List.length(p#points) >= 3, faces)) faces
        else {
            let rings = List.zip(List.range(0, List.length(faces)), faces) |> List.map(pair -> {
                let (id, p) = pair;
                let c = centerOf(p#points);
                let inset = x -> Vec3.add(x, Vec3.mul(Vec3.sub(c, x), amount));
                let next = List.drop(1, p#points) ::: List.take(1, p#points);
                List.zip(p#points, next) |> List.map(edge -> {
                    let (a, b) = edge;
                    { a = a, b = b, start = inset(a), end = inset(b), color = p#color, id = id }
                })
            });
            let edges = List.flatMap(r -> r, rings);
            let pairs = List.map(e -> (e, oppositeOf(e, edges)), edges);
            if (not List.forAll(pair -> match pair {
                case (e, o :: Nil) => e#id != o#id
                case _ => false
            }, pairs)) faces
            else {
                let inner = List.map(pair -> {
                    let (p, ring) = pair;
                    { points = List.map(e -> e#start, ring), color = p#color }
                }, List.zip(faces, rings));
                let joins = List.flatMap(pair -> match pair {
                    case (e, o :: Nil) =>
                        let cap = edges |> List.filter(r -> samePoint(r#a, e#a)) |> List.map(r -> r#start) |> centerOf;
                        let strips = if (e#id < o#id)
                            {points = List#{e#end, e#start, o#end}, color = e#color} ::
                            {points = List#{o#end, o#start, e#end}, color = o#color} :: Nil
                            else Nil;
                        {points = List#{o#end, e#start, cap}, color = e#color} :: strips
                    case _ => Nil
                }, pairs);
                inner ::: joins
            }
        }
}
