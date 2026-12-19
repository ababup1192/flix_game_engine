// 材質のプログラムの表が鍵（MaterialFields#shaderHash）で引き当てた後の確かめ（Render3d.MaterialCacheCheck）を、
// 確かめそのものと、GL（Render3d.Material）と WebGPU（Render3d.WebGpuMaterials・PC の Dawn）の表で固定する。
// 鍵のぶつかりは shaderHash を同じ値に揃えた材質で作る。
// WebGPU の分を組まずに通すのは、Dawn のネイティブを配っていない機種と adapter が無い機械だけ（`[material-cache-dawn] SKIP:` の行を出す）。
mod Render3d.TestMaterialCacheCheck {
    import fge.gl.GlContext
    use Render3d.FakeGl.{freshRecorded, freshState, recordingGl, timesCalled}

    /// 赤の量 red で木の違う材質（呼ぶたびに別の値）。
    def materialOf(red: Float64): Scene3d.MaterialFields =
        Scene3d.materialFieldsOf(Scene3d.material({ name = "m${red}", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = red, g = 0.5, b = 0.5 }), alpha = ShaderDoc.Field.Const(1.0) }) }))

    /// 木の鍵を 1 に揃えた、赤の量 red の材質。
    def colliding(red: Float64): Scene3d.MaterialFields = { shaderHash = lazy 1i64 | materialOf(red) }

    def plainKind(): Render3d.ProgramKey.ProgramKind =
        Render3d.TestKind.pack({ skinned = false, uv = false, normalMap = false, lightmap = false, blend = false, doubleSided = false, coverage = false, metallicRoughness = false, screenAoOnBlend = false, materialOcclusion = false, wind = false, normalLayers = false, opaqueCopy = false, screenReflections = false, thinSheet = false, transmissionFresnel = false, clearcoat = false, vertexTint = false, bumpField = false, variant = { pointShadows = false, physicalUnits = false, psx = false, skyIrradiance = false, ambientOcclusion = false, bakedShadows = false, softShadows = false } })

    def knownCountOf(b: Option[Render3d.MaterialCacheCheck.Built]): Int32 =
        b |> Option.map(x -> List.length(x#known)) |> Option.getWithDefault(-1)

    // ── 確かめ ──

    /// 木の違う材質は外れる。
    @Test
    def testDifferentTreeMisses(): Unit \ Assert =
        Assert.assertEq(expected = None, Render3d.MaterialCacheCheck.verifyHit(Render3d.MaterialCacheCheck.makeBuilt(colliding(0.1)), colliding(0.9)) |> Option.map(_ -> ()))

    /// 木の同じ別の値は当たり、その参照を控えに足す。
    @Test
    def testSameTreeOtherValueHitsAndIsRemembered(): Unit \ Assert =
        Assert.assertEq(expected = 2, knownCountOf(Render3d.MaterialCacheCheck.verifyHit(Render3d.MaterialCacheCheck.makeBuilt(colliding(0.1)), colliding(0.1))))

    /// 控えにある値は当たり、控えを増やさない。
    @Test
    def testKnownValueHitsWithoutGrowing(): Unit \ Assert =
        let m = colliding(0.1);
        Assert.assertEq(expected = 1, knownCountOf(Render3d.MaterialCacheCheck.verifyHit(Render3d.MaterialCacheCheck.makeBuilt(m), m)))

    /// 木の同じ別の値が続けて来ても、控えは 8 つまで。
    @Test
    def testKnownIsCappedAtEight(): Unit \ Assert =
        let built = List.range(0, 12) |> List.foldLeft((acc, _) -> Option.flatMap(b -> Render3d.MaterialCacheCheck.verifyHit(b, colliding(0.1)), acc),
                                                       Some(Render3d.MaterialCacheCheck.makeBuilt(colliding(0.1))));
        Assert.assertEq(expected = 8, knownCountOf(built))

    /// 知らない参照で同じ木の材質は SameTree・控えにある参照は Known・木が違えば Differs。
    @Test
    def testVerdictTellsKnownSameTreeAndDiffers(): Unit \ Assert =
        let m = colliding(0.1);
        let built = Render3d.MaterialCacheCheck.makeBuilt(m);
        let kindOf = (v: Render3d.MaterialCacheCheck.Verdict) -> match v {
            case Render3d.MaterialCacheCheck.Verdict.Known(_)    => "known"
            case Render3d.MaterialCacheCheck.Verdict.SameTree(_) => "same tree"
            case Render3d.MaterialCacheCheck.Verdict.Differs     => "differs"
        };
        Assert.assertEq(expected = ("known", "same tree", "differs"),
            (kindOf(Render3d.MaterialCacheCheck.verify(built, m)), kindOf(Render3d.MaterialCacheCheck.verify(built, colliding(0.1))),
             kindOf(Render3d.MaterialCacheCheck.verify(built, colliding(0.9)))))

    // ── 同じ木の材質を毎コマ作り直す知らせ（@material-rebuild-hint）──

    /// 同じ木の材質を知らない参照で引いたコマが続くと 1 回知らせ、診断の数（remadeMaterials）にも入る。
    @Test
    def testRemadeMaterialsEveryFrameWarns(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let planner = Render3d.ScenePlan.freshPlanner(Render3d.DrawMode.Instanced);
        discard Render3d.FakeGl.stderrOf(() -> List.range(0, 40) |> List.forEach(_ -> {
            Render3d.ScenePlan.noteRemadeMaterials(planner, 2);
            Render3d.ScenePlan.endPlannerFrame(planner)
        }));
        let counts = Render3d.ScenePlan.withRemadeCounts(planner, FrameDiagnostics.emptyScene3dCounts());
        Assert.assertEq(expected = (true, 80), (Set.memberOf("@material-rebuild-hint", Ref.get(planner#sceneWarnedRef)), counts#remadeMaterials))
    }

    /// 同じ木の材質を知らない参照で引いたコマが 1 コマおきなら知らせない（読み込みの途中に届く材質）。
    @Test
    def testScatteredRemadeMaterialsDoNotWarn(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let planner = Render3d.ScenePlan.freshPlanner(Render3d.DrawMode.Instanced);
        List.range(0, 80) |> List.forEach(i -> {
            if (Int32.remainder(i, 2) == 0) Render3d.ScenePlan.noteRemadeMaterials(planner, 1) else ();
            Render3d.ScenePlan.endPlannerFrame(planner)
        });
        Assert.assertFalse(Set.memberOf("@material-rebuild-hint", Ref.get(planner#sceneWarnedRef)))
    }

    /// GL の表で、同じ木の材質を毎コマ新しく作って引くと remadeMaterials に数え、同じ値を引き続けると数えない。
    @Test
    def testGlTableCountsRemadeMaterialsOnly(): Unit \ {Assert, IO} =
        let held = materialOf(0.3);
        let countOver = (next: Int32 -> Scene3d.MaterialFields) -> {
            let gl = recordingGl(freshRecorded());
            let state = freshState();
            List.range(1, 5) |> List.forEach(gen -> discard glProgramOf(gl, state, Int32.toInt64(gen), next(gen)));
            Render3d.ScenePlan.withRemadeCounts(state#planner, FrameDiagnostics.emptyScene3dCounts())#remadeMaterials
        };
        Assert.assertEq(expected = (3, 0), (countOver(_ -> materialOf(0.3)), countOver(_ -> held)))

    // ── GL の表 ──

    /// 材質 m を世代 gen で引いたプログラムの番号。
    def glProgramOf(gl: GlContext, state: Render3d.GlState.State, gen: Int64, m: Scene3d.MaterialFields): Int32 \ IO =
        Vector.get(0, Render3d.GlMaterial.resolveMaterials(gl, state, gen, Vector#{(m, plainKind())})#orders)

    /// GL: 鍵のぶつかった、木の違う材質は別のプログラムになる。
    @Test
    def testGlCollidingMaterialsGetSeparatePrograms(): Unit \ {Assert, IO} =
        let gl = recordingGl(freshRecorded());
        let state = freshState();
        let first = glProgramOf(gl, state, 1i64, colliding(0.1));
        let second = glProgramOf(gl, state, 2i64, colliding(0.9));
        Assert.assertEq(expected = false, first == second)

    /// GL: 木の同じ別の値はプログラムを組み直さない。
    @Test
    def testGlSameTreeBuildsNoProgram(): Unit \ {Assert, IO} =
        let log = freshRecorded();
        let gl = recordingGl(log);
        let state = freshState();
        discard glProgramOf(gl, state, 1i64, colliding(0.1));
        let built = timesCalled("createProgram", log);
        discard glProgramOf(gl, state, 2i64, colliding(0.1));
        Assert.assertEq(expected = built, timesCalled("createProgram", log))

    // ── WebGPU の表（PC の Dawn） ──

    def isSkippable(why: String): Bool =
        String.contains({ substr = "WebGPU のネイティブはまだ配っていない" }, why) or
        String.contains({ substr = "adapter が無い" }, why) or String.contains({ substr = "No supported adapters" }, why)

    /// 材質を順に引いた program の番号（組めなければ 0）と、組んだ回数。Dawn で開けなければ Err。
    def webGpuProgramsOf(materials: List[Scene3d.MaterialFields]): Result[String, (List[Int32], Int32)] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match WebGpuDevice.runDawn(() -> WebGpuDevice.requestDevice()) {
            case Err(why) => Err(why)
            case Ok(gpu)  =>
                let table = Render3d.WebGpuMaterials.create(gpu, Render3d.WebGpuMaterials.ValuesBinding.Uniform, Render3d.ShaderLibrary.withoutRecording(Render3dShaders.makeRuntimeProvider()));
                let builds = Ref.fresh(Global, 0);
                let noteBuild = (_: String) -> unsafe { Read[Global], Write[Global] } as IO { Ref.put(Ref.get(builds) + 1, builds) };
                let ids = materials |> List.map(m -> Render3d.WebGpuMaterials.programsFor(table, noteBuild, Vector#{(m, plainKind())}) |> Render3d.WebGpuMaterials.ordersOf |> Vector.get(0));
                Render3d.WebGpuMaterials.release(table);
                gpu.destroy();
                Ok((ids, Ref.get(builds)))
        }
    }

    /// Dawn で f(答え) を確かめる（開けなければ SKIP の行を出して通す）。
    def withDawnAnswer(materials: List[Scene3d.MaterialFields], f: (List[Int32], Int32) -> Unit \ {Assert, IO}): Unit \ {Assert, IO} =
        match webGpuProgramsOf(materials) {
            case Err(why) =>
                if (isSkippable(why)) {
                    println("[material-cache-dawn] SKIP: Dawn で開かない（${why}）");
                    Assert.assertEq(expected = 0, 0)
                } else
                    Assert.assertEq(expected = "Dawn の device が開ける", why)
            case Ok((ids, builds)) => f(ids, builds)
        }

    /// WebGPU: 鍵のぶつかった、木の違う材質は別の program になる。
    @Test
    def testWebGpuCollidingMaterialsGetSeparatePrograms(): Unit \ {Assert, IO} =
        withDawnAnswer(colliding(0.1) :: colliding(0.9) :: Nil, (ids, _) -> Assert.assertEq(expected = false, List.head(ids) == List.last(ids)))

    /// WebGPU: 木の同じ別の値は program を組み直さない。
    @Test
    def testWebGpuSameTreeBuildsOnce(): Unit \ {Assert, IO} =
        withDawnAnswer(colliding(0.1) :: colliding(0.1) :: Nil, (_, builds) -> Assert.assertEq(expected = 1, builds))
}
