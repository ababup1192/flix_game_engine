// Render3d.ShadowMaps — 影の地図の pass の計画と、影の地図の描き先の寿命の表（前半。GPU を呼ばない）。GL（Render3d.Shadow）と WebGPU（Render3d.WebGpuShadows）が同じ関数を使う。
// 計画: prepare 1 回の場面ごとの影の材料（Render3d.ScenePlan の shadowPlans）に、描き先の鍵（一辺の画素と、同じ prepare の中で同じ大きさの何枚目か）と、
// 色の pass が地図を引く値（Render3d.ShadowMaps.ShadowSampling）を決め（assign）、1 体ごとの値の番号を振った材料から行（Render3d.SceneList）を作る（buildPasses）。
// 寿命: 鍵ごとに作った事と最後に使った世代を持ち、使わなくなった描き先を捨てる物を決める。GPU の描き先を作る・捨てるのは backend の Allocator。
// WhyNot: 影の地図の pass を Render3d.ScenePlan.ScenePassSpec の case にしない — 場面の pass の列（Render3d.SceneList.ScenePasses）は「場面の描き先 1 つへ書く」前提で、
//   影の地図は鍵ごとの別の描き先へ深度だけを書き、GL では Design の場面より先に prepare の全部の場面の分を描く。case にすると場面の列を流す 2 つの backend に読まない case が生える。
mod Render3d.ShadowMaps {
    use Render3d.{ShadowLight, ShadowPlan, maxShadowMapSize, maxShadowPcfRadius}
    use Render3d.Batch.{MeshBatch}
    use Render3d.ScenePlan.{Planner, ScenePlan, warnShadowOnce}
    use Render3d.SceneList.{SceneList}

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
    /// Sun = 太陽の影（Scene3d.directionalShadowOf の値。bias = 地図の値から引く量・normalShift = 受ける点を法線へずらす world の長さ・forward = カメラの前の向き）・
    /// Point = 点光源の影の atlas（Render3dGlsl の uPointShadow*）。
    pub enum ShadowSampling {
        case Spot({ matrix = Mat4.Mat4, bias = Float64, pcfRadius = Int32, strength = Float64, spotIndex = Int32 })
        case Sun({ matrix = Mat4.Mat4, bias = Float64, normalShift = Float64, pcfRadius = Int32, strength = Float64, forward = Vec3.Vec3,
                   distance = Float64, fadeWidth = Float64 })
        case Point(Scene3d.PointShadows.Atlas)
    }

    /// 描き先の中の面 1 つ（点光源の影の atlas の 1 面）。layer = 2d-array の番号（灯りの slot × 6 + 面）・size = 一辺の画素。
    /// viewport は layer の全体。
    pub type alias Tile = { layer = Int32, size = Int32 }

    /// 影を落とす光 1 つに決めた描き先と引く値。view = world → 光の clip（地図を描く頂点シェーダーの目の行列。射影は単位行列）・
    /// tile = 描き先の中の描く面（None なら描き先の全体。点光源の影の atlas の面は Some）。
    pub type alias ShadowMapUse = { key = Key, view = Mat4.Mat4, sampling = ShadowSampling, tile = Option[Tile] }

    /// 影の地図を描く pass 1 つ（map の描き先へ list の行を深度だけで描く）。行は頂点の色の行（骨の無い物）と骨つきの行と、太陽の地図だけはその後に
    /// castShadows のビルボードの行（Scene3d.shadowCastingBillboardsOf）で、どれも分かれた理由は影の pass。
    /// billboardRight = ビルボードの板の横の向き（Scene3d.billboardShadowRightOf。縦は world の上）・
    /// rightPerBillboard = 板ごとの横の向きを行の値（Render3d.SceneList.putBillboardValues）から読むか（点光源の面。真なら billboardRight は読まない）。
    pub type alias ShadowPass = { map = ShadowMapUse, list = SceneList, billboardRight = Vec3.Vec3, rightPerBillboard = Bool }

    /// backend が描き先を作る・捨てる関数の組（鍵で控える）。
    pub type alias Allocator = { create = Key -> Unit \ IO, destroy = Key -> Unit \ IO }

    /// 寿命の表（作った鍵 → 最後に使った世代）。
    pub type alias Table = { lastUsed = Ref[Map[Key, Int64], Static] }

    pub def fresh(): Table \ IO = { lastUsed = Ref.fresh(Static, Map.empty()) }

