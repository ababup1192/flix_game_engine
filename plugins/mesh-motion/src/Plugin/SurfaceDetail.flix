pub mod Plugin.SurfaceDetail {
    use fge::{Scene3d}

    pub type alias Detail = { pbr = Scene3d.MetallicRoughness, normal = Option[Scene3d.NormalMap], cutoff = Option[Float64], twoSided = Bool }

    pub def matte(roughness: Float64): Detail =
        { pbr = { metallic = 0.0, roughness = roughness, texture = None }, normal = None, cutoff = None, twoSided = false }

    pub def cards(cutoff: Float64): Detail =
        { cutoff = Some(cutoff), twoSided = true | matte(0.42) }

    /// 元の材質のテクスチャは指定したものだけ上書きする。
    pub def applyTo(d: Detail, m: Scene3d.Material3d): Scene3d.Material3d =
        let base = Scene3d.withMetallicRoughness(d#pbr#metallic, d#pbr#roughness, m);
        let mapped = match d#pbr#texture {
            case None => base
            case Some(tex) => Scene3d.withMetallicRoughnessTexture(tex, base)
        };
        let lit = match d#normal {
            case None => mapped
            case Some(n) => Scene3d.withNormalMap(n, mapped)
        };
        let sheet = if (d#twoSided) Scene3d.withDoubleSided(true, lit) else lit;
        match d#cutoff {
            case None => sheet
            case Some(t) => Scene3d.withAlphaCutoff(t, Scene3d.withAlphaBlend(false, sheet))
        }
}
