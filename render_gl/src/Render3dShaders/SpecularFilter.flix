// 法線マップの細かい凹凸で起きるハイライトのちらつきを、粗さを広げて抑える（specular antialiasing）。
pub mod Render3dShaders.SpecularFilter {
    use ShaderAst.{Expr, Vec3}
    use ShaderAst.{f, x, y, z, add, mul, dot, let_, vec3Of}

    // WhyNot: 材質の粗さを一律に上げると、滑らかな面のハイライトまで消える。
    // 法線マップで画素間の方向差が大きい場所だけ GGX の分布を広げる。
    pub def specularFilter(mr: Expr[Vec3]): (List[ShaderAst.Statement], Expr[Vec3]) =
        let (declDx, dx) = let_("normalDx", ShaderAst.rawExpr(Vec3.Vec3, "dFdx(n)", "dpdx(n)", Nil, true));
        let (declDy, dy) = let_("normalDy", ShaderAst.rawExpr(Vec3.Vec3, "dFdy(n)", "dpdy(n)", Nil, true));
        let variance = add(dot(dx, dx), dot(dy, dy));
        let kernel = ShaderAst.clamp(mul(f("0.16"), variance), f("0.0"), f("0.025"));
        let alpha = mul(y(mr), y(mr));
        let width = ShaderAst.clamp(add(mul(alpha, alpha), kernel), f("0.0"), f("1.0"));
        let (declMr, filtered) = let_("filteredMetalRough", vec3Of(x(mr), ShaderAst.sqrt(ShaderAst.sqrt(width)), z(mr)));
        (declDx :: declDy :: declMr :: Nil, filtered)
}
