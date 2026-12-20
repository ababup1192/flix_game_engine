/// 水面の格子と描画パスをまとめる。モデル・カメラ・入力の管理はゲームが行う。
pub mod Plugin.WaterKit {
    use fge::{DocJson, FlowAtlas, LoadProgress, Mat4, Num, PostStack, Render, River3d, Scene3d, Texture3d, Vec2, Vec3, Water3d}
    use fge::Water3d.{Planar, Surface, Underwater}
    use Plugin.WaterSurface

    pub type alias Config = {origin=Vec2.Vec2,size=Vec2.Vec2,hz=Int32,level=(Float64,Float64) -> Float64,
        columns=Int32,rows=Int32,wakeSlots=Int32}
    pub type alias Assets = {config=Config,channel=Texture3d.Texture3d,spectrum=Texture3d.Texture3d,step=String,resolve=String}
    pub type alias Layer = {config=Config,profile=Water3d.Profile,atlas=FlowAtlas.Atlas,settings=Water3d.Settings,
        tex=Texture3d.Texture3d,spectrum=Texture3d.Texture3d,material=Scene3d.Material3d,
        panels=List[Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd]}
    pub type alias Frame = {frame=Scene3d.Scene3dCmd,plan=Render.PassPlan}

    pub def defaults(): Config =
        {origin=Vec2.v2(-4.0,-6.0),size=Vec2.v2(8.0,12.0),hz=90,level=(_,_) -> 0.0,columns=2,rows=3,wakeSlots=15}

    def image(path: String): Result[String,Texture3d.Texture3d] \ Fs.FileRead + IO + LoadProgress =
        match Fs.FileRead.readBytes(path) {
            case Ok(bytes) => Texture3d.decodeUsing(LoadProgress.imageDecoder(),bytes)
            case Err(_) => Err(path)
        }

    def shader(path: String): Result[String,String] \ Fs.FileRead =
        match (run { Fs.ReadFile.read(path) } with Fs.ReadFile.runWithFileRead) {
            case Ok(s) => Ok(s)
            case Err(_) => Err(path)
        }

    /// 生成時の設定とゲーム側の座標・刻みがずれていたら初期化時に検出する。
    pub def matchesManifest(text: String,cfg: Config,width: Int32,height: Int32): Bool =
        let same = (a,b) -> a#x == b#x and a#y == b#y;
        let matches = top -> {
            let key = name -> DocJson.getAtKey(DocJson.PathTag.Root,name,top);
            let cells = Vec2.v2(Int32.toFloat64(width/4),Int32.toFloat64(height));
            match (key("version"),key("hz"),key("wakeSlots"),DocJson.requireVec2Pair("origin",top),
                   DocJson.requireVec2Pair("size",top),DocJson.requireVec2Pair("cells",top)) {
                case (Ok(1),Ok(hz),Ok(slots),Ok(origin),Ok(size),Ok(dims)) =>
                    hz == cfg#hz and slots == cfg#wakeSlots and same(origin,cfg#origin) and same(size,cfg#size) and same(dims,cells)
                case _ => false
            }
        };
        DocJson.decodeObject(matches,text) == Some(true)

    pub def load(path: String,config: Config): Result[String,Assets] \ Fs.FileRead + IO + LoadProgress =
        forM (
            channel <- image(path+"/channel.png");
            spectrum <- image(path+"/capillaries.png");
            manifest <- shader(path+"/manifest.json");
            _ <- if (matchesManifest(manifest,config,Texture3d.width(channel),Texture3d.height(channel))) Ok(()) else Err(path+"/manifest.json: grid configuration mismatch");
            step <- shader(path+"/step.wgsl");
            resolve <- shader(path+"/resolve.wgsl")
        ) yield {config=config,channel=channel,spectrum=spectrum,step=step,resolve=resolve}

