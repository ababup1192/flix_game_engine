/// Desktop 用。固定したシーンの反射ベイクと連続フレーム出力に同じ描画経路を使う。
pub mod SceneCapture3d {
    use RenderPaint.Internal.WebGpuPaint
    import java.nio.ByteBuffer
    import java.nio.channels.FileChannel
    import java.io.FileOutputStream
    import java.lang.System
    import java.lang.Throwable

    type alias Scene = Scene3d.Scene3dCmd
    pub type alias Image = {name = String, width = Int32, height = Int32, pixels = Vector[Int32]}
    type alias Draw = (Scene, Option[PostStack.Stack], Bool) -> Unit \ IO

    def session(w: Int32, h: Int32, images: List[Image], body: (Draw, ByteBuffer) -> a \ IO): Result[String, a] \ IO =
        if (w <= 0 or h <= 0 or w > 8192 or h > 8192) Err("invalid capture size") else
        if (List.exists(img -> img#width <= 0 or img#height <= 0 or
            Int32.toInt64(img#width) * Int32.toInt64(img#height) != Int32.toInt64(Vector.length(img#pixels)), images))
            Err("invalid capture image dimensions") else
        match WebGpuDevice.runDawn(() -> WebGpuDevice.requestDevice()) {
            case Err(msg) => Err(msg)
            case Ok(gpu) =>
                let result = try {
                    let size = Vec2.v2(Int32.toFloat64(w), Int32.toFloat64(h));
                    let clear = Color.rgb(0.03, 0.047, 0.073);
                    let p = WebGpuPaint.create(gpu, { designWidth = w, designHeight = h, clearColor = clear, width = w, height = h,
                        scene3d = Render3d.WebGpuRenderer.makeScenes }) |> WebGpuPaint.withGpuTimer;
                    let frames = try {
                        WebGpuPaint.setDiagnosticsEnabled(p, true);
                        List.forEach(img -> WebGpuPaint.putTexture(img#name,WebGpuPaint.uploadVolume(p,img#width,img#height,img#pixels),p),images);
                        let pixels = ByteBuffer.allocateDirect(w*h*4);
                        let fonts: RenderPaint.Fonts = unsafe { Read[Global], Write[Global] } as IO {
                            { atlases = Ref.fresh(Global, Map.empty()), grow = (a,_) -> checked_ecast(a), missing = Ref.fresh(Global, Set.empty()) }
                        };
                        // 通常プレイと同じく、セッション内だけで前フレームの描画手順を再利用する。
                        let previous: Ref[Option[PostStack.Skeleton], Global] = unsafe { Read[Global], Write[Global] } as IO { Ref.fresh(Global, None) };
                        let carried: Ref[Render.Internal.SpecFacts.Carried, Global] = unsafe { Read[Global], Write[Global] } as IO { Ref.fresh(Global, Nil) };
                        let draw = (scene: Scene, stack, read) -> {
                            let world = Render.scene3d(Vec2.zero(), {size = size | scene}) :: Nil;
                            WebGpuPaint.handleGpuResources(p,fonts,() ->
                                WebGpuPaint.handleTarget(p,() ->
                                    WebGpuPaint.handleDraw3d(false,p,() ->
                                        WebGpuPaint.handleDraw2d(p,(_,_,_) -> (),() -> {
                                            match stack {
                                                case None => App.Internal.Paint.submitGpuItems(WarnSink.quiet(),world,Nil,Nil)
                                                case Some(s) =>
                                                    let params = PostStack.withParamsTime(Clock.after(scene#time,Clock.zero()),PostStack.noParams());
                                                    let view = unsafe { Read[Global], Write[Global] } as IO {
                                                        let v = PostStack.buildReusing(Ref.get(previous), Display.SizeClass.Large, {size = size, clear = clear, world = world}, s, params);
                                                        Ref.put(Some(v#skeleton), previous);
                                                        v
                                                    };
                                                    let entries = unsafe { Read[Global], Write[Global] } as IO { Ref.get(carried) };
                                                    let facts = Render.Internal.SpecFacts.tableFrom(entries);
                                                    App.Internal.Paint.drawCapture(facts, size, view#plan, view#present);
                                                    let next = Render.Internal.SpecFacts.carry(facts);
                                                    unsafe { Read[Global], Write[Global] } as IO { Ref.put(next, carried) }
                                            }
                                        }))));
                            WebGpuPaint.present(p,None);
                            if (read) { WebGpuPaint.readFrame(p,pixels); discard pixels.clear() } else ()
                        };
                        let value = body(draw, pixels);
                        if (gpu.errorCount() == 0) Ok(value) else Err(gpu.lastError())
                    } catch { case ex: Throwable => Err(ex.toString()) };
                    WebGpuPaint.release(p);
                    frames
                } catch { case ex: Throwable => Err(ex.toString()) };
                gpu.destroy();
                result
        }

    def writeAll(channel: FileChannel, b: ByteBuffer): Unit \ IO =
        if (b.hasRemaining()) { discard channel.write(b); writeAll(channel,b) } else ()

    /// path が None のとき最後のフレームだけを読み戻して同期。所要時間はナノ秒。RGBA は下から上。
    pub def record(cfg: {width = Int32, height = Int32, frames = Int32, images = List[Image], path = Option[String]},
                   stack: PostStack.Stack, frame: Int32 -> Scene): Result[String, Int64] \ IO =
        if (cfg#frames <= 0) Err("frames must be positive") else
        session(cfg#width, cfg#height, cfg#images, (draw, pixels) -> {
            let file = Option.map(path -> new FileOutputStream(path), cfg#path);
            let result = try {
                let start = System.nanoTime();
                foreach(i <- List.range(0, cfg#frames)) {
                    let scene = frame(i);
                    draw(scene, Some(stack), Option.nonEmpty(file) or i == cfg#frames - 1);
                    Option.forEach(out -> writeAll(out.getChannel(),pixels),file)
                };
                Ok(System.nanoTime()-start)
            } catch { case ex: Throwable => Err(ex.toString()) };
            Option.forEach(out -> out.close(),file);
            result
        }) |> Result.flatMap(x -> x)

    /// 静的な物だけを置いたシーンを 6 方向に描画し、箱投影付きの環境マップを適用する関数を返す。
    /// 既存の環境マップとポスト効果は撮影しない。faceSize は 1 面の辺のピクセル数。
    pub def bakeProbe(cfg: {box = Scene3d.EnvironmentBox, faceSize = Int32, intensity = Float64}, scene: Scene):
            Result[String, Scene -> Scene] \ IO =
        let n = cfg#faceSize;
        let box = cfg#box;
        if (n < 2 or n > 1024) Err("faceSize must be in 2..1024") else
        let contains = (lo, x, hi) -> lo < x and x < hi;
        if (not (contains(box#min#x,box#center#x,box#max#x) and contains(box#min#y,box#center#y,box#max#y)
            and contains(box#min#z,box#center#z,box#max#z))) Err("probe center must be inside the box") else
        session(n,n,Nil,(draw, pixels) -> {
            let views = Vector.range(0,6) |> Vector.map(i -> {
                let quarter = Num.pi()*0.5;
                let yaw = if(i < 4) Int32.toFloat64(i)*quarter else 0.0;
                let pitch = if(i == 4) -quarter else if(i == 5) quarter else 0.0;
                let camera = {near = Float64.min(0.04,scene#camera#near), far = scene#camera#far | Camera3d.camera(box#center,yaw,pitch,quarter)};
                draw({camera = camera, environmentMap = None | scene}, None, true);
                let data = Vector.range(0,n*n) |> Vector.map(j -> {
                    let rgb = Int32.bitwiseAnd(Int32.rightShift(pixels.getInt(j*4),8),16777215);
                    rgb - 16777216
                });
                {data = data, right = Camera3d.right(camera), up = Camera3d.up(camera), forward = Camera3d.forward(camera)}
            });
            panorama(n,views)
        }) |> Result.flatMap(x -> x) |> Result.map(tex -> {
            let env = Scene3d.environmentMap(tex) |> Scene3d.withEnvironmentBox(box) |> Scene3d.withEnvironmentIntensity(cfg#intensity);
            (target: Scene) -> {
                let textures = if(List.exists(t -> Texture3d.name(t) == Texture3d.name(tex),target#textures)) target#textures else tex :: target#textures;
                {environmentMap = Some(env), textures = textures | target}
            }
        })

    type alias Face = {data = Vector[Int32], right = Vec3.Vec3, up = Vec3.Vec3, forward = Vec3.Vec3}
    /// LightModel3d.environmentUvOf の逆変換。画像の中央は −Z、右 3/4 は +X、上は +Y。
    def panorama(n: Int32, faces: Vector[Face]): Result[String, Texture3d.Texture3d] =
        let w = 4*n;
        let h = 2*n;
        let f = Int32.toFloat64;
        let data = Vector.range(0,w*h) |> Vector.map(i -> {
            let a = ((f(Int32.modulo(i,w))+0.5)/f(w)-0.5)*2.0*Num.pi();
            let b = (0.5-(f(i/w)+0.5)/f(h))*Num.pi();
            let d = Vec3.v3(Num.sin(a)*Num.cos(b),Num.sin(b),-Num.cos(a)*Num.cos(b));
            let ax = Float64.abs(d#x); let ay = Float64.abs(d#y);
            let face = if (ay > Float64.max(ax,Float64.abs(d#z))) (if(d#y > 0.0) 4 else 5)
                       else if(ax > Float64.abs(d#z)) (if(d#x > 0.0) 1 else 3)
                       else if(d#z > 0.0) 0 else 2;
            let view = Vector.get(face,faces);
            let scale = 1.0 / Vec3.dot(d,view#forward);
            let pixel = axis -> Int32.max(0, Int32.min(n-1, Num.floorInt((1.0 + Vec3.dot(d,axis)*scale)*0.5*f(n))));
            Vector.get(pixel(view#up)*n+pixel(view#right),view#data)
        });
        Texture3d.fromArgb(w,h,data)
}
