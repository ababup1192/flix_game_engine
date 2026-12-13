pub mod MultiMesh3d.Backend {
    use MultiMesh3d.MultiMeshData

    /// 頂点シェーダーに組み込む動きの式。フレームごとの値は uniform で渡す。
    pub def motionSource(wgsl: Bool, m: Scene3d.MaterialFields): Option[String] =
        Option.map(frame -> MultiMesh3d.Internal.Motion.sourceOf(wgsl, frame), Scene3d.Internal.Wind.motionOf(m))

    /// 描き手が行列を連結せずに読むためのブロックと描画設定。
    pub def blocksOf(mm: MultiMesh3d.MultiMesh3d): MultiMesh3d.Fields[Vector[MultiMesh3d.Block]] =
        let MultiMeshData.MultiMeshData(r) = mm;
        r
}
