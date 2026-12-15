mod Siege {
    use RenderPaint.Internal.WebGpuPaint
    import java.nio.ByteBuffer
    import java.nio.channels.FileChannel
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

            tx(Mat4.rotateX(-0.36),box(0.0,1.02,0.162,0.64,0.98,0.07,c));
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
        legs ::: body ::: detail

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
        let gear = sides(s -> cone(s*0.29,1.404,0.0,0.162,0.12,0.162,n,slate()) :::
                at(0.344*s,1.312,0.0,tx(Mat4.rotateX(-0.65),cone(0.0,-0.128,0.0,0.089,0.119,0.293,6,dark))));
        let detail = if(not high) Nil else
            ball(0.0,1.785,0.0,0.213,0.126,0.213,12,steel) :::
            cone(0.0,1.719,0.0,0.224,0.222,0.039,14,brass) :::
            cone(0.0,1.601,0.0,0.173,0.19,0.079,12,steel) :::
            diamond(0.0,1.299,0.291,0.145,brass) ::: diamond(0.0,1.299,0.325,0.084,c) :::
            mass(4,i -> cone(0.0,1.091+f(i)*0.064,0.0,0.25+f(i)*0.015,0.234+f(i)*0.015,0.038,12,slate())) :::
            sides(s -> ball(s*0.319,1.446,0.0,0.163,0.126,0.179,10,steel) :::
                ball(s*0.368,1.169,0.179,0.091,0.099,0.115,8,dark) :::
                cone(s*0.321,1.359,0.0,0.183,0.179,0.042,10,brass) :::
                box(s*0.149,1.612,0.107,0.061,0.19,0.087,steel));
        if(lod==2) pikeman(phase,false,c) else legs ::: chest ::: helm ::: gear ::: cloth(c,phase,if(high) 12 else 4) ::: detail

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
        let skin = Color.rgb8(88,111,59);
        let steel = Color.rgb8(65,54,61);
        ball(0.0,5.31,0.0,2.26,2.08,1.53,36,skin) ::: ball(0.0,4.87,0.14,1.38,1.46,1.49,18,skin) :::
        cone(0.0,3.69,0.0,1.65,1.22,1.31,10,red()) ::: cone(0.0,4.32,0.0,1.43,1.48,0.47,10,iron()) :::
        diamond(0.0,4.29,1.48,0.67,gold()) :::
        at(0.0,5.6,1.64,tx(Mat4.rotateZ(0.64),box(0.0,0.0,0.0,0.43,3.24,0.34,iron()))) :::
        sides(s -> at(s*0.819,5.91,1.76,tx(Mat4.rotateZ(0.0-s*0.23),ball(0.0,0.0,-0.33,0.94,0.59,0.426,16,skin))) :::
            box(s*1.03,3.74,1.0,0.42,0.99,0.32,steel) ::: cone(s*1.03,3.33,1.0,0.01,0.28,0.66,5,gold())) :::
        ball(0.0,7.08,1.03,1.14,1.23,1.16,42,skin) :::
        ball(0.0,6.56,1.91,0.943,0.51,0.69,32,skin) ::: ball(0.0,6.942,2.344,0.802,0.162,0.219,22,iron()) :::
        ball(0.0,7.23,2.21,0.35,0.28,0.31,12,Color.rgb8(76,88,54)) :::
        cone(0.0,8.0,0.93,1.34,0.74,0.88,28,steel) ::: cone(0.0,7.73,0.93,1.31,1.3,0.15,28,gold()) :::
        diamond(0.0,7.915,2.196,0.418,red()) ::: mass(24,j -> at(0.0,7.97,0.93,tx(Mat4.rotateX(0.79-f(j)*0.081),cone(0.0,0.87,0.0,0.108,0.16,1.02,7,if(rem(j,3)==0) red() else iron())))) :::
        sides(s -> {
            let x = s*0.52;
            ball(s*0.368,6.389,2.272,0.465,0.348,0.361,24,skin) :::
            ball(s*0.319,7.162,2.311,0.218,0.133,0.139,16,skin) :::
            ball(s*0.277,7.125,2.424,0.095,0.066,0.037,12,iron()) :::
            ball(s*0.688,7.175,1.953,0.442,0.272,0.298,22,skin) :::
            at(s*0.556,7.59,2.037,tx(Mat4.rotateZ(s*0.326),ball(0.0,0.0,0.0,0.522,0.169,0.216,24,skin))) :::
            ball(s*0.538,7.393,2.135,0.142,0.088,0.077,14,fire()) :::
            ball(s*0.534,7.386,2.208,0.028,0.069,0.024,10,iron()) :::
            mass(18,i -> ball(s*(1.456+0.204*Num.cos(arc(i,18))),6.969+0.281*Num.sin(arc(i,18)),1.22,0.046,0.059,0.052,8,gold())) :::
            mass(6,i -> at(s*(0.351+f(i)*0.155),6.332-f(i)*0.342,1.921-f(i)*0.133,tx(Mat4.rotateZ(0.51*s),box(0.0,0.0,0.0,0.263,0.257,0.088,steel)))) :::
            mass(4,i -> at(s*(1.94+f(i)*0.209),6.029,1.034,tx(Mat4.rotateZ(s*0.23),cone(0.0,0.0,0.0,0.041,0.108,0.431,8,moon())))) :::
            cone(s*0.65,7.225,2.443,0.198,0.0,1.09,14,moon()) :::
            at(x,7.42,2.062,tx(Mat4.rotateZ(s*0.32),box(0.0,0.0,0.0,0.483,0.141,0.147,fire()) ::: box(0.0,0.18,0.0,0.91,0.235,0.37,steel))) :::
            at(s*1.05,8.09,1.01,tx(Mat4.rotateZ(0.0-s*0.91),cone(0.0,0.68,0.0,0.42,0.04,1.59,6,moon()))) :::
            ball(s*2.13,6.41,0.0,1.31,0.841,1.3,32,steel) :::
            ball(s*0.715,7.075,1.825,0.42,0.24,0.41,10,skin) :::
            mass(11,i -> ball(s*2.13+1.26*Num.cos(arc(i,11)),6.35,1.26*Num.sin(arc(i,11)),0.11,0.11,0.11,6,gold())) :::
            mass(3,i -> cone(s*(0.12+0.138*f(i)),7.022,2.49,0.065,0.0,0.175,8,moon())) :::
            at(s*1.0,7.23,1.07,tx(Mat4.rotateZ(0.0-s*1.17),cone(0.0,0.45,0.0,0.353,0.0,1.02,9,skin))) ::: cone(s*2.13,5.99,0.0,1.26,1.22,0.22,8,gold()) :::
            mass(3,i -> cone(s*(1.53+0.59*f(i)),7.27,0.0,0.29,0.0,0.93,5,moon()))
        })

    def limb(hand:Bool):Faces =
        let skin = Color.rgb8(88,111,59);
        cone(0.0,-1.55,0.0,0.675,0.76,3.2,8,skin) :::
        cone(0.0,-2.41,0.0,0.89,0.8,1.39,8,iron()) :::
        cone(0.0,-2.94,0.0,0.926,0.93,0.18,8,gold()) :::
        ball(0.0,-1.09,0.0,0.86,1.28,0.814,28,skin) :::
        mass(3,i -> cone(0.0,-1.93-0.32*f(i),0.0,0.948,0.92,0.086,16,gray())) :::
        ball(0.0,-3.3,0.24,0.82,if(hand) 0.85 else 0.464,if(hand) 0.84 else 1.1,16,if(hand) skin else iron()) :::
        (if(hand) ball(0.632,-3.167,0.73,0.321,0.349,0.457,22,skin) ::: mass(4,i -> {
            let x = -0.517+0.331*f(i);
            ball(x,-3.463,0.872,0.204,0.36,0.267,18,skin) ::: ball(x,-3.706,0.69,0.189,0.205,0.266,16,skin) :::
            ball(x,-3.634,1.037,0.116,0.129,0.065,12,Color.rgb8(128,129,82))
        }) else mass(4,i -> ball(-0.48+0.32*f(i),-3.53,0.83,0.21,0.385,0.28,10,gray())))

    def skull(n:Int32):Faces =
        let bone = Color.rgb8(228,214,172);
        let voidColor = Color.rgb8(21,15,20);
        let dome = ball(0.0,0.112,0.0,0.19,0.191,0.183,n,bone) :::
            box(0.0,0.0,0.098,0.21,0.16,0.156,bone) :::
            box(0.0,-0.041,0.179,0.174,0.058,0.025,voidColor);
        dome ::: sides(s ->
            ball(s*0.079,0.085,0.159,0.071,0.066,0.041,if(n>10) 12 else 6,voidColor) :::
            box(s*0.079,0.079,0.2,0.041,0.015,0.012,fire()) :::
            at(0.082*s,0.151,0.174,tx(Mat4.rotateZ(s*0.36),box(0.0,0.0,0.0,0.163,0.045,0.056,bone))) :::
            box(s*0.11,0.005,0.138,0.064,0.065,0.062,bone) :::
            (if(n>10) mass(3,i -> box(s*(0.015+f(i)*0.028),-0.029,0.195,0.022,0.046,0.024,bone)) else Nil)) :::
            cone(0.0,0.014,0.184,0.028,0.006,0.078,5,voidColor)

    def invader(phase:Float64,lod:Int32,goblin:Bool):Faces =
        let near = lod==0;
        let far = lod==2;
        let n = if(near) 12 else if(far) 4 else 6;
        let bone = Color.rgb8(218,211,183);
        let skin = Color.rgb8(100,148,54);
        let flesh = if(goblin) skin else bone;
        let face = if(not goblin) (if(far) box(0.0,0.1,0.0,0.34,0.37,0.32,bone) ::: box(0.0,0.103,0.167,0.301,0.081,0.032,iron()) else skull(n))
            else (if(far) box(0.0,0.1,0.0,0.54,0.4,0.38,skin) else
                ball(0.0,0.091,0.0,0.26,0.247,0.232,n,skin) :::
                ball(0.0,-0.003,0.149,0.191,0.115,0.134,n,skin) :::
                cone(0.0,0.094,0.25,0.092,0.014,0.17,n,skin) :::
                box(0.0,-0.006,0.276,0.27,0.025,0.02,iron()) :::
                sides(s -> at(0.115*s,0.141,0.198,tx(Mat4.rotateZ(s*0.41),box(0.0,0.0,0.0,0.138,0.054,0.043,fire()) :::
                    box(0.0,0.043,0.0,0.21,0.055,0.061,iron()))) :::
                    cone(s*0.123,0.005,0.261,0.033,0.002,0.12,5,bone))) :::
                sides(s -> at(s*0.289,0.187,0.0,tx(Mat4.rotateZ(-1.04*s),cone(0.0,0.04,0.0,0.118,0.001,0.362,4,skin))));
        let rib = if(goblin or far) cone(0.0,1.21,0.0,0.178,0.32,0.51,n,if(goblin) iron() else bone)
            else box(0.0,1.18,-0.063,0.091,0.58,0.09,bone) :::
                mass(if(near) 6 else 4,j -> {
                    let w = 0.18+0.017*f(j);
                    tx(scale(1.0,1.0,0.717),cone(0.0,1.09+f(j)*(if(near) 0.06 else 0.087),0.0,w,w+0.015,0.041,n,bone))
                });
        let body = at(0.0,1.568,0.046,face) ::: rib :::
            cone(0.0,0.861,0.0,0.31,0.181,0.35,n,red()) :::
            cone(0.0,1.457,0.0,0.283,0.198,0.16,n,red()) :::
            sides(s -> at(0.143*s,0.834,0.0,tx(Mat4.rotateX(s*phase*0.601),
                box(0.0,-0.37,0.0,if(goblin) 0.162 else 0.089,0.754,0.127,flesh) :::
                (if(far) Nil else ball(0.0,-0.719,0.057,0.126,0.11,0.176,n,iron()) ::: cone(0.0,-0.525,0.0,0.091,0.116,0.28,n,gray())))) :::
                box(s*0.307,1.26,0.052,0.122,0.321,0.18,flesh)) :::
            (if(far) Nil else cloth(red(),phase,5) ::: cone(0.0,1.0,0.0,0.245,0.243,0.091,n,iron()) :::
                sides(s -> cone(s*0.293,1.407,0.0,0.164,0.105,0.153,n,gray()) ::: cone(s*0.317,1.543,0.0,0.074,0.0,0.21,5,moon())));
        if(goblin) tx(scale(1.02,0.812,1.0),body) else body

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
        // 同じ座標と縮尺のまま近所の木と小石を隣り合わせ、ブロックごと視野外にできるようにする。
        let treeOrder = List.range(0,1650) |> Sort.sortStableBy(i -> (rem(i,2),integer(rand(i+321)*65536.0))) |> List.toVector;
        let gritOrder = List.range(0,6200) |> Sort.sortStableBy(i -> (integer(rand(i)*5.0),integer(rand(i+111)*65536.0))) |> List.toVector;
        let trees = batch(cone(0.0,2.45,0.0,1.5,0.0,4.83,6,Color.rgb8(30,63,67)) :::
            cone(0.0,4.15,0.0,1.07,0.0,3.87,6,Color.rgb8(40,76,75)),1650,j -> { let i = Vector.get(j,treeOrder);
            mul(pos(side(i)*(106.0+rand(i+71)*56.0),0.0,rand(i+321)*235.0-139.0),uni(0.48+rand(i)*1.77)) });
        let grit = batch(cone(0.0,0.02,0.0,0.24,0.13,0.13,5,gray()),6200,j -> { let i = Vector.get(j,gritOrder);
            mul(pos(rand(i)*220.0-110.0,0.0,rand(i+111)*208.0-125.0),uni(0.32+rand(i+72)*0.955)) }) |> noShadow;
        List#{tiles,walls,towers,city,capital,spire,trees,hills,grit}


    def integer(n:Float64):Int32 = Float64.truncateToInt32(n)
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
        let models = List.range(0,if(team==0) 48 else 24) |> List.map(j -> {
            let step = Num.sin(arc(rem(j,8),8));
            build(if(team==0) invader(step,rem(j/8,3),j>=24) else soldier(step,j/8,c)) |> Mesh3d.withBoxUvs(1.42)
        }) |> List.toVector;
        let blades = Vector#{build(sword() ::: ball(0.0,0.0,0.0,0.099,0.087,0.103,8,iron()) ::: box(0.0,0.0,-0.15,0.142,0.129,0.31,gray())),
            build(box(0.0,0.0,0.519,0.078,0.054,1.19,moon()) ::: box(0.0,0.0,0.07,0.33,0.062,0.07,gold()) ::: box(0.0,0.0,-0.123,0.111,0.107,0.29,iron()))};
        let shields = Vector.range(0,2) |> Vector.map(i -> {
            let n = if(i==0) 14 else 6;
            build(tx(Mat4.rotateX(1.571),cone(0.0,0.0,0.0,0.374,0.37,0.069,n,if(i==0) gold() else c) :::
                (if(i==1) Nil else cone(0.0,0.046,0.0,0.344,0.336,0.051,n,c) ::: cone(0.0,0.103,0.0,0.084,0.058,0.089,9,moon()) :::
                mass(8,h -> tx(Mat4.rotateY(arc(h,8)),box(0.0,0.079,0.212,0.022,0.022,0.234,gold()))))))
        });
        let banners = build(flag(c));
        // Eight stride phases and nine attack weights. Share local poses across ranks.
        let palette = (k,lift) -> {
            let step = Num.sin(arc(k,8));
            let y = if(team==0 and rem(k,2)==0) 0.812 else 1.0;
            Vector.range(0,9) |> Vector.map(w -> {
                let slash = ease(f(w)/8.0);
                let swing = Mat4.trs(v(0.371-0.119*slash,y*(1.203+0.231*slash+0.074*step),0.263+0.183*slash),
                    v(-0.925+slash*1.34+step*0.13,0.2-0.64*slash,0.0),v(1.0,1.0,1.0));
                let guard = Mat4.trs(v(-0.318,y*(1.14+0.586*lift),0.38+0.055*step),v(-1.15*lift,-0.24-0.45*slash,0.0),v(1.0,1.0,1.0));
                (swing,guard)
            })
        };
        let neutral = Vector.range(0,8) |> Vector.map(k -> palette(k,0.0));
        (t,rows) -> {
            let u = volleyAge(t)-1.57;
            let lift = if(team==0) ease((u+0.61)*3.0)*(1.0-ease((u-0.33)*3.0)) else 0.0;
            let raised = if(lift==0.0) neutral else Vector.range(0,8) |> Vector.map(k -> palette(k,lift));
            let offset = List.foldLeft((acc,i) -> acc+integer(Vector.get(i,rows))*6,48,List.range(0,team*24));
            let flags = mm(banners,48,j -> pose(rows,Vector.length(rows)-576+6*(team*48+j),0.0));
            let (_,groups) = List.foldLeft((state,j) -> {
                let (start,out) = state;
                let n = integer(Vector.get(team*24+j,rows));
                let k = rem(j,8);
                let step = Num.sin(arc(k,8));
                let short = team==0 and rem(j,2)==0;
                let body = Vector.get((j/8)*8+k+(if(short) 24 else 0),models);
                if(n==0) state else {
                    let root = i -> {
                        let p = start+6*i;
                        let table = if(Vector.get(p+2,rows)<0.0) raised else neutral;
                        let w = integer(Vector.get(p+5,rows))/8192;
                        let (swing,guard) = Vector.get(w,Vector.get(k,table));
                        (pose(rows,p,step),swing,guard)
                    };
                    let parts = MultiMesh3d.buildParts(n,root,part -> {
                        let group = part(body,(_,rig) -> { let (m,_,_) = rig; m });
                        let detail = if(j<8) 0 else 1;
                        let blade = part(Vector.get(detail,blades),(_,rig) -> { let (m,swing,_) = rig; mul(m,swing) });
                        let shield = part(Vector.get(detail,shields),(_,rig) -> { let (m,_,guard) = rig; mul(m,guard) });
                        let group2 = if(j>=16) noShadow(group) else MultiMesh3d.withMaterial(mat,group);
                        List#{group2,noShadow(blade),noShadow(shield)}
                    });
                    (start+6*n,parts ::: out)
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
        let x = b#x-a#x; let y = b#y-a#y; let z = b#z-a#z;
        let flat = Num.sqrt(x*x+z*z);
        let mid = v((a#x+b#x)*0.5,(a#y+b#y)*0.5,(a#z+b#z)*0.5);
        Mat4.trs(mid,v(Num.atan2(0.0-y,flat),Num.atan2(x,z),0.0),v(r,r,0.01+Num.sqrt(flat*flat+y*y)))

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

    def volleyAge(t:Float64):Float64 = t-3.74-6.0*Float64.floor((t-3.74+2.0)/6.0)

    def archers(): Float64 -> List[MultiMesh3d.MultiMesh3d] =
        let wood = Color.rgb8(97,54,28);
        let tunic = Color.rgb8(19,78,75);
        let archer = build(
            sides(s -> at(0.17*s,0.461,0.124*s,tx(Mat4.rotateZ(0.13*s),
                cone(0.0,0.0,0.0,0.108,0.14,0.78,10,slate()) ::: ball(0.0,-0.366,-0.058,0.121,0.115,0.21,12,wood)))) :::
            cone(0.0,1.02,0.0,0.339,0.219,0.71,16,tunic) :::
            cone(0.0,1.034,0.0,0.297,0.289,0.092,16,wood) :::
            cone(0.0,1.374,0.0,0.361,0.175,0.289,16,slate()) :::
            cone(0.0,1.283,0.0,0.347,0.338,0.037,16,gold()) :::
            ball(0.0,1.636,0.0,0.214,0.252,0.203,18,tunic) :::
            ball(0.0,1.602,-0.139,0.143,0.171,0.106,12,iron()) :::
            sides(s -> box(s*0.056,1.653,-0.24,0.053,0.011,0.014,moon())) :::
            at(-0.194,1.349,0.252,tx(Mat4.rotateZ(0.32),
                cone(0.0,0.0,0.0,0.113,0.127,0.727,12,wood) :::
                mass(6,i -> box(0.07*Num.sin(arc(i,6)),0.478+0.07*rand(i),0.07*Num.cos(arc(i,6)),0.032,0.312,0.021,moon())))) :::
            cloth(tunic,0.0,9) |> tx(Mat4.rotateY(3.14159)));
        let stick = (a,b,r,c) -> tx(strip(a,b,r),box(0.0,0.0,0.0,1.0,1.0,1.0,c));
        let point = i -> {let y = 0.092*f(i)-0.828; v(0.0,y,0.55*y*y)};
        let bow = build(mass(18,i -> stick(point(i),point(i+1),0.039,if(rem(i,4)==0) gold() else wood)) :::
            ball(0.0,0.0,0.0,0.091,0.099,0.09,12,wood));
        let arm = build(box(0.0,0.0,0.0,0.157,0.14,1.0,slate()) ::: box(0.0,0.0,0.33,0.168,0.155,0.078,gold()));
        let line = build(box(0.0,0.0,0.0,1.0,1.0,1.0,moon()));
        let shaft = build(box(0.0,0.0,0.0,0.034,0.034,0.98,iron()) :::
            box(0.0,0.0,-0.411,0.036,0.106,0.19,moon()) ::: box(0.0,0.0,0.46,0.079,0.057,0.137,gray()));
        let root = i -> v(side(i)*(20.0+f(rem(i/2,9))*2.0+28.0*f(i/18)),10.0,-1.09);
        let lineUp = mm(archer,72,i -> Mat4.translate(root(i)));
        t -> {
            let age = i -> volleyAge(t)-0.39*rand(i);
            let pull = i -> ease((age(i)+1.15)*1.44)*(1.0-ease(age(i)*14.0));
            let palm = i -> Vec3.add(root(i),v(0.18,1.162+0.451*pull(i),-0.708));
            let grip = i -> Vec3.add(root(i),v(0.157-0.23*pull(i),1.24+0.29*pull(i),-0.361+0.46*pull(i)));
            let arcPos = (i,u) -> {
                let base = root(i);
                v(base#x*(1.0-0.61*u)+u*rand(i+36)*6.0,11.63*(1.0-u)+29.0*u*(1.0-u),-1.72-u*(24.0+12.0*rand(i+20)))
            };
            let missiles = mm(shaft,72,i -> {
                let u = sat(age(i)/1.43);
                let a = arcPos(i,u);
                let d = Vec3.sub(arcPos(i,u+0.005),a);
                if(age(i)<0.0) strip(grip(i),Vec3.add(palm(i),v(0.0,0.06,-0.23)),1.0)
                else strip(a,Vec3.add(a,Vec3.mul(d,4.21)),1.0-ease(age(i)-2.4))
            });
            let streaks = mm(line,72,i -> {
                let u = sat(age(i)/1.43);
                strip(arcPos(i,u),arcPos(i,Float64.max(0.0,u-0.075)),if(u>0.0 and u<1.0) 0.022 else 0.00001)
            });
            List#{lineUp,mm(bow,72,i -> Mat4.translate(palm(i))),
                mm(arm,72,i -> strip(Vec3.add(root(i),v(0.26,1.39,0.0)),palm(i),1.0)),
                mm(arm,72,i -> strip(Vec3.add(root(i),v(-0.27,1.39,0.04)),grip(i),1.0)),
                mm(line,144,i -> strip(grip(i/2),Vec3.add(palm(i/2),point(if(rem(i,2)==0) 0 else 18)),0.009)),
                missiles,noShadow(streaks)}
        }

    def closeShot(i:Int32):Bool = i==1 or i==4 or i==5 or i==11 or i==14 or i==18 or i==19 or i==25 or i==26

    def sword():Faces =
        let edge = Color.rgb(1.05,1.11,1.17);
        let metal = Color.rgb8(102,126,151);
        let p = (i,j) -> {
            let w = if(j==2) 0.002 else if(j==1) 0.035 else 0.058;
            v(w*Num.cos(arc(i,4)),w*0.37*Num.sin(arc(i,4)),if(j==2) 1.24 else if(j==1) 0.99 else 0.14)
        };
        mass(2,j -> List.range(0,4) |> List.map(i ->
            {points=List#{p(i,j),p(i+1,j),p(i+1,j+1),p(i,j+1)},color=if(rem(i,2)==0) edge else metal})) :::
        sides(s -> box(s*0.041,0.0,0.395,0.009,0.014,0.49,edge) :::
            at(s*0.107,0.0,0.119,tx(Mat4.rotateY(0.29*s),box(0.0,0.0,0.0,0.224,0.045,0.043,gold())))) :::
        ball(0.0,0.0,0.12,0.069,0.051,0.062,10,gold()) :::
        ball(0.0,0.0,-0.239,0.047,0.045,0.067,10,gold()) :::
        box(0.0,0.0,-0.057,0.054,0.057,0.34,iron())

    def fighter(kind:Int32):Vector[Faces] =
        let redSide = kind != 0;
        let c = if(redSide) red() else sea();
        let n = 16;
        let skin = Color.rgb8(100,148,54);
        let bone = moon();
        let far = false;
        let steel = if(redSide) Color.rgb8(95,100,115) else Color.rgb8(157,173,187);
        let trim = if(redSide) Color.rgb8(222,149,67) else Color.rgb8(202,179,111);
        let hide = Color.rgb8(54,30,24);
        let visor = Color.rgb8(12,15,21);
        let torso = ball(0.0,0.31,0.0,0.295,0.325,0.196,24,steel) :::
            cone(0.0,0.515,0.0,0.238,0.187,0.134,20,c) :::
            cone(0.0,-0.044,0.0,0.312,0.211,0.28,18,c) :::
            cone(0.0,0.027,0.0,0.254,0.241,0.086,20,hide) :::
            box(0.0,0.028,0.25,0.108,0.062,0.02,trim) :::
            mass(4,j -> tx(scale(1.0,1.0,0.766),cone(0.0,0.107+0.047*f(j),0.0,0.258+f(j)*0.01,0.245+f(j)*0.01,0.047,24,steel))) :::
            sides(s -> at(0.129*s,0.38,0.176,tx(Mat4.rotateZ(s*0.83),box(0.0,0.0,0.0,0.034,0.37,0.035,trim))) :::
                mass(4,i -> ball(s*(0.07+0.043*f(i)),0.379+0.03*f(i),0.162,0.013,0.013,0.02,8,trim))) :::
            diamond(0.0,0.311,0.207,0.115,trim) ::: diamond(0.0,0.311,0.235,0.063,c);
        let head = if(kind==2) (if(far) box(0.0,0.1,0.0,0.54,0.4,0.38,skin) else
                ball(0.0,0.091,0.0,0.26,0.247,0.232,n,skin) :::
                ball(0.0,-0.003,0.149,0.191,0.115,0.134,n,skin) :::
                cone(0.0,0.094,0.25,0.092,0.014,0.17,n,skin) :::
                box(0.0,-0.006,0.276,0.27,0.025,0.02,iron()) :::
                sides(s -> at(0.115*s,0.141,0.198,tx(Mat4.rotateZ(s*0.41),box(0.0,0.0,0.0,0.138,0.054,0.043,fire()) :::
                    box(0.0,0.043,0.0,0.21,0.055,0.061,iron()))) :::
                    cone(s*0.123,0.005,0.261,0.033,0.002,0.12,5,bone))) :::
                sides(s -> at(s*0.289,0.187,0.0,tx(Mat4.rotateZ(-1.04*s),cone(0.0,0.04,0.0,0.118,0.001,0.362,4,skin)))) else if(redSide) skull(22) ::: cone(0.0,0.233,0.0,0.203,0.188,0.064,22,trim) ::: mass(8,i -> tx(Mat4.rotateY(arc(i,8)),cone(0.0,0.316,0.169,0.047,0.0,0.188,5,trim))) ::: sides(s -> at(s*0.182,0.25,0.0,tx(Mat4.rotateZ(-0.72*s),cone(0.0,0.097,0.0,0.071,0.0,0.351,9,moon())))) else ball(0.0,0.096,0.0,0.18,0.222,0.19,24,steel) :::
            cone(0.0,0.052,0.0,0.16,0.182,0.18,24,visor) :::
            cone(0.0,0.151,0.0,0.197,0.191,0.028,24,trim) :::
            ball(0.0,0.009,0.053,0.17,0.108,0.168,20,steel) :::
            box(0.0,0.081,0.194,0.028,0.165,0.052,trim) :::
            sides(s -> mass(4,i -> box(s*(0.037+f(i)*0.023),0.015,0.218-f(i)*0.009,0.012,0.064,0.02,visor)) :::
                ball(s*0.171,0.105,0.0,0.029,0.056,0.062,12,trim)) :::
            (if(redSide) mass(18,i -> {
                let a = f(i)*0.14-0.78;
                tx(Mat4.rotateX(0.0-a),cone(0.0,0.347,0.0,0.036,0.061,0.218,7,if(rem(i,3)==1) red() else Color.rgb8(96,15,14)))
            }) else sides(s -> at(0.148*s,0.22,0.0,tx(Mat4.rotateZ(-0.48*s),cone(0.0,0.067,0.0,0.065,0.0,0.29,6,trim)))));
        let arm = tx(Mat4.rotateX(1.571),cone(0.0,0.0,0.0,0.079,0.11,1.0,14,steel) :::
            mass(3,i -> cone(0.0,0.34-0.13*f(i),0.0,0.107,0.109,0.052,14,trim)));
        let shoulder = ball(0.0,0.0,0.0,0.184,0.14,0.186,18,steel) :::
            cone(0.0,-0.046,0.0,0.19,0.181,0.041,18,trim);
        let hand = ball(0.0,0.0,0.0,0.093,0.085,0.095,12,hide) :::
            mass(4,i -> ball(0.0,0.032,0.033*f(i)-0.044,0.083,0.063,0.027,8,steel));
        let leg = tx(Mat4.rotateX(1.571),cone(0.0,0.0,0.0,0.095,0.124,1.0,14,slate()) :::
            cone(0.0,0.35,0.0,0.121,0.11,0.21,16,steel));
        let boot = ball(0.0,0.0,0.063,0.117,0.104,0.206,16,hide) ::: ball(0.0,0.043,0.146,0.113,0.065,0.124,12,steel);
        let buckler = tx(Mat4.rotateX(1.57),
            cone(0.0,0.0,0.0,0.328,0.32,0.059,24,trim) ::: cone(0.0,0.04,0.0,0.30,0.287,0.04,24,c) :::
            ball(0.0,0.085,0.0,0.118,0.061,0.118,16,steel) :::
            mass(12,i -> tx(Mat4.rotateY(arc(i,12)),ball(0.267,0.071,0.0,0.017,0.016,0.017,8,trim))));
        Vector#{torso,head,sword(),buckler,arm,arm,arm,arm,shoulder,shoulder,hand,hand,leg,leg,leg,leg,boot,boot,
            at(0.0,-1.49,0.19,cloth(c,0.06,18))}

    def joints(t:Float64,kind:Int32,data:Vector[Float64],base:Int32):Vector[Mat4.Mat4] =
        let get = i -> Vector.get(base+i,data);
        let u = get(3);
        let lead = get(4)>0.5;
        let style = get(7);
        let size = if(kind==2) 0.824 else 1.0;
        let s = if(kind==0) 1.0 else -1.0;
        let wind = ease((u+0.42)/0.21)*(1.0-ease((u+0.21)/0.21))*(if(lead) 1.0 else 0.24);
        let leap = if(lead and style==2.0) 0.35*ease((u+0.33)/0.22)*(1.0-ease((u+0.11)/0.235)) else 0.0;
        let clash = ease((u+0.25)/0.25)*(1.0-ease((u-0.046)/0.33));
        let recoil = ease(u/0.16)*(1.0-ease((u-0.16)/0.29));
        let stride = Num.sin(get(8))*get(9);
        let reach = (if(lead) 0.224 else 0.034)*clash-0.12*wind-(if(lead) 0.05 else 0.224)*recoil;
        let h = leap+0.916-0.101*clash+0.019*Num.sin(t*5.9+s)+0.054*stride*stride-0.091*recoil;
        let z = reach+0.017*stride;
        let origin = Mat4.trs(v(get(0),0.0,get(1)),v(0.0,get(2),0.0),v(size,size,size));
        let twist = (if(lead) 0.53 else -0.28)*clash-0.87*wind+0.11*Num.sin(3.4*t);
        let body = Mat4.trs(v(0.0,h,z),v(0.109+0.27*clash-0.36*recoil,0.0-twist,0.08*s*recoil),v(1.0,1.0,1.0));
        let unit = v(1.0,1.0,1.0);
        let head = mul(body,Mat4.trs(v(0.0,0.599,0.0),v(-0.15*clash+0.19*recoil,twist,0.0),unit));
        let a = Mat4.apply(body,v(0.309,0.464,0.0));
        let b = Mat4.apply(body,v(-0.309,0.464,0.0));
        let sweep = if(style==1.0) 0.47 else if(style==2.0) -0.29 else 0.14;
        let hand = Vec3.add(a,v(0.091+wind*sweep-0.21*clash-0.34*recoil,-0.24+wind*(0.75-sweep)+clash*(if(lead) 0.395 else -0.051),0.35+0.16*clash-0.48*wind+0.08*stride));
        let guard = Vec3.add(b,v(-0.08-0.17*clash,-0.26+0.17*recoil+(if(lead) -0.06 else 0.27)*clash,0.376+0.1*recoil));
        let rest = Vec3.add(hand,v(-0.31+wind*(0.69+sweep)-recoil*0.56,0.65+0.29*wind-0.82*recoil,0.73-1.31*wind));
        let dest = v(0.0,get(6)/size,get(5)/size);
        let lock = clash;
        let tip = Vec3.add(rest,Vec3.mul(Vec3.sub(dest,rest),lock));
        let delta = Vec3.sub(tip,hand);
        let blade = Mat4.trs(hand,v(Num.atan2(0.0-delta#y,Num.sqrt(delta#x*delta#x+delta#z*delta#z)),Num.atan2(delta#x,delta#z),0.0),unit);
        let elbow = (p,q,sign) -> Vec3.add(Vec3.mul(Vec3.add(p,q),0.5),v(sign*(0.136-0.073*clash),-0.15,-0.074));
        let e = elbow(a,hand,1.0);
        let g = elbow(b,guard,-1.0);
        let leg = sign -> {
            let hip = Mat4.apply(body,v(sign*0.139,-0.064,0.0));
            let idx = if(sign>0.0) 10 else 13;
            let dx = get(idx)-get(0);
            let dz = get(idx+2)-get(1);
            let foot = v((dx*Num.cos(get(2))-dz*Num.sin(get(2)))/size,
                leap+0.086+get(idx+1)+(if(sign>0.0) 0.107*wind else 0.073*recoil),
                (dz*Num.cos(get(2))+dx*Num.sin(get(2)))/size+(if(sign>0.0) reach*0.77 else -0.095*recoil));
            let knee = Vec3.add(Vec3.mul(Vec3.add(hip,foot),0.5),v(sign*0.04,-0.041,0.153+0.09*clash));
            (strip(hip,knee,1.0),strip(knee,foot,1.0),Mat4.translate(foot))
        };
        let (l,m,n) = leg(1.0);
        let (r,p,q) = leg(-1.0);
        let cape = mul(body,Mat4.trs(v(0.0,0.49,-0.17),v(0.28+0.22*clash+0.135*Num.sin(t*6.2),0.0,0.0),unit));
        Vector#{body,head,blade,Mat4.trs(guard,v(0.0,-0.61,0.0),unit),strip(a,e,1.0),strip(e,hand,1.0),strip(b,g,1.0),strip(g,guard,1.0),
          Mat4.translate(a),Mat4.translate(b),Mat4.translate(hand),Mat4.translate(guard),l,m,r,p,n,q,cape} |> Vector.map(j -> mul(origin,j))

    def melee(mail:Scene3d.Material3d): (Float64,Bool,Vector[Float64]) -> List[MultiMesh3d.MultiMesh3d] =
        let rigs = Vector#{fighter(0),fighter(1),fighter(2)} |> Vector.map(parts ->
            Vector.map(piece -> Mesh3d.withBoxUvs(0.71,build(piece)),parts));
        let spark = build(box(0.0,0.0,0.0,1.0,1.0,1.0,Color.rgb(12.0,5.4,1.03)));
        let core = build(ball(0.0,0.0,0.0,1.0,1.0,1.0,8,Color.rgb(12.0,9.0,4.5)));
        let dust = build(cone(0.0,0.0,0.0,1.0,0.17,1.0,5,Color.rgb8(111,77,55)));
        let edge = tint -> build(box(0.0,0.0,0.0,1.0,1.0,1.0,tint));
        let blue = edge(Color.rgb(0.37,2.49,5.5));
        let redEdge = edge(Color.rgb(5.3,0.47,0.108));
        (t,on,data) -> {
            let num = i -> integer(Vector.get(i,data));
            let second = 4+16*num(0);
            let third = second+16*num(1);
            let offsets = Vector#{4,second,third};
            let groups = List.range(0,3) |> List.map(k -> () -> {
                let meshes = Vector.get(k,rigs);
                let n = num(k);
                let start = Vector.get(k,offsets);
                let row = i -> start+16*i;
                if(n==0) Nil else {
                    let bones = Vector.range(0,n) |> Vector.map(i -> joints(t,k,data,row(i)));
                    let bodies = List.range(0,Vector.length(meshes)) |> List.map(j ->
                        mm(Vector.get(j,meshes),n,i -> Vector.get(j,Vector.get(i,bones))) |> MultiMesh3d.withMaterial(mail));
                    let moving = List.range(0,n) |> List.filter(i -> {
                        let u = Vector.get(row(i)+3,data);
                        on and u> -0.23 and u<0.233 and Vector.get(row(i)+4,data)>0.0
                    }) |> List.toVector;
                    if(Vector.length(moving)==0) bodies else {
                        let trails = mm(if(k==0) blue else redEdge,Vector.length(moving)*13,h -> {
                            let i = Vector.get(h/13,moving);
                            let blade = Vector.get(2,Vector.get(i,bones));
                            let age = Vector.get(row(i)+3,data);
                            let w = 1.0-ease(Float64.abs(age)*4.4);
                            let a = f(rem(h,13))/13.0;
                            let curve = r -> Mat4.apply(blade,v(0.64*r,1.02*Num.sin(1.72*r),1.198*Num.cos(1.43*r)));
                            strip(curve(a),curve(a+0.078),0.002+0.082*(1.0-a)*w)
                        });
                        noShadow(trails)::bodies
                    }
                }
            }) |> MultiMesh3d.collect;
            let n = num(3);
            // Crowd.detail は 3 兵種の姿勢の後ろに、命中ごとに 5 個ずつ値を置く。
            let hits = third+16*num(2);
            let get = (i,j) -> Vector.get(hits+5*i+j,data);
            let hit = i -> v(get(i,0),get(i,1),get(i,2));
            if(not on or n==0) groups else {
                let glints = mm(core,n,i -> mul(Mat4.translate(hit(i)),uni(0.003+0.159*(1.0-ease(get(i,3)*8.7)))));
                let bursts = mm(spark,n*12,j -> {
                    let i = j/12;
                    let u = get(i,3);
                    let a = arc(j,12)+get(i,0);
                    let d = 0.12+u*3.06;
                    let dir = v(Num.cos(a),Num.sin(a),Num.sin(a*4.31));
                    let p = r -> Vec3.add(hit(i),Vec3.mul(dir,r));
                    strip(p(d),p(d+0.39*(1.0-ease(u*5.0))),0.001+0.031*(1.0-ease(u*4.67)))
                });
                let closeHits = List.range(0,n) |> List.filter(i -> get(i,4)<225.0) |> List.toVector;
                let count = Vector.length(closeHits);
                let sparks = mm(spark,count*48,j -> {
                    let i = Vector.get(j/48,closeHits);
                    let u = get(i,3);
                    let a = arc(j,48);
                    let path = dt -> Vec3.add(hit(i),v(Num.sin(a)*5.3*dt,dt*(rand(j+51)*9.0-4.0)-8.9*dt*dt,Num.cos(a)*5.3*dt));
                    strip(path(u),path(Float64.max(0.0,u-0.036)),0.001+(0.012+0.012*rand(j))*(1.0-ease(u*3.0)))
                });
                let grit = mm(dust,count*19,j -> {
                    let i = Vector.get(j/19,closeHits);
                    let u = get(i,3);
                    let a = arc(j,19);
                    let d = 0.39+u*(1.0+rand(j));
                    mul(pos(get(i,0)+d*Num.sin(a),u*(1.0+rand(j)*1.74)-6.3*u*u,get(i,2)+d*Num.cos(a)),uni(0.018+0.023*rand(j)))
                });
                noShadow(glints)::noShadow(bursts)::noShadow(sparks)::noShadow(grit)::groups
            }
        }

    def camera(t:Float64,focus:Vector[Float64]):Camera3d.Camera3d =
        let shot = Int32.min(27,integer(t/3.0));
        let u = t/3.0-f(shot);
        let paths = Vector#{
            (v(-44.0,43.0,-95.0),v(-12.0,14.0,-64.0),v(0.0,1.0,-35.0)),
            (v(12.0,2.3,-34.0),v(17.0,6.0,-30.0),v(15.0,1.8,-39.0)),
            (v(-18.0,15.0,4.0),v(-31.0,17.0,4.0),v(-26.0,13.0,-5.0)),
            (v(26.2,12.0,-4.1),v(31.1,11.58,-3.24),v(25.0,11.47,-1.21)),
            (v(10.0,6.5,-23.0),v(22.0,11.0,-21.0),v(19.0,2.0,-35.0)),
            (v(49.0,32.0,-57.0),v(30.0,8.0,-49.0),v(24.0,2.0,-33.0)),
            (v(6.6,8.2,-12.3),v(0.6,12.04,-6.0),v(0.0,11.12,-14.0)),
            (v(18.0,12.1,0.5),v(24.0,14.0,-4.9),v(26.0,10.9,-6.0)),
            (v(-10.0,6.0,-3.0),v(-5.8,11.0,-3.0),v(0.0,9.1,-7.0)),
            (v(15.0,11.0,-16.0),v(6.0,16.0,-24.0),v(-2.0,6.0,-1.0)),
            (v(-9.0,6.0,11.0),v(-14.0,12.0,18.0),v(1.0,6.0,-2.0)),
            (v(21.0,23.0,32.0),v(-12.0,25.0,23.0),v(0.0,3.0,4.0)),
            (v(8.0,7.0,23.0),v(27.0,12.0,23.0),v(15.0,2.0,8.0)),
            (v(-4.0,22.0,4.0),v(9.0,39.0,9.0),v(1.0,0.0,8.0)),
            (v(-11.0,1.18,-32.0),v(-13.1,1.76,-30.9),v(-17.0,1.28,-28.0)),
            (v(-31.0,11.72,-3.8),v(-27.92,12.52,-6.2),v(-24.0,11.56,-1.02)),
            (v(-32.0,6.0,20.0),v(-21.0,13.0,26.0),v(-18.0,2.0,7.0)),
            (v(27.0,12.0,11.0),v(21.0,6.0,8.0),v(5.0,2.0,18.0)),
            (v(8.0,8.0,-23.0),v(-9.0,20.0,-21.0),v(0.0,6.0,3.0)),
            (v(-8.0,6.0,33.0),v(6.0,10.0,38.0),v(-2.0,7.0,19.0)),
            (v(31.0,46.0,7.0),v(12.0,28.0,6.0),v(8.0,2.0,23.0)),
            (v(-44.0,13.0,37.0),v(-5.0,8.0,38.0),v(-17.0,1.0,19.0)),
            (v(-18.0,8.0,9.0),v(-34.0,13.0,6.0),v(-21.0,2.0,18.0)),
            (v(33.0,13.5,-8.0),v(13.0,6.5,-31.0),v(26.0,9.3,-15.0)),
            (v(34.0,6.0,37.0),v(9.0,9.0,46.0),v(20.0,1.0,25.0)),
            (v(-23.0,6.0,42.0),v(2.0,14.0,45.0),v(0.0,6.0,26.0)),
            (v(1.0,19.0,9.0),v(25.0,31.0,13.0),v(0.0,3.0,25.0)),
            (v(12.0,21.0,48.0),v(-48.0,76.0,122.0),v(3.0,4.0,6.0))};
        let age = Vector.get(3,focus);
        let (a,b,q) = if(closeShot(shot) and Vector.get(4,focus)>=0.0) {
            let angle = Vector.get(2,focus)+0.49*Num.sin(t*1.03);
            let d0 = if(shot==5 or shot==19 or shot==14) 5.4+2.1*u else 2.94+0.32*Num.cos(t*1.23);
            let x = Vector.get(0,focus);
            let z = Vector.get(1,focus);
            let h = if(d0>4.0) 4.41+u*2.7 else 1.62+0.47*Num.sin(t*1.46);
            let eye = v(x+d0*Num.cos(angle),h,z-d0*Num.sin(angle));
            (eye,eye,v(x,1.16,z))
        } else Vector.get(shot,paths);
        let shake = if(closeShot(shot)) 0.071*(1.0-ease(Float64.abs(age)*6.3)) else 0.31*(1.0-sat(Float64.abs(t-26.4)*1.5))+0.07*(1.0-sat(Float64.abs(t-hitTime(wave(t),7))*2.0));
        let p = Vec3.add(a,Vec3.mul(Vec3.sub(b,a),u));
        let d = Vec3.sub(q,p);
        let pitch = Num.atan2(0.0-d#y,Num.sqrt(d#x*d#x+d#z*d#z));
        {far = 380.0,roll = 0.059*Num.sin(t*0.92)+shake*0.11*Num.sin(t*43.0) |
          Camera3d.camera(Vec3.add(p,v(shake*Num.cos(t*55.0),shake*Num.sin(t*64.0),0.0)),Num.atan2(d#x,d#z),pitch,if(shot==8) 1.12 else 0.949)}
    def world(asset:ElementalVolume.Scene,targets:Vector[Vec3.Vec3]): (Float64,Bool,Vector[Float64],Vector[Vec3.Vec3],Camera3d.Camera3d,Vector[Float64],Vector[Float64]) -> Scene3d.Scene3dCmd =
        let clothTex = weathered(true);
        let plate = weathered(false);
        let mail = surface(plate,0.32,0.49);
        let land = terrain();
        let attackers = army(red(),0,mail);
        let guards = army(sea(),1,mail);
        let giants = beasts(surface(plate,0.13,0.56));
        let wall = breach();
        let knights = melee(mail);
        let volley = archers();
        let effects = magic();
        let casters = mm(Mesh3d.withBoxUvs(1.0,build(mage())),96,i -> pos(mageX(i),10.0,0.41)) |> MultiMesh3d.withMaterial(surface(clothTex,0.1,0.73));
        let horizon = Color.rgb8(255,176,101);
        let sky = Scene3d.gradientSky(Color.rgb8(17,38,81),horizon,slate()) |>
            Scene3d.withSkyCurve(0.46) |> Scene3d.withSkySun({angularDiameter = 7.7, glow = 1.75, glowSpread = 15.0 | Scene3d.skySun(v(-0.47,-0.27,-1.0))});
        let key = { intensity = 2.03, color = Color.rgb8(255,215,165),
                    shadow = Some({ distance = 100.0, mapSize = 2048, bias = 0.035 | Scene3d.directionalShadow() }) |
                    Scene3d.directionalLight(v(-0.56,-0.73,0.42)) };
        (t,on,rows,loc,cam,data,focus) -> {
            let base = Scene3d.scene(cam,Vec2.v2(1920.0,1080.0));
            let env = {ambient = Color.rgb8(143,158,194),hemisphere = 0.25,
                    fog = Some({color = Color.rgb8(170,148,153), near = if(closeShot(integer(t/3.0))) 2.8 else 34.0+cam#eye#y, far = if(closeShot(integer(t/3.0))) 32.0 else 317.0+cam#eye#y}) | base#environment};
            let all = MultiMesh3d.collect(List#{
                () -> casters :: volley(t),
                () -> knights(t,on,data) ::: land ::: wall(t),
                () -> guards(t,rows),
                () -> attackers(t,rows),
                () -> giants(t,loc) });
            {textures = List#{plate,clothTex},multiMeshes = if(on) List.append(all,effects(t,targets)) else all,
             camera = cam, environment = env, directionalLight = Some(key), sky = Some(sky), time = t,
             rayVolumes = if(on) volumes(asset,t,targets) else Nil, volumeDivisor = 3, pointLights = if(not on) Nil else if(Float64.abs(Vector.get(3,focus))<0.135)
                { intensity = 3.2*(1.0-ease(Float64.abs(Vector.get(3,focus))*7.5)), color = Color.rgb8(255,154,70) |
                Scene3d.pointLight(v(Vector.get(0,focus),1.79,Vector.get(1,focus)),3.1)} :: List.take(7,lights(t,targets))
                else lights(t,targets) | base}
        }

    def writePixels(channel:FileChannel,b:ByteBuffer):Unit \ IO =
        if(b.hasRemaining()) { discard channel.write(b); writePixels(channel,b) } else ()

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
                let times = if(mode==0) List.range(0,28) |> List.map(i -> i*90+22)
                    else List.range(0,2520);
                let runs = List#{true};
                List.forEach(on -> {
                    let sim = new Crowd();
                    let wallStart = System.nanoTime();
                    let update = frame -> {
                        let t = f(frame)/30.0;
                        let tick = sim.advanceTimed(frame);
                        let focus = unsafe { Read[Global] } as IO { Array.toVector(sim.focus()) };
                        let cam = camera(t,focus);
                        let dir = Camera3d.forward(cam);
                        let up = Camera3d.up(cam);
                        let rows = unsafe { Read[Global] } as IO { Array.toVector(sim.pose(cam#eye#x,cam#eye#y,cam#eye#z,dir#x,dir#y,dir#z,up#x,up#y,up#z,Num.sin(cam#fovY*0.5)/Num.cos(cam#fovY*0.5),16.0/9.0)) };
                        let detail = unsafe { Read[Global] } as IO { Array.toVector(sim.detail(cam#eye#x,cam#eye#y,cam#eye#z)) };
                        let hits = sim.melee();
                        let launches = sim.thrown();
                        let air = sim.airborne();
                        let spells = sim.blast();
                        let giants = sim.trampled();
                        let charges = sim.charged();
                        let pairs = sim.engagements();
                        (focus,cam,rows,detail,tick,hits,launches,air,spells,giants,charges,pairs)
                    };
                    let assemble = (frame,snapshot) -> {
                        let packed = System.nanoTime();
                        let (focus,cam,rows,detail,tick,hits,launches,air,spells,giants,charges,pairs) = snapshot;
                        let t = f(frame)/30.0;
                        let loc = List.range(0,9) |> List.map(j -> v(Crowd.giantX(j,t),0.0,Crowd.giantZ(j,t))) |> List.toVector;
                        let scene = make(t,on,rows,loc,cam,detail,focus);
                        let assembled = Crowd.afterScene(List.length(scene#multiMeshes));
                        (scene,focus,tick,hits,launches,air,spells,giants,charges,pairs,assembled-packed)
                    };
                    let draw = (frame,start,ready) -> {
                        let (scene,focus,tick,hits,launches,air,spells,giants,charges,pairs,assembly) = ready;
                        let t = f(frame)/30.0;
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
                        println("ROW ${on} ${t} ${elapsed} ${d#submitNs} ${gpuNs} ${c#instances} ${c#drawCalls} ${c#meshUploads} ${List.length(scene#rayVolumes)} ${tick} ${hits} ${launches} ${air} ${spells} ${giants} ${charges} ${assembly} ${pairs} ${Vector.get(3,focus)} ${Vector.get(4,focus)}");
                        if(mode>=3 or (mode==1 and rem(frame,90)!=22)) () else {
                            WebGpuPaint.readFrame(p,pixels);
                            discard pixels.clear();
                            writePixels(channel,pixels)
                        }
                    };
                    if(mode==4) LwjglLayer.handleTasks(() -> {
                        let start = System.nanoTime();
                        let first = update(0);
                        let (last,beginLast) = List.foldLeft((state,i) -> {
                            let (snapshot,begin) = state;
                            let (next,_,_) = App.Internal.Runner.overlapFrame(() -> update(i+1),
                                () -> draw(i,begin,assemble(i,snapshot)));
                            (next,System.nanoTime())
                        }, (first,start), List.range(0,2519));
                        draw(2519,beginLast,assemble(2519,last))
                    }) else LwjglLayer.Internal.renderFrames(times, i -> mode==0 or (mode==1 and rem(i,90)==22), update, assemble, draw);
                    if(mode>=3) {
                        WebGpuPaint.readFrame(p,pixels);
                        println("WALL ${System.nanoTime()-wallStart}")
                    } else ()
                },runs);
                file.close();
                WebGpuPaint.release(p);
                println("ERRORS ${gpu.errorCount()}");
                gpu.destroy()
        }

    pub def preview(): Unit \ IO = runScene(0)
    pub def measure(): Unit \ IO = runScene(1)
    pub def film(): Unit \ IO = runScene(2)
    pub def throughput(): Unit \ IO = runScene(3)
    pub def singleStep(): Unit \ IO = runScene(4)

}
