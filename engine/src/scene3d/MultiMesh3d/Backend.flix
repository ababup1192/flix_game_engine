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
        // WhyNot: 色は元の添字を参照する。動く頂点や GPU 側の位置もブロック境界では判定できない。
        if (Vector.length(blocks) < 2 or Option.nonEmpty(r#colors) or Option.nonEmpty(r#material) or
            Option.nonEmpty(r#simulation) or Option.isEmpty(r#bounds)) Some(mm)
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
                Some(MultiMeshData.MultiMeshData({ transforms = packed | r }))
            }
        }
}
