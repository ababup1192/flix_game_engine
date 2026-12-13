pub mod MultiMesh3d.Backend {
    use MultiMesh3d.MultiMeshData

    /// 描き手が行列を連結せずに読むためのブロックと描画設定。
    pub def blocksOf(mm: MultiMesh3d.MultiMesh3d): MultiMesh3d.Fields[Vector[MultiMesh3d.Block]] =
        let MultiMeshData.MultiMeshData(r) = mm;
        r
}
