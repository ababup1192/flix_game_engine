// LightModel3d.Internal — 光の式の定数のうち、ほかの描き手（水の透けの式）が同じ値を読む物。ゲームからは呼ばない。
pub mod LightModel3d.Internal {

    /// 絶縁体の F0（水・ガラス・樹脂の標準の 4%）。
    pub def dielectricF0(): Float64 = 0.04

    /// n·v の下限（縁で 0 割りにならないように）。
    pub def minNormalView(): Float64 = 1.0e-4
}
