mod Surface {
    use fge::{Color, Num, Scene3d, ShaderDoc}

    pub enum Finish {
        case Matte
        case Metal(Float64)
        case Translucent(Float64)
    }

    /// 個体ごとに着色するときはメッシュと材質を白でそろえる。
    pub def neutral(): Color = Color.rgb(1.0, 1.0, 1.0)

    /// 半透明は不透明度、金属は粗さを 0..1 で渡す。発光はどちらにも重ねられる。
    pub def make(tint: Color, finish: Finish, glow: Float64): Scene3d.Material3d =
        let shade = ShaderDoc.Shade.Solid(tint);
        let base = match finish {
            case Finish.Matte => Scene3d.solidMaterial(tint)
            case Finish.Metal(roughness) => Scene3d.solidMaterial(tint) |> Scene3d.withMetallicRoughness(1.0, roughness)
            case Finish.Translucent(alpha) =>
                Scene3d.material({ name = "stage:translucent", cycleRate = 0.0, bindings = Nil,
                    out = ShaderDoc.Out.Fill({ shade = shade, alpha = ShaderDoc.Field.Const(Num.clamp(0.0, 1.0, alpha)) }) })
                    |> Scene3d.withAlphaBlend(true)
        };
        if (glow > 0.0) base |> Scene3d.withEmission(shade) |> Scene3d.withEmissionIntensity(glow)
        else base
}
