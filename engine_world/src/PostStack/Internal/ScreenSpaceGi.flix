// PostStack.Internal.ScreenSpaceGi — 画面の色と深度から拡散反射を 1 回だけ足す面（半解像度で集め、深度を見て等倍へ戻す）。
// ゲームからは呼ばない（PostStack の中身。入口は PostStack.withScreenSpaceGi）。
pub mod PostStack.Internal.ScreenSpaceGi {
    use ShaderDoc.{Axis, BinOp, Field, TexChan}
    use PostStack.Internal.Passes.{k, p, add, sub, mul, maxF, minF, rgbOf, quotient, magnitude, insideUnit, saturate, sumOf, farDepthPass, toLinear, toSrgb}

    // 視線方向の距離。空は range なので、受け側と送り側の両方から除く。
    def depthOf(): Field = mul(p("gi_range"), Field.Tex({name = farDepthPass(), chan = TexChan.R}))

    pub def gather(): ShaderDoc.Spec =
        let r = Field.Ref;
        let d = r("gi_z");
        let step = (a,b) -> Field.Bin({op = BinOp.Step, a = a, b = b});
        let depth = (x,y) -> Field.Shift({dx = x, dy = y, of = depthOf()});
        // 深度が連続する側の勾配を採用し、床や壁と同一平面上のサンプルは反射光に数えない。
        let slope = (x,y) -> {
            let a = sub(depth(x,y),d);
            let b = sub(d,depth(sub(k(0.0),x),sub(k(0.0),y)));
            Field.Blend({a = a, b = b, by = step(magnitude(b),magnitude(a))})
        };
        let axis = (a: Axis) -> quotient(k(2.0),Field.TexSize({name = farDepthPass(),axis = a}));
        let base = ("gi_z",depthOf()) ::
            ("gi_sx",slope(axis(Axis.U),k(0.0))) :: ("gi_sy",slope(k(0.0),axis(Axis.V))) ::
            ("gi_span",maxF(k(0.01),mul(d,p("gi_spanY")))) ::
            ("gi_radius",minF(k(0.085),quotient(k(1.75),r("gi_span")))) ::
            ("gi_valid",step(d,mul(k(0.9999),p("gi_range")))) :: Nil;
        let ids = List.range(0,12);
        let taps = ids |> List.flatMap(i -> {
            let j = Int32.toFloat64(i);
            let rad = (j+1.5)/13.0;
            let a = j * 2.39996323;
            let dx = r("gix${i}");
            let dy = r("giy${i}");
            let z = r("giz${i}");
            let lateral = mul(k(rad),mul(r("gi_radius"),r("gi_span")));
            let dz = sub(d,z);
            let tangent = add(mul(r("gi_sx"),quotient(dx,axis(Axis.U))),mul(r("gi_sy"),quotient(dy,axis(Axis.V))));
            let incident = saturate(quotient(sub(add(dz,tangent),k(0.003)),add(lateral,magnitude(dz))));
            let falloff = saturate(sub(k(1.0),mul(k(0.4),add(magnitude(dz),lateral))));
            let mid = depth(mul(k(0.5),dx),mul(k(0.5),dy));
            let visible = step(sub(minF(d,z),mul(k(0.2),lateral)),mid);
            let bounds = mul(insideUnit(add(Field.Uv({axis = Axis.U}),dx)),insideUnit(add(Field.Uv({axis = Axis.V}),dy)));
            ("gix${i}",mul(k(rad * Num.cos(a)),mul(p("gi_aspect"),r("gi_radius")))) ::
            ("giy${i}",mul(k(rad * Num.sin(a)),r("gi_radius"))) ::
            ("giz${i}",depth(dx,dy)) ::
            ("giw${i}",mul(mul(bounds,visible),mul(step(z,mul(k(0.9999),p("gi_range"))),mul(incident,falloff)))) :: Nil
        });
        let incoming = c -> mul(mul(r("gi_valid"),k(1.0/12.0)),sumOf(ids |> List.map(i -> {
            let ray = Field.Shift({dx = r("gix${i}"), dy = r("giy${i}"), of = Field.Tex({name = "ps_direct",chan = c})});
            mul(r("giw${i}"),minF(k(3.0),toLinear(ray)))
        })));
        { name = "ps_giGather", cycleRate = 0.0, bindings = List.append(base,taps),
          out = rgbOf(incoming(TexChan.R),incoming(TexChan.G),incoming(TexChan.B)) }

    // 低解像度の反射光を深度付きのバイリニアで戻す。シルエットの手前と奥を混ぜない。
    pub def composite(): ShaderDoc.Spec =
        let r = Field.Ref;
        let dim = (a: Axis) -> Field.TexSize({name = "ps_bounce",axis = a});
        let pos = a -> sub(mul(Field.Uv({axis = a}),dim(a)),k(0.5));
        let frac = a -> Field.Un({op = ShaderDoc.UnOp.Fract,of = pos(a)});
        let at = (a,b) -> quotient(add(Field.Un({op = ShaderDoc.UnOp.Floor,of = pos(a)}),k(b+0.5)),dim(a));
        let base = ("gc_z",depthOf()) :: ("gc_u",frac(Axis.U)) :: ("gc_v",frac(Axis.V)) :: Nil;
        let ids = List.range(0,4);
        let fetch = (i,t) -> Field.At({u = r("gcu${i}"),v = r("gcv${i}"),of = t});
        let taps = ids |> List.flatMap(i -> {
            let y = i / 2;
            let x = i - 2*y;
            let weight = (b,f) -> if (b == 0) sub(k(1.0),r(f)) else r(f);
            let diff = magnitude(sub(fetch(i,depthOf()),r("gc_z")));
            let ok = saturate(sub(k(1.0),quotient(diff,add(k(0.035),mul(k(0.014),r("gc_z"))))));
            ("gcu${i}",at(Axis.U,Int32.toFloat64(x))) ::
            ("gcv${i}",at(Axis.V,Int32.toFloat64(y))) ::
            ("gcw${i}",mul(ok,mul(weight(x,"gc_u"),weight(y,"gc_v")))) :: Nil
        });
        let total = sumOf(ids |> List.map(i -> r("gcw${i}")));
        let mix = (n,c) -> {
            let incoming = sumOf(ids |> List.map(i -> mul(r("gcw${i}"),fetch(i,Field.Tex({name = "ps_bounce",chan = c})))));
            let src = Field.Tex({name = "ps_direct",chan = c});
            let reflectance = minF(k(0.82),add(k(0.06),mul(k(0.72),src)));
            (n,add(toLinear(src),mul(mul(reflectance,r("gc_gain")),incoming)))
        };
        let gain = quotient(p("gi_strength"),maxF(k(0.04),total));
        let light = ("gc_gain",gain) :: mix("gc_r",TexChan.R) :: mix("gc_g",TexChan.G) :: mix("gc_b",TexChan.B) :: Nil;
        { name = "ps_giComposite", cycleRate = 0.0, bindings = List.append(base,List.append(taps,light)),
          out = rgbOf(toSrgb(r("gc_r")),toSrgb(r("gc_g")),toSrgb(r("gc_b"))) }
}
