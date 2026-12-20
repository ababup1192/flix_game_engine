/// A headless gallery. Each shot shares the same mesh, light, clock and grid.
mod SceneRender {
    use fge::{App, Camera3d, Color, HeadlessLoad, Mat4, Mesh3d, Mesh3dShapes, Num, PostStack, Render, Scene3d, ShotOut, Vec2, Vec3, Water3d}
    use Plugin.WaterKit

    type alias Shot = { name = String, style = Water3d.Style, height = Float64, pitch = Float64 }
    type alias Frame = { frame = Scene3d.Scene3dCmd, plan = Render.PassPlan,
                         stack = PostStack.Stack, params = PostStack.PostParams }

    def shots(): List[Shot] =
        let above = (name,style) -> { name = name, style = style, height = 1.68, pitch = 0.56 };
        List#{
            above("main", Water3d.Style.Photoreal),
            above("cinematic", Water3d.Style.Cinematic),
            above("stylized", Water3d.Style.Stylized),
            above("toon", Water3d.Style.Toon),
            above("pixel", Water3d.Style.Pixel),
            above("lowpoly", Water3d.Style.LowPoly),
            above("fantasy", Water3d.Style.Fantasy),
            above("lava", Water3d.Style.Lava),
            above("mist", Water3d.Style.Mist),
            above("low", Water3d.Style.Photoreal),
            above("medium", Water3d.Style.Photoreal),
            above("longseek", Water3d.Style.Photoreal),
            above("wake", Water3d.Style.Photoreal),
            { name = "line", style = Water3d.Style.Photoreal, height = 0.0, pitch = 0.015 },
            { name = "underwater", style = Water3d.Style.Photoreal, height = -0.44, pitch = -0.065 }
        }

    // Match the bed in tools/river/examples/stream.cjs without host-specific math.
    def bed(x: Float64, z: Float64): Float64 =
        let side = x - 0.28*Num.sin(z);
        let d = z + 0.8 + 0.27*Num.cos(3.0*x);
        let q = 1.0 / (1.0 + d*d/256.0);
        let square = a -> a*a;
        let shoal = List.foldLeft((v,_) -> square(v),q,List.range(0,8));
        Float64.max(Float64.max(side,0.0-side) - 3.1, -1.02 + 0.76*shoal)

    def ground(): List[Mesh3d.Polygon] =
        let point = (i,j) -> {
            let x = Int32.toFloat64(i)*0.25;
            let z = Int32.toFloat64(j)*0.25;
            Vec3.v3(x,bed(x,z),z)
        };
        List.range(-24,24) |> List.flatMap(j ->
            List.range(-20,20) |> List.map(i -> {
                let p = point(i,j);
                let base = if (p#y > -0.07) (0.23,0.29,0.14) else (0.46,0.41,0.31);
                let tint = Shapes.color(base,0.87+0.18*Shapes.jitter(i+20,j+24));
                Shapes.facing(Vec3.v3(0.0,1.0,0.0),List#{p,point(i,j+1),point(i+1,j+1),point(i+1,j)},tint)
            }))

    /// A bank of irregular basalt columns makes reflections and wave height readable.
    def rocks(): List[Mesh3d.Polygon] =
        let stone = (p: Vec3.Vec3,r,top) -> {
            let a = Shapes.color((0.28,0.30,0.32),0.78+0.19*top);
            let b = Shapes.color((0.49,0.51,0.39),0.92+0.05*top);
            let prism = (y,r0,r1,h,color) -> Mesh3dShapes.cylinder(r0,r1,h,7,color)
                |> Mesh3dShapes.transformed(Mat4.translate(Vec3.v3(p#x,y,p#z)));
            let height = top-p#y;
            List.append(prism(p#y+0.5*height,r*1.07,r,height,a),
                        prism(top+0.11*r,r,0.81*r,0.22*r,b))
        };
        let banks = List.range(0,56) |> List.flatMap(i -> {
            let side = if (i < 28) 1.0 else -1.0;
            let z = 0.49*Int32.toFloat64(Int32.modulo(i,28))-6.1;
            let x = side*(3.47+0.13*Num.cos(z*3.2))+0.28*Num.sin(z);
            stone(Vec3.v3(x,-0.8,z),0.54+0.26*Shapes.jitter(1,i),0.42+1.7*Shapes.jitter(7,i))
        });
        let cliff = List.range(0,21) |> List.flatMap(i -> {
            let x = Int32.toFloat64(i)*0.51-5.1;
            stone(Vec3.v3(x,-1.18,-6.38),0.71,0.36+2.32*Shapes.jitter(5,i))
        });
        let gravel = List.range(0,380) |> List.flatMap(i -> {
            let t = Int32.toFloat64(i);
            let x = 2.81*Num.sin(t*1.23);
            let z = 5.7*Num.cos(t*0.89);
            let y = bed(x,z);
            stone(Vec3.v3(x,y-0.16,z),0.05+0.09*Shapes.jitter(8,i),y+0.06*Shapes.jitter(2,i))
        });
        List.flatMap(p -> p,List#{banks,cliff,gravel,
            stone(Vec3.v3(-1.30,-1.08,-0.15),0.60,0.37),
            stone(Vec3.v3(1.20,-1.08,0.65),0.72,0.53),
            stone(Vec3.v3(0.28,-1.08,-3.25),0.35,0.24)})

    def movie(): Bool = false

    def scene(terrain: Scene3d.Instance3d, shot: Shot): Scene3d.Scene3dCmd =
        let eye = Vec3.v3(0.06,shot#height,if (movie()) 3.0+0.4*(shot#height-1.1) else 3.64);
        let camera = {near=0.11,far=24.0 | Camera3d.camera(eye,Num.pi(),shot#pitch,1.0)};
        let light = {color=Color.rgb(1.0,0.93,0.78),intensity=3.3,
            shadow=Some({mapSize=1024,distance=17.0 | Scene3d.directionalShadow()})
            | Scene3d.directionalLight(Vec3.v3(-0.17,-1.0,0.92))};
        let sky = Scene3d.gradientSky(Color.rgb(0.26,0.48,0.75),Color.rgb(0.89,0.93,0.97),Color.rgb(0.52,0.67,0.75));
        {instances=terrain :: Nil,time=1.85,directionalLight=Some(light),sky=Some(sky),
            environment={ambient=Color.rgb(0.33,0.39,0.48),hemisphere=0.33,toonSteps=0,fog=None,background=None}
            | Scene3d.scene(camera,Vec2.v2(World.width(),World.height()))}

    def frames(): List[(String, Frame)] \ Fs.FileRead + IO =
        let assets = match HeadlessLoad.handle(() -> WaterKit.load("assets/water", WaterKit.defaults())) {
            case Ok(data) => data
            case Err(reason) => bug!(reason)
        };
        let terrain = Scene3d.meshInstance(Mesh3d.fromPolygons(List.append(ground(),rocks())),Mat4.identity());
        let base = PostStack.preset(PostStack.Preset.SunnyCity);
        (if (movie()) List.take(9,shots()) else shots()) |> List.flatMap(shot -> {
            let quality = match shot#name {
                case "low" => Water3d.Quality.Low
                case "medium" => Water3d.Quality.Medium
                case _ => Water3d.Quality.High
            };
            let init = match WaterKit.build(assets, {style=shot#style,quality=quality | Water3d.profile()}) {
                case Ok(water) => water
                case Err(reason) => bug!(reason)
            };
            let layer = if (shot#name == "wake") match WaterKit.withSources(List#{{center=Vec2.v2(0.0,1.0),radius=0.66,strength=2.0}},init) {
                case Ok(l) => l
                case Err(reason) => bug!(reason)
            } else init;
            let count = if (not movie()) 1 else if (shot#style == Water3d.Style.Photoreal) 216 else 96;
            List.range(0,count) |> List.map(i -> {
                let t = Int32.toFloat64(i)/24.0;
                let u = Num.clamp(0.0,1.0,t/4.0);
                let phase = u*u*(3.0-2.0*u);
                let v = Num.clamp(0.0,1.0,(t-4.0)/4.0);
                let dive = v*v*(3.0-2.0*v);
                let pose = if (movie()) {height=1.96-0.84*phase-1.62*dive,pitch=0.68-0.23*phase-0.54*dive | shot} else shot;
                let time = if (shot#name == "longseek") 125.0 else 1.85+t;
                let world = {time=time | scene(terrain,pose)};
                let result = WaterKit.frame(layer,world);
                let title = if (movie()) shot#name+"-"+Int32.toString(i) else shot#name;
                (title,{frame=result#frame,plan=result#plan,stack=WaterKit.post(layer,world,base),params=WaterKit.params(layer,world)})
            })
        })

    def load(): App.App[Frame, {}] \ Fs.FileRead + IO =
        let gallery = frames();
        let initial = match gallery {
            case (_,first) :: _ => first
            case Nil => bug!("No water styles")
        };
        let starts = List.map(pair -> {
            let (name,frame) = pair;
            {name=name,doc=name,args=Map.empty(),build=(_,_) -> Ok(frame)}
        },gallery);
        App.make(initial)
            |> App.withView((_,w) -> Render.scene3d(Vec2.zero(),w#frame) :: Nil)
            |> App.withPassPlan(w -> w#plan)
            |> App.withPostStackParams(w -> w#stack,w -> w#params)
            |> App.withShots(starts)

    def spec(): ShotOut.Spec[Frame] =
        {loadApp=load,scale=if (movie()) 3 else 2,cfg=c -> c}

    pub def one(): Unit \ IO = ShotOut.oneMain(spec())
    pub def all(): Unit \ IO = ShotOut.allMain(spec())
    pub def allShots(): List[String] \ IO = ShotOut.writeAll(spec())

    pub def shaderScenes(): List[Scene3d.Scene3dCmd] \ IO =
        let gallery = run { frames() } with Fs.FileRead.runWithIO;
        List.map(pair -> (snd(pair))#frame,gallery)
}
