// Render3d.ShadowMaps — 影の地図の pass の計画と、影の地図の描き先の寿命の表（前半。GPU を呼ばない）。GL（Render3d.Shadow）と WebGPU（Render3d.WebGpuShadows）が同じ関数を使う。
// 計画: prepare 1 回の場面ごとの影の材料（Render3d.ScenePlan の shadowPlans）に、描き先の鍵（一辺の画素と、同じ prepare の中で同じ大きさの何枚目か）と、
// 色の pass が地図を引く値（Render3d.ShadowMaps.ShadowSampling）を決め（assign）、1 体ごとの値の番号を振った材料から行（Render3d.SceneList）を作る（buildPasses）。
// 寿命: 鍵ごとに作った事と最後に使った世代を持ち、使わなくなった描き先を捨てる物を決める。GPU の描き先を作る・捨てるのは backend の Allocator。
// WhyNot: 影の地図の pass を Render3d.ScenePlan.ScenePassSpec の case にしない — 場面の pass の列（Render3d.SceneList.ScenePasses）は「場面の描き先 1 つへ書く」前提で、
//   影の地図は鍵ごとの別の描き先へ深度だけを書き、GL では Design の場面より先に prepare の全部の場面の分を描く。case にすると場面の列を流す 2 つの backend に読まない case が生える。
mod Render3d.ShadowMaps {
    use ContentHash.{finalize, fnv1aStep}
    use Render3d.{ShadowLight, ShadowPlan, maxShadowMapSize, maxShadowPcfRadius}
    use Render3d.Batch.{MeshBatch}
    use Render3d.ScenePlan.{Planner, ScenePlan, warnShadowOnce}
    use Render3d.SceneList.{SceneList, SceneRowKind, billboardAt, billboardValueFloats, countAt, firstInstanceAt, headAt, kindAt, rowCountOf, textureIdAt, valuesAt}
    use Render3d.InstanceValues.{floatsPerInstance}
    use Render3d.{matrixArray}
    import java.lang.System
    import java.lang.Double
    import java.lang.Float
    import java.lang.Long
    import java.nio.FloatBuffer

    /// 影の地図の描き先 1 枚の鍵: Key(一辺の画素, 同じ prepare の中で同じ一辺の何枚目か)・Atlas(面の一辺の画素, layer の数, 同じ prepare の中で同じ形の atlas の何枚目か)
    /// （点光源の影の atlas。1 layer = 灯り 1 本の 1 面の 2d-array。Scene3d.PointShadows.Atlas）。作るのは keyOf と atlasKeyOf。
    pub enum Key with Eq, Order, ToString {
        case Key(Int32, Int32)
        case Atlas(Int32, Int32, Int32)
    }

    pub def keyOf(size: Int32, ordinal: Int32): Key = Key.Key(size, ordinal)

    pub def atlasKeyOf(tileSize: Int32, layers: Int32, ordinal: Int32): Key = Key.Atlas(tileSize, layers, ordinal)

    /// 鍵の描き先の (幅, 高さ) の画素（Atlas は layer 1 枚の大きさ）。
    pub def extentOf(key: Key): (Int32, Int32) = match key {
        case Key.Key(size, _)          => (size, size)
        case Key.Atlas(size, _, _)     => (size, size)
    }

    /// 鍵の描き先の layer の数（2d-array になるのは Atlas だけ。ほかは 0）。
    pub def layerCountOf(key: Key): Int32 = match key {
        case Key.Key(_, _)           => 0
        case Key.Atlas(_, layers, _) => layers
    }

    /// 鍵の (一辺の画素, 何枚目か)。
    pub def pairOf(key: Key): (Int32, Int32) = match key {
        case Key.Key(size, ordinal)      => (size, ordinal)
        case Key.Atlas(size, _, ordinal) => (size, ordinal)
    }

    /// 色の pass が影の地図を引く値（Render3dGlsl の uShadow* と uSun* の欄）。Spot = スポットの影（spotIndex = pickLights の後のスポットの並びの番号）・
    /// Sun = 太陽の影（Scene3d.Backend.directionalShadowOf の値。bias = 地図の値から引く量・normalShift = 受ける点を法線へずらす world の長さ・forward = カメラの前の向き）・
    /// Point = 点光源の影の atlas（Render3dGlsl の uPointShadow*）と、ベイクした影の灯りの枠の表（uBaked。Scene3d.Internal.Baked.slotsOf・ベイクした影の無い場面は空）。
    pub enum ShadowSampling {
        case Spot({ matrix = Mat4.Mat4, bias = Float64, pcfRadius = Int32, strength = Float64, spotIndex = Int32 })
        case Sun({ matrix = Mat4.Mat4, bias = Float64, normalShift = Float64, pcfRadius = Int32, strength = Float64, forward = Vec3.Vec3,
                   distance = Float64, fadeWidth = Float64, softnessScale = Float64 })
        case Point(Scene3d.PointShadows.Atlas, Vector[Scene3d.Internal.Baked.Slot])
    }

    /// 描き先の中の面 1 つ（点光源の影の atlas の 1 面）。layer = 2d-array の番号（灯りの slot × 6 + 面）・size = 一辺の画素。
    /// viewport は layer の全体。
    pub type alias Tile = { layer = Int32, size = Int32 }

    /// 影を落とす光 1 つに決めた描き先と引く値。view = world → 光の clip（地図を描く頂点シェーダーの目の行列。射影は単位行列）・
    /// tile = 描き先の中の描く面（None なら描き先の全体。点光源の影の atlas の面は Some）。
    pub type alias ShadowMapUse = { key = Key, view = Mat4.Mat4, sampling = ShadowSampling, tile = Option[Tile] }

