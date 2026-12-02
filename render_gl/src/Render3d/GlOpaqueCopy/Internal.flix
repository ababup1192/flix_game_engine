// Render3d.GlOpaqueCopy.Internal — GL の不透明の写しの作業の絵の置き場の鍵と、標本つきの描き先の中継の形（Render3d.GlOpaqueCopy の中身。ゲームは呼ばない）。

pub mod Render3d.GlOpaqueCopy.Internal {

    /// 標本つきの描き先を、同じ座標のまま標本なしへまとめる中継。fbo = 色（描き先と同じ形式）と深度（DEPTH24_STENCIL8）の FBO・
    /// extentW × extentH = 場面の矩形の右上までを覆う大きさ（描き先の左下から数える）。
    pub type alias Resolve = { fbo = Int32, color = Int32, depth = Int32, extentW = Int32, extentH = Int32 }

    /// 標本つきの描き先の色の形式と、中継の大きさ（場面の矩形の右上を覆う）。
    pub type alias MsaaSource = { format = RenderTarget.Format, extentW = Int32, extentH = Int32 }

    /// 置き場に残す作業の絵の数（超えたら一番長く使わなかった 1 枠を手放す）。
    // WhyNot: 上限を大きくしない — 1 枠が場面の矩形の大きさの RGBA16F・深度・写しと、標本つきなら中継の色と深度で、枠ごとに数 MB から数十 MB を持つ。
    pub def cachedLimit(): Int32 = 4

    /// 作業の絵の置き場の鍵（矩形の大きさと、標本つきの描き先の色の形式・中継の大きさ）。
    pub def keyOf(w: Int32, h: Int32, msaa: Option[MsaaSource]): String =
        match msaa {
            case None    => "${w}x${h}"
            case Some(m) => "${w}x${h}:${ToString.toString(m#format)}:${m#extentW}x${m#extentH}"
        }

    /// 中継の大きさを 64 画素の倍数へ切り上げる（場面の矩形が少しずつ動いても同じ中継を使い回す）。
    // WhyNot: 描き先の FBO 全体の大きさで作らない — 呼び手の場面の描き先の大きさは、場面の矩形の外から届かない。
    pub def roundedExtent(n: Int32): Int32 = (n + 63) / 64 * 64

    /// 不透明の写しを作れる描き先の形式か（奥行きの書き出しの R32Float は写さない）。
    pub def isCopyable(format: RenderTarget.Format): Bool = format != RenderTarget.Format.R32Float
}
