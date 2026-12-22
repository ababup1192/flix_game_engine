// ScreenEffects3d.ReflectionTrace — 映り込み（Scene3d.Reflections.ScreenSpace）を写しの上で辿る式の表の値（描き手が読む。ゲームは呼ばない）。
// GLSL と WGSL の字・CPU の Flix が同じ 1 か所から読む。
pub mod ScreenEffects3d.ReflectionTrace {

    /// 辿る歩数・歩き終えた後の二分の回数。
    // WhyNot: PostStack の画質 High で 32 に増やさない — 絵の差が見て分からないほど小さく、GPU の時間だけが増える（2560 × 1600 で +0.8 ms）。
    pub def ssrSteps(): Int32 = 16
    pub def ssrRefineSteps(): Int32 = 4

    /// 線の始まりを自分の画素から離す長さ（画素）。自分の面に当たるのを防ぐ。
    pub def ssrStartPixels(): Float64 = 2.0

    /// 線の終わりの上限（始点の奥行きの何倍か）。画面の端に着く方が近ければそちらで終わる。
    pub def ssrMaxReach(): Float64 = 1000.0

    /// 写しの面より奥へ入ってよい厚み（面までの距離に対する比率）。
    pub def ssrThicknessRatio(): Float64 = 0.05

    /// SSR と環境マップのブレンドを始める粗さ。
    pub def ssrFadeRoughness(): Float64 = 0.24

    /// 反射色の補間で同じ面とみなす距離差（距離に対する比率）。
    pub def ssrDepthRatio(): Float64 = 0.015

    /// 粗い面の映り込みがにじむ広がり（交点までの距離 1 あたりの半径）を、粗さの 2 乗から決める倍率。
    // WhyNot: 粗さに比例させない — 面の細かな傾きの広がり（GGX の α）は粗さの 2 乗で、比例させると粗さ 0.1 の面がにじみすぎる。
    pub def ssrSpreadScale(): Float64 = 3.0

    /// 幅 width・高さ height の写しの、ぼかした mipの一番小さい段（段 0 = 写しそのもの。短い辺が 8 画素を切る手前・多くて 6）。
    pub def ssrBlurTopLevel(width: Int32, height: Int32): Int32 =
        def grow(level: Int32, side: Int32): Int32 = if (level >= 6 or side / 2 < 8) level else grow(level + 1, side / 2);
        grow(0, Int32.min(width, height))

    /// この roughness を超える画素は辿らない。
    pub def ssrMaxRoughness(): Float64 = 0.3

    /// 画面の端のこの割合で確からしさを 0 へ絞る・目の方へ戻る線の絞り（反射の向きの奥行き成分がこの値で 1）。
    pub def ssrEdgeFade(): Float64 = 0.1
    pub def ssrAwayFade(): Float64 = 0.3
}
