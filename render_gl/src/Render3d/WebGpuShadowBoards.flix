// Render3d.WebGpuShadowBoards — 太陽の影の地図の控え（Render3d.WebGpuShadowCache）に入れる「動かない板」を、前のコマからの中身の変わらなさで見分ける所（WebGPU だけ）。
// castShadows のビルボードは staticGroup の外なので、毎コマ太陽の地図へ動く物として描いていた。中身（絵・貼る範囲・位置・大きさ・anchor・光の当て方）が
// promoteFramesOf コマ続けて同じ板を動かない板とし、控えを描き直す時とずらして出てきた帯を描く時だけ描く（毎コマの地図の pass からは外す）。
// 控えへは render bundle（光の目の group 0 ごと）で描く。帯は 1 コマに 1〜4 つあり、板の行を 1 つずつ積むと地図の pass で減らした draw より増える。
// 動かない板の集まりは鍵（keyOf の字）にして、控え（Entry#boards）と比べる。集まりが替われば控えを全部描き直す（消えた板の影を残さない）。
// 見分けるのは場面ごと（idOf = 持ち越した集まりの識別と、描き先の鍵と、コマの中の場面の番号）。持ち越した集まりの無い場面は控えが無いので見分けない。
// WhyNot: 持ち越した集まりの識別だけで見分けの控えを引かない — 同じ staticGroup を板の並びの違う 2 つの場面が 1 コマに描くと、並びの番号で比べる控えを
//   取り合い、片方の場面の板が影から消えるか、もう片方にしか無い板の影が出る。場面の板の並びの指紋（数・頭の数枚の鍵）でも分けない — 歩く人や
//   出入りする板で指紋が毎コマ替わり、数え直しになる。描き先と場面の番号はコマをまたいで替わらない。
// 試しの旗 FLIX_GE_SHADOW_BOARDS=off（か System の property fge.shadowBoardsOff=1）・FLIX_GE_SHADOW_CACHE=off なら見分けず、前のとおり毎コマ全部の板を描く。
// WhyNot: ゲームに「動かない板」の印を付けさせない（pub の API を足さない） — 中身が同じかは描き手が安く確かめられ、hd2d-starter の木・街灯・町の人は
//   毎コマ同じ値で渡される。印は付け忘れ・付け違い（動く板に付けると影が止まる）を生む。
// WhyNot: 参照が同じかで見分けない — 場面を毎コマ組むゲーム（hd2d-starter の小物の板）は同じ中身の板を毎コマ作り直す。中身の hash は 1 枚に float 十数個。
// WhyNot: 続けて同じだったコマ数を中身の鍵の Map で数えない — 1 コマ 135 枚の Map を毎コマ作り直すと、見分けが地図の行を作る仕事より重くなった（JVM で 0.25 ms）。
//   場面の板の並びの番号ごとに前のコマの鍵と比べ、集まりが替わりうるコマ（入れた板の所の鍵が替わった・入れる数に届いた板がある）だけ鍵の Set で数え直す。
// WhyNot: 前のコマと同じになった板をすぐ動かない板にしない — コマ送りの絵（hd2d-starter の小物は 1 コマ 0.5〜1.2 秒）は数十コマ同じ値が続き、
//   入れてすぐ外すと外すたびに 4096 の控えを全部描き直す。120 コマ（2 秒）続いた板だけを入れ、さらに次の 2 つで入れ直しを防ぐ:
//   ・並びの同じ番号の板の中身が、同じ絵・同じ位置のまま（貼る範囲などだけ）替わることが volatileFrames の間に 2 回あったら（コマ送り）、
//     その絵と位置の所（spot）の板は、最後に替わってから volatileFrames の間入れない（volatile）。
//     WhyNot: 絵全体を volatile にしない — 絵を 1 枚の atlas にまとめたゲームでは、1 枚のコマ送りでどの板も入れられなくなる。
//     WhyNot: 1 回替わっただけで volatile にしない・ずっと volatile にしない — 並べ替えや場面の切り替えの 1 コマで、動かない板を二度と入れなくなる。
//   ・入れた板が消えた・替わった回数が増えるほど、入れるまでのコマ数を延ばす（上限 32 倍）。
// WhyNot: 太陽の地図の視錐台の中の板だけを見分けない — 歩くと板が出入りして集まりが毎コマ替わる。場面の castShadows の板を全部見て、控えには全部を描く
//   （外の板は光の clip の外で捨てられる）。毎コマの地図へ描くのは視錐台の中の動く板だけ。
mod Render3d.WebGpuShadowBoards {
    import fge.webgpu.BindGroup
    import fge.webgpu.Buffer
    import fge.webgpu.RenderBundle
    import fge.webgpu.RenderCommands
    import fge.webgpu.RenderPass
    import fge.webgpu.TextureFormat
    import fge.webgpu.WebGpu
    import java.lang.Double
    import java.lang.Object
    import java.util.Objects
    use ContentHash.{finalize, fnv1aStep}
    use Render3d.SceneList.{SceneList, firstBillboardRowOf, rowCountOf, textureIdAt}
    use Render3d.ShadowMaps.{ShadowPass}

