// ShaderDoc.Internal — RectSize（面の大きさ）を読むかの検査と、描き出し（CPU）向けの置き換え。
// WhyNot: 親（ShaderDoc）の Spec と走査（rewriteField・fieldsOf）は親に残す — 子から親の非 pub を呼べるので、動かす必要がない。

/// ShaderDoc の中身。ゲームからは呼ばない（ゲームが触るのは Field.RectSize と bayer4 / bayer8）。
pub mod ShaderDoc.Internal {
    use ShaderDoc.{Axis, Field, Shade, Spec}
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
