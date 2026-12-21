pub mod Plugin.AssemblyKit {
    use Plugin.Studio3d
    use fge::{App, TextDraw, Mat4, Mesh3d, Num, Color, Vec2, Vec3, RawDraw, Render, Scene3d}

    pub enum View { case Full, Part, Inside }
    pub type alias State = { slot = Int32, view = View, details = Bool }
    pub type alias Part = { slot = Int32, cover = Bool, mesh = Mesh3d.Mesh3d,
                            world = Mat4.Mat4, material = Scene3d.Material3d }
    pub type alias Preview = { subject = Studio3d.Subject, points = List[Vec3.Vec3], instances = List[Scene3d.Instance3d] }
    pub type alias Style = { track = Color, fill = Color, gain = Color, loss = Color, marker = Color }
    pub type alias Comparison = { value = Float64, baseline = Float64, lower = Float64, upper = Float64, preferLow = Bool }

    pub def initial(): State = { slot = 0, view = View.Full, details = false }

    pub def selectSlot(slot: Int32, s: State): State = { slot = slot, view = View.Part | s }

    pub def toggleDetails(s: State): State = { details = not s#details | s }

    /// 左上原点。行の下端は次の行に属する。
    pub def rowAt(p: Vec2.Vec2, area: Studio3d.Frame, count: Int32): Option[Int32] =
        if (count <= 0 or p#x < area#x or p#y < area#y or
            p#x >= area#x + area#width or p#y >= area#y + area#height) None
        else Some(Int32.min(count - 1, Num.floorInt((p#y - area#y) / area#height * Int32.toFloat64(count))))

    pub def visible(s: State, slot: Int32, cover: Bool): Bool = match s#view {
        case View.Full => true
        case View.Part => s#slot == slot
        case View.Inside => not cover
    }

    /// メッシュの再作成を避けるため、選択または構成の変更時に呼び、結果を保持する。
    pub def prepare(s: State, parts: List[Part]): Option[Preview] =
        let items = List.filter(p -> visible(s, p#slot, p#cover), parts);
        fromInstances(List.map(p -> Scene3d.meshInstance(p#mesh, p#world)
            |> Scene3d.withMaterial(p#material), items))

    /// 既存のインスタンスの材質、名前、影設定を保つ。床と背景は含めない。
    pub def fromInstances(instances: List[Scene3d.Instance3d]): Option[Preview] =
        let points = Studio3d.corners(List.map(i -> {
            let f = Scene3d.instanceFieldsOf(i);
            (Mesh3d.bounds(f#mesh), f#world)
        }, instances));
        Studio3d.subjectOf(points) |> Option.map(s -> { subject = s, points = points, instances = instances })

    pub def scene(preview: Preview, size: Vec2.Vec2, area: Studio3d.Frame, orbit: Studio3d.Orbit): Option[Scene3d.Scene3dCmd] =
        Studio3d.fit(preview#points, preview#subject, size, area, orbit)
            |> Option.map(cam -> Studio3d.lighting(preview#subject,
                { instances = preview#instances | Scene3d.scene(cam, size) })
                |> Studio3d.backdrop(Color.rgb8(26, 35, 54)))

    pub def style(): Style =
        { track = Color.rgb8(32, 42, 62), fill = Color.rgb8(197, 214, 235), gain = Color.rgb8(115, 221, 202),
          loss = Color.rgb8(240, 151, 112), marker = Color.rgb8(255, 255, 255) }

    pub def gauge(bar: Studio3d.Frame, c: Comparison, colors: Style, z: Int32): List[Render.PlacedItem] =
        if (bar#width <= 0.0 or bar#height <= 0.0 or c#upper <= c#lower) Nil else {
            let scaled = v -> bar#width * Num.clamp(0.0, 1.0, (v - c#lower) / (c#upper - c#lower));
            let a = scaled(c#baseline);
            let b = scaled(c#value);
            let common = Float64.min(a, b);
            let band = (x, width, color, layer) ->
                if (width <= 0.0) Nil else
                RawDraw.boxAt({ x = bar#x + x + width * 0.5, y = bar#y + bar#height * 0.5 },
                              { x = width, y = bar#height }, color, layer) :: Nil;
            let delta = if (if (c#preferLow) b < a else b > a) colors#gain else colors#loss;
            let marker = RawDraw.lineSeg({ x = bar#x + a, y = bar#y - bar#height * 0.5 },
                                         { x = bar#x + a, y = bar#y + bar#height * 1.5 },
                                         bar#height * 0.32, colors#marker, z + 2);
            band(0.0, bar#width, colors#track, z) ++ band(0.0, common, colors#fill, z + 1) ++
                band(common, Float64.abs(a - b), delta, z + 1) ++ List#{marker}
        }

    pub type alias Stat = { label = String, display = String, comparison = Comparison }
    pub type alias Layout = { slots = Studio3d.Frame, preview = Studio3d.Frame, stats = Studio3d.Frame }

    /// 画面の左に部品、右下にゲージ。詳細表示では右側を数値付きの一覧に使う。
    pub def layout(size: Vec2.Vec2, s: State): Layout =
        let rect = (x, y, w, h) -> { x = x * size#x, y = y * size#y, width = w * size#x, height = h * size#y };
        { slots = rect(0.025, 0.08, 0.235, 0.84),
          preview = if (s#details) rect(0.28, 0.05, 0.39, 0.90) else rect(0.28, 0.04, 0.70, 0.72),
          stats = if (s#details) rect(0.69, 0.08, 0.285, 0.84) else rect(0.635, 0.79, 0.34, 0.18) }

    def label(ctx: App.ViewCtx, text: String, area: Studio3d.Frame, color: Color, z: Int32): Render.PlacedItem =
        let h = Float64.min(area#height * 0.52, area#width * 0.15);
        let w = TextDraw.width(text, ctx#atlas, h);
        let font = if (w > area#width * 0.9) h * area#width * 0.9 / w else h;
        TextDraw.centeredAt({ text = text, atlas = ctx#atlas, size = font, color = color, z = z,
            center = { x = area#x + area#width * 0.5, y = area#y + area#height * 0.5 } })

    def box(r: Studio3d.Frame, c: Color, z: Int32): Render.PlacedItem =
        RawDraw.boxAt({ x = r#x + r#width * 0.5, y = r#y + r#height * 0.5 },
            { x = r#width, y = r#height }, c, z)

    def row(area: Studio3d.Frame, i: Int32, count: Int32): Studio3d.Frame =
        let h = area#height / Int32.toFloat64(count);
        { height = h, y = area#y + h * Int32.toFloat64(i) | area }

    /// rowAt に同じ矩形と行数を渡す。各行の slot は 0 からの連番。
    pub def slots(ctx: App.ViewCtx, area: Studio3d.Frame, names: List[String], s: State, colors: Style, z: Int32): List[Render.PlacedItem] =
        let n = List.length(names);
        List.zipWithIndex(names) |> List.flatMap(pair -> {
            let (i, name) = pair;
            let r = row(area, i, n);
            let active = i == s#slot;
            let bg = { height = r#height * 0.94 | r };
            List#{box(bg, if (active) colors#fill else colors#track, z),
                  label(ctx, name, bg, if (active) colors#track else colors#fill, z + 1)}
        })

    /// 通常は上位 3 行のゲージ、詳細は全行と単位付きの表示値。
    pub def stats(ctx: App.ViewCtx, area: Studio3d.Frame, values: List[Stat], s: State, colors: Style, z: Int32): List[Render.PlacedItem] =
        let shown = if (s#details) values else List.take(3, values);
        let n = List.length(shown);
        List.zipWithIndex(shown) |> List.flatMap(pair -> {
            let (i, stat) = pair;
            let r = row(area, i, n);
            let left = { width = r#width * 0.34 | r };
            let right = { x = r#x + r#width * 0.68, width = r#width * 0.32 | r };
            let bar = { x = r#x + r#width * 0.36, y = r#y + r#height * 0.44,
                        width = r#width * (if (s#details) 0.30 else 0.60), height = r#height * 0.12 };
            let value = if (s#details) List#{label(ctx, stat#display, right, colors#marker, z + 1)} else Nil;
            List#{label(ctx, stat#label, left, colors#fill, z + 1)} ++ gauge(bar, stat#comparison, colors, z) ++ value
        })
}
