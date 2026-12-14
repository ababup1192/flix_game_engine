// MultiMesh2d — 2D の同じ絵を位置の列で何匹も置く物。座標・回転の数え方は Render（回転は 1 周 = 1.0・時計回りが正）と同じ。

/// 同じ絵（の同じ切り出し）を、位置・回転・大きさ・色を 1 匹ずつ変えて何匹も置く物（閉じた型。Godot の MultiMesh を MultiMeshInstance2D で描く形に当たる）。
/// Render.multiMesh2d で木に 1 個の item として置く。1 匹は「中心が (x, y)・切り出し × 大きさ」の絵（Sprite の centered = true と同じ）。
/// 向かない物: 1 匹ずつ選ぶ・1 匹ずつ z を持たせたい物（足元の y で人と入り組む物は Sprite のまま）・当たり判定を持たせたい物（群れは SpatialGrid で自分で持つ）。
/// 3D の MultiMesh3d が `i -> 行列` の関数で受けるのに対し、こちらは位置の列（Vector）で受ける — 群れが位置を列で持っているので、1 匹ずつ record を作らない。
/// 列の長さは xs に合わせる: ys・回転・大きさが短ければ足りない分は既定（0・0・1.0）、長ければ余りは読まない。
pub mod MultiMesh2d {

    /// 中身（engine_world と render_gl の描き手が読む。ゲームは fieldsOf を呼ばず、build・withRotations・withScales・withColors で作る）。
    /// xs・ys = 1 匹ずつの中心・rotations = 1 匹ずつの回転（空なら全部 0）・scales = 1 匹ずつの大きさ（縦横同じ。空なら全部 1.0）・
    /// colors = 1 匹 3 個（sRGB の rgb。絵に掛ける。None なら白）・
    /// positionBounds = 中心の最小と最大を囲む矩形（0 匹は None）・maxScale = 1 匹の大きさの最大（絶対値）。
    pub type alias MultiMesh2dFields = { texture = String, sourceRect = Option[Rect2.Rect2],
                                         xs = Vector[Float64], ys = Vector[Float64],
                                         rotations = Vector[Float64], scales = Vector[Float64],
                                         colors = Option[Vector[Float64]],
                                         positionBounds = Option[Rect2.Rect2], maxScale = Float64 }

    enum MultiMesh2dData { case MultiMesh2dData(MultiMesh2dFields) }

    pub type alias MultiMesh2d = MultiMesh2dData

    /// texture の sourceRect（None は絵の全体）を、xs・ys の位置に 1 匹ずつ置く。位置の境界もここで出す。
    pub def build(texture: String, sourceRect: Option[Rect2.Rect2], xs: Vector[Float64], ys: Vector[Float64]): MultiMesh2d =
        MultiMesh2dData.MultiMesh2dData({ texture = texture, sourceRect = sourceRect, xs = xs, ys = ys,
                                          rotations = Vector.empty(), scales = Vector.empty(), colors = None,
                                          positionBounds = boundsOf(xs, ys), maxScale = 1.0 })

    // 中心の最小と最大を 1 巡で出す。
    // WhyNot: 1 匹ずつの大きさ・絵の寸法をここで足さない — 絵の寸法はこの層では引けず、群れの外形に広げるのは寸法の引ける側（Annotate）の仕事。
    def boundsOf(xs: Vector[Float64], ys: Vector[Float64]): Option[Rect2.Rect2] =
        let n = Vector.length(xs);
        if (n == 0) None
        else region rc {
            let acc = Array#{ Float64.maxValue(), Float64.maxValue(), Float64.minValue(), Float64.minValue() } @ rc;
            growFrom(acc, xs, ys, 0, n);
            let at = (k: Int32) -> Array.get(k, acc);
            Some({ position = { x = at(0), y = at(1) }, size = { x = at(2) - at(0), y = at(3) - at(1) } })
        }

    def growFrom(acc: Array[Float64, r], xs: Vector[Float64], ys: Vector[Float64], i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) () else { growOne(acc, xs, ys, i); growFrom(acc, xs, ys, i + 1, n) }

