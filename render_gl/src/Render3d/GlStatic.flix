// Render3d.GlStatic — 動かない物の集まりの持ち越した行（Render3d.StaticRows）を GPU に置いて毎コマ描く所（GL の backend）。
// 集まりごとに 1 体ごとの値の RGBA32F のテクスチャを 1 回だけ作って上げ、毎コマはその絵を 1 体ごとの値の unit に貼り替えて行を描く（頂点シェーダーは uInstanceBase + gl_InstanceID で引く）。
// 材質のプログラムは毎コマ引き直す（置き場の LRU から外さない・組み直したら番号が替わる）。番号が作った時と違えば作り直す。
// 描くのは場面の pass の空の後・場面の行の前（WebGPU の backend と同じ順）と、場面の影の地図の pass の場面の行の後。
// WhyNot: 作り直した時に前のテクスチャをその場で消さない — 同じコマの先の場面（Design の描き先・影の地図）が前に引いた物を描き終えていない事がある。コマの終わり（endFrame）に消す。
mod Render3d.GlStatic {
    import fge.gl.GlConst
    import fge.gl.GlContext
    import java.nio.FloatBuffer
    use Render3d.GlState.{State}
    use Render3d.{instanceTextureUnit}
    use Render3d.Material.{MaterialTable}
    use Render3d.GlMaterial.{resolveMaterials}
    use Render3d.ScenePlan.{MaterialRequest}
    use Render3d.StaticRows
    use Render3d.StaticRows.{CarriedRows}

    /// 持ち越した集まり 1 つを GPU に置いた物。rows = 前半の行・orders = 作った時の材質の問い合わせへの答え（プログラムの番号）・texture = 1 体ごとの値のテクスチャ・
    /// serial = 置いた時の通し番号（影の地図の控えの鍵。テクスチャの番号は消した後に使い回されるので鍵にしない）・
    /// known = 初めて上げたコマに控えた、次のコマから上げる時に要る物（upload）。
    pub type alias Carried = { rows = CarriedRows, orders = Vector[Int32], texture = Int32, serial = Int64, known = Ref[Option[Render3d.GlRows.KnownUploads], Global] }

    /// 場面を描く時に使う、持ち越した集まり 1 つ。materials = このコマに引き直した材質の表（行の欄 1 で引く）。
    pub type alias CarriedDraw = { carried = Carried, materials = MaterialTable }

    /// 状態。cache = 集まりの持ち越しの控え・retired = コマの終わりに消すテクスチャ・placed = 置いた集まりの数・shadowCache = 影の地図の動かない物だけの控え。
    pub type alias StaticCache = { cache = StaticRows.Cache[Carried], retired = Ref[List[Int32], Global], placed = Array[Int64, Global], shadowCache = Render3d.GlShadowCache.Cache }

    pub def fresh(): StaticCache \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { cache = StaticRows.freshCache(), retired = Ref.fresh(Global, Nil), placed = Array#{0i64} @ Global, shadowCache = Render3d.GlShadowCache.fresh() }
    }

