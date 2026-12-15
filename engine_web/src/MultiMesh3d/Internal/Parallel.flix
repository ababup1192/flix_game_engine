// TeaVM の Thread は同時に走らないため、Web では分割と合流を省く。
pub mod MultiMesh3d.Internal.Parallel {
    @Inline
    pub def enabled(): Bool = false
}
