/// 時刻 t の骨の姿勢と、描く絵の並び（Spine の座標・y が上・角度は度で反時計回り）を計算する。
mod SpinePose {
    use fge::{Color, PortableMath}
    use SpineDoc.{Animation, Attachment, Bone, BoneTimeline, Curve, Key1, Key2, MeshAttachment, MeshVertices, RegionAttachment, Skeleton}

    /// 骨の座標から skeleton の座標への写し（2x2 の行列と平行移動）。
    pub type alias Affine = { a = Float64, b = Float64, c = Float64, d = Float64, x = Float64, y = Float64 }

    /// 描く絵 1 枚。path は atlas の region 名・order は slot の並びの位置。
    pub type alias Part = { path = String, shape = Shape, color = Color, alpha = Float64, order = Int32 }

    /// 絵の置き方（どちらも skeleton の座標）。Quad は回して伸ばした四角、Mesh は頂点を動かした三角形の列。
    pub enum Shape {
        case Quad({ center = { x = Float64, y = Float64 }, rotation = Float64, scaleX = Float64, scaleY = Float64, width = Float64, height = Float64 })
        // points と uvs（region の 0..1）は同じ数・同じ順
        case Mesh({ points = List[{ x = Float64, y = Float64 }], uvs = List[{ x = Float64, y = Float64 }], triangles = Vector[Int32] })
    }

