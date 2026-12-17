pub mod Plugin.OcclusionOutline {
    use fge::{Camera3d, Color, Mat4, Num, Scene3d, ShaderDoc, Vec3}

    // 法線と視線が直交する縁だけ光らせる。角度や濃度はシェーダーを作り直さず uniform で渡す。
    def rim(direction: Vec3.Vec3, strength: Float64): Scene3d.Material3d =
        let component = (axis: ShaderDoc.Axis3, name: String) ->
            ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = ShaderDoc.Field.Normal({ axis = axis }), b = ShaderDoc.Field.Param({ name = name }) });
        let add = (a: ShaderDoc.Field, b: ShaderDoc.Field) -> ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Add, a = a, b = b });
        let dot = add(add(component(ShaderDoc.Axis3.X, "vx"), component(ShaderDoc.Axis3.Y, "vy")), component(ShaderDoc.Axis3.Z, "vz"));
        let facing = ShaderDoc.Field.Un({ op = ShaderDoc.UnOp.Abs, of = dot });
        let edge = ShaderDoc.Field.Un({ op = ShaderDoc.UnOp.OneMinus, of = ShaderDoc.Field.Smoothstep({ lo = 0.06, hi = 0.36, of = facing }) });
        let alpha = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = edge, b = ShaderDoc.Field.Param({ name = "opacity" }) });
        let glow = ShaderDoc.Shade.Solid(Color.rgb(0.56, 0.88, 1.0));
        Scene3d.material({ name = "occlusion-rim", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = glow, alpha = alpha }) })
            |> Scene3d.withEmission(glow)
            |> Scene3d.withAlphaBlend(true)
            |> Scene3d.withParams(Map#{ "vx" => direction#x, "vy" => direction#y, "vz" => direction#z,
                                        "opacity" => 0.62 * Num.clamp(0.0, 1.0, strength) })

    /// 透視投影専用。目を中心に相似縮小し、画面上の位置とスキンの姿勢を保ったまま手前に縁を描く。
    pub def draw(cam: Camera3d.Camera3d, target: Vec3.Vec3, strength: Float64, hero: List[Scene3d.Instance3d]): List[Scene3d.Instance3d] =
        let delta = Vec3.sub(target, cam#eye);
        let distance = Vec3.length(delta);
        if (strength <= 0.0 or distance <= cam#near) Nil
        else {
            let factor = Num.clamp(0.04, 1.0, 2.0 * cam#near / distance);
            let shift = Vec3.mul(cam#eye, 1.0 - factor);
            let parent = Mat4.mul(Mat4.translate(shift), Mat4.scale(Vec3.mul(Vec3.one(), factor)));
            let mat = rim(Vec3.normalized(delta), strength);
            List.map(part -> part |> Scene3d.withParent(parent) |> Scene3d.withMaterial(mat)
                                  |> Scene3d.withInstanceCastShadows(false) |> Scene3d.withName("occlusion-rim"), hero)
        }
}
