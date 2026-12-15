mod Siege {
    use RenderPaint.Internal.WebGpuPaint
    import java.nio.ByteBuffer
    import java.lang.System
    import java.io.FileOutputStream

    type alias Faces = List[Mesh3d.Polygon]
    def v(x:Float64,y:Float64,z:Float64):Vec3.Vec3 = Vec3.v3(x,y,z)
    def f(i:Int32):Float64 = Int32.toFloat64(i)
    def rem(i:Int32,n:Int32):Int32 = Int32.modulo(i,n)
    def rand(i:Int32):Float64 = let s = Num.sin(f(i)*23.421+3.14)*8547.153; s - Float64.floor(s)
    def sat(x:Float64):Float64 = Num.clamp01(x)
    def ease(x:Float64):Float64 = let a = sat(x); a*a*(3.0-2.0*a)
    def arc(i:Int32,n:Int32):Float64 = 6.2831853*f(i)/f(n)
    def pos(x:Float64,y:Float64,z:Float64):Mat4.Mat4 = Mat4.translate(v(x,y,z))
    def mul(a:Mat4.Mat4,b:Mat4.Mat4):Mat4.Mat4 = Mat4.mul(a,b)
    def tx(m:Mat4.Mat4,s:Faces):Faces = Mesh3dShapes.transformed(m,s)
    def at(x:Float64,y:Float64,z:Float64,s:Faces):Faces = tx(pos(x,y,z),s)
    def box(x:Float64,y:Float64,z:Float64,w:Float64,h:Float64,d:Float64,c:Color):Faces =
        at(x,y,z,Mesh3dShapes.box(v(w,h,d),c))
    def cone(x:Float64,y:Float64,z:Float64,r:Float64,b:Float64,h:Float64,n:Int32,c:Color):Faces =
        at(x,y,z,Mesh3dShapes.cylinder(r,b,h,n,c))
    def mass(n:Int32,g:Int32 -> Faces):Faces = List.flatMap(g,List.range(0,n))
    def sides(g:Float64 -> Faces):Faces = g(-1.0) ::: g(1.0)
    def gray():Color = Color.rgb8(93,105,132)
    def slate():Color = Color.rgb8(39,49,77)
    def moon():Color = Color.rgb8(196,215,220)
    def iron():Color = Color.rgb8(48,38,52)
    def red():Color = Color.rgb8(190,30,34)
    def sea():Color = Color.rgb8(8,97,123)
    def gold():Color = Color.rgb8(246,166,54)
    def fire():Color = Color.rgb(3.6,1.13,0.23)
    def ice():Color = Color.rgb(0.13,1.29,2.96)
    def white():Color = Color.rgb(1.29,2.14,2.96)
    def diamond(x:Float64,y:Float64,z:Float64,r:Float64,c:Color):Faces =
        at(x,y,z,tx(Mat4.rotateZ(0.7854),box(0.0,0.0,0.0,r,r,0.04,c)))

    def flag(c:Color):Faces =
        box(0.0,2.3,0.0,0.07,4.6,0.07,gold()) :::
        cone(0.0,4.82,0.0,0.16,0.0,0.52,6,gold()) :::
        mass(8,i -> {
            let a = f(i);
            let h = 1.52-0.035*a;
            box(0.19+0.365*a,4.38-h*0.5-0.08*Num.sin(a),0.14*Num.sin(a*0.92),0.38,h,0.09,if(i==1 or i==6) gold() else c)
        }) ::: diamond(1.46,3.65,-0.24,0.59,gold()) ::: diamond(1.46,3.65,0.24,0.59,gold())

    def pikeman(phase:Float64,near:Bool,c:Color):Faces =
        let legs = sides(s -> at(s*0.145,0.74,0.0,tx(Mat4.rotateX(s*phase*0.69),
            box(0.0,-0.355,0.0,0.206,0.72,0.23,iron()) ::: (if(near) box(0.0,-0.65,0.08,0.23,0.15,0.38,slate()) else Nil))));
        let body = box(0.0,1.05,0.0,0.54,0.75,0.39,c) :::
            box(0.0,1.65,0.03,0.44,0.48,0.42,gray()) :::
            box(0.0,1.935,-0.03,0.095,0.2,0.45,c) :::
            box(-0.385,1.09,0.29,0.47,0.82,0.115,c) :::
            tx(Mat4.rotateX(-0.36),box(0.0,1.02,0.162,0.64,0.98,0.07,c));
        let arm = at(0.4,1.16,0.18,tx(Mat4.rotateX(0.94+phase*0.12),
            box(0.0,0.8,0.0,0.06,3.52,0.06,iron()) ::: cone(0.0,2.77,0.0,0.105,0.0,0.47,4,moon())));
        let detail = if(not near) Nil else
            cone(0.0,1.82,0.02,0.29,0.17,0.235,8,moon()) :::
            box(0.0,1.68,0.253,0.419,0.116,0.055,iron()) :::
            box(0.0,1.61,0.286,0.052,0.262,0.041,gold()) :::
            box(0.0,1.29,0.03,0.61,0.32,0.416,slate()) :::
            box(0.0,0.91,0.0,0.57,0.093,0.432,gold()) :::
            sides(s -> cone(s*0.36,1.395,0.0,0.215,0.164,0.19,6,moon()) :::
                box(s*0.382,1.16,0.11,0.181,0.195,0.34,iron()) :::
                box(-0.385+s*0.23,1.09,0.352,0.041,0.84,0.042,gold())) :::
            diamond(-0.385,1.09,0.37,0.213,gold());
        legs ::: body ::: arm ::: detail

    def mage():Faces =
        cone(0.0,0.73,0.0,0.53,0.234,1.46,9,sea()) ::: cone(0.0,0.12,0.0,0.54,0.516,0.1,9,gold()) :::
        cone(0.0,1.39,0.0,0.6,0.21,0.425,8,slate()) ::: cone(0.0,1.6,0.0,0.32,0.27,0.41,8,iron()) :::
        cone(0.0,1.83,0.0,0.68,0.19,0.19,9,gold()) ::: cone(0.0,2.17,0.0,0.404,0.0,0.82,9,sea()) :::
        box(0.0,1.625,-0.307,0.31,0.062,0.06,ice()) :::
        box(0.0,0.87,-0.374,0.095,1.08,0.134,gold()) :::
        box(0.62,1.46,-0.28,0.07,2.83,0.07,gold()) ::: cone(0.62,2.9,-0.28,0.19,0.03,0.44,5,ice()) :::
        sides(s -> at(0.4*s,1.38,-0.06,tx(Mat4.rotateX(-1.73),cone(0.0,0.31,0.0,0.156,0.262,0.65,7,sea()))))

    def giant():Faces =
        let skin = Color.rgb8(103,135,78);
        let steel = Color.rgb8(65,54,61);
        cone(0.0,4.97,0.0,1.06,2.34,3.31,9,skin) :::
        cone(0.0,3.69,0.0,1.65,1.22,1.31,10,red()) ::: cone(0.0,4.32,0.0,1.43,1.48,0.47,10,iron()) :::
        diamond(0.0,4.29,1.48,0.67,gold()) :::
        at(0.0,5.6,1.64,tx(Mat4.rotateZ(0.64),box(0.0,0.0,0.0,0.43,3.24,0.34,iron()))) :::
        sides(s -> at(s*0.819,5.91,1.76,tx(Mat4.rotateZ(0.0-s*0.23),box(0.0,0.0,0.0,1.26,0.77,0.37,skin))) :::
            box(s*1.03,3.74,1.0,0.42,0.99,0.32,steel) ::: cone(s*1.03,3.33,1.0,0.01,0.28,0.66,5,gold())) :::
        cone(0.0,7.04,1.02,1.08,1.02,1.96,8,skin) :::
        box(0.0,6.59,1.94,1.81,0.87,1.13,skin) ::: box(0.0,6.93,2.49,1.57,0.154,0.14,iron()) :::
        box(0.0,7.28,2.06,0.47,0.51,0.51,Color.rgb8(76,104,59)) :::
        cone(0.0,8.0,0.93,1.34,0.74,0.88,9,steel) ::: cone(0.0,7.73,0.93,1.31,1.3,0.15,9,gold()) :::
        diamond(0.0,7.915,2.196,0.418,red()) ::: box(0.0,8.47,0.88,0.26,0.76,1.36,red()) :::
        sides(s -> {
            let x = s*0.52;
            cone(s*0.65,7.225,2.443,0.21,0.0,0.99,6,moon()) :::
            at(x,7.49,2.017,tx(Mat4.rotateZ(s*0.32),box(0.0,0.0,0.0,0.577,0.172,0.147,fire()) ::: box(0.0,0.18,0.0,0.91,0.235,0.37,steel))) :::
            at(s*1.05,8.09,1.01,tx(Mat4.rotateZ(0.0-s*0.91),cone(0.0,0.68,0.0,0.42,0.04,1.59,6,moon()))) :::
            cone(s*2.13,6.41,0.0,1.24,0.73,1.24,8,steel) ::: cone(s*2.13,5.99,0.0,1.26,1.22,0.22,8,gold()) :::
            mass(3,i -> cone(s*(1.53+0.59*f(i)),7.27,0.0,0.29,0.0,0.93,5,moon()))
        })

    def limb(hand:Bool):Faces =
        let skin = Color.rgb8(103,135,78);
        cone(0.0,-1.55,0.0,0.675,0.76,3.2,8,skin) :::
        cone(0.0,-2.41,0.0,0.89,0.8,1.39,8,iron()) :::
        cone(0.0,-2.94,0.0,0.926,0.93,0.18,8,gold()) :::
        box(0.0,-3.3,0.24,1.45,if(hand) 1.5 else 0.85,if(hand) 1.46 else 1.96,if(hand) skin else iron())

    def keep():Faces =
        cone(0.0,8.0,0.0,4.83,3.77,16.0,12,gray()) :::
        cone(0.0,16.0,0.0,4.48,4.48,0.77,12,moon()) :::
        cone(0.0,18.6,0.0,3.36,3.3,5.2,12,slate()) :::
        cone(0.0,23.91,0.0,4.46,0.06,6.7,12,sea()) :::
        cone(0.0,27.52,0.0,0.34,0.0,2.31,8,gold()) ::: at(0.0,27.76,0.0,flag(sea())) :::
        mass(5,i -> cone(0.0,1.1+f(i)*3.45,0.0,4.96-0.22*f(i),4.89-0.22*f(i),0.35,12,slate())) :::
        mass(12,i -> tx(Mat4.rotateY(arc(i,12)),box(0.0,17.05,4.07,1.26,1.47,0.79,gray()) :::
            box(0.0,17.75,4.07,1.46,0.21,0.93,moon()) ::: box(0.0,19.04,3.31,0.49,1.71,0.13,fire()) :::
            box(0.0,12.27,4.15,0.38,1.88,0.25,slate()))) :::
        box(0.0,10.84,-4.42,2.73,8.5,0.16,sea()) ::: diamond(0.0,11.19,-4.54,1.53,gold()) :::
        diamond(0.0,11.19,-4.61,0.83,ice()) ::: box(0.0,8.67,-4.54,0.14,3.25,0.141,gold())

    def parapet():Faces =
        box(0.0,5.0,0.0,7.99,10.0,4.0,gray()) :::
        sides(s -> box(0.0,9.62,s*2.0,8.0,0.52,0.59,moon()) :::
            box(0.0,7.86,s*2.0,8.0,0.28,0.47,slate()) :::
            box(0.0,1.0,s*2.0,8.0,1.9,1.01,slate()) :::
            box(0.0,4.3,s*2.04,1.09,8.51,1.65,gray()) :::
            mass(4,i -> box(f(i)*2.0-3.0,10.54,s*1.82,1.18,1.19,0.68,gray()) :::
                box(f(i)*2.0-3.0,11.13,s*1.82,1.33,0.19,0.79,moon()))) :::
        mass(24,i -> {
            let j = f(rem(i,4));
            let k = f(i/4);
            box(j*1.93-2.89,k*1.25+2.51,-2.013,1.87,1.19,0.077,Color.rgb(0.335+0.12*rand(i),0.397+0.1*rand(i),0.457+0.12*rand(i)))
        }) ::: at(0.0,10.0,1.16,flag(sea()))

    def house():Faces =
        box(0.0,2.38,0.0,6.1,4.76,5.01,gray()) ::: cone(0.0,6.21,0.0,5.26,0.47,3.26,4,slate()) :::
        box(1.92,6.33,0.3,0.71,3.7,0.78,gray()) :::
        mass(3,i -> box(f(i)*1.9-1.9,3.25,-2.55,0.59,1.39,0.14,fire()))

    def glyph():Faces =
        mass(48,i -> tx(Mat4.rotateY(arc(i,48)),
            box(0.0,0.0,1.0,0.136,0.023,0.021,ice()) :::
            box(0.0,0.0,0.838,0.114,0.022,0.017,white()) :::
            box(0.0,0.0,0.94,0.017,0.031,if(rem(i,3)==0) 0.225 else 0.059,white()))) :::
        mass(6,i -> tx(Mat4.rotateY(arc(i,6)),
            box(0.0,0.0,0.381,1.33,0.028,0.026,ice()) ::: box(0.0,0.0,0.742,0.079,0.043,0.125,ice())))

    def build(p:Faces):Mesh3d.Mesh3d = Mesh3d.fromPolygons(p)
    def mm(mesh:Mesh3d.Mesh3d,n:Int32,world:Int32 -> Mat4.Mat4):MultiMesh3d.MultiMesh3d = MultiMesh3d.build(mesh,n,world)
    def batch(p:Faces,n:Int32,world:Int32 -> Mat4.Mat4):MultiMesh3d.MultiMesh3d = mm(build(p),n,world)
    def noShadow(m:MultiMesh3d.MultiMesh3d):MultiMesh3d.MultiMesh3d = MultiMesh3d.withCastShadows(false,m)
    def scale(x:Float64,y:Float64,z:Float64):Mat4.Mat4 = Mat4.scale(v(x,y,z))
    def uni(s:Float64):Mat4.Mat4 = scale(s,s,s)
    def side(i:Int32):Float64 = if(rem(i,2)==0) -1.0 else 1.0
    def terrain():List[MultiMesh3d.MultiMesh3d] =
        let hills = batch(cone(0.0,0.5,0.0,1.0,0.08,1.0,7,slate()),152,i -> {
            let a = arc(i,152);
            let r = 176.0+91.0*rand(i);
            mul(pos(r*Num.cos(a),-4.0,r*Num.sin(a)),scale(19.0+rand(i+92)*46.0,23.0+48.0*rand(i+71),51.0))
        });
        let tiles = batch(box(0.0,-0.21,0.0,5.018,0.4,5.016,Color.rgb8(118,102,88)),4608,i ->
            pos(f(rem(i,64))*5.0-157.5,0.0-0.035*rand(i),f(i/64)*5.0-205.0)) |>
            MultiMesh3d.withColors(i -> {let b = 0.825+rand(i)*0.17; Color.rgb(b,b,b)});
        let city = batch(house(),246,i -> mul(pos(side(i)*(8.0+f(rem(i/2,21))*8.24),0.0,91.0+f(i/42)*8.0),scale(1.0,0.6+rand(i)*1.3,1.0)));
        let walls = batch(parapet(),32,i -> pos(side(i)*(12.0+8.0*f(i/2)),0.0,0.0));
        let towers = batch(keep(),10,i -> pos(side(i)*(14.0+28.0*f(i/2)),0.0,0.0));
        let capital = batch(keep(),17,i -> {
            let a = arc(i,17);
            mul(pos(Num.cos(a)*33.0,0.0,123.0+Num.sin(a)*22.0),uni(1.15+1.23*rand(i)))
        });
        let spire = batch(keep(),1,_ -> mul(pos(0.0,0.0,125.0),uni(3.23)));
        let trees = batch(cone(0.0,2.45,0.0,1.5,0.0,4.83,6,Color.rgb8(30,63,67)) :::
            cone(0.0,4.15,0.0,1.07,0.0,3.87,6,Color.rgb8(40,76,75)),1650,i ->
            mul(pos(side(i)*(106.0+rand(i+71)*56.0),0.0,rand(i+321)*235.0-139.0),uni(0.48+rand(i)*1.77)));
        let grit = batch(cone(0.0,0.02,0.0,0.24,0.13,0.13,5,gray()),6200,i ->
            mul(pos(rand(i)*220.0-110.0,0.0,rand(i+111)*208.0-125.0),uni(0.32+rand(i+72)*0.955))) |> noShadow;
        List#{tiles,walls,towers,city,capital,spire,trees,hills,grit}

    def wave(t:Float64):Float64 = Float64.min(1.0,t/15.8)
    def front(t:Float64):Float64 = -68.0+56.0*wave(t)
    def giantZ(t:Float64):Float64 = if(t<16.3) -67.0+3.8*t else -5.06+1.51*Float64.max(0.0,t-18.5)
    def rankX(i:Int32):Float64 = side(i)*(8.2+f(rem(i/2,64))*1.38+2.0*f(rem(i/2,64)/16))
    def troop(i:Int32,attacks:Bool,t:Float64):Mat4.Mat4 =
        let x = rankX(i)+0.59*rand(i)+0.16*Num.sin(f(i)*0.48+t*1.3);
        let k = f(i/128);
        let z = if(attacks) front(t)-k*1.58-1.25*f(i/1536)-1.16*rand(i+88) else 6.0+1.38*k+rand(i+73)-4.87*ease((t-18.0)/4.1);
        let bob = Num.sin(t*13.3+arc(rem(i,8),8));
        let step = if(attacks) 0.088*bob*bob else 0.033*bob;
        let hit = if(attacks and i<1024 and rand(i+11)<0.54) ease((t-9.75-rand(i+128)*2.8)*2.5) else 0.0;
        let toss = Num.sin(hit*3.14159);
        let m = if(hit==0.0) pos(x,step,z) else mul(pos(x+side(i)*1.6*toss,step+3.49*toss-0.45*hit,z-2.6*hit),Mat4.rotateX(hit*4.6));
        if(attacks) m else mul(m,Mat4.rotateY(3.14159))

    def army(c:Color,attacks:Bool): Float64 -> List[MultiMesh3d.MultiMesh3d] =
        let distant = build(pikeman(0.28,false,c));
        let models = List.range(0,8) |> List.map(j -> build(pikeman(Num.sin(arc(j,8)),true,c))) |> List.toVector;
        let back = mm(distant,5120,j -> troop(j+1024,attacks,0.0)) |> noShadow;
        let banners = build(flag(c));
        t -> {
            let rear = if(attacks) mm(distant,5120,j -> troop(j+1024,attacks,t)) |> noShadow else back;
            let flags = mm(banners,96,j -> troop((j/8)*512+rem(j,8)*16+5,attacks,t));
            let phase = if(attacks or t>18.0) Option.getWithDefault(0,Float64.tryToInt32(t*16.0)) else 0;
            let close = List.range(0,8) |> List.map(j ->
                mm(Vector.get(rem(j+phase,8),models),128,k -> troop(k*8+j,attacks,t)));
            rear :: flags :: close
        }

    def beasts():Float64 -> List[MultiMesh3d.MultiMesh3d] =
        let head = build(giant());
        let arm = build(limb(true));
        let foot = build(limb(false));
        t -> {
            let smash = ease((t-15.3)*1.4)-ease((t-16.0)*2.85);
            let slam = ease((t-16.0)*2.85)-ease((t-17.2)*1.25);
            let stride = (j:Int32) -> Num.sin(4.1*t+f(j))*(if(j==0) (1.0-ease(t-14.7)+ease(t-18.0)) else 1.0);
            let root = (j:Int32) -> {
                let hero = j==0;
                let x = if(hero) 0.0 else side(j)*(25.0+24.0*f((j-1)/2));
                let z = if(hero) giantZ(t) else front(t)+5.13-1.95*Num.sin(f(j));
                mul(pos(x,0.22*stride(j)*stride(j),z),uni(if(hero) 1.52 else 0.93))
            };
            let torso = (j:Int32) -> mul(root(j),mul(pos(0.0,3.5,0.0),mul(Mat4.rotateX(if(j==0) 0.31*slam-0.19*smash else 0.07),pos(0.0,-3.5,0.0))));
            let bodies = mm(head,9,torso);
            let arms = mm(arm,18,i -> {
                let j = i/2;
                let a = if(i==0) -0.29-0.61*stride(j)-2.53*smash-1.04*slam else -0.37-side(i)*0.64*stride(j);
                mul(torso(j),mul(pos(side(i)*2.26,6.03,0.1),Mat4.rotateX(a)))
            });
            let legs = mm(foot,18,i -> {
                let j = i/2;
                mul(root(j),mul(pos(side(i)*0.85,3.6,0.0),Mat4.rotateX(side(i)*0.55*stride(j))))
            });
            List#{bodies,arms,legs}
        }

    def breach():Float64 -> List[MultiMesh3d.MultiMesh3d] =
        let stone = build(box(0.0,0.0,0.0,1.303,0.965,1.91,gray()));
        let trim = build(box(0.0,0.0,0.0,1.23,1.13,0.82,moon()));
        t -> {
            let scatter = (i:Int32,x:Float64,y:Float64,z:Float64) -> {
                let u = Float64.max(0.0,t-16.28-0.039*Float64.abs(x+2.6)-0.046*Float64.abs(y-7.0));
                let vy = 1.0+rand(i+41)*10.0;
                let end = (vy+Num.sqrt(vy*vy+30.0*y))/15.0;
                let dt = Float64.min(end,u);
                let drop = Float64.max(0.0,u-end);
                let bounce = Float64.max(0.0,drop*(3.6-7.5*drop));
                let curve = dt+0.19*ease(drop*1.4);
                let m = pos(x+curve*(x*0.67+rand(i+12)*9.0-4.5),
                    y+vy*dt-7.5*dt*dt+bounce+0.55*ease(dt*4.0),
                    z+curve*(4.0+rand(i+14)*15.0));
                mul(m,mul(Mat4.rotateZ((rand(i+87)-0.5)*8.1*curve),Mat4.rotateX((rand(i)-0.5)*10.0*curve)))
            };
            let stones = mm(stone,240,i ->
                scatter(i,f(rem(i,12))*1.3333-7.333,0.5+f(rem(i/12,10)),side(i/120))) |>
                MultiMesh3d.withColors(i -> {let c = 0.81+rand(i+17)*0.37; Color.rgb(c,c,c)});
            let merlons = mm(trim,16,i -> scatter(i+240,f(rem(i,8))*2.0-7.0,10.56,side(i/8)*1.58));
            List#{stones,merlons}
        }

    def mageX(i:Int32):Float64 = side(i)*(8.8+f(i/2)*2.06)
    def impact(i:Int32):Float64 = 9.62+0.6*rand(i+21)+2.62*f(i/96)
    def spell(i:Int32,t:Float64):Vec3.Vec3 =
        let a = sat(1.0+(t-impact(i))/2.26);
        let x = mageX(rem(i,96));
        v(x+(rand(i+74)-0.5)*a*12.0,13.26*(1.0-a)+a*(1.0-a)*(31.0+rand(i)*33.0)+0.62,
            -0.74+a*(front(impact(i))-rand(i+99)*13.0))

    def lights(t:Float64):List[Scene3d.PointLight] =
        let lamp = (x,y,z,r,k,c) -> { color = c, intensity = k | Scene3d.pointLight(v(x,y,z),r) };
        List.range(0,8) |> List.map(i -> {
            let x = side(i)*(8.0+f(i/2)*10.5);
            if(t<9.4) lamp(x,13.21,-1.63,12.0,4.4*ease(t-5.7),Color.rgb(0.1,0.74,1.0))
            else if(t<15.0) lamp(x,3.0,front(t)-2.0,14.0,4.9,Color.rgb(1.0,0.31,0.046))
            else lamp(x*0.61,4.7,1.1,14.0,6.8*ease((t-16.17)*7.0),Color.rgb(1.0,0.36,0.042))
        })

    def magic():Float64 -> List[MultiMesh3d.MultiMesh3d] =
        let seal = build(glyph());
        let star = build(cone(0.0,0.0,0.0,0.78,0.07,1.38,6,white()));
        let comet = build(box(0.0,0.0,0.0,1.0,1.0,1.0,ice()));
        let flare = build(cone(0.0,0.0,0.0,0.63,0.014,1.51,4,fire()));
        let dust = build(cone(0.0,0.0,0.0,0.62,0.0,1.41,5,Color.rgb8(109,79,64)));
        t -> {
            let seals = if(t<5.1 or t>13.5) Nil else {
                let rise = ease(t-5.1)*(1.0-ease(t-12.5));
                let ring = mm(seal,24,i ->
                    mul(pos(mageX(i*4),14.36,-3.72),
                        mul(Mat4.rotateX(-1.0),mul(Mat4.rotateY(t*1.9),uni(2.17*rise))))) |> noShadow;
                let orb = mm(star,96,i -> mul(pos(mageX(i)+0.62,13.48,-0.24),uni(rise*(0.41+0.25*Num.sin(f(i)+t*9.0))))) |> noShadow;
                let flecks = mm(comet,1536,i -> {
                    let a = f(i)*1.033+t*2.79;
                    let h = rand(i)*4.7+t*1.82;
                    let y = h-4.7*Float64.floor(h/4.7);
                    mul(pos(mageX(i/16)+Num.sin(a)*0.82,10.1+y,0.77*Num.cos(a)-0.71),scale(rise*0.034,0.15*rise,rise*0.034))
                }) |> noShadow;
                List#{ring,orb,flecks}
            };
            let shots = if(t<7.35 or t>13.0) Nil else
                List.range(0,2) |> List.flatMap(k -> {
                    let a = t-2.62*f(k);
                    if(a<7.35 or a>10.24) Nil else {
                        let tails = mm(comet,96*12,i -> {
                            let j = i/12+96*k;
                            let d = f(rem(i,12));
                            let now = t-d*0.025;
                            let p = spell(j,now);
                            let q = spell(j,now+0.023);
                            let pitch = Num.atan2(p#y-q#y,p#z-q#z);
                            let r = if(now < impact(j)-2.26 or now>=impact(j)) 0.001 else 0.156-0.012*d;
                            mul(Mat4.translate(p),mul(Mat4.rotateX(0.0-pitch),scale(r,r,0.86)))
                        }) |> noShadow;
                        let cores = mm(star,96,i -> {
                            let j = i+96*k;
                            mul(Mat4.translate(spell(j,t)),uni(if(t < impact(j)-2.26 or t>=impact(j)) 0.001 else 0.442))
                        }) |> noShadow;
                        List#{cores,tails}
                    }
                });
            let blast = if(t<9.62 or t>18.89 or (t>14.97 and t<16.27)) Nil else {
                let breaking = t>=16.27;
                let n = if(breaking) 1400 else 3072;
                let shards = mm(flare,n,i -> {
                    let j = rem(i,96)+(if(t>12.16) 96 else 0);
                    let dt = if(breaking) t-16.27-rand(i+13)*0.65 else t-impact(j);
                    let a = rand(i+29)*6.283;
                    let u = Float64.max(0.0,dt);
                    let r = if(dt<0.0) 0.001 else 0.153*(1.0-sat(u*0.52));
                    let base = if(breaking) v(-2.0,6.4,0.0) else spell(j,impact(j));
                    let m = pos(base#x+Num.cos(a)*u*7.0,base#y+(5.0+rand(i)*12.0)*u-8.42*u*u,base#z+Num.sin(a)*u*7.0);
                    mul(m,mul(Mat4.rotateY(a),mul(Mat4.rotateX(u+0.27),scale(r,4.51*r,r))))
                }) |> noShadow;
                if(breaking) {
                    let rubble = mm(dust,1380,i -> {
                        let u = Float64.max(0.0,t-16.27-0.32*rand(i));
                        let a = rand(i+32)*6.283;
                        let r = 0.61*(1.0-sat(u*0.39))*ease(6.0*u);
                        mul(pos(rand(i)*14.0-7.0+Num.sin(a)*u*8.0,6.2+rand(i+86)*10.0*u-5.3*u*u,Num.cos(a)*u*8.0),
                            mul(Mat4.rotateX(f(i)+u*5.6),uni(r)))
                    }) |> noShadow;
                    List#{shards,rubble}
                } else List#{shards}
            };
            seals ::: shots ::: blast
        }

    def volumes(asset:ElementalVolume.Scene,t:Float64):List[Scene3d.RayVolume] =
        if(t<9.62 or (t>15.36 and t<16.82)) Nil else {
            let breachFire = t>=16.3;
            let n = if(breachFire) 4 else 12;
            let age = if(breachFire) 0.18+Float64.min(2.11,(t-16.82)*0.93) else 0.2+t-(if(t>=12.34) 12.34 else 9.62);
            let items = ElementalVolume.items(asset,Vec2.v2(1920.0,1080.0),age,"empty",None,44,3);
            match items {
                case {at = _,item = Render.Item.Scene3d(raw)} :: _ =>
                    List.range(0,n) |> List.flatMap(i -> {
                        let s = (if(breachFire) 2.13 else 3.05)*(0.67+rand(i)*0.55)*ease(age*2.0);
                        let m = if(breachFire) pos(side(i)*(5.29+2.01*f(i/2)),0.0,1.98*side(i/2))
                            else pos(side(i)*(8.77+f(i/2)*10.72),0.0,front(t)-rand(i)*7.0);
                        List.map(r -> {world = mul(m,mul(uni(s),r#world)), seed = i+45 | r},raw#rayVolumes)
                    })
                case _ => Nil
            }
        }

    def camera(t:Float64):Camera3d.Camera3d =
        let shake = if(t < 16.26) 0.0 else 0.29*(1.0-sat((t-16.26)*1.13));
        let (p,q,angle,roll) =
            if(t < 4.0) {
                let a = t/4.0;
                (v(-48.0+a*37.0,58.0-42.0*a,-124.0+52.0*a),v(2.0,4.0,-39.0+23.0*a),0.835,-0.056+0.09*a)
            } else if(t<6.55) {
                let a = t-4.0;
                (v(9.2+4.21*a,1.29+a*0.89,front(t)+4.78),v(10.4+4.21*a,1.23,front(t)-0.87),0.95,0.027)
            } else if(t<9.24) {
                let a = t-6.55;
                (v(-19.8-4.69*a,13.08+3.62*a,2.96+a*0.89),v(-26.0-4.12*a,10.99+a*2.96,-3.0-6.0*a),1.04,-0.071)
            } else if(t<12.15) {
                let a = t-9.24;
                (v(-52.0+10.0*a,12.1-2.51*a,front(t)+10.0),v(-25.0+6.1*a,3.52,front(t)-5.0),0.927,0.065)
            } else if(t<15.25) {
                let a = t-12.15;
                (v(-8.4+5.09*a,4.02+1.91*a,-2.69-0.07*a),v(0.0,9.72+0.38*a,giantZ(t)+1.1),1.095,-0.05)
            } else if(t<18.75) {
                let a = t-15.25;
                (v(16.3-3.4*a,6.5+3.21*a,-12.0-3.45*a),v(-1.6,7.8,-2.6),0.97,0.031)
            } else {
                let a = t-18.75;
                (v(4.4+4.1*a,5.51+9.33*a,18.7+11.2*a),v(0.0,7.0,-1.92-2.08*a),0.91,0.018*a)
            };
        let d = Vec3.sub(q,p);
        let pitch = Num.atan2(0.0-d#y,Num.sqrt(d#x*d#x+d#z*d#z));
        { far = 365.0, roll = roll+shake*0.071*Num.sin(t*43.0) |
          Camera3d.camera(Vec3.add(p,v(shake*Num.cos(t*55.0),shake*Num.sin(t*64.0),0.0)),Num.atan2(d#x,d#z),pitch,angle) }

    def world(asset:ElementalVolume.Scene): (Float64,Bool) -> Scene3d.Scene3dCmd =
        let land = terrain();
        let attackers = army(red(),true);
        let guards = army(sea(),false);
        let giants = beasts();
        let wall = breach();
        let effects = magic();
        let casters = batch(mage(),96,i -> pos(mageX(i),10.0,-0.71));
        let horizon = Color.rgb8(255,176,101);
        let sky = Scene3d.gradientSky(Color.rgb8(17,38,81),horizon,slate()) |>
            Scene3d.withSkyCurve(0.46) |> Scene3d.withSkySun({angularDiameter = 7.7, glow = 1.75, glowSpread = 15.0 | Scene3d.skySun(v(-0.47,-0.27,-1.0))});
        let key = { intensity = 2.03, color = Color.rgb8(255,215,165),
                    shadow = Some({ distance = 100.0, mapSize = 2048, bias = 0.035 | Scene3d.directionalShadow() }) |
                    Scene3d.directionalLight(v(-0.56,-0.73,0.42)) };
        (t,on) -> {
            let cam = camera(t);
            let base = Scene3d.scene(cam,Vec2.v2(1920.0,1080.0));
            let env = {ambient = Color.rgb8(143,158,194),hemisphere = 0.25,
                    fog = Some({color = Color.rgb8(170,148,153), near = 34.0+cam#eye#y, far = 317.0+cam#eye#y}) | base#environment};
            let all = casters :: land ::: wall(t) ::: guards(t) ::: attackers(t) ::: giants(t);
            {multiMeshes = if(on) List.append(all,effects(t)) else all,
             camera = cam, environment = env, directionalLight = Some(key), sky = Some(sky), time = t,
             rayVolumes = if(on) volumes(asset,t) else Nil, volumeDivisor = 3, pointLights = if(on) lights(t) else Nil | base}
        }

    def runScene(mode:Int32): Unit \ IO =
        let loaded = run { ElementalVolume.load("fire",false) } with Fs.FileRead.runWithIO;
        match (WebGpuDevice.runDawn(() -> WebGpuDevice.requestDevice()),loaded) {
            case (Err(msg),_) => println("ERROR ${msg}")
            case (_,Err(msg)) => println("ERROR ${msg}")
            case (Ok(gpu),Ok(asset)) =>
                let size = Vec2.v2(1920.0,1080.0);
                let clear = Color.rgb(0.03,0.047,0.073);
                let p = WebGpuPaint.create(gpu, { designWidth = 1920, designHeight = 1080, clearColor = clear, width = 1920, height = 1080,
                    scene3d = Render3d.WebGpuRenderer.makeScenes }) |> WebGpuPaint.withGpuTimer;
                WebGpuPaint.setDiagnosticsEnabled(p,true);
                let pixels = ByteBuffer.allocateDirect(1920*1080*4);
                let file = new FileOutputStream("siege${mode}.rgba");
                let channel = file.getChannel();
                let make = world(asset);
                let stack = PostStack.preset(PostStack.Preset.DuskOutdoor) |> PostStack.withBloom(Some({strength = 0.73, threshold = 0.91, size = 0.036 | PostStack.bloom()}));
                let fonts: RenderPaint.Fonts = unsafe { Read[Global], Write[Global] } as IO {
                    { atlases = Ref.fresh(Static,Map.empty()), grow = (a,_) -> checked_ecast(a), missing = Ref.fresh(Static,Set.empty()) }
                };
                let times = if(mode==0) List#{0.1,2.6,4.38,6.62,7.56,8.54,9.46,11.2,12.21,13.72,14.94,15.94,16.68,17.92,19.3,23.74}
                    else List.range(0,720) |> List.map(i -> f(i)/30.0);
                let runs = if(mode==1) List#{true,false,false,true} else List#{true};
                let warm = if(mode==1) List#{0.0,4.6,6.9,8.4,10.5,11.2,13.3,16.4,17.7,20.1,22.8,0.0} else Nil;
                List.forEach(on -> {
                    List.forEach(t -> {
                        let start = System.nanoTime();
                        let scene = make(t,on);
                        let view = PostStack.build({size = size, clear = clear,world = Render.scene3d(Vec2.zero(),scene) :: Nil}, stack);
                        WebGpuPaint.handleGpuResources(p,fonts,() ->
                            WebGpuPaint.handleTarget(p,() ->
                                WebGpuPaint.handleDraw3d(false,p,() ->
                                    WebGpuPaint.handleDraw2d(p,(_,_,_) -> (),() -> {
                                        discard App.Internal.Paint.drawPassPlan(WarnSink.quiet(),size,Set.empty(),view#plan);
                                        App.Internal.Paint.submitGpuItems(WarnSink.quiet(),view#present :: Nil,Nil,Nil)
                                    }))));
                        WebGpuPaint.present(p,None);
                        let elapsed = System.nanoTime() - start;
                        let d = WebGpuPaint.consumeDiagnostics(p);
                        let c = d#scene3dCounts;
                        let gpuNs = List.foldLeft((_,s) -> s#gpuNs,0i64,WebGpuPaint.takeGpuSamples(p));
                        println("ROW ${on} ${t} ${elapsed} ${d#submitNs} ${gpuNs} ${c#instances} ${c#drawCalls} ${c#meshUploads} ${List.length(scene#rayVolumes)}");
                        if(mode==1) () else {
                            WebGpuPaint.readFrame(p,pixels);
                            discard pixels.clear();
                            discard channel.write(pixels)
                        }
                    },List.append(warm,times))
                },runs);
                file.close();
                WebGpuPaint.release(p);
                println("ERRORS ${gpu.errorCount()}");
                gpu.destroy()
        }

    pub def preview(): Unit \ IO = runScene(0)
    pub def measure(): Unit \ IO = runScene(1)
    pub def film(): Unit \ IO = runScene(2)

}
