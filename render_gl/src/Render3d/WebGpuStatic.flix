// Render3d.WebGpuStatic — 動かない物の集まりの持ち越した行（Render3d.StaticRows）を GPU に置いて毎コマ描く所（WebGPU の backend）。
// 集まりごとに 1 体ごとの値の buffer と材質の値の buffer を 1 回だけ作って書き、毎コマは形と絵を使った物にして、時刻が変わった値の区画だけ書き直す。
// 描くのは場面の pass の空の後・場面の行の前（場面の行の頭は不透明の行なので、半透明の行は持ち越した物より後に重なる）と、場面の影の地図の pass。奥行きの書き出しの場面も同じ。
// 行は描き先の形式・標本・pass ごとの render bundle に 1 回だけ積み、毎コマはその bundle を流す（runBundle）。group 0 か材質の絵が替わったら積み直す。
// WhyNot: 持ち越した buffer と bundle を作り直す時にその場で手放さない — 同じ encoder の前の場面がまだ submit していない pass で読んでいる。
//   2D の描き手の submit の後（afterSubmit）でも手放さない — コマの途中の submit の後に、同じコマの後の場面が前に引いた物を描く。コマを締めた後（endFrame）に手放す。
mod Render3d.WebGpuStatic {
    import fge.webgpu.BindGroup
    import fge.webgpu.Buffer
    import fge.webgpu.BufferUsage
    import fge.webgpu.RenderBundle
    import fge.webgpu.RenderCommands
    import fge.webgpu.RenderPass
    import fge.webgpu.TextureFormat
    import fge.webgpu.WebGpu
    import java.lang.Object
    import java.lang.System
    import java.util.Objects
    import java.nio.ByteBuffer
    import java.nio.ByteOrder
    use Render3d.{TextureSource}
    use Render3d.MeshTable
    use Render3d.SceneParams
    use Render3d.ScenePlan.{Planner}
    use Render3d.SceneList.{SceneList, SceneRowKind, flagSameBinding, hasFlag, kindAt, readAt, readCountAt, rowCountOf, valuesAt}
    use Render3d.StaticRows
    use Render3d.StaticRows.{CarriedRows}
    use Render3d.WebGpuMaterials
    use Render3d.WebGpuRows.{uploadRows}

    /// 持ち越した集まり 1 つを GPU に置いた物。rows = 前半の行・programs = 行の欄 1 が引く材質の program・instances = 1 体ごとの値の buffer（頭から）・
    /// values = 材質の値の buffer の並び（頭が作った時の物・ValueSet）・current = 今描いている場面が読む物（stage が決める）・textureRows = 毎コマ材質の絵を使った物にする行（値を分け合わない材質の行）・
    /// bundles = 積んだ bundle（鍵 = 描き先・形式・標本・pass の字）・litCounts と shadowCounts = 色の pass の行と影の地図の行の診断の数（作った時に 1 回数える）・
    /// textureHandles = 行が読む材質の絵の表の番号（作った時に 1 回集める）・serial = 置いた時の通し番号（影の地図の控えの鍵）・
    /// textureReads = textureRows の行が読む絵の (名前, 使い方)（作った時に 1 回集める・WebGpuMaterials.textureReadsAt）。
    pub type alias Carried = {
        rows = CarriedRows, programs = Vector[Option[WebGpuMaterials.Program]], instances = Buffer, values = Ref[List[ValueSet], Global], current = Ref[ValueSet, Global], textureRows = Vector[Int32],
        textureReads = Vector[(String, Texture3d.TextureUse)],
        staging = ByteBuffer, bundles = Ref[Map[String, Bundle], Global], litCounts = RowCounts, shadowCounts = RowCounts, textureHandles = Set[Int32], serial = Int64
    }