    /// 作ってある描き先の鍵 → 最後に使った世代。
    pub def createdOf(table: Table): Map[Key, Int64] \ IO = Ref.get(table#lastUsed)

    /// prepare 1 回の場面ごとの影の材料（場面の並び・場面の中はスポットの次に太陽、その次に点光源の面）に、描き先と引く値を決める（同じ並び）。
    /// 一辺が上限を超えた地図は上限で描き、スポットの pcfRadius は上限で頭打ちにする（どちらも種類ごとに 1 回知らせる）。
    /// 点光源の面は、場面ごとに 1 枚の atlas（Atlas の鍵）の、その面の layer（tile）へ描く。
    // WhyNot: 同じ一辺の地図を場面をまたいで使い回さない — GL は全部の場面の地図を描き終えてから塗るので、同じ一辺の場面が 2 つ（1 つの場面のスポットと太陽でも）あれば地図を分ける。
    pub def assign(planner: Planner, plans: List[List[ShadowPlan[b]]]): List[List[ShadowMapUse]] \ IO =
        let used = Ref.fresh(Static, (Map.empty(): Map[Int32, Int32]));
        let usedAtlases = Ref.fresh(Static, (Map.empty(): Map[(Int32, Int32), Int32]));
        plans |> List.map(scenePlans -> {
            let sceneAtlas = Ref.fresh(Static, None);
            scenePlans |> List.map(plan -> match plan#light {
                case ShadowLight.Point(p) => atlasUseOf(usedAtlases, sceneAtlas, plan#caster#matrix, p)
                case _                    => squareUseOf(planner, used, plan)
            })
        })

    def squareUseOf(planner: Planner, used: Ref[Map[Int32, Int32], Static], plan: ShadowPlan[b]): ShadowMapUse \ IO =
        let size = mapSizeOf(planner, plan#caster#settings);
        let ordinal = Map.getWithDefault(size, 0, Ref.get(used));
        Ref.put(Map.insert(size, ordinal + 1, Ref.get(used)), used);
        { key = keyOf(size, ordinal), view = plan#caster#matrix, sampling = samplingOf(planner, plan), tile = None }

    /// 点光源の面 1 つの描き先。場面の atlas の鍵は場面で初めての面が決め（sceneAtlas）、同じ大きさの atlas の何枚目かは prepare の中で数える（usedAtlases）。
    def atlasUseOf(usedAtlases: Ref[Map[(Int32, Int32), Int32], Static], sceneAtlas: Ref[Option[Key], Static], view: Mat4.Mat4,
                   p: { atlas = Scene3d.PointShadows.Atlas, light = Scene3d.PointShadows.ShadowedPointLight, face = Int32 }): ShadowMapUse \ IO =
        let atlas = p#atlas;
        let key = match Ref.get(sceneAtlas) {
            case Some(k) => k
            case None    => nextAtlasKey(usedAtlases, sceneAtlas, atlas)
        };
        { key = key, view = view, sampling = ShadowSampling.Point(atlas), tile = Some({ layer = p#light#slot * facesPerLight() + p#face, size = atlas#tileSize }) }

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

    def nextAtlasKey(usedAtlases: Ref[Map[(Int32, Int32), Int32], Static], sceneAtlas: Ref[Option[Key], Static], atlas: Scene3d.PointShadows.Atlas): Key \ IO =
        let shape = (atlas#tileSize, layerCountOfAtlas(atlas));
        let ordinal = Map.getWithDefault(shape, 0, Ref.get(usedAtlases));
        Ref.put(Map.insert(shape, ordinal + 1, Ref.get(usedAtlases)), usedAtlases);
        let made = atlasKeyOf(atlas#tileSize, layerCountOfAtlas(atlas), ordinal);
        Ref.put(Some(made), sceneAtlas);
        made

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
                                     strength = setup#strength, forward = setup#forward, distance = setup#distance, fadeWidth = setup#fadeWidth })
            case ShadowLight.Point(p) => ShadowSampling.Point(p#atlas)
        }

    /// 1 体ごとの値の番号を振り終えた場面の計画 plan の影の材料を、uses（assign の答えの、その場面の分）の描き先へ描く pass にする（同じ並び）。
    /// 行の形の番号は ctx（plan の場面の Render3d.SceneList.contextOf）で振る（GPU には作らない）。
    pub def buildPasses(ctx: Render3d.SceneList.Context, uses: List[ShadowMapUse], plan: ScenePlan[MeshBatch]): List[ShadowPass] \ IO =
        let scene = plan#cmd#scene;
        let right = Scene3d.billboardShadowRightOfScene(scene);
        List.zip(uses, plan#shadowPlans) |> List.map(pair -> passOf(ctx, scene, right, pair))

    def passOf(ctx: Render3d.SceneList.Context, scene: Scene3d.Scene3dCmd, right: Vec3.Vec3, pair: (ShadowMapUse, ShadowPlan[MeshBatch])): ShadowPass \ IO =
        let (m, sp) = pair;
        match sp#light {
            case ShadowLight.Sun(_)   =>
                let boards = Scene3d.shadowCastingBillboardsOf(sp#caster#frustum, scene) |> List.map(f -> (f, None));
                { map = m, list = Render3d.SceneList.buildShadowList(ctx, sp#plain, sp#skinned, boards), billboardRight = right, rightPerBillboard = false }
            case ShadowLight.Spot(_)  =>
                { map = m, list = Render3d.SceneList.buildShadowList(ctx, sp#plain, sp#skinned, Nil), billboardRight = right, rightPerBillboard = false }
            case ShadowLight.Point(p) =>
                let boards = Scene3d.PointShadows.castingBillboardsOf(scene, p#light) |> List.filter(fr -> isBoardInside(sp#caster#frustum, fst(fr)))
                    |> List.map(fr -> (fst(fr), Some(snd(fr))));
                { map = m, list = Render3d.SceneList.buildShadowList(ctx, sp#plain, sp#skinned, boards), billboardRight = right, rightPerBillboard = true }
        }

    /// 影の地図に描く板 f（大きさは倍率を掛けた後）が視錐台 frustum に掛かるか（外接球で見る。Scene3d.isBillboardOutsideFrustum と同じ半径）。
    def isBoardInside(frustum: Frustum.Frustum, f: Scene3d.BillboardFields): Bool =
        let reach = (a: Float64) -> Float64.max(Float64.abs(a), Float64.abs(1.0 - a));
        let rx = f#size#x * reach(f#anchor#x);
        let ry = f#size#y * reach(f#anchor#y);
        Frustum.intersectsSphere(frustum, f#position, Num.sqrt(rx * rx + ry * ry))

    /// 動かない物だけを描いた深度の控え（Render3d.WebGpuShadowCache・Render3d.GlShadowCache）の鍵: 控えの一辺 size・光の行列 pass#map#view・
    /// 持ち越した集まりの識別 carriedKey（作り直すと替わる）が同じなら、控えの中身は同じ。tint は影に効かないので入れない。
    pub def cacheKeyOf(size: Int32, pass: ShadowPass, carriedKey: String): String \ IO =
        let cells = Render3d.matrixArray(pass#map#view) |> Array.toList |> List.map(Float32.toString) |> String.intercalate(",");
        "${Int32.toString(size)}|${cells}|${carriedKey}"

    /// 控えを描き直したコマが続いた数 streak を進め（redrawn が偽なら 0 に戻す）、cacheMissHintFrames() に届いたら warned を立てて 1 回だけ知らせる（GL と WebGPU の控えがコマの終わりに呼ぶ）。
    // WhyNot: 1 回描き直しただけで知らせない — 歩いて太陽の範囲の格子を越えた・灯りが入れ替わったコマは描き直すのが正しい。
    pub def noteCacheMisses(streak: Ref[Int32, Static], warned: Ref[Bool, Static], redrawn: Bool): Unit \ IO =
        let n = if (redrawn) Ref.get(streak) + 1 else 0;
        Ref.put(n, streak);
        if (n < cacheMissHintFrames() or Ref.get(warned)) ()
        else {
            Ref.put(true, warned);
            Log.warn("scene3d: 影の地図の staticGroup の控えを ${Int32.toString(n)} コマ続けて描き直している（@shadow-cache-miss-hint）— 太陽の向きや点光源の位置を毎コマ変えると"
                + "影の地図を持ち越せない。日の動きは数秒おきに段で動かす（engine の docs/scene3d.md の「動かない物をまとめる（staticGroup）」）")
        }

    /// noteCacheMisses が知らせるまでに続くコマの数（60 fps で約 2 秒）。
    pub def cacheMissHintFrames(): Int32 = 120

    /// 控えの一辺（atlas の面は面の一辺・ほかは地図の一辺）。
    pub def cacheSizeOf(pass: ShadowPass): Int32 = match pass#map#tile {
        case Some(t) => t#size
        case None    => fst(extentOf(pass#map#key))
    }

    /// 鍵 key の描き先を（無ければ allocator で作って）今の世代 gen で使ったと控える。作ったら真。
    pub def ensure(table: Table, allocator: Allocator, gen: Int64, key: Key): Bool \ IO =
        let held = Ref.get(table#lastUsed);
        let made = not Map.memberOf(key, held);
        if (made) allocator#create(key) else ();
        Ref.put(Map.insert(key, gen, held), table#lastUsed);
        made

    /// Render3d.idleTargetFrames() の数の画面のコマ使わなかった描き先を allocator で捨て、捨てた数を返す（画面のコマの終わりに 1 回）。
    pub def sweep(table: Table, allocator: Allocator, gen: Int64): Int32 \ IO =
        let held = Ref.get(table#lastUsed);
        let idle = Map.filter(lastUsed -> gen - lastUsed > Render3d.idleTargetFrames(), held);
        if (Map.isEmpty(idle)) 0
        else {
            Map.forEach((key, _) -> allocator#destroy(key), idle);
            Ref.put(Map.difference(held, idle), table#lastUsed);
            Map.size(idle)
        }

    /// 作ってある描き先を全部 allocator で捨てる。
    pub def release(table: Table, allocator: Allocator): Unit \ IO =
        Map.forEach((key, _) -> allocator#destroy(key), Ref.get(table#lastUsed));
        Ref.put(Map.empty(), table#lastUsed)
}