    /// アニメの t 秒目の絵の並び（slot の順）。t はアニメの長さで巻き戻す。
    pub def partsAt(skeleton: Skeleton, animation: Option[Animation], t: Float64): List[Part] =
        let local = skeleton#bones |> List.mapWithIndex((i, b) -> (i, b)) |> List.toMap;
        let (posed, shown) = match animation {
            case None       => (local, setupAttachments(skeleton))
            case Some(anim) =>
                let tt = wrapTime(anim, t);
                (anim#bones |> List.foldLeft((m, tl) -> applyBone(tt, tl, m), local),
                 anim#attachments |> List.foldLeft((m, sk) -> applyAttachment(tt, sk, m), setupAttachments(skeleton)))
        };
        let alphas = match animation {
            case None       => Map.empty()
            case Some(anim) =>
                let tt = wrapTime(anim, t);
                anim#alphas |> List.map(match (i, keys) -> (i, sample(tt, 1.0, keys))) |> List.toMap
        };
        let world = worldOf(skeleton#bones |> List.size, posed);
        skeleton#slots |> List.mapWithIndex((i, slot) -> (i, slot)) |> List.filterMap(match (i, slot) ->
            forM (
                name   <- Map.get(i, shown) |> Option.flatten;
                attached <- Map.get((slot#name, name), skeleton#attachments);
                bone   <- Map.get(slot#bone, world)
            ) yield { path = pathOf(attached), shape = shapeOf(world, bone, attached), color = slot#color,
                      alpha = Map.get(i, alphas) |> Option.getWithDefault(slot#alpha), order = i })

    def pathOf(attached: Attachment): String = match attached {
        case Attachment.Region(r) => r#path
        case Attachment.Mesh(m)   => m#path
    }

    def shapeOf(world: Map[Int32, Affine], slotBone: Affine, attached: Attachment): Shape = match attached {
        case Attachment.Region(r) => quadOf(slotBone, r)
        case Attachment.Mesh(m)   => Shape.Mesh({ points = meshPoints(world, slotBone, m), uvs = m#uvs, triangles = m#triangles })
    }

    /// mesh の頂点の skeleton の座標。重みなしは slot の骨で写し、重みつきは骨ごとに写した位置を重みで混ぜる。
    def meshPoints(world: Map[Int32, Affine], slotBone: Affine, m: MeshAttachment): List[{ x = Float64, y = Float64 }] = match m#vertices {
        case MeshVertices.Plain(points)     => points |> List.map(p -> apply(slotBone, p))
        case MeshVertices.Weighted(weights) => weights |> List.map(ws -> ws |> List.foldLeft((acc, w) -> {
            let at = apply(Map.get(w#bone, world) |> Option.getWithDefault(identity()), { x = w#x, y = w#y });
            { x = acc#x + at#x * w#weight, y = acc#y + at#y * w#weight }
        }, { x = 0.0, y = 0.0 }))
    }

    def apply(m: Affine, p: { x = Float64, y = Float64 }): { x = Float64, y = Float64 } =
        { x = m#a * p#x + m#b * p#y + m#x, y = m#c * p#x + m#d * p#y + m#y }

    /// t をアニメの長さで巻き戻す（長さ 0 のアニメはいつも 0 秒目）。
    def wrapTime(anim: Animation, t: Float64): Float64 =
        if (anim#duration > 0.0) t - anim#duration * Float64.floor(t / anim#duration) else 0.0

    def setupAttachments(skeleton: Skeleton): Map[Int32, Option[String]] =
        skeleton#slots |> List.mapWithIndex((i, s) -> (i, s#attachment)) |> List.toMap

    // ---- タイムラインを当てる ----

    /// rotate と translate は setup の値に足し、scale は setup の値に掛ける（Spine 4.x の決まり）。
    def applyBone(t: Float64, timeline: BoneTimeline, bones: Map[Int32, Bone]): Map[Int32, Bone] = match timeline {
        case BoneTimeline.Rotate(i, keys)    =>
            Map.adjust(b -> { rotation = b#rotation + sample(t, 0.0, keys) | b }, i, bones)
        case BoneTimeline.Translate(i, keys) =>
            Map.adjust(b -> { x = b#x + sample(t, 0.0, xKeys(keys)), y = b#y + sample(t, 0.0, yKeys(keys)) | b }, i, bones)
        case BoneTimeline.Scale(i, keys)     =>
            Map.adjust(b -> { scaleX = b#scaleX * sample(t, 1.0, xKeys(keys)), scaleY = b#scaleY * sample(t, 1.0, yKeys(keys)) | b }, i, bones)
    }

    def xKeys(keys: List[Key2]): List[Key1] = keys |> List.map(k -> { time = k#time, value = k#x, curve = k#curveX })

    def yKeys(keys: List[Key2]): List[Key1] = keys |> List.map(k -> { time = k#time, value = k#y, curve = k#curveY })

    /// 最後に時刻を過ぎたキーの絵。最初のキーより前は setup のまま。
    def applyAttachment(t: Float64, slotKeys: (Int32, List[SpineDoc.AttachmentKey]), shown: Map[Int32, Option[String]]): Map[Int32, Option[String]] =
        let (slot, keys) = slotKeys;
        match keys |> List.takeWhile(k -> k#time <= t) |> List.last {
            case Some(k) => Map.insert(slot, k#name, shown)
            case None    => shown
        }

    /// キーの列の t の値。最初のキーより前は最初の値、最後のキーより後は最後の値。
    def sample(t: Float64, default: Float64, keys: List[Key1]): Float64 =
        let segment = List.zip(keys, List.drop(1, keys)) |> List.find(match (_, k1) -> t < k1#time);
        match (keys, segment) {
            case (Nil, _)               => default
            case (k0 :: _, _) if t <= k0#time => k0#value
            case (_, Some((k0, k1)))    => between(t, k0, k1)
            case (_, None)              => List.last(keys) |> Option.map(k -> k#value) |> Option.getWithDefault(default)
        }

    def between(t: Float64, k0: Key1, k1: Key1): Float64 = match k0#curve {
        case Curve.Stepped  => k0#value
        case Curve.Linear   =>
            let span = k1#time - k0#time;
            if (span <= 0.0) k1#value else k0#value + (k1#value - k0#value) * (t - k0#time) / span
        case Curve.Bezier(c) =>
            let s = solveBezierX(t, k0#time, c#cx1, c#cx2, k1#time);
            cubic(s, k0#value, c#cy1, c#cy2, k1#value)
    }

    def cubic(s: Float64, p0: Float64, p1: Float64, p2: Float64, p3: Float64): Float64 =
        let u = 1.0 - s;
        u * u * u * p0 + 3.0 * u * u * s * p1 + 3.0 * u * s * s * p2 + s * s * s * p3

    /// 時刻の軸は単調に進むので、二分で s を探す（24 回で 1/1600 万の細かさ）。
    def solveBezierX(t: Float64, x0: Float64, x1: Float64, x2: Float64, x3: Float64): Float64 =
        let step = (range, _) -> {
            let (lo, hi) = range;
            let mid = (lo + hi) * 0.5;
            if (cubic(mid, x0, x1, x2, x3) < t) (mid, hi) else (lo, mid)
        };
        let (lo, hi) = List.range(0, 24) |> List.foldLeft(step, (0.0, 1.0));
        (lo + hi) * 0.5

    // ---- 骨の行列 ----

    /// 親は子より前に並ぶので、頭から 1 巡で全部の骨の行列が決まる。shear と inherit は読まない（いつも normal）。
    def worldOf(count: Int32, bones: Map[Int32, Bone]): Map[Int32, Affine] =
        List.range(0, count) |> List.foldLeft((acc, i) -> match Map.get(i, bones) {
            case None       => acc
            case Some(bone) =>
                let parent = bone#parent |> Option.flatMap(p -> Map.get(p, acc)) |> Option.getWithDefault(identity());
                Map.insert(i, compose(parent, localOf(bone#x, bone#y, bone#rotation, bone#scaleX, bone#scaleY)), acc)
        }, Map.empty())

    def identity(): Affine = { a = 1.0, b = 0.0, c = 0.0, d = 1.0, x = 0.0, y = 0.0 }

    def localOf(x: Float64, y: Float64, degrees: Float64, sx: Float64, sy: Float64): Affine =
        let r = degrees * PortableMath.pi() / 180.0;
        let (cs, sn) = (PortableMath.cos(r), PortableMath.sin(r));
        { a = cs * sx, b = 0.0 - sn * sy, c = sn * sx, d = cs * sy, x = x, y = y }

    def compose(p: Affine, l: Affine): Affine = {
        a = p#a * l#a + p#b * l#c,
        b = p#a * l#b + p#b * l#d,
        c = p#c * l#a + p#d * l#c,
        d = p#c * l#b + p#d * l#d,
        x = p#a * l#x + p#b * l#y + p#x,
        y = p#c * l#x + p#d * l#y + p#y
    }

    /// 骨の行列に絵の置き方を重ね、中心・向き・倍率へ分ける。斜めに潰れた形（親の不揃いな倍率の後の回転）は表せず、軸ごとの長さに丸める。
    def quadOf(bone: Affine, attached: RegionAttachment): Shape =
        let m = compose(bone, localOf(attached#x, attached#y, attached#rotation, attached#scaleX, attached#scaleY));
        Shape.Quad({
            center = { x = m#x, y = m#y },
            rotation = PortableMath.atan2(m#c, m#a) * 180.0 / PortableMath.pi(),
            scaleX = PortableMath.sqrt(m#a * m#a + m#c * m#c),
            scaleY = PortableMath.sqrt(m#b * m#b + m#d * m#d),
            width = attached#width,
            height = attached#height
        })
}
