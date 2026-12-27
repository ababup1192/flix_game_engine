// Render3d.StaticRows — 動かない物の集まり（Scene3d.staticGroup）の計画と描く行を、コマをまたいで持ち越す所（前半の側。GPU を呼ばない）。
// 集まりごとに 1 回だけ候補に分け、1 体ごとの値を詰め、場面の pass の行（頂点の色と不透明の材質）と影の地図の行を作る（build）。backend は答えを GPU に置いて毎コマ描く。
// 同じ集まりかは、名前・staticGroup で作った items の値そのもの（参照）・外した鍵・行の決め方の鍵（色の場面か奥行きの書き出しか・変種・alpha to coverage）で見る（中身は比べない・Cache）。
// 集まりの tint は鍵に入れない。行は白の tint で作り、毎コマの tint は 1 体ごとの値の色の列だけを書き直す（setTint）。
// WhyNot: tint を鍵に入れて替わるたびに作り直さない — 毎コマ違う色を渡すゲームで、行・buffer・bundle の全部が毎コマ作り直しになる。
// 作る仕事は段（BuildPhase）に分けてあり、staticGroup を作り直した集まりは前の控えを描きながら 1 コマに決まった時間ずつ進める（ensure）。
// 半透明（目から遠い順に毎コマ並べ直す）と骨つき（姿勢が毎コマ変わる）は持ち越さず、場面の計画へ通す（perFrameOf）。
// WhyNot: 持ち越す物を視錐台で間引かない — 持ち越した行は目の位置に依らず、間引くと目が動くたびに作り直しになる（遠くを描かないのは、集まりを区画に分けてゲームが載せ外しする）。
// backend は WebGPU（Render3d.WebGpuStatic）と GL（Render3d.GlStatic）。どちらも持ち越した行を場面の行の前に描く。
mod Render3d.StaticRows {
    import java.lang.Object
    import java.nio.ByteBuffer
    import java.nio.ByteOrder
    import java.util.IdentityHashMap
    use Render3d.Counts.Clock
    use Render3d.InstanceValues.{PackMode, floatsPerInstance, numberSpan, tintOffset}
    use Render3d.MaterialValues
    use Render3d.MeshTable
    use Render3d.SceneParams
    use Render3d.Batch.{MaterialBatch, SpanBatch}
    use Render3d.ScenePlan.{CarriedGrouping, MaterialRequest, Planner, carriedResultOf, groupCarried, materialsInOrder, splitGroups, startCarried, stepCarried, warnOnce}
    use Render3d.SceneList.{SceneList, Tables, buildSceneList, buildShadowList, contextOf, flagSameBinding, hasFlag, headAt, rowCountOf, setValuesAt, valuesAt}

    // ── 持ち越す物と毎コマの物 ──