    /// 影の地図を描く pass 1 つ（map の描き先へ list の行を深度だけで描く）。行は頂点の色の行（骨の無い物）と骨つきの行と、太陽の地図だけはその後に
    /// castShadows のビルボードの行（Scene3d.Backend.shadowCastingBillboardsOf）で、どれも分かれた理由は影の pass。
    /// billboardRight = ビルボードの板の横の向き（Scene3d.Backend.billboardShadowRightOf。縦は world の上）・
    /// rightPerBillboard = 板ごとの横の向きを行の値（Render3d.SceneList.putBillboardValues）から読むか（点光源の面。真なら billboardRight は読まない）。
    /// contents = 点光源の面だけ: 描く中身（光の行列・面の一辺・行の形の中身の鍵と動く物の値と板の値）の鍵（withContentKeys が入れる。骨つきの行・物の多い面・点光源でない pass は None = 毎コマ描く）。
    pub type alias ShadowPass = { map = ShadowMapUse, list = SceneList, billboardRight = Vec3.Vec3, rightPerBillboard = Bool, contents = Option[(Int64, Int64)] }

    /// backend が描き先を作る・捨てる関数の組（鍵で控える）。
    pub type alias Allocator = { create = Key -> Unit \ IO, destroy = Key -> Unit \ IO }

    /// 寿命の表（作った鍵 → 最後に使った世代）と、点光源の影の 2d-array ごとの 2 つの控え。
    /// blocks = 鍵 → (灯りの中身の字 → (layer の塊の番号, 最後に使った世代))・layerKeys = (鍵, layer) → その layer に最後に描いた中身の鍵。
    // WhyNot: layerKeys を描き先の texture の側（GL の FBO・WebGPU の ShadowTarget）に持たない — 比べる規則と作り直しで消す規則が 2 つの backend に分かれる。
    pub type alias Table = {
        lastUsed = Ref[Map[Key, Int64], Global], blocks = Ref[Map[Key, Map[(Int64, Int64), (Int32, Int64)]], Global], layerKeys = Ref[Map[(Key, Int32), (Int64, Int64)], Global]
    }

