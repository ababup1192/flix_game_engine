mod VfxRoom {
    use fge::{Camera3d, Color, HeadlessRender, Mat4, Mesh3d, Num, Render, Scene3d, ShaderDoc, Vec2, Vec3}

    def v(x: Float64, y: Float64, z: Float64): Vec3.Vec3 = Vec3.v3(x,y,z)
    def n(i: Int32): Float64 = Int32.toFloat64(i)
    def col(r: Int32, g: Int32, b: Int32): Color = Color.rgb8(r,g,b)
    def face(c: Color, ps: List[Vec3.Vec3]): List[Mesh3d.Polygon] =
        {color = c, points = ps}  ::  {color = c, points = List.reverse(ps)}  ::  Nil

    /// Parallel floor seams and three walls make distance visible on a white set.
    pub def room(): List[Mesh3d.Polygon] =
        let tile = i -> {
            let x = n(i) - 6.0;
            face(col(220,225,230), v(x,0.003,-4.0) :: v(x+0.009,0.003,-4.0) :: v(x+0.009,0.003,7.0) :: v(x,0.003,7.0) :: Nil)
        };
        let seam = i -> {
            let z = n(i) - 4.0;
            face(col(220,225,230), v(-6.0,0.004,z) :: v(6.0,0.004,z) :: v(6.0,0.004,z+0.009) :: v(-6.0,0.004,z+0.009) :: Nil)
        };
        List.flatten(
            face(col(244,246,248), v(-6.0,0.0,-5.0) :: v(6.0,0.0,-5.0) :: v(6.0,0.0,7.0) :: v(-6.0,0.0,7.0) :: Nil)  ::
            face(col(235,239,243), v(-6.0,0.0,5.0) :: v(6.0,0.0,5.0) :: v(6.0,8.0,5.0) :: v(-6.0,8.0,5.0) :: Nil)  ::
            face(col(219,226,234), v(-5.0,0.0,-5.0) :: v(-5.0,0.0,5.0) :: v(-5.0,8.0,5.0) :: v(-5.0,8.0,-5.0) :: Nil)  ::
            face(col(224,232,239), v(5.0,0.0,-5.0) :: v(5.0,0.0,5.0) :: v(5.0,8.0,5.0) :: v(5.0,8.0,-5.0) :: Nil)  ::
            List.flatMap(tile, List.range(0,13))  ::  List.flatMap(seam,List.range(0,12))  ::  Nil)

    /// A tapered strip between two world-space points.
    pub def streak(c: Color, a: Vec3.Vec3, b: Vec3.Vec3, width: Float64): List[Mesh3d.Polygon] =
        let d = Vec3.sub(b,a);
        let side = Vec3.mul(Vec3.normalized(v(0.0-d#y,d#x,0.0)),width);
        let mid = Vec3.add(a,Vec3.mul(d,0.67));
        face(c,a :: Vec3.add(mid,side) :: b :: Vec3.sub(mid,side) :: Nil)

    pub def spark(t: Float64, i: Int32): List[Mesh3d.Polygon] =
        let angle = n(i)*2.39996;
        let speed = 1.6 + (1.0 + Num.sin(n(i)*91.7))*1.7;
        let point = u -> v(Num.cos(angle)*speed*u, 0.22+(2.0+2.6*(1.0+Num.sin(n(i)*47.1)))*u-5.5*u*u, Num.sin(angle)*speed*u);
        let end = point(t);
        if (end#y < 0.04) Nil else
            streak(if ((i - (i / 3) * 3) == 0) col(255,169,12) else col(226,69,9), point(Float64.max(0.0,t-0.085)), end, 0.018)

    def ring(t: Float64, i: Int32): List[Mesh3d.Polygon] =
        let layer = i / 96;
        let angle = n((i - (i / 96) * 96))*0.06544985;
        let radius = 0.08 + t*(2.8-n(layer)*0.48);
        let point = (a,r) -> v(Num.cos(a)*r,0.035+0.08*n(layer),Num.sin(a)*r);
        let thick = (0.09-n(layer)*0.018)/(1.0+t);
        if (layer == 2 and (i - (i / 8) * 8) > 4) Nil else
            face(if (layer == 1) col(17,159,164) else col(15,82,136),
                point(angle,radius) :: point(angle+0.066,radius) :: point(angle+0.066,radius+thick) :: point(angle,radius+thick) :: Nil)

    def slash(t: Float64, i: Int32): List[Mesh3d.Polygon] =
        let band = i / 42;
        let u = n((i - (i / 42) * 42))/42.0;
        let angle = 5.9*t - 2.15 - 2.7*(1.0-u);
        let pos = (a,r) -> v(r*Num.cos(a),1.62+r*Num.sin(a)*0.63,r*Num.sin(a)*0.68);
        let r = 1.0 + 0.24*n(band);
        let w = (0.015+0.21*u)*(0.45+0.55*Num.sin(t*2.8));
        face(if (band == 2) col(122,45,197) else if (band == 1) col(215,45,139) else col(243,127,155),
            pos(angle,r) :: pos(angle+0.066,r) :: pos(angle+0.066,r+w) :: pos(angle,r+w) :: Nil)

    def bolt(t: Float64, i: Int32): List[Mesh3d.Polygon] =
        let branch = i / 12;
        let k = (i - (i / 12) * 12);
        let phase = Float64.floor(t*9.0);
        let point = j -> {
            let u = n(j)/12.0;
            let root = n(branch)*0.49;
            let jitter = Num.sin(u*3.14159)*Num.sin(n(j)*42.7+phase*3.7)*0.24;
            v(-1.1+root+u*(if (branch == 0) 2.5 else 0.85)+jitter,
              3.0-root*0.96-u*(if (branch == 0) 2.82 else 0.55)+jitter,0.7*Num.sin(u*3.1+root))
        };
        let a = point(k);
        let b = point(k+1);
        let w = if (branch == 0) 0.064 else 0.029;
        let offset = v(w,0.0,0.0);
        face(col(93,56,210),Vec3.sub(a,offset) :: Vec3.add(a,offset) :: Vec3.add(b,offset) :: Vec3.sub(b,offset) :: Nil)

    def rain(t: Float64, i: Int32): List[Mesh3d.Polygon] =
        let frac = x -> x-Float64.floor(x);
        let y = 3.8*(1.0-frac(t*1.4+n(i)*0.618));
        let x = 6.2*(frac(n(i)*0.75487)-0.5)+y*0.23;
        let z = 4.8*(frac(n(i)*0.56984)-0.5);
        streak(col(49,131,163), v(x,y,z), v(x+0.06,y+0.27,z),0.014)

    /// Faceted rising lobes taper with age; warm nested layers form the flame core.
    def plume(t: Float64, i: Int32, smoke: Bool): List[Mesh3d.Polygon] =
        let age = t*0.79+n(i)*0.618;
        let u = age-Float64.floor(age);
        let angle = n(i)*2.4+u*2.0;
        let spread = if (smoke) 0.13+0.32*u else 0.39*(1.0-u);
        let x = spread*Num.cos(angle)+u*u*(if (smoke) 0.88 else 0.21);
        let y = 0.15+u*(if (smoke) 2.72 else 2.32);
        let z = spread*Num.sin(angle);
        let r = if (smoke) (0.12+0.31*u)*(1.0-u*u*u) else 0.33*(1.0-u);
        let color = if (smoke) Color.mix(col(61,78,100),col(205,214,225),u) else Color.mix(col(255,187,20),col(213,41,4),u);
        List.flatMap(j -> {
            let a = n(j)*1.047198;
            let edge = k -> v(x+r*Num.cos(k),y,z+r*Num.sin(k));
            let top = v(x+0.07*r,y+r*(if (smoke) 1.0 else 2.7),z);
            List.append(face(color,edge(a) :: edge(a+1.047198) :: top :: Nil),
                face(Color.darken(color,0.12),edge(a) :: edge(a+1.047198) :: v(x,y-r*0.6,z) :: Nil))
        }, List.range(0,6))

    /// One UV quad shared by all procedural smoke and flame layers.
    pub def quad(): Mesh3d.Mesh3d =
        let uv = (x,y) -> {x=x,y=y};
        let polygon = {color=col(255,255,255),
            points=v(-1.0,-1.0,0.0) :: v(1.0,-1.0,0.0) :: v(1.0,1.0,0.0) :: v(-1.0,1.0,0.0) :: Nil,
            uvs=uv(0.0,0.0) :: uv(1.0,0.0) :: uv(1.0,1.0) :: uv(0.0,1.0) :: Nil};
        match Mesh3d.fromTexturedPolygons(polygon :: Nil) {
            case Ok(mesh) => mesh
            case Err(why) => bug!(why)
        }

    def cloudLayer(mesh: Mesh3d.Mesh3d, t: Float64, smoke: Bool, i: Int32): Scene3d.Instance3d =
        let age = t*0.56+n(i)*0.618;
        let u = age-Float64.floor(age);
        let a = n(i)*2.4+u*1.8;
        let drift = if (smoke) 0.24+0.18*u else 0.22*(1.0-u);
        let pos = v(drift*Num.cos(a)+u*u*(if (smoke) 0.83 else 0.2),0.22+2.45*u,drift*Num.sin(a));
        let r = if (smoke) 0.38+0.76*u else 0.18+0.56*(1.0-u);
        let noise = ShaderDoc.Field.Shift({ dx=ShaderDoc.Field.Const(n(i)*0.37), dy=ShaderDoc.Field.Const(0.0-t*0.38),
            of=ShaderDoc.Field.Fbm({octaves=3,scale=4.8,seed=17}) });
        let mask = ShaderDoc.Field.Disk({cx=0.5,cy=0.5,radius=0.08,feather=0.39});
        let density = ShaderDoc.Field.Bin({op=ShaderDoc.BinOp.Mul,a=noise,b=mask});
        let alpha = ShaderDoc.Field.Bin({op=ShaderDoc.BinOp.Mul,
            a=ShaderDoc.Field.Smoothstep({lo=0.08,hi=0.66,of=density}),b=ShaderDoc.Field.Const(0.85*(1.0-u*u))});
        let shade = ShaderDoc.Shade.Ramp({lo=if (smoke) col(71,84,101) else col(219,47,5),
            hi=if (smoke) col(177,185,191) else col(255,225,82),field=density});
        let mat = Scene3d.material({name="plume",cycleRate=0.0,bindings=Nil,out=ShaderDoc.Out.Fill({shade=shade,alpha=alpha})})
            |> Scene3d.withAlphaBlend(true) |> Scene3d.withDoubleSided(true);
        Scene3d.meshInstance(mesh,Mat4.trs(pos,v(0.0,0.0,0.16*Num.sin(a)),v(r,r*(if (smoke) 1.0 else 1.7),1.0)))
            |> Scene3d.withMaterial(mat)

    pub def write(): Unit \ IO =
        let cfg = { fontTtf = "assets/Xolonium-Regular.ttf", scale = 1, outDir = "debug/vfx", frameW = 640, frameH = 360 | HeadlessRender.defaults() };
        let makeInstance = polys -> Scene3d.meshInstance(Mesh3d.fromPolygons(polys), Mat4.identity());
        let shell = makeInstance(room());
        let card = quad();
        foreach (frame <- List.range(0,432)) {
            let shot = frame / 48;
            let t = n((frame - (frame / 48) * 48))/24.0;
            let fx = match shot {
                case 0 => List.flatMap(spark(t - Float64.floor(t/1.25)*1.25), List.range(0,70))
                case 1 => List.flatMap(ring(t - Float64.floor(t/1.1)*1.1), List.range(0,288))
                case 2 => List.flatMap(slash(t - Float64.floor(t)), List.range(0,126))
                case 3 => List.flatMap(bolt(t), List.range(0,36))
                case 4 => List.flatMap(rain(t), List.range(0,160))
                case _ => List.flatMap(i -> plume(t,i,shot == 5), List.range(0,43))
            };
            let yaw = 0.10*Num.sin(t*1.5);
            let camera = Camera3d.camera(v(-6.3*Num.sin(yaw),2.9,-6.3*Num.cos(yaw)),yaw,0.245,0.70);
            let base = Scene3d.scene(camera,cfg#design);
            let env = { ambient = col(255,255,255), hemisphere = 0.0, background = Some(col(236,240,245)) | base#environment };
            let active = if (shot < 7) makeInstance(fx) :: Nil else List.map(cloudLayer(card,t,shot == 7),List.range(0,18));
            let scene = {instances = shell :: active, environment = env | base};
            HeadlessRender.renderPngSoft(cfg,Render.softSceneOf(_ -> None,Render.scene3d(Vec2.zero(),scene) :: Nil),Int32.toString(frame))
        }
}
