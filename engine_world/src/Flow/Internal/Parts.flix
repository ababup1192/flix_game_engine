// Flow.Internal.Parts — 手順を流す間に使う App の欄と、流し始めの設定。ゲームからは使わない。
pub mod Flow.Internal.Parts {
    use Flow.{Cmp, DriveAct, Probe, Ready, SaveLoadPass, SaveRoundTrip, Script, Setup, Table, Walker, roundToNanos}

    /// 手順を流す間に使う App の欄（流し始めに 1 回だけ開く）。
    // WhyNot: 行ごとの def で App.rec から読まない — App.Rec の型の木が式ごとに Monomorph で作り直され、w ごとに重い。
    pub type alias Parts[w: Type, ef: Eff] = {
        table = Table[w], reload = Option[(GameEngine.Key, w -> w \ {Fs.FileRead})], watch = List[(String, w -> w \ {Fs.FileRead})],
        remoteHandlers = List[(String, (Map[String, String], w) -> Result[String, w] \ {Fs.FileRead})], closeRequest = Option[w -> w \ ef],
        fingerprint = Option[w -> String], statusLine = Option[w -> String \ ef]
    }

    pub enum PartsOf[w: Type, ef: Eff](Parts[w, ef])

    pub def partsOf(app: App.App[w, ef]): PartsOf[w, ef] =
        let r = App.rec(app);
        let { reload = reload, watch = watch, closeRequest = closeRequest | _ } = App.Internal.RecFields.simOf(r);
        let { remoteHandlers = remoteHandlers, fingerprint = fingerprint, statusLine = statusLine | _ } = App.Internal.RecFields.toolsOf(r);
        let table = App.Internal.RecFields.flowOf(r);
        PartsOf.PartsOf({ table = table, reload = reload, watch = watch, remoteHandlers = remoteHandlers, closeRequest = closeRequest,
                          fingerprint = fingerprint, statusLine = statusLine })

    pub def partsRec(p: PartsOf[w, ef]): Parts[w, ef] = match p { case PartsOf.PartsOf(r) => r }

    // WhyNot: 呼び手で partsRec(…)#欄 と読まない — 読む式ごとに Parts と Table の関数の型の木が呼び手の Monomorph に載る。欄 1 つの def に閉じる。
    pub def tableIn(p: PartsOf[w, ef]): Table[w] = partsRec(p)#table

    pub def repliesIn(p: PartsOf[w, ef]): Option[w -> Int64] = tableIn(p)#replies

    pub def readyIn(p: PartsOf[w, ef]): Option[w -> Ready] = tableIn(p)#ready

    pub def rolesIn(p: PartsOf[w, ef]): w -> InputMap.Table[String] = tableIn(p)#roles

    pub def tripIn(p: PartsOf[w, ef]): Option[SaveRoundTrip[w]] = tableIn(p)#saveRoundTrip

    pub def walkerIn(p: PartsOf[w, ef]): Option[Walker[w]] = tableIn(p)#walker

    pub def driveNamed(p: PartsOf[w, ef], name: String): Option[(Float64, w) -> DriveAct] =
        tableIn(p)#drives |> List.find(row -> row#name == name) |> Option.map(row -> row#act)

    pub def probeNamed(p: PartsOf[w, ef], name: String): Option[Probe[w]] =
        tableIn(p)#probes |> List.find(row -> row#name == name) |> Option.map(row -> row#read)

    pub def remoteIn(p: PartsOf[w, ef]): List[(String, (Map[String, String], w) -> Result[String, w] \ {Fs.FileRead})] = partsRec(p)#remoteHandlers

    pub def closeIn(p: PartsOf[w, ef]): Option[w -> w \ ef] = partsRec(p)#closeRequest

    pub def fingerprintIn(p: PartsOf[w, ef]): Option[w -> String] = partsRec(p)#fingerprint

    pub def statusIn(p: PartsOf[w, ef]): Option[w -> String \ ef] = partsRec(p)#statusLine

    /// reload の行: "key" = reloadOn の関数・それ以外 = そのパスの watchFile の関数。
    pub def reloadWorld(p: PartsOf[w, ef], target: String, world: w): w \ Fs.FileRead =
        let r = partsRec(p);
        match target {
            case "key" => match r#reload {
                case Some((_, reloadAll)) => reloadAll(world)
                case None                 => world
            }
            case path => r#watch |> List.foldLeft((acc, entry) -> {
                let (watched, f) = entry;
                if (watched == path) f(acc) else acc
            }, world)
        }

    /// fresh = 読み直す流れの起動したての World（load に渡す）。None なら saveload の行で読み直さない。
    pub type alias CtxRec[w: Type, ef: Eff] = { app = App.App[w, ef], setup = Setup, dt = Float64, readyOn = Bool, fresh = Option[w], parts = PartsOf[w, ef] }

    // WhyNot: record のまま行ごとの def に渡さない — `ctx#欄` と読む式ごとに 6 欄の型の木が w と ef ごとの Monomorph に載る。
    pub enum Ctx[w: Type, ef: Eff](CtxRec[w, ef])

    pub def ctxRec(ctx: Ctx[w, ef]): CtxRec[w, ef] = match ctx { case Ctx.Ctx(r) => r }

    pub def appIn(ctx: Ctx[w, ef]): App.App[w, ef] = ctxRec(ctx)#app

    pub def designIn(ctx: Ctx[w, ef]): Vec2.Vec2 = ctxRec(ctx)#setup#design

    pub def limitIn(ctx: Ctx[w, ef]): Int32 = ctxRec(ctx)#setup#limit

    pub def dtIn(ctx: Ctx[w, ef]): Float64 = ctxRec(ctx)#dt

    pub def readyOnIn(ctx: Ctx[w, ef]): Bool = ctxRec(ctx)#readyOn

    pub def freshIn(ctx: Ctx[w, ef]): Option[w] = ctxRec(ctx)#fresh

    pub def partsIn(ctx: Ctx[w, ef]): PartsOf[w, ef] = ctxRec(ctx)#parts

    pub def ctxOf(app: App.App[w, ef], setup: Setup, script: Script, pass: SaveLoadPass): Ctx[w, ef] \ ef + Fs.FileRead =
        let fresh = if (pass == SaveLoadPass.Reload) Some(App.freshWorld(app, setup#design)) else None;
        Ctx.Ctx({ app = app, setup = setup, dt = frameDtOf(script), readyOn = isReadyOn(script), fresh = fresh, parts = partsOf(app) })

    /// ready off だけが「書いたフレームでそのまま押し、確かめない」。待つのは ready を、確かめるのは replies を宣言したゲームだけ。
    pub def isReadyOn(script: Script): Bool = script#ready |> Option.getWithDefault(true)

    pub def frameDtOf(script: Script): Float64 = roundToNanos(if (script#fps > 0.0) 1.0 / script#fps else 1.0 / 60.0)

    pub def compareNum(cmp: Cmp, x: Float64, y: Float64): Bool = match cmp {
        case Cmp.Lt     => x < y
        case Cmp.Le     => x <= y
        case Cmp.Same   => x == y
        case Cmp.Ge     => x >= y
        case Cmp.Gt     => x > y
        case Cmp.Differ => x != y
    }
}
