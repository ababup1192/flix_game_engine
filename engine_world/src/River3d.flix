/// 水平面は XZ。格子の y はシーンの Z。速度はシーン単位 / 秒。
pub mod River3d {
    use ShaderDoc.{Field, BinOp, UnOp, Axis3}
    pub type alias Rock = { center = Vec2.Vec2, radius = Float64 }
    pub type alias Current = { origin = Vec2.Vec2, spacing = Float64, width = Int32, height = Int32, speed = Float64, rocks = List[Rock] }
    pub type alias Wake = { tail = Vec2.Vec2, radius = Float64, strength = Float64, phase = Float64 }
    enum GridData { case GridData(Current, Vector[Float64]) }
    pub type alias Grid = GridData

    def finite(x: Float64): Bool = not Float64.isNan(x) and not Float64.isInfinite(x)

    def inside(x: Float64, z: Float64, r: Rock): Bool =
        let dx = x - r#center#x;
        let dz = z - r#center#y;
        dx*dx + dz*dz <= r#radius*r#radius

    /// 流れ関数の境界値を固定し、岩の外でラプラス方程式を解く。初期化時だけ呼ぶ。
    pub def build(c: Current, iterations: Int32): Result[String, Grid] =
        let w = c#width;
        let h = c#height;
        if (w < 3 or h < 3 or w > 1024 or h > 1024 or iterations < 0 or iterations > 512 or
            not finite(c#speed) or not finite(c#spacing) or c#spacing < 0.000001 or
            not finite(c#origin#x) or not finite(c#origin#y) or
            List.exists(r -> not finite(r#radius) or r#radius <= 0.0 or not finite(r#center#x) or not finite(r#center#y), c#rocks))
            Err("Invalid river grid")
        else {
            let ids = Vector.range(0, w*h);
            let bounds = Vector.map(i -> {
                let col = Int32.remainder(i,w);
                let row = i/w;
                let x = c#origin#x + Int32.toFloat64(col)*c#spacing;
                let z = c#origin#y + Int32.toFloat64(row)*c#spacing;
                match List.find(r -> inside(x,z,r), c#rocks) {
                    case Some(r) => (true, r#center#y)
                    case None => (col == 0 or col == w-1 or row == 0 or row == h-1, z)
                }
            }, ids);
            let initial = Vector.map(snd, bounds);
            let psi = List.foldLeft((prev, _) -> Vector.map(i -> {
                let (fixed, value) = Vector.get(i, bounds);
                if (fixed) value else
                    0.25*(Vector.get(i-1,prev)+Vector.get(i+1,prev)+Vector.get(i-w,prev)+Vector.get(i+w,prev))
            }, ids), initial, List.range(0,iterations));
            Ok(GridData.GridData(c,psi))
        }

    /// 格子外は一様流。固体内は後流を含めて静止。
    pub def velocityAt(grid: Grid, p: Vec2.Vec2, wakes: List[Wake]): Vec2.Vec2 =
        let GridData.GridData(c, psi) = grid;
        let x = (p#x - c#origin#x)/c#spacing;
        let z = (p#y - c#origin#y)/c#spacing;
        if (List.exists(r -> inside(p#x,p#y,r),c#rocks)) Vec2.zero()
        else if (not finite(x) or not finite(z) or x < 0.0 or z < 0.0 or x >= Int32.toFloat64(c#width-1) or z >= Int32.toFloat64(c#height-1)) Vec2.v2(c#speed,0.0)
        else {
            let i = Float64.truncateToInt32(x) + c#width * Float64.truncateToInt32(z);
            let a = Vector.get(i,psi);
            let b = Vector.get(i+1,psi);
            let d = Vector.get(i+c#width,psi);
            let cross = Vector.get(i+c#width+1,psi) - b - d + a;
            let k = c#speed/c#spacing;
            let v = Vec2.v2(k*(d-a+cross*(x-Float64.floor(x))), k*(a-b-cross*(z-Float64.floor(z))));
            List.foldLeft((u, wake) -> {
                let dx = p#x - wake#tail#x;
                let dz = p#y - wake#tail#y;
                if (wake#radius <= 0.0 or dx < 0.0 or dx >= wake#radius) u
                else {
                    let a1 = dx/wake#radius;
                    let b1 = dz/wake#radius;
                    let weight = Num.clamp01(1.0-a1*a1-6.0*b1*b1);
                    let speed = wake#strength*weight*weight;
                    Vec2.v2(u#x+speed,u#y+speed*Num.sin(wake#phase-9.0*a1))
                }
            },v,wakes)
        }

    /// 中点法。負の秒数で逆向きにたどる。
    pub def advect(grid: Grid, p: Vec2.Vec2, wakes: List[Wake], dt: Float64): Vec2.Vec2 =
        let GridData.GridData(c,_) = grid;
        let a = velocityAt(grid,p,wakes);
        let b = velocityAt(grid,Vec2.v2(p#x+a#x*dt*0.5,p#y+a#y*dt*0.5),wakes);
        let dx = b#x*dt;
        let dz = b#y*dt;
        let length2 = dx*dx+dz*dz;
        if (length2 <= 0.0 or not finite(length2)) p else {
            // WhyNot: 終点だけの判定では、大きな時間刻みで岩を通り抜ける。
            let hits = rock -> {
                let u = Num.clamp01(((rock#center#x-p#x)*dx+(rock#center#y-p#y)*dz)/length2);
                inside(p#x+u*dx,p#y+u*dz,rock)
            };
            if (List.exists(hits,c#rocks)) p else Vec2.v2(p#x+dx,p#y+dz)
        }

    /// 放出時からの軌道を復元する。後流の位置と位相も各区間の時刻で評価する。
    pub def trace(grid: Grid, start: Vec2.Vec2, wakesAt: Float64 -> List[Wake], birth: Float64, age: Float64, steps: Int32): Vec2.Vec2 =
        if (steps < 1 or age == 0.0) start else {
            let dt = age/Int32.toFloat64(steps);
            def loop(p: Vec2.Vec2, i: Int32): Vec2.Vec2 =
                if (i == steps) p else {
                    let t = birth+(Int32.toFloat64(i)+0.5)*dt;
                    loop(advect(grid,p,wakesAt(t),dt),i+1)
                };
            loop(start,0)
        }

    /// メートル単位の世界座標で評価する。水面高度より上には投影しない。
    pub def caustics(level: Float64, speed: Float64): ShaderDoc.Shade =
        let mul = (a,b) -> Field.Bin({op=BinOp.Mul,a=a,b=b});
        let inv = a -> Field.Un({op=UnOp.OneMinus,of=a});
        let cells = Field.Worley({scale=2.85,seed=137,out=ShaderDoc.WorleyOut.F2mF1});
        let refraction = Field.Warp({amount=0.085,scale=3.1,seed=31,of=cells});
        let drift = Field.Shift({dx=Field.Time({scale=0.0-speed,offset=Field.Const(0.0)}),dy=Field.Const(0.0),of=refraction});
        let swell = Field.Warp({amount=0.13,scale=1.75,seed=17,of=drift});
        let net = inv(Field.Smoothstep({lo=0.0,hi=0.135,of=ShaderDoc.atWorld((Axis3.X,Axis3.Z),swell)}));
        let underwater = inv(Field.Smoothstep({lo=level-0.18,hi=level,of=Field.World({axis=Axis3.Y})}));
        let up = Field.Smoothstep({lo=0.0,hi=0.84,of=Field.Normal({axis=Axis3.Y})});
        ShaderDoc.Shade.Ramp({lo=Color.rgb(0.0,0.0,0.0),hi=Color.rgb(0.82,1.0,0.88),field=mul(net,mul(underwater,up))})

    def pair(op: BinOp, a: Field, b: Field): Field = Field.Bin({op=op,a=a,b=b})

    def waveHeight(id: Int32): Field =
        let param = name -> Field.Param({name="wake_${id}_${name}"});
        let rel = axis -> pair(BinOp.Sub,Field.World({axis=axis}),param(if (axis == Axis3.X) "x" else "z"));
        let x = pair(BinOp.Mul,rel(Axis3.X),param("scale"));
        let z = pair(BinOp.Mul,rel(Axis3.Z),param("scale"));
        let radial = Field.Un({op=UnOp.Sqrt,of=pair(BinOp.Add,pair(BinOp.Mul,x,x),pair(BinOp.Mul,z,z))});
        let fade = Field.Un({op=UnOp.OneMinus,of=Field.Smoothstep({lo=0.01,hi=1.0,of=radial})});
        let ripple = Field.Un({op=UnOp.Sin,of=pair(BinOp.Sub,pair(BinOp.Mul,radial,Field.Const(31.0)),param("phase"))});
        pair(BinOp.Mul,pair(BinOp.Mul,fade,ripple),param("strength"))

    /// 水面の法線に波紋を加える。個数が一定なら GPU のプログラムは共有できる。
    pub def withWakes(wakes: List[Wake], m: Scene3d.Material3d): Scene3d.Material3d =
        if (List.isEmpty(wakes)) m else {
            let indexed = List.mapWithIndex((i,w) -> (i,w),wakes);
            let surface = Scene3d.materialFieldsOf(m);
            let (base, gain) = match surface#bumpField {
                case Some(b) => (b#height,b#strength)
                case None => (Field.Const(0.0),1.0)
            };
            let height = List.foldLeft((h,p) -> pair(BinOp.Add,h,waveHeight(fst(p))),pair(BinOp.Mul,base,Field.Const(gain)),indexed);
            let params = List.flatMap(match (i,w) -> List#{
                ("wake_${i}_x",w#tail#x), ("wake_${i}_z",w#tail#y),
                ("wake_${i}_scale",1.0/Float64.max(0.001,w#radius)),
                ("wake_${i}_phase",w#phase),
                ("wake_${i}_strength",if (w#radius <= 0.0) 0.0 else 0.004*w#strength)
            },indexed);
            m |> Scene3d.withBumpField(height,1.0) |> Scene3d.withParamValues(params)
        }
}
