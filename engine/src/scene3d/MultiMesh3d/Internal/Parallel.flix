// デスクトップでは従来どおり、独立した群れや大きい配列を分割する。
pub mod MultiMesh3d.Internal.Parallel {
    @Inline
    pub def enabled(): Bool = true
}
