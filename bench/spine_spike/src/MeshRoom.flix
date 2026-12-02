/// 絵つきの多角形（Render.texturedPolygon）の使い道を 6 つ並べたサンプル部屋を headless で描き出す。
///   ../../bin/flix run --entrypoint MeshRoom.main … debug/mesh_room.gif・debug/frames/mesh_room/*.png
/// 絵は assets/mesh_room/*.png（make mesh-room-art で art_src/mesh_room の codex の絵から縮めて作る）。
/// どの動きも 4 秒で 1 周するので、120 コマの最後と最初がつながる。
mod MeshRoom {
    use fge::{Color, FontAtlas, HeadlessFont, HeadlessRender, PortableMath, RawDraw, Render, Vec2}

    type alias Vert = { pos = Vec2.Vec2, uv = Vec2.Vec2 }

    def scale(): Int32 = 2

    def loopSeconds(): Float64 = 4.0

    def ttfPath(): String = "assets/Xolonium-Regular.ttf"

    def design(): Vec2.Vec2 = { x = 960.0, y = 600.0 }

    /// 絵の名前と大きさ（make mesh-room-art が縮める大きさと同じ）。
    def textures(): List[(String, Int32, Int32)] =
        ("flag", 768, 512) :: ("lake", 768, 512) :: ("slime", 512, 512) ::
        ("ribbon", 768, 256) :: ("card", 512, 768) :: ("glass", 512, 512) :: Nil

    pub def main(): Unit \ IO =
        let font = HeadlessFont.buildAtlas("ui", ttfPath());
        let cfg = { design = design(), scale = scale(), background = Color.rgb8(18, 18, 28),
                    texturePath = textures() |> List.map(match (n, _, _) -> (n, "assets/mesh_room/${n}.png")) |> List.toMap,
                    fontTtf = ttfPath(), fontAtlas = font,
                    outDir = "debug", frameW = 960 * scale(), frameH = 600 * scale(),
                    gifDelayMs = 33, gifFps = 30 | HeadlessRender.defaults() };
        let textureInfoOf = HeadlessRender.imageTextureInfo(textures() |> List.map(match (n, w, h) -> { name = n, width = w, height = h }));
        let times = List.range(0, 120) |> List.map(i -> Int32.toFloat64(i) / 30.0);
        let toCmds = t -> Render.drawWith(textureInfoOf, sceneAt(font, t));
        discard HeadlessRender.renderGif(cfg, times, 1, toCmds, "mesh_room");
        println("描き出しました: debug/mesh_room.gif・debug/frames/mesh_room/")

    def sceneAt(font: FontAtlas, t: Float64): List[Render.PlacedItem] =
        let samples = ("flag  (wave the vertices)", flag) :: ("water  (wobble the uvs)", lake) :: ("slime  (squash and jiggle)", slime) ::
                      ("ribbon trail  (strip along a path)", ribbon) :: ("card flip  (fake perspective)", card) ::
                      ("shatter  (one item per triangle)", shatter) :: Nil;
        let header = Render.textTinted("mesh room  -  Render.texturedPolygon", font, 11.0, Color.rgb8(170, 170, 200), 40)
            |> Render.at({ x = 16.0, y = 9.0 });
        header :: (samples |> List.mapWithIndex((i, s) -> (i, s)) |> List.flatMap(match (i, (title, draw)) -> {
            let origin = { x = 15.0 + Int32.toFloat64(Int32.remainder(i, 3)) * 315.0, y = 30.0 + Int32.toFloat64(i / 3) * 285.0 };
            List.append(panel(font, origin, title), draw(origin, t))
        }))

