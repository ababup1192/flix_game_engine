mod ElementalFields {
    use fge::{Color, Mat4, Mesh3d, Num, Scene3d, Vec3, Vfx3d, Vfx3dDoc}

    pub type alias Scene = { tag = String, player = Vfx3d.Player, source = String, core = Mesh3d.Mesh3d }

    def spherePoint(i: Int32, j: Int32): Vec3.Vec3 =
        let theta = Num.pi()*Int32.toFloat64(i)/20.0;
        let phi = (0.0-Num.tau())*Int32.toFloat64(j)/36.0;
        Vec3.v3(Num.sin(theta)*Num.cos(phi),Num.cos(theta),Num.sin(theta)*Num.sin(phi))

    def sphere(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons(List.flatMap(i -> List.map(j ->
            {points = spherePoint(i,j) :: spherePoint(i,j+1) :: spherePoint(i+1,j+1) :: spherePoint(i+1,j) :: Nil,
             color = Color.rgb8(4,2,8)},List.range(0,36)),List.range(0,20)))

    def gem(): Mesh3d.Mesh3d =
        let point = j -> Vec3.v3(Num.cos(Num.tau()*Int32.toFloat64(j)/4.0),0.0,
                                 Num.sin(Num.tau()*Int32.toFloat64(j)/4.0));
        Mesh3d.fromPolygons(List.flatMap(j -> {
            let light = if (j == 0 or j == 3) Color.rgb8(255,239,180) else Color.rgb8(211,154,78);
            { points = Vec3.v3(0.0,1.0,0.0) :: point(j) :: point(j+1) :: Nil, color = light } ::
            { points = Vec3.v3(0.0,-1.0,0.0) :: point(j+1) :: point(j) :: Nil, color = Color.rgb8(249,197,113) } :: Nil
        },List.range(0,4)))

    pub def load(tag: String, floor: Scene3d.Instance3d): Result[String,Scene] \ Fs.FileRead =
        let prefix = "assets/vfx/elemental-";
        forM (
            text <- Fs.FileRead.read(prefix + tag + ".vfx.json") |> Result.mapErr(e -> "${e}");
            spec <- Vfx3dDoc.parse(text);
            _ <- Vfx3d.validateWebGpuVolumes(spec,Set.singleton("elemental-" + tag));
            common <- Fs.FileRead.read(prefix + "field-common.wgsl") |> Result.mapErr(e -> "${e}");
            shader <- Fs.FileRead.read(prefix + tag + ".wgsl") |> Result.mapErr(e -> "${e}")
        ) yield {
            let player = Vfx3d.prepare(spec,{id = tag, position = Vec3.zero(), rotation = Vec3.zero(), seed = 73},floor :: Nil);
            { tag = tag, player = player, source = common + "\n" + shader, core = if (tag == "dark") sphere() else gem() }
        }

    def ease(lo: Float64, hi: Float64, t: Float64): Float64 =
        let x = Num.clamp01((t-lo)/(hi-lo));
        x*x*(3.0-2.0*x)

    def bell(center: Float64, width: Float64, t: Float64): Float64 =
        let d = (t-center)/width;
        Float64.exp(0.0-d*d)

    type alias Pose = {reach = Float64, front = Float64, lift = Float64, fade = Float64, turn = Float64}

    def key(tag: String, t: Float64): Pose =
        let (onset,cool,rate) = match tag {
            case "wind" => (0.134,0.58,1.14)
            case "dark" => (0.194,0.71,0.84)
            case _ => (0.174,0.69,0.81)
        };
        let spiral = tag != "light";
        let end = onset+(if (spiral) 0.39 else 0.10);
        let front = ease(onset-0.035,0.82,t);
        {reach = 0.07+0.93*ease(onset,end,t)+0.13*bell(end,if (spiral) 0.14 else 0.061,t)+0.075*bell(end+0.19,0.071,t),
         front = front, lift = ease(onset+0.015,end+0.115,t), fade = ease(onset-0.07,onset+0.055,t)*(1.0-ease(cool,0.975,t)),
         turn = rate*(2.1*t+3.0*front)*(if (spiral) 1.18 else 0.37)}

    def poseAt(tag: String, seconds: Float64): Pose =
        let t = 32.0*Num.clamp01(seconds/3.6);
        let i = Float64.floor(t);
        let a = key(tag,i/32.0);
        let b = key(tag,(i+1.0)/32.0);
        let mix = (x,y) -> x+(t-i)*(y-x);
        {reach = mix(a#reach,b#reach),front = mix(a#front,b#front),lift = mix(a#lift,b#lift),
         fade = mix(a#fade,b#fade),turn = mix(a#turn,b#turn)}

    def coreOf(asset: Scene, pose: Pose, t: Float64): Scene3d.Instance3d =
        let dark = asset#tag == "dark";
        let k = pose#reach*ease(0.0,0.22,pose#fade);
        let r = if (dark) (0.23+0.14*pose#lift)*k else 0.27*k;
        let size = if (dark) Vec3.v3(1.02*r,1.13*r,1.02*r) else Vec3.v3(1.03*r,1.03*r/0.65,1.03*r);
        let h = if (dark) 1.13*(0.65+0.12*pose#lift+0.1*Num.sin(t*1.4)) else 1.03*(0.52+0.32*pose#lift);
        let model = Mat4.mul(Mat4.translate(Vec3.v3(0.0,h,0.0)),Mat4.mul(Mat4.rotateY(pose#turn),Mat4.scale(size)));
        Scene3d.meshInstance(asset#core,model)

    pub def apply(asset: Scene, t: Float64, scene: Scene3d.Scene3dCmd, steps: Int32): Scene3d.Scene3dCmd =
        let p = poseAt(asset#tag,t);
        let material = {source = asset#source, steps = steps, parameters = Vector#{p#reach,p#front,p#lift,p#fade,p#turn,0.0,0.0,0.0}};
        let base = if (asset#tag == "wind" or p#fade <= 0.007 or t < 0.0 or t >= 3.6) scene
                   else {instances = coreOf(asset,p,t) :: scene#instances | scene};
        Vfx3d.applyToWithWebGpuVolumes(Vfx3d.sampleAt(asset#player,t,None),base,Map.singleton("elemental-"+asset#tag,material))
}
