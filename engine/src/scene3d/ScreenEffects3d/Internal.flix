// ScreenEffects3d.Internal — 3D の画面の上の技の表の値（描き手だけが読む。ゲームは呼ばない）。
// SSAO の式の定数を、GPU の AST と CPU の Flix が同じ 1 か所から読む（映り込みの分は ScreenEffects3d.ReflectionTrace）。
pub mod ScreenEffects3d.Internal {

    // ── SSAO の表の値（式の定数。GPU の AST と CPU の Flix が両方ここから読む） ──

    /// 寄与から引く cos の閾（平らな面の小さな凹凸を数えない）。
    pub def bias(): Float64 = 0.05

    /// |Q − P|² に足す小さな値（場面の長さ²）。
    pub def epsilon(): Float64 = 1.0e-4

    /// tap の渦の巻き数。
    pub def spiralTurns(): Float64 = 7.0

    /// 調べる半径の画素の上限（場面の高さに対する割合。目の前の面で tap が画面の端まで飛ばないように）。
    pub def maxRadiusFraction(): Float64 = 0.25

    /// interleaved gradient noise の 3 つの係数（Jimenez 2014）: ign = fract(c × fract(a × x + b × y))。
    pub def noiseA(): Float64 = 0.06711056
    pub def noiseB(): Float64 = 0.00583715
    pub def noiseC(): Float64 = 52.9829189

    /// ぼかしの重み（真ん中から 0・1・2 画素）。
    pub def blurCenterWeight(): Float64 = 6.0
    pub def blurNearWeight(): Float64 = 4.0
    pub def blurFarWeight(): Float64 = 1.0

    /// ぼかしで外す奥行きの違い（真ん中の奥行きに対する割合）。
    pub def blurDepthTolerance(): Float64 = 0.05
}