    /// 1 枠の背景・縁・見出し。
    def panel(font: FontAtlas, o: Vec2.Vec2, title: String): List[Render.PlacedItem] =
        let (w, h) = (300.0, 270.0);
        let bg = Render.vgrad({ x = w, y = h }, { top = Color.rgb8(40, 42, 64), bottom = Color.rgb8(26, 26, 40) }, 0) |> Render.at(o);
        let edge = Color.rgb8(70, 72, 104);
        let corner = (dx, dy) -> ({ x = o#x + dx, y = o#y + dy }: Vec2.Vec2);
        let border = ((corner(0.0, 0.0), corner(w, 0.0)) :: (corner(w, 0.0), corner(w, h)) :: (corner(w, h), corner(0.0, h)) :: (corner(0.0, h), corner(0.0, 0.0)) :: Nil)
            |> List.map(match (a, b) -> RawDraw.lineSeg(a, b, 1.0, edge, 1));
        let label = Render.textTinted(title, font, 9.0, Color.rgb8(200, 200, 230), 40) |> Render.at({ x = o#x + 10.0, y = o#y + 8.0 });
        bg :: label :: border

    /// (cols+1)×(rows+1) の格子の頂点（行ごと）と三角形の番号。f は格子の (u, v) ∈ [0,1]² から頂点を作る。
    def grid(cols: Int32, rows: Int32, f: (Float64, Float64) -> Vert): (List[Vert], Vector[Int32]) =
        let verts = List.range(0, rows + 1) |> List.flatMap(r -> List.range(0, cols + 1) |> List.map(c ->
            f(Int32.toFloat64(c) / Int32.toFloat64(cols), Int32.toFloat64(r) / Int32.toFloat64(rows))));
        let tris = List.range(0, rows) |> List.flatMap(r -> List.range(0, cols) |> List.flatMap(c -> {
            let i = r * (cols + 1) + c;
            i :: (i + 1) :: (i + cols + 1) :: (i + 1) :: (i + cols + 2) :: (i + cols + 1) :: Nil
        })) |> List.toVector;
        (verts, tris)

    def meshItem(texture: String, mesh: (List[Vert], Vector[Int32]), z: Int32): Render.PlacedItem =
        let (verts, tris) = mesh;
        Render.texturedPolygon(texture, verts, tris, z) |> Render.at({ x = 0.0, y = 0.0 })

    def tau(): Float64 = 2.0 * PortableMath.pi()

    def sin(x: Float64): Float64 = PortableMath.sin(x)

    def cos(x: Float64): Float64 = PortableMath.cos(x)

    def v2(x: Float64, y: Float64): Vec2.Vec2 = { x = x, y = y }

    // ---- 1. 旗: 頂点を波で揺らす。竿から離れるほど大きく揺れ、先は少し垂れる ----

    def flag(o: Vec2.Vec2, t: Float64): List[Render.PlacedItem] =
        let (w, h) = (210.0, 140.0);
        let (px, py) = (o#x + 52.0, o#y + 62.0);
        let mesh = grid(16, 8, (u, v) -> {
            let phase = tau() * (u * 1.1 - t * 0.75 + v * 0.12);
            { pos = v2(px + u * w * 0.97 + 4.0 * u * cos(phase), py + v * h + 13.0 * u * sin(phase) + 10.0 * u * u), uv = v2(u, v) }
        });
        let pole = RawDraw.lineSeg(v2(px - 3.0, py - 14.0), v2(px - 3.0, o#y + 258.0), 5.0, Color.rgb8(150, 118, 78), 2);
        let knob = Render.lightAt({ at = v2(px - 3.0, py - 16.0), radius = 9.0, color = Color.rgb8(255, 220, 120), strength = 0.9, z = 4 });
        pole :: knob :: meshItem("flag", mesh, 3) :: Nil

    // ---- 2. 水面: 頂点は動かさず、湖の半分だけ uv を波で揺らす ----

    def lake(o: Vec2.Vec2, t: Float64): List[Render.PlacedItem] =
        let (x0, y0, w, h) = (o#x + 15.0, o#y + 50.0, 270.0, 180.0);
        let mesh = grid(30, 24, (u, v) -> {
            let water = Float64.max(0.0, (v - 0.5) * 2.0);
            let du = 0.012 * water * sin(tau() * (v * 9.0 - t * 0.5));
            let dv = 0.006 * water * sin(tau() * (u * 5.0 + t * 0.75));
            { pos = v2(x0 + u * w, y0 + v * h), uv = v2(u + du, v + dv) }
        });
        meshItem("lake", mesh, 3) :: Nil

    // ---- 3. スライム: 足元を止めたまま縦横に伸び縮みし、上ほど遅れて横に揺れる ----

    def slime(o: Vec2.Vec2, t: Float64): List[Render.PlacedItem] =
        let size = 170.0;
        let (bx, by) = (o#x + 150.0, o#y + 236.0);
        let s = sin(tau() * t);
        let (sx, sy) = (1.0 + 0.13 * s, 1.0 - 0.13 * s);
        let mesh = grid(12, 12, (u, v) -> {
            let lx = (u - 0.5) * size;
            let ly = (v - 1.0) * size * 0.92;
            let height = 1.0 - v;
            let sway = 11.0 * height * height * sin(tau() * (t - 0.18));
            let bulge = 1.0 + 0.10 * s * (1.0 - height) * (1.0 - height);
            { pos = v2(bx + lx * sx * bulge + sway, by + ly * sy), uv = v2(u, v) }
        });
        let shadow = Render.darkAt({ at = v2(bx, by - 16.0), radius = 62.0 * sx, strength = 0.5, z = 2 });
        shadow :: meshItem("slime", mesh, 3) :: Nil

    // ---- 4. 帯の軌跡: 8 の字に動く頭の過去の位置を並べ、太さを先細りにした帯に絵を貼る ----

    def ribbon(o: Vec2.Vec2, t: Float64): List[Render.PlacedItem] =
        let center = v2(o#x + 150.0, o#y + 150.0);
        let headAt = (tt: Float64) -> v2(center#x + 105.0 * sin(tau() * tt / 4.0), center#y + 72.0 * sin(tau() * tt / 2.0));
        let n = 48;
        let points = List.range(0, n + 2) |> List.map(k -> headAt(t - Int32.toFloat64(k) * 0.03)) |> List.toVector;
        let verts = List.range(0, n + 1) |> List.flatMap(k -> {
            let p = Vector.get(k, points);
            let q = Vector.get(k + 1, points);
            let (dx, dy) = (p#x - q#x, p#y - q#y);
            let len = Float64.max(0.0001, PortableMath.sqrt(dx * dx + dy * dy));
            let along = Int32.toFloat64(k) / Int32.toFloat64(n);
            let half = 3.0 + 34.0 * (1.0 - along);
            let (nx, ny) = (0.0 - dy / len * half, dx / len * half);
            { pos = v2(p#x + nx, p#y + ny), uv = v2(along, 0.0) } :: { pos = v2(p#x - nx, p#y - ny), uv = v2(along, 1.0) } :: Nil
        });
        let tris = List.range(0, n) |> List.flatMap(k -> {
            let i = k * 2;
            i :: (i + 1) :: (i + 2) :: (i + 1) :: (i + 3) :: (i + 2) :: Nil
        }) |> List.toVector;
        let head = Vector.get(0, points);
        let glow = Render.lightAt({ at = head, radius = 40.0, color = Color.rgb8(150, 200, 255), strength = 0.8, z = 4 });
        glow :: meshItem("ribbon", (verts, tris), 3) :: Nil

    // ---- 5. カードめくり: 縦の軸で回し、手前ほど大きく写す。裏を向いた間は絵を左右に返して読める向きに ----

    def card(o: Vec2.Vec2, t: Float64): List[Render.PlacedItem] =
        let (cx, cy) = (o#x + 150.0, o#y + 150.0);
        let (w, h) = (120.0, 180.0);
        let turn = t / loopSeconds();
        let angle = tau() * (turn + 0.06 * sin(tau() * turn * 2.0));
        let (c, s) = (cos(angle), sin(angle));
        let focal = 320.0;
        let back = c < 0.0;
        let mesh = grid(8, 12, (u, v) -> {
            let x = (u - 0.5) * w;
            let k = focal / (focal + x * s);
            let fu = if (back) 1.0 - u else u;
            { pos = v2(cx + x * c * k, cy + (v - 0.5) * h * k), uv = v2(fu, v) }
        });
        let shade = 0.55 + 0.45 * Float64.abs(c);
        let tint = Color.rgb(shade, shade, if (back) shade * 1.15 else shade);
        let shadow = Render.darkAt({ at = v2(cx, cy + 112.0), radius = 20.0 + 50.0 * Float64.abs(c), strength = 0.45, z = 2 });
        let (verts, tris) = mesh;
        let item = Render.texturedPolygon("card", verts, tris, 3) |> Render.tinted(tint) |> Render.at(v2(0.0, 0.0));
        shadow :: item :: Nil

    // ---- 6. 割れるガラス: 格子をずらした三角形を 1 枚ずつ外へ飛ばして回し、また元へ戻す ----

    def shatter(o: Vec2.Vec2, t: Float64): List[Render.PlacedItem] =
        let size = 170.0;
        let (x0, y0) = (o#x + 65.0, o#y + 60.0);
        let cells = 6;
        let pointAt = (i: Int32, j: Int32) -> {
            let inner = i > 0 and i < cells and j > 0 and j < cells;
            let (jx, jy) = if (inner) (hash(i, j) - 0.5, hash(j + 17, i + 5) - 0.5) else (0.0, 0.0);
            let u = (Int32.toFloat64(i) + jx * 0.7) / Int32.toFloat64(cells);
            let v = (Int32.toFloat64(j) + jy * 0.7) / Int32.toFloat64(cells);
            { pos = v2(x0 + u * size, y0 + v * size), uv = v2(u, v) }
        };
        let e = burst(wrapLoop(t));
        let center = v2(x0 + size * 0.5, y0 + size * 0.45);
        let flash = Render.lightAt({ at = center, radius = 120.0, color = Color.rgb8(255, 250, 230), strength = 0.9 * flashAt(t), z = 5 });
        let pieces = List.range(0, cells) |> List.flatMap(j -> List.range(0, cells) |> List.flatMap(i -> {
            let a = pointAt(i, j);
            let b = pointAt(i + 1, j);
            let c = pointAt(i + 1, j + 1);
            let d = pointAt(i, j + 1);
            if (Int32.remainder(i + j, 2) == 0) (a, b, c) :: (a, c, d) :: Nil else (a, b, d) :: (b, c, d) :: Nil
        })) |> List.mapWithIndex((k, tri) -> piece(center, e, k, tri));
        flash :: pieces

    /// 三角形 1 枚を重心のまわりに回し、中心から外へ（下へは少し落ちながら）動かす。
    def piece(center: Vec2.Vec2, e: Float64, k: Int32, tri: (Vert, Vert, Vert)): Render.PlacedItem =
        let (a, b, c) = tri;
        let g = v2((a#pos#x + b#pos#x + c#pos#x) / 3.0, (a#pos#y + b#pos#y + c#pos#y) / 3.0);
        let (dx, dy) = (g#x - center#x, g#y - center#y);
        let len = Float64.max(1.0, PortableMath.sqrt(dx * dx + dy * dy));
        let speed = 22.0 + 30.0 * hash(k, 3);
        let (ox, oy) = (dx / len * speed * e, dy / len * speed * e - 22.0 * e + 26.0 * e * e);
        let spin = (hash(k, 11) - 0.5) * 3.0 * e;
        let (cs, sn) = (cos(spin), sin(spin));
        let move = (p: Vert) -> {
            let (rx, ry) = (p#pos#x - g#x, p#pos#y - g#y);
            { pos = v2(g#x + rx * cs - ry * sn + ox, g#y + rx * sn + ry * cs + oy), uv = p#uv }
        };
        Render.texturedPolygon("glass", move(a) :: move(b) :: move(c) :: Nil, Vector#{0, 1, 2}, 3)
            |> Render.at(v2(0.0, 0.0))

    /// 1 周の中の飛び散り具合 0..1: 1.2 秒まで止まり、1 秒で飛び、0.4 秒止まって、1.2 秒で戻る。
    def burst(p: Float64): Float64 =
        if (p < 1.2) 0.0
        else if (p < 2.2) easeOut((p - 1.2) / 1.0)
        else if (p < 2.6) 1.0
        else if (p < 3.8) 1.0 - easeInOut((p - 2.6) / 1.2)
        else 0.0

    /// 割れた瞬間だけ光る（0.25 秒で消える）。
    def flashAt(t: Float64): Float64 =
        let p = wrapLoop(t) - 1.2;
        if (p < 0.0 or p > 0.25) 0.0 else 1.0 - p / 0.25

    def wrapLoop(t: Float64): Float64 = t - loopSeconds() * Float64.floor(t / loopSeconds())

    def easeOut(x: Float64): Float64 = 1.0 - (1.0 - x) * (1.0 - x)

    def easeInOut(x: Float64): Float64 = x * x * (3.0 - 2.0 * x)

    /// 2 つの整数から決まる 0..1 の値（毎コマ同じ並びになるよう乱数を使わない）。
    def hash(i: Int32, j: Int32): Float64 =
        let s = sin(Int32.toFloat64(i) * 12.9898 + Int32.toFloat64(j) * 78.233) * 43758.5453;
        s - Float64.floor(s)
}