    /// 設定変更時はロード済みの Assets から作り直せる。columns と rows はメッシュの分割数。
    pub def build(assets: Assets,p: Water3d.Profile): Result[String,Layer] =
        let cfg = assets#config;
        let low = p#quality == Water3d.Quality.Low;
        let tex = if (low) assets#channel else Texture3d.withComputeGrid(
            {hz=cfg#hz,step=assets#step,resolve=assets#resolve,a=p#speed,b=1.08,c=1.0},assets#channel);
        let atlas = {name=Texture3d.name(tex),origin=cfg#origin,size=cfg#size,tiles=4,
            columns=Texture3d.width(tex)/4,rows=Texture3d.height(tex)};
        let settings = Water3d.riverSettings(p,Texture3d.name(assets#spectrum));
        let nx = cfg#columns;
        let nz = cfg#rows;
        if (not FlowAtlas.isValid(atlas) or Texture3d.width(tex) != atlas#columns*4 or cfg#hz <= 0 or cfg#hz > 1000 or
            cfg#wakeSlots < 0 or cfg#wakeSlots > 15 or nx < 1 or nz < 1 or nx > 256 or nz > 256 or nx*nz > 1024)
            Err("WaterKit: invalid atlas, time step, wake slots or mesh subdivisions")
        else {
            let w = cfg#size#x/Int32.toFloat64(nx);
            let d = cfg#size#y/Int32.toFloat64(nz);
            let panel = i -> {
                let x = cfg#origin#x+cfg#size#x*0.5+(Int32.toFloat64(Int32.remainder(i,nx))-0.5*Int32.toFloat64(nx-1))*w;
                let z = cfg#origin#y+0.5*d+d*Int32.toFloat64(i/nx);
                let length = if (low or p#style == Water3d.Style.LowPoly) 1.8 else 0.30;
                let y = if (low) cfg#level(x,z) else 0.0;
                WaterSurface.build(Vec3.v3(x,y,z),Vec2.v2(w,d),{waves={wavelength=length | settings#waves} | settings})
            };
            forM (
                material <- Surface.material(p,atlas,settings);
                panels <- List.traverse(panel,List.range(0,nx*nz))
            ) yield {config=cfg,profile=p,atlas=atlas,settings=settings,tex=tex,spectrum=assets#spectrum,material=material,panels=panels}
        }

    /// GPU の時間を進める前に毎フレーム 1 回。全波源をまとめ、停止したフレームには Nil を渡す。
    pub def withSources(sources: List[FlowAtlas.Source],layer: Layer): Result[String,Layer] =
        if (layer#profile#quality == Water3d.Quality.Low or List.length(sources)>layer#config#wakeSlots)
            Err("WaterKit: grid unavailable or source count exceeds wakeSlots")
        else forM (
            values <- FlowAtlas.inputs(sources);
            tex <- Texture3d.withGridInputs(values,layer#tex)
        ) yield {tex=tex | layer}

    def view(layer: Layer,scene: Scene3d.Scene3dCmd): Underwater.View =
        let eye = scene#camera#eye;
        {camera=scene#camera,level=layer#config#level(eye#x,eye#z),size=scene#size,time=scene#time,waves=layer#settings#waves}

    pub def params(layer: Layer,scene: Scene3d.Scene3dCmd): PostStack.PostParams =
        Underwater.params(view(layer,scene))

    pub def post(layer: Layer,scene: Scene3d.Scene3dCmd,base: PostStack.Stack): PostStack.Stack =
        if (Surface.submerged(layer#profile)) Underwater.finish(scene#time,base) else base

    pub def frame(layer: Layer,scene: Scene3d.Scene3dCmd): Frame = frameWith(layer,Nil,scene,scene,scene)

    /// above は空気側の反射用。below は水中反射と両方向の透過で共有するので、水面を除く両側の物を含める。
    pub def frameWith(layer: Layer,wakes: List[River3d.Wake],full: Scene3d.Scene3dCmd,
        above: Scene3d.Scene3dCmd,below: Scene3d.Scene3dCmd): Frame =
        let camera = view(layer,full);
        let level = camera#level+(Scene3d.waveOffsetAt(camera#waves,camera#camera#eye,1.0,camera#time))#y;
        let planar = Surface.planar(layer#profile);
        let low = layer#profile#quality == Water3d.Quality.Low;
        let attach = cmd -> {
            let rest = List.filter(tex -> Texture3d.name(tex) != layer#atlas#name,cmd#textures);
            {textures=layer#tex :: rest | cmd}
        };
        let out = if (low) full else {textures=layer#spectrum :: (attach(full))#textures | full};
        let mat = if (planar) Planar.withView(level,out,River3d.withWakes(wakes,layer#material))
            |> Planar.withPort(Underwater.boundary(camera)) else layer#material;
        let rendered = List.foldLeft((acc,f) -> {
            let scene = f(acc);
            match scene#instances {
                case top :: rest => {instances=Scene3d.withMaterial(mat,top) :: rest | scene}
                case Nil => scene
            }
        },out,layer#panels);
        let plan = if (planar) Planar.passes(level,attach(if (full#camera#eye#y-level < 0.15) below else above),attach(below))
            else Render.passPlan(Nil);
        {frame=rendered,plan=plan}

    /// しぶきの放物運動。edge は滝口の XZ、level はその位置の水位。戻り値を任意の粒子メッシュに使う。
    pub def spray(t: Float64,count: Int32,center: Float64,width: Float64,edge: Float64 -> Float64,
                  level: (Float64,Float64) -> Float64): List[Mat4.Mat4] =
        List.range(0,count) |> List.flatMap(i -> {
            let f = Int32.toFloat64(i);
            let group = Int32.toFloat64(i/9);
            let period = 0.42+0.13*Num.sin(12.17*group);
            let age = t+0.018*Int32.toFloat64(Int32.remainder(i,9))+0.71*group;
            let dt = age-period*Float64.floor(age/period);
            let power = 1.68+0.59*Num.cos(group*3.93+2.6*(t-dt))+0.42*Num.sin(f*4.81);
            let life = power/4.905;
            if (dt >= life) Nil else {
                let lane = center+width*Num.sin(2.41*group)+0.14*Num.sin(5.7*group+2.5*(t-dt));
                let x = lane+dt*(0.53*Num.cos(f*2.63)+0.29*Num.cos(group));
                let z = edge(lane)+dt*(0.74+0.49*Num.cos(f));
                let y = level(lane,z+0.11)+0.045+dt*(power-4.905*dt);
                let r = (0.008+0.004*Num.cos(8.9*f))*Num.sin(3.14159*dt/life);
                Mat4.trs(Vec3.v3(x,y,z),Vec3.v3(0.82,0.0,0.49*Num.cos(f)),Vec3.v3(r,1.41*r,r)) :: Nil
            }
        })
}
