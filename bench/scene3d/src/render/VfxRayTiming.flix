mod VfxRayTiming {
    use fge::{GlOffscreen, Platform, ProcessEnv, ProjectLoader, Scene3d}
    import org.lwjgl.opengl.GL11
    import org.lwjgl.opengl.GL15
    import org.lwjgl.opengl.GL33

    import java.lang.System

    def draw(session: GlOffscreen.Session, commands: List[Scene3d.RenderCmd]): Unit \ IO =
        GlOffscreen.handle(session, () -> {
            List.forEach(cmd -> Platform.Draw3d.drawScene3d(cmd),commands);
            Platform.Draw2d.renderCommands(Nil,Nil,Nil,Nil)
        })

    def elapsed(session: GlOffscreen.Session, id: Int32, commands: List[Scene3d.RenderCmd]): Float64 \ IO =
        GL15.glBeginQuery(GL33.GL_TIME_ELAPSED,id);
        draw(session,commands);
        GL15.glEndQuery(GL33.GL_TIME_ELAPSED);
        Int64.toFloat64(GL33.glGetQueryObjecti64(id,GL15.GL_QUERY_RESULT)) / 1.0e6

    def capture(session: GlOffscreen.Session, id: Int32, seconds: Float64, commands: List[Scene3d.RenderCmd]): Unit \ IO =
        let base = List.map(cmd -> {scene = {rayVolumes = Nil | cmd#scene} | cmd},commands);
        foreach (_ <- List.range(0,3)) {
            draw(session,base);
            draw(session,commands)
        };
        let measurements = List.map(i ->
            if (Int32.remainder(i,2) == 0) {
                let b = elapsed(session,id,base);
                let a = elapsed(session,id,commands);
                (b,a)
            } else {
                let a = elapsed(session,id,commands);
                let b = elapsed(session,id,base);
                (b,a)
            },List.range(0,9));
        if (not List.forAll(p -> fst(p) >= 0.0 and snd(p) > 0.0,measurements)) {
            println("GL_TIME_ELAPSED returned an invalid sample");
            ProcessEnv.exitWith(1)
        } else ();
        let median = f -> BenchRun.fmt3(BenchRun.percentile(50,List.map(f,measurements)));
        let (width,height) = GlOffscreen.sizeOf(session);
        let steps = List.flatMap(cmd -> List.map(v -> v#steps,cmd#scene#rayVolumes),commands);
        println("[vfx-timing] t=${seconds} size=${width}x${height} steps=${steps} n=9 base_ms=${median(fst)} scene_ms=${median(snd)} paired_delta_ms=${median(p -> snd(p)-fst(p))}")

    /// 同一シーン・同一時刻で竜巻のシェーダーだけを切り替える。順序を交互に反転する。
    pub def profile(width: Int32, height: Int32, t: Float64, noiseProbe: Bool, commands: List[Scene3d.RenderCmd]): Unit \ IO =
        let variants = if (noiseProbe)
            ("march","#define FGE_PROFILE_MARCH 1\n") ::
            ("fixed_cheap_noise","#define FGE_PROFILE_FIXED_DENSITY 1\n#define FGE_PROFILE_CHEAP_COLUMN 1\n#define FGE_PROFILE_CHEAP_FLOOR 1\n") ::
            ("cheap_column","#define FGE_PROFILE_FIXED_DENSITY 1\n#define FGE_PROFILE_CHEAP_COLUMN 1\n") ::
            ("cheap_floor","#define FGE_PROFILE_FIXED_DENSITY 1\n#define FGE_PROFILE_CHEAP_FLOOR 1\n") ::
            ("fixed_density","#define FGE_PROFILE_FIXED_DENSITY 1\n") :: Nil
            else ("scene_only","") :: ("extinction","#define FGE_PROFILE_EXTINCTION 1\n") ::
            ("column","#define FGE_PROFILE_NO_SHADOW 1\n#define FGE_PROFILE_COLUMN 1\n") ::
            ("floor","#define FGE_PROFILE_NO_SHADOW 1\n#define FGE_PROFILE_FLOOR 1\n") ::
            ("primary","#define FGE_PROFILE_NO_SHADOW 1\n") ::
            ("shadow1","#define FGE_PROFILE_SHADOW_ONE 1\n") :: ("shadow2","#define FGE_PROFILE_SHADOW_TWO 1\n") ::
            ("full","") :: Nil;
        let stages = List.map(pair -> {
            let (name,prefix) = pair;
            let draws = List.map(cmd -> {
                let rays = if (name == "scene_only") Nil else
                    List.map(v -> {source = prefix + v#source | v},cmd#scene#rayVolumes);
                {scene = {rayVolumes = rays | cmd#scene} | cmd}
            },commands);
            (name,draws)
        },variants);
        withSession(width,height,(session,id) -> {
            foreach (_ <- List.range(0,2); stage <- stages) { draw(session,snd(stage)) };
            GL11.glFinish();
            let rows = List.flatMap(i -> {
                let order = if (Int32.remainder(i,2) == 0) stages else List.reverse(stages);
                List.map(stage -> {
                    let (name,draws) = stage;
                    let ms = elapsed(session,id,draws);
                    if (ms <= 0.0) { println("Invalid GPU query"); ProcessEnv.exitWith(1) } else ();
                    println("[vfx-profile] t=${t} size=${width}x${height} round=${i} stage=${name} ms=${ms}");
                    (name,ms)
                },order)
            },List.range(0,9));
            foreach (stage <- stages) {
                let name = fst(stage);
                let values = List.map(snd,List.filter(p -> fst(p) == name,rows));
                println("[vfx-profile-summary] stage=${name} median_ms=${BenchRun.fmt3(BenchRun.percentile(50,values))}")
            }
        })

    type alias Sample = { frame = Int32, update = Float64, commands = Float64, submit = Float64,
                          finish = Float64, wall = Float64, gpu = Float64 }

    def ms(start: Int64, end: Int64): Float64 = Int64.toFloat64(end - start) / 1.0e6

    def report(name: String, value: Sample -> Float64, samples: List[Sample]): Unit \ IO =
        let values = List.map(value,samples);
        let q = n -> BenchRun.fmt3(BenchRun.percentile(n,values));
        let slow = List.length(List.filter(x -> x > 1000.0 / 120.0,values));
        let peak = List.foldLeft((a,b) -> if (value(b) > value(a)) b else a,
            {frame = 0, update = 0.0, commands = 0.0, submit = 0.0, finish = 0.0, wall = 0.0, gpu = 0.0},samples);
        println("[vfx-sequence] metric=${name} p50_ms=${q(50)} p95_ms=${q(95)} p99_ms=${q(99)} max_ms=${q(100)} peak_frame=${peak#frame} over_budget=${slow}")

    pub def sequence(width: Int32, height: Int32, duration: Float64, initial: w,
                     advance: (Float64,w) -> w \ IO, commandsOf: w -> List[Scene3d.RenderCmd]): Unit \ IO =
        withSession(width,height,(session,id) -> {
            // Warm the shader, renderer and JVM with the same scene at several phases.
            foreach (i <- List.range(0,64)) {
                let t = duration * Int32.toFloat64(i) / 63.0;
                draw(session,commandsOf(advance(t,initial)))
            };
            GL11.glFinish();
            let n = Float64.tryToInt32(Float64.ceil(duration * 120.0)) |> Option.getWithDefault(0);
            if (n <= 0) { println("Invalid sequence duration"); ProcessEnv.exitWith(1) } else ();
            let (actualW,actualH) = GlOffscreen.sizeOf(session);
            println("[vfx-sequence] size=${actualW}x${actualH} samples=${n} seconds=${duration} hz=120 warmup=64 sync=glFinish");
            let (_,samples) = List.foldLeft((pair,i) -> {
                let (world,previous) = pair;
                let start = System.nanoTime();
                let next = advance(1.0 / 120.0,world);
                let updated = System.nanoTime();
                let commands = commandsOf(next);
                let ready = System.nanoTime();
                GL15.glBeginQuery(GL33.GL_TIME_ELAPSED,id);
                draw(session,commands);
                GL15.glEndQuery(GL33.GL_TIME_ELAPSED);
                let submitted = System.nanoTime();
                GL11.glFinish();
                let done = System.nanoTime();
                let gpu = Int64.toFloat64(GL33.glGetQueryObjecti64(id,GL15.GL_QUERY_RESULT)) / 1.0e6;
                if (gpu <= 0.0) { println("GL_TIME_ELAPSED returned an invalid sample"); ProcessEnv.exitWith(1) } else ();
                (next,{frame = i, update = ms(start,updated), commands = ms(updated,ready),
                       submit = ms(ready,submitted), finish = ms(submitted,done), wall = ms(start,done), gpu = gpu} :: previous)
            },(initial,Nil),List.range(1,n+1));
            report("world_update",s -> s#update,samples);
            report("commands",s -> s#commands,samples);
            report("draw_submit",s -> s#submit,samples);
            report("glFinish",s -> s#finish,samples);
            report("frame_wall",s -> s#wall,samples);
            report("gpu",s -> s#gpu,samples)
        })

    pub def measure(width: Int32, height: Int32, times: List[Float64], sceneAt: Float64 -> List[Scene3d.RenderCmd]): Unit \ IO =
        withSession(width,height,(session,id) -> {
            List.forEach(t -> capture(session,id,t,sceneAt(t)),times)
        })

    def withSession(width: Int32, height: Int32, runBench: (GlOffscreen.Session,Int32) -> Unit \ IO): Unit \ IO =
        GlOffscreen.connect();
        match (run { ProjectLoader.loadProject(".") } with Fs.FileRead.runWithIO) {
            case Err(why) => println(why); ProcessEnv.exitWith(1)
            case Ok(loaded) =>
                let config = {designWidth = width, designHeight = height | loaded#config};
                match GlOffscreen.open({config = config, scale = 1}) {
                    case Err(why) => println(why); ProcessEnv.exitWith(1)
                    case Ok(session) =>
                        let bits = GL15.glGetQueryi(GL33.GL_TIME_ELAPSED,GL15.GL_QUERY_COUNTER_BITS);
                        if (bits <= 0) {
                            GlOffscreen.close(session);
                            println("GL_TIME_ELAPSED is unavailable");
                            ProcessEnv.exitWith(1)
                        } else {
                            GlOffscreen.setDiagnosticsEnabled(session,false);
                            let gpu = GL11.glGetString(GL11.GL_RENDERER);
                            println("[vfx-timing] GPU=${gpu}");
                            let id = GL15.glGenQueries();
                            runBench(session,id);
                            GL15.glDeleteQueries(id);
                            GlOffscreen.close(session)
                        }
                }
        }
}