    /// 持ち越した物の並び carried の識別（影の地図の控えの鍵 Render3d.ShadowMaps.cacheKeyOf の一部。集まりを作り直すと替わる）。
    pub def keyOfCarried(carried: List[CarriedDraw]): String =
        carried |> List.map(c -> Int64.toString(c#carried#serial)) |> String.intercalate("+")

    def nextSerial(placed: Array[Int64, Global]): Int64 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let n = Array.get(0, placed) + 1i64;
        Array.put(n, 0, placed);
        n
    }

    /// この数のコマ描かなかった集まりの持ち越しは手放す（描き先の Render3d.idleTargetFrames と同じ）。
    def idleFrames(): Int64 = 128i64

    /// 場面 scene の持ち越す集まりの物（同じ集まりが続くコマは作らずに前の物）。coverage = cutout を alpha to coverage の版にするか（Render3d.ScenePlan.coverageOf）。
    /// テクスチャを上げる時に 1 体ごとの値の unit を使うので、その prepare の 1 体ごとの値を上げる前に呼ぶ。
    pub def carriedOf(gl: GlContext, state: State, gen: Int64, tables: Render3d.SceneList.Tables, coverage: Bool, scene: Scene3d.Scene3dCmd): List[CarriedDraw] \ IO =
        let variant = StaticRows.carriedKeyOf(coverage, scene);
        scene#groups |> List.map(g -> drawOf(gl, state, gen, tables, coverage, scene, variant, g))

    /// 先に上げる宣言の集まり g を、場面 scene の行で描かずに作る（作り終えていれば真）。coverage は carriedOf と同じ。
    /// 作り終えた集まりの形は今のコマで使った物にし、その集まりの控えと形の lastUsed の入れ物を返す（描かない間も置き場の上限で捨てない）。
    pub def prepareAhead(gl: GlContext, state: State, gen: Int64, tables: Render3d.SceneList.Tables, coverage: Bool, scene: Scene3d.Scene3dCmd,
                         g: Scene3d.StaticGroup): Option[Vector[Array[Int64, Global]]] \ IO =
        let { planner = planner, statics = statics | _ } = state;
        let { cache = cache | _ } = statics;
        let variant = StaticRows.carriedKeyOf(coverage, scene);
        let made = StaticRows.prepareAhead(planner, cache, gen, g, variant, coverage, scene, stepsOf(gl, state, gen, tables));
        made |> Option.forEach(c -> Render3d.MeshTable.touchSlots(c#rows#meshSlots, gen));
        made |> Option.map(c -> Vector.append(Vector.map(s -> s#lastUsed, c#rows#meshSlots), Option.toList(StaticRows.lastUsedCellOf(cache, g, variant)) |> List.toVector))

    /// 集まり g の持ち越した物と、このコマの材質の表。表の番号が作った時と違えば（組み直した材質がある）控えを全部捨てて作り直す。
    def drawOf(gl: GlContext, state: State, gen: Int64, tables: Render3d.SceneList.Tables, coverage: Bool, scene: Scene3d.Scene3dCmd,
               variant: String, g: Scene3d.StaticGroup): CarriedDraw \ IO =
        let held = ensureOf(gl, state, gen, tables, coverage, scene, variant, g);
        let table = resolveMaterials(gl, state, gen, held#rows#requests);
        let draw = if (isSameOrders(table#orders, held#orders)) { carried = held, materials = table }
                   else remakeAll(gl, state, gen, tables, coverage, scene, variant, g);
        applyTint(gl, state, draw#carried, g);
        draw

    /// 集まり g の tint を持ち越した物 c の色の列へ合わせる（替わった時だけ 1 体ごとの値のテクスチャを上げ直す。行・形は作り直さない）。
    def applyTint(gl: GlContext, state: State, c: Carried, g: Scene3d.StaticGroup): Unit \ IO =
        if (StaticRows.setTint(c#rows, Scene3d.staticGroupFieldsOf(g)#tint)) reuploadValues(gl, state#instances, c) else ()

    def isSameOrders(a: Vector[Int32], b: Vector[Int32]): Bool = a == b

    def ensureOf(gl: GlContext, state: State, gen: Int64, tables: Render3d.SceneList.Tables, coverage: Bool, scene: Scene3d.Scene3dCmd,
                 variant: String, g: Scene3d.StaticGroup): Carried \ IO =
        StaticRows.ensure(state#planner, cacheOf(state), gen, g, variant, coverage, scene, stepsOf(gl, state, gen, tables))

    def cacheOf(state: State): StaticRows.Cache[Carried] = state#statics#cache

    /// 控えを全部捨てて、集まり g をこのコマの材質の表で作り直した物。
    def remakeAll(gl: GlContext, state: State, gen: Int64, tables: Render3d.SceneList.Tables, coverage: Bool, scene: Scene3d.Scene3dCmd,
                  variant: String, g: Scene3d.StaticGroup): CarriedDraw \ IO =
        StaticRows.clear(cacheOf(state), retire(state#statics#retired));
        let made = ensureOf(gl, state, gen, tables, coverage, scene, variant, g);
        { carried = made, materials = resolveMaterials(gl, state, gen, made#rows#requests) }

    /// 集まりを作る仕事（StaticRows.BuildSteps）: 形を作る・材質のプログラムを組む・1 体ごとの値のテクスチャを上げる。
    // WhyNot: 材質の絵を先に上げない — GL は絵を描く時に引き（Render3d.Material）、上げた絵を持ち越した行が持たない。
    def stepsOf(gl: GlContext, state: State, gen: Int64, tables: Render3d.SceneList.Tables): StaticRows.BuildSteps[Carried] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let orders = Ref.fresh(Global, Vector.empty());
        { tables = tables, resolve = resolveInto(gl, state, gen, orders),
          prepareMesh = prepareMesh(gl, state, gen),
          prepareMaterial = prepareMaterial(gl, state, gen),
          place = placeRows(gl, state, orders),
          uploadCount = noUploads, uploadAt = noUploadAt, retire = retire(state#statics#retired) }
    }

    /// requests への材質の答え（順の番号）を orders に控えて返す。
    def resolveInto(gl: GlContext, state: State, gen: Int64, orders: Ref[Vector[Int32], Global], requests: Vector[MaterialRequest]): Vector[Int32] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let found = resolveMaterials(gl, state, gen, requests)#orders;
        Ref.put(found, orders);
        found
    }

    def prepareMesh(gl: GlContext, state: State, gen: Int64, mesh: Mesh3d.Mesh3d): Unit \ IO = discard Render3d.Internal.GlMeshes.meshEntry(gl, state, gen, mesh)

    def prepareMaterial(gl: GlContext, state: State, gen: Int64, request: MaterialRequest): Unit \ IO = discard resolveMaterials(gl, state, gen, Vector#{request})

    def placeRows(gl: GlContext, state: State, orders: Ref[Vector[Int32], Global], rows: CarriedRows): Carried \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { rows = rows, orders = Ref.get(orders), texture = uploadValues(gl, state#instances, rows), serial = nextSerial(state#statics#placed), known = Ref.fresh(Global, None) }
    }

    def noUploads(_: Carried): Int32 = 0

    def noUploadAt(_: Carried, _: Int32): Unit = ()

    /// rows の 1 体ごとの値を新しいテクスチャへ上げて番号を返す（1 体ごとの値の unit を使い、unit 0 へ戻す）。
    def uploadValues(gl: GlContext, instances: Render3d.GlRows.DataTexture.DataTextures, rows: CarriedRows): Int32 \ IO =
        let height = Render3d.GlRows.Instancing.rowsFor(Int32.max(1, rows#instanceCount));
        let out = stagedValues(gl, instances, rows, height);
        gl.activeTexture(GlConst.TEXTURE0 + instanceTextureUnit());
        let texture = Render3d.GlRows.DataTexture.createTexture(gl, 0i64, height);
        gl.texSubImageRgba32f(0, 0, Render3d.GlRows.DataTexture.textureWidth(), height, out);
        gl.activeTexture(GlConst.TEXTURE0);
        texture#texId

    /// 置いた c の 1 体ごとの値のテクスチャへ、rows の今の 1 体ごとの値を全部上げ直す（色の列を書き直した後）。
    // WhyNot: 色の列だけを上げ直さない — 1 体ごとの値は 1 体 8 texel を並べたテクスチャで、色は 1 体の最後の texel の rgb。texel の飛び飛びを書くより、全体を 1 回で上げる方が呼び出しが少ない。
    def reuploadValues(gl: GlContext, instances: Render3d.GlRows.DataTexture.DataTextures, c: Carried): Unit \ IO =
        let height = Render3d.GlRows.Instancing.rowsFor(Int32.max(1, c#rows#instanceCount));
        let out = stagedValues(gl, instances, c#rows, height);
        gl.activeTexture(GlConst.TEXTURE0 + instanceTextureUnit());
        gl.bindTexture(GlConst.TEXTURE_2D, c#texture);
        gl.texSubImageRgba32f(0, 0, Render3d.GlRows.DataTexture.textureWidth(), height, out);
        gl.activeTexture(GlConst.TEXTURE0)

    /// rows の 1 体ごとの値を、高さ height のテクスチャへ上げる形の置き場（prepare ごとに使い回す）へ写す。
    def stagedValues(gl: GlContext, instances: Render3d.GlRows.DataTexture.DataTextures, rows: CarriedRows, height: Int32): FloatBuffer \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let width = Render3d.GlRows.DataTexture.textureWidth();
        let out = Render3d.GlRows.DataTexture.bufferFor(gl, instances, height * width * 4);
        discard out.clear();
        Ref.put(None, instances#stream#previous);
        discard out.put(rows#instances.asFloatBuffer());
        discard out.position(0);
        discard out.limit(height * width * 4);
        out
    }

    def retire(retired: Ref[List[Int32], Global]): Carried -> Unit \ IO =
        c -> unsafe { Read[Global], Write[Global] } as IO {
            Ref.put(c#texture :: Ref.get(retired), retired)
        }

    /// 持ち越した集まり c の行を、c のテクスチャを 1 体ごとの値の unit に貼って f で描き、終えたらその prepare のテクスチャ restore を貼り直す。
    pub def withValues(gl: GlContext, restore: Option[Int32], f: CarriedDraw -> Unit \ IO, carried: List[CarriedDraw]): Unit \ IO =
        if (List.isEmpty(carried)) ()
        else {
            carried |> List.forEach(c -> {
                Render3d.GlRows.DataTexture.bind(gl, instanceTextureUnit(), Some(c#carried#texture));
                f(c)
            });
            Render3d.GlRows.DataTexture.bind(gl, instanceTextureUnit(), restore)
        }

    /// 場面の inputs の pass と材質の表を、持ち越した集まり c の行と表にした物（行の形と絵を上げ、行を描く時に渡す）。
    pub def inputsOf(inputs: Render3d.GlRows.SceneInputs, c: CarriedDraw): Render3d.GlRows.SceneInputs =
        { passes = List.map(match (spec, _) -> (spec, c#carried#rows#list), inputs#passes), materials = c#materials,
          instanceTexture = Some(c#carried#texture), carried = Nil | inputs }

    /// 持ち越した集まり c の行の形と絵を上げる（場面の inputs の pass ごとに Render3d.GlRows.uploadRows と同じ答え）。held = 場面の絵の控え。
    /// 初めのコマは行ごとに上げて、次のコマから要る物を控える。次のコマからは Render3d.GlRows.uploadKnown で上げる。
    // WhyNot: 材質の表が替わった時に控えを作り直さない — 表の番号が作った時と違えば集まりごと作り直す（drawOf）ので、控えは新しい集まりで空から始まる。
    pub def upload(gl: GlContext, state: State, gen: Int64, source: Render3d.TextureSource, held: Render3d.Material.HeldTextures,
                   inputs: Render3d.GlRows.SceneInputs, c: CarriedDraw): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let carried = c#carried;
        match Ref.get(carried#known) {
            case Some(known) => Render3d.GlRows.uploadKnown(gl, state, gen, source, held, carried#rows#meshSlots, List.length(inputs#passes), known)
            case None        =>
                Render3d.GlRows.uploadRows(gl, state, gen, source, held, inputsOf(inputs, c), 0);
                Ref.put(Some(Render3d.GlRows.knownUploadsOf(c#materials, carried#rows#list)), carried#known)
        }
    }

    /// 場面の時刻 time を持ち越した行の values へ書く（材質の uTime を行の値から読む）。
    pub def setTime(time: Float64, carried: List[CarriedDraw]): Unit \ IO =
        carried |> List.forEach(c -> discard StaticRows.setTime(c#carried#rows, time))

    /// 画面のコマの終わりに呼ぶ。droppedMeshes = 形の置き場がこのコマに捨てて、使い回しを待っている番号（捨てた物が無いコマは空）。
    /// 空でなければ、その番号を行が持つ集まりを作り直す（番号が別の形を指しうる）。空なら、しばらく描かなかった集まりを手放す。手放したテクスチャはここで消す。
    pub def endFrame(gl: GlContext, st: StaticCache, gen: Int64, droppedMeshes: Set[Int32]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { cache = cache, retired = retired, shadowCache = shadowCache | _ } = st;
        let toRetired = retire(retired);
        if (Set.isEmpty(droppedMeshes)) StaticRows.sweep(cache, gen, idleFrames(), toRetired)
        else StaticRows.clearWhere(cache, readsDroppedMesh(droppedMeshes), toRetired);
        Ref.get(retired) |> List.forEach(tex -> gl.deleteTexture(tex));
        Ref.put(Nil, retired);
        Render3d.GlShadowCache.endFrame(gl, shadowCache)
    }

    /// 持ち越した物 c の行が、形の置き場が捨てた番号 droppedMeshes のどれかを持つか。
    def readsDroppedMesh(droppedMeshes: Set[Int32], c: Carried): Bool =
        Vector.exists(s -> Set.memberOf(s#handle, droppedMeshes), c#rows#meshSlots)

    /// 控えにある集まりの物の数（テストが使い回しを見る）。
    pub def sizeOf(st: StaticCache): Int32 \ IO =
        let { cache = cache | _ } = st;
        StaticRows.sizeOf(cache)
}
