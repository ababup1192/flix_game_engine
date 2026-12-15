mod Siege {
    use RenderPaint.Internal.WebGpuPaint
    import java.nio.ByteBuffer
    import java.lang.System
    import siege.Crowd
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
    def red():Color = Color.rgb8(140,27,29)
    def sea():Color = Color.rgb8(16,75,99)
    def gold():Color = Color.rgb8(196,138,65)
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
        let body = box(0.0,1.05,0.0,0.49,0.75,0.376,c) :::
            box(0.0,1.65,0.03,0.354,0.391,0.365,gray()) :::
            box(0.0,1.935,-0.03,0.095,0.2,0.45,c) :::
            at(-0.315,1.09,0.307,tx(Mat4.rotateX(1.57),cone(0.0,0.0,0.0,0.379,0.37,0.093,6,c))) :::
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

    def ball(x:Float64,y:Float64,z:Float64,w:Float64,h:Float64,d:Float64,n:Int32,c:Color):Faces =
        let rings = n/2;
        let pt = (i,j) -> {
            let a = arc(i,n);
            let b = 3.14159265*(f(j)/f(rings)-0.5);
            v(x+w*Num.cos(b)*Num.cos(a),y+h*Num.sin(b),z+d*Num.cos(b)*Num.sin(a))
        };
        mass(rings,j -> List.range(0,n) |> List.map(i -> {
            let lo = pt(i,j);
            let hi = pt(i,j+1);
            let p = if(j==0) List#{lo,hi,pt(i+1,j+1)}
                else if(j==rings-1) List#{lo,hi,pt(i+1,j)} else List#{lo,hi,pt(i+1,j+1),pt(i+1,j)};
            {points=p,color=c}
        }))

    def cloth(c:Color,phase:Float64,n:Int32):Faces =
        let s = (i,j) -> {
            let u = f(i)/f(n);
            let a = f(j)/3.0;
            v((u-0.5)*(0.79-0.24*a),0.51+a*0.98+0.053*Num.sin(u*19.0+phase),
              -0.47+0.27*a+0.068*Num.cos(u*23.0)+0.134*(1.0-a)*phase)
        };
        mass(3,j -> List.range(0,n) |> List.map(i ->
            {points=List#{s(i,j),s(i,j+1),s(i+1,j+1),s(i+1,j)},color=if(i==0 or i==n-1) gold() else c}))

    def soldier(phase:Float64,lod:Int32,c:Color):Faces =
        let high = lod==0;
        let dark = Color.rgb8(47,35,29);
        let steel = Color.rgb8(139,147,153);
        let brass = Color.rgb8(201,152,79);
        let n = if(high) 12 else 6;
        let legs = sides(s -> at(s*0.137,0.817,0.0,tx(Mat4.rotateX(s*phase*0.53),
            cone(0.0,-0.196,0.0,0.098,0.129,0.46,n,dark) :::
            at(0.0,-0.38,0.0,tx(Mat4.rotateX(0.18+0.16*phase*s),
                cone(0.0,-0.18,0.0,0.072,0.106,0.399,n,slate()) :::
                (if(high) ball(0.0,-0.35,0.056,0.102,0.091,0.168,8,dark) :::
                    cone(0.0,-0.058,0.0,0.109,0.119,0.048,9,brass) :::
                    ball(0.0,-0.031,0.054,0.105,0.123,0.093,8,steel) else Nil))))));
        let chest = cone(0.0,1.206,0.0,0.196,0.321,0.472,n,steel) :::
            cone(0.0,0.888,0.0,0.321,0.213,0.352,n,c) :::
            cone(0.0,1.028,0.0,0.248,0.24,0.098,n,dark) :::
            cone(0.0,1.498,0.0,0.294,0.194,0.16,n,c);
        let helm = cone(0.0,1.652,0.0,0.155,0.192,0.279,n,iron()) :::
            cone(0.0,1.769,0.0,0.224,0.102,0.211,n,steel) :::
            box(0.0,1.643,0.186,0.047,0.174,0.062,brass) :::
            at(0.0,1.934,0.0,tx(Mat4.rotateX(-0.89),cone(0.0,0.055,0.0,0.042,0.089,0.343,6,c)));
        let gear = at(0.381,1.18,0.13,tx(Mat4.rotateX(1.14+phase*0.14),
            cone(0.0,0.814,0.0,0.027,0.025,3.235,6,dark) :::
            cone(0.0,2.643,0.0,0.082,0.0,0.436,5,moon()) :::
            cone(0.0,2.332,0.0,0.048,0.046,0.217,6,brass))) :::
            sides(s -> cone(s*0.29,1.404,0.0,0.162,0.12,0.162,n,slate()) :::
                at(0.344*s,1.312,0.0,tx(Mat4.rotateX(-0.65),cone(0.0,-0.128,0.0,0.089,0.119,0.293,6,dark))));
        let shield = at(-0.316,1.067,0.393,tx(Mat4.rotateX(1.571),
            cone(0.0,0.0,0.0,0.401,0.394,0.077,n,brass) :::
            cone(0.0,0.049,0.0,0.369,0.343,0.044,n,c) :::
            cone(0.0,0.106,0.0,0.099,0.062,0.094,n,steel)));
        let detail = if(not high) Nil else
            ball(0.0,1.785,0.0,0.213,0.126,0.213,12,steel) :::
            cone(0.0,1.719,0.0,0.224,0.222,0.039,14,brass) :::
            cone(0.0,1.601,0.0,0.173,0.19,0.079,12,steel) :::
            diamond(0.0,1.299,0.291,0.145,brass) ::: diamond(0.0,1.299,0.325,0.084,c) :::
            mass(4,i -> cone(0.0,1.091+f(i)*0.064,0.0,0.25+f(i)*0.015,0.234+f(i)*0.015,0.038,12,slate())) :::
            mass(12,i -> at(-0.316,1.067,0.47,tx(Mat4.rotateZ(arc(i,12)),
                cone(0.0,0.193,0.0,0.036,0.0,0.209,4,brass) ::: box(0.0,0.371,-0.018,0.029,0.028,0.034,moon())))) :::
            sides(s -> ball(s*0.319,1.446,0.0,0.163,0.126,0.179,10,steel) :::
                ball(s*0.368,1.169,0.179,0.091,0.099,0.115,8,dark) :::
                cone(s*0.321,1.359,0.0,0.183,0.179,0.042,10,brass) :::
                box(s*0.149,1.612,0.107,0.061,0.19,0.087,steel));
        if(lod==2) pikeman(phase,false,c) else legs ::: chest ::: helm ::: gear ::: shield ::: cloth(c,phase,if(high) 12 else 4) ::: detail

    def weathered(weave:Bool):Texture3d.Texture3d =
        let pixels = Vector.range(0,256*256) |> Vector.map(i -> {
            let x = rem(i,256);
            let y = i/256;
            let grain = rand(i)*36.0+rand(x/4+y/4*64)*22.0+rand(x/16+y/16*16)*13.0;
            let wear = if(weave) 16.0*Num.cos(f(x)*1.571)*Num.cos(f(y)*1.571)+10.0*Num.sin(f(y)*0.27+f(x)*0.04)
                       else 12.0*Num.sin(f(x)*0.15+Num.sin(f(y)*0.086))+18.0*rand(x/3+y*87);
            let l = Option.getWithDefault(200,Float64.tryToInt32(Float64.min(255.0,163.0+grain+wear)));
            -16777216 + l*65793
        });
        match Texture3d.fromArgb(256,256,pixels) {
            case Ok(tex) => tex
            case Err(msg) => bug!(msg)
        }
    def surface(tex:Texture3d.Texture3d,metal:Float64,rough:Float64):Scene3d.Material3d =
        let mask = ShaderDoc.Field.Tex({name = Texture3d.name(tex),chan = ShaderDoc.TexChan.R});
        let ch = chan -> ShaderDoc.Field.Bin({op=ShaderDoc.BinOp.Mul,a=ShaderDoc.Field.VertexColor({chan=chan}),b=mask});
        let shade = ShaderDoc.Shade.Rgb({r=ch(ShaderDoc.TexChan.R),g=ch(ShaderDoc.TexChan.G),b=ch(ShaderDoc.TexChan.B)});
        Scene3d.material({name="patina",cycleRate=0.0,bindings=Nil,out=ShaderDoc.Out.Fill({shade=shade,alpha=ShaderDoc.Field.Const(1.0)})})
        |> Scene3d.withMetallicRoughness(metal,rough)

    def mage():Faces =
        mass(16,i -> tx(Mat4.rotateY(arc(i,16)),tx(Mat4.rotateX(-0.2),cone(0.0,0.59,0.53,0.075,0.043,1.08,6,if(rem(i,4)==0) gold() else slate())))) :::
        cone(0.0,0.73,0.0,0.53,0.234,1.46,9,sea()) ::: cone(0.0,0.12,0.0,0.54,0.516,0.1,9,gold()) :::
        cone(0.0,1.39,0.0,0.6,0.21,0.425,8,slate()) ::: cone(0.0,1.6,0.0,0.32,0.27,0.41,8,iron()) :::
        cone(0.0,1.83,0.0,0.68,0.19,0.19,9,gold()) ::: cone(0.0,2.17,0.0,0.404,0.0,0.82,16,sea()) :::
        box(0.0,1.625,-0.307,0.31,0.062,0.06,ice()) :::
        box(0.0,0.87,-0.374,0.095,1.08,0.134,gold()) :::
        box(0.62,1.46,-0.28,0.07,2.83,0.07,gold()) ::: cone(0.62,2.9,-0.28,0.19,0.03,0.44,5,ice()) :::
        sides(s -> at(0.4*s,1.38,-0.06,tx(Mat4.rotateX(-1.73),cone(0.0,0.31,0.0,0.156,0.262,0.65,7,sea()))))

    def giant():Faces =
        let skin = Color.rgb8(107,116,77);
        let steel = Color.rgb8(65,54,61);
        ball(0.0,5.31,0.0,2.26,2.08,1.53,20,skin) ::: ball(0.0,4.87,0.14,1.38,1.46,1.49,18,skin) :::
        cone(0.0,3.69,0.0,1.65,1.22,1.31,10,red()) ::: cone(0.0,4.32,0.0,1.43,1.48,0.47,10,iron()) :::
        diamond(0.0,4.29,1.48,0.67,gold()) :::
        at(0.0,5.6,1.64,tx(Mat4.rotateZ(0.64),box(0.0,0.0,0.0,0.43,3.24,0.34,iron()))) :::
        sides(s -> at(s*0.819,5.91,1.76,tx(Mat4.rotateZ(0.0-s*0.23),ball(0.0,0.0,-0.33,0.94,0.59,0.426,16,skin))) :::
            box(s*1.03,3.74,1.0,0.42,0.99,0.32,steel) ::: cone(s*1.03,3.33,1.0,0.01,0.28,0.66,5,gold())) :::
        ball(0.0,7.08,1.03,1.14,1.23,1.16,20,skin) :::
        ball(0.0,6.56,1.91,0.943,0.51,0.69,16,skin) ::: box(0.0,6.93,2.49,1.57,0.154,0.14,iron()) :::
        ball(0.0,7.23,2.21,0.35,0.28,0.31,12,Color.rgb8(76,88,54)) :::
        cone(0.0,8.0,0.93,1.34,0.74,0.88,9,steel) ::: cone(0.0,7.73,0.93,1.31,1.3,0.15,9,gold()) :::
        diamond(0.0,7.915,2.196,0.418,red()) ::: box(0.0,8.47,0.88,0.26,0.76,1.36,red()) :::
        sides(s -> {
            let x = s*0.52;
            cone(s*0.65,7.225,2.443,0.21,0.0,0.99,6,moon()) :::
            at(x,7.42,2.062,tx(Mat4.rotateZ(s*0.32),box(0.0,0.0,0.0,0.483,0.141,0.147,fire()) ::: box(0.0,0.18,0.0,0.91,0.235,0.37,steel))) :::
            at(s*1.05,8.09,1.01,tx(Mat4.rotateZ(0.0-s*0.91),cone(0.0,0.68,0.0,0.42,0.04,1.59,6,moon()))) :::
            ball(s*2.13,6.41,0.0,1.31,0.841,1.3,18,steel) :::
            ball(s*0.715,7.075,1.825,0.42,0.24,0.41,10,skin) :::
            mass(11,i -> ball(s*2.13+1.26*Num.cos(arc(i,11)),6.35,1.26*Num.sin(arc(i,11)),0.11,0.11,0.11,6,gold())) :::
            mass(3,i -> cone(s*(0.12+0.138*f(i)),7.02,2.525,0.065,0.0,0.23,6,moon())) :::
            at(s*1.0,7.23,1.07,tx(Mat4.rotateZ(0.0-s*1.17),cone(0.0,0.45,0.0,0.353,0.0,1.02,9,skin))) ::: cone(s*2.13,5.99,0.0,1.26,1.22,0.22,8,gold()) :::
            mass(3,i -> cone(s*(1.53+0.59*f(i)),7.27,0.0,0.29,0.0,0.93,5,moon()))
        })

    def limb(hand:Bool):Faces =
        let skin = Color.rgb8(107,116,77);
        cone(0.0,-1.55,0.0,0.675,0.76,3.2,8,skin) :::
        cone(0.0,-2.41,0.0,0.89,0.8,1.39,8,iron()) :::
        cone(0.0,-2.94,0.0,0.926,0.93,0.18,8,gold()) :::
        ball(0.0,-1.09,0.0,0.86,1.28,0.814,16,skin) :::
        mass(3,i -> cone(0.0,-1.93-0.32*f(i),0.0,0.948,0.92,0.086,16,gray())) :::
        ball(0.0,-3.3,0.24,0.82,if(hand) 0.85 else 0.464,if(hand) 0.84 else 1.1,16,if(hand) skin else iron()) :::
        mass(4,i -> ball(-0.48+0.32*f(i),-3.53,0.83,0.21,0.385,0.28,10,if(hand) skin else gray()))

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


    def integer(n:Float64):Int32 = Option.getWithDefault(0,Float64.tryToInt32(n))
    def pose(rows:Vector[Float64],i:Int32,phase:Float64):Mat4.Mat4 =
        let y = Vector.get(i+1,rows);
        let tilt = Vector.get(i+4,rows);
        let pitch = if(Float64.abs(tilt)>0.5) tilt else tilt+0.066;
        let rot = v(pitch,Vector.get(i+3,rows),0.13*tilt);
        let bob = 0.076*phase*phase+0.16*Float64.min(1.0,Float64.abs(tilt));
        let tr = v(Vector.get(i,rows),y+bob,Vector.get(i+2,rows));
        let s = 0.965+0.011*f(rem(integer(Vector.get(i+5,rows)),8));
        let m = Mat4.trs(tr,rot,v(s,s,s));
        if(Float64.abs(tilt)<0.48) m else mul(pos(0.0,0.76,0.0),mul(m,pos(0.0,-0.76,0.0)))

    def army(c:Color,team:Int32,mat:Scene3d.Material3d): (Float64,Vector[Float64]) -> List[MultiMesh3d.MultiMesh3d] =
        let models = List.range(0,24) |> List.map(j ->
            build(soldier(Num.sin(arc(rem(j,8),8)),j/8,c)) |> Mesh3d.withBoxUvs(1.42)) |> List.toVector;
        let banners = build(flag(c));
        (t,rows) -> {
            let offset = List.foldLeft((acc,i) -> acc+integer(Vector.get(i,rows))*6,48,List.range(0,team*24));
            let phase = integer(t*16.0);
            let flags = mm(banners,48,j -> pose(rows,Vector.length(rows)-576+6*(team*48+j),0.0));
            let (_,groups) = List.foldLeft((state,j) -> {
                let (start,out) = state;
                let n = integer(Vector.get(team*24+j,rows));
                let k = rem(j+phase,8);
                let step = Num.sin(arc(k,8));
                let body = Vector.get((j/8)*8+k,models);
                if(n==0) state else {
                    let group = mm(body,n,i -> pose(rows,start+6*i,step));
                    let group2 = if(j>=16) noShadow(group) else MultiMesh3d.withMaterial(mat,group);
                    (start+6*n,group2::out)
                }
            },(offset,List#{flags}),List.range(0,24));
            groups
        }

    def beasts(mat:Scene3d.Material3d):(Float64,Vector[Vec3.Vec3]) -> List[MultiMesh3d.MultiMesh3d] =
        let head = build(giant()) |> Mesh3d.withBoxUvs(0.62);
        let arm = build(limb(true)) |> Mesh3d.withBoxUvs(0.62);
        let foot = build(limb(false)) |> Mesh3d.withBoxUvs(0.62);
        (t,locations) -> {
            let smash = ease((t-25.3)*1.4)-ease((t-26.0)*2.85);
            let slam = ease((t-26.0)*2.85)-ease((t-27.2)*1.25);
            let stride = (j:Int32) -> Num.sin(4.1*t+f(j))*(if(j==0) (1.0-ease(t-24.7)+ease(t-28.0)) else 1.0);
            let root = (j:Int32) -> {
                let hero = j==0;
                let loc = Vector.get(j,locations);
                mul(pos(loc#x,0.22*stride(j)*stride(j),loc#z),uni(if(hero) 1.52 else 0.93))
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
            List.map(MultiMesh3d.withMaterial(mat),List#{bodies,arms,legs})
        }

    def breach():Float64 -> List[MultiMesh3d.MultiMesh3d] =
        let stone = build(box(0.0,0.0,0.0,1.303,0.965,1.91,gray()));
        let trim = build(box(0.0,0.0,0.0,1.23,1.13,0.82,moon()));
        t -> {
            let scatter = (i:Int32,x:Float64,y:Float64,z:Float64) -> {
                let u = Float64.max(0.0,t-26.28-0.039*Float64.abs(x+2.6)-0.046*Float64.abs(y-7.0));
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

    def wave(t:Float64):Int32 = Int32.min(19,Int32.max(0,integer((t-2.6)/4.0)))
    def hitTime(k:Int32,j:Int32):Float64 = 4.6+4.0*f(k)+f(rem(j*13,24))/30.0
    def colour(k:Int32):Color = match rem(k,4) {
        case 0 => fire()
        case 1 => Color.rgb(1.41,0.61,3.43)
        case 2 => ice()
        case _ => Color.rgb(3.3,2.06,0.48)
    }
    def bolt(k:Int32,j:Int32,end:Vec3.Vec3,u:Float64):Vec3.Vec3 =
        let a = sat(u);
        let meteor = rem(k,4)==3;
        let x = if(meteor) end#x-15.0 else mageX(rem(j*19,64));
        let z = if(meteor) end#z-17.0 else 0.0;
        let h = if(meteor) 44.0 else 13.3;
        v(x*(1.0-a)+end#x*a,(1.0-a)*h+a*0.64+42.0*a*(1.0-a),z*(1.0-a)+end#z*a)

    def strip(a:Vec3.Vec3,b:Vec3.Vec3,r:Float64):Mat4.Mat4 =
        let d = Vec3.sub(b,a);
        let flat = Num.sqrt(d#x*d#x+d#z*d#z);
        let m = Vec3.mul(Vec3.add(a,b),0.5);
        Mat4.trs(m,v(Num.atan2(0.0-d#y,flat),Num.atan2(d#x,d#z),0.0),v(r,r,0.01+Num.sqrt(flat*flat+d#y*d#y)))

    def magic(): (Float64,Vector[Vec3.Vec3]) -> List[MultiMesh3d.MultiMesh3d] =
        let seal = build(glyph());
        let prism = build(cone(0.0,0.0,0.0,0.53,0.0,1.33,5,moon()));
        let ballMesh = build(ball(0.0,0.0,0.0,0.54,0.54,0.54,10,white()));
        let rod = build(box(0.0,0.0,0.0,1.0,1.0,1.0,Color.rgb(1.0,1.0,1.0)));
        (t,targets) -> {
            let k = wave(t);
            let kind = rem(k,4);
            let time = (j:Int32) -> t-hitTime(k,j);
            let end = (j:Int32) -> Vector.get(k*24+j,targets);
            let tone = colour(k);
            let tint = (m:MultiMesh3d.MultiMesh3d) -> noShadow(m) |> MultiMesh3d.withColors(_ -> tone);
            let casting = ease((time(0)+2.12)*2.4)*(1.0-ease((time(0)+0.83)*1.33));
            let rings = if(casting<0.01) Nil else List#{
                mm(seal,24,j -> mul(pos(mageX(rem(j*19,64)),14.96,-3.86),
                   mul(Mat4.rotateX(-1.3),mul(Mat4.rotateY(t*2.45),uni(casting*2.13))))) |> noShadow};
            let shots = if(time(0)>1.46 or time(0)< -2.0) Nil else {
                let trails = mm(rod,24*19,i -> {
                    let j = i/19;
                    let u = f(rem(i,19));
                    let a = 1.0+(time(j)-u*0.026)/1.17;
                    let p = bolt(k,j,end(j),a);
                    let q = bolt(k,j,end(j),a-0.0223);
                    let r = if(a>1.0 or a<0.0) 0.001 else (if(kind==3) 0.77 else 0.141)*(1.0-u/19.0);
                    strip(p,q,r)
                }) |> tint;
                let cores = mm(ballMesh,24,j -> {
                    let a = 1.0+time(j)/1.17;
                    mul(Mat4.translate(bolt(k,j,end(j),a)),uni(if(a<0.0 or a>1.0) 0.001 else if(kind==3) 1.41 else 0.52))
                }) |> noShadow;
                List#{trails,cores}
            };
            let blast = if(time(0)< -0.32 or time(0)>2.32) Nil else {
                let sparks = mm(prism,2304,i -> {
                    let j = i/96;
                    let u = Float64.max(0.0,time(j));
                    let a = rand(i+23)*6.283;
                    let r = if(u==0.0) 0.001 else 0.174*(1.0-sat(u*0.64));
                    let p = end(j);
                    let h = if(kind==2 and rem(i,96)<10) (2.1+rand(i)*2.4)*ease(u*5.0)*(1.0-ease(u-0.73))
                            else r*(2.3+rand(i)*3.28);
                    let reach = if(kind==2) rand(i)*3.08 else u*(2.0+rand(i)*6.98);
                    let y = if(kind==2) h*0.36 else (5.1+rand(i+83)*14.0)*u-11.0*u*u;
                    let w = if(kind==2) h*0.095 else r;
                    Mat4.trs(v(p#x+Num.sin(a)*reach,y,p#z+Num.cos(a)*reach),
                        v(if(kind==2) 0.4 else u*2.5,a,0.0),v(w,h,w))
                }) |> tint;
                let shock = mm(seal,24,j -> {
                    let u = time(j);
                    let radius = if(u<0.0 or u>0.73) 0.001 else 0.71+u*5.67;
                    let p = end(j);
                    mul(pos(p#x,0.14,p#z),uni(radius))
                }) |> noShadow;
                let forks = if(kind != 1) Nil else {
                    let node = (j,n) -> {
                        let p = end(j);
                        let b = f(n)/14.0;
                        let q = end(rem(j+1,24));
                        let off = if(n==0 or n==14) 0.0 else 1.8;
                        let l = j*131+n+integer(t*22.0);
                        v(p#x+(q#x-p#x)*b+off*(rand(l)-0.5),0.84+19.0*b*(1.0-b)+off*rand(l+17),
                          p#z+(q#z-p#z)*b+off*(rand(l+7)-0.5))
                    };
                    List#{mm(rod,336,i -> {
                        let j = i/14;
                        let n = rem(i,14);
                        strip(node(j,n),node(j,n+1),if(time(j)> -0.32 and time(j)<0.61) 0.108 else 0.001)
                    }) |> tint}
                };
                sparks :: shock :: forks
            };
            let burst = if(t<26.3 or t>28.66) Nil else List#{mm(prism,1270,i -> {
                let u = Float64.max(0.0,t-26.3-0.28*rand(i));
                let a = rand(i+32)*6.283;
                let r = 0.22*(1.0-sat(u*0.54))*ease(13.0*u);
                Mat4.trs(v(rand(i)*13.0-6.5+Num.sin(a)*u*9.0,7.4+rand(i+86)*12.0*u-8.1*u*u,Num.cos(a)*u*9.0),
                    v(f(i)+u*6.0,a,0.0),v(r,r*5.0,r))
            }) |> MultiMesh3d.withColors(_ -> fire()) |> noShadow};
            rings ::: shots ::: blast ::: burst
        }

    def lights(t:Float64,targets:Vector[Vec3.Vec3]):List[Scene3d.PointLight] =
        let k = wave(t);
        List.range(0,8) |> List.map(i -> {
            let j = i*2+4;
            let age = t-hitTime(k,j);
            let p = bolt(k,j,Vector.get(k*24+j,targets),1.0+age/1.17);
            {color = colour(k), intensity = 1.28*(1.0-ease(age-0.5))*ease(age+1.7) |
             Scene3d.pointLight(Vec3.add(p,v(0.0,1.63,0.0)),11.4)}
        })
    def volumes(asset:ElementalVolume.Scene,t:Float64,targets:Vector[Vec3.Vec3]):List[Scene3d.RayVolume] =
        let k = wave(t);
        let breachFire = t>26.58 and t<31.9;
        let age = if(breachFire) Float64.min(2.16,t-26.55) else t-hitTime(k,0);
        if(age<0.0 or age>2.6 or (not breachFire and rem(k,4) != 0 and rem(k,4) != 3)) Nil else {
            let items = ElementalVolume.items(asset,Vec2.v2(1920.0,1080.0),age+0.24,"empty",None,44,3);
            match items {
                case {at = _,item = Render.Item.Scene3d(raw)} :: _ =>
                    List.range(0,if(breachFire) 4 else 12) |> List.flatMap(i -> {
                        let j = i*2;
                        let u = if(breachFire) age else t-hitTime(k,j);
                        let s = (if(breachFire) 2.17 else 3.21)*(0.72+rand(i)*0.5)*ease(u*3.9);
                        let m = if(breachFire) pos(side(i)*(5.29+2.01*f(i/2)),0.0,1.98*side(i/2))
                            else Mat4.translate(Vector.get(k*24+j,targets));
                        if(s<0.01) Nil else List.map(r -> {world = mul(m,mul(uni(s),r#world)), seed = i+45 | r},raw#rayVolumes)
                    })
                case _ => Nil
            }
        }

    def camera(t:Float64):Camera3d.Camera3d =
        let shot = Int32.min(27,integer(t/3.0));
        let u = t/3.0-f(shot);
        let paths = Vector#{
            (v(-44.0,43.0,-95.0),v(-12.0,14.0,-64.0),v(0.0,1.0,-35.0)),
            (v(12.0,2.3,-34.0),v(17.0,6.0,-30.0),v(15.0,1.8,-39.0)),
            (v(-18.0,15.0,4.0),v(-31.0,17.0,4.0),v(-26.0,13.0,-5.0)),
            (v(-40.0,13.0,-23.0),v(-7.0,8.0,-25.0),v(-24.0,1.0,-37.0)),
            (v(10.0,6.5,-23.0),v(22.0,11.0,-21.0),v(19.0,2.0,-35.0)),
            (v(49.0,32.0,-57.0),v(30.0,8.0,-49.0),v(24.0,2.0,-33.0)),
            (v(7.0,8.0,-11.0),v(18.0,11.0,-8.0),v(4.0,1.0,-33.0)),
            (v(35.0,19.0,-44.0),v(13.0,11.0,-30.0),v(0.0,6.0,-10.0)),
            (v(-10.0,6.0,-3.0),v(-5.8,11.0,-3.0),v(0.0,9.1,-7.0)),
            (v(15.0,11.0,-16.0),v(6.0,16.0,-24.0),v(-2.0,6.0,-1.0)),
            (v(-9.0,6.0,11.0),v(-14.0,12.0,18.0),v(1.0,6.0,-2.0)),
            (v(21.0,23.0,32.0),v(-12.0,25.0,23.0),v(0.0,3.0,4.0)),
            (v(8.0,7.0,23.0),v(27.0,12.0,23.0),v(15.0,2.0,8.0)),
            (v(-4.0,22.0,4.0),v(9.0,39.0,9.0),v(1.0,0.0,8.0)),
            (v(-31.0,3.0,-28.0),v(-10.0,7.0,-27.0),v(-22.0,1.0,-16.0)),
            (v(44.0,26.0,-44.0),v(12.0,16.0,-42.0),v(28.0,2.0,-17.0)),
            (v(-32.0,6.0,20.0),v(-21.0,13.0,26.0),v(-18.0,2.0,7.0)),
            (v(27.0,12.0,11.0),v(21.0,6.0,8.0),v(5.0,2.0,18.0)),
            (v(8.0,8.0,-23.0),v(-9.0,20.0,-21.0),v(0.0,6.0,3.0)),
            (v(-8.0,6.0,33.0),v(6.0,10.0,38.0),v(-2.0,7.0,19.0)),
            (v(31.0,46.0,7.0),v(12.0,28.0,6.0),v(8.0,2.0,23.0)),
            (v(-44.0,13.0,37.0),v(-5.0,8.0,38.0),v(-17.0,1.0,19.0)),
            (v(-18.0,8.0,9.0),v(-34.0,13.0,6.0),v(-21.0,2.0,18.0)),
            (v(22.0,28.0,46.0),v(-23.0,29.0,40.0),v(3.0,1.0,21.0)),
            (v(34.0,6.0,37.0),v(9.0,9.0,46.0),v(20.0,1.0,25.0)),
            (v(-23.0,6.0,42.0),v(2.0,14.0,45.0),v(0.0,6.0,26.0)),
            (v(1.0,19.0,9.0),v(25.0,31.0,13.0),v(0.0,3.0,25.0)),
            (v(12.0,21.0,48.0),v(-48.0,76.0,122.0),v(3.0,4.0,6.0))};
        let (a,b,q) = Vector.get(shot,paths);
        let shake = 0.31*(1.0-sat(Float64.abs(t-26.4)*1.5))+0.07*(1.0-sat(Float64.abs(t-hitTime(wave(t),7))*2.0));
        let p = Vec3.add(a,Vec3.mul(Vec3.sub(b,a),u));
        let d = Vec3.sub(q,p);
        let pitch = Num.atan2(0.0-d#y,Num.sqrt(d#x*d#x+d#z*d#z));
        {far = 380.0,roll = 0.059*Num.sin(t*0.92)+shake*0.11*Num.sin(t*43.0) |
          Camera3d.camera(Vec3.add(p,v(shake*Num.cos(t*55.0),shake*Num.sin(t*64.0),0.0)),Num.atan2(d#x,d#z),pitch,if(shot==8) 1.12 else 0.949)}
    def world(asset:ElementalVolume.Scene,targets:Vector[Vec3.Vec3]): (Float64,Bool,Vector[Float64],Vector[Vec3.Vec3]) -> Scene3d.Scene3dCmd =
        let clothTex = weathered(true);
        let plate = weathered(false);
        let mail = surface(plate,0.32,0.49);
        let land = terrain();
        let attackers = army(red(),0,mail);
        let guards = army(sea(),1,mail);
        let giants = beasts(surface(plate,0.13,0.56));
        let wall = breach();
        let effects = magic();
        let casters = mm(Mesh3d.withBoxUvs(1.0,build(mage())),96,i -> pos(mageX(i),10.0,-0.71)) |> MultiMesh3d.withMaterial(surface(clothTex,0.1,0.73));
        let horizon = Color.rgb8(255,176,101);
        let sky = Scene3d.gradientSky(Color.rgb8(17,38,81),horizon,slate()) |>
            Scene3d.withSkyCurve(0.46) |> Scene3d.withSkySun({angularDiameter = 7.7, glow = 1.75, glowSpread = 15.0 | Scene3d.skySun(v(-0.47,-0.27,-1.0))});
        let key = { intensity = 2.03, color = Color.rgb8(255,215,165),
                    shadow = Some({ distance = 100.0, mapSize = 2048, bias = 0.035 | Scene3d.directionalShadow() }) |
                    Scene3d.directionalLight(v(-0.56,-0.73,0.42)) };
        (t,on,rows,loc) -> {
            let cam = camera(t);
            let base = Scene3d.scene(cam,Vec2.v2(1920.0,1080.0));
            let env = {ambient = Color.rgb8(143,158,194),hemisphere = 0.25,
                    fog = Some({color = Color.rgb8(170,148,153), near = 34.0+cam#eye#y, far = 317.0+cam#eye#y}) | base#environment};
            let all = casters :: land ::: wall(t) ::: guards(t,rows) ::: attackers(t,rows) ::: giants(t,loc);
            {textures = List#{plate,clothTex},multiMeshes = if(on) List.append(all,effects(t,targets)) else all,
             camera = cam, environment = env, directionalLight = Some(key), sky = Some(sky), time = t,
             rayVolumes = if(on) volumes(asset,t,targets) else Nil, volumeDivisor = 3, pointLights = if(on) lights(t,targets) else Nil | base}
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
                let targets = List.range(0,480) |> List.map(i -> v(Crowd.impactX(i/24,rem(i,24)),0.0,Crowd.impactZ(i/24,rem(i,24)))) |> List.toVector;
                let make = world(asset,targets);
                println("TRIS ${Mesh3d.triangleCount(build(soldier(0.0,0,red())))} ${Mesh3d.triangleCount(build(pikeman(0.0,true,red())))} ${Mesh3d.triangleCount(build(giant()))}");
                let stack = PostStack.preset(PostStack.Preset.DuskOutdoor) |> PostStack.withBloom(Some({strength = 0.73, threshold = 0.91, size = 0.036 | PostStack.bloom()}));
                let fonts: RenderPaint.Fonts = unsafe { Read[Global], Write[Global] } as IO {
                    { atlases = Ref.fresh(Static,Map.empty()), grow = (a,_) -> checked_ecast(a), missing = Ref.fresh(Static,Set.empty()) }
                };
                let times = if(mode==0) List.range(0,28) |> List.map(i -> i*90+49)
                    else List.range(0,2520);
                let runs = if(mode==1) List#{true,false} else List#{true};
                List.forEach(on -> {
                    let sim = new Crowd();
                    List.forEach(frame -> {
                        let t = f(frame)/30.0;
                        let start = System.nanoTime();
                        sim.advance(frame);
                        let tick = System.nanoTime() - start;
                        let cam = camera(t);
                        let dir = Camera3d.forward(cam);
                        let rows = unsafe { Read[Global] } as IO { Array.toVector(sim.pose(cam#eye#x,cam#eye#y,cam#eye#z,dir#x,dir#y,dir#z)) };
                        let loc = List.range(0,9) |> List.map(j -> v(Crowd.giantX(j,t),0.0,Crowd.giantZ(j,t))) |> List.toVector;
                        let scene = make(t,on,rows,loc);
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
                        println("ROW ${on} ${t} ${elapsed} ${d#submitNs} ${gpuNs} ${c#instances} ${c#drawCalls} ${c#meshUploads} ${List.length(scene#rayVolumes)} ${tick} ${sim.melee()} ${sim.thrown()} ${sim.airborne()} ${sim.blast()} ${sim.trampled()} ${sim.charged()}");
                        if(mode==1) () else {
                            WebGpuPaint.readFrame(p,pixels);
                            discard pixels.clear();
                            discard channel.write(pixels)
                        }
                    },times)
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
