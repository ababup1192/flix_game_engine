/// UV 空間の加工。既存の Field に展開するため CPU と GPU で個別のシェーダ実装は要らない。
pub mod SurfaceField {
    def op(kind: ShaderDoc.BinOp, a: ShaderDoc.Field, b: ShaderDoc.Field): ShaderDoc.Field =
        ShaderDoc.Field.Bin({op = kind, a = a, b = b})

    /// ヘアラインの高さ。axis は筋を横切る UV 軸。整数周期で境界の高さと傾きを揃える。
    pub def brushed(axis: ShaderDoc.Axis, cycles: Int32): ShaderDoc.Field =
        let wave = n -> ShaderDoc.Field.Un({op = ShaderDoc.UnOp.Sin, of =
            op(ShaderDoc.BinOp.Mul, ShaderDoc.Field.Uv({axis = axis}), ShaderDoc.Field.Const(Num.tau() * n))});
        let f = Int32.toFloat64(Int32.max(1, cycles));
        let h = ShaderDoc.Field.Mix({a = wave(f), b = wave(f + 1.0), t = 0.37});
        op(ShaderDoc.BinOp.Add, ShaderDoc.Field.Const(0.5), op(ShaderDoc.BinOp.Mul, h, ShaderDoc.Field.Const(0.5)))

    /// UV 中心 (0.5,0.5)、外寸 1 の角丸矩形の符号付き距離。内側が負。radius = 0.5 で円。
    pub def roundedRectSdf(radius: Float64): ShaderDoc.Field =
        let r = Float64.min(0.5, Float64.max(0.0, radius));
        let side = axis -> {
            let centered = op(ShaderDoc.BinOp.Sub, ShaderDoc.Field.Uv({axis = axis}), ShaderDoc.Field.Const(0.5));
            op(ShaderDoc.BinOp.Sub, ShaderDoc.Field.Un({op = ShaderDoc.UnOp.Abs, of = centered}), ShaderDoc.Field.Const(0.5 - r))
        };
        let x = side(ShaderDoc.Axis.U);
        let y = side(ShaderDoc.Axis.V);
        let square = a -> {
            let p = op(ShaderDoc.BinOp.Max, a, ShaderDoc.Field.Const(0.0));
            op(ShaderDoc.BinOp.Mul, p, p)
        };
        let outside = ShaderDoc.Field.Un({op = ShaderDoc.UnOp.Sqrt, of = op(ShaderDoc.BinOp.Add, square(x), square(y))});
        let inside = op(ShaderDoc.BinOp.Min, op(ShaderDoc.BinOp.Max, x, y), ShaderDoc.Field.Const(0.0));
        op(ShaderDoc.BinOp.Sub, op(ShaderDoc.BinOp.Add, outside, inside), ShaderDoc.Field.Const(r))

    /// 距離場の内側を盛り上げる面取り。withBumpField の高さやマスクに使う。
    pub def bevel(distance: ShaderDoc.Field, width: Float64): ShaderDoc.Field =
        ShaderDoc.Field.Un({op = ShaderDoc.UnOp.OneMinus, of =
            ShaderDoc.Field.Smoothstep({lo = -Float64.max(0.000001, width), hi = 0.0, of = distance})})
}
