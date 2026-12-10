// Live2dBatch — Live2D Drawable 列の描画順ソート・座標変換・連続 ArtMesh マージバッチ化（Pure Flix）。
//
// WhyNot 1 ArtMesh ごとに Render.texturedPolygon を出さない:
//   標準モデルは 100〜300+ ArtMeshes を持つため、そのまま並べると draw call 数が増大し
//   check-render-budget（2000）にも近づく。同一テクスチャ・同一ブレンド・同一色・同一マスク状態の
//   連続 ArtMesh を 1 メッシュへ結合して大幅に圧縮する。

pub mod Live2dBatch {

    /// マージ済み 1 バッチ（そのまま Render.texturedPolygon 1 個へ渡せる形）。
    pub type alias MergedMesh = {
        textureIndex = Int32,
        blend = Live2dCore.BlendMode,
        opacity = Float64,
        multiplyR = Float64,
        multiplyG = Float64,
        multiplyB = Float64,
        maskIndices = Vector[Int32],
        maskMode = Live2dCore.MaskMode,
        vertices = List[{ x = Float64, y = Float64, u = Float64, v = Float64 }],
        triangles = Vector[Int32]
    }

    /// 画面配置パラメータ（モデルの原点 (0,0) を画面の centerX, centerY へ置き、1 Cubism 単位 = scale px）。
    pub type alias Placement = {
        centerX = Float64,
        centerY = Float64,
        scale = Float64
    }

    type alias BatchKey = {
        textureIndex = Int32,
        blend = Live2dCore.BlendMode,
        opacity = Float64,
        multiplyR = Float64,
        multiplyG = Float64,
        multiplyB = Float64,
        maskIndices = Vector[Int32],
        maskMode = Live2dCore.MaskMode
    }

    def keyOf(d: Live2dCore.Drawable): BatchKey = {
        textureIndex = d#textureIndex,
        blend = d#blend,
        opacity = d#opacity,
        multiplyR = d#multiplyR,
        multiplyG = d#multiplyG,
        multiplyB = d#multiplyB,
        maskIndices = d#maskIndices,
        maskMode = d#maskMode
    }

    def sameKey(a: BatchKey, b: BatchKey): Bool =
        a#textureIndex == b#textureIndex
        and a#blend == b#blend
        and a#opacity == b#opacity
        and a#multiplyR == b#multiplyR
        and a#multiplyG == b#multiplyG
        and a#multiplyB == b#multiplyB
        and a#maskMode == b#maskMode
        and a#maskIndices == b#maskIndices

    /// Drawable 列を renderOrder 昇順で安定マージソートし、可視メッシュを連続同一条件ごとにマージする。
    /// Live2D は Y 上向き・UV 左下原点なので、Flix 画面座標（Y 下向き・UV 左上原点）へ変換する。
    pub def buildBatches(placement: Placement, drawables: Vector[Live2dCore.Drawable]): List[MergedMesh] =
        let visible = Vector.toList(drawables)
            |> List.filter(d -> d#isVisible and d#opacity > 0.0 and Vector.length(d#indices) >= 3);
        let ordered = mergeSortByOrder(visible);
        mergeRuns(placement, ordered)

    /// O(n log n) の安定マージソート（renderOrder 昇順・同じ鍵は入力順を保つ）。
    def mergeSortByOrder(xs: List[Live2dCore.Drawable]): List[Live2dCore.Drawable] =
        match xs {
            case Nil      => Nil
            case _ :: Nil => xs
            case _        =>
                let half = List.length(xs) / 2;
                let (l, r) = List.splitAt(half, xs);
                mergeOrdered(mergeSortByOrder(l), mergeSortByOrder(r), Nil)
        }

    def mergeOrdered(a: List[Live2dCore.Drawable], b: List[Live2dCore.Drawable],
                     accRev: List[Live2dCore.Drawable]): List[Live2dCore.Drawable] =
        match (a, b) {
            case (Nil, bs) => revAppend(accRev, bs)
            case (as_, Nil) => revAppend(accRev, as_)
            case (x :: xs, y :: ys) =>
                if (x#renderOrder <= y#renderOrder) mergeOrdered(xs, b, x :: accRev)
                else mergeOrdered(a, ys, y :: accRev)
        }

    def revAppend(rev: List[a], tail: List[a]): List[a] =
        match rev {
            case Nil     => tail
            case x :: xs => revAppend(xs, x :: tail)
        }

    def mergeRuns(placement: Placement, drawables: List[Live2dCore.Drawable]): List[MergedMesh] =
        match drawables {
            case Nil => Nil
            case first :: rest =>
                let (groupsRev, curKey, curItemsRev) = List.foldLeft((acc, d) -> {
                    let (done, k, items) = acc;
                    let dk = keyOf(d);
                    if (sameKey(k, dk)) (done, k, d :: items)
                    else (buildMerged(placement, k, List.reverse(items)) :: done, dk, d :: Nil)
                }, (Nil, keyOf(first), first :: Nil), rest);
                List.reverse(buildMerged(placement, curKey, List.reverse(curItemsRev)) :: groupsRev)
        }

    def buildMerged(placement: Placement, k: BatchKey, group: List[Live2dCore.Drawable]): MergedMesh =
        let cx = placement#centerX;
        let cy = placement#centerY;
        let sc = placement#scale;
        let (vertsRev, trisRev, _offset) = List.foldLeft((acc, d) -> {
            let (vs, ts, baseOffset) = acc;
            let n = Vector.length(d#vertexX);
            let vs2 = List.foldLeft((vAcc, i) -> {
                let x = cx + Vector.get(i, d#vertexX) * sc;
                let y = cy - Vector.get(i, d#vertexY) * sc;
                let u = Vector.get(i, d#uvX);
                let v = 1.0 - Vector.get(i, d#uvY);
                { x = x, y = y, u = u, v = v } :: vAcc
            }, vs, List.range(0, n));
            let m = Vector.length(d#indices);
            let ts2 = List.foldLeft((tAcc, j) -> {
                (baseOffset + Vector.get(j, d#indices)) :: tAcc
            }, ts, List.range(0, m));
            (vs2, ts2, baseOffset + n)
        }, (Nil, Nil, 0), group);
        {
            textureIndex = k#textureIndex,
            blend = k#blend,
            opacity = k#opacity,
            multiplyR = k#multiplyR,
            multiplyG = k#multiplyG,
            multiplyB = k#multiplyB,
            maskIndices = k#maskIndices,
            maskMode = k#maskMode,
            vertices = List.reverse(vertsRev),
            triangles = List.toVector(List.reverse(trisRev))
        }
}
