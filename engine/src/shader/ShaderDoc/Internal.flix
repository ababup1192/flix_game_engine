// ShaderDoc.Internal — RectSize（面の大きさ）を読むかの検査と、描き出し（CPU）向けの置き換え・Triplanar の式の正典。
// WhyNot: 親（ShaderDoc）の Spec と走査（rewriteField・fieldsOf）は親に残す — 子から親の非 pub を呼べるので、動かす必要がない。

/// ShaderDoc の中身。ゲームからは呼ばない（ゲームが触るのは Field.RectSize と bayer4 / bayer8）。
pub mod ShaderDoc.Internal {
    use ShaderDoc.{Axis, Axis3, BinOp, Field, Shade, Spec, UnOp}
    use ShaderDoc.{fieldsOf, foldField, materialFields, mapSpecFields, rewriteField}

    /// Spec が RectSize を読むか（GLSL の fragment が uRectSize を宣言するか）。
    pub def usesRectSize(spec: Spec): Bool =
        fieldsOf(spec) |> List.exists(containsRectSize)

    /// Spec の RectSize を、面の大きさ size（design の px）の Const に置き換える。描き出し（CPU）はこれを通した Spec を評価する
    /// （bindParams と同じ道で、DrawHash の鍵にも大きさが入る）。GL と WebGPU は Spec を置き換えず、面の rect の uniform を読む。
    pub def bindRectSize(size: Vec2.Vec2, spec: Spec): Spec =
        if (not usesRectSize(spec)) spec
        else mapSpecFields(rewriteField(node -> match node {
            case Field.RectSize(rs) => Field.Const(match rs#axis {
                case Axis.U => size#x
                case Axis.V => size#y
            })
            case other              => other
        }), spec)

    def containsRectSize(field: Field): Bool =
        foldField((found, f) -> match f {
            case Field.RectSize(_) => true
            case _                 => found
        }, false, field)

    /// Triplanar を At・World・Normal と四則で書いた同じ値の場（CPU の ShaderEval と GPU の ShaderGen はこれを評価する）。
    // WhyNot: 描き手ごとに 3 面の式を書かない — 2 つの式がずれると GPU と CPU で絵が割れる。式の正典を 1 つにする。
    pub def expandTriplanar(scale: Float64, sharpness: Float64, of: Field): Field =
        let k = v -> Field.Const(v);
        let bin = (op, a, b) -> Field.Bin({ op = op, a = a, b = b });
        let world = axis -> bin(BinOp.Mul, Field.World({ axis = axis }), k(scale));
        let down = axis -> bin(BinOp.Mul, Field.World({ axis = axis }), k(0.0 - scale));
        let weight = axis -> Field.Pow({ of = Field.Un({ op = UnOp.Abs, of = Field.Normal({ axis = axis }) }), p = sharpness });
        let face = (u, v, axis) -> bin(BinOp.Mul, Field.At({ u = u, v = v, of = of }), weight(axis));
        let sum = bin(BinOp.Add, bin(BinOp.Add, face(world(Axis3.Z), down(Axis3.Y), Axis3.X), face(world(Axis3.X), down(Axis3.Z), Axis3.Y)),
                      face(world(Axis3.X), down(Axis3.Y), Axis3.Z));
        let total = bin(BinOp.Add, bin(BinOp.Add, weight(Axis3.X), weight(Axis3.Y)), weight(Axis3.Z));
        bin(BinOp.Div, sum, total)

    /// 材質（Spec・emission・metallicRoughness）が RectSize を読むか。
    pub def materialUsesRectSize(spec: Spec, emission: Option[Shade], metallicRoughness: Option[Shade]): Bool =
        materialFields(spec, emission, metallicRoughness) |> List.exists(containsRectSize)

    /// 3D の材質（rect の無い所）が RectSize を読んでいたら止める。読ませると 0 のまま黙って模様が潰れるので、組む時に 1 回だけ確かめる。
    /// 戻り値 result をそのまま返す形にするのは、値を使わない呼び方だと Flix が純粋な式ごと消して止まらないため。
    pub def requireNoRectSize(spec: Spec, emission: Option[Shade], metallicRoughness: Option[Shade], result: a): a =
        if (materialUsesRectSize(spec, emission, metallicRoughness))
            bug!("ShaderDoc.Field.RectSize は 3D の材質では読めない（rect が無い）— 面（Item.Shader）の spec にだけ置く")
        else result
}
