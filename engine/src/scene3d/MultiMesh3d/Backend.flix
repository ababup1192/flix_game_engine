pub mod MultiMesh3d.Backend {
    use MultiMesh3d.MultiMeshData

    /// 頂点シェーダーに組み込む動きの式。フレームごとの値は uniform で渡す。
    pub def motionSource(wgsl: Bool, m: Scene3d.MaterialFields): Option[String] =
        Option.map(frame -> MultiMesh3d.Internal.Motion.sourceOf(wgsl, frame), Scene3d.Internal.Wind.motionOf(m))

    /// 描き手が行列を連結せずに読むためのブロックと描画設定。
    pub def blocksOf(mm: MultiMesh3d.MultiMesh3d): MultiMesh3d.Fields[Vector[MultiMesh3d.Block]] =
        let MultiMeshData.MultiMeshData(r) = mm;
        r

    /// 描画専用。カメラと影のどちらにも入らないブロックを外し、行列の配列は共有する。
    pub def visibleBlocks(keep: Mesh3d.Bounds -> Bool, mm: MultiMesh3d.MultiMesh3d): Option[MultiMesh3d.MultiMesh3d] =
        let r = blocksOf(mm);
        let blocks = r#transforms;
        // 動く頂点や GPU 側の位置は初期のブロック境界では判定できない。
        if (Vector.length(blocks) < 2 or Option.isEmpty(r#bounds) or Option.nonEmpty(r#simulation) or
            Option.exists(m -> Option.nonEmpty(Scene3d.materialFieldsOf(m)#worldPositionOffset), r#material)) Some(mm)
        else {
            let kept = Vector.filter(b -> match b#bounds {
                case None => true
                case Some(box) => keep(box)
            }, blocks);
            if (Vector.isEmpty(kept)) None
            else if (Vector.length(kept) == Vector.length(blocks)) Some(mm)
            else {
                // 最後のブロック以外はすべて同じ長さ。元の順序と、短い末尾を保つ。
                let stride = Vector.length(Vector.get(0, blocks)#rows) / 12;
                let packed = Vector.mapWithIndex((i, b) -> { first = i * stride | b }, kept);
                let colors = Option.map(rgb -> visibleColors(kept, rgb), r#colors);
                Some(MultiMeshData.MultiMeshData({ transforms = packed, colors = colors | r }))
            }
        }

    // WhyNot: ブロックごとの添字列・色配列と連結時の再コピーを避ける。
    // 元の色は読み取り専用。末尾は短いことがあるので、行列の実長から色の数を求める。
    def visibleColors(kept: Vector[MultiMesh3d.Block], rgb: Vector[Float64]): Vector[Float64] = region rc {
        let total = Vector.foldLeft((n, b) -> n + Vector.length(b#rows) / 4, 0, kept);
        let out = Array.empty(rc, total);
        let src: Array[Float64, rc] = unchecked_cast(rgb as Array[Float64, rc]);
        discard Vector.foldLeft((at, b) -> {
            let size = Vector.length(b#rows) / 4;
            Array.copyInto(srcPos = b#first * 3, dstPos = at, len = size, src = src, out);
            at + size
        }, 0, kept);
        unchecked_cast(out as Vector[Float64])
    }
}
