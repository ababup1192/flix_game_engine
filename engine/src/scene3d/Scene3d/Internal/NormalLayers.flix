// Scene3d.Internal.NormalLayers — 流れる法線マップ（Scene3d.withNormalLayers）の、材質の欄の組み立てと描き手へ渡す値の並び。

/// 流れる法線マップの中身。ゲームは呼ばない（Scene3d.withNormalLayers を使う）。
pub mod Scene3d.Internal.NormalLayers {

    /// 描き手へ渡す値の個数（offsets の 4 つと params の 4 つ）。
    pub def valueCount(): Int32 = 8

    /// withNormalLayers の中身。法線マップの欄 normalMap も入れ直し、倍率 1・流れ 0・1 通りだけなら withNormalMap と同じ値（normalFlows は None）にする。
    /// 倍率が 0 以下の通りは 1 に戻して 1 行知らせる。
    // WhyNot: normalFlows を normalMap の中へ入れない — 法線マップを読む全部の所（絵の貼り付け・タンジェント・batch・鍵）は今の normalMap の形のまま動く。
    pub def fieldsWith(texture: String, a: Scene3d.NormalLayer, b: Option[Scene3d.NormalLayer], r: Scene3d.MaterialFields): Scene3d.MaterialFields =
        let layerA = tilingFixed(a);
        let layerB = b |> Option.map(tilingFixed);
        let steady = Option.isEmpty(layerB) and layerA#tiling == 1.0 and layerA#scroll#x == 0.0 and layerA#scroll#y == 0.0;
        { heightDepth = 0.0, normalMap = Some({ texture = texture, strength = layerA#strength }), normalFlows = if (steady) None else Some((layerA, layerB)) | r }

    def tilingFixed(l: Scene3d.NormalLayer): Scene3d.NormalLayer =
        if (l#tiling > 0.0) l
        else Log.fellBackThen("scene3d", "withNormalLayers の tiling ${l#tiling}", "1.0", "tiling は 0 より大きい値", { tiling = 1.0 | l })

    /// 1 秒に scroll ずれる uv の、時刻 time での量を 0..1 に折り返した値（Float64 で求めてから渡すので、長く遊んでも float32 の桁で崩れない）。
    pub def offsetOf(scroll: Float64, time: Float64): Float64 =
        let shifted = scroll * time;
        shifted - Float64.floor(shifted)

    /// 描き手へ渡す値 8 つ: offsets = (1 通り目の x, y, 2 通り目の x, y)・params = (1 通り目の倍率, 2 通り目の倍率, 1 通り目の強さ, 2 通り目の強さ)。
    /// 2 通り目が無い時は (offset 0, 倍率 1, 強さ 0)（強さ 0 の通りは傾きを足さない。GL・WebGPU の frag と CPU の描き手が同じ値を使う）。
    pub def valuesOf(flows: (Scene3d.NormalLayer, Option[Scene3d.NormalLayer]), time: Float64): Vector[Float64] =
        let (a, b) = flows;
        let (bx, by, bTiling, bStrength) = match b {
            case Some(l) => (offsetOf(l#scroll#x, time), offsetOf(l#scroll#y, time), l#tiling, l#strength)
            case None    => (0.0, 0.0, 1.0, 0.0)
        };
        Vector#{ offsetOf(a#scroll#x, time), offsetOf(a#scroll#y, time), bx, by, a#tiling, bTiling, a#strength, bStrength }

    /// 材質 m の valuesOf（流れの無い材質は 0 が 8 つ）。
    pub def uniformOf(m: Scene3d.MaterialFields, time: Float64): Vector[Float64] = match m#normalFlows {
        case Some(flows) => valuesOf(flows, time)
        case None        => Vector.repeat(valueCount(), 0.0)
    }

    /// 材質 m の流れの違いを比べる鍵（時刻を含まない。値の違う材質を 1 回の draw に混ぜない比べと、材質の鍵・記録の鍵が使う）。
    /// 流れの無い材質は 0 が 12 個（valuesOf の時刻 0 の 8 つと、2 通りの scroll の 4 つ）。
    pub def keyOf(m: Scene3d.MaterialFields): List[Float64] = match m#normalFlows {
        case Some((a, b)) =>
            let (bx, by) = b |> Option.map(l -> (l#scroll#x, l#scroll#y)) |> Option.getWithDefault((0.0, 0.0));
            List.append(Vector.toList(valuesOf((a, b), 0.0)), a#scroll#x :: a#scroll#y :: bx :: by :: Nil)
        case None => List.repeat(valueCount() + 4, 0.0)
    }
}