    /// 材質の値の buffer 1 つ（rows#list#values を頭から）。number = 集まりの中の番号（bundle の鍵）・time と params = buffer に書いてある時刻（要素 1 つ）と場面の共通の値
    /// （Render3d.SceneParams の last の並び）・lastUsed = 最後に場面が読んだコマの世代（要素 1 つ）。
    // WhyNot: 集まりに 1 つだけにしない — 書いた値は submit の前に効くので、同じ集まりを 1 コマに時刻か共通の値の違う 2 つの場面で描くと、後の場面の値で両方を描く。
    pub type alias ValueSet = { number = Int32, buffer = Buffer, time = Array[Float64, Global], params = Array[Float64, Global], lastUsed = Array[Int64, Global] }

    /// 行の診断の数。counts = Render3d.Counts の入れ物と同じ並びの足す数・drawn = 描く物の数。
    // WhyNot: 毎コマ行を数え直さない — 持ち越した行は物の数だけあり、数え直しが持ち越しで省いた仕事と同じ重さになる。
    pub type alias RowCounts = { counts = Array[Int32, Global], drawn = Int32 }

    def rowCountsOf(list: SceneList): RowCounts \ IO =
        let holder = Render3d.Counts.freshHolders();
        let drawn = Render3d.WebGpuRows.countRowsOf(holder, list);
        { counts = holder#countsHolder, drawn = drawn }

    /// t の数を state の入れ物へ足す。
    pub def addRowCounts(state: Render3d.Counts.Holders, t: RowCounts): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.forEachWithIndex((i, n) -> if (n == 0) () else Array.put(Array.get(i, state#countsHolder) + n, i, state#countsHolder), t#counts)
    }

    /// 積んだ bundle 1 つ。selection = 描いた区間（カメラが動いても区間が同じなら使い回せる）・group = 積んだ時の group 0（参照で比べる）・epoch = 積んだ時の材質の絵の世代（WebGpuMaterials.textureEpochOf）・
    /// groups = 積んだ行の group 1（bundle と一緒に手放す）・lastUsed = 最後に流したコマの世代（要素 1 つ）。
    pub type alias Bundle = { selection = Render3d.StaticRanges.Selection, bundle = RenderBundle, group = BindGroup, epoch = Int64, groups = List[BindGroup], lastUsed = Array[Int64, Global] }

    /// 状態。cache = 集まりの持ち越しの控え・retired = コマを締めた後に手放す物・recorded = bundle を積んだ回数（要素 1 つ・テストが使い回しを見る）・placed = 置いた集まりの数。
    pub type alias StaticCache = { cache = StaticRows.Cache[Carried], retired = Ref[List[Unit -> Unit \ IO], Global], recorded = Array[Int32, Global], placed = Array[Int64, Global] }

    pub def fresh(): StaticCache \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { cache = StaticRows.freshCache(), retired = Ref.fresh(Global, Nil), recorded = Array#{0} @ Global, placed = Array#{0i64} @ Global }
    }

    /// 集まりの行を作る材料（どれも 3D の描き手の持ち物）。tables = 前半の行の番号を振る表・allocator = 形を作る関数の組・
    /// noteBuild = 材質の program を初めて組んだ知らせ・sourceOf = 場面の材質の絵の引き先・registered = 登録の絵の引き先。
    pub type alias Builder = {
        gpu = WebGpu, planner = Planner, materials = WebGpuMaterials.Materials, tables = Render3d.SceneList.Tables, allocator = MeshTable.MeshAllocator,
        noteBuild = String -> Unit \ IO, sourceOf = Scene3d.Scene3dCmd -> TextureSource, registered = WebGpuMaterials.Registered
    }

    /// この数のコマ描かなかった集まりの持ち越しは手放す（描き先の Render3d.WebGpuRenderer の idleTargetFrames と同じ）。
    def idleFrames(): Int64 = 128i64

    /// 場面 scene の持ち越す集まりの物（同じ集まりが続くコマは作らずに前の物。色の場面と奥行きの書き出しの場面は別の物）。
    // WhyNot: alpha to coverage の版で行を作らない — WebGPU の backend は alpha to one を答えない（Render3d.WebGpuMaterials の頭）。
    pub def carriedOf(st: StaticCache, b: Builder, scene: Scene3d.Scene3dCmd): List[Carried] \ IO =
        let variant = StaticRows.carriedKeyOf(false, scene);
        let steps = stepsOf(st, b, scene);
        scene#groups |> List.map(g -> {
            let c = StaticRows.ensure(b#planner, st#cache, b#tables#gen, g, variant, false, scene, steps);
            applyTint(b#gpu, c, g);
            c
        })

    /// 集まり g の tint を持ち越した物 c の色の列へ合わせる（替わった時だけ 1 体ごとの値の buffer を書き直す。行・bundle は作り直さない）。
    // WhyNot: bundle を積み直さない — bundle は buffer を参照するだけで、書き直した中身は次に流す時から効く。
    def applyTint(gpu: WebGpu, c: Carried, g: Scene3d.StaticGroup): Unit \ IO =
        if (StaticRows.setTint(c#rows, Scene3d.staticGroupFieldsOf(g)#tint)) {
            let bytes = c#rows#instanceCount * Render3dWgsl.instanceBytes();
            if (bytes > 0) gpu.writeBuffer(c#instances, 0i64, c#rows#instances, 0, bytes) else ()
        } else ()

    /// 先に上げる宣言の集まり g を、場面 scene の行で描かずに作る（作り終えていれば真）。
    /// 作り終えた集まりの形と材質の絵は今のコマで使った物にし、その集まりの控えと形と絵の lastUsed の入れ物を返す（描かない間も置き場の上限で捨てない）。
    // WhyNot: 絵を先に上げた物（Preloaded の textures）として後回しにするだけにしない — 宣言の物だけで上限を超えると結局捨て、捨てた絵の番号を持つ集まりを作り直す（endFrame）。
    //   作り直した集まりがまた絵を作って上限を超え、作り終えた後も数コマごとに作り直しが続く。
    pub def prepareAhead(st: StaticCache, b: Builder, scene: Scene3d.Scene3dCmd, g: Scene3d.StaticGroup): Option[Vector[Array[Int64, Global]]] \ IO =
        let variant = StaticRows.carriedKeyOf(false, scene);
        let made = StaticRows.prepareAhead(b#planner, st#cache, b#tables#gen, g, variant, false, scene, stepsOf(st, b, scene));
        made |> Option.forEach(keep(b, b#tables#gen));
        made |> Option.map(c -> Vector.append(Vector.map(s -> s#lastUsed, c#rows#meshSlots),
                                              Vector.append(Render3d.TextureTable3d.lastUsedCellsOf(WebGpuMaterials.texturesOf(b#materials), c#textureHandles),
                                                            Option.toList(StaticRows.lastUsedCellOf(st#cache, g, variant)) |> List.toVector)))

    /// 持ち越した物 c の形と材質の絵を、作り直さずにコマ gen で使った物にする。
    def keep(b: Builder, gen: Int64, c: Carried): Unit \ IO =
        MeshTable.touchSlots(c#rows#meshSlots, gen);
        Render3d.TextureTable3d.touchHandles(WebGpuMaterials.texturesOf(b#materials), gen, c#textureHandles)

    /// 集まりを作る仕事（StaticRows.BuildSteps）: 形を作る・材質の program を組む・行を置く・材質の絵を 1 枚ずつ上げる。
    def stepsOf(st: StaticCache, b: Builder, scene: Scene3d.Scene3dCmd): StaticRows.BuildSteps[Carried] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let programs = Ref.fresh(Global, Vector.empty());
        let source = lazy b#sourceOf(scene);
        let kept = Ref.fresh(Global, Set.empty());
        { tables = b#tables, resolve = resolveInto(b, programs),
          prepareMesh = prepareMesh(b),
          prepareMaterial = prepareMaterial(b),
          place = placeNext(st, b, programs),
          uploadCount = uploadCountOf,
          uploadAt = uploadTextureAt(b, source, kept),
          retire = retire(st) }
    }

    /// requests への材質の program を programs に控え、順の番号を返す。
    def resolveInto(b: Builder, programs: Ref[Vector[Option[WebGpuMaterials.Program]], Global], requests: Vector[Render3d.ScenePlan.MaterialRequest]): Vector[Int32] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let found = WebGpuMaterials.programsFor(b#materials, b#noteBuild, requests);
        Ref.put(found, programs);
        WebGpuMaterials.ordersOf(found)
    }

    def prepareMesh(b: Builder, mesh: Mesh3d.Mesh3d): Unit \ IO = discard MeshTable.ensure(b#tables#meshes, b#allocator, b#tables#gen, mesh)

    def prepareMaterial(b: Builder, request: Render3d.ScenePlan.MaterialRequest): Unit \ IO =
        discard WebGpuMaterials.programsFor(b#materials, b#noteBuild, Vector#{request})

    def placeNext(st: StaticCache, b: Builder, programs: Ref[Vector[Option[WebGpuMaterials.Program]], Global], rows: CarriedRows): Carried \ IO = unsafe { Read[Global], Write[Global] } as IO {
        placeCarried(b, nextSerial(st), Ref.get(programs), rows)
    }

    def uploadCountOf(c: Carried): Int32 = Vector.length(c#textureRows)

    /// c の k 番目の材質の絵を上げる。kept = 使った物にした c（1 体ごとの値の buffer の identityHashCode）。
    // WhyNot: 上げ終えた絵を上げる段の間に古いままにしない — 置き場の上限を超えたゲームでは 2 コマ後に捨てられ、その番号を持つ作りかけを外して始め直し、上げる段が数コマかかる集まりは作り終わらない。
    def uploadTextureAt(b: Builder, source: Lazy[TextureSource], kept: Ref[Set[Int32], Global], c: Carried, k: Int32): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let id = System.identityHashCode(c#instances);
        if (Set.memberOf(id, Ref.get(kept))) () else { Ref.put(Set.insert(id, Ref.get(kept)), kept); keep(b, b#tables#gen, c) };
        WebGpuMaterials.uploadTexturesAt(b#materials, force source, b#registered, b#tables#gen, c#rows#list, Vector#{Vector.get(k, c#textureRows)})
    }

    /// 作った行 rows を GPU に置く（形を作り、1 体ごとの値と材質の値の buffer を作って書く）。programs = 行の欄 1 が引く材質の program。
    def placeCarried(b: Builder, serial: Int64, programs: Vector[Option[WebGpuMaterials.Program]], rows: StaticRows.CarriedRows): Carried \ IO = unsafe { Read[Global], Write[Global] } as IO {
        uploadRows(b#tables#meshes, b#allocator, b#tables#gen, rows#list);
        uploadRows(b#tables#meshes, b#allocator, b#tables#gen, rows#shadowList);
        let instanceBytes = rows#instanceCount * Render3dWgsl.instanceBytes();
        let instances = b#gpu.createBuffer("fge scene3d static instances", Int32.toInt64(Int32.max(Render3dWgsl.instanceBytes(), instanceBytes)),
                                           Int32.bitwiseOr(BufferUsage.VERTEX, BufferUsage.COPY_DST));
        if (instanceBytes > 0) b#gpu.writeBuffer(instances, 0i64, rows#instances, 0, instanceBytes) else ();
        let textureRows = ownBindingRows(rows#list);
        let first = valueSetOf(b#materials, 0, -1i64, rows);
        { rows = rows, programs = programs, instances = instances, values = Ref.fresh(Global, first :: Nil), current = Ref.fresh(Global, first),
          staging = ByteBuffer.allocateDirect(4 * Vector.foldLeft((n, s) -> Int32.max(n, s#count), 1, rows#sceneParams#blocks)).order(ByteOrder.LITTLE_ENDIAN),
          textureRows = textureRows, textureReads = WebGpuMaterials.textureReadsAt(rows#list, textureRows), bundles = Ref.fresh(Global, Map.empty()), litCounts = rowCountsOf(rows#list), shadowCounts = rowCountsOf(rows#shadowList),
          textureHandles = Set.union(textureHandlesOf(rows#list), textureHandlesOf(rows#shadowList)), serial = serial }
    }

    /// 行 rows の今の値を書いた、番号 number の値の buffer。gen = 最後に場面が読んだコマの世代（まだ読んでいなければ -1）。
    def valueSetOf(materials: WebGpuMaterials.Materials, number: Int32, gen: Int64, rows: StaticRows.CarriedRows): ValueSet \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { number = number, buffer = WebGpuMaterials.createValuesOf(materials, "fge scene3d static values", rows#list#values),
          time = Array.copyOfRange(Global, 0, 1, rows#time), params = Array.copyOfRange(Global, 0, Array.length(rows#sceneParams#last), rows#sceneParams#last), lastUsed = Array#{gen} @ Global }
    }

    /// 置いた集まりの通し番号（作り直すたびに増える）。
    def nextSerial(st: StaticCache): Int64 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let n = Array.get(0, st#placed) + 1i64;
        Array.put(n, 0, st#placed);
        n
    }

    /// 行の並び list の材質の絵の表の番号（絵の組の欄 0・無い絵の -1 は除く）。
    def textureHandlesOf(list: SceneList): Set[Int32] \ IO =
        Vector.range(0, rowCountOf(list)) |> Vector.foldLeft((acc, row) ->
            Vector.range(0, readCountAt(list, row)) |> Vector.foldLeft((held, k) -> {
                let handle = readAt(list, row, k, 0);
                if (handle >= 0) Set.insert(handle, held) else held
            }, acc), Set.empty())

    /// 値を前の行と分け合わない材質の行（材質の絵を作り、使った物にする行）。
    def ownBindingRows(list: SceneList): Vector[Int32] \ IO =
        Vector.range(0, rowCountOf(list)) |> Vector.filter(row ->
            kindAt(list, row) == SceneRowKind.Material and valuesAt(list, row) >= 0 and not hasFlag(list, row, flagSameBinding()))

    def retire(st: StaticCache): Carried -> Unit \ IO =
        c -> unsafe { Read[Global], Write[Global] } as IO {
            Map.forEach((_, b) -> retireBundle(st, b), Ref.get(c#bundles));
            let buffers = Ref.get(c#values);
            Ref.put((() -> { c#instances.destroy(); List.forEach(s -> s#buffer.destroy(), buffers) }) :: Ref.get(st#retired), st#retired)
        }

    def retireBundle(st: StaticCache, b: Bundle): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put((() -> { b#bundle.release(); List.forEach(g -> g.release(), b#groups) }) :: Ref.get(st#retired), st#retired)
    }

    /// bundle を積む描き先。color = 色の形式（色を持たない影の地図は None）・depth = 深度の形式・samples = 標本の数。
    pub type alias BundleTarget = { color = Option[TextureFormat], depth = TextureFormat, samples = Int32 }

    /// 今描いている場面が読む値の buffer と、その bundle の鍵の字（1 つしか無い集まりは空の字）。
    pub def currentValuesOf(c: Carried): (Buffer, String) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let s = Ref.get(c#current);
        (s#buffer, if (s#number == 0) "" else ":v${s#number}")
    }

    /// 持ち越した物 c の鍵 key の bundle を pass に流す（無いか、積んだ時と group 0 か材質の絵の世代 epoch が違えば積み直す）。gen = 今のコマの世代。
    /// record(積み先, group 1 の置き場) = 行を積む関数（group 0 は ここで付ける）。流した後の pass は pipeline・bind group・頂点の buffer を付け直す。
    // WhyNot: group 0 が替わった時に bundle を捨てずに使い続けない — bundle は積んだ時の group を読み続け、前のコマの影の地図や描き先の値を描く。
    pub def runBundle(st: StaticCache, gpu: WebGpu, gen: Int64, c: Carried, key: String, group: BindGroup, epoch: Int64, target: BundleTarget, selection: Render3d.StaticRanges.Selection,
                      record: (RenderCommands, Ref[List[BindGroup], Global]) -> Unit \ IO, pass: RenderPass): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let held = Map.get(key, Ref.get(c#bundles));
        // WhyNot: 区間の列を Map の鍵に加えない。移動するたびに異なる束を残すと際限なく増える。
        let current = currentOf(held, group, epoch) |> Option.filter(b -> b#selection == selection);
        Option.forEach(b -> Array.put(gen, 0, b#lastUsed), current);
        let bundle = match current {
            case Some(b) => b#bundle
            case None    =>
                held |> Option.forEach(retireBundle(st));
                Array.put(Array.get(0, st#recorded) + 1, 0, st#recorded);
                recordBundle(gpu, gen, c, key, group, epoch, target, selection, record)
        };
        pass.executeBundle(bundle)
    }

    def recordBundle(gpu: WebGpu, gen: Int64, c: Carried, key: String, group: BindGroup, epoch: Int64, target: BundleTarget, selection: Render3d.StaticRanges.Selection,
                     record: (RenderCommands, Ref[List[BindGroup], Global]) -> Unit \ IO): RenderBundle \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let encoder = gpu.createRenderBundleEncoder("fge scene3d static", colorOrNull(target#color), target#depth, target#samples);
        encoder.setBindGroup(0, group);
        let groups = Ref.fresh(Global, Nil);
        record(checked_cast(encoder), groups);
        let made = encoder.finish();
        Ref.put(Map.insert(key, { selection = selection, bundle = made, group = group, epoch = epoch, groups = Ref.get(groups), lastUsed = Array#{gen} @ Global }, Ref.get(c#bundles)), c#bundles);
        made
    }

    /// held が group 0 group（参照で比べる）と材質の絵の世代 epoch で積んだ bundle ならそれ。
    def currentOf(held: Option[Bundle], group: BindGroup, epoch: Int64): Option[Bundle] \ IO = match held {
        case Some(b) =>
            let was: Object = checked_cast(b#group);
            let now: Object = checked_cast(group);
            if (b#epoch == epoch and Objects.equals(was, now)) Some(b) else None
        case None    => None
    }

    /// c の bundle のうち idle のコマより長く流さなかった物を手放す（描き先が消えた・影の地図の鍵が替わった物）。
    def sweepBundles(st: StaticCache, gen: Int64, idle: Int64, c: Carried): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let isStale = (b: Bundle) -> Array.get(0, b#lastUsed) + idle < gen;
        let all = Ref.get(c#bundles);
        // WhyNot: 期限切れのないフレームで全 bundle の Map を作り直さない。
        Map.forEach((key, b) -> if (isStale(b)) {
            retireBundle(st, b);
            Ref.put(Map.remove(key, Ref.get(c#bundles)), c#bundles)
        } else (), all)
    }

    /// 場面を描く前に持ち越した物 c を今のコマで使った物にする: 形と材質の絵を今の世代にし（絵は無ければ作る）、場面の時刻 time と共通の値 params を値の buffer に入れて、この場面が読む物にする。
    pub def stage(gpu: WebGpu, materials: WebGpuMaterials.Materials, source: TextureSource, registered: WebGpuMaterials.Registered, gen: Int64, time: Float64, params: Map[String, Float64], c: Carried): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        MeshTable.touchSlots(c#rows#meshSlots, gen);
        // WhyNot: 絵が有るかの確かめを、集まりの絵が捨てられたコマ以外で飛ばさない — 登録の絵が作り直された時と場面の絵が描き替わった時もここで作り直し、
        //   bundle は絵の世代で積み直す（runBundle）。飛ばすと持ち越した集まりが古い絵のままになる。同じ絵を読む行は 1 回にまとめて引く。
        WebGpuMaterials.uploadReads(materials, source, registered, gen, c#textureReads);
        // WhyNot: 上げた絵（textureRows）だけを使った物にして済ませない — 影の地図の行が読む絵の番号も持ち越していて、古いまま捨てられるとその集まりを作り直す（endFrame）。
        Render3d.TextureTable3d.touchHandles(WebGpuMaterials.texturesOf(materials), gen, c#textureHandles);
        discard StaticRows.setTime(c#rows, time);
        discard SceneParams.setParams(c#rows#sceneParams, c#rows#list, params);
        let all = Ref.get(c#values);
        let isFree = (s: ValueSet) -> Array.get(0, s#lastUsed) != gen;
        let picked = match List.find(s -> holdsValues(c, s), all) {
            case Some(s) => s
            case None    => match List.find(isFree, all) {
                case Some(s) => { writeValues(gpu, c, s); s }
                case None    =>
                    let made = valueSetOf(materials, 1 + List.foldLeft((n, s) -> Int32.max(n, s#number), 0, all), gen, c#rows);
                    Ref.put(List.append(all, made :: Nil), c#values);
                    made
            }
        };
        Array.put(gen, 0, picked#lastUsed);
        Ref.put(picked, c#current)
    }

    /// buffer s に、行 c の今の時刻と共通の値が書いてあるか（読む行の無い集まりの時刻は見ない）。
    def holdsValues(c: Carried, s: ValueSet): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        (Vector.isEmpty(c#rows#timeAt) or Array.get(0, s#time) == Array.get(0, c#rows#time)) and Array.sameElements(s#params, c#rows#sceneParams#last)
    }

    /// 行 c の今の時刻と共通の値を buffer s へ書く（共通の値が同じなら時刻だけ・違えば区画ごとに 1 回）。
    // WhyNot: buffer を頭から丸ごと上げない — 値を分け合う行の読まれない区画も並びに残っていて（StaticRows.shareSameValues）、行が物の数だけある集まりで毎コマ何 MB も送る。
    def writeValues(gpu: WebGpu, c: Carried, s: ValueSet): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let rows = c#rows;
        let params = rows#sceneParams;
        let staging = c#staging;
        let isSameParams = Array.sameElements(s#params, params#last);
        if (isSameParams) () else {
            params#blocks |> Vector.forEach(b -> {
                discard staging.asFloatBuffer().put(rows#list#values, b#start, b#count);
                gpu.writeBuffer(s#buffer, Int32.toInt64(4 * b#start), staging, 0, 4 * b#count)
            });
            Array.copyInto(srcPos = 0, dstPos = 0, len = Array.length(s#params), src = params#last, s#params)
        };
        if (Array.get(0, s#time) != Array.get(0, rows#time)) {
            discard staging.putFloat(0, RenderUtil.f32(Array.get(0, rows#time)));
            (if (isSameParams) rows#timeAt else params#timeOnly) |> Vector.forEach(at -> gpu.writeBuffer(s#buffer, Int32.toInt64(4 * at), staging, 0, 4));
            Array.put(Array.get(0, rows#time), 0, s#time)
        } else ()
    }

    /// c の値の buffer のうち idle のコマより長く読まなかった物を手放す（作った時の物は残す）。
    def sweepValues(st: StaticCache, gen: Int64, idle: Int64, c: Carried): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let isStale = (s: ValueSet) -> s#number > 0 and Array.get(0, s#lastUsed) + idle < gen;
        let (stale, kept) = List.partition(isStale, Ref.get(c#values));
        if (List.isEmpty(stale)) () else {
            Ref.put(kept, c#values);
            List.head(kept) |> Option.forEach(s -> Ref.put(s, c#current));
            Ref.put((() -> List.forEach(s -> s#buffer.destroy(), stale)) :: Ref.get(st#retired), st#retired)
        }
    }

    /// 色の形式（色を持たない描き先は Java の null。WebGpu.createRenderBundleEncoder の決まり）。
    def colorOrNull(color: Option[TextureFormat]): TextureFormat = match color {
        case Some(f) => f
        case None    => unchecked_cast(null as TextureFormat)
    }

    def releaseRetired(st: StaticCache): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(st#retired) |> List.forEach(f -> f());
        Ref.put(Nil, st#retired)
    }

    /// 置き場が前のコマの終わりから今までに捨てた番号（takeDropped）。meshes = 形・textures = 材質の絵（どちらも捨てた物が無いコマは空）。
    pub type alias Dropped = { meshes = Set[Int32], textures = Set[Int32] }

    /// 画面のコマを締めて submit した後に呼ぶ。dropped が空でなければ（形か材質の絵の置き場がこのコマに何かを捨てた）、その番号を行が持つ集まりを
    /// 作り直す（番号が別の物を指しうる）。空なら、しばらく描かなかった集まりと bundle を手放す。手放す物はここで手放す（このコマの pass は submit 済み）。
    pub def endFrame(st: StaticCache, gen: Int64, dropped: Dropped): Unit \ IO =
        if (not Set.isEmpty(dropped#meshes) or not Set.isEmpty(dropped#textures)) StaticRows.clearWhere(st#cache, readsAnyOf(dropped), retire(st))
        else {
            StaticRows.sweep(st#cache, gen, idleFrames(), retire(st));
            StaticRows.forEachHeld(c -> { sweepBundles(st, gen, idleFrames(), c); sweepValues(st, gen, idleFrames(), c) }, st#cache)
        };
        releaseRetired(st)

    /// 持ち越した物 c の行が dropped の番号（形か絵）を持つか。
    def readsAnyOf(dropped: Dropped): Carried -> Bool \ IO = c ->
        Vector.exists(s -> Set.memberOf(s#handle, dropped#meshes), c#rows#meshSlots) or
        not Set.isEmpty(Set.intersection(dropped#textures, c#textureHandles))

    /// 全部を手放す（描き手を手放す時。encoder は submit 済み）。
    pub def release(st: StaticCache): Unit \ IO =
        StaticRows.clear(st#cache, retire(st));
        releaseRetired(st)

    /// 手放すのを待っている物の数（テストが、作り直した時に前の物をすぐ手放さない事を見る）。
    pub def retiredCountOf(st: StaticCache): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        List.length(Ref.get(st#retired))
    }

    /// bundle を積んだ回数。
    pub def recordedCountOf(st: StaticCache): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.get(0, st#recorded)
    }

    /// 持ち越した物の並び cs の識別（影の地図の控えの鍵 Render3d.ShadowMaps.cacheKeyOf の一部）。集まりを作り直すと 1 体ごとの値の buffer が替わり、字も替わる。
    pub def keyOfCarried(cs: List[Carried]): String \ IO =
        cs |> List.map(c -> Int64.toString(c#serial)) |> String.intercalate("+")

    /// 持ち越した物 c の影の地図の行を、地図の鍵 key ごとの bundle で流す関数（Render3d.WebGpuShadows.ShadowDraw の carried）。
    /// 渡される drawWith(積み先, 行, 1 体ごとの値の buffer) が行を積む。
    pub def shadowRunnerOf(st: StaticCache, gpu: WebGpu, gen: Int64, c: Carried, depth: TextureFormat):
            (RenderPass, String, BindGroup, (RenderCommands, SceneList, Buffer) -> Unit \ IO) -> Unit \ IO =
        (pass, key, group, drawWith) ->
            runBundle(st, gpu, gen, c, "shadow:" + key, group, 0i64, { color = None, depth = depth, samples = 1 }, Nil,
                      (encoder, _) -> drawWith(encoder, c#rows#shadowList, c#instances), pass)
}