    /// 状態。gpu と depth = bundle を積む device と深度の形式・trackers = 場面（idOf）→ 見分けの控え・
    /// retired = コマを締めた後に手放す物・invalidations = 動かない板の集まりが替わった回数（診断）。
    pub type alias Boards = {
        gpu = WebGpu, depth = TextureFormat, trackers = Ref[Map[String, Tracker], Global], retired = Ref[List[Unit -> Unit \ IO], Global],
        invalidations = Array[Int32, Global]
    }

    /// 場面 1 つの見分けの控え（前のコマの、場面の castShadows の板の並びの番号ごとの値）。keys = 中身の鍵（0 = 見分けない板）・ages = 続けて同じだったコマ数・
    /// spots = 絵と位置の鍵（spotOf）・inHeld = 動かない板の集まりに入っているか・held = 今の動かない板の集まり・seen = 最後に数えたコマの世代・
    /// right = 最後に数えた時の板の横の向き（替われば数え直す）・demotions = 動かない板が消えた・替わった回数（入れるまでのコマ数を延ばす）・
    /// flips = 所（spot）→ (同じ所で中身が替わった回数, 最後に替わったコマの世代)（isVolatile）。
    pub type alias Tracker = {
        keys = Ref[Array[Int64, Global], Global], ages = Ref[Array[Int32, Global], Global], spots = Ref[Array[Int64, Global], Global],
        inHeld = Ref[Array[Bool, Global], Global], held = Ref[Option[Held], Global], seen = Array[Int64, Global],
        right = Ref[Option[(Float64, Float64, Float64)], Global], demotions = Array[Int32, Global], flips = Ref[Map[Int64, (Int32, Int64)], Global]
    }

    /// 動かない板の集まり。key = 集まりの鍵の字（控えと比べる）・keys = 板の中身の鍵・list = 板の影の行（Render3d.SceneList.buildShadowList）・
    /// values = list#values を送った buffer（作り直すまで替えない）・bundles = 積んだ bundle（鍵 = 呼ぶ側の bundle の鍵の字）。
    pub type alias Held = { key = String, keys = Set[Int64], list = SceneList, values = Buffer, bundles = Ref[Map[String, Bundle], Global] }

    /// 積んだ bundle 1 つ。group = 積んだ時の光の目の group 0・pipeline = 積んだ時の板の影の pipeline・textures = 積んだ時の行ごとの絵の group（どれも参照で比べる）。
    pub type alias Bundle = { bundle = RenderBundle, group = BindGroup, pipeline = Object, textures = List[Option[BindGroup]] }

    /// 1 回の見分けに要る物。textureOf = 板の絵の名前 → 全体の登録の絵・hasGroup = 登録の絵の番号の group があるか・
    /// place = 板の値を buffer へ送る関数・context = 板の影の行を作る材料・gen = コマの世代。
    pub type alias Inputs = {
        textureOf = String -> Option[Scene3dRenderer.RegisteredTexture] \ IO, hasGroup = Int32 -> Bool \ IO,
        place = Array[Float32, Global] -> Buffer \ IO, context = Render3d.SceneList.Context, gen = Int64
    }

    /// 場面の castShadows の板 1 枚（来た順）。board = 場面の板・cast = 影の板（Scene3d.Backend.shadowCasterFieldsOf）・key = 中身の鍵（0 = 見分けない）・
    /// spot = 絵と位置の鍵（0 = 見分けない）。
    type alias Candidate = { board = Scene3d.Billboard3d, cast = Scene3d.BillboardFields, key = Int64, spot = Int64 }

