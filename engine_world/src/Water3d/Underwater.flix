/// レンズの前面で波と交わる位置を画面へ投影し、その近くにだけ水膜の屈折を加える。
pub mod Water3d.Underwater {
    use ShaderDoc.{Field, Axis, BinOp, UnOp, TexChan}

    /// level はカメラ位置での平均水位。Gerstner 波は投影時に一度だけ足す。
    pub type alias View = {camera=Camera3d.Camera3d,size=Vec2.Vec2,time=Float64,level=Float64,waves=Scene3d.Waves}

    /// 独自のレンズ演出を使う場合も視野と水際の座標は同じものを使う。
    pub type alias Lens = {entry=Field,enabled=Field,close=Field,fast=Field,far=Field,grain=Float64,blur=Float64}

    pub def params(view: View): PostStack.PostParams =
        let heights = boundary(view);
        let start = PostStack.noParams()
            |> PostStack.withParamsFloat("riverTime",view#time)
            |> PostStack.withParamsFloat("waterFar",view#camera#far)
            |> PostStack.withParamsFloat("waterDistance",Float64.abs(view#camera#eye#y-view#level)/Float64.max(0.001,view#camera#near));
        List.range(0,9) |> List.foldLeft((ps,i) ->
            PostStack.withParamsFloat("level${i}",Vector.get(i,heights),ps),start)

    pub def boundary(view: View): Vector[Float64] =
        let cam = {eye={y=view#camera#eye#y-view#level | view#camera#eye} | view#camera};
        let waves = view#waves;
        let t = view#time;
        let half = cam#fovY*0.5;
        let height = 2.0*Float64.max(0.0001,cam#near)*Num.sin(half)/Num.cos(half);
        let width = height*view#size#x/Float64.max(1.0,view#size#y);
        let center = Vec3.add(cam#eye,Vec3.mul(Camera3d.forward(cam),cam#near));
        Vector.range(0,9) |> Vector.map(i -> {
            let x = (Int32.toFloat64(i)/8.0-0.5+cam#lensShift#x)*width;
            let p = Vec3.add(center,Vec3.mul(Camera3d.right(cam),x));
            let up = Camera3d.up(cam);
            let vertical = if (Float64.abs(up#y)<0.00001) 0.00001 else up#y;
            let level = (Scene3d.waveOffsetAt(waves,p,1.0,t))#y;
            let at = Vec3.add(p,Vec3.mul(up,(level-p#y)/vertical));
            let offset = Scene3d.waveOffsetAt(waves,at,1.0,t);
            let origin = Vec3.sub(at,Vec3.v3(offset#x,0.0,offset#z));
            let y = (Scene3d.waveOffsetAt(waves,origin,1.0,t))#y;
            0.5+cam#lensShift#y+(p#y-y)/(height*vertical)
        })

    def mul(a: Field,b: Field): Field = Field.Bin({op=BinOp.Mul,a=a,b=b})
    def add(a: Field,b: Field): Field = Field.Bin({op=BinOp.Add,a=a,b=b})
    def sub(a: Field,b: Field): Field = Field.Bin({op=BinOp.Sub,a=a,b=b})
    def c(v: Float64): Field = Field.Const(v)
    def sat(a: Field): Field = Field.Un({op=UnOp.Sat,of=a})
    def fade(a: Field,lo: Float64,hi: Float64): Field = Field.Smoothstep({lo=lo,hi=hi,of=a})

    // The mirrored bed is unreliable at the port and at grazing angles.
    // Give those rays a short diffuse path through the surrounding water.
    pub def reflection(f: Field, tint: Float64): Field =
        let wet = Field.Ref("wwet");
        let near = sub(c(1.0),fade(Field.Ref("wdist"),0.17,0.95));
        let grazing = sub(c(1.0),fade(Field.Ref("wcos"),0.04,0.58));
        let weight = mul(wet,mul(Field.Ref("wF"),add(c(0.19),add(mul(c(0.24),grazing),mul(c(0.19),near)))));
        let haze = mul(c((tint-0.52)*1.23),add(c(0.63),mul(c(0.32),Field.Ref("wkey"))));
        Field.Blend({a=f,b=haze,by=weight})

    // Use the exact wet/dry coordinate of the water shader, including GPU height.
    pub def film(color: Field, tint: Float64): Field =
        let gap = mul(Field.Ref("wlensGap"),Field.Param({name="wportRadius"}));
        let strip = (center,width) -> Field.Un({op=UnOp.OneMinus,of=Field.Smoothstep({lo=0.0,hi=width,
            of=Field.Un({op=UnOp.Abs,of=sub(gap,Field.Const(center))})})});
        let dark = mul(color,sub(Field.Const(1.0),mul(Field.Const(0.095),strip(0.0018,0.0054))));
        add(dark,mul(Field.Const(0.078*tint),strip(-0.002,0.0036)))

    pub def finish(t: Float64, base: PostStack.Stack): PostStack.Stack =
        let close = sub(c(1.0),fade(Field.Param({name="waterDistance"}),0.6,1.9));
        finishWith({entry=c(0.0),enabled=c(1.0),close=close,fast=c(0.0),far=Field.Param({name="waterFar"}),grain=0.0,blur=0.0},t,base)

    pub def finishWith(lens: Lens,t: Float64, base: PostStack.Stack): PostStack.Stack =
        let u = Field.Uv({axis=Axis.U});
        let v = Field.Uv({axis=Axis.V});
        let x = sub(u,c(0.5));
        let y = sub(v,c(0.48));
        let time = Field.Param({name="riverTime"});
        let waterline = List.range(0,9) |> List.foldLeft((s,i) -> {
            let dist = Field.Un({op=UnOp.Abs,of=sub(mul(u,c(8.0)),c(Int32.toFloat64(i)))});
            add(s,mul(Field.Param({name="level${i}"}),sat(sub(c(1.0),dist))))
        },c(0.0));
        let gap = sub(v,waterline);
        let path = mul(lens#far,Field.Tex({name=PostStack.depthName(),chan=TexChan.R}));
        let edgeGap = add(gap,mul(c(0.228),lens#entry));
        let wet = mul(lens#enabled,fade(edgeGap,-0.205,-0.036));
        let close = lens#close;
        let veil = mul(close,sub(c(1.0),fade(Field.Un({op=UnOp.Abs,of=edgeGap}),0.026,0.136)));
        let fast = lens#fast;
        let edge = fade(add(mul(x,x),mul(y,y)),0.031,0.36);
        let spread = mul(edge,add(c(lens#blur),mul(c(0.0041),fast)));
        let fract = a -> Field.Un({op=UnOp.Fract,of=a});
        let noise = fract(mul(c(52.982),fract(add(add(mul(u,c(64.42)),mul(v,c(3.502))),mul(time,c(3.73))))));
        let bindings = List#{("shutter",spread),("grain",mul(c(lens#grain),sub(noise,c(0.5)))),
            ("dive",wet),("meniscus",veil),
            ("path",mul(wet,mul(add(c(0.45),mul(close,c(0.55))),fade(path,0.44,3.12))))};
        let channel = (chan,loss,scatter) -> {
            let tex = Field.Sampler({filter=ShaderDoc.FilterMode.Linear,of=Field.Tex({name=PostStack.postName(),chan=chan})});
            let tap = k -> {
                let a = mul(c(k),Field.Ref("shutter"));
                Field.At({u=sat(add(u,mul(x,a))),v=sat(add(v,mul(y,a))),of=tex})
            };
            let blur = mul(c(0.25),add(add(tap(-2.0),tap(-1.0)),add(tap(1.0),tap(2.0))));
            let read = dy -> Field.At({u=u,v=sat(add(v,c(dy))),of=tex});
            let film = mul(c(0.25),add(add(read(-0.031),read(-0.012)),add(read(0.012),read(0.031))));
            let color = Field.Blend({a=Field.Mix({a=tex,b=blur,t=0.69}),b=film,by=mul(c(0.75),Field.Ref("meniscus"))});
            let grade = mul(color,sub(c(1.0),mul(c(loss),Field.Ref("dive"))));
            let medium = Field.Blend({a=grade,b=c(scatter),by=mul(c(0.86),Field.Ref("path"))});
            sat(add(medium,Field.Ref("grain")))
        };
        let rgb = ShaderDoc.Shade.Rgb({r=channel(TexChan.R,0.24,0.012),g=channel(TexChan.G,0.08,0.238),b=channel(TexChan.B,0.045,0.263)});
        let spec = {name="river_finish",cycleRate=0.0,bindings=bindings,out=ShaderDoc.Out.Fill({shade=rgb,alpha=c(1.0)})};
        let layer = {name="river_finish",at=PostStack.CustomAt.AfterViewTransform,scale=1.0,spec=spec,reads=PostStack.Read.SceneColor :: PostStack.Read.SceneDepth :: Nil};
        base |> PostStack.withTime(Clock.after(t,Clock.zero()))
             |> PostStack.withCustom(layer :: (PostStack.fieldsOf(base))#custom)
}