    // WhyNot: 末尾を呼び出しで終えない — 匹の数だけ回る growFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    @DontInline
    def growOne(acc: Array[Float64, r], xs: Vector[Float64], ys: Vector[Float64], i: Int32): Unit \ Read[r] + Write[r] =
        let x = Vector.get(i, xs);
        let y = valueAt(ys, i, 0.0);
        Array.put(Float64.min(Array.get(0, acc), x), 0, acc);
        Array.put(Float64.min(Array.get(1, acc), y), 1, acc);
        Array.put(Float64.max(Array.get(2, acc), x), 2, acc);
        Array.put(Float64.max(Array.get(3, acc), y), 3, acc);
        ()

    /// 列 v の i 番目（列が短ければ fallback）。
    pub def valueAt(v: Vector[Float64], i: Int32, fallback: Float64): Float64 =
        if (i < Vector.length(v)) Vector.get(i, v) else fallback

    /// 1 匹ずつの回転（1 周 = 1.0・時計回りが正）。短ければ足りない匹は 0。
    pub def withRotations(turns: Vector[Float64], mm: MultiMesh2d): MultiMesh2d =
        let MultiMesh2dData.MultiMesh2dData(r) = mm;
        MultiMesh2dData.MultiMesh2dData({ rotations = turns | r })

    /// 1 匹ずつの大きさ（縦横同じ・絵の切り出しに掛ける倍率）。短ければ足りない匹は 1.0。
    pub def withScales(scales: Vector[Float64], mm: MultiMesh2d): MultiMesh2d =
        let MultiMesh2dData.MultiMesh2dData(r) = mm;
        let n = Vector.length(r#xs);
        let start = if (Vector.length(scales) < n) 1.0 else 0.0;
        MultiMesh2dData.MultiMesh2dData({ scales = scales, maxScale = maxAbs(scales, start) | r })

    def maxAbs(v: Vector[Float64], start: Float64): Float64 =
        region rc {
            let acc = Array#{ start } @ rc;
            maxFrom(acc, v, 0, Vector.length(v));
            Array.get(0, acc)
        }

    def maxFrom(acc: Array[Float64, r], v: Vector[Float64], i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) () else { maxOne(acc, v, i); maxFrom(acc, v, i + 1, n) }

    // WhyNot: 末尾を呼び出しで終えない — maxFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    @DontInline
    def maxOne(acc: Array[Float64, r], v: Vector[Float64], i: Int32): Unit \ Read[r] + Write[r] =
        Array.put(Float64.max(Array.get(0, acc), Float64.abs(Vector.get(i, v))), 0, acc);
        ()

    /// i 匹目の色を colorOf(i) にする（sRGB。絵に掛ける。Sprite の tint と同じ意味）。
    /// 群れ全体の色（Render.tinted）は 1 匹ずつの色を捨てて差し替える — 掛けたい時は colorOf の中で掛ける。
    pub def withColors(colorOf: Int32 -> Color, mm: MultiMesh2d): MultiMesh2d =
        let MultiMesh2dData.MultiMesh2dData(r) = mm;
        let n = Vector.length(r#xs);
        let colors = region rc {
            let a = Array.repeat(rc, n * 3, 0.0);
            putColors(a, colorOf, 0, n);
            Array.toVector(a)
        };
        MultiMesh2dData.MultiMesh2dData({ colors = Some(colors) | r })

    def putColors(a: Array[Float64, r], colorOf: Int32 -> Color, i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) () else { putColor(a, colorOf, i); putColors(a, colorOf, i + 1, n) }

    // WhyNot: 末尾を呼び出しで終えない — 匹の数だけ回る putColors のループが JIT から外れる（docs/performance.md の 13 節）。
    @DontInline
    def putColor(a: Array[Float64, r], colorOf: Int32 -> Color, i: Int32): Unit \ Write[r] =
        let c = colorOf(i);
        Array.put(c#r, i * 3, a);
        Array.put(c#g, i * 3 + 1, a);
        Array.put(c#b, i * 3 + 2, a);
        ()

    /// 中身を読む（engine_world と render_gl の描き手が読む。ゲームは呼ばない）。
    pub def fieldsOf(mm: MultiMesh2d): MultiMesh2dFields =
        let MultiMesh2dData.MultiMesh2dData(r) = mm;
        r
}