    pub def fresh(gpu: WebGpu, depth: TextureFormat): Boards \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { gpu = gpu, depth = depth, trackers = Ref.fresh(Global, Map.empty()), retired = Ref.fresh(Global, Nil), invalidations = Array#{0} @ Global }
    }

    /// 動かない板にするまで続けて同じであるコマ数（demotions 回外した後）。base コマ（既定 120 = 60fps で 2 秒）から外すたびに倍・上限 32 倍。
    pub def promoteFramesOf(base: Int32, demotions: Int32): Int32 = Int32.leftShift(base, Int32.min(5, Int32.max(0, demotions)))

    /// この数のコマ見分けなかった場面の控えは手放す（Render3d.WebGpuStatic の idleFrames と同じ）。
    def idleFrames(): Int64 = 128i64

    /// 同じ所の中身が 2 回替わったら volatile にする間と、volatile のままにする間（最後に替わってから）。コマ送りの小物（1 コマ 0.5〜1.2 秒）の 4 倍ほど。
    def volatileFrames(): Int64 = 300i64

    /// 場面を見分ける識別: 持ち越した集まりの識別 carried と、描き先の鍵とコマの中の場面の番号 slot。見分けない場面（集まりが無い・試しの旗で切った）は空の字
    /// （試しの旗で切った場面は、前のコマまでに見分けた板があっても控えに入れない。太陽の地図の行が全部の板を持つ）。
    pub def idOf(carried: String, slot: (Int32, Int32)): String \ IO =
        let (dest, index) = slot;
        if (carried == "" or Render3d.GpuSpans.isShadowBoardsOff() or Render3d.ShadowMaps.isShadowCacheOff()) ""
        else "${carried}@${Int32.toString(dest)}:${Int32.toString(index)}"

    /// 所 spot が volatile か（gen = 今のコマの世代）: 最後に替わってから volatileFrames の間で、volatileFrames の間に 2 回以上替わった。
    def isVolatile(flips: Map[Int64, (Int32, Int64)], spot: Int64, gen: Int64): Bool = match Map.get(spot, flips) {
        case Some((n, last)) => n >= 2 and gen - last <= volatileFrames()
        case None            => false
    }

    /// 所 spot で中身が替わったと控える（前に替わってから volatileFrames より空いていれば 1 回目から数え直す）。
    def flipped(flips: Map[Int64, (Int32, Int64)], spot: Int64, gen: Int64): Map[Int64, (Int32, Int64)] = match Map.get(spot, flips) {
        case Some((n, last)) if gen - last <= volatileFrames() => Map.insert(spot, (n + 1, gen), flips)
        case _                                                 => Map.insert(spot, (1, gen), flips)
    }

