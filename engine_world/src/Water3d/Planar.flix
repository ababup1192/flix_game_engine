/// 水平な水面の反射・透過。WebGPU で水面を描く前に 反射色・反射深度・透過色・透過深度の描画先を用意する。
pub mod Water3d.Planar {
    use ShaderDoc.{Field, Axis3, BinOp, UnOp, TexChan, Shade}

    /// 水面からの距離を反転する。上下の反転は材質の側で戻す。
    pub def mirror(level: Float64, cam: Camera3d.Camera3d): Camera3d.Camera3d =
        { eye = { y = 2.0*level - cam#eye#y | cam#eye }, pitch = 0.0 - cam#pitch, roll = 0.0 - cam#roll,
          lensShift = { y = 0.0 - cam#lensShift#y | cam#lensShift } | cam }

    /// 両方とも水面を除いた場面。reflected は目と同じ側、through は透けて見える物を渡す。
    pub def passes(level: Float64, reflected: Scene3d.Scene3dCmd, through: Scene3d.Scene3dCmd): Render.PassPlan =
        let layer = (name, cmd) -> { name = name, clear = RenderTarget.LoadOp.ClearTransparent, items = Render.scene3d(Vec2.zero(),cmd) :: Nil };
        let refl = { camera = mirror(level,through#camera), rayVolumes = Nil | reflected };
        let depth = { output=Scene3d.Output.Depth({near=0.0,range=through#camera#far}),rayVolumes=Nil,sky=None | through };
        let mirrorDepth = {output=depth#output,sky=None | refl};
        let plan = Render.passPlan(List#{layer("water3d_mirror",refl),layer("water3d_mirror_depth",mirrorDepth),layer("water3d_through",{rayVolumes = Nil | through}),layer("water3d_depth",depth)});
        let reflectedTarget = RenderTarget.withHdr({scale=0.66 | RenderTarget.defaultDescriptor()});
        let fullTarget = RenderTarget.withHdr(RenderTarget.defaultDescriptor());
        let targets = List.toMap(List#{("water3d_mirror",reflectedTarget),("water3d_through",fullTarget),
                                      ("water3d_mirror_depth",reflectedTarget),("water3d_depth",fullTarget)});
        { targets = targets | plan }

    def k(x: Float64): Field = Field.Const(x)
    def param(n: String): Field = Field.Param({name=n})
    def mul(a: Field,b: Field): Field = Field.Bin({op=BinOp.Mul,a=a,b=b})
    def add(a: Field,b: Field): Field = Field.Bin({op=BinOp.Add,a=a,b=b})
    def sub(a: Field,b: Field): Field = Field.Bin({op=BinOp.Sub,a=a,b=b})
    def div(a: Field,b: Field): Field = Field.Bin({op=BinOp.Div,a=a,b=b})
    def square(a: Field): Field = mul(a,a)
    def sat(a: Field): Field = Field.Un({op=UnOp.Sat,of=a})
    def root(a: Field): Field = Field.Un({op=UnOp.Sqrt,of=Field.Bin({op=BinOp.Max,a=k(0.0),b=a})})
    def dot3(key: String): Field =
        add(add(mul(Field.Ref("wx"),param(key+"x")),mul(Field.Ref("wy"),param(key+"y"))),mul(Field.Ref("wz"),param(key+"z")))

    /// 画角、レンズシフト、画面の縦横比が変わっても同じ材質を使う。
    pub def withView(level: Float64, scene: Scene3d.Scene3dCmd, m: Scene3d.Material3d): Scene3d.Material3d =
        let c = scene#camera;
        let focal = 0.5*Num.cos(c#fovY*0.5)/Num.sin(c#fovY*0.5);
        let axis = (key: String, v: Vec3.Vec3, ps) -> (key+"x",v#x) :: (key+"y",v#y) :: (key+"z",v#z) :: ps;
        let up = Camera3d.up(c);
        let vertical = if (Float64.abs(up#y) < 0.00001) 0.00001 else up#y;
        let params = List#{("wfu",focal*scene#size#y/scene#size#x),("wfv",focal),
                            ("wcx",0.5-c#lensShift#x),("wcy",0.5+c#lensShift#y),
                            ("wh",c#eye#y-level),("wfar",c#far),("wportRadius",c#near)}
            |> axis("we",c#eye) |> axis("wf",Camera3d.forward(c))
            |> axis("wr",Camera3d.right(c)) |> axis("wu",{y=vertical | up});
        let sky = match scene#sky {
            case Some(bg) => Scene3d.skyFieldsOf(bg)
            case None => Scene3d.skyFieldsOf(Scene3d.gradientSky(scene#environment#ambient,scene#environment#ambient,scene#environment#ambient))
        };
        let rgb = (key,col: Color,ps) -> (key+"r",Texture3d.srgbToLinear(col#r)) ::
            (key+"g",Texture3d.srgbToLinear(col#g)) :: (key+"b",Texture3d.srgbToLinear(col#b)) :: ps;
        let lights = match scene#directionalLight {
            case None => ("wsunPower",0.0) :: params
            case Some(light) =>
                let d = light#direction;
                let norm = Num.sqrt(d#x*d#x+d#y*d#y+d#z*d#z);
                let dir = Vec3.mul(d,-1.0/Float64.max(norm,0.00001));
                (("wsunPower",light#intensity) :: params) |> axis("wsun",dir) |> rgb("wlight",light#color)
        };
        Scene3d.withParamValues(lights |> rgb("wsky",sky#zenith) |> rgb("whorizon",sky#horizon),m)

    /// レンズ前面 9 点の投影位置（上端 0、下端 1）。一部だけ水中の時に画素ごとに媒質を判定する。
    pub def withPort(line: Vector[Float64], m: Scene3d.Material3d): Scene3d.Material3d =
        if (Vector.length(line) != 9) m else {
            let values = List.range(0,9) |> List.map(i -> ("wlens${i}",Vector.get(i,line)));
            Scene3d.withParamValues(("wportOn",1.0) :: values,m)
        }

    /// 屈折率 1.333 の界面。透過側の距離には不透明な面の深度を使う。
    pub def material(settings: Water3d.Settings): Scene3d.Material3d =
        materialWithSlope(settings,k(0.0),k(0.0))

    /// X、Z 方向の水位の勾配を加える。傾きは水位差を水平距離で割った値。
    pub def materialWithSlope(settings: Water3d.Settings, dx: Field, dz: Field): Scene3d.Material3d =
        materialWithFlow(settings,dx,dz,{vx=k(0.0),vz=k(0.0),turbulence=k(0.0)})

    /// 速度は平均流からの差（世界座標 / 秒）。乱流強度は 0..1。
    pub def materialWithFlow(settings: Water3d.Settings, dx: Field, dz: Field,
            flow: {vx=Field,vz=Field,turbulence=Field}): Scene3d.Material3d =
        materialWithGrid(settings,dx,dz,flow,None)

    /// grid の R は世界座標の高さ。法線には合計の傾きを渡し、頂点では高さだけを足す。
    pub def materialWithGrid(settings: Water3d.Settings, dx: Field, dz: Field,
            flow: {vx=Field,vz=Field,turbulence=Field}, grid: Option[Scene3d.WaveGrid.Grid]): Scene3d.Material3d =
        surface(settings,dx,dz,flow,grid,false,None)

    /// 格子 2 の GBA は日照、曲率、上半球の輝度。4 分割では格子 3 に上半球の線形 RGB を置く。
    pub def materialWithRiverOptics(settings: Water3d.Settings, dx: Field, dz: Field,
            flow: {vx=Field,vz=Field,turbulence=Field}, grid: Scene3d.WaveGrid.Grid): Scene3d.Material3d =
        surface(settings,dx,dz,flow,Some(grid),true,None)

    // WhyNot: レンズ中心の高さだけでは、視線ごとの接水時刻を求められない。
    @DontInline
    def lensGap(grid: Option[Scene3d.WaveGrid.Grid],river: Bool,detail: Option[Detail],boundary: Field): Field =
        let r = n -> Field.Ref(n);
        let gap = sub(r("wv0"),boundary);
        match grid {
            case Some(g) if river =>
                let radius = param("wportRadius");
                let at = (eye,ray,origin,size,e) -> {
                    let p = add(param(eye),mul(radius,div(r(ray),r("wdist"))));
                    add(k(e),mul(k(1.0-2.0*e),sat(div(sub(p,k(origin)),k(size)))))
                };
                let u = mul(k(g#width),at("wex","wx",g#origin#x,g#size#x,match detail { case Some(d) => d#edgeX case None => 0.001 }));
                let v = at("wez","wz",g#origin#y,g#size#y,match detail { case Some(d) => d#edgeZ case None => 0.001 });
                let sample = (coord,chan) -> Field.At({u=coord,v=v,of=Field.Sampler({filter=ShaderDoc.FilterMode.Linear,of=Field.Tex({name=g#name,chan=chan})})});
                // boundary は基準水位からの相対位置なので、格子のうち波の変位だけを加える。
                let height = match detail {
                    case None => sample(u,TexChan.R)
                    case Some(_) => sub(sample(u,TexChan.R),sample(add(u,k(0.75)),TexChan.A))
                };
                let sphere = sub(div(r("wy"),r("wd")),div(r("wy"),r("wdist")));
                let correction = mul(div(param("wfv"),param("wuy")),add(sphere,div(height,radius)));
                let near = sub(k(1.0),Field.Smoothstep({lo=0.12,hi=0.21,of=Field.Un({op=UnOp.Abs,of=param("wh")})}));
                add(gap,mul(near,correction))
            case _ => gap
        }

    /// 高品質版の追加項目。内部の binding 名をゲーム側の API にしない。
    type alias Detail = {edgeX=Float64,edgeZ=Float64,energy=Field -> Field,dx=Field -> Field,dz=Field -> Field,roughness=Field,
        glint=Field -> Field,extras=List[(String,Field)],finish=(Field,Float64,Float64) -> Field}

    def detailOf(atlas: FlowAtlas.Atlas, profile: Water3d.Profile, settings: Water3d.Settings): Detail =
        let c = v -> Field.Const(v);
        let r = n -> Field.Ref(n);
        let add = (a,b) -> Field.Bin({op=BinOp.Add,a=a,b=b});
        let sub = (a,b) -> Field.Bin({op=BinOp.Sub,a=a,b=b});
        let mul = (a,b) -> Field.Bin({op=BinOp.Mul,a=a,b=b});
        let inv = x -> sub(c(1.0),x);
        let sat = x -> Field.Un({op=ShaderDoc.UnOp.Sat,of=x});
        let step = (lo,hi,a) -> Field.Smoothstep({lo=lo,hi=hi,of=a});
        let mix = (a,b,w) -> Field.Blend({a=a,b=b,by=w});
        let drift = (field,rate) -> FlowAtlas.advect({x=r("wflowx"),z=r("wflowz"),
            first=r("wtime0"),second=r("wtime1"),weight=r("wweight")},if (profile#speed == 1.32) rate else rate*profile#speed/1.32,field);
        let gust = drift(Field.Fbm({octaves=3,scale=2.8,seed=61}),-0.94);
        let patch = add(c(0.63),mul(c(0.91),step(0.24,0.73,gust)));
        let churn = FlowAtlas.sample(atlas,1,TexChan.G);
        let spread = FlowAtlas.sample(atlas,2,TexChan.B);
        let alpha = add(add(c(0.012),mul(c(0.012),spread)),add(mul(c(0.018),churn),mul(c(0.034),r("wblur"))));
        // Rotate the shortest band away from the long waves. Use a second
        // drift speed to break up sun streaks without adding screen noise.
        let shear = chan -> {
            let u = Field.Uv({axis=ShaderDoc.Axis.U});
            let v = Field.Uv({axis=ShaderDoc.Axis.V});
            let slope = Field.Sampler({filter=ShaderDoc.FilterMode.Linear,of=Field.Tex({name=settings#normalTexture,chan=chan})});
            let band = Field.At({u=sub(mul(c(1.42),u),mul(c(0.97),v)),v=add(mul(c(0.97),u),mul(c(1.42),v)),of=slope});
            sub(drift(band,-1.49),c(0.5))
        };
        // Transform the sampled gradient back into world XZ (transpose of the UV rotation).
        let sheen = (x,z,base) -> {
            let slope = add(mul(c(x),shear(TexChan.R)),mul(c(z),shear(TexChan.G)));
            let fade = inv(step(0.006,0.029,r("wpixel")));
            add(base,mul(mul(c(0.32),mul(fade,r("wenergy"))),slope))
        };
        let glint = v -> {
                let aperture = add(c(0.39),mul(c(0.61),step(0.23,0.92,r("wdist"))));
                let core = add(c(0.56),mul(c(1.46),step(0.996,0.9999,r("wnh"))));
                let soft = Field.Bin({op=BinOp.Div,a=v,b=add(c(1.0),mul(c(0.021),v))});
                scaleBy(profile#glints,mul(aperture,mul(soft,core)))
        };
        let foam = FlowAtlas.sample(atlas,0,TexChan.G);
        let air = FlowAtlas.sample(atlas,1,TexChan.R);
        let lip = sub(foam,FlowAtlas.sampleAt(atlas,0,TexChan.G,Vec2.v2(0.012,-0.0625)));
        let lace = drift(Field.Worley({scale=48.0,seed=91,out=ShaderDoc.WorleyOut.F2mF1}),-1.27);
        let fine = drift(Field.Fbm({octaves=3,scale=42.0,seed=73}),-1.27);
        let coarse = drift(Field.Fbm({octaves=3,scale=9.0,seed=17}),-1.14);
        // The projected pixel size limits the smallest resolvable bubble.
        let bubbles = mix(inv(step(0.016,0.18,lace)),c(0.29),step(0.005,0.022,r("wpixel")));
        let beam = mul(mul(r("wkey"),inv(r("wwet"))),add(c(0.14),mul(c(0.86),r("wnl"))));
        let white = step(0.28,0.86,add(foam,mul(c(0.31),coarse)));
        let detail = add(mul(c(0.70),r("pores")),mul(c(0.30),r("bubbleRims")));
        let coverage = mul(white,add(c(0.28),mul(c(0.72),step(0.12,0.77,detail))));
        let edge = mul(step(0.025,0.41,lip),add(c(0.3),mul(c(0.7),r("pores"))));
        let ao = add(c(0.51),mul(c(0.49),step(-0.38,0.12,lip)));
        let facet = mul(step(0.57,0.96,r("bubbleRims")),step(0.45,0.92,r("pores")));
        let direct = mul(beam,add(c(0.75),add(mul(c(1.47),facet),mul(c(1.06),edge))));
        let scatter = mul(air,add(c(0.091),mul(c(0.175),beam)));
        // A facet can see a bright gap between trees even when the sun is occluded.
        let openSky = mul(step(0.048,0.36,r("wrayY")),step(0.67,1.62,r("wenvg")));
        let sky = mul(mul(inv(r("wwet")),r("waperture")),mul(openSky,Field.Pow({of=r("wF"),p=0.55})));
        let extras = List#{("skyRim",sky),("pores",step(0.34,0.63,fine)),("bubbleRims",bubbles),("capCover",coverage),
            ("capSky",mul(ao,add(c(0.60),mul(c(0.40),detail)))),("capSun",mul(ao,direct)),("entrained",scatter)};
        let brighten = (f,tint,warm) -> {
            let clear = add(Water3d.Underwater.reflection(f,tint),mul(c(tint),add(r("entrained"),mul(c(0.52),r("skyRim")))));
            let cap = add(mul(c(tint),r("capSky")),mul(c(warm),r("capSun")));
            Water3d.Underwater.film(mix(clear,cap,sat(scaleBy(profile#whitewater,r("capCover")))),tint)
        };
        {edgeX=Float64.max(0.001,0.5/Int32.toFloat64(atlas#columns)),edgeZ=Float64.max(0.001,0.5/Int32.toFloat64(atlas#rows)),
         energy=v -> scaleBy(profile#ripples,mul(v,patch)),dx=v -> sheen(0.826,0.564,v),
         dz=v -> sheen(-0.564,0.826,v),roughness=alpha,glint=glint,extras=extras,finish=brighten}

    def scaleBy(n: Float64, v: Field): Field = if (n == 1.0) v else mul(k(n),v)

    /// 4 枚の格子に対応する材質。高さと傾きは同じセル間隔を使う。
    pub def materialFor(profile: Water3d.Profile, a: FlowAtlas.Atlas, settings: Water3d.Settings): Result[String,Scene3d.Material3d] =
        if (not FlowAtlas.isValid(a) or a#tiles != 4 or settings#unitsPerMeter != 1.0)
            Err("River optics require four valid tiles in metres")
        else {
            let slopeAt = FlowAtlas.gradient(a,0,TexChan.R);
            let flow = {vx=FlowAtlas.sample(a,1,TexChan.B),vz=FlowAtlas.sample(a,1,TexChan.A),turbulence=FlowAtlas.sample(a,1,TexChan.G)};
            let grid = {name=a#name,origin=a#origin,size=a#size,width=0.25};
            let details = detailOf(a,profile,settings);
            Ok(surface(settings,slopeAt#dx,slopeAt#dz,flow,Some(grid),true,Some(details))
                |> Scene3d.withBumpField(FlowAtlas.sample(a,0,TexChan.R),1.0))
        }

    def surface(settings: Water3d.Settings, dx: Field, dz: Field,
            flow: {vx=Field,vz=Field,turbulence=Field}, grid: Option[Scene3d.WaveGrid.Grid], river: Bool, detail: Option[Detail]): Scene3d.Material3d =
        let (s,_) = Water3d.Internal.Spec.validLength(settings);
        let spec = Water3d.Internal.Spec.spec(if (river) {deepColor=Color.rgb(0.0,0.0,0.0) | s} else s);
        let r = n -> Field.Ref(n);
        let one = k(1.0);
        let ratio = (a,b) -> square(div(sub(a,b),add(a,b)));
        let ci = r("wcos");
        let ct = r("wct");
        let eta = r("weta");
        let rs = ratio(mul(eta,ci),ct);
        let rp = ratio(ci,mul(eta,ct));
        let bend = k(s#refraction);
        // 風波、流れに沿う小波、短い毛細波を異なる速さで動かす。
        // 局所流速で座標を変形する。位相の折り返しはもう一方の波だけを表示する。
        let phase = offset -> sub(Field.Un({op=UnOp.Fract,of=Field.Time({scale=1.65,offset=k(offset)})}),k(0.5));
        let band = (chan,scale,vx,vz) -> {
            let layer = t -> ShaderDoc.atWorld((Axis3.X,Axis3.Z),Field.Shift({
                dx=mul(r("wflowx"),t),dy=mul(r("wflowz"),t),
                of=Field.Scaled({factor=scale,scroll=Vec2.v2(vx,vz),of=Field.Sampler({filter=ShaderDoc.FilterMode.Linear,of=Field.Tex({name=s#normalTexture,chan=chan})})})}));
            Field.Blend({a=layer(r("wtime0")),b=layer(r("wtime1")),by=r("wweight")})
        };
        let derivative = expr -> Field.Un({op=UnOp.Fwidth,of=expr});
        let currentBand = (chan,scale,x,z) -> if (river) {
            let weight = Field.Smoothstep({lo=0.48,hi=2.0,of=mul(k(16.0*scale*s#unitsPerMeter),r("wpixel"))});
            Field.Blend({a=band(chan,scale,z,x),b=k(0.5),by=weight})
        } else band(chan,scale,x,z);
        let ripple = chan -> add(mul(k(0.38),sub(currentBand(chan,0.41,-0.28,0.017),k(0.5))),
            mul(r("wenergy"),add(mul(k(0.32),sub(currentBand(chan,1.17,-0.78,-0.08),k(0.5))),
                mul(k(0.20),sub(currentBand(chan,3.1,-1.98,0.14),k(0.5))))));
        let slope = (axis,chan,gradient) -> add(sub(Field.Normal({axis=axis}),gradient),ripple(chan));
        let normalDot = key -> add(param(key+"y"),add(mul(param(key+"x"),r("wnx")),mul(param(key+"z"),r("wnz"))));
        let blend = (a,b,by) -> Field.Blend({a=a,b=b,by=by});
        let capped = t -> Field.Bin({op=BinOp.Min,a=k(1.35*s#unitsPerMeter),b=Field.Bin({op=BinOp.Max,a=k(0.0),b=t})});
        let depthAt = (u,v) -> mul(param("wfar"),Field.At({u=sat(u),v=sat(v),of=Field.Tex({name="water3d_depth",chan=TexChan.R})}));
        let projectAt = (key,center,focal,dist) -> {
            let reach = add(one,mul(eta,div(dist,r("wdist"))));
            let at = axis -> add(mul(dot3(axis),reach),mul(mul(r("wbend"),dist),normalDot(axis)));
            add(param(center),mul(focal,div(at(key),at("wf"))))
        };
        let pu = d -> projectAt("wr","wcx",param("wfu"),d);
        let pv = d -> projectAt("wu","wcy",sub(k(0.0),param("wfv")),d);
        let nv = add(r("wy"),add(mul(r("wnx"),r("wx")),mul(r("wnz"),r("wz"))));
        let boundary = List.range(0,9) |> List.foldLeft((acc,i) -> {
            let d = sub(mul(k(8.0),r("wu0")),k(Int32.toFloat64(i)));
            add(acc,mul(param("wlens${i}"),sat(sub(one,Field.Un({op=UnOp.Abs,of=d})))))
        },k(0.0));
        // WhyNot: 水平な鏡の UV だけでは、同じ傾きの波が遠景と近景を同じ幅で動かす。
        let mirrorZ = d -> Field.Bin({op=BinOp.Max,a=k(0.001),b=add(r("wmstart"),mul(r("wmforward"),d))});
        let mirrorUv = (axis,dir,center,focal,d) ->
            add(center,mul(focal,div(add(add(dot3(axis),mul(r("wmheight"),param(axis+"y"))),mul(dir,d)),mirrorZ(d))));
        let mu = d -> mirrorUv("wr",r("wmright"),param("wcx"),param("wfu"),d);
        let mv = d -> mirrorUv("wu",r("wmup"),sub(one,param("wcy")),param("wfv"),d);
        let mirrorDistance = (u,v) -> mul(param("wfar"),Field.At({u=sat(u),v=sat(v),of=Field.Tex({name="water3d_mirror_depth",chan=TexChan.R})}));
        let along = axis -> add(sub(div(dot3(axis),r("wdist")),mul(r("wmdot"),normalDot(axis))),mul(r("wmflip"),param(axis+"y")));
        let reach = depth -> Field.Bin({op=BinOp.Min,a=k(7.0*s#unitsPerMeter),b=Field.Bin({op=BinOp.Max,a=k(0.02*s#unitsPerMeter),b=sub(depth,r("wdist"))})});
        let onScreen = a -> Field.Smoothstep({lo=0.0,hi=0.052,of=Field.Bin({op=BinOp.Min,a=a,b=sub(one,a)})});
        let fields = List#{
            ("wx",sub(Field.World({axis=Axis3.X}),param("wex"))),
            ("wy",sub(Field.World({axis=Axis3.Y}),param("wey"))),
            ("wz",sub(Field.World({axis=Axis3.Z}),param("wez"))),
            ("wd",dot3("wf")),
            ("wdist",root(add(square(r("wx")),add(square(r("wy")),square(r("wz")))))),
            ("wu0",add(param("wcx"),mul(param("wfu"),div(dot3("wr"),r("wd"))))),
            ("wv0",sub(param("wcy"),mul(param("wfv"),div(dot3("wu"),r("wd"))))),
            ("wtime0",phase(0.0)),("wtime1",phase(0.5)),
            ("wweight",Field.Smoothstep({lo=0.0,hi=0.5,of=Field.Un({op=UnOp.Abs,of=r("wtime0")})})),
            ("wflowx",mul(k(-0.42),flow#vx)),("wflowz",mul(k(-0.42),flow#vz)),
            ("wenergy",{ let v = mul(add(k(0.78),mul(k(1.5),flow#turbulence)),sub(one,mul(k(0.7),Field.Smoothstep({lo=5.0,hi=15.0,of=r("wdist")})))); match detail { case None => v case Some(d) => d#energy(v) } }),
            ("wpixel",if (river) root(add(square(derivative(r("wx"))),square(derivative(r("wz"))))) else k(0.0)),
            ("wnx",{ let v = slope(Axis3.X,TexChan.R,dx); match detail { case None => v case Some(d) => d#dx(v) } }),
            ("wnz",{ let v = slope(Axis3.Z,TexChan.G,dz); match detail { case None => v case Some(d) => d#dz(v) } }),
            ("wnorm",root(add(one,add(square(r("wnx")),square(r("wnz")))))),
            ("wcos",sat(div(Field.Un({op=UnOp.Abs,of=nv}),mul(r("wdist"),r("wnorm"))))),
            ("wlensGap",lensGap(grid,river,detail,boundary)),
            ("wwet",blend(Field.Smoothstep({lo = -0.045,hi=0.045,of=sub(k(0.0),param("wh"))}),
                Field.Smoothstep({lo = -0.018,hi=0.018,of=r("wlensGap")}),param("wportOn"))),
            ("weta",Field.Blend({a=k(1.0/1.333),b=k(1.333),by=r("wwet")})),
            ("wct",root(sub(one,mul(square(eta),sub(one,square(ci)))))),
            ("wF",sat(mul(k(0.5),add(rs,rp)))),
            // Snell の式で方向を決め、透過画像の深度で距離を再推定する。
            ("wbend",div(mul(sub(mul(eta,ci),ct),sub(one,mul(k(2.0),r("wwet")))),r("wnorm"))),
            ("wpath",capped(Field.SceneDepthDifference({vertical=false}))),
            ("wtravel",mul(r("wwet"),Field.Bin({op=BinOp.Min,a=r("wdist"),b=k(5.0*s#unitsPerMeter)}))),
            ("wdu",mul(bend,r("wnx"))),("wdv",mul(bend,r("wnz"))),
            ("wtrialU",pu(r("wpath"))),("wtrialV",pv(r("wpath"))),
            ("westimate",capped(sub(depthAt(r("wtrialU"),r("wtrialV")),r("wdist")))),
            ("wsecond",blend(r("wpath"),r("westimate"),k(0.82))),
            ("wsecondU",pu(r("wsecond"))),("wsecondV",pv(r("wsecond"))),
            ("wdepth2",sub(depthAt(r("wsecondU"),r("wsecondV")),r("wdist"))),
            ("werror",Field.Un({op=UnOp.Abs,of=sub(capped(r("wdepth2")),r("wsecond"))})),
            ("wtrust",mul(sub(one,r("wwet")),sub(one,Field.Smoothstep({lo=0.07*s#unitsPerMeter,hi=0.31*s#unitsPerMeter,of=r("werror")})))),
            ("wtu",blend(r("wtrialU"),r("wsecondU"),r("wtrust"))),
            ("wtv",blend(r("wtrialV"),r("wsecondV"),r("wtrust"))),
            ("wclear",blend(Field.Smoothstep({lo=0.0,hi=0.10*s#unitsPerMeter,of=r("wdepth2")}),one,r("wwet"))),
            ("wvalid",Field.Smoothstep({lo=0.0,hi=0.08,of=Field.Bin({op=BinOp.Min,a=Field.Bin({op=BinOp.Min,a=r("wtu"),b=sub(one,r("wtu"))}),b=Field.Bin({op=BinOp.Min,a=r("wtv"),b=sub(one,r("wtv"))})})})),
            ("wmheight",mul(k(-2.0),add(r("wy"),param("wh")))),
            ("wmstart",add(r("wd"),mul(r("wmheight"),param("wfy")))),
            ("wmdot",div(mul(k(2.0),nv),mul(r("wdist"),square(r("wnorm"))))),
            ("wmflip",mul(k(2.0),sub(r("wmdot"),div(r("wy"),r("wdist"))))),
            ("wmforward",along("wf")),("wmright",along("wr")),("wmup",along("wu")),
            ("wmfirst",mirrorDistance(mu(k(0.14*s#unitsPerMeter)),mv(k(0.14*s#unitsPerMeter)))),
            ("wmtravel",blend(k(3.6*s#unitsPerMeter),reach(r("wmfirst")),Field.Smoothstep({lo=0.0,hi=0.05,of=sub(r("wmfirst"),r("wdist"))}))),
            ("wmprobe",mirrorDistance(mu(r("wmtravel")),mv(r("wmtravel")))),
            ("wmfit",blend(r("wmtravel"),reach(r("wmprobe")),mul(k(0.82),Field.Smoothstep({lo=0.0,hi=0.08,of=sub(r("wmprobe"),r("wdist"))})))),
            ("wmu",mu(r("wmfit"))),("wmv",mv(r("wmfit"))),
            ("wmin",mul(mul(onScreen(r("wmu")),onScreen(r("wmv"))),Field.Smoothstep({lo=0.01,hi=0.24,of=r("wmforward")}))),
            ("wmhit",mirrorDistance(r("wmu"),r("wmv"))),
            ("wmvalid",mul(r("wmin"),Field.Smoothstep({lo = -0.02,hi=0.06,of=sub(r("wmhit"),r("wdist"))}))),
            ("wfade",Field.Smoothstep({lo=0.005,hi=0.095,of=Field.Un({op=UnOp.Abs,of=param("wh")})}))
        };
        let optics = riverOptics(flow#turbulence,grid,river,detail);
        let channel = (chan,keep,tint,scatter,loss) -> {
            let read = (name,u,v) -> Field.At({u=sat(u),v=sat(v),of=Field.Sampler({filter=ShaderDoc.FilterMode.Linear,of=Field.Tex({name=name,chan=chan})})});
            let linear = a -> PostStack.Internal.Passes.toLinear(a);
            let planar = read("water3d_mirror",add(r("wu0"),r("wdu")),sub(sub(one,r("wv0")),r("wdv")));
            let ray = read("water3d_mirror",r("wmu"),r("wmv"));
            let suffix = match chan {
                case TexChan.R => "r"
                case TexChan.G => "g"
                case _ => "b"
            };
            let sky = blend(param("whorizon"+suffix),param("wsky"+suffix),sat(mul(k(-0.5),r("wmflip"))));
            let env = match grid {
                case Some(g) if river and g#width == 0.25 => r("wenv"+suffix)
                case _ => if (river) mul(sky,add(k(0.39),mul(k(2.1),r("wcanopy")))) else sky
            };
            let fallback = blend(env,linear(planar),blend(k(0.12),one,r("wwet")));
            let hit = if (river) mul(r("wmvalid"),sub(one,Field.Smoothstep({lo=0.94,hi=0.999,of=div(r("wmhit"),param("wfar"))}))) else r("wmvalid");
            let reflected = blend(fallback,linear(ray),hit);
            let transmitted = read("water3d_through",r("wtu"),r("wtv"));
            let original = Field.SceneColor({chan=chan,refraction=s#refraction,dx=k(0.0),dy=k(0.0)});
            let behind = Field.Blend({a=linear(original),b=linear(transmitted),by=mul(r("wclear"),mul(r("wvalid"),r("wfade")))});
            let absorption = match chan {
                case TexChan.R => s#absorption#r
                case TexChan.G => s#absorption#g
                case _ => s#absorption#b
            };
            let remain = if (river) Field.Pow({of=add(one,mul(k(absorption/(32.0*s#unitsPerMeter)),r("wlength"))),p = -32.0}) else r(keep);
            let transmission = Field.Blend({a=remain,b=one,by=r("wwet")});
            let medium = k(Texture3d.srgbToLinear(scatter));
            let haze = if (river) mul(medium,add(k(0.44),mul(k(2.1),r("wscatter")))) else medium;
            let attenuated = Field.Blend({a=haze,b=mul(behind,k(Texture3d.srgbToLinear(tint))),by=transmission});
            let reflectedLight = div(reflected,add(one,mul(k(loss/s#unitsPerMeter),r("wtravel"))));
            let color = Field.Blend({a=attenuated,b=reflectedLight,by=mul(r("wF"),blend(r("wfade"),one,param("wportOn")))});
            let lit = if (river) add(color,mul(param("wlight"+suffix),r("wglint"))) else color;
            PostStack.Internal.Passes.toSrgb(mul(lit,sub(one,r("water_foam"))))
        };
        let finish = (value,tint,warm) -> match detail { case None => value case Some(d) => d#finish(value,tint,warm) };
        let emission = Shade.Rgb({r=finish(channel(TexChan.R,"water_keep_r",s#shallowColor#r,s#deepColor#r,0.53),0.61,1.08),g=finish(channel(TexChan.G,"water_keep_g",s#shallowColor#g,s#deepColor#g,0.24),0.76,0.93),b=finish(channel(TexChan.B,"water_keep_b",s#shallowColor#b,s#deepColor#b,0.21),0.86,0.69)});
        let base = {bindings=List.append(spec#bindings,List.append(fields,List.append(optics,match detail { case Some(d) => d#extras case None => Nil }))) | spec};
        let water = match grid {
            case None => base
            case Some(g) => Scene3d.WaveGrid.withGrid(g,base)
        };
        let m = Scene3d.material(water)
            |> Scene3d.withEmission(emission) |> Scene3d.withMetallicRoughness(0.0,s#roughness)
            |> Scene3d.withNormalLayers(s#normalTexture,s#flowA,Some(s#flowB)) |> Scene3d.withDoubleSided(true);
        // WhyNot: 標準 PBR も空を加算するため、専用の反射計算と併用すると斜めから見た水が白くなる。
        let surfaceMat = if (river) Scene3d.withoutMetallicRoughness(m) else m;
        if (Water3d.Internal.Spec.isWavy(s)) Scene3d.withWaves(Water3d.Internal.Spec.wavesInScene(s,s#waves),surfaceMat) else surfaceMat

    // WhyNot: surface に展開すると JVM のメソッドの上限を超える。
    @DontInline
    def riverOptics(turbulence: Field,grid: Option[Scene3d.WaveGrid.Grid],river: Bool, detail: Option[Detail]): List[(String,Field)] =
        let r = n -> Field.Ref(n);
        let one = k(1.0);
        let ci = r("wcos");
        let eta = r("weta");
        let derivative = expr -> Field.Un({op=UnOp.Fwidth,of=expr});
        let blend = (a,b,by) -> Field.Blend({a=a,b=b,by=by});
        let normalDot = key -> add(param(key+"y"),add(mul(param(key+"x"),r("wnx")),mul(param(key+"z"),r("wnz"))));
        match grid {
            case Some(g) if river =>
                let bound = (a,e) -> Field.Bin({op=BinOp.Min,a=k(1.0-e),b=Field.Bin({op=BinOp.Max,a=k(e),b=a})});
                let (ex,ez) = match detail { case Some(d) => (d#edgeX,d#edgeZ) case None => (0.001,0.001) };
                let tile = (i,chan,u,v) -> Field.At({u=mul(k(g#width),add(k(i),bound(u,ex))),
                    v=bound(v,ez),of=Field.Sampler({filter=ShaderDoc.FilterMode.Linear,of=Field.Tex({name=g#name,chan=chan})})});
                let lookup = (chan,u,v) -> tile(2.0,chan,u,v);
                let proj = (coord,dir,scale,origin,t) -> mul(k(1.0/scale),sub(add(coord,mul(dir,t)),k(origin)));
                let at = (chan,t) -> lookup(chan,
                    proj(Field.World({axis=Axis3.X}),r("wbeamX"),g#size#x,g#origin#x,t),
                    proj(Field.World({axis=Axis3.Z}),r("wbeamZ"),g#size#y,g#origin#y,t));
                let view = axis -> div(r(axis),r("wdist"));
                let ray = (axis,n) -> sub(view(axis),mul(r("wmdot"),r(n)));
                let refracted = (axis,n) -> add(mul(eta,view(axis)),mul(r("wbend"),r(n)));
                let hemi = axis -> add(k(0.5),mul(k(0.5),r(axis)));
                let canopy = chan -> if (g#width == 0.25) {
                    let u = hemi("wrayX");
                    let v = hemi("wrayZ");
                    let blur = r("wradius");
                    let tap = (x,y) -> tile(3.0,chan,x,y);
                    let wide = add(add(tap(add(u,blur),v),tap(sub(u,blur),v)),add(tap(u,add(v,blur)),tap(u,sub(v,blur))));
                    blend(tap(u,v),mul(k(0.25),wide),r("wblur"))
                } else r("wcanopy");
                let smith = v -> root(add(r("wa2"),mul(sub(one,r("wa2")),square(v))));
                let beam = (axis,n,solar) -> add(refracted(axis,n),mul(mul(k(0.86),param(solar)),r("wdown")));
                List#{
                    ("wrayX",ray("wx","wnx")),("wrayZ",ray("wz","wnz")),("wrayY",mul(k(-0.5),r("wmflip"))),
                    ("wcanopy",lookup(TexChan.A,hemi("wrayX"),hemi("wrayZ"))),
                    ("wnvar",root(add(square(derivative(r("wnx"))),square(derivative(r("wnz")))))),
                    ("wblur",mul(k(0.77),Field.Smoothstep({lo=0.022,hi=0.21,of=r("wnvar")}))),
                    ("wradius",add(k(0.0015),mul(k(0.012),r("wblur")))),
                    ("wenvr",canopy(TexChan.R)),("wenvg",canopy(TexChan.G)),("wenvb",canopy(TexChan.B)),
                    ("wdown",sat(sub(k(0.0),add(mul(eta,view("wy")),r("wbend"))))),
                    ("wbeamX",beam("wx","wnx","wsunx")),("wbeamZ",beam("wz","wnz","wsunz")),
                    ("wlength",blend(r("wpath"),r("wsecond"),mul(r("wtrust"),r("wvalid")))),
                    ("wkey",at(TexChan.G,k(0.0))),
                    ("wscatter",add(mul(k(0.25),r("wkey")),add(mul(k(0.45),at(TexChan.G,mul(k(0.42),r("wlength")))),mul(k(0.30),at(TexChan.G,mul(k(0.86),r("wlength"))))))),
                    ("wfront",sat(sub(k(0.0),div(add(view("wy"),add(mul(view("wx"),r("wnx")),mul(view("wz"),r("wnz")))),r("wnorm"))))),
                    ("wnl",sat(div(normalDot("wsun"),r("wnorm")))),
                    ("wvl",sub(k(0.0),div(dot3("wsun"),r("wdist")))),
                    ("whlen",root(add(k(2.000001),mul(k(2.0),r("wvl"))))),
                    ("wnh",sat(div(add(r("wnl"),r("wfront")),r("whlen")))),
                    ("wf0",add(k(0.02037),mul(k(0.97963),Field.Pow({of=sat(sub(one,mul(k(0.5),r("whlen")))),p=5.0})))),
                    ("walpha",{ let v = add(k(0.017),add(mul(k(0.028),at(TexChan.B,k(0.0))),add(mul(k(0.021),turbulence),mul(k(0.055),r("wblur"))))); match detail { case None => v case Some(d) => d#roughness } }),
                    ("wa2",square(r("walpha"))),
                    ("wdistD",add(one,mul(square(r("wnh")),sub(r("wa2"),one)))),
                    ("wggx",square(div(r("walpha"),r("wdistD")))),
                    ("wvis",div(mul(k(0.15915494),r("wnl")),add(k(0.0001),add(mul(ci,smith(r("wnl"))),mul(r("wnl"),smith(ci)))))),
                    ("waperture",mul(Field.Smoothstep({lo=0.005,hi=0.075,of=r("wfront")}),Field.Smoothstep({lo=0.12,hi=0.39,of=r("wdist")}))),
                    ("wglint",{ let v = mul(mul(mul(r("waperture"),sub(one,r("wwet"))),mul(r("wkey"),param("wsunPower"))),Field.Bin({op=BinOp.Min,a=k(16.0),b=mul(r("wf0"),mul(r("wggx"),r("wvis")))})); match detail { case None => v case Some(d) => d#glint(v) } })
                }
            case _ => Nil
        }
}
