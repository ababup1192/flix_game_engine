// Live2dBatch — Live2D Drawable 列の描画順ソート・座標変換・連続 ArtMesh マージバッチ化（Pure Flix）。
//
// WhyNot 1 ArtMesh ごとに Render.texturedPolygon を出さない:
//   標準モデルは 100〜300+ ArtMeshes を持つため、そのまま並べると draw call 数が増大し
//   check-render-budget（2000）にも近づく。同一テクスチャ・同一ブレンド・同一色・同一マスク状態の
//   連続 ArtMesh を 1 メッシュへ結合して大幅に圧縮する。
//
// WhyNot List.range + List.reverse + 中間頂点変換を使わない:
//   TeaVM (Wasm) では JIT の脱出解析が効かないため、毎フレーム数千頂点分の List.range / Cons 節点 /
//   ボクシング Int32 を作ると GC 負荷が支配的になる。降順の末尾再帰ループとプリミティブ Array[Int32, rc]
//   で 1 パス構築し、Render.texturedPolygon と構造同型な { pos, uv } を直接出力する。

pub mod Live2dBatch {

    /// 変換済み 1 頂点（fge の Render.texturedPolygon 頂点型と構造同型でゼロコピー渡し可能）。
    pub type alias ScreenVertex = {
        pos = { x = Float64, y = Float64 },
        uv = { x = Float64, y = Float64 }
    }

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
        vertices = List[ScreenVertex],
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
        let visible = collectVisible(drawables, Vector.length(drawables) - 1, Nil);
        let ordered = mergeSortByOrder(visible);
        mergeRuns(placement, ordered)

    def collectVisible(drawables: Vector[Live2dCore.Drawable], i: Int32,
                       acc: List[Live2dCore.Drawable]): List[Live2dCore.Drawable] =
        if (i < 0) acc
        else {
            let d = Vector.get(i, drawables);
            let nextAcc =
                if (d#isVisible and d#opacity > 0.0 and Vector.length(d#indices) >= 3) d :: acc
                else acc;
            collectVisible(drawables, i - 1, nextAcc)
        }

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
                    let (done, k, itemsRev) = acc;
                    let dk = keyOf(d);
                    if (sameKey(k, dk)) (done, k, d :: itemsRev)
                    else (buildMergedFromRev(placement, k, itemsRev) :: done, dk, d :: Nil)
                }, (Nil, keyOf(first), first :: Nil), rest);
                List.reverse(buildMergedFromRev(placement, curKey, curItemsRev) :: groupsRev)
        }

    /// 逆順リスト itemsRev（末尾の要素が先頭）から、1 パスで正順の頂点列とプリミティブ配列ベースの三角形列を組む。
    def buildMergedFromRev(placement: Placement, k: BatchKey,
                           itemsRev: List[Live2dCore.Drawable]): MergedMesh =
        let cx = placement#centerX;
        let cy = placement#centerY;
        let sc = placement#scale;
        match itemsRev {
            case single :: Nil =>
                // 単一 Drawable バッチは indices ベクタをゼロコピー再利用。
                let verts = prependDrawableVerts(cx, cy, sc, single, Vector.length(single#vertexX) - 1, Nil);
                {
                    textureIndex = k#textureIndex,
                    blend = k#blend,
                    opacity = k#opacity,
                    multiplyR = k#multiplyR,
                    multiplyG = k#multiplyG,
                    multiplyB = k#multiplyB,
                    maskIndices = k#maskIndices,
                    maskMode = k#maskMode,
                    vertices = verts,
                    triangles = single#indices
                }
            case _ =>
                let verts = buildGroupVertsFromRev(cx, cy, sc, itemsRev, Nil);
                let tris = buildGroupIndices(List.reverse(itemsRev));
                {
                    textureIndex = k#textureIndex,
                    blend = k#blend,
                    opacity = k#opacity,
                    multiplyR = k#multiplyR,
                    multiplyG = k#multiplyG,
                    multiplyB = k#multiplyB,
                    maskIndices = k#maskIndices,
                    maskMode = k#maskMode,
                    vertices = verts,
                    triangles = tris
                }
        }

    /// itemsRev（後ろの Drawable から順）を辿り、各 Drawable の頂点も降順で先頭へ積むことで reverse ゼロで正順にする。
    def buildGroupVertsFromRev(cx: Float64, cy: Float64, sc: Float64,
                               itemsRev: List[Live2dCore.Drawable],
                               acc: List[ScreenVertex]): List[ScreenVertex] =
        match itemsRev {
            case Nil => acc
            case d :: rest =>
                let nextAcc = prependDrawableVerts(cx, cy, sc, d, Vector.length(d#vertexX) - 1, acc);
                buildGroupVertsFromRev(cx, cy, sc, rest, nextAcc)
        }

    def prependDrawableVerts(cx: Float64, cy: Float64, sc: Float64,
                             d: Live2dCore.Drawable, i: Int32,
                             acc: List[ScreenVertex]): List[ScreenVertex] =
        if (i < 0) acc
        else {
            let v: ScreenVertex = {
                pos = { x = cx + Vector.get(i, d#vertexX) * sc, y = cy - Vector.get(i, d#vertexY) * sc },
                uv = { x = Vector.get(i, d#uvX), y = 1.0 - Vector.get(i, d#uvY) }
            };
            prependDrawableVerts(cx, cy, sc, d, i - 1, v :: acc)
        }

    /// 複数 Drawable のインデックスをプリミティブ Int32 配列 1 本へ直接コピーして Vector 化する（ボクシング・List 割当ゼロ）。
    def buildGroupIndices(items: List[Live2dCore.Drawable]): Vector[Int32] =
        let totalTris = sumIndexLengths(items, 0);
        region rc {
            let arr = Array.repeat(rc, totalTris, 0);
            fillGroupIndices(rc, arr, items, 0, 0);
            Array.toVector(arr)
        }

    def sumIndexLengths(items: List[Live2dCore.Drawable], acc: Int32): Int32 =
        match items {
            case Nil       => acc
            case d :: rest => sumIndexLengths(rest, acc + Vector.length(d#indices))
        }

    def fillGroupIndices(rc: Region[r], arr: Array[Int32, r], items: List[Live2dCore.Drawable],
                         writePos: Int32, baseVertex: Int32): Unit \ r =
        match items {
            case Nil => ()
            case d :: rest =>
                let m = Vector.length(d#indices);
                copyOffsetIndices(arr, d#indices, 0, m, writePos, baseVertex);
                fillGroupIndices(rc, arr, rest, writePos + m, baseVertex + Vector.length(d#vertexX))
        }

    def copyOffsetIndices(arr: Array[Int32, r], src: Vector[Int32], j: Int32, len: Int32,
                          writePos: Int32, baseVertex: Int32): Unit \ r =
        if (j >= len) ()
        else {
            Array.put(baseVertex + Vector.get(j, src), writePos + j, arr);
            copyOffsetIndices(arr, src, j + 1, len, writePos, baseVertex)
        }
}