    /// 場面 scene（識別 id = idOf）の太陽の地図へ毎コマ描く板（Render3d.ShadowMaps.buildPassesWith の sunBoards）: castShadows の板のうち、視錐台 frustum の中で、
    /// 動かない板の集まりに入っていない物（来た順・大きさは Scene3d.Backend.shadowCasterFieldsOf）。コマに 1 回、続けて同じだったコマ数を数え、集まりを決め直す。
    /// right = 板の横の向き（影の地図の板は太陽へ向けて立てるので、向きが替われば影の形が替わる）。
    pub def sunBoardsOf(b: Boards, id: String, inputs: Inputs, frustum: Frustum.Frustum, scene: Scene3d.Scene3dCmd, right: Vec3.Vec3): List[Scene3d.BillboardFields] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let found = scene#billboards |> List.filterMap(board -> {
            let f = Scene3d.billboardFieldsOf(board);
            if (f#castShadows and Scene3d.Internal.Instances.hasShadowCasterSize(f)) {
                let cast = Scene3d.Backend.shadowCasterFieldsOf(f);
                let (key, spot) = contentKeyOf(inputs, cast);
                Some({ board = board, cast = cast, key = key, spot = spot })
            } else None
        }) |> List.toArray(Global);
        let t = trackerOf(b, id);
        if (Array.get(0, t#seen) == inputs#gen) () else advance(b, t, inputs, found, (right#x, right#y, right#z));
        let inHeld = Ref.get(t#inHeld);
        // 同じコマに 2 回目（同じ場面を別の目で描く）で板の並びが違えば、集まりの鍵の Set で引く。
        let heldAt = if (Array.length(inHeld) == Array.length(found)) (i: Int32) -> Array.get(i, inHeld)
                     else { let keys = Ref.get(t#held) |> Option.map(h -> h#keys) |> Option.getWithDefault(Set.empty()); (i: Int32) -> Set.memberOf(Array.get(i, found)#key, keys) };
        found |> Array.toList |> List.mapWithIndex((i, c) -> (i, c)) |> List.filterMap(match (i, c) ->
            if (heldAt(i) or Scene3d.isBillboardOutsideFrustum(frustum, c#board)) None else Some(c#cast))
    }

    /// 場面 id の見分けの控え（無ければ作る）。
    def trackerOf(b: Boards, id: String): Tracker \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match Map.get(id, Ref.get(b#trackers)) {
        case Some(t) => t
        case None    =>
            let made = { keys = Ref.fresh(Global, Array.empty(Global, 0)), ages = Ref.fresh(Global, Array.empty(Global, 0)), spots = Ref.fresh(Global, Array.empty(Global, 0)),
                         inHeld = Ref.fresh(Global, Array.empty(Global, 0)), held = Ref.fresh(Global, None), seen = Array#{-1i64} @ Global,
                         right = Ref.fresh(Global, None), demotions = Array#{0} @ Global, flips = Ref.fresh(Global, Map.empty()) };
            Ref.put(Map.insert(id, made, Ref.get(b#trackers)), b#trackers);
            made
    }
    }

    /// コマに 1 回: 並びの番号ごとに前のコマの鍵と比べて続けて同じだったコマ数を進め、同じ所（絵と位置）のまま中身が替わったと flips に控える。
    /// 入れた板の所がどれも前と同じで、入れる数に届いた板も無ければ、集まりはそのまま（Set を作らない）。ほかは reselect で決め直す。
    /// 板の横の向きが替わったら前のコマの値を捨てて数え直す（集まりは空になる）。
    def advance(b: Boards, t: Tracker, inputs: Inputs, found: Array[Candidate, Global], right: (Float64, Float64, Float64)): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.put(inputs#gen, 0, t#seen);
        let turned = Ref.get(t#right) != Some(right);
        Ref.put(Some(right), t#right);
        let n = Array.length(found);
        let (wasKeys, wasAges, wasSpots, wasIn) =
            if (turned) (Array.empty(Global, 0), Array.empty(Global, 0), Array.empty(Global, 0), Array.empty(Global, 0))
            else (Ref.get(t#keys), Ref.get(t#ages), Ref.get(t#spots), Ref.get(t#inHeld));
        let was = Array.length(wasKeys);
        let keys = Array.repeat(Global, n, 0i64);
        let ages = Array.repeat(Global, n, 0);
        let spots = Array.repeat(Global, n, 0i64);
        let inHeld = Array.repeat(Global, n, false);
        // [入れた板の所で前と同じだった数, 入れる数に届いた板があるか（1）]
        let tally = Array#{0, 0} @ Global;
        let threshold = promoteFramesOf(Render3d.GpuSpans.shadowBoardsFrames(), Array.get(0, t#demotions));
        let walk = { found = found, n = n, was = was, wasKeys = wasKeys, wasAges = wasAges, wasSpots = wasSpots, wasIn = wasIn,
                     keys = keys, ages = ages, spots = spots, inHeld = inHeld, tally = tally, threshold = threshold,
                     flips = Ref.get(t#flips), gen = inputs#gen, tracker = t };
        advanceFrom(0, walk);
        Ref.put(keys, t#keys);
        Ref.put(ages, t#ages);
        Ref.put(spots, t#spots);
        Ref.put(inHeld, t#inHeld);
        let heldBefore = Array.count(x -> x, wasIn);
        if (not turned and Array.get(0, tally) == heldBefore and Array.get(1, tally) == 0 and was == n) ()
        else reselect(b, t, inputs, found, turned, threshold, right)
    }

    /// advance の 1 枚ずつ（番号 i から後ろ）。鍵と所を写し、続けて同じだったコマ数を進め、tally を数え、同じ所のまま中身が替わったと flips に控える。
    /// flips = 数え始めの flips（入れる数に届いたかはこれで見る）・gen = 今のコマの世代。
    /// WhyNot: Array.forEachWithIndex のラムダにしない — 外の let がラムダの中へ書き写される（lint-hoist）。値は walk で渡す。
    def advanceFrom(i: Int32, walk: { found = Array[Candidate, Global], n = Int32, was = Int32, wasKeys = Array[Int64, Global], wasAges = Array[Int32, Global],
                                      wasSpots = Array[Int64, Global], wasIn = Array[Bool, Global], keys = Array[Int64, Global], ages = Array[Int32, Global],
                                      spots = Array[Int64, Global], inHeld = Array[Bool, Global], tally = Array[Int32, Global], threshold = Int32,
                                      flips = Map[Int64, (Int32, Int64)], gen = Int64, tracker = Tracker }): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (i >= walk#n) ()
        else {
            let c = Array.get(i, walk#found);
            let k = c#key;
            Array.put(k, i, walk#keys);
            Array.put(c#spot, i, walk#spots);
            let same = i < walk#was and Array.get(i, walk#wasKeys) == k;
            if (k == 0i64) ()
            else {
                let age = if (same) Array.get(i, walk#wasAges) + 1 else 1;
                Array.put(age, i, walk#ages);
                if (same and Array.get(i, walk#wasIn)) { Array.put(true, i, walk#inHeld); Array.put(Array.get(0, walk#tally) + 1, 0, walk#tally) }
                else if (age >= walk#threshold and not isVolatile(walk#flips, c#spot, walk#gen)) Array.put(1, 1, walk#tally)
                else ();
                // 板の数が替わったコマは比べない（板が足された・消えた所から後ろは別の板どうしを比べる）。
                if (not same and walk#was == walk#n and Array.get(i, walk#wasKeys) != 0i64 and Array.get(i, walk#wasSpots) == c#spot)
                    Ref.put(flipped(Ref.get(walk#tracker#flips), c#spot, walk#gen), walk#tracker#flips)
                else ()
            };
            advanceFrom(i + 1, walk)
        }
    }

    /// 動かない板の集まりを決め直す:前の集まりに入っていて今も居る板と、入れる数に届いた（絵が volatile でない）板。替われば行と buffer を作り直す。
    /// 入っていた板が消えた・替わったら demotions を増やす。inHeld は今の集まりで引き直す。
    def reselect(b: Boards, t: Tracker, inputs: Inputs, found: Array[Candidate, Global], turned: Bool, threshold: Int32, right: (Float64, Float64, Float64)): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let was = Ref.get(t#held) |> Option.map(h -> h#keys) |> Option.getWithDefault(Set.empty());
        let kept = if (turned) Set.empty() else was;
        let present = found |> Array.foldLeft((acc, c) -> if (c#key == 0i64) acc else Set.insert(c#key, acc), Set.empty());
        let ages = Ref.get(t#ages);
        let gen = inputs#gen;
        // 替わってから volatileFrames より経った所は数え直す（並べ替えなどの 1 回きりの替わりを残さない）。
        let flips = Ref.get(t#flips) |> Map.filter(match (_, last) -> gen - last <= volatileFrames());
        Ref.put(flips, t#flips);
        let now = found |> Array.toList |> List.mapWithIndex((i, c) -> (i, c)) |> List.foldLeft((acc, ic) -> {
            let (i, c) = ic;
            if (c#key != 0i64 and (Set.memberOf(c#key, kept) or (Array.get(i, ages) >= threshold and not isVolatile(flips, c#spot, gen)))) Set.insert(c#key, acc) else acc
        }, Set.empty());
        if (not Set.isEmpty(was) and not Set.isSubsetOf(was, present) or turned and not Set.isEmpty(was))
            Array.put(Array.get(0, t#demotions) + 1, 0, t#demotions)
        else ();
        Ref.put(found |> Array.map(Global, c -> Set.memberOf(c#key, now)), t#inHeld);
        if (now == was) () else {
            Array.put(Array.get(0, b#invalidations) + 1, 0, b#invalidations);
            Ref.get(t#held) |> Option.forEach(retireHeld(b));
            Ref.put(if (Set.isEmpty(now)) None else Some(heldOf(inputs, found, now, right)), t#held)
        }
    }

    /// 板の中身の鍵 keys の集まりを、行と buffer にする（同じ鍵の板が 2 枚あれば 1 枚だけ描く。深度は同じ）。鍵の字は板の中身の鍵と板の横の向きを畳んだ物。
    def heldOf(inputs: Inputs, found: Array[Candidate, Global], keys: Set[Int64], right: (Float64, Float64, Float64)): Held \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let picked = found |> Array.foldLeft((acc, c) -> if (Set.memberOf(c#key, keys) and not Map.memberOf(c#key, acc)) Map.insert(c#key, c#cast, acc) else acc, Map.empty());
        let list = Render3d.SceneList.buildShadowList(inputs#context, Nil, Nil, picked |> Map.valuesOf |> List.map(f -> (f, None)));
        let (rx, ry, rz) = right;
        let folded = keys |> Set.foldLeft(fnv1aStep, fnv1aStep(fnv1aStep(fnv1aStep(seed(), bits(rx)), bits(ry)), bits(rz)));
        { key = "|bb:${Int64.toString(finalize(folded))}:${Int32.toString(Set.size(keys))}", keys = keys, list = list, values = inputs#place(list#values),
          bundles = Ref.fresh(Global, Map.empty()) }
    }

    /// 板 f（影の板）の中身の鍵と、所（絵の番号と位置）の鍵（どちらも 0 は使わない）。絵が見つからない・レンダーターゲットの絵（中身が毎コマ替わる）・
    /// 絵の group がまだ無い板は (0, 0)（いつも動く板として毎コマ描く）。中身の鍵に入れる物: 絵の番号と版と大きさ（貼る範囲の uv の元）・貼る範囲・位置・大きさ・
    /// anchor・光の当て方（lit と receiveShadows・値の欄 3 と 15）。
    // WhyNot: tint を入れない — 影の地図へ描く時は読まない（太陽の地図の板の値の欄 12〜14 は tint・点光源の面だけが横の向きを入れる）。
    def contentKeyOf(inputs: Inputs, f: Scene3d.BillboardFields): (Int64, Int64) \ IO =
        match (inputs#textureOf)(f#texture) {
            case Some(rt) if rt#renderTarget => (0i64, 0i64)
            case Some(rt) => if (not inputs#hasGroup(rt#texId)) (0i64, 0i64) else {
                let s = finalize(fnv1aStep(fnv1aStep(fnv1aStep(fnv1aStep(seed(), Int32.toInt64(rt#texId)), bits(f#position#x)), bits(f#position#y)), bits(f#position#z)));
                let r = f#sourceRect;
                let h0 = fnv1aStep(fnv1aStep(fnv1aStep(seed(), Int32.toInt64(rt#texId)), Int32.toInt64(Hash.hash(rt#version))), bits(rt#width));
                let h1 = fnv1aStep(fnv1aStep(fnv1aStep(fnv1aStep(h0, bits(rt#height)), bits(r#position#x)), bits(r#position#y)), bits(r#size#x));
                let h2 = fnv1aStep(fnv1aStep(fnv1aStep(fnv1aStep(h1, bits(r#size#y)), bits(f#position#x)), bits(f#position#y)), bits(f#position#z));
                let h3 = fnv1aStep(fnv1aStep(fnv1aStep(fnv1aStep(h2, bits(f#size#x)), bits(f#size#y)), bits(f#anchor#x)), bits(f#anchor#y));
                let k = finalize(fnv1aStep(h3, (if (f#lit) 1i64 else 0i64) + (if (f#receiveShadows) 2i64 else 0i64)));
                (if (k == 0i64) 1i64 else k, if (s == 0i64) 1i64 else s)
            }
            case None => (0i64, 0i64)
        }

    /// 場面 id の動かない板の集まりの鍵（集まりが無ければ空の字。Render3d.WebGpuShadows.ShadowDraw#boardsKey）。
    pub def keyOf(b: Boards, id: String): String \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Map.get(id, Ref.get(b#trackers)) |> Option.flatMap(t -> Ref.get(t#held)) |> Option.map(h -> h#key) |> Option.getWithDefault("")
    }

    /// 場面 id の動かない板を、太陽の地図の pass（の控え）rp へ光の目の group 0 group で描く（pass が太陽の地図でなければ何もしない）。
    /// bundle は鍵 key ごとに積み、group 0・板の影の pipeline（pipelineOf）・行の絵の group（groupOf）が積んだ時と違えば積み直す。
    /// drawRow(積み先, 行, 行, 値の buffer) = 板の影の行 1 つを積む関数（Render3d.WebGpuRenderer.Internal.Encode.drawShadowBillboardRowFrom）。
    pub def drawHeld(b: Boards, id: String, groupOf: Int32 -> Option[BindGroup] \ IO, pipelineOf: Unit -> Object \ IO,
                     drawRow: (RenderCommands, SceneList, Int32, Buffer) -> Bool \ IO,
                     pass: ShadowPass, rp: RenderPass, group: BindGroup, key: String): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let held = Map.get(id, Ref.get(b#trackers)) |> Option.flatMap(t -> Ref.get(t#held));
        match (pass#map#tile, pass#map#sampling, held) {
            case (None, Render3d.ShadowMaps.ShadowSampling.Sun(_), Some(h)) =>
                let rows = List.range(firstBillboardRowOf(h#list), rowCountOf(h#list));
                let textures = rows |> List.map(row -> groupOf(textureIdAt(h#list, row)));
                let pipeline = pipelineOf();
                let recorded = Map.get(key, Ref.get(h#bundles));
                let current = match recorded {
                    case Some(made) => isCurrent(made, group, pipeline, textures)
                    case None       => false
                };
                let bundle = match recorded {
                    case Some(made) if current => made#bundle
                    case found =>
                        found |> Option.forEach(old -> Ref.put((() -> old#bundle.release()) :: Ref.get(b#retired), b#retired));
                        let encoder = b#gpu.createRenderBundleEncoder("fge scene3d shadow boards", unchecked_cast(null as TextureFormat), b#depth, 1);
                        encoder.setBindGroup(0, group);
                        rows |> List.forEach(row -> discard drawRow(checked_cast(encoder), h#list, row, h#values));
                        let made = encoder.finish();
                        Ref.put(Map.insert(key, { bundle = made, group = group, pipeline = pipeline, textures = textures }, Ref.get(h#bundles)), h#bundles);
                        made
                };
                rp.executeBundle(bundle)
            case _ => ()
        }
    }

    /// made が group 0 group・pipeline pipeline・行の絵の group textures で積んだ bundle か（参照で比べる）。
    def isCurrent(made: Bundle, group: BindGroup, pipeline: Object, textures: List[Option[BindGroup]]): Bool \ IO =
        let same = (x: Object, y: Object) -> Objects.equals(x, y);
        same(checked_cast(made#group), checked_cast(group)) and same(made#pipeline, pipeline) and List.length(made#textures) == List.length(textures)
            and List.forAll(match (x, y) -> match (x, y) {
                case (Some(p), Some(q)) => same(checked_cast(p), checked_cast(q))
                case (None, None)       => true
                case _                  => false
            }, List.zip(made#textures, textures))

    /// 集まり h の buffer と bundle を、コマを締めた後に手放す物に回す（同じコマの pass がまだ読んでいる）。
    def retireHeld(b: Boards, h: Held): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let bundles = Ref.get(h#bundles) |> Map.valuesOf;
        Ref.put((() -> { h#values.destroy(); bundles |> List.forEach(x -> x#bundle.release()) }) :: Ref.get(b#retired), b#retired)
    }

    /// 画面のコマを submit した後に 1 回: 前に作り直した物を手放し、しばらく見分けなかった場面の控えを手放す物に回す。
    pub def endFrame(b: Boards, gen: Int64): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(b#retired) |> List.forEach(f -> f());
        Ref.put(Nil, b#retired);
        let all = Ref.get(b#trackers);
        let idle = all |> Map.filter(t -> gen - Array.get(0, t#seen) > idleFrames());
        if (Map.isEmpty(idle)) ()
        else {
            idle |> Map.forEach((_, t) -> Ref.get(t#held) |> Option.forEach(retireHeld(b)));
            Ref.put(Map.difference(all, idle), b#trackers)
        }
    }

    /// 全部を手放す（描き手を手放す時。encoder は submit 済み）。
    pub def release(b: Boards): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(b#trackers) |> Map.forEach((_, t) -> Ref.get(t#held) |> Option.forEach(retireHeld(b)));
        Ref.put(Map.empty(), b#trackers);
        Ref.get(b#retired) |> List.forEach(f -> f());
        Ref.put(Nil, b#retired)
    }

    def bits(x: Float64): Int64 = Double.doubleToLongBits(x + 0.0)

    def seed(): Int64 = -3750763034362895579i64


}