    /// 集まりの物 i を持ち越すか（半透明でも骨つきでもない物）。
    pub def isCarriedItem(i: Scene3d.Instance3d): Bool =
        let fields = Scene3d.instanceFieldsOf(i);
        not Scene3d.Backend.isBlendedFields(fields) and (Option.isEmpty(fields#pose) or Option.isEmpty(Scene3d.skinningOf(i)))

    /// 場面の計画へ通す物: instances と、持ち越した集まりの持ち越さない物（carried の perFrame に、その集まり（scene の groups と同じ並び）の tint を掛けた物）。
    pub def perFrameOf(scene: Scene3d.Scene3dCmd, carried: List[CarriedRows]): List[Scene3d.Instance3d] =
        // WhyNot: 持ち越さない物が無い時に List.append を通さない — 第 1 引数の列を写し直すので、置いた物の数だけ毎コマ割り当てる。
        if (List.forAll(c -> List.isEmpty(c#perFrame), carried)) scene#instances
        else {
            let tinted = List.zipWith((g, c) -> perFrameTintedBy(tintOf(g), c#perFrame), scene#groups, carried);
            match List.foldRight((items, acc) -> List.append(items, acc), Nil, tinted) {
                case Nil  => scene#instances
                case rest => List.append(scene#instances, rest)
            }
        }

    /// items に集まりの tint c を掛けた物（白なら items のまま）。
    // WhyNot: 持ち越さない物の tint を build の時に掛けて持たない — 色が替わるたびに作り直しになる。半透明と骨つきは数が少ないので、毎コマ掛ける。
    def perFrameTintedBy(c: Color, items: List[Scene3d.Instance3d]): List[Scene3d.Instance3d] =
        if (c#r == 1.0 and c#g == 1.0 and c#b == 1.0) items
        else List.map(i -> { let t = Scene3d.instanceFieldsOf(i)#tint; Scene3d.withTint(Color.rgb(t#r * c#r, t#g * c#g, t#b * c#b), i) }, items)

    /// 場面の置いた物の数（instances と持ち越した集まりの物。MultiMesh の体は入れない・staticGroup を勧める知らせが数える数）。carried = 場面の持ち越した集まり。
    pub def placedCountOf(scene: Scene3d.Scene3dCmd, carried: List[CarriedRows]): Int32 =
        List.length(scene#instances) + List.sumWith(c -> c#placed + List.length(c#perFrame), carried)

    /// 場面の instances と groups の外していない物の数（並びを作らずに数える。MultiMesh の体は入れない）。
    pub def itemCountOf(scene: Scene3d.Scene3dCmd): Int32 =
        List.length(scene#instances) + List.sumWith(g -> {
            let r = Scene3d.staticGroupFieldsOf(g);
            List.count(kv -> not Set.memberOf(fst(kv), r#removed), r#items)
        }, scene#groups)

    /// 場面の MultiMesh の体の数（診断の置いた物の数に足す）。
    pub def multiMeshCountOf(scene: Scene3d.Scene3dCmd): Int32 = List.sumWith(MultiMesh3d.countOf, scene#multiMeshes)

    /// 場面の置いた物の内訳（FrameDiagnostics.InstanceKinds）。場面だけから出すので、GL と WebGPU の答えは同じ。
    /// 集まりの持ち越す物と持ち越さない物の分け方は build と同じ（集まりの値ごとに cache へ控え、集まりの数だけ引く）。
    /// withBatchable が偽なら looseBatchable は 0（材質と骨を見る手間を、診断を集めている間だけにする）。
    pub def instanceKindsOf(cache: IdentityCache.IdentityCache, withBatchable: Bool, scene: Scene3d.Scene3dCmd): FrameDiagnostics.InstanceKinds \ IO =
        instanceKindsWith(g -> groupSplitOf(cache, g), withBatchable, scene)

    /// instanceKindsOf の、集まり 1 つの分け方（持ち越す数, 持ち越さない数）を渡す形。
    pub def instanceKindsWith(split: Scene3d.StaticGroup -> (Int32, Int32) \ IO, withBatchable: Bool, scene: Scene3d.Scene3dCmd): FrameDiagnostics.InstanceKinds \ IO =
        let (grouped, perFrame) = List.foldLeft((acc, g) -> { let (a, b) = split(g); (fst(acc) + a, snd(acc) + b) }, (0, 0), scene#groups);
        { grouped = grouped, groupedPerFrame = perFrame, loose = List.length(scene#instances),
          looseBatchable = if (withBatchable) List.count(isCarriedItem, scene#instances) else 0, multiMesh = multiMeshCountOf(scene) }

    /// 集まり g の外していない物のうち、持ち越す数と持ち越さない数（build の分け方）。同じ値を cache に控えていれば分けない。
    def groupSplitOf(cache: IdentityCache.IdentityCache, g: Scene3d.StaticGroup): (Int32, Int32) \ IO =
        cachedSplit(cache, splitOf, g)

    /// 集まり g の分け方を cache から引き、無ければ split で分けて控える（同じ値の集まりを分けるのは 1 回）。
    pub def cachedSplit(cache: IdentityCache.IdentityCache, split: Scene3d.StaticGroup -> (Int32, Int32) \ IO, g: Scene3d.StaticGroup): (Int32, Int32) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let key = unchecked_cast(g as Object);
        match IdentityCache.lookup(cache, key) {
            case Some(found) =>
                let counts = unchecked_cast(found as Array[Int32, Global]);
                (Array.get(0, counts), Array.get(1, counts))
            case None =>
                let (n, m) = split(g);
                IdentityCache.put(cache, key, unchecked_cast((Array#{n, m} @ Global) as Object));
                (n, m)
        }
    }

    // WhyNot: 集まりの tint を掛けて分けない — 持ち越すかは tint に依らず（build は白で作る）、色を毎コマ替える集まりが毎コマ控えを外す。
    def splitOf(g: Scene3d.StaticGroup): (Int32, Int32) =
        let (carried, perFrame) = Scene3d.groupInstancesOf(untintedOf(g)) |> List.partition(isCarriedItem);
        (List.length(carried), List.length(perFrame))

    /// 場面 scene の置いた物の内訳を counts へ足す（内訳の欄は instances と同じく 1 場面ごとに足す）。
    pub def countKinds(counts: Render3d.Counts.Holders, scene: Scene3d.Scene3dCmd): Unit \ IO =
        let k = instanceKindsOf(counts#kindsCache, Render3d.Counts.isEnabled(counts), scene);
        Render3d.Counts.count(counts, Render3d.Counts.Counter.Grouped, k#grouped);
        Render3d.Counts.count(counts, Render3d.Counts.Counter.GroupedPerFrame, k#groupedPerFrame);
        Render3d.Counts.count(counts, Render3d.Counts.Counter.Loose, k#loose);
        Render3d.Counts.count(counts, Render3d.Counts.Counter.LooseBatchable, k#looseBatchable);
        Render3d.Counts.count(counts, Render3d.Counts.Counter.MultiMesh, k#multiMesh)

    /// 場面 scene の持ち越した行の決め方の鍵（ensure の variant）。色の場面か奥行きの書き出しか・場面の pass の変種（Render3d.ProgramKey.passVariantOf）・
    /// coverage = cutout を alpha to coverage の版にするか（Render3d.ScenePlan.coverageOf）。
    // WhyNot: 奥行きの書き出しの場面で色の場面の行を使わない — 奥行きの書き出しは cutout でも両面でも風でもない材質を頂点の色の道で描き、変種も既定で、行が違う。
    // WhyNot: 映り込みを切る場面（reflectionsOff）を鍵から外さない — 切らない場面で作った持ち越しの行は +sr のまま、切る場面で辿り続ける。
    // WhyNot: 奥行きの書き出しの near と range を鍵に入れない — 行には入らず、場面の値で渡す。
    pub def carriedKeyOf(coverage: Bool, scene: Scene3d.Scene3dCmd): String =
        let output = match scene#output {
            case Scene3d.Output.Color    => "color"
            case Scene3d.Output.Depth(_) => "depth"
        };
        output + Render3d.ProgramKey.variantKeyOf(Render3d.ProgramKey.passVariantOf(scene)) + (if (coverage) "+a2c" else "") + (if (Scene3d.Internal.ScreenInputs.reflectionsOff(scene)) "+nossr" else "")

    // ── 行を作る ──

    /// 集まり 1 つの持ち越す行。ranges = 色を描くときに視錐台の外を省ける区間・list = 場面の pass の行（頂点の色 → 不透明の材質。ビルボードと半透明の行は無い）・shadowList = 影の地図の行（形だけ・奥行きの書き出しの場面は空）・
    /// instances = 1 体ごとの値（list と shadowList の行の欄 3 が頭からの番号で指す）・instanceCount = その体の数・requests = 行の欄 1 が引く材質の問い合わせ・
    /// timeAt = list の values の中の uTime の位置（値の区画ごとに 1 つ）・time = values に書いた時刻（要素 1 つ）・placed = 持ち越す物の数・
    /// combinedAway = つないで描く物の数に出ない物の数（つないだ物の数 − つないだ形の数。描いた物の数へ足す）・meshSlots = 行の形の控え（毎コマ使った物にする）・perFrame = 集まりの持ち越さない物（半透明と骨つき。毎コマ場面の計画へ通す）。
    /// litAt = 色の pass の物の instances の中の番号（影の地図の行の物は含めない）・baseTint = その物の集まりの tint を掛ける前の tint（sRGB の rgb を 3 つずつ）・
    /// tint = instances の色の列に今書いてある集まりの tint（sRGB の rgb・要素 3 つ）。
    /// sceneParams = 場面の共通の値を書き直す位置（Render3d.SceneParams）。
    pub type alias CarriedRows = {
        ranges = List[(Int32, Render3d.StaticRanges.Row)], bounds = Option[Mesh3d.Bounds], list = SceneList, shadowList = SceneList, instances = ByteBuffer, instanceCount = Int32, requests = Vector[MaterialRequest],
        timeAt = Vector[Int32], time = Array[Float64, Global], sceneParams = SceneParams.Values, placed = Int32, combinedAway = Int32, meshSlots = Vector[MeshTable.Slot], perFrame = List[Scene3d.Instance3d],
        litAt = Array[Int32, Global], baseTint = Array[Float64, Global], tint = Array[Float64, Global]
    }

    /// 集まり g の tint を白にした集まり（行の骨組みと 1 体ごとの値は白で作り、tint は setTint で掛ける）。
    def untintedOf(g: Scene3d.StaticGroup): Scene3d.StaticGroup = Scene3d.withGroupTint(Color.rgb(1.0, 1.0, 1.0), g)

    def tintOf(g: Scene3d.StaticGroup): Color = Scene3d.staticGroupFieldsOf(g)#tint

    /// 集まり g の持ち越す物の行を 1 回で作る。resolve = 材質の問い合わせに順の番号で答える（backend。0 なら頂点の色で描く）・
    /// coverage = cutout を alpha to coverage の版にするか（carriedKeyOf に渡す物と同じ）・scene = 行の決め方（Output・変種）と絵の名前と時刻を引く場面。
    /// 形と絵の番号は tables で振る（GPU には作らない）。
    /// 1 回しか使わない形は 1 つの形につなぐ（Scene3d.StaticBatch・DrawMode.OneByOne ではつながない）。
    pub def build(planner: Planner, tables: Tables, resolve: Vector[MaterialRequest] -> Vector[Int32] \ ef, coverage: Bool, scene: Scene3d.Scene3dCmd,
                  g: Scene3d.StaticGroup): CarriedRows \ ef + IO =
        let (items, perFrame) = Scene3d.groupInstancesOf(untintedOf(g)) |> List.partition(isCarriedItem);
        let drawn = if (isCombining(planner)) Scene3d.StaticBatch.combineAllWith(planner#combineMode, items) else items;
        let (lit, shadow, requests, members) = groupCarried(planner, coverage, scene, drawn);
        rowsOf(planner, tables, resolve(requests), scene, { placed = List.length(items), drawn = List.length(drawn), bounds = Render3d.ScenePlan.StaticPlacement.groupBounds(drawn) }, perFrame, tintOf(g), (lit, shadow, requests, members))

    /// 集まりの 1 回しか使わない形をつなぐか（DrawMode.OneByOne は batch の鍵と順の比べ相手なので、つながずに物ごとに描く）。
    def isCombining(planner: Planner): Bool = planner#drawMode == Render3d.DrawMode.Instanced

    /// 候補に分けた答え grouped（groupCarried の形）と材質の答え orders から行を作る。counts = 持ち越す物の数（placed）と、つないだ後の描く物の数（drawn）。
    /// 行は集まりの tint を掛けずに作り、tint は最後に色の列へ書く（perFrame は掛けない物のまま）。
    def rowsOf(planner: Planner, tables: Tables, orders: Vector[Int32], scene: Scene3d.Scene3dCmd, counts: { placed = Int32, drawn = Int32, bounds = Option[Mesh3d.Bounds] }, perFrame: List[Scene3d.Instance3d],
               tint: Color, grouped: (List[Render3d.ScenePlan.Group], List[Render3d.Batch.SpanBatch], Vector[MaterialRequest], MutList[Render3d.MeshDraw, Global])): CarriedRows \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (lit, shadow, requests, members) = grouped;
        let (plain, materials) = splitGroups(lit, orders);
        let opaque = inBindingOrder(planner, materialsInOrder(planner, materials));
        let total = List.sumWith(b -> b#count, plain) + List.sumWith(d -> Render3d.Batch.batchOfMaterialBatch(d)#count, opaque) + List.sumWith(b -> b#count, shadow);
        let raw = ByteBuffer.allocateDirect(Int32.max(4, 4 * floatsPerInstance() * total)).order(ByteOrder.LITTLE_ENDIAN);
        let out = raw.asFloatBuffer();
        let scratch = Array.repeat(Global, floatsPerInstance(), 0.0f32);
        let next = Array#{0} @ Global;
        let litSpans: MutList[LitSpan, Global] = MutList.empty(Global);
        let numberLitSpan = numberSpan(out, scratch, Int32.maxValue(), next, members, PackMode.Lit);
        let numberLit = (b: Render3d.Batch.SpanBatch) -> {
            let numbered = numberLitSpan(b);
            MutList.push({ first = numbered#first, start = b#start, count = numbered#count }, litSpans);
            numbered
        };
        let numberedPlain = List.map(numberLit, plain);
        let numberedOpaque = opaque |> List.map(d -> Render3d.Batch.makeMaterialBatch(Render3d.Batch.handleOfMaterialBatch(d), Render3d.Batch.orderOfMaterialBatch(d), Render3d.Batch.kindOfMaterialBatch(d), Render3d.Batch.materialOfMaterialBatch(d), numberLit(Render3d.Batch.batchOfMaterialBatch(d))));
        let numberedShadow = List.map(numberSpan(out, scratch, Int32.maxValue(), next, members, PackMode.ShadowDepth), shadow);
        let ctx = contextOf(tables, scene);
        let list = buildSceneList(ctx, { plain = numberedPlain, skinned = Nil, opaque = numberedOpaque, blended = Nil, billboards = Nil });
        let shadowList = buildShadowList(ctx, numberedShadow, Nil, Nil);
        let spans = MutList.toList(litSpans);
        let (litAt, baseTint) = litTintsOf(members, spans);
        let candidates = spans |> List.filterMap(s -> if (s#count == 1) Render3d.StaticRanges.rowOf(s#first, MutList.get(s#start, members)) else None);
        // WhyNot: spans の順を行番号にしない。写しを読む材質は buildSceneList の中で後ろへ移る。
        let ranges = if (List.isEmpty(candidates)) Nil else region rc {
            let byFirst = Array.repeat(rc, Array.get(0, next), None);
            candidates |> List.forEach(r -> Array.put(Some(r), r#first, byFirst));
            List.range(0, Render3d.SceneList.rowCountOf(list)) |> List.filterMap(i ->
                if (Render3d.SceneList.countAt(list, i) != 1) None
                else Array.get(Render3d.SceneList.firstInstanceAt(list, i), byFirst) |> Option.map(r -> (i, r)))
        };
        let timeAt = shareSameValues(list);
        let rows = { ranges = ranges, bounds = if (Render3d.SceneList.hasCopyRows(list)) None else counts#bounds, list = list, shadowList = shadowList, instances = raw, instanceCount = Array.get(0, next), requests = requests, timeAt = timeAt,
                     time = Array#{scene#time} @ Global, sceneParams = SceneParams.valuesOf(tables#layouts, list, timeAt, scene#shaderParams), placed = counts#placed, combinedAway = counts#placed - counts#drawn, meshSlots = slotsOf(tables, list, shadowList), perFrame = perFrame,
                     litAt = litAt, baseTint = baseTint, tint = Array#{1.0, 1.0, 1.0} @ Global };
        discard setTint(rows, tint);
        rows
    }

    /// 描く順に並んだ材質の batch（materialsInOrder の答え）を、付け直しの要らない組（Render3d.SceneList.isSameBinding）ごとに集めた並び。
    /// 組は頭の batch が来た順・組の中は来た順。描く物の無い batch は組の頭として比べず、来た所に 1 つで置く。DrawMode.OneByOne は並べない。
    /// 不透明の行の順は同じ深さの面の勝ち方しか変えない（持ち越す物に半透明は無い・isCarriedItem）。
    // WhyNot: 来た順のまま描かない — 同じ program の中で絵の組の違う行が置いた順に交互に来て、行ごとに材質の絵と値を付け直す（retro3d で約 380 行のうち 25 行しか飛ばせなかった）。
    // WhyNot: 組を鍵だけで決めない — 鍵と isSameBinding の欄が食い違いうる。鍵は候補を絞るだけで組は isSameBinding が決めるので、組の中の続く行は必ず付け直しを飛ばす。
    // WhyNot: 場面の毎コマの行は並べない — 毎コマの代金になり、行の大半は持ち越しの行。
    def inBindingOrder(planner: Planner, batches: List[MaterialBatch[SpanBatch]]): List[MaterialBatch[SpanBatch]] =
        match planner#drawMode {
            case Render3d.DrawMode.Instanced => bindingRunsOf(batches)
            case Render3d.DrawMode.OneByOne  => batches
        }

    // WhyNot: 全部の組の頭と線形に比べない — lightmap の行（必ず付け直す）と 1 棟 1 材質の都市では組の数が行の数に近く、比べる回数が 2 乗になる
    //   （ScenePlan.inDrawOrder と同じ理由）。候補は (順の番号, handle, 絵の名前の並び) で引き、組を決めるのは isSameBinding だけ。
    def bindingRunsOf(batches: List[MaterialBatch[SpanBatch]]): List[MaterialBatch[SpanBatch]] = region rc {
        let runs = MutList.empty(rc);
        let candidates = Ref.fresh(rc, (Map.empty(): Map[(Int32, Int32, List[String]), List[Int32]]));
        batches |> List.forEach(d ->
            if (Render3d.Batch.batchOfMaterialBatch(d)#count <= 0 or Render3d.ProgramKey.lightmapOfKind(Render3d.Batch.kindOfMaterialBatch(d))) pushRun(rc, runs, d)
            else {
                let key = (Render3d.Batch.orderOfMaterialBatch(d), Render3d.Batch.handleOfMaterialBatch(d), Scene3d.Backend.materialTexReadsOf(Render3d.Batch.materialOfMaterialBatch(d)) |> List.map(fst));
                let found = Map.getWithDefault(key, Nil, Ref.get(candidates)) |> List.find(i -> Render3d.SceneList.isSameBinding(headOfRun(runs, i), d));
                match found {
                    case Some(i) => MutList.push(d, MutList.get(i, runs))
                    case None    =>
                        Ref.put(Map.insertWith((fresh, old) -> fresh ::: old, key, MutList.size(runs) :: Nil, Ref.get(candidates)), candidates);
                        pushRun(rc, runs, d)
                }
            });
        MutList.toList(runs) |> List.flatMap(MutList.toList)
    }

    def pushRun(rc: Region[r], runs: MutList[MutList[MaterialBatch[SpanBatch], r], r], d: MaterialBatch[SpanBatch]): Unit \ Read[r] + Write[r] =
        let group = MutList.empty(rc);
        MutList.push(d, group);
        MutList.push(group, runs)

    def headOfRun(runs: MutList[MutList[MaterialBatch[SpanBatch], r], r], i: Int32): MaterialBatch[SpanBatch] \ Read[r] =
        MutList.get(0, MutList.get(i, runs))

    /// 色の pass の物の並び 1 つ。first = instances の中の頭の番号・start = members の中の頭・count = 数。
    type alias LitSpan = { first = Int32, start = Int32, count = Int32 }

    /// spans の物の instances の中の番号と、その物の tint（members の draw の tint・sRGB の rgb を 3 つずつ）。
    def litTintsOf(members: MutList[Render3d.MeshDraw, Global], spans: List[LitSpan]): (Array[Int32, Global], Array[Float64, Global]) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let n = List.sumWith(s -> s#count, spans);
        let litAt = Array.repeat(Global, n, 0);
        let base = Array.repeat(Global, 3 * n, 1.0);
        let at = Array#{0} @ Global;
        spans |> List.forEach(s -> fillLitFrom(members, litAt, base, at, s, 0));
        (litAt, base)
    }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る fillLitFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def fillLitFrom(members: MutList[Render3d.MeshDraw, Global], litAt: Array[Int32, Global], base: Array[Float64, Global], at: Array[Int32, Global], s: LitSpan, k: Int32): Unit \ IO =
        if (k >= s#count) ()
        else {
            fillLitOne(members, litAt, base, at, s, k);
            fillLitFrom(members, litAt, base, at, s, k + 1)
        }

    @DontInline
    def fillLitOne(members: MutList[Render3d.MeshDraw, Global], litAt: Array[Int32, Global], base: Array[Float64, Global], at: Array[Int32, Global], s: LitSpan, k: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let j = Array.get(0, at);
        let tint = MutList.get(s#start + k, members)#fields#tint;
        Array.put(s#first + k, j, litAt);
        Array.put(tint#r, 3 * j, base);
        Array.put(tint#g, 3 * j + 1, base);
        Array.put(tint#b, 3 * j + 2, base);
        Array.put(j + 1, 0, at)
    }

    /// 行の 1 体ごとの値の色の列を、集まりの tint を掛けた色にする（前と同じ色なら何もせず偽・書き直したら真）。
    /// 偽なら instances は前のまま（backend は上げ直さない）。
    // WhyNot: 影の地図の行の物の色は書かない — 影の行は色を読まない。
    // WhyNot: 同じ集まりを tint の違う 2 つの場面で描く時に場面ごとに色を分けない — 書いた色は submit の前に効くので、後の場面の tint で両方を描く（setTime と同じ）。
    //   場面ごとに違う色が要るなら、集まりを名前を変えて 2 つ作る。
    pub def setTint(c: CarriedRows, tint: Color): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let now = c#tint;
        if (Array.get(0, now) == tint#r and Array.get(1, now) == tint#g and Array.get(2, now) == tint#b) false
        else {
            Array.put(tint#r, 0, now);
            Array.put(tint#g, 1, now);
            Array.put(tint#b, 2, now);
            writeTintFrom(c, tint, 0);
            true
        }
    }

    // WhyNot: 末尾を呼び出しで終えない — fillLitFrom と同じ。
    def writeTintFrom(c: CarriedRows, tint: Color, k: Int32): Unit \ IO =
        if (k >= Array.length(c#litAt)) ()
        else {
            writeTintOne(c, tint, k);
            writeTintFrom(c, tint, k + 1)
        }

    @DontInline
    def writeTintOne(c: CarriedRows, tint: Color, k: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let base = c#baseTint;
        let mixed = Color.rgb(Array.get(3 * k, base) * tint#r, Array.get(3 * k + 1, base) * tint#g, Array.get(3 * k + 2, base) * tint#b);
        let linear = if (mixed#r == 1.0 and mixed#g == 1.0 and mixed#b == 1.0) mixed else Texture3d.srgbToLinearColor(mixed);
        let at = 4 * (Array.get(k, c#litAt) * floatsPerInstance() + tintOffset());
        discard c#instances.putFloat(at, RenderUtil.f32(linear#r));
        discard c#instances.putFloat(at + 4, RenderUtil.f32(linear#g));
        discard c#instances.putFloat(at + 8, RenderUtil.f32(linear#b))
    }

    /// 前の材質の行と同じ付け方（flagSameBinding）の行の値の位置を前の行の値へ向け、残った値の区画の uTime の位置を返す。
    // WhyNot: 同じ付け方の行の値を別々に残さない — 1 棟ずつの都市では行が物の数だけあり、毎コマ時刻を書き直す区画が物の数だけになる。値は前の行と同じ中身。
    def shareSameValues(list: SceneList): Vector[Int32] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let times = MutList.empty(Global);
        let previous = Array#{-1} @ Global;
        shareFrom(list, times, previous, 0, rowCountOf(list));
        MutList.toArray(Global, times) |> Array.toVector
    }

    def shareFrom(list: SceneList, times: MutList[Int32, Global], previous: Array[Int32, Global], row: Int32, n: Int32): Unit \ IO =
        if (row >= n) ()
        else {
            shareOne(list, times, previous, row);
            shareFrom(list, times, previous, row + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — 行が物の数だけある集まりで shareFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    def shareOne(list: SceneList, times: MutList[Int32, Global], previous: Array[Int32, Global], row: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let at = valuesAt(list, row);
        let before = Array.get(0, previous);
        if (at < 0) ()
        else if (before >= 0 and hasFlag(list, row, flagSameBinding())) setValuesAt(list, row, before)
        else {
            Array.put(at, 0, previous);
            MutList.push(at + MaterialValues.drawValueFloats(), times)
        };
        ()
    }

    /// 行の values の場面の共通の値を params にする（行の材質が読む値が前と同じなら何もせず偽・書き直したら真）。
    pub def setShaderParams(c: CarriedRows, params: Map[String, Float64]): Bool \ IO = SceneParams.setParams(c#sceneParams, c#list, params)

    /// 行の頭の物の形の控え（list の後に shadowList）。
    def slotsOf(tables: Tables, list: SceneList, shadowList: SceneList): Vector[MeshTable.Slot] \ IO =
        let slotAt = (l: SceneList, row: Int32) -> MeshTable.slotOf(tables#meshes, tables#gen, headAt(l, row)#fields#mesh);
        let lit = Vector.range(0, rowCountOf(list)) |> Vector.map(row -> slotAt(list, row));
        let shadow = Vector.range(0, rowCountOf(shadowList)) |> Vector.map(row -> slotAt(shadowList, row));
        Vector.append(lit, shadow)

    /// 行の values の時刻を time にする（前と同じ時刻なら何もせず偽・書き直したら真）。
    pub def setTime(c: CarriedRows, time: Float64): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Array.get(0, c#time) == time) false
        else {
            let t = RenderUtil.f32(time);
            Vector.forEach(at -> Array.put(t, at, c#list#values), c#timeAt);
            Array.put(time, 0, c#time);
            true
        }
    }

    // ── 少しずつ作る ──

    /// 集まりを作る時に backend がする仕事（どれも今のコマの物を渡す）。tables = 前半の行の番号を振る表・resolve = 材質の問い合わせに順の番号で答える（build と同じ）・
    /// prepareMesh = 形 1 つを GPU に作る（中身の鍵もここで取る）・prepareMaterial = 材質 1 つの program を組む・place = 行を GPU に置く・
    /// uploadCount と uploadAt = 置いた物を描く前に GPU へ上げる物の数と、その k 番目を上げる仕事（材質の絵）・retire = 置いた物を手放す。
    pub type alias BuildSteps[a] = {
        tables = Tables, resolve = Vector[MaterialRequest] -> Vector[Int32] \ IO, prepareMesh = Mesh3d.Mesh3d -> Unit \ IO,
        prepareMaterial = MaterialRequest -> Unit \ IO, place = CarriedRows -> a \ IO, uploadCount = a -> Int32 \ IO, uploadAt = (a, Int32) -> Unit \ IO,
        retire = a -> Unit \ IO
    }

    /// 作る段。Keys = 持ち越す物の鍵（形の中身の鍵とつなぐ単位の鍵。Scene3d.StaticBatch.keysOf）を取る（1 つずつ。終えたらつなぐ計画を作る）・
    /// Combine = 計画の描く物を作る（1 つずつ。つなぐ物はここで 1 つの形にする）・
    /// Meshes = 形を GPU に作る（1 つずつ）・Group = 候補に分ける（groupChunk 体ずつ）・Materials = 材質の program を組む（1 つずつ）・
    /// Place = 行を作って置く（止めない最後の仕事）・Upload = 置いた物の絵を上げる（1 枚ずつ）・Done = 済んだ。
    pub enum BuildPhase with Eq {
        case Keys, Combine, Meshes, Group, Materials, Place, Upload, Done
    }

    /// 作りかけの集まり。source = 持ち越す物（つなぐ前）・keys = Keys の段で取った source の鍵（来た順）・plan = つなぐ計画（Keys の段を終えて作る）・
    /// combined = 計画の描く物（頭から順に足す）・coverage = build と同じ・
    /// items = 描く物（つないだ後。Combine の段を終えて決まる）・meshes = その形（同じ値は 1 つ）・perFrame = 持ち越さない物・grouping = 候補分けの作りかけ・
    /// requests = 分け終えた材質の問い合わせ・phase と next = 今の段とその段の次の番号（ここまでが Job）・made = 置いた物（Place の後）。
    // WhyNot: Build・BuildSteps・場面を record の型のまま a に多相な def の間で渡さない — Scene3dCmd・CarriedRows・Work の欄が
    //   式ごとに型の木へ展開され、a ごとの Monomorph が重い。包んだ enum を渡し、開くのは欄を読む所だけ。
    // WhyNot: a に依らない欄を made と 1 つの record に置かない — 段を進める大きな def が a に多相になり、a ごとに Monomorph で作り直される。
    pub enum Build[a](Job, Ref[Option[a], Global])

    /// 作りかけの集まりの、置いた物（a）に依らない部分。中身は JobRec。
    enum Job(JobRec)

    type alias JobRec = {
        source = Vector[Scene3d.Instance3d], keys = MutList[Scene3d.StaticBatch.ItemKeys, Global], plan = Ref[Vector[Scene3d.StaticBatch.PlanEntry], Global],
        combined = MutList[Scene3d.Instance3d, Global], coverage = Bool,
        items = Ref[Vector[Scene3d.Instance3d], Global], meshes = Ref[Vector[Mesh3d.Mesh3d], Global], perFrame = List[Scene3d.Instance3d], scene = SceneOf,
        grouping = Ref[CarriedGrouping, Global], requests = Ref[Vector[MaterialRequest], Global], phase = Ref[BuildPhase, Global], next = Array[Int32, Global],
        tint = Color
    }

    def jobOf(b: Build[a]): Job = match b { case Build.Build(job, _) => job }

    def jobPhaseOf(job: Job): Ref[BuildPhase, Global] = match job { case Job.Job(r) => r#phase }

    def phaseOf(b: Build[a]): Ref[BuildPhase, Global] = jobPhaseOf(jobOf(b))

    def madeOf(b: Build[a]): Ref[Option[a], Global] = match b { case Build.Build(_, made) => made }

    /// b の今の段。
    pub def buildPhaseOf(b: Build[a]): BuildPhase \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(phaseOf(b))
    }

    enum SceneOf(Scene3d.Scene3dCmd)

    def sceneRec(s: SceneOf): Scene3d.Scene3dCmd = match s { case SceneOf.SceneOf(r) => r }

    enum StepsOf[a](BuildSteps[a])

    def stepsRec(s: StepsOf[a]): BuildSteps[a] = match s { case StepsOf.StepsOf(r) => r }

    def tablesOf(s: StepsOf[a]): Tables = stepsRec(s)#tables

    def resolveOf(s: StepsOf[a], requests: Vector[MaterialRequest]): Vector[Int32] \ IO = (stepsRec(s)#resolve)(requests)

    def prepareMeshOf(s: StepsOf[a], mesh: Mesh3d.Mesh3d): Unit \ IO = (stepsRec(s)#prepareMesh)(mesh)

    def prepareMaterialOf(s: StepsOf[a], request: MaterialRequest): Unit \ IO = (stepsRec(s)#prepareMaterial)(request)

    def placeWith(s: StepsOf[a], rows: CarriedRows): a \ IO = (stepsRec(s)#place)(rows)

    def uploadCountOf(s: StepsOf[a], made: a): Int32 \ IO = (stepsRec(s)#uploadCount)(made)

    def uploadAtOf(s: StepsOf[a], made: a, i: Int32): Unit \ IO = (stepsRec(s)#uploadAt)(made, i)

    def retireOf(s: StepsOf[a]): a -> Unit \ IO = stepsRec(s)#retire

    /// 集まり g を作り始める（まだ何もしない）。coverage と scene は build と同じ。つながない描き方（isCombining が偽）は Meshes の段から始める
    /// （つなぐ描き方の描く物・形・候補分けは Combine の段を終えて入れる）。
    pub def startBuild(planner: Planner, coverage: Bool, scene: Scene3d.Scene3dCmd, g: Scene3d.StaticGroup): Build[a] \ IO =
        startBuildOf(planner, coverage, SceneOf.SceneOf(scene), g)

    def startBuildOf(planner: Planner, coverage: Bool, boxed: SceneOf, g: Scene3d.StaticGroup): Build[a] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Build.Build(startJobOf(planner, coverage, boxed, g), Ref.fresh(Global, None))
    }

    def isAutoGroup(name: String): Bool = String.startsWith({ prefix = "fge.auto." }, name)

    def startJobOf(planner: Planner, coverage: Bool, boxed: SceneOf, g: Scene3d.StaticGroup): Job \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (items, perFrame) = Scene3d.groupInstancesOf(untintedOf(g)) |> List.partition(isCarriedItem);
        // WhyNot: 自動切り替え時に頂点へ変換を焼き込むと丸めと初回の負荷が変わる。
        let combining = isCombining(planner) and not isAutoGroup(Scene3d.staticGroupFieldsOf(g)#name);
        let drawn = if (combining) Nil else items;
        Job.Job({ source = List.toVector(items), keys = MutList.empty(Global), plan = Ref.fresh(Global, Vector.empty()), combined = MutList.empty(Global), coverage = coverage,
          items = Ref.fresh(Global, List.toVector(drawn)), meshes = Ref.fresh(Global, distinctMeshesOf(drawn)), perFrame = perFrame, scene = boxed,
          grouping = Ref.fresh(Global, startCarried(planner, coverage, sceneRec(boxed), drawn)), requests = Ref.fresh(Global, Vector.empty()),
          phase = Ref.fresh(Global, if (combining) BuildPhase.Keys else BuildPhase.Meshes), next = Array#{0} @ Global,
          tint = tintOf(g) })
    }

    /// items の形（同じ値は 1 つ・来た順）。
    // WhyNot: 中身の鍵で重なりを除かない — 鍵を取るのは Keys と Meshes の段の仕事（SHA-256 を 1 つずつ）で、ここで取ると 1 コマにまとめて払う。
    def distinctMeshesOf(items: List[Scene3d.Instance3d]): Vector[Mesh3d.Mesh3d] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let seen: IdentityHashMap[Object, Object] = new IdentityHashMap();
        let out = MutList.empty(Global);
        items |> List.forEach(i -> {
            let mesh = Scene3d.instanceFieldsOf(i)#mesh;
            let key = unchecked_cast(mesh as Object);
            if (seen.containsKey(key)) () else { discard seen.put(key, key); MutList.push(mesh, out) }
        });
        MutList.toArray(Global, out) |> Array.toVector
    }

    /// b を、次の仕事に deadline（時計 clock の時刻）までの時間が残っている間（hasRoomFor）進める（残っていなくても 1 つは進める）。
    /// 全部の段が済んだら置いた物。
    pub def stepBuild(planner: Planner, steps: BuildSteps[a], b: Build[a], clock: Clock, deadline: Int64): Option[a] \ IO =
        stepBuildWith(planner, StepsOf.StepsOf(steps), b, clock, deadline)

    def stepBuildWith(planner: Planner, steps: StepsOf[a], b: Build[a], clock: Clock, deadline: Int64): Option[a] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        stepOnce(planner, steps, b);
        if (Ref.get(phaseOf(b)) == BuildPhase.Done) Ref.get(madeOf(b))
        else if (not hasRoomFor(clock, b, deadline)) None
        else stepBuildWith(planner, steps, b, clock, deadline)
    }

    /// b の次の仕事を deadline までに始めてよいか。重い仕事（Place と、頂点の多い形を作る仕事）は heavyRoomNs 以上残っている時だけ。
    def hasRoomFor(clock: Clock, b: Build[a], deadline: Int64): Bool \ IO =
        let left = deadline - clock();
        if (isHeavyNext(jobOf(b))) left >= heavyRoomNs() else left > 0i64

    /// job の次の仕事が重いか: Place（集まり 1 つの行を全部作る）か、heavyVertices 以上の頂点の形を作る仕事。
    def isHeavyNext(job: Job): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let Job.Job({ next = next, phase = phase, meshes = meshesRef | _ }) = job;
        let i = Array.get(0, next);
        match Ref.get(phase) {
            case BuildPhase.Place  => true
            case BuildPhase.Meshes =>
                let meshes = Ref.get(meshesRef);
                i < Vector.length(meshes) and Mesh3d.vertexCount(Vector.get(i, meshes)) >= heavyVertices()
            case _                 => false
        }
    }

    /// 重い仕事を始めるのに残っていてほしい時間（ns）。
    // WhyNot: 時計が少しでも残っていれば重い仕事を始める、としない — 形 1 つ・Place 1 回で数十 ms かかる物があり、予算の終わりの近くで始めると 1 コマが予算の何倍にもなる。
    // WhyNot: 仕事の重さを測って決めない — 重さは形の頂点の数と集まりの物の数で決まり、初めての仕事の前には測れない。
    def heavyRoomNs(): Int64 = frameBudgetNs() / 2i64

    /// 形を作る仕事を重いとみなす頂点の数。
    // WhyNot: もっと少なくしない — 小物の形まで重い扱いになり、予算の後半に形を 1 つも作らないコマが増えて作り終えるのが遅れる。
    // WhyNot: もっと多くしない — 頂点 4 千の形で PC の WebGPU の数 ms かかり、予算の終わりに始めると 1 コマが予算を大きく超える。
    def heavyVertices(): Int32 = 4000

    /// 候補分けで時計を見る間の物の数。
    def groupChunk(): Int32 = 32

    // WhyNot: 枝を呼び出しで終えない — 1 回しか回らない stepBuild のループが JIT から外れる（docs/performance.md の 13 節）。
    @DontInline
    def stepOnce(planner: Planner, steps: StepsOf[a], b: Build[a]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let Build.Build(job, made) = b;
        match Ref.get(jobPhaseOf(job)) {
            case BuildPhase.Place  => discard placeOf(planner, steps, b)
            case BuildPhase.Upload => Ref.get(made) |> Option.forEach(uploadOne(steps, job))
            case _                 => stepJob(planner, job, mesh -> prepareMeshOf(steps, mesh), request -> prepareMaterialOf(steps, request))
        };
        ()
    }

    /// job の Place より前の段の次の仕事を 1 つ進める。prepareMesh と prepareMaterial = BuildSteps の同じ名前の仕事。
    // WhyNot: 枝を呼び出しで終えない — stepOnce と同じ。
    @DontInline
    def stepJob(planner: Planner, job: Job, prepareMesh: Mesh3d.Mesh3d -> Unit \ IO, prepareMaterial: MaterialRequest -> Unit \ IO): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let Job.Job({ next = next, phase = phase, source = source, keys = keys, plan = planRef, combined = combined,
                      meshes = meshesRef, grouping = grouping, requests = requestsRef | _ }) = job;
        let i = Array.get(0, next);
        match Ref.get(phase) {
            case BuildPhase.Keys =>
                if (i >= Vector.length(source)) enterCombine(planner, job)
                else stepTo(job, i, () -> unsafe { Read[Global], Write[Global] } as IO { MutList.push(Scene3d.StaticBatch.keysWith(planner#combineMode, Vector.get(i, source)), keys) })
            case BuildPhase.Combine =>
                let plan = Ref.get(planRef);
                if (i >= Vector.length(plan)) finishCombine(planner, job)
                else stepTo(job, i, () -> unsafe { Read[Global], Write[Global] } as IO { MutList.push(Scene3d.StaticBatch.instanceWith(planner#combineMode, Vector.get(i, plan)), combined) })
            case BuildPhase.Meshes =>
                let meshes = Ref.get(meshesRef);
                if (i >= Vector.length(meshes)) enter(job, BuildPhase.Group)
                else stepTo(job, i, () -> prepareMesh(Vector.get(i, meshes)))
            case BuildPhase.Group =>
                if (stepCarried(Ref.get(grouping), groupChunk())) {
                    let (_, _, requests, _) = carriedResultOf(Ref.get(grouping));
                    Ref.put(requests, requestsRef);
                    enter(job, BuildPhase.Materials)
                } else ()
            case BuildPhase.Materials =>
                if (i >= Vector.length(Ref.get(requestsRef))) enter(job, BuildPhase.Place)
                else stepTo(job, i, () -> unsafe { Read[Global], Write[Global] } as IO { prepareMaterial(Vector.get(i, Ref.get(requestsRef))) })
            case BuildPhase.Place  => ()
            case BuildPhase.Upload => ()
            case BuildPhase.Done   => ()
        };
        ()
    }

    /// 取り終えた鍵からつなぐ計画を作り、Combine の段へ（繋ぎ方は鍵を取った時と同じ planner の combineMode）。
    def enterCombine(planner: Planner, job: Job): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let Job.Job({ keys = keys, source = source, plan = plan | _ }) = job;
        Ref.put(Scene3d.StaticBatch.planFromKeysWith(planner#combineMode, MutList.toVector(keys), source), plan);
        enter(job, BuildPhase.Combine)
    }

    /// 計画の描く物を作り終えた job の、描く物・形・候補分けを入れて Meshes の段へ。
    def finishCombine(planner: Planner, job: Job): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let Job.Job({ combined = combined, items = items, meshes = meshes, grouping = grouping, coverage = coverage, scene = scene | _ }) = job;
        let drawn = MutList.toList(combined);
        Ref.put(List.toVector(drawn), items);
        Ref.put(distinctMeshesOf(drawn), meshes);
        Ref.put(startCarried(planner, coverage, sceneRec(scene), drawn), grouping);
        enter(job, BuildPhase.Meshes)
    }

    /// 分け終えた b の行を作って置き、置いた物を返す（Upload の段へ進む）。
    def placeOf(planner: Planner, steps: StepsOf[a], b: Build[a]): a \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let Build.Build(job, madeRef) = b;
        let rows = rowsOfJob(planner, tablesOf(steps), requests -> resolveOf(steps, requests), job);
        let made = placeWith(steps, rows);
        Ref.put(Some(made), madeRef);
        enter(job, BuildPhase.Upload);
        made
    }

    /// 分け終えた job の行（resolve = 材質の問い合わせに順の番号で答える。BuildSteps の resolve）。
    def rowsOfJob(planner: Planner, tables: Tables, resolve: Vector[MaterialRequest] -> Vector[Int32] \ IO, job: Job): CarriedRows \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let Job.Job({ grouping = grouping, requests = requests, scene = scene, source = source, items = items, perFrame = perFrame, tint = tint | _ }) = job;
        let grouped = carriedResultOf(Ref.get(grouping));
        rowsOf(planner, tables, resolve(Ref.get(requests)), sceneRec(scene),
               { placed = Vector.length(source), drawn = Vector.length(Ref.get(items)),
                 bounds = Render3d.ScenePlan.StaticPlacement.groupBounds(Vector.toList(Ref.get(items))) }, perFrame, tint, grouped)
    }

    /// b を時計を見ずに全部の段まで進めて、置いた物を返す。
    def buildAll(planner: Planner, steps: StepsOf[a], b: Build[a]): a \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let made = match Ref.get(madeOf(b)) {
            case Some(placed) => placed
            case None         =>
                stepUntil(planner, steps, b, BuildPhase.Place);
                placeOf(planner, steps, b)
        };
        stepUntil(planner, steps, b, BuildPhase.Done);
        made
    }

    def stepUntil(planner: Planner, steps: StepsOf[a], b: Build[a], phase: BuildPhase): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Ref.get(phaseOf(b)) == phase) ()
        else {
            stepOnce(planner, steps, b);
            stepUntil(planner, steps, b, phase)
        }
    }

    /// 置いた物 made の、job の次の番号の物を上げる（残りが無ければ Done へ）。
    def uploadOne(steps: StepsOf[a], job: Job, made: a): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let i = Array.get(0, nextOf(job));
        if (i >= uploadCountOf(steps, made)) enter(job, BuildPhase.Done)
        else stepTo(job, i, () -> uploadAtOf(steps, made, i))
    }

    def nextOf(job: Job): Array[Int32, Global] = match job { case Job.Job(r) => r#next }

    def stepTo(job: Job, i: Int32, work: Unit -> Unit \ IO): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        work();
        Array.put(i + 1, 0, nextOf(job))
    }

    def enter(job: Job, phase: BuildPhase): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let Job.Job({ phase = phaseRef, next = next | _ }) = job;
        Ref.put(phase, phaseRef);
        Array.put(0, 0, next)
    }

    // ── 持ち越しの控え ──

    /// 集まり 1 つの控え。items = staticGroup で作った items の値だけを鍵に持つ表（参照で比べる）・removed = 作った時の外した鍵・
    /// payload = backend が置いた物・lastUsed = 最後に描いたコマの世代（要素 1 つ）・provisional = 仮の控え（quickPlannerOf の繋ぎ方で作った。描きながら本当の繋ぎ方で作り直す）。
    // WhyNot: items を Eq で比べない — 中身の比べは物の数だけ形と材質を辿り、持ち越しで省きたい仕事と同じ重さになる。
    /// variant = 作った時の行の決め方の鍵（carriedKeyOf。材質のプログラムの版と、材質を組む物が場面で違う）。
    type alias Entry[a] = { items = IdentityHashMap[Object, Object], removed = Set[String], variant = String, payload = a, lastUsed = Array[Int64, Global],
                            provisional = Bool }

    /// 作りかけの集まり 1 つ（作り直しの間は前の控えを描く）。items・removed・variant = 作っている集まり（Entry と同じ）・
    /// lastStep = 最後に進めたコマの世代（要素 1 つ）・planner = build を進める計画の状態（仮の作りかけは quickPlannerOf の物）・provisional = 仮の作りかけか。
    type alias Work[a] = { items = IdentityHashMap[Object, Object], removed = Set[String], variant = String, build = Build[a],
                           lastStep = Array[Int64, Global], planner = Planner, provisional = Bool }

    /// 持ち越しの控え（a = backend が GPU に置いた物）。entries = 集まりの名前 → 控えの列（同じ名前でも中身の違う集まりを 1 コマに何場面かで描くと 2 つ以上）・
    /// rebuilds = 名前 → 作り直した世代（新しい物が頭・Render3d.rebuildStreakLimit() 個まで）・
    /// sameItemsRebuilds = 名前 → items の値は同じまま外した鍵が替わって作り直した世代（noteSameItemsRebuild・並びは rebuilds と同じ）・works = 名前 → 作りかけの列（行の決め方の鍵ごとに 1 つ）・
    /// remakes = (名前, 行の決め方の鍵) → 作り終える前に別の値へ替わった回数（控えに当たるか作り終えたら 0 に戻す）・
    /// budget = (予算を決めたコマの世代, そのコマに少しずつ作るのを止める時刻（clock の時刻）, 予算切れの後の最低の時間を渡したコマの世代)・
    /// clock = 予算を測る時計。
    pub type alias Cache[a] = { entries = Ref[Map[String, List[Entry[a]]], Global], rebuilds = Ref[Map[String, List[Int64]], Global],
                                sameItemsRebuilds = Ref[Map[String, List[Int64]], Global],
                                works = Ref[Map[String, List[Work[a]]], Global], remakes = Ref[Map[(String, String), Int32], Global], budget = Array[Int64, Global],
                                clock = Clock, diagnostics = Ref[Bool, Global] }

    pub def freshCache(): Cache[a] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { entries = Ref.fresh(Global, Map.empty()), rebuilds = Ref.fresh(Global, Map.empty()), sameItemsRebuilds = Ref.fresh(Global, Map.empty()),
          works = Ref.fresh(Global, Map.empty()),
          remakes = Ref.fresh(Global, Map.empty()), budget = Array#{-1i64, 0i64, -1i64} @ Global, clock = Render3d.Counts.systemClock(),
          diagnostics = Ref.fresh(Global, false) }
    }

    /// 1 コマに少しずつ作る仕事へ使う時間（ns）。コマの初めて集まりを引いた時から数える。
    // WhyNot: ゲームから渡さない — 渡す口は pub が増え、先に払う宣言（withPreload3d）の形と一緒に決める。
    // WhyNot: もっと長くしない — 止めない最後の仕事（Place）と、置いた物を初めて描くコマの bundle の積みがこの上に乗る。
    def frameBudgetNs(): Int64 = 8000000i64

    /// 予算を使い切った後のコマでも、そのコマで最初に来た作りかけ 1 つはこの時間（ns）進める。
    // WhyNot: 予算を使い切ったら 1 段だけにしない — 形を作る段は 1 段が形 1 つで、同じコマに初めて見えた集まりを作ると、形の多い作り直しが何千コマも止まる。
    // WhyNot: 作りかけごとに渡さない — 区画に分けた集まりを一度に作り直すと、区画の数だけ予算の上に乗る。
    def minimumStepNs(): Int64 = 1000000i64

    /// 作り終える前に別の値へ替わるのがこの回数を超えたら、前の控えを描かずに 1 コマで作る（控えに当たるまで続ける）。
    // WhyNot: 替わるたびに作り直しを始めるだけにしない — 毎コマ新しい値を渡すゲームでは作り終えず、前の絵がいつまでも残る。
    def restartLimit(): Int32 = 2

    /// gen のコマに少しずつ作るのを止める時刻（そのコマで初めて呼んだ時に決める）。
    def deadlineOf(cache: Cache[a], gen: Int64): Int64 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Array.get(0, cache#budget) == gen) ()
        else {
            Array.put(gen, 0, cache#budget);
            Array.put((cache#clock)() + frameBudgetNs(), 1, cache#budget)
        };
        Array.get(1, cache#budget)
    }

    /// gen のコマの予算の締めを、今から budgetNs 後に開け直す（世代は進めない）。
    // WhyNot: 世代を進めて開け直さない — 世代は形の追い出し（MeshTable.trim）の古さにも使うので、ループの外で進めると先に上げた形を捨てる。
    pub def reopenBudget(cache: Cache[a], gen: Int64, budgetNs: Int64): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.put(gen, 0, cache#budget);
        Array.put((cache#clock)() + budgetNs, 1, cache#budget)
    }

    /// 開け直した予算の締めを、どの世代にも使わない状態へ戻す（同じ世代の次のコマが、切れた締めを引き継がず自分の予算を決める）。
    pub def clearBudget(cache: Cache[a]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.put(-1i64, 0, cache#budget)
    }

    /// 集まり g の持ち越した物。名前・items の値・外した鍵・行の決め方の鍵 variant（carriedKeyOf）が同じ控えがあればその物（tint は見ない。呼ぶ側が setTint で合わせる）。
    /// 無ければ steps で作る: 同じ名前・同じ variant の控えがあって items の値だけが違う時（staticGroup を作り直した）は、その控えを描きながら
    /// 1 コマに frameBudgetNs ずつ作り、作り終えたコマで替える。前の控えが無い時と、同じ items の値で外した鍵だけが違う時は、このコマで全部作る。
    /// 作る時は、同じ名前の控えのうち今のコマで使っていない物を steps#retire へ渡す（今のコマで使った物は、ほかの場面が描くので残す）。gen = 今のコマの世代。
    /// planner に仮の繋ぎ方（quickPlannerOf）がある時、前の控えの無い集まりはその繋ぎ方で仮の控えを作り、次のコマから仮の控えを描きながら本当の控えを作って替える。
    // WhyNot: 外した鍵だけ替わった時に前の控えを描かない — 拾って消した物が作り終えるまで残って見え、手に持った物と二重になる。
    // WhyNot: 前の控えが無い集まりを分けて作らない — 半分だけ見える集まりは壊れた絵で、何も無いのも物が消えて見える。先に払うのは起動と暗転の間（withPreload3d）。
    pub def ensure(planner: Planner, cache: Cache[a], gen: Int64, g: Scene3d.StaticGroup, variant: String, coverage: Bool, scene: Scene3d.Scene3dCmd,
                   steps: BuildSteps[a]): a \ IO =
        ensureWith(planner, cache, gen, g, variant, coverage, SceneOf.SceneOf(scene), StepsOf.StepsOf(steps))

    // WhyNot: 下の段（stepOrShow・finishNow・workFor ほか）を展開させない — a ごとの本文がこの def へ写され、ensureWith の Simplifier が重い。
    //   どれも集まり 1 つにコマ 1 回なので、呼び出しの代金は見えない。
    def ensureWith(planner: Planner, cache: Cache[a], gen: Int64, g: Scene3d.StaticGroup, variant: String, coverage: Bool, scene: SceneOf,
                   steps: StepsOf[a]): a \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let deadline = deadlineOf(cache, gen);
        let f = Scene3d.staticGroupFieldsOf(g);
        let items = unchecked_cast(f#items as Object);
        let held = Map.getWithDefault(f#name, Nil, Ref.get(cache#entries));
        match sameEntryOf(f, variant, items, held) {
            case Some(e) if e#provisional =>
                stepOrShow(planner, cache, gen, f, variant, steps, deadline, e, upgradeWorkFor(planner, cache, gen, g, variant, coverage, scene, retireOf(steps)))
            case Some(e) =>
                Array.put(gen, 0, e#lastUsed);
                settle(cache, f#name, variant, retireOf(steps));
                e#payload
            case None =>
                // WhyNot: 別のシーンで同名の自動区画が描かれていても、その内容を手動グループの代わりに表示しない。
                let shown = if (isAutoGroup(f#name)) None else shownWhileBuilding(held, variant, items);
                let work = shown |> Option.flatMap(_ -> workFor(planner, cache, gen, g, variant, coverage, scene, retireOf(steps)));
                match (shown, work) {
                    case (Some(e), Some(w)) => stepOrShow(planner, cache, gen, f, variant, steps, deadline, e, w)
                    case _ => finishNow(planner, cache, gen, g, variant, coverage, scene, steps)
                }
        }
    }

    /// 集まり g を variant で作った控えの lastUsed の入れ物（先に作った集まりを、控えを引き直さずに今のコマで使った物にするため）。
    pub def lastUsedCellOf(cache: Cache[a], g: Scene3d.StaticGroup, variant: String): Option[Array[Int64, Global]] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let f = Scene3d.staticGroupFieldsOf(g);
        let items = unchecked_cast(f#items as Object);
        let held = Map.getWithDefault(f#name, Nil, Ref.get(cache#entries));
        sameEntryOf(f, variant, items, held) |> Option.map(e -> e#lastUsed)
    }

    /// held のうち、f と同じ集まり（items の値・外した鍵）を variant で作った控え。
    def sameEntryOf(f: Scene3d.StaticGroupFields, variant: String, items: Object, held: List[Entry[a]]): Option[Entry[a]] \ IO =
        List.find(e -> isSameGroup(f, e) and e#variant == variant and e#items.containsKey(items), held)

    /// 作りかけ w を今のコマの予算まで進め、作り終えたら控えに入れてその物、まだなら前の控え shown の物。
    @DontInline
    def stepOrShow(planner: Planner, cache: Cache[a], gen: Int64, f: Scene3d.StaticGroupFields, variant: String, steps: StepsOf[a], deadline: Int64,
                   shown: Entry[a], w: Work[a]): a \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.put(gen, 0, w#lastStep);
        match stepBuildWith(w#planner, steps, w#build, cache#clock, deadlineWithMinimum(cache, gen, deadline)) {
            case Some(made) =>
                removeWork(cache, f#name, variant);
                Ref.put(Map.remove((f#name, variant), Ref.get(cache#remakes)), cache#remakes);
                insertEntry(planner, cache, gen, f, variant, made, isProvisionalBuild(w#provisional, w#build), retireOf(steps))
            case None =>
                Array.put(gen, 0, shown#lastUsed);
                shown#payload
        }
    }

    /// 予算を使い切っていて、このコマにまだ最低の時間を渡していなければ、今から minimumStepNs 後（渡したと控える）。ほかは deadline。
    def deadlineWithMinimum(cache: Cache[a], gen: Int64, deadline: Int64): Int64 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let now = (cache#clock)();
        if (now < deadline or Array.get(2, cache#budget) == gen) deadline
        else {
            Array.put(gen, 2, cache#budget);
            now + minimumStepNs()
        }
    }

    /// g をこのコマで作り終えて控えに入れた物（先に上げる宣言の作りかけがあれば、その続きから）。
    @DontInline
    def finishNow(planner: Planner, cache: Cache[a], gen: Int64, g: Scene3d.StaticGroup, variant: String, coverage: Bool, scene: SceneOf,
                  steps: StepsOf[a]): a \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let f = Scene3d.staticGroupFieldsOf(g);
        let report = Ref.get(cache#diagnostics);
        let start = if (report) (cache#clock)() else 0i64;
        let work = sameWorkOf(cache, f, variant);
        let result = match work {
            case Some(w) =>
                removeWork(cache, f#name, variant);
                let made = buildAll(w#planner, steps, w#build);
                insertEntry(planner, cache, gen, f, variant, made, isProvisionalBuild(w#provisional, w#build), retireOf(steps))
            case None =>
                dropWork(cache, f#name, variant, retireOf(steps));
                buildNow(planner, cache, gen, g, variant, coverage, scene, steps)
        };
        if (report) {
            let ns = (cache#clock)() - start;
            let resumed = Option.nonEmpty(work);
            println("[scene3d] finishNow gen=${gen} ns=${ns} resumed=${resumed} name='${f#name}' variant='${variant}'")
        } else ();
        result
    }

    /// f と同じ集まり（items の値・外した鍵）を variant で作っている作りかけ。
    def sameWorkOf(cache: Cache[a], f: Scene3d.StaticGroupFields, variant: String): Option[Work[a]] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let items = unchecked_cast(f#items as Object);
        Map.getWithDefault(f#name, Nil, Ref.get(cache#works))
            |> List.find(w -> w#variant == variant and w#items.containsKey(items) and f#removed == w#removed)
    }

    /// 先に上げる宣言の集まり g を、描かずに variant の行で作る。作り終えていればその物（控えを今のコマで使った物にする）、
    /// まだならこのコマの予算まで作りかけを進めて None（作り終えたコマはその物）。次の仕事に予算が残っていないコマは進めない（hasRoomFor）。
    /// 返した物の形と絵を今のコマで使った物にするのは backend（宣言にある間は置き場の上限で捨てない）。
    // WhyNot: 予算を使い切った後に最低の時間（minimumStepNs）を渡さない — 宣言の作りかけは急がない。渡すと集まりの数だけ作りかけが同時に進み、1 コマが予算の何倍にもなる。
    //   進まないコマが続かないのは、描き手がコマの頭（場面を描く前）に呼び、そのコマの予算を最初に決めるのが宣言の側だから（GL の preloadScene3d・WebGPU の Scenes.preload）。
    pub def prepareAhead(planner: Planner, cache: Cache[a], gen: Int64, g: Scene3d.StaticGroup, variant: String, coverage: Bool, scene: Scene3d.Scene3dCmd,
                         steps: BuildSteps[a]): Option[a] \ IO =
        prepareAheadWith(planner, cache, gen, g, variant, coverage, SceneOf.SceneOf(scene), StepsOf.StepsOf(steps))

    def prepareAheadWith(planner: Planner, cache: Cache[a], gen: Int64, g: Scene3d.StaticGroup, variant: String, coverage: Bool, scene: SceneOf,
                         steps: StepsOf[a]): Option[a] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let deadline = deadlineOf(cache, gen);
        let f = Scene3d.staticGroupFieldsOf(g);
        let items = unchecked_cast(f#items as Object);
        let held = Map.getWithDefault(f#name, Nil, Ref.get(cache#entries));
        match sameEntryOf(f, variant, items, held) {
            case Some(e) =>
                Array.put(gen, 0, e#lastUsed);
                Some(e#payload)
            case None =>
                // WhyNot: 自動の準備は通常描画と同じコマ。全区画で先読み予算の一部だけを使う。
                let auto = isAutoGroup(f#name);
                let limit = if (auto) deadline - frameBudgetNs() + 1000000i64 else deadline;
                stepAhead(planner, cache, gen, g, variant, coverage, scene, steps, limit)
        }
    }

    /// prepareAhead の、控えに無い集まり g の作りかけ（無ければ始める）を deadline まで進める形。
    @DontInline
    def stepAhead(planner: Planner, cache: Cache[a], gen: Int64, g: Scene3d.StaticGroup, variant: String, coverage: Bool, scene: SceneOf,
                  steps: StepsOf[a], deadline: Int64): Option[a] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let f = Scene3d.staticGroupFieldsOf(g);
        if ((cache#clock)() >= deadline) None
        else {
            let w = match sameWorkOf(cache, f, variant) {
                case Some(work) => work
                case None       => startFirstWork(planner, cache, gen, g, variant, coverage, scene, retireOf(steps))
            };
            // WhyNot: 重い仕事の通常の開始条件は自動準備の予算を超える。先頭の1件は進め、次の重い仕事は次のコマに回す。
            let auto = isAutoGroup(f#name);
            let room = if (auto) (cache#clock)() < deadline else hasRoomFor(cache#clock, w#build, deadline);
            if (not room) None
            else {
                Array.put(gen, 0, w#lastStep);
                match stepBuildWith(w#planner, steps, w#build, cache#clock, deadline) {
                    case Some(made) =>
                        removeWork(cache, f#name, variant);
                        Some(insertEntry(planner, cache, gen, f, variant, made, isProvisionalBuild(w#provisional, w#build), retireOf(steps)))
                    case None => None
                }
            }
        }
    }

    /// g の作りかけを始めて控える（同じ名前・variant の別の作りかけは捨てる）。
    def startWork(planner: Planner, cache: Cache[a], gen: Int64, g: Scene3d.StaticGroup, variant: String, coverage: Bool, scene: SceneOf,
                  retire: a -> Unit \ IO): Work[a] \ IO =
        startWorkWith(planner, false, cache, gen, g, variant, coverage, scene, retire)

    /// 前の控えの無い g の作りかけを始める: planner に仮の繋ぎ方（quickPlannerOf）があればその仮の作りかけ、無ければ startWork。
    def startFirstWork(planner: Planner, cache: Cache[a], gen: Int64, g: Scene3d.StaticGroup, variant: String, coverage: Bool, scene: SceneOf,
                       retire: a -> Unit \ IO): Work[a] \ IO = match quickPlannerOf(planner) {
        case Some(quick) => startWorkWith(quick, true, cache, gen, g, variant, coverage, scene, retire)
        case None        => startWork(planner, cache, gen, g, variant, coverage, scene, retire)
    }

    /// 仮の控えの g を本当の繋ぎ方で作り直す作りかけ（同じ集まりの本当の作りかけがあればそれ、無ければ始める）。
    def upgradeWorkFor(planner: Planner, cache: Cache[a], gen: Int64, g: Scene3d.StaticGroup, variant: String, coverage: Bool, scene: SceneOf,
                       retire: a -> Unit \ IO): Work[a] \ IO =
        match sameWorkOf(cache, Scene3d.staticGroupFieldsOf(g), variant) |> Option.filter(w -> not w#provisional) {
            case Some(w) => w
            case None    => startWork(planner, cache, gen, g, variant, coverage, scene, retire)
        }

    /// 前の控えの無い集まりを先に作る仮の繋ぎ方の計画の状態（planner の sharedShapes が立っている時だけ。その旗だけ下ろした物）。
    // WhyNot: 2 回以上使う小さな形を繋ぐ仕事（sharedShapes）を前の控えの無い集まりの最初の 1 枚に乗せない — 形を CPU で写して繋ぐ仕事と、
    //   繋いだ形を上げる仕事で retro3d の最初の 1 枚が 60 ms 延びた。先に旗を下ろして作った仮の控えを描き、本当の控えは描きながらコマの予算で作って替える。
    //   繋いでも繋がなくても GL の絵は同じ（gl-parity の staticBatchShared3d と staticBatchSharedInstances3d が 0 px）なので、替えたコマで絵は変わらない。
    def quickPlannerOf(planner: Planner): Option[Planner] =
        if (planner#combineMode#sharedShapes) Some({ combineMode = { vertexTints = planner#combineMode#vertexTints, sharedShapes = false } | planner })
        else None

    /// 仮の繋ぎ方で作り終えた b を仮の控えにするか（provisional = 仮の繋ぎ方で作ったか）。繋いでよい物に同じ形の鍵が 2 つ以上無ければ、
    /// 本当の繋ぎ方でも同じ計画になる（1 回しか使わない形の繋ぎ方は旗に依らない）ので仮にしない。
    // WhyNot: 2 回以上使う形が大きくて本当の繋ぎ方でも繋がない時まで見分けない — 繋ぐ上限は Scene3d.StaticBatch の中の数で、ここで写すと 2 か所で食い違う。
    //   見分けないと作り直しが 1 回増えるだけで、絵は同じ。
    def isProvisionalBuild(provisional: Bool, b: Build[a]): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        provisional and {
            let Job.Job({ keys = keys | _ }) = jobOf(b);
            let shapes = MutList.toList(keys) |> List.filter(k -> Option.nonEmpty(k#unit)) |> List.map(k -> k#shape);
            Set.size(List.toSet(shapes)) < List.length(shapes)
        }
    }

    def startWorkWith(planner: Planner, provisional: Bool, cache: Cache[a], gen: Int64, g: Scene3d.StaticGroup, variant: String, coverage: Bool, scene: SceneOf,
                      retire: a -> Unit \ IO): Work[a] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let f = Scene3d.staticGroupFieldsOf(g);
        let items = unchecked_cast(f#items as Object);
        dropWork(cache, f#name, variant, retire);
        let key: IdentityHashMap[Object, Object] = new IdentityHashMap();
        discard key.put(items, items);
        let w = { items = key, removed = f#removed, variant = variant, build = startBuildOf(planner, coverage, scene, g), lastStep = Array#{gen} @ Global,
                  planner = planner, provisional = provisional };
        Ref.put(Map.insert(f#name, w :: Map.getWithDefault(f#name, Nil, Ref.get(cache#works)), Ref.get(cache#works)), cache#works);
        w
    }

    /// g をこのコマで全部作って控えに入れた物。
    def buildNow(planner: Planner, cache: Cache[a], gen: Int64, g: Scene3d.StaticGroup, variant: String, coverage: Bool, scene: SceneOf,
                 steps: StepsOf[a]): a \ IO =
        let (buildPlanner, provisional) = match quickPlannerOf(planner) {
            case Some(quick) => (quick, true)
            case None        => (planner, false)
        };
        let b = startBuildOf(buildPlanner, coverage, scene, g);
        let made = buildAll(buildPlanner, steps, b);
        insertEntry(planner, cache, gen, Scene3d.staticGroupFieldsOf(g), variant, made, isProvisionalBuild(provisional, b), retireOf(steps))

    /// 作り直しの間に描く控え: held のうち variant が同じで items の値が違う物（一番最近描いた物）。items の値が同じ控えがあれば None（外した鍵だけが違う）。
    @DontInline
    def shownWhileBuilding(held: List[Entry[a]], variant: String, items: Object): Option[Entry[a]] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let same = List.filter(e -> e#variant == variant, held);
        if (List.exists(e -> e#items.containsKey(items), same)) None
        else List.foldLeft((acc, e) -> if (Option.exists(best -> Array.get(0, best#lastUsed) >= Array.get(0, e#lastUsed), acc)) acc else Some(e), None, same)
    }

    /// g の作りかけ（同じ集まりの作りかけがあればそれ、無ければ始める）。作り終えていない別の値の作りかけは捨てて始め直し、
    /// 始め直しが上限を超えた (名前, variant) は None（1 コマで作る。控えに当たるまで続ける）。
    @DontInline
    def workFor(planner: Planner, cache: Cache[a], gen: Int64, g: Scene3d.StaticGroup, variant: String, coverage: Bool, scene: SceneOf,
                retire: a -> Unit \ IO): Option[Work[a]] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let f = Scene3d.staticGroupFieldsOf(g);
        let same = sameWorkOf(cache, f, variant);
        let building = Map.getWithDefault(f#name, Nil, Ref.get(cache#works)) |> List.exists(w -> w#variant == variant);
        let remakes = Map.getWithDefault((f#name, variant), 0, Ref.get(cache#remakes)) + (if (building) 1 else 0);
        if (Option.nonEmpty(same)) same
        else {
            Ref.put(Map.insert((f#name, variant), remakes, Ref.get(cache#remakes)), cache#remakes);
            if (remakes > restartLimit()) {
                dropWork(cache, f#name, variant, retire);
                None
            } else Some(startWork(planner, cache, gen, g, variant, coverage, scene, retire))
        }
    }

    /// (name, variant) の集まりが控えに当たった: 作りかけを捨て（前の値へ戻った）、始め直しの数を 0 に戻す。
    @DontInline
    def settle(cache: Cache[a], name: String, variant: String, retire: a -> Unit \ IO): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Map.memberOf(name, Ref.get(cache#works))) dropWork(cache, name, variant, retire) else ();
        if (Map.memberOf((name, variant), Ref.get(cache#remakes))) Ref.put(Map.remove((name, variant), Ref.get(cache#remakes)), cache#remakes) else ()
    }

    /// 名前 name・variant の作りかけを外す（置いた物があれば retire へ）。
    def dropWork(cache: Cache[a], name: String, variant: String, retire: a -> Unit \ IO): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Map.getWithDefault(name, Nil, Ref.get(cache#works)) |> List.filter(w -> w#variant == variant) |> List.forEach(retireWork(retire));
        removeWork(cache, name, variant)
    }

    /// 名前 name・variant の作りかけを外す（置いた物は控えへ移したので手放さない）。
    def removeWork(cache: Cache[a], name: String, variant: String): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let rest = Map.getWithDefault(name, Nil, Ref.get(cache#works)) |> List.filter(w -> w#variant != variant);
        Ref.put(if (List.isEmpty(rest)) Map.remove(name, Ref.get(cache#works)) else Map.insert(name, rest, Ref.get(cache#works)), cache#works)
    }

    def retireWork(retire: a -> Unit \ IO, w: Work[a]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(madeOf(w#build)) |> Option.forEach(retire)
    }

    /// 作った物 made を控えに入れて返す（provisional = 仮の控えか）。同じ名前・同じ variant の控えのうち今のコマで使っていない物を retire へ渡す。
    /// 仮の控えを本当の控えに替えた時は、作り直しに数えない。
    // WhyNot: ほかの variant の控えを手放さない — 同じ集まりの別の場面（奥行きの書き出し）が、まだ作りかけの間に描いている前の控えかもしれない。使わなくなれば sweep が手放す。
    @DontInline
    def insertEntry(planner: Planner, cache: Cache[a], gen: Int64, f: Scene3d.StaticGroupFields, variant: String, made: a, provisional: Bool,
                    retire: a -> Unit \ IO): a \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let items = unchecked_cast(f#items as Object);
        let held = Map.getWithDefault(f#name, Nil, Ref.get(cache#entries));
        let removedOnly = isRemovedOnlyChange(f, variant, items, held);
        let upgraded = List.exists(e -> e#provisional and e#variant == variant and e#items.containsKey(items) and isSameGroup(f, e), held);
        let (usedNow, idle) = List.partition(e -> Array.get(0, e#lastUsed) == gen or e#variant != variant, held);
        List.forEach(e -> retire(e#payload), idle);
        if (upgraded) () else if (removedOnly) noteSameItemsRebuild(planner, cache, gen, f#name) else noteRebuild(planner, cache, gen, f#name);
        let key: IdentityHashMap[Object, Object] = new IdentityHashMap();
        discard key.put(items, items);
        let entry = { items = key, removed = f#removed, variant = variant, payload = made, lastUsed = Array#{gen} @ Global, provisional = provisional };
        Ref.put(Map.insert(f#name, entry :: usedNow, Ref.get(cache#entries)), cache#entries);
        made
    }

    /// 控え e の外した鍵が f と同じか（items の参照は呼ぶ側が比べる）。
    def isSameGroup(f: Scene3d.StaticGroupFields, e: Entry[a]): Bool = f#removed == e#removed

    /// name の集まりを gen に作り直したと控え、上限の数の作り直しが Render3d.Preload.rebuildWindow() の内に溜まったら 1 回知らせる。
    // WhyNot: 続いたコマで数えない — 跳ぶ間だけ外す物が替わるような、飛び飛びの作り直し（179 コマに 34 回）で鳴らない。
    def noteRebuild(planner: Planner, cache: Cache[a], gen: Int64, name: String): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let held = Map.getWithDefault(name, Nil, Ref.get(cache#rebuilds));
        let next = if (List.head(held) == Some(gen)) held else List.take(Render3d.rebuildStreakLimit(), gen :: held);
        Ref.put(Map.insert(name, next, Ref.get(cache#rebuilds)), cache#rebuilds);
        if (Render3d.Preload.isRebuildingOften(next))
            warnOnce(planner, "@staticGroup:" + name,
                "scene3d: 動かない物の集まり '${name}' を ${Render3d.Preload.rebuildWindow()} コマの内に ${Render3d.rebuildStreakLimit()} 回作り直した — 集まりは読み込みの時に 1 回作って毎コマ同じ値を渡す"
                + "（毎コマ staticGroup を呼ぶと items の値が毎コマ新しくなり持ち越せない。動く物・隠す物は withoutItems で外して instances に置く・名前が場面の中で重なっていないかも確かめる）")
        else ()
    }

    /// held に items の値と variant が同じ控えがあり、f の外した鍵がその控えと違うか（items の値は同じまま、外す組だけが替わった作り直しか）。
    def isRemovedOnlyChange(f: Scene3d.StaticGroupFields, variant: String, items: Object, held: List[Entry[a]]): Bool \ IO =
        List.find(e -> e#variant == variant and e#items.containsKey(items), held) |> Option.exists(e -> f#removed != e#removed)

    /// name の集まりを items の値は同じまま外す組だけ替えて gen に作り直したと控え、Render3d.Preload.rebuildWindow() の内に
    /// Render3d.rebuildStreakLimit() 回溜まったら 1 回知らせる（どの集まりでも 1 回だけ）。
    // WhyNot: noteRebuild の @staticGroup:名前 と 1 つにしない — あちらは items の値を毎コマ作る書き方（読み込みで 1 回作れば直る）で、
    //   こちらは型でも lint でも止められない withoutItems の渡し方。直し方が違う。
    def noteSameItemsRebuild(planner: Planner, cache: Cache[a], gen: Int64, name: String): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Render3d.ScenePlan.noteRemadeGroup(planner);
        let held = Map.getWithDefault(name, Nil, Ref.get(cache#sameItemsRebuilds));
        let next = if (List.head(held) == Some(gen)) held else List.take(Render3d.rebuildStreakLimit(), gen :: held);
        Ref.put(Map.insert(name, next, Ref.get(cache#sameItemsRebuilds)), cache#sameItemsRebuilds);
        if (Render3d.Preload.isRebuildingOften(next))
            warnOnce(planner, "@static-group-rebuild-hint",
                "scene3d: 動かない物の集まり '${name}' を、items は同じまま ${Render3d.Preload.rebuildWindow()} コマの内に ${List.length(next)} 回作り直した（外す組が替わった）"
                + " — withoutItems は外す組が替わった時だけ新しい値を作り、同じ組の間は同じ値を渡す。動く物は集まりに入れず instances に置く")
        else ()
    }

    /// idle のコマより長く描かなかった集まりの物と、長く進めなかった作りかけを retire へ渡して控えから外す。
    // WhyNot: 呼ぶ所へ展開させない — retire と中の lambda ごと backend の endFrame へ写され、呼び手の Simplifier が重い（clear・clearWhere・forEachHeld も同じ）。
    @DontInline
    pub def sweep(cache: Cache[a], gen: Int64, idle: Int64, retire: a -> Unit \ ef): Unit \ ef + IO =
        sweepEntries(cache#entries, gen, idle, retire);
        sweepWorks(cache#works, gen, idle, retire);
        dropDeadRemakes(cache)

    // WhyNot: sweep の本文に 2 つの foldを並べない — Map と List の fold と retire の閉包が 1 つの本文へ展開され、Simplifier が重い（下の @DontInline も同じ）。
    @DontInline
    def sweepEntries(entries: Ref[Map[String, List[Entry[a]]], Global], gen: Int64, idle: Int64, retire: a -> Unit \ ef): Unit \ ef + IO =
        let all = unsafe { Read[Global], Write[Global] } as IO { Ref.get(entries) };
        Map.forEach((key, es) -> {
            if (List.exists(isStaleEntry(gen, idle), es)) {
                retireStaleEntries(gen, idle, retire, es);
                let kept = List.filter(x -> not isStaleEntry(gen, idle, x), es);
                unsafe { Read[Global], Write[Global] } as IO {
                    let current = Ref.get(entries);
                    Ref.put(if (List.isEmpty(kept)) Map.remove(key, current) else Map.insert(key, kept, current), entries)
                }
            } else ()
        }, all)

    @DontInline
    def retireStaleEntries(gen: Int64, idle: Int64, retire: a -> Unit \ ef, es: List[Entry[a]]): Unit \ ef + IO =
        List.forEach((e: Entry[a]) -> if (isStaleEntry(gen, idle, e)) retire(e#payload) else (), es)

    @DontInline
    def sweepWorks(works: Ref[Map[String, List[Work[a]]], Global], gen: Int64, idle: Int64, retire: a -> Unit \ ef): Unit \ ef + IO =
        let all = unsafe { Read[Global], Write[Global] } as IO { Ref.get(works) };
        Map.forEach((key, ws) -> {
            if (List.exists(isStaleWork(gen, idle), ws)) {
                retireStaleWorks(gen, idle, retire, ws);
                let kept = List.filter(x -> not isStaleWork(gen, idle, x), ws);
                unsafe { Read[Global], Write[Global] } as IO {
                    let current = Ref.get(works);
                    Ref.put(if (List.isEmpty(kept)) Map.remove(key, current) else Map.insert(key, kept, current), works)
                }
            } else ()
        }, all)

    @DontInline
    def retireStaleWorks(gen: Int64, idle: Int64, retire: a -> Unit \ ef, ws: List[Work[a]]): Unit \ ef + IO =
        List.forEach((w: Work[a]) -> if (isStaleWork(gen, idle, w)) retireMade(retire, w) else (), ws)

    def isStaleEntry(gen: Int64, idle: Int64, e: Entry[a]): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.get(0, e#lastUsed) + idle < gen
    }

    def isStaleWork(gen: Int64, idle: Int64, w: Work[a]): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.get(0, w#lastStep) + idle < gen
    }

    /// 作りかけ w が置いた物があれば retire へ渡す。
    def retireMade(retire: a -> Unit \ ef, w: Work[a]): Unit \ ef + IO =
        unsafe { Read[Global], Write[Global] } as IO { Ref.get(madeOf(w#build)) } |> Option.forEach(retire)

    /// 控えにも作りかけにも無い名前の始め直しの数を外す。
    def dropDeadRemakes(cache: Cache[a]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let entries = Ref.get(cache#entries);
        let works = Ref.get(cache#works);
        Ref.put(Ref.get(cache#remakes) |> Map.filterWithKey((k, _) -> Map.memberOf(fst(k), entries) or Map.memberOf(fst(k), works)), cache#remakes)
    }

    /// 控えの物と作りかけを全部 retire へ渡して外す（材質の番号が替わった時・描き手を手放す時）。
    @DontInline
    pub def clear(cache: Cache[a], retire: a -> Unit \ ef): Unit \ ef + IO =
        let esAll = unsafe { Read[Global], Write[Global] } as IO { Ref.get(cache#entries) };
        Map.forEach((_, es) -> List.forEach(e -> retire(e#payload), es), esAll);
        unsafe { Read[Global], Write[Global] } as IO { Ref.put(Map.empty(), cache#entries) };
        let wsAll = unsafe { Read[Global], Write[Global] } as IO { Ref.get(cache#works) };
        Map.forEach((_, ws) -> List.forEach(w -> unsafe { Read[Global], Write[Global] } as IO { Ref.get(madeOf(w#build)) } |> Option.forEach(retire), ws), wsAll);
        unsafe { Read[Global], Write[Global] } as IO {
            Ref.put(Map.empty(), cache#works);
            Ref.put(Map.empty(), cache#remakes)
        }

    /// 控えの物と、置いた後の作りかけ（上げる段）のうち、置いた物の isBroken が真の物を retire へ渡して外す（置き場が形か絵を捨てた時。isBroken = 捨てた番号を行が持つ）。
    /// 置く前の作りかけは残す（行と番号は Place で振るので、捨てた番号を持たない）。
    // WhyNot: 置き場が何か捨てたら控えと作りかけを全部外す、としない — 上限を超えたゲームでは関わりの無い絵が数コマごとに捨てられ、そのたびに描いている集まりと宣言の集まりを全部作り直す。
    // WhyNot: 始め直しの数（remakes）を消さない — 数は値が替わり続ける集まりを 1 コマで作る道へ移すための物で、置き場の都合で外した作りかけは値が替わったのではない。
    @DontInline
    pub def clearWhere(cache: Cache[a], isBroken: a -> Bool \ ef, retire: a -> Unit \ ef): Unit \ ef + IO =
        clearEntriesWhere(cache#entries, isBroken, retire);
        clearWorksWhere(cache#works, isBroken, retire)

    def clearEntriesWhere(entries: Ref[Map[String, List[Entry[a]]], Global], isBroken: a -> Bool \ ef, retire: a -> Unit \ ef): Unit \ ef + IO =
        let split = partitionEntries(isBroken, unsafe { Read[Global], Write[Global] } as IO { Ref.get(entries) });
        Map.forEach((_, parts) -> retireEntries(retire, fst(parts)), split);
        unsafe { Read[Global], Write[Global] } as IO { Ref.put(keptOf(split), entries) }

    def clearWorksWhere(works: Ref[Map[String, List[Work[a]]], Global], isBroken: a -> Bool \ ef, retire: a -> Unit \ ef): Unit \ ef + IO =
        let split = partitionWorks(isBroken, unsafe { Read[Global], Write[Global] } as IO { Ref.get(works) });
        Map.forEach((_, parts) -> retireWorks(retire, fst(parts)), split);
        unsafe { Read[Global], Write[Global] } as IO { Ref.put(keptOf(split), works) }

    // WhyNot: clearEntriesWhere・clearWorksWhere の本文で partition と foldを書かない — isBroken と retire の閉包ごと 1 つの本文へ展開され、Simplifier が重い（下の @DontInline も同じ）。
    @DontInline
    def partitionEntries(isBroken: a -> Bool \ ef, all: Map[String, List[Entry[a]]]): Map[String, (List[Entry[a]], List[Entry[a]])] \ ef =
        Map.map(List.partition((e: Entry[a]) -> isBroken(e#payload)), all)

    @DontInline
    def partitionWorks(isBroken: a -> Bool \ ef, all: Map[String, List[Work[a]]]): Map[String, (List[Work[a]], List[Work[a]])] \ ef + IO =
        Map.map(List.partition(isMadeWhere(isBroken)), all)

    @DontInline
    def retireEntries(retire: a -> Unit \ ef, es: List[Entry[a]]): Unit \ ef =
        List.forEach((e: Entry[a]) -> retire(e#payload), es)

    @DontInline
    def retireWorks(retire: a -> Unit \ ef, ws: List[Work[a]]): Unit \ ef + IO =
        List.forEach(retireMade(retire), ws)

    /// 分けた (外す物, 残す物) の残す物のうち、空でない名前だけの Map。
    @DontInline
    def keptOf(split: Map[String, (List[b], List[b])]): Map[String, List[b]] =
        split |> Map.map(snd) |> Map.filter(xs -> not List.isEmpty(xs))

    /// 作りかけ w が置いた物を持ち、それが isBroken に当たるか。
    def isMadeWhere(isBroken: a -> Bool \ ef, w: Work[a]): Bool \ ef + IO =
        unsafe { Read[Global], Write[Global] } as IO { Ref.get(madeOf(w#build)) } |> Option.exists(isBroken)

    /// 控えにある集まりの物の数。
    pub def sizeOf(cache: Cache[a]): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Map.foldLeft((n, es) -> n + List.length(es), 0, Ref.get(cache#entries))
    }

    /// 作りかけの集まりの数。
    pub def buildingCountOf(cache: Cache[a]): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Map.foldLeft((n, ws) -> n + List.length(ws), 0, Ref.get(cache#works))
    }

    /// 控えにある物を全部 f に渡す（コマの終わりに backend が中の物を締める）。
    @DontInline
    pub def forEachHeld(f: a -> Unit \ ef, cache: Cache[a]): Unit \ ef + IO =
        let all = unsafe { Read[Global], Write[Global] } as IO { Ref.get(cache#entries) };
        Map.forEach((_, es) -> List.forEach(e -> f(e#payload), es), all)
}
