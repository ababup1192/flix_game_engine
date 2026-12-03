// Scene3d.Internal.OpaqueCopy — 不透明の写し（葉 ShaderDoc.Field.SceneColor・SceneDepthDifference の元の 1 枚。rgb = 場面の色・a = 目からの直線の距離）の値の約束。
// 奥行きの値から距離に直す式はここに 1 つ。GL と WebGPU は同じ式を Render3d.OpaqueCopyPass に ShaderAst の木で書き、CPU の描き手（SoftRaster3d.OpaqueCopy）はここを呼ぶ。
// 3 つが同じ値を返すことは gl-parity の式の行（ExprRows）が照らす。

pub mod Scene3d.Internal.OpaqueCopy {

    /// 奥に何も無い画素の距離（half の最大。SceneDepthDifference は読む所で 1000 に丸める）。
    pub def emptyDistance(): Float64 = 65504.0

    /// 目からの直線の距離。depth = 奥行きの値（0..1。1 以上は奥に何も無い）・p00・p11・p22・p32 = 射影の行列の [0][0]・[1][1]・[2][2]・[3][2]（GL の列の並び）・
    /// p20・p21 = 射影の行列の [2][0]・[2][1]（Camera3d.lensShift のレンズシフト。シフトの無いカメラは 0）・
    /// ndcX・ndcY = 画素の向き（画面の中心が 0・右と上が正）。view の z（−p32 / (2 × depth − 1 + p22)）に向きの x・y（reach (ndc + p20) / p00 など）を足した長さ。
    // WhyNot: view の z をそのまま返さない — SceneDepthDifference の約束は目からの直線の距離で、画面の端で z と差が出る。
    // WhyNot: レンズシフトを略さない — 材質が比べる自分の距離は world から測るので、シフトの分だけ写しの距離が斜めにずれる。
    // WhyNot: 引数を組や record にまとめない — CPU の描き手が画素ごとに呼ぶので、組を作らず数を渡す。
    pub def distanceOf(p00: Float64, p11: Float64, p22: Float64, p32: Float64, p20: Float64, p21: Float64, ndcX: Float64, ndcY: Float64, depth: Float64): Float64 =
        if (depth >= 1.0) emptyDistance()
        else {
            let zv = -(p32 / (depth * 2.0 - 1.0 + p22));
            let reach = -zv;
            let vx = (ndcX + p20) * reach / p00;
            let vy = (ndcY + p21) * reach / p11;
            Num.sqrt(vx * vx + vy * vy + zv * zv)
        }
}
