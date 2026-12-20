/// XZ 平面に置いた速度場・高さ場を材質から読む。セルの意味はシミュレーションが決める。
pub mod FlowAtlas {
    use ShaderDoc.{Field, BinOp, Axis3, TexChan}

    /// 水平に並ぶ同サイズの格子。origin と size はワールド座標。
    pub type alias Atlas = {name=String,origin=Vec2.Vec2,size=Vec2.Vec2,columns=Int32,rows=Int32,tiles=Int32}

    pub def isValid(a: Atlas): Bool =
        a#tiles > 0 and a#columns > 1 and a#rows > 1 and a#size#x > 0.0 and a#size#y > 0.0 and
        not Float64.isInfinite(a#size#x) and not Float64.isInfinite(a#size#y) and
        not Float64.isNan(a#origin#x) and not Float64.isNan(a#origin#y) and
        not Float64.isInfinite(a#origin#x) and not Float64.isInfinite(a#origin#y)

    /// 作られた格子の外側では隣のタイルと混ぜない。
    pub def sampleAt(a: Atlas, tile: Int32, chan: TexChan, offset: Vec2.Vec2): Field =
        let add = (x,y) -> Field.Bin({op=BinOp.Add,a=x,b=y});
        let scale = (x,k) -> Field.Bin({op=BinOp.Mul,a=x,b=Field.Const(k)});
        let clamp = (x,n) -> {
            let e = Float64.max(0.001,0.5/Int32.toFloat64(n));
            Field.Bin({op=BinOp.Min,a=Field.Const(1.0-e),b=Field.Bin({op=BinOp.Max,a=Field.Const(e),b=x})})
        };
        let u = clamp(add(scale(Field.World({axis=Axis3.X}),1.0/a#size#x),Field.Const((offset#x-a#origin#x)/a#size#x)),a#columns);
        let v = clamp(add(scale(Field.World({axis=Axis3.Z}),1.0/a#size#y),Field.Const((offset#y-a#origin#y)/a#size#y)),a#rows);
        let width = 1.0/Int32.toFloat64(a#tiles);
        Field.At({u=add(scale(u,width),Field.Const(Int32.toFloat64(tile)*width)),v=v,
            of=Field.Sampler({filter=ShaderDoc.FilterMode.Linear,of=Field.Tex({name=a#name,chan=chan})})})

    pub def sample(a: Atlas, tile: Int32, chan: TexChan): Field =
        sampleAt(a,tile,chan,Vec2.zero())

    /// 1 セルずつ両側で読み、ワールド単位あたりの勾配を求める。
    pub def gradient(a: Atlas, tile: Int32, chan: TexChan): {dx=Field,dz=Field} =
        let slope = d -> Field.Bin({op=BinOp.Mul,b=Field.Const(0.5/(d#x+d#y)),a=Field.Bin({op=BinOp.Sub,
            a=sampleAt(a,tile,chan,d),b=sampleAt(a,tile,chan,Vec2.v2(0.0-d#x,0.0-d#y))})});
        {dx=slope(Vec2.v2(a#size#x/Int32.toFloat64(a#columns),0.0)),dz=slope(Vec2.v2(0.0,a#size#y/Int32.toFloat64(a#rows)))}

    /// 速度差が蓄積してテクスチャが伸び続けないよう、位相をずらした 2 組を混ぜる。
    pub def advect(flow: {x=Field,z=Field,first=Field,second=Field,weight=Field}, rate: Float64, field: Field): Field =
        let layer = phase -> ShaderDoc.atWorld((Axis3.X,Axis3.Z),
            Field.Shift({dx=Field.Bin({op=BinOp.Mul,a=flow#x,b=phase}),
                dy=Field.Bin({op=BinOp.Add,a=Field.Time({scale=rate,offset=Field.Const(0.0)}),
                    b=Field.Bin({op=BinOp.Mul,a=flow#z,b=phase})}),of=field}));
        Field.Blend({a=layer(flow#first),b=layer(flow#second),by=flow#weight})

    /// 単位は中心 XZ・半径が m、強さは WGSL 側で決める。
    pub type alias Source = {center=Vec2.Vec2,radius=Float64,strength=Float64}

    pub def inputs(sources: List[Source]): Result[String, Vector[Float64]] =
        let finite = v -> not Float64.isNan(v) and not Float64.isInfinite(v);
        if (List.length(sources)>15) Err("FlowAtlas supports up to 15 sources")
        else if (List.exists(s -> not (finite(s#center#x) and finite(s#center#y) and finite(s#strength) and finite(s#radius) and s#radius>0.0),sources))
            Err("Invalid flow source")
        else Ok(List.flatMap(s -> List#{s#center#x,s#center#y,s#radius,s#strength},sources) |> List.toVector)
}
