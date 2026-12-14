mod ElementalVolumeBench {
    use fge::{App, LwjglLayer, Num, ProcessEnv, Render, PostStack}
    type alias BenchState = { section = Int32, frame = Int32, last = Float64, elapsed = Float64, samples = List[BenchRun.Sample] }

    def report(name: String, samples: List[BenchRun.Sample]): Unit \ IO =
        let diagnostics = samples |> List.filterMap(s -> s#diagnostics);
        let passes = diagnostics |> List.flatMap(d -> d#gpuPasses)
            |> List.foldLeft((acc,p) -> Map.insertWith(List.append,fst(p),(Int64.toFloat64(snd(p))/1.0e6) :: Nil,acc),Map.empty());
        let names = diagnostics |> List.flatMap(d -> List.map(fst,d#gpuPasses)) |> List.distinct;
        let passTimes = names |> List.map(n -> (n,BenchRun.fmt3(BenchRun.percentile(50,Map.getWithDefault(n,Nil,passes)))));
        let gpu = diagnostics |> List.filterMap(d -> d#gpuNs) |> List.filter(n -> n > 0i64) |> List.map(n -> Int64.toFloat64(n)/1.0e6);
        let gpuPercent = q -> if (List.isEmpty(gpu)) "null" else BenchRun.fmt3(BenchRun.percentile(q,gpu));
        let over = List.length(List.filter(s -> s#frameMs > 1000.0/120.0,samples));
        let fields = ("case",BenchRun.quoted(name)) :: ("over_120hz",Int32.toString(over)) ::
                     ("gpu_p95",gpuPercent(95)) :: ("gpu_p99",gpuPercent(99)) ::
                     ("gpu_pass_p50",BenchRun.jsonObject(passTimes)) :: BenchRun.summaryFields(samples);
        println("[elemental-bench] ${BenchRun.jsonObject(fields)}")

    def caseName(section: Int32, cfg: Settings): String =
        if (cfg#atlas) {
            let tag = List.nth(section,cfg#names) |> Option.getWithDefault("atlas");
            if ((cfg#mode != Mode.Peak)) tag + "-motion" else tag
        }
        else if ((cfg#mode != Mode.Peak)) match section { case 0 => "stage-motion" case 1 => "both-1-motion" case _ => "both-2-motion" }
        else match section { case 0 => "stage" case 1 => "poison-1" case 2 => "poison-2" case 3 => "fire-1" case _ => "fire-2" }

    def advance(cfg: Settings, frame: App.Frame, state: BenchState): BenchState \ IO =
        let now = BenchEnv.nowMs();
        let ms = if (state#last > 0.0) now-state#last else 0.0;
        let nextTime = state#elapsed + ms/1000.0;
        let tick = state#frame+1;
        if ((cfg#mode == Mode.Play)) {elapsed = nextTime, last = now, frame = tick | state}
        else if (tick <= cfg#warm) {
            // 最後のウォームアップ後は t=0 を描画し、そのフレームから計測する。
            let t = if (tick == cfg#warm) 0.0 else nextTime;
            {frame = tick, last = now, elapsed = t | state}
        } else {
            let sample = {frameMs = ms | BenchRun.sampleOf(frame,0.0)};
            let samples = sample :: state#samples;
            let seconds = if (cfg#atlas) 3.6 else 7.2;
            let done = if ((cfg#mode != Mode.Peak)) nextTime >= seconds*Int32.toFloat64(cfg#cycles) else tick >= cfg#warm+cfg#count;
            if (done) {
                report(caseName(state#section,cfg),samples);
                {section = state#section+1,frame = 0,last = now,elapsed = 0.0,samples = Nil}
            } else {frame = tick,last = now,elapsed = nextTime,samples = samples | state}
        }

    enum Kit { case Kit(ElementalVolume.Scene, ElementalVolume.Scene, ElementalVolume.Scene, ElementalVolume.Scene) case Atlas(List[ElementalVolume.Scene]) }
    enum Mode with Eq { case Play case Motion case Peak }
    type alias Settings = { atlas = Bool, names = List[String], warm = Int32, count = Int32, mode = Mode, playSeconds = Float64, cycles = Int32, divisor = Int32, steps = Int32, time = Float64, solo = Option[String], stack = PostStack.Stack }

    def loadKit(cfg: Settings): Result[String,Kit] \ Fs.FileRead =
        if (cfg#atlas) ElementalVolume.loadScenes(cfg#names,false) |> Result.map(scenes -> Kit.Atlas(scenes))
        else forM (
            p <- ElementalVolume.load("poison",false);
            p2 <- ElementalVolume.load("poison",true);
            f <- ElementalVolume.load("fire",false);
            f2 <- ElementalVolume.load("fire",true)
        ) yield Kit.Kit(p,p2,f,f2)

    def settings(env: Map[String,String], play: Bool): Result[String,Settings] \ IO =
        let mode = Map.getWithDefault("VFX_BENCH_MODE","peak",env);
        let atlas = match Map.get("VFX_ELEMENT",env) { case Some(_) => true case None => false };
        let moving = play or mode == "motion";
        forM (
            names <- ElementalVolume.tags(Map.getWithDefault("VFX_ELEMENT",if (atlas) "all" else "both",env));
            _ <- if (mode == "peak" or mode == "motion") Ok(()) else Err("VFX_BENCH_MODE: peak / motion");
            divisor <- VfxPreview.integer(env,"VFX_VOLUME_DIVISOR",if (moving or atlas) 3 else 1,4);
            playSeconds <- VfxPreview.number(env,"VFX_PLAY_SECONDS",0.0);
            cycles <- VfxPreview.integer(env,"VFX_BENCH_CYCLES",1,300);
            warm <- VfxPreview.integer(env,"VFX_WARMUP",64,4096);
            count <- VfxPreview.integer(env,"VFX_FRAMES",120,36000);
            steps <- VfxPreview.integer(env,"VFX_RAY_STEPS",68,192);
            t <- VfxPreview.number(env,"VFX_TIME",1.6);
            stack <- run { ElementalVolume.loadStudioStack(Map.getWithDefault("VFX_LOOK","reference",env)) } with Fs.FileRead.runWithIO
        ) yield {atlas = atlas, names = names, mode = if (play) Mode.Play else if (moving) Mode.Motion else Mode.Peak, playSeconds = playSeconds, cycles = cycles, divisor = divisor, warm = warm, count = count, steps = steps, time = t, solo = Map.get("VFX_SOLO",env), stack = stack}

    def view(kit: Kit, cfg: Settings, ctx: App.ViewCtx, w: BenchState): List[Render.PlacedItem] \ IO =
        if (w#frame == 1 and (((cfg#mode == Mode.Play) and w#section == (if (cfg#atlas) 0 else 1)) or (not (cfg#mode == Mode.Play) and w#section == 0))) {
            let pixelScale = ctx#display#scaleFactor*ctx#display#designScale;
            println("[elemental-bench] framebuffer estimate ${ctx#visible#size#x*pixelScale} x ${ctx#visible#size#y*pixelScale}")
        } else ();
        match kit {
            case Kit.Atlas(scenes) =>
                let (i,t) = if ((cfg#mode == Mode.Play)) ElementalVolume.position(w#elapsed,List.length(scenes),true)
                    else if ((cfg#mode != Mode.Peak)) (w#section,snd(ElementalVolume.position(w#elapsed,1,true)))
                    else (w#section,cfg#time);
                match List.nth(i,scenes) {
                    case None => Nil
                    case Some(asset) => ElementalVolume.items(asset,ctx#visible#size,t,"room",cfg#solo,cfg#steps,cfg#divisor)
                }
            case Kit.Kit(p,p2,f,f2) => legacyView(p,p2,f,f2,cfg,ctx,w)
        }

    def legacyView(p: ElementalVolume.Scene, p2: ElementalVolume.Scene, f: ElementalVolume.Scene, f2: ElementalVolume.Scene,
                   cfg: Settings, ctx: App.ViewCtx, w: BenchState): List[Render.PlacedItem] =
        let cycle = w#elapsed - 7.2*Int32.toFloat64(Num.floorInt(w#elapsed/7.2));
        let poison = cycle < 3.6;
        let t = if ((cfg#mode != Mode.Peak)) (if (poison) cycle else cycle-3.6) else cfg#time;
        let asset: ElementalVolume.Scene = if ((cfg#mode != Mode.Peak)) match w#section {
            case 0 => {players = Nil | p}
            case 1 => if (poison) p else f
            case _ => if (poison) p2 else f2
        } else match w#section {
            case 0 => {players = Nil | p}
            case 1 => p
            case 2 => p2
            case 3 => f
            case _ => f2
        };
        ElementalVolume.items(asset,ctx#visible#size,t,"room",cfg#solo,cfg#steps,cfg#divisor)

    def app(kit: Kit, cfg: Settings): App.App[BenchState,IO] =
        let start: BenchState = {section = if ((cfg#mode == Mode.Play) and not cfg#atlas) 1 else 0,frame = 0,last = 0.0,elapsed = 0.0,samples = Nil};
        let base: App.App[BenchState,IO] = App.make(start)
            |> App.addSystem(advance(cfg))
            |> App.withView(view(kit,cfg))
            |> App.withPostStack(_ -> checked_ecast(cfg#stack));
        if ((cfg#mode == Mode.Play)) base |> App.quitWhen((_frame,w) -> checked_ecast(cfg#playSeconds > 0.0 and w#elapsed >= cfg#playSeconds)) else {
            let limit = if (cfg#atlas) List.length(cfg#names) else if ((cfg#mode != Mode.Peak)) 3 else 5;
            base |> App.withDiagnostics |> App.quitWhen((_frame,w) -> checked_ecast(w#section >= limit))
        }

    pub def bench(): Unit \ IO = launch(false)

    pub def play(): Unit \ IO = launch(true)

    def launch(play: Bool): Unit \ IO =
        let env = ProcessEnv.snapshot();
        let resources = forM (
            cfg <- settings(env,play);
            kit <- run { loadKit(cfg) } with Fs.FileRead.runWithIO
        ) yield (kit,cfg);
        match resources {
            case Err(e) => { println(e); ProcessEnv.exitWith(1) }
            case Ok((kit,cfg)) => run { app(kit,cfg) |> App.launchForBench }
                with LwjglLayer.withProject(".") with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO
                with Fs.Glob.runWithIO with Fs.ModificationTime.runWithFileTime with Fs.FileTime.runWithIO
        }
}