    pub def fresh(): Table \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { lastUsed = Ref.fresh(Global, Map.empty()), blocks = Ref.fresh(Global, Map.empty()), layerKeys = Ref.fresh(Global, Map.empty()) }
    }

    /// 作ってある描き先の鍵 → 最後に使った世代。
    pub def createdOf(table: Table): Map[Key, Int64] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(table#lastUsed)
    }

    /// prepare 1 回の場面ごとの影の材料（場面の並び・場面の中はスポットの次に太陽、その次に点光源の面）に、描き先と引く値を決める（同じ並び）。
    /// 一辺が上限を超えた地図は上限で描き、スポットの pcfRadius は上限で頭打ちにする（どちらも種類ごとに 1 回知らせる）。
    /// 点光源の面は、場面ごとに 1 枚の atlas（Atlas の鍵）の、その面の layer（tile）へ描く。
    // WhyNot: 同じ一辺の地図を場面をまたいで使い回さない — GL は全部の場面の地図を描き終えてから塗るので、同じ一辺の場面が 2 つ（1 つの場面のスポットと太陽でも）あれば地図を分ける。
    /// 点光源の灯りが 2d-array のどの layer の塊に描くかは、灯りの中身（位置・range・near・far）で控え（table#blocks）、灯りの並びが入れ替わっても同じ灯りは同じ塊へ描く。
    pub def assign(planner: Planner, table: Table, gen: Int64, plans: List[List[ShadowPlan[b]]]): List[List[ShadowMapUse]] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let used = Ref.fresh(Global, (Map.empty(): Map[Int32, Int32]));
        let usedAtlases = Ref.fresh(Global, (Map.empty(): Map[(Int32, Int32), Int32]));
        plans |> List.map(scenePlans -> {
            let sceneAtlas = Ref.fresh(Global, None);
            scenePlans |> List.map(plan -> match plan#light {
                case ShadowLight.Point(p) => atlasUseOf(table, gen, usedAtlases, sceneAtlas, plan#caster#matrix, p)
                case _                    => squareUseOf(planner, used, plan)
            })
        })
    }

    def squareUseOf(planner: Planner, used: Ref[Map[Int32, Int32], Global], plan: ShadowPlan[b]): ShadowMapUse \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let size = mapSizeOf(planner, plan#caster#settings);
        let ordinal = Map.getWithDefault(size, 0, Ref.get(used));
        Ref.put(Map.insert(size, ordinal + 1, Ref.get(used)), used);
        { key = keyOf(size, ordinal), view = plan#caster#matrix, sampling = samplingOf(planner, plan), tile = None }
    }

    /// 点光源の面 1 つの描き先。場面の atlas の鍵は場面で初めての面が決め（sceneAtlas）、同じ大きさの atlas の何枚目かは prepare の中で数える（usedAtlases）。
    def atlasUseOf(table: Table, gen: Int64, usedAtlases: Ref[Map[(Int32, Int32), Int32], Global], sceneAtlas: Ref[Option[(Key, Scene3d.PointShadows.Atlas)], Global], view: Mat4.Mat4,
                   p: { atlas = Scene3d.PointShadows.Atlas, light = Scene3d.PointShadows.ShadowedPointLight, face = Int32, unread = Bool, slots = Vector[Scene3d.Internal.Baked.Slot] }): ShadowMapUse \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (key, placed) = match Ref.get(sceneAtlas) {
            case Some(found) => found
            case None        =>
                let made = nextAtlasKey(usedAtlases, p#atlas);
                let found = (made, placeLights(table, gen, made, p#atlas));
                Ref.put(Some(found), sceneAtlas);
                found
        };
        let block = List.findMap(l -> if (l#pointIndex == p#light#pointIndex) Some(l#slot) else None, placed#lights) |> Option.getWithDefault(p#light#slot);
        { key = key, view = view, sampling = ShadowSampling.Point(placed, p#slots), tile = Some({ layer = block * facesPerLight() + p#face, size = placed#tileSize }) }
    }

    /// atlas の灯りを、鍵 key の 2d-array の layer の塊へ置く。置いた塊の番号を slot に入れた atlas を返す（塗りのシェーダーは slot で引く）。
    /// 前のコマに置いた灯り（中身が同じ）は同じ塊に残し、新しい灯りは今のコマで使っていない塊のうち、一番前に使った塊へ置く。今のコマで置いた塊は誰にも奪わせない。
    // WhyNot: 灯りの並び（slot）をそのまま塊の番号にしない — 画面の真ん中に近い順なので、灯りが 1 本入れ替わるだけで全部の灯りの面の中身の鍵が変わり、持ち越せない。
    /// （テスト用に pub。）
    pub def placeLights(table: Table, gen: Int64, key: Key, atlas: Scene3d.PointShadows.Atlas): Scene3d.PointShadows.Atlas \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let capacity = layerCountOfAtlas(atlas) / facesPerLight();
        let held = Map.getWithDefault(key, Map.empty(), Ref.get(table#blocks));
        let keyed = atlas#lights |> List.map(l -> (l, lightKeyOf(l)));
        let kept = keyed |> List.foldLeft((acc, lk) -> match Map.get(snd(lk), held) {
            case Some((b, _)) if b < capacity and not Set.memberOf(b, snd(acc)) => (Map.insert(snd(lk), b, fst(acc)), Set.insert(b, snd(acc)))
            case _                                                              => acc
        }, (Map.empty(), Set.empty()));
        let lastUsedOf = (b: Int32) -> held |> Map.filter(e -> fst(e) == b) |> Map.toList |> List.map(e -> snd(snd(e))) |> List.maximum |> Option.getWithDefault(-1i64);
        let placed = keyed |> List.foldLeft((acc, lk) -> match Map.get(snd(lk), fst(acc)) {
            case Some(_) => acc
            case None    =>
                let free = List.range(0, capacity) |> List.filter(b -> not Set.memberOf(b, snd(acc)));
                let pick = free |> Sort.sortStableBy(b -> (lastUsedOf(b), b)) |> List.head |> Option.getWithDefault(0);
                (Map.insert(snd(lk), pick, fst(acc)), Set.insert(pick, snd(acc)))
        }, kept);
        let (blockOf, taken) = placed;
        let survivors = held |> Map.filter(e -> not Set.memberOf(fst(e), taken));
        let now = keyed |> List.foldLeft((acc, lk) -> Map.insert(snd(lk), (Map.getWithDefault(snd(lk), 0, blockOf), gen), acc), survivors);
        Ref.put(Map.insert(key, now, Ref.get(table#blocks)), table#blocks);
        { lights = keyed |> List.map(lk -> { slot = Map.getWithDefault(snd(lk), 0, blockOf) | fst(lk) }) | atlas }
    }

    /// 灯りの中身の鍵（位置・range・near・far。面の行列と影に効く範囲の元）。
    // WhyNot: 同じ位置・同じ range の灯りを別の灯りとして数えない — 中身が同じなら面の行列も影も同じで、同じ塊を指してよい（2 本とも同じ塊へ置かれ、片方の塊が空く）。
    // WhyNot: 字にしない — 灯りごとに毎コマ Float64.toString を 6 回呼ぶ（ブラウザ版で重い）。
    def lightKeyOf(l: Scene3d.PointShadows.ShadowedPointLight): (Int64, Int64) =
        let bits = (x: Float64) -> Double.doubleToLongBits(x + 0.0);
        let p = l#position;
        let a = fnv1aStep(fnv1aStep(fnv1aStep(seedA(), bits(p#x)), bits(p#y)), fnv1aStep(bits(p#z), bits(l#range)));
        (finalize(fnv1aStep(a, bits(l#near))), finalize(mixLaneB(mixLaneB(seedB(), bits(p#x) + bits(l#far)), bits(p#y) + bits(p#z) + bits(l#range))))

    /// 灯り 1 本の面の数（layer は slot × この数 + 面。塗りのシェーダーの uPointShadowAtlas.y）。
    pub def facesPerLight(): Int32 = 6

    /// atlas の layer の数。atlas の塊の数（横 × 縦）× 灯り 1 本の面の数で、本数は設定の上限で決まりコマの本数では変わらない。
    // WhyNot: 影を落とす灯りの数（atlas#lights）で数えない — コマごとに数が変わり、描き先を作り直す。
    pub def layerCountOfAtlas(atlas: Scene3d.PointShadows.Atlas): Int32 =
        atlas#blocksPerRow * (atlas#height / (2 * atlas#tileSize)) * facesPerLight()

    def mapSizeOf(planner: Planner, m: Scene3d.ShadowMap): Int32 \ IO =
        if (m#mapSize > maxShadowMapSize()) {
            warnShadowOnce(planner, "size", "scene3d: 影の地図の mapSize ${m#mapSize} は大きすぎる — ${maxShadowMapSize()} で描く");
            maxShadowMapSize()
        } else m#mapSize

    def nextAtlasKey(usedAtlases: Ref[Map[(Int32, Int32), Int32], Global], atlas: Scene3d.PointShadows.Atlas): Key \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let shape = (atlas#tileSize, layerCountOfAtlas(atlas));
        let ordinal = Map.getWithDefault(shape, 0, Ref.get(usedAtlases));
        Ref.put(Map.insert(shape, ordinal + 1, Ref.get(usedAtlases)), usedAtlases);
        atlasKeyOf(atlas#tileSize, layerCountOfAtlas(atlas), ordinal)
    }

    def samplingOf(planner: Planner, plan: ShadowPlan[b]): ShadowSampling \ IO =
        let caster = plan#caster;
        match plan#light {
            case ShadowLight.Spot(spotIndex) =>
                let r = caster#settings#pcfRadius;
                let radius = if (r > maxShadowPcfRadius()) {
                    warnShadowOnce(planner, "pcf", "scene3d: 影の pcfRadius ${r} は大きすぎる — ${maxShadowPcfRadius()} で数える");
                    maxShadowPcfRadius()
                } else Int32.max(0, r);
                ShadowSampling.Spot({ matrix = caster#matrix, bias = caster#settings#bias, pcfRadius = radius, strength = caster#settings#strength, spotIndex = spotIndex })
            case ShadowLight.Sun(setup) =>
                ShadowSampling.Sun({ matrix = caster#matrix, bias = setup#depthBias, normalShift = setup#normalShift, pcfRadius = setup#pcfRadius,
                                     strength = setup#strength, forward = setup#forward, distance = setup#distance, fadeWidth = setup#fadeWidth,
                                     softnessScale = setup#softnessScale })
            case ShadowLight.Point(p) => ShadowSampling.Point(p#atlas, p#slots)
        }

    /// 1 体ごとの値の番号を振り終えた場面の計画 plan の影の材料を、uses（assign の答えの、その場面の分）の描き先へ描く pass にする（同じ並び）。
    /// 行の形の番号は ctx（plan の場面の Render3d.SceneList.contextOf）で振る（GPU には作らない）。
    pub def buildPasses(ctx: Render3d.SceneList.Context, uses: List[ShadowMapUse], plan: ScenePlan[MeshBatch]): List[ShadowPass] \ IO =
        buildPassesWith(ctx, uses, plan, (frustum, scene, _) -> checked_ecast(Scene3d.Backend.shadowCastingBillboardsOf(frustum, scene)))

    /// buildPasses の、太陽の地図の行に入れる板を sunBoards(影を落とす物の視錐台, 場面, 板の横の向き) で選ぶ版（WebGPU は動かない板を控えへ回し、残りだけを選ぶ:
    /// Render3d.WebGpuShadowBoards.sunBoardsOf）。buildPasses は Scene3d.Backend.shadowCastingBillboardsOf（castShadows の板を全部）。
    pub def buildPassesWith(ctx: Render3d.SceneList.Context, uses: List[ShadowMapUse], plan: ScenePlan[MeshBatch],
                            sunBoards: (Frustum.Frustum, Scene3d.Scene3dCmd, Vec3.Vec3) -> List[Scene3d.BillboardFields] \ IO): List[ShadowPass] \ IO =
        let scene = plan#cmd#scene;
        let right = Scene3d.Backend.billboardShadowRightOfScene(scene);
        List.zip(uses, plan#shadowPlans) |> List.map(pair -> passOf(ctx, scene, right, sunBoards, pair))

    def passOf(ctx: Render3d.SceneList.Context, scene: Scene3d.Scene3dCmd, right: Vec3.Vec3,
               sunBoards: (Frustum.Frustum, Scene3d.Scene3dCmd, Vec3.Vec3) -> List[Scene3d.BillboardFields] \ IO, pair: (ShadowMapUse, ShadowPlan[MeshBatch])): ShadowPass \ IO =
        let (m, sp) = pair;
        match sp#light {
            case ShadowLight.Sun(_)   =>
                let boards = sunBoards(sp#caster#frustum, scene, right) |> List.map(f -> (f, None));
                { map = m, list = Render3d.SceneList.buildShadowList(ctx, sp#plain, sp#skinned, boards), billboardRight = right, rightPerBillboard = false, contents = None }
            case ShadowLight.Spot(_)  =>
                { map = m, list = Render3d.SceneList.buildShadowList(ctx, sp#plain, sp#skinned, Nil), billboardRight = right, rightPerBillboard = false, contents = None }
            case ShadowLight.Point(p) =>
                let boards = if (p#unread) Nil
                    else Scene3d.PointShadows.castingBillboardsOf(scene, p#light) |> List.filter(fr -> isBoardInside(sp#caster#frustum, fst(fr)))
                        |> List.map(fr -> (fst(fr), Some(snd(fr))));
                { map = m, list = Render3d.SceneList.buildShadowList(ctx, sp#plain, sp#skinned, boards), billboardRight = right, rightPerBillboard = true, contents = None }
        }

    /// 影の地図に描く板 f（大きさは倍率を掛けた後）が視錐台 frustum に掛かるか（外接球で見る。Scene3d.isBillboardOutsideFrustum と同じ半径）。
    def isBoardInside(frustum: Frustum.Frustum, f: Scene3d.BillboardFields): Bool =
        let reach = (a: Float64) -> Float64.max(Float64.abs(a), Float64.abs(1.0 - a));
        let rx = f#size#x * reach(f#anchor#x);
        let ry = f#size#y * reach(f#anchor#y);
        Frustum.intersectsSphere(frustum, f#position, Num.sqrt(rx * rx + ry * ry))

    /// 動かない物だけを描いた深度の控え（Render3d.WebGpuShadowCache・Render3d.GlShadowCache）の鍵: 控えの一辺 size・光の行列 pass#map#view・
    /// 持ち越した集まりの識別 carriedKey（作り直すと替わる）が同じなら、控えの中身は同じ。tint は影に効かないので入れない。
    pub def cacheKeyOf(size: Int32, pass: ShadowPass, carriedKey: String): String \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let cells = Render3d.matrixArray(pass#map#view) |> Array.toList |> List.map(Float32.toString) |> String.intercalate(",");
        "${Int32.toString(size)}|${cells}|${carriedKey}"
    }

    // ── ずらす控え（太陽の地図の控えを、光の行列の平行移動の分だけずらして使い回す。WebGPU だけ） ──

    /// ずらす控えの鍵: cacheKeyOf から光の行列の平行移動（列優先の 12・13・14 番）を抜いた物。回転・縮み・奥行きの幅・一辺・持ち越した集まりが同じなら、
    /// 中身は平行移動の違いだけ（太陽の箱は中心だけが動く: Scene3d.Internal.SunShadow.setupOf）。頭の "shift|" で cacheKeyOf の鍵と分ける。
    pub def shiftKeyOf(size: Int32, pass: ShadowPass, carriedKey: String): String \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let m = Render3d.matrixArray(pass#map#view);
        let cells = List.range(0, 16) |> List.filter(i -> i < 12 or i > 14) |> List.map(i -> Float32.toString(Array.get(i, m))) |> String.intercalate(",");
        "shift|${Int32.toString(size)}|${cells}|${carriedKey}"
    }

    /// 光の行列の平行移動（clip の x・y・z。列優先の 12・13・14 番を float にした物）。
    pub def translationOf(pass: ShadowPass): (Float32, Float32, Float32) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let m = Render3d.matrixArray(pass#map#view);
        (Array.get(12, m), Array.get(13, m), Array.get(14, m))
    }

    /// ずらす控えの次の一手。Reuse = 平行移動が前と同じ（写すだけ）・Redraw = 全部を描き直す・Shift(dx, dy) = 前の中身を dx・dy 画素ずらして写し、出てきた帯だけ描く。
    pub enum ShiftStep with Eq, ToString {
        case Reuse
        case Redraw
        case Shift(Int32, Int32)
    }

    /// 一辺 size の控えが平行移動 placed（x・y）で描いてある時、今の平行移動 now（x・y）へ移る一手（placed が None は描いていない控え）。
    /// clip の x が Δ 動くと中身は Δ × size / 2 画素右へ、y が Δ 動くと上へ（texture の行は下向きなので行の番号は減る）動く。
    /// 動きが画素の整数倍（差が texelSlackOf の許容まで。ずらす量は四捨五入した整数）で、縦横とも一辺より小さい時だけずらす。ほかは描き直す。
    pub def shiftStepOf(size: Int32, placed: Option[(Float32, Float32)], now: (Float32, Float32)): ShiftStep = match placed {
        case None => ShiftStep.Redraw
        case Some(p) =>
            if (p == now) ShiftStep.Reuse
            else {
                let half = Int32.toFloat64(size) / 2.0;
                let texels = (was: Float32, is: Float32) -> (Float32.toFloat64(is) - Float32.toFloat64(was)) * half;
                let slack = (was: Float32, is: Float32) -> texelSlackOf(half, was, is);
                match (wholeTexelsOf(size, slack(fst(p), fst(now)), texels(fst(p), fst(now))),
                       wholeTexelsOf(size, slack(snd(p), snd(now)), 0.0 - texels(snd(p), snd(now)))) {
                    case (Some(dx), Some(dy)) => ShiftStep.Shift(dx, dy)
                    case _                    => ShiftStep.Redraw
                }
            }
    }

    /// ずらす控えの z（全部を描き直した時の光の行列の clip の z）から今の z までの差の上限（Render3d.WebGpuShadows.shiftedCacheOf）。超えたら全部を描き直す。
    /// 0.0625 は奥行き（0..1）で 1/32、太陽の箱の奥行き（near..far）の 3% ほど。hd2d-starter を北へ歩くと z は 1 コマに 3.6e-4 ほど動き、
    /// 歩き続けて 170 コマ（60fps で 3 秒ほど）に 1 回描き直す（歩く 63 コマの差は 0.0115 までで、描き直しは 0 回）。
    // WhyNot: 上限を無くさない — 控えは描き直した時の z のまま持ち、差は写す時に足すだけ。近い面・遠い面の前後で切られる動かない物は、
    //   切られた所が描き直した時の面のままなので、差が大きいほど今の面で切った絵からずれる。
    // WhyNot: もっと小さくしない — 描き直すコマは 4096 の控えを全部描く（毎コマ描き直していた前の道はスマホで 30fps ほど）。
    //   小さいと歩き続けるだけで描き直すコマが増え、そのコマだけ 1 コマの時間を超える。
    pub def maxShiftDrift(): Float64 = 0.0625

    /// 控えの z が heldZ の時、今の z に向けて一手 step をそのまま使うか（差が maxShiftDrift を超えたら Redraw に替える）。
    pub def withDriftLimitOf(step: ShiftStep, heldZ: Float32, z: Float32): ShiftStep =
        if (Float64.abs(Float32.toFloat64(z) - Float32.toFloat64(heldZ)) > maxShiftDrift()) ShiftStep.Redraw else step

    /// 平行移動が was から is へ動いた時の画素の数（× half）を整数と見なす許容。0.02 画素か、2 つの f32 の丸め（大きい方の値の 1 ulp
    /// = |値| × 2^-23 まで）を画素へ移した物の 2 倍の大きい方。
    // WhyNot: 許容を決まった小さな値（前は 0.001 画素）にしない — 光の行列の 12・13 番は f32 で、|値| が 8 以上（カメラが光の空間の原点から
    //   箱の半幅の 8 倍以上離れた所）では差の丸めが 1 ulp × 2048 で 0.002 画素を超え、ずらしが不規則に外れて全部の描き直しに落ちる。
    // WhyNot: ずらす量を SunShadow が丸めた中心の格子の番号から取らない — Scene3d.Internal.SunShadow.setupOf が返す Scene3d.SunShadowSetup は
    //   行列しか持たず、番号を足すと pub の型が替わる。中心は画素の刻みに丸めてあるので本当の差は整数で、外れるのは f32 の丸めの分だけ。
    def texelSlackOf(half: Float64, was: Float32, is: Float32): Float64 =
        let largest = Float64.max(Float64.abs(Float32.toFloat64(was)), Float64.abs(Float32.toFloat64(is)));
        Float64.max(0.02, 2.0 * largest * 1.1920928955078125e-7 * half)

    /// v が整数（差が slack まで・slack は 1/4 画素より小さい）で絶対値が size より小さければ、四捨五入したその整数。
    def wholeTexelsOf(size: Int32, slack: Float64, v: Float64): Option[Int32] =
        let n = Float64.round(v);
        if (not (Float64.isFinite(v)) or slack >= 0.25 or Float64.abs(v - n) > slack or Float64.abs(n) >= Int32.toFloat64(size)) None
        else Float64.tryToInt32(n)

    /// 画素の矩形（左上 x・y・幅・高さ。WebGPU の scissor と同じ向き）。
    pub type alias TexelRect = { x = Int32, y = Int32, width = Int32, height = Int32 }

    /// 一辺 size の地図の中身が dx・dy 画素ずれた時（新しい画素 (u, v) に前の (u − dx, v − dy) が入る）に新しく出てくる帯（地図の画素）。
    /// 縦の帯と、残りの幅の横の帯の L 字。空の帯は入れない。
    pub def exposedRectsOf(size: Int32, dx: Int32, dy: Int32): List[TexelRect] =
        let x0 = Int32.max(0, dx);
        let x1 = Int32.min(size, size + dx);
        let column = if (dx > 0) { x = 0, y = 0, width = dx, height = size } else { x = size + dx, y = 0, width = 0 - dx, height = size };
        let row = if (dy > 0) { x = x0, y = 0, width = x1 - x0, height = dy } else { x = x0, y = size + dy, width = x1 - x0, height = 0 - dy };
        (column :: row :: Nil) |> List.filter(r -> r#width > 0 and r#height > 0)

    /// 地図の中身が dx・dy 画素ずれた後の、地図の画素から控えの画素へのずれ（控えの中身は動かさないので、ずれを逆へ動かす。0 以上 size 未満）。
    pub def shiftedOffsetOf(size: Int32, offset: (Int32, Int32), dx: Int32, dy: Int32): (Int32, Int32) =
        (Int32.modulo(fst(offset) - dx, size), Int32.modulo(snd(offset) - dy, size))

    /// 地図の画素の矩形 r を、ずれ (ox, oy)（0 以上 size 未満）を足した控えの画素へ移し、控えの右の端・下の端で回り込む所で分けた (控えの矩形, kx, ky)。
    /// kx・ky = 回り込んだ（一辺を引いた）か（1）どうか（0）。
    pub def wrapRectsOf(size: Int32, r: TexelRect, ox: Int32, oy: Int32): List[(TexelRect, Int32, Int32)] =
        let xs = wrapSpansOf(size, r#x + ox, r#width);
        let ys = wrapSpansOf(size, r#y + oy, r#height);
        xs |> List.flatMap(match (x, w, kx) -> ys |> List.map(match (y, h, ky) -> ({ x = x, y = y, width = w, height = h }, kx, ky)))

    /// [a, a + w)（0 ≤ a < 2 × size・a + w ≤ 2 × size）を、[0, size) に入る所（k = 0）と一辺を引いた所（k = 1）に分ける（空は入れない）。
    def wrapSpansOf(size: Int32, a: Int32, w: Int32): List[(Int32, Int32, Int32)] =
        let near = (a, Int32.min(a + w, size) - a, 0);
        let start = Int32.max(a, size);
        let far = (start - size, a + w - start, 1);
        (near :: far :: Nil) |> List.filter(match (_, n, _) -> n > 0)

    /// 控えを描き直したコマが続いた数 streak を進め（redrawn が偽なら 0 に戻す）、cacheMissHintFrames() に届いたら warned を立てて 1 回だけ知らせる（GL と WebGPU の控えがコマの終わりに呼ぶ）。
    // WhyNot: 1 回描き直しただけで知らせない — 歩いて太陽の範囲の格子を越えた・灯りが入れ替わったコマは描き直すのが正しい。
    pub def noteCacheMisses(streak: Ref[Int32, Global], warned: Ref[Bool, Global], redrawn: Bool): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let n = if (redrawn) Ref.get(streak) + 1 else 0;
        Ref.put(n, streak);
        if (n < cacheMissHintFrames() or Ref.get(warned)) ()
        else {
            Ref.put(true, warned);
            Log.warn("scene3d: 影の地図の staticGroup の控えを ${Int32.toString(n)} コマ続けて描き直している（@shadow-cache-miss-hint）— 点光源の位置を毎コマ変えたり、カメラの動きで光の行列が毎コマ替わったりすると"
                + "影の地図を持ち越せない。太陽の向きはそのまま毎コマ渡してよい（engine が 0.25° ごとにしか描き直さない）。点光源は動かさない・カメラは snapCells で格子に載せる（engine の docs/scene3d.md の「動かない物をまとめる（staticGroup）」）")
        }
    }

    /// noteCacheMisses が知らせるまでに続くコマの数（60 fps で約 2 秒）。
    pub def cacheMissHintFrames(): Int32 = 120

    /// 控えの一辺（atlas の面は面の一辺・ほかは地図の一辺）。
    pub def cacheSizeOf(pass: ShadowPass): Int32 = match pass#map#tile {
        case Some(t) => t#size
        case None    => fst(extentOf(pass#map#key))
    }

    /// 鍵 key の描き先を（無ければ allocator で作って）今の世代 gen で使ったと控える。作ったら真。
    pub def ensure(table: Table, allocator: Allocator, gen: Int64, key: Key): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let held = Ref.get(table#lastUsed);
        let made = not Map.memberOf(key, held);
        if (made) { allocator#create(key); forgetLayers(table, key) } else ();
        Ref.put(Map.insert(key, gen, held), table#lastUsed);
        made
    }

    /// Render3d.idleTargetFrames() の数の画面のコマ使わなかった描き先を allocator で捨て、捨てた数を返す（画面のコマの終わりに 1 回）。
    pub def sweep(table: Table, allocator: Allocator, gen: Int64): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let held = Ref.get(table#lastUsed);
        let idle = Map.filter(lastUsed -> gen - lastUsed > Render3d.idleTargetFrames(), held);
        if (Map.isEmpty(idle)) 0
        else {
            Map.forEach((key, _) -> { allocator#destroy(key); forgetLayers(table, key); Ref.put(Map.remove(key, Ref.get(table#blocks)), table#blocks) }, idle);
            Ref.put(Map.difference(held, idle), table#lastUsed);
            Map.size(idle)
        }
    }

    /// 作ってある描き先を全部 allocator で捨てる。
    pub def release(table: Table, allocator: Allocator): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Map.forEach((key, _) -> allocator#destroy(key), Ref.get(table#lastUsed));
        Ref.put(Map.empty(), table#lastUsed);
        Ref.put(Map.empty(), table#blocks);
        Ref.put(Map.empty(), table#layerKeys)
    }

    /// 鍵 key の描き先の layer に最後に描いた中身の鍵を全部忘れる（描き先を作った・捨てた時。作り直した texture の中身は前の鍵の物ではない）。
    def forgetLayers(table: Table, key: Key): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put(Map.filterWithKey(k -> _ -> fst(k) != key, Ref.get(table#layerKeys)), table#layerKeys)
    }

    // ── 面ごとの中身の鍵（点光源の面を、前のコマと中身が同じなら描き直さない） ──

    /// 面の中身の鍵（2 本の 64 bit。行の数・形・動く物の値・板の値・光の行列を別の混ぜ方で畳んだ物）。
    pub type alias LayerKey = (Int64, Int64)

    /// 面の中身の鍵に入れる物（動く物と板）の数の上限。超えた面は鍵を作らず毎コマ描く。
    def maxKeyedInstances(): Int32 = 512

    /// 試しの旗 FLIX_GE_SHADOW_CACHE=off なら、動かない物の影の地図を控えずに毎コマ描く（控えの有無で同じ絵かを比べる・控えの効き目を測る）。
    /// ブラウザは環境変数を持たないので、頁の旗 ?fge=shadowcache-off が入れる System の property fge.shadowCacheOff も見る（比べの門が 1 つの JVM の中で旗を切り替えるのにも使う）。
    pub def isShadowCacheOff(): Bool \ IO =
        RenderNullable.optionalString(System.getenv("FLIX_GE_SHADOW_CACHE")) == Some("off") or RenderNullable.optionalString(System.getProperty("fge.shadowCacheOff")) == Some("1")

    /// passes の点光源の面に、描く中身の鍵を入れる。out = 1 体ごとの値（Render3d.InstanceValues が番号を振って詰めた float。1 体 floatsPerInstance 個）・
    /// textureOf = 板の絵の名前 → 全体の登録の絵（版と、レンダーターゲットの絵か）。試しの旗で切っている時は何も入れない（鍵を作る手間も払わない）。
    /// 1 体の値の hash は、この呼び出し（prepare の場面 1 つ）で 1 回だけ求めて、その体が入る全部の面で使い回す。
    pub def withContentKeys(out: FloatBuffer, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO, passes: List[ShadowPass]): List[ShadowPass] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (isShadowCacheOff()) passes
        else {
            let bodies = Array.repeat(Global, bodyCountOf(passes), 0i64);
            passes |> List.map(p -> { contents = contentKeyOf(out, textureOf, bodies, p) | p })
        }
    }

    /// passes の行が指す 1 体ごとの値の番号の上限（hash の入れ物の長さ）。
    def bodyCountOf(passes: List[ShadowPass]): Int32 \ IO =
        passes |> List.foldLeft((n, p) -> Int32.max(n, bodyEndOf(p#list)), 0)

    def bodyEndOf(list: SceneList): Int32 \ IO = bodyEndFrom(list, 0, rowCountOf(list), 0)

    def bodyEndFrom(list: SceneList, row: Int32, end: Int32, acc: Int32): Int32 \ IO =
        if (row >= end) acc
        else bodyEndFrom(list, row + 1, end, if (kindAt(list, row) == SceneRowKind.VertexColor) Int32.max(acc, firstInstanceAt(list, row) + countAt(list, row)) else acc)

    /// 面 pass の描く中身の鍵。点光源の面でないか、骨つきの行がある（姿勢は鍵に入れない）か、動く物と板が maxKeyedInstances を超えるか、
    /// 絵が見つからない板・レンダーターゲットの絵の板（絵の中身が毎コマ替わる）がある面は None（毎コマ描く）。
    /// 入れる物: 面の一辺・光の行列（位置・near・far・縮みを含む）・行の数・行ごとの 形の中身の鍵（Mesh3d.contentHash）と動く物の数と、その world の行列と姿勢の行・
    /// 板の行の絵の番号と版と板の値。持ち越した集まり（staticGroup）の中身は控えの鍵（withLayerCarry が足す carriedKey）が受け持ち、ここには入らない。
    // WhyNot: 1 体ごとの値の float 32 個を全部は入れない — 影の深度の詰め方（InstanceValues.PackMode.ShadowDepth）は法線と tint の所へ前の物の値を残すので、同じ中身でも値が揺れる。world の 16 個と姿勢の行の 1 個だけ。
    // WhyNot: 影の頂点シェーダーが時刻（風）を読むようになったら、鍵に時刻が要る — 今は読まないので入れない（読み始めたら入れ忘れて影が止まる）。
    def contentKeyOf(out: FloatBuffer, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO, bodies: Array[Int64, Global], pass: ShadowPass): Option[LayerKey] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let list = pass#list;
        let n = rowCountOf(list);
        match pass#map#tile {
            case None    => None
            case Some(t) =>
                if (keyedCountOf(list, 0, n, 0) > maxKeyedInstances() or hasUnkeyableRow(list, textureOf, 0, n)) None
                else {
                    // acc = 2 本の鍵の途中の値（組を返す再帰にせず、1 面に 1 つの入れ物へ混ぜる）。
                    let acc = Array#{fnv1aStep(fnv1aStep(seedA(), Int32.toInt64(t#size)), Int32.toInt64(n)), fnv1aStep(seedB(), Int32.toInt64(n))} @ Global;
                    mixView(matrixArray(pass#map#view), 0, acc);
                    mixRows(out, textureOf, bodies, list, 0, n, acc);
                    Some((finalize(Array.get(0, acc)), finalize(Array.get(1, acc))))
                }
        }
    }

    /// 行 [row, end) の動く物と板の数の合計（板の行は板の数）。
    def keyedCountOf(list: SceneList, row: Int32, end: Int32, acc: Int32): Int32 \ IO =
        if (row >= end) acc
        else keyedCountOf(list, row + 1, end, acc + (if (kindAt(list, row) == SceneRowKind.Skinned) maxKeyedInstances() + 1 else countAt(list, row)))

    /// 毎コマ描く行（絵が見つからない板・レンダーターゲットの絵の板）が [row, end) にあるか。
    def hasUnkeyableRow(list: SceneList, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO, row: Int32, end: Int32): Bool \ IO =
        if (row >= end) false
        else if (kindAt(list, row) == SceneRowKind.Billboard and isUnkeyableBoard(list, textureOf, row)) true
        else hasUnkeyableRow(list, textureOf, row + 1, end)

    def isUnkeyableBoard(list: SceneList, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO, row: Int32): Bool \ IO =
        match textureOf(billboardAt(list, row)#texture) {
            case None     => true
            case Some(rt) => rt#renderTarget
        }

    /// acc の 2 本へ x を混ぜる。
    def mixBoth(acc: Array[Int64, Global], x: Int64): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.put(fnv1aStep(Array.get(0, acc), x), 0, acc);
        Array.put(mixLaneB(Array.get(1, acc), x), 1, acc)
    }

    def mixView(view: Array[Float32, Global], i: Int32, acc: Array[Int64, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (i >= Array.length(view)) ()
        else {
            mixBoth(acc, floatBits(Array.get(i, view)));
            mixView(view, i + 1, acc)
        }
    }

    def mixRows(out: FloatBuffer, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO, bodies: Array[Int64, Global], list: SceneList,
                row: Int32, end: Int32, acc: Array[Int64, Global]): Unit \ IO =
        if (row >= end) ()
        else {
            mixRow(out, textureOf, bodies, list, row, acc);
            mixRows(out, textureOf, bodies, list, row + 1, end, acc)
        }

    /// 行 row の鍵への混ぜ（形の中身の鍵と数と動く物の hash・板の絵の番号と版と板の値）。
    def mixRow(out: FloatBuffer, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO, bodies: Array[Int64, Global], list: SceneList,
               row: Int32, acc: Array[Int64, Global]): Unit \ IO =
        match kindAt(list, row) {
            case SceneRowKind.VertexColor =>
                let count = countAt(list, row);
                mixBoth(acc, meshBitsOf(headAt(list, row)#fields#mesh));
                mixBoth(acc, Int32.toInt64(count));
                mixBodies(out, bodies, firstInstanceAt(list, row), firstInstanceAt(list, row) + count, acc)
            case SceneRowKind.Billboard   =>
                let at = valuesAt(list, row);
                let count = countAt(list, row);
                mixBoth(acc, Int32.toInt64(textureIdAt(list, row)));
                mixBoth(acc, textureOf(billboardAt(list, row)#texture) |> Option.map(rt -> Int32.toInt64(Hash.hash(rt#version))) |> Option.getWithDefault(0i64));
                mixBoth(acc, Int32.toInt64(count));
                if (at < 0) () else mixBoards(list#values, at, at + count * billboardValueFloats(), acc)
            case _                        => mixBoth(acc, 7i64)
        }

    /// 動く物の番号 [i, end) の hash を混ぜる（求めていない物は 1 回だけ求めて bodies に入れる。0 は未計算の印）。
    def mixBodies(out: FloatBuffer, bodies: Array[Int64, Global], i: Int32, end: Int32, acc: Array[Int64, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (i >= end) ()
        else {
            let held = Array.get(i, bodies);
            let h = if (held != 0i64) held else { let made = bodyHashOf(out, i); Array.put(made, i, bodies); made };
            mixBoth(acc, h);
            mixBodies(out, bodies, i + 1, end, acc)
        }
    }

    def mixBoards(values: Array[Float32, Global], at: Int32, end: Int32, acc: Array[Int64, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (at >= end) ()
        else {
            mixBoth(acc, floatBits(Array.get(at, values)));
            mixBoards(values, at + 1, end, acc)
        }
    }

    /// 動く物 1 体の hash（world の 16 個と姿勢の行）。
    def bodyHashOf(out: FloatBuffer, i: Int32): Int64 \ IO =
        let base = i * floatsPerInstance();
        let at = (k: Int32) -> floatBits(out.get(base + k));
        let h0 = fnv1aStep(seedA(), at(0));
        let h1 = fnv1aStep(h0, at(1)); let h2 = fnv1aStep(h1, at(2)); let h3 = fnv1aStep(h2, at(3));
        let h4 = fnv1aStep(h3, at(4)); let h5 = fnv1aStep(h4, at(5)); let h6 = fnv1aStep(h5, at(6)); let h7 = fnv1aStep(h6, at(7));
        let h8 = fnv1aStep(h7, at(8)); let h9 = fnv1aStep(h8, at(9)); let h10 = fnv1aStep(h9, at(10)); let h11 = fnv1aStep(h10, at(11));
        let h12 = fnv1aStep(h11, at(12)); let h13 = fnv1aStep(h12, at(13)); let h14 = fnv1aStep(h13, at(14)); let h15 = fnv1aStep(h14, at(15));
        let h = finalize(fnv1aStep(h15, at(23)));
        if (h == 0i64) 1i64 else h

    /// 形の中身の鍵（16 進 16 字）を 64 bit にする。
    // WhyNot: Long.parseUnsignedLong を使わない — ブラウザ版（TeaVM）に無い。8 字ずつ parseLong で読む。
    def meshBitsOf(mesh: Mesh3d.Mesh3d): Int64 =
        let hex = Mesh3d.contentHash(mesh);
        Int64.bitwiseOr(Int64.leftShift(Long.parseLong(hex.substring(0, 8), 16), 32), Long.parseLong(hex.substring(8, 16), 16))

    def floatBits(f: Float32): Int64 = Int32.toInt64(Float.floatToRawIntBits(f + 0.0f32))

    def seedA(): Int64 = -3750763034362895579i64

    def seedB(): Int64 = 7046029254386353131i64


    /// ContentHash.fnv1aStep と別の混ぜ方（足してから素数を掛け、回す）。同じ入力が 2 本とも同じ値に潰れにくくする。
    def mixLaneB(h: Int64, x: Int64): Int64 =
        let m = (h + x) * -7046029254386353131i64;
        Int64.bitwiseXor(m, Int64.logicalRightShift({ dist = 29 }, m))


    /// 面 layer の描き方の決まり: 点光源の面は、前にその layer へ描いた中身の鍵と同じなら draw を呼ばず前の深度を使い（touch で使った印だけ付ける）、
    /// 違えば draw で描いて、描き切れた（draw が真）時だけ鍵を控える。点光源の面でない pass は毎コマ draw する。
    /// carriedKey = 持ち越した集まりの識別（集まりを作り直すと替わる）・noteShadow = 省いたか（真）積んだか（偽）の数え。
    // WhyNot: 一部の行を描けなかった（絵の group が無い・プログラムが無い・draw を積まない旗）面の鍵を控えない — 次のコマに同じ鍵で省くと、欠けた影が絵が揃うまで残る。
    pub def withLayerCarry(table: Table, pass: ShadowPass, carriedKey: String, noteShadow: Bool -> Unit \ IO, touch: Unit -> Unit \ IO, draw: Unit -> Bool \ IO): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match pass#map#tile {
            case None    => discard draw()
            case Some(t) =>
                let key = pass#map#key;
                let layerKey = pass#contents |> Option.map(match (a, b) -> (a, Int64.bitwiseXor(b, Int32.toInt64(Hash.hash(carriedKey)))));
                let current = match layerKey {
                    case None    => false
                    case Some(k) => Map.get((key, t#layer), Ref.get(table#layerKeys)) == Some(k)
                };
                noteShadow(current);
                if (current) touch()
                else {
                    let drawn = draw();
                    let held = Ref.get(table#layerKeys);
                    Ref.put(match layerKey {
                        case Some(k) if drawn => Map.insert((key, t#layer), k, held)
                        case _                => Map.remove((key, t#layer), held)
                    }, table#layerKeys)
                }
        }
    }
}
