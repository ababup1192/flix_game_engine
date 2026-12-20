/// 同じ速度場から、反射パスを使わない材質を組み立てる。
pub mod Water3d.Surface {
    use ShaderDoc.{Field, BinOp, UnOp, Axis3, TexChan, Shade}
    use Water3d.Style

    def c(v: Float64): Field = Field.Const(v)
    def mul(x: Field,y: Field): Field = Field.Bin({op=BinOp.Mul,a=x,b=y})
    def add(x: Field,y: Field): Field = Field.Bin({op=BinOp.Add,a=x,b=y})
    def sat(x: Field): Field = Field.Un({op=UnOp.Sat,of=x})
    def step(lo: Float64,hi: Float64,x: Field): Field = Field.Smoothstep({lo=lo,hi=hi,of=x})
    def quantize(n: Float64,x: Field): Field = mul(c(1.0/n),Field.Un({op=UnOp.Floor,of=mul(c(n),x)}))

    pub def planar(p: Water3d.Profile): Bool =
        p#quality == Water3d.Quality.High and (p#style == Style.Photoreal or p#style == Style.Cinematic)

    pub def submerged(p: Water3d.Profile): Bool =
        p#underwater and p#style != Style.Lava and p#style != Style.Mist

    /// 浅瀬と深い場所で集光の焦点を変える。底・魚などの emission に使う。
    pub def caustics(atlas: FlowAtlas.Atlas): Shade =
        let depth = Field.Bin({op=BinOp.Sub,a=FlowAtlas.sample(atlas,3,TexChan.A),b=Field.World({axis=Axis3.Y})});
        let mid = FlowAtlas.sample(atlas,2,TexChan.R);
        let top = Field.Blend({a=FlowAtlas.sample(atlas,0,TexChan.B),b=mid,by=step(0.34,0.79,depth)});
        let flux = Field.Blend({a=top,b=FlowAtlas.sample(atlas,0,TexChan.A),by=step(0.79,1.25,depth)});
        let up = step(0.05,0.84,Field.Normal({axis=Axis3.Y}));
        Shade.Ramp({lo=Color.rgb(0.0,0.0,0.0),hi=Color.rgb(0.91,1.0,0.82),
            field=mul(step(0.82,2.12,flux),mul(up,step(0.0,0.14,depth)))})

    pub def material(p: Water3d.Profile, atlas: FlowAtlas.Atlas, settings: Water3d.Settings): Result[String,Scene3d.Material3d] =
        if (planar(p)) Water3d.Planar.materialFor(p,atlas,settings)
        else if (p#quality != Water3d.Quality.Low and (not FlowAtlas.isValid(atlas) or atlas#tiles != 4)) Err("Invalid flow atlas")
        else Ok(simple(p,atlas,settings))

    def simple(p: Water3d.Profile, atlas: FlowAtlas.Atlas, settings: Water3d.Settings): Scene3d.Material3d =
        let simulated = p#quality != Water3d.Quality.Low;
        let coord = axis -> {
            let pos = Field.World({axis=axis});
            if (p#style == Style.Pixel) quantize(9.0,pos) else pos
        };
        let rate = match p#style {
            case Style.Lava => -0.17
            case Style.Mist => -0.32
            case _ => -0.84
        };
        let noise = Field.At({u=coord(Axis3.X),v=add(coord(Axis3.Z),Field.Time({scale=rate*p#speed,offset=c(0.0)})),
            of=Field.Fbm({scale=if (p#style == Style.Mist) 0.67 else 2.3,octaves=3,seed=29})});
        let n = Field.Ref("flowNoise");
        let white = if (simulated) FlowAtlas.sample(atlas,0,TexChan.G) else step(0.72,0.91,n);
        let eddy = if (simulated) FlowAtlas.sample(atlas,1,TexChan.G) else c(0.0);
        let f = sat(mul(c(p#whitewater),add(white,mul(c(0.38),eddy))));
        let light = sat(add(add(c(0.12),mul(c(0.65*p#ripples),n)),mul(c(0.51),Field.Ref("flowFoam"))));
        let level = match p#style {
            case Style.Toon => step(0.48,0.49,light)
            case Style.Pixel => quantize(4.0,light)
            case Style.LowPoly => quantize(5.0,step(0.25,0.7,light))
            case _ => light
        };
        let lava = p#style == Style.Lava;
        let mist = p#style == Style.Mist;
        let magic = p#style == Style.Fantasy;
        let color = match p#style {
            case Style.Lava => (Color.rgb(0.045,0.008,0.012),Color.rgb(1.0,0.21,0.005))
            case Style.Mist => (Color.rgb(0.46,0.57,0.72),Color.rgb(0.99,1.0,1.0))
            case Style.Fantasy => (Color.rgb(0.09,0.012,0.36),Color.rgb(0.02,1.0,0.89))
            case Style.Toon => (Color.rgb(0.018,0.19,0.54),Color.rgb(0.12,0.79,0.90))
            case Style.Pixel => (Color.rgb(0.077,0.07,0.43),Color.rgb(0.19,0.95,0.84))
            case _ => (p#deep,p#shallow)
        };
        let (lo,hi) = color;
        let band = if (lava) step(0.49,0.59,light) else level;
        let cap = sat(mul(c(p#glints),step(0.62,0.73,light)));
        let channel = (a,b,g) -> Field.Blend({a=Field.Blend({a=c(a),b=c(b),by=Field.Ref("flowBand")}),b=c(g),by=Field.Ref("flowLight")});
        let shade = Shade.Rgb({r=channel(lo#r,hi#r,1.0),g=channel(lo#g,hi#g,if (lava) 0.7 else 1.0),b=channel(lo#b,hi#b,if (lava) 0.05 else 1.0)});
        let alpha = if (mist) mul(c(0.78),step(0.26,0.75,light))
            else if (lava) c(1.0) else sat(add(c(0.69/Float64.max(0.1,p#clarity)),mul(c(0.4),Field.Ref("flowLight"))));
        let spec = {name="flow_surface",cycleRate=0.0,bindings=List#{("flowNoise",noise),("flowFoam",f),("flowBand",band),("flowLight",cap)},
            out=ShaderDoc.Out.Fill({shade=shade,alpha=alpha})};
        let mapped = if (simulated) Scene3d.WaveGrid.withGrid({name=atlas#name,origin=atlas#origin,size=atlas#size,width=0.25},spec) else spec;
        let mat = Scene3d.material(mapped) |> Scene3d.withDoubleSided(true) |> Scene3d.withWaves(settings#waves) |> Scene3d.withAlphaBlend(not lava);
        if (lava or magic) mat |> Scene3d.withEmission(shade) |> Scene3d.withEmissionIntensity(if (lava) 1.8 else 0.48) else mat
}
