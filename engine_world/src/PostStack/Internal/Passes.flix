// PostStack.Internal.Passes — PostStack の欄を Render.PassPlan と画面へ置く面に展開する（純粋）。
// ゲームからは呼ばない（PostStack の中身。入口は PostStack.build）。
//
// Pass の並び（無い効果の Pass は作らない）:
//   ps_depth_far（SSAO がある時だけ・R32Float・目からの距離 / 遠い隅までの距離。場面の色より先）→ ps_scene（View の絵・窓の画素・HDR）→ 自分の BeforeBloom → ps_depth（奥行きの絵・半分。霧があれば窓の画素）→ ps_fogdepth（DepthBand と霧の時だけ）→ ps_fog（霧を掛けた場面）→ ps_distort（歪めた場面）→ ps_soft（ぼかした場面・半分）
//   → ps_bright（明るい所を 13 点で縮める）→ ps_bloom_down1〜N（13 点で半分ずつ縮める）→ ps_bloom_up(N-1)〜0（テントで広げて 1 段上と混ぜる）→ ps_post（本編の面・窓の画素の Rgba8）→ 自分の AfterViewTransform。
// 画面へ置くのは、FXAA があれば最後の Pass をならした面・無ければ本編の面（ps_post を作らない）か最後の Pass の写し。
pub mod PostStack.Internal.Passes {

    use PostStack.{Fields, Issue, Bloom, BloomSource, Vignette, ColorGrade, ViewTransform, DepthOfField, Quality, Msaa, CustomAt, CustomPass, Read, DebugView, Distortion, DistortionMask}
    use ShaderDoc.{Axis, BinOp, Field, Shade, Out, TexChan, UnOp}
    use PostStack.Internal.Waves
    import java.lang.{Object => JObject}
    import java.lang.ref.WeakReference
    use PostStack.Internal.Waves.Wave

    def depthPass(): String = PostStack.depthName()
    def softPass(): String = "ps_soft"
    def brightPass(): String = "ps_bright"
    def bloomDownPass(level: Int32): String = "ps_bloom_down${Int32.toString(level)}"
    def bloomUpPass(level: Int32): String = "ps_bloom_up${Int32.toString(level)}"
    def bloomPass(): String = bloomUpPass(0)
    def linearPass(): String = "ps_linear"
    def distortPass(): String = "ps_distort"
    def fogPass(): String = "ps_fog"
    def fogDepthPass(): String = "ps_fogdepth"

    /// 画面の上の技（SSAO）の奥行きの Pass（R32Float。霧と奥行きのぼかしもこの 1 枚を読む）。
    pub def farDepthPass(): String = "ps_depth_far"

    /// 読む点の数と縮み（Quality から）。basis = 縮んだ Pass の倍率の基準。
    type alias Tuning = { bloomScale = Float64, blurTaps = Int32, basis = RenderTarget.Basis }

    /// Fixed は縮みを design の解像度に対して取る（今までのゲームの手書きの Pass と同じ大きさ）。ほかは窓の画素に対して。
    def tuningOf(q: Quality): Tuning = match q {
        case Quality.Low      => { bloomScale = 0.25, blurTaps = 8, basis = RenderTarget.Basis.Window }
        case Quality.High     => { bloomScale = 0.5, blurTaps = 16, basis = RenderTarget.Basis.Window }
        case Quality.Fixed(t) => { bloomScale = t#bloomScale, blurTaps = t#blurTaps, basis = RenderTarget.Basis.Design }
        case _                => { bloomScale = 0.5, blurTaps = 12, basis = RenderTarget.Basis.Window }
    }

    /// 奥行きのぼかしの、場面から作る奥行きの絵（ps_depth_far を読む時は None）と、本編の面が ps_depth として読む奥行きの値・離れ具合（0 = くっきり・1 = ぼかし切る）。
    type alias Focus = { depthItem = Option[Render.PlacedItem], depth = Field, amount = Field, blur = Float64, params = Map[String, Float64], source = DepthSource }

    /// 目からの距離の奥行きの絵の読み方。name = Pass の名前・range = 値に掛けて場面の長さへ戻す数・linear = Linear で読むか（R32Float は最も近い画素）。
    type alias DepthSource = { name = String, range = Float64, linear = Bool }

    def depthField(d: DepthSource): Field =
        let t = Field.Tex({ name = d#name, chan = TexChan.R });
        if (d#linear) linear(t) else t

    /// ぼかした場面の半径（Physical の F 値から出すぼけは、この半径を 1 とした割合で混ぜる）。
    def physicalBlur(): Float64 = 0.012

    /// センサーの高さ（mm・Blender の Camera の既定の 24 mm を縦に合わせた物）。
    def sensorHeightMm(): Float64 = 24.0

    // ── 組む ──

    type alias Entry = (Render.Pass, RenderTarget.Descriptor)

    def entryOf(name: String, clear: RenderTarget.LoadOp, items: List[Render.PlacedItem], target: RenderTarget.Descriptor): Entry =
        ({ name = name, clear = clear, items = items }, target)

    def clearBlack(): RenderTarget.LoadOp = RenderTarget.LoadOp.Clear(Color.rgb(0.0, 0.0, 0.0))

    def clearWhite(): RenderTarget.LoadOp = RenderTarget.LoadOp.Clear(Color.rgb(1.0, 1.0, 1.0))

    def hdrAt(sc: Float64): RenderTarget.Descriptor = RenderTarget.withHdr({ scale = sc | RenderTarget.windowDescriptor() })

    def shrunk(basis: RenderTarget.Basis, sc: Float64): RenderTarget.Descriptor =
        RenderTarget.withHdr({ scale = sc, basis = basis | RenderTarget.windowDescriptor() })

    def r32Target(): RenderTarget.Descriptor = { format = RenderTarget.Format.R32Float | RenderTarget.windowDescriptor() }

    /// ブルームの段: 明るい所を 13 点で縮め（Karis の重み）、さらに 13 点で半分ずつ縮め、テントで広げながら 1 段上と混ぜて戻す
    /// （Jimenez 2014・Call of Duty: Advanced Warfare の形）。一番深い段は窓の 1 / 256。
    /// WhyNot: 円の中に点を撒いて 1 回でぼかさない — 半径に対して点が少ないと、細い光が点の数だけの写しに割れて縦の筋や粒になる。
    def bloomPassesOf(size: Vec2.Vec2, current: String, toLinear: Bool, tune: Tuning, b: Bloom): List[Entry] =
        let fill = spec -> fullFill(size, spec);
        let levels = bloomLevelsOf(tune#bloomScale);
        let target = (level: Int32) -> shrunk(tune#basis, tune#bloomScale * Float64.pow(base = 0.5, Int32.toFloat64(level)));
        let spread = bloomSpreadOf(b#size);
        let downs = List.range(1, levels + 1) |> List.map(level ->
            entryOf(bloomDownPass(level), clearBlack(), fill(downSpec(bloomDownPass(level), downSourceOf(level))) :: Nil, target(level)));
        let ups = List.range(0, levels) |> List.reverse |> List.map(level ->
            entryOf(bloomUpPass(level), clearBlack(), fill(upSpec(bloomUpPass(level), upSharpOf(level), upWideOf(levels, level), spread)) :: Nil, target(level)));
        entryOf(brightPass(), clearBlack(), fill(brightSpec(current, toLinear, brightReach(tune), b)) :: Nil, target(0))
            :: List.append(downs, ups)

    /// 一番深い段が窓の 1 / 256 になる段の数（Medium の 0.5 なら 7 段・Low の 0.25 なら 6 段）。
    def bloomLevelsOf(scale: Float64): Int32 =
        let deepest = 1.0 / 256.0;
        def count(s: Float64, n: Int32): Int32 = if (s * 0.5 < deepest * 0.99) n else count(s * 0.5, n + 1);
        Int32.max(1, count(scale, 0))

    /// size（0..0.2）を、深い段をどれだけ混ぜるか（URP の scatter と同じ考え方・0.35..0.95）へ。
    def bloomSpreadOf(size: Float64): Float64 = Float64.min(0.95, Float64.max(0.35, 0.35 + size * 8.0))

    def downSourceOf(level: Int32): String = if (level == 1) brightPass() else bloomDownPass(level - 1)

    def upSharpOf(level: Int32): String = if (level == 0) brightPass() else bloomDownPass(level)

    def upWideOf(levels: Int32, level: Int32): String = if (level == levels - 1) bloomDownPass(levels) else bloomUpPass(level + 1)

    /// ps_bright の 13 点の間隔を、場面のテクセルで何個ぶんにするか（縮める倍率が 1 / 2 より強い時は広げて、縮めた 1 画素の中を覆う）。
    /// Design の基準は窓との比が分からないので 1 のまま。
    def brightReach(tune: Tuning): Float64 = match tune#basis {
        case RenderTarget.Basis.Window => Float64.max(1.0, 0.5 / tune#bloomScale)
        case RenderTarget.Basis.Design => 1.0
    }

    // WhyNot: ぼかしの中で線形へ戻さない — TexBlur は読む点ごとに式を挟めず、画面の値をぼかしてから戻すと明るい縁が細る。
    def softPassesOf(size: Vec2.Vec2, aspect: Float64, current: String, toLinear: Bool, tune: Tuning, physical: Bool, fo: Focus): List[Entry] =
        let softSource = if (toLinear) linearPass() else current;
        let spec = if (physical) lensSpec(aspect, softSource, fo#blur, tune#blurTaps)
                   else blurSpec(aspect, softPass(), softSource, fo#blur, tune#blurTaps);
        List.append(if (toLinear) entryOf(linearPass(), clearBlack(), fullFill(size, linearSpec(current)) :: Nil, hdrAt(1.0)) :: Nil else Nil,
                    entryOf(softPass(), clearBlack(), fullFill(size, spec) :: Nil, shrunk(tune#basis, 0.5)) :: Nil)

    def issuesOf(reserved: List[CustomPass], wantsDepth: Bool, sceneCount: Int32, hasLargest: Bool, wantsAo: Bool, hasFar: Bool): List[Issue] =
        List.flatten(
            (reserved |> List.map(c -> Issue.ReservedPassName(c#name)))
                :: (if (wantsDepth and not hasLargest) Issue.NoScene3d :: Nil else Nil)
                :: (if (wantsDepth and sceneCount > 1) Issue.SeveralScenes(sceneCount) :: Nil else Nil)
                :: (if (wantsAo and hasLargest and not hasFar) Issue.AmbientOcclusionNeedsNative :: Nil else Nil)
                :: Nil)

    type alias Built = { plan = Render.PassPlan, present = Render.PlacedItem, issues = List[Issue] }

    /// 骨組み: 面の Spec と、Spec だけで決まる Pass の並び。毎コマ変わる数（Param）と World の絵は持たない。
    /// main・distort は数を付ける前の面（毎コマ Render.withShaderParams で数を付ける）。finishing は main が bare の物で、毎コマ main の所だけ差し替える。
    pub type alias Bare = { before = List[Entry], bloom = List[Entry], soft = List[Entry], main = Render.PlacedItem,
                            finishing = Finishing, distort = Option[Render.PlacedItem], screen = ScreenSpecs }

    // WhyNot: カメラがないコマから始まる場合もあるので、骨組みを作った時点で GI や TAA の有無を固定しない。
    pub type alias ScreenSpecs = { gather = Lazy[ShaderDoc.Spec], composite = Lazy[ShaderDoc.Spec],
                                   taa = Lazy[ShaderDoc.Spec], taaBeforeBlur = Lazy[ShaderDoc.Spec],
                                   blur = Lazy[ShaderDoc.Spec], blurAfterTaa = Lazy[ShaderDoc.Spec] }

    def screenSpecs(): ScreenSpecs =
        { gather = lazy PostStack.Internal.ScreenSpaceGi.gather(), composite = lazy PostStack.Internal.ScreenSpaceGi.composite(),
          taa = lazy temporalResolve("ps_current", PostStack.sceneName()), taaBeforeBlur = lazy temporalResolve("ps_current", "ps_taa"),
          blur = lazy cameraBlur("ps_current"), blurAfterTaa = lazy cameraBlur("ps_taa") }

    type alias Finishing = { passes = List[Entry], present = Render.PlacedItem }

    /// 骨組みが場面から受ける形: 霧の Pass が有るか・奥行きのぼかしの半径と読む奥行きの出所。Stack が同じでもこれが替われば組み直す。
    type alias Tail = { targets = TargetCache, fogSpec = Option[PostStack.Internal.Fog.Cached], focus = Option[(Float64, String, Float64, Bool)] }

    /// 直前に描画したカメラと TAA のサンプル番号。
    pub type alias CameraHistory = { camera = Camera3d.Camera3d, frame = Int32, pixels = Vec2.Vec2 }

    /// 前のコマの骨組み。source = resolveQuality の前の Stack（参照で比べる）・fields = 画面の区分で Quality を決めた後の欄（毎コマの数を差す前）。
    // WhyNot: Stack を == で比べない — Spec を持つ欄は中身を辿る比べになり、控えで省きたい仕事と同じ重さになる。
    pub type alias Skel = { dynamicGrade = Bool, history = Option[CameraHistory], source = PostStack.Stack, sizeClass = Display.SizeClass, size = Vec2.Vec2, fields = Fields, tail = Tail, bare = Bare }

    // WhyNot: Objects.equals で比べない — Flix の値が equals を中身の比べにした時に、木を辿る比べへ黙って戻る。
    def isSameRef(a: x, b: x): Bool =
        unsafe IO {
            let held = new WeakReference(unchecked_cast(a as JObject));
            held.refersTo(unchecked_cast(b as JObject))
        }

    /// a と b が同じ骨組みの面を持つか（使い回したか）。
    pub def isSameBare(a: Skel, b: Skel): Bool = isSameRef(a#bare, b#bare)

    /// 控えを使わずに組む（App を通さない描き方と描き出し）。
    pub def build(input: PostStack.BuildInput, f: Fields): Built =
        let r = assemble(input, f, false, None);
        r#built

    /// 前のコマの骨組み prev が同じ Stack・画面の区分・大きさ・場面から決まる形なら、Spec を組み直さずに使い回す。
    /// params は毎コマ差し込む数（Spec に書き込まれない欄だけ）。
    pub def buildReusing(pixels: Vec2.Vec2, prev: Option[Skel], sizeClass: Display.SizeClass, input: PostStack.BuildInput, stack: PostStack.Stack, params: PostStack.PostParams):
            { plan = Render.PassPlan, present = Render.PlacedItem, issues = List[Issue], skel = Skel } =
        let dynamicGrade = PostStack.hasGradeParams(params);
        let same = prev |> Option.filter(k -> k#dynamicGrade == dynamicGrade and k#sizeClass == sizeClass and k#size#x == input#size#x and k#size#y == input#size#y and isSameRef(k#source, stack));
        let base = match same {
            case Some(k) => k#fields
            case None    => PostStack.fieldsOf(PostStack.resolveQuality(sizeClass, stack))
        };
        let (f, history) = autoTemporal(pixels, prev, input, PostStack.applyParams(params, base));
        let r = assemble(input, f, dynamicGrade, same |> Option.map(k -> (k#tail, k#bare)));
        { plan = r#built#plan, present = r#built#present, issues = r#built#issues,
          skel = { dynamicGrade = dynamicGrade, history = history, source = stack, sizeClass = sizeClass, size = input#size, fields = base, tail = r#tail, bare = r#bare } }

    /// reuse = 前のコマの (場面から受ける形, 骨組み)。形が今と同じ時だけ骨組みを使う。
    def assemble(original: PostStack.BuildInput, fields: Fields, dynamicGrade: Bool, reuse: Option[(Tail, Bare)]): { built = Built, tail = Tail, bare = Bare } =
        let (input, f) = temporalWorld(original, fields);
        let tune = tuningOf(f#quality);
        let size = input#size;
        let aspect = size#x / size#y;
        let cs = customsOf(f#custom);
        let scenes = scenesOf(input#world);
        let largestAt = largestSceneIndex(scenes);
        let largest = largestAt |> Option.flatMap(i -> List.nth(i, scenes));
        let fog = f#heightFog |> Option.filter(isFogVisible);
        let wantsDepth = fields#screenSpaceGi > 0.0 or Option.nonEmpty(fields#temporal) or Option.nonEmpty(f#depthOfField) or cs#customDepth or Option.nonEmpty(fog) or Option.nonEmpty(f#ambientOcclusion);
        let afterCustom = cs#before |> List.map(c -> c#name) |> List.last |> Option.getWithDefault(PostStack.sceneName());
        let dp = depthPlanOf(f, largest, fog);
        let sceneLikeTarget = if (isHdrNeeded(f)) RenderTarget.withHdr(RenderTarget.windowDescriptor()) else RenderTarget.windowDescriptor();
        let fogScene = forM (fo <- fog; s <- largest) yield (fo, s);
        let previousFog = match reuse {
            case Some((t, _)) => t#fogSpec
            case None => None
        };
        let (fogPasses, fogSpec) = fogEntriesOf(size, f, afterCustom, dp#fogSource, sceneLikeTarget, fogScene, previousFog);
        let afterFog = if (List.isEmpty(fogPasses)) afterCustom else fogPass();
        let distortion = f#distortion |> Option.filter(isDistortionVisible);
        let current = if (Option.isEmpty(distortion)) afterFog else distortPass();
        let fogNeedsDepthPass = Option.nonEmpty(fog) and Option.isEmpty(dp#far);
        let (validCustom, paramIssues) = partitionCustomParams(f#customParams);
        let issues = List.append(issuesOf(cs#reserved, wantsDepth, List.length(scenes), Option.nonEmpty(largest), Option.nonEmpty(f#ambientOcclusion), Option.nonEmpty(dp#far)), paramIssues);
        let sceneTarget = RenderTarget.withMsaa(samplesOf(f#msaa), sceneLikeTarget);
        let scenePass = entryOf(PostStack.sceneName(), RenderTarget.LoadOp.Clear(input#clear), screenWorldOf(f, dp#far, largestAt, input#world), sceneTarget);
        let depthItem = depthItemFor(dp#focus, cs#customDepth or fogNeedsDepthPass, largest);
        let focus = dp#focus |> Option.map(fo -> (fo#blur, fo#source#name, fo#source#range, fo#source#linear));
        let bare = match reuse {
            case Some((t, b)) if Option.nonEmpty(t#fogSpec) == Option.nonEmpty(fogSpec) and t#focus == focus => b
            case _                         => bareOf(size, aspect, f, dynamicGrade, cs, tune, current, afterFog, distortion, dp#focus)
        };
        let focusParams = dp#focus |> Option.map(fo -> fo#params) |> Option.getWithDefault(Map.empty());
        let main = Render.withShaderParams(Map.union(paramsOf(f, dynamicGrade), focusParams), bare#main);
        let beforePasses = if (Map.isEmpty(validCustom)) bare#before else List.map(applyCustomParams(validCustom), bare#before);
        let finishing = withMainAndCustom(main, validCustom, bare#finishing);
        let distortPasses = distortEntriesOf(size, f#time, sceneLikeTarget, distortion, bare#distort);
        let all = List.flatten(Option.toList(farEntryOf(dp#far, largest)) :: List.append(sceneEntries(bare#screen,f,size,scenePass,largest,dp#far), beforePasses)
            :: depthEntriesOf(tune, fogNeedsDepthPass and not dp#fogOwnDepth, depthItem)
            :: fogDepthEntriesOf(dp#fogOwnDepth, fogScene) :: fogPasses :: distortPasses
            :: bare#soft :: bare#bloom :: finishing#passes :: Nil);
        let targets = match reuse {
            case Some((t, _)) if sameTargets(all, fst(t#targets)) => t#targets
            case _ =>
                let entries = List.map(e -> (fst(e)#name, snd(e)), all);
                (entries, List.toMap(entries))
        };
        { built = planOf(all, snd(targets), finishing#present, issues),
          tail = { fogSpec = fogSpec, focus = focus, targets = targets }, bare = bare }

    /// Spec の面（Const に書き込まれる欄だけで決まる物）を組む。
    def bareOf(size: Vec2.Vec2, aspect: Float64, f: Fields, dynamicGrade: Bool, cs: Customs, tune: Tuning, current: String, afterFog: String,
               distortion: Option[Distortion], focus: Option[Focus]): Bare =
        let toLinear = isLinear(f#viewTransform);
        let main = fullFill(size, mainSpec(aspect, current, f, dynamicGrade, focus));
        { before = cs#before |> List.map(c -> entryOf(c#name, clearBlack(), fullFill(size, c#spec) :: Nil, hdrAt(c#scale))),
          bloom = f#bloom |> Option.map(bloomPassesOf(size, current, toLinear, tune)) |> Option.getWithDefault(Nil),
          soft = focus |> Option.map(softPassesOf(size, aspect, current, toLinear, tune, not isDepthBand(f#depthOfField))) |> Option.getWithDefault(Nil),
          main = main,
          screen = screenSpecs(),
          finishing = finishingOf(size, f#fxaa, f#crt |> Option.filter(isCrtVisible), main, cs#after),
          distort = distortion |> Option.map(d -> fullFill(size, distortSpec(size, afterFog, d))) }

    /// 骨組みの本編の面を main へ差し替え、AfterViewTransform のカスタムパス（ps_ 予約名以外）へ毎コマのカスタム Param を差す。
    def withMainAndCustom(main: Render.PlacedItem, customParams: Map[String, Float64], fin: Finishing): Finishing =
        let patchAfter = (rest: List[Entry]) ->
            if (Map.isEmpty(customParams)) rest
            else rest |> List.map(e -> if (String.startsWith(prefix = PostStack.reservedPrefix(), fst(e)#name)) e else applyCustomParams(customParams, e));
        match fin#passes {
            case Nil                => { present = main | fin }
            case (post, d) :: rest  => { passes = ({ items = main :: Nil | post }, d) :: patchAfter(rest) | fin }
        }

    def applyCustomParams(params: Map[String, Float64], e: Entry): Entry =
        ({ items = List.map(Render.withShaderParams(params), fst(e)#items) | fst(e) }, snd(e))

    def partitionCustomParams(m: Map[String, Float64]): (Map[String, Float64], List[Issue]) =
        Map.foldLeftWithKey((acc, k, v) -> {
            let (ok, errs) = acc;
            if (String.startsWith(prefix = PostStack.reservedPrefix(), k)) (ok, Issue.ReservedParamName(k) :: errs)
            else if (not ShaderDoc.paramNameOk(k)) (ok, Issue.InvalidParamName(k) :: errs)
            else (Map.insert(k, v, ok), errs)
        }, (Map.empty(), Nil), m)
        |> match (ok, errs) -> (ok, List.reverse(errs))

    // 前のフレームの描画アイテムは保持しない。重複した名前も順番を含めて比較する。
    type alias TargetCache = (List[(String, RenderTarget.Descriptor)], Map[String, RenderTarget.Descriptor])

    def sameTargets(all: List[Entry], prev: List[(String, RenderTarget.Descriptor)]): Bool = match (all, prev) {
        case (Nil, Nil) => true
        case ((p, d) :: rest, (name, old) :: more) =>
            p#name == name and d#scale == old#scale and d#format == old#format and
            d#basis == old#basis and d#samples == old#samples and sameTargets(rest, more)
        case _ => false
    }

    def planOf(all: List[Entry], targets: Map[String, RenderTarget.Descriptor], present: Render.PlacedItem, issues: List[Issue]): Built =
        { plan = { targets = targets | Render.passPlan(List.map(fst, all)) },
          present = present, issues = issues }

    /// 自分の Spec の振り分け（並びは宣言のまま）。reserved = 予約の名前を使った物・before / after = 予約でない物の置き場所ごと・
    /// customDepth = 予約でない物のどれかが場面の奥行きを読むか。
    type alias Customs = { reserved = List[CustomPass], before = List[CustomPass], after = List[CustomPass], customDepth = Bool }

    def isReservedName(c: CustomPass): Bool = String.startsWith(prefix = PostStack.reservedPrefix(), c#name)

    def customsOf(custom: List[CustomPass]): Customs =
        let customs = List.filter(c -> not isReservedName(c), custom);
        { reserved = List.filter(isReservedName, custom),
          before = List.filter(c -> c#at == CustomAt.BeforeBloom, customs),
          after = List.filter(c -> c#at == CustomAt.AfterViewTransform, customs),
          customDepth = List.exists(c -> List.memberOf(Read.SceneDepth, c#reads), customs) }

    /// 奥行きの読み方。far = SSAO の ps_depth_far（霧と奥行きのぼかし（DepthBand でない物）もそれを読む）・focus = 奥行きのぼかし・
    /// fogOwnDepth = 霧が目からの距離の絵を別に描くか（DepthBand の奥行きの絵は帯に切り出した値なので）・fogSource = 霧が読む奥行き。
    type alias DepthPlan = { far = Option[DepthSource], focus = Option[Focus], fogOwnDepth = Bool, fogSource = DepthSource }

    def depthPlanOf(f: Fields, largest: Option[(Vec2.Vec2, Scene3d.Scene3dCmd)], fog: Option[PostStack.HeightFog]): DepthPlan =
        let far = farSourceOf(f#screenSpaceGi > 0.0 or Option.nonEmpty(f#ambientOcclusion) or Option.nonEmpty(f#temporal), largest);
        let focus = forM (d <- f#depthOfField; s <- largest; fo <- focusOf(d, s, far)) yield fo;
        let fogOwnDepth = Option.isEmpty(far) and Option.nonEmpty(fog) and Option.nonEmpty(focus) and isDepthBand(f#depthOfField);
        { far = far, focus = focus, fogOwnDepth = fogOwnDepth, fogSource = fogSourceOf(far, fogOwnDepth, largest) }

    def farSourceOf(needsDepth: Bool, largest: Option[(Vec2.Vec2, Scene3d.Scene3dCmd)]): Option[DepthSource] =
        if (not needsDepth) None
        else largest |> Option.filter(isNativeScene) |> Option.map(farSourceAt)

    def farSourceAt(s: (Vec2.Vec2, Scene3d.Scene3dCmd)): DepthSource =
        { name = farDepthPass(), range = Scene3d.Internal.ScreenInputs.depthRangeOf(snd(s)#camera, snd(s)#size), linear = false }

    def fogSourceOf(far: Option[DepthSource], fogOwnDepth: Bool, largest: Option[(Vec2.Vec2, Scene3d.Scene3dCmd)]): DepthSource = match far {
        case Some(d) => d
        case None    => { name = if (fogOwnDepth) fogDepthPass() else depthPass(), range = largest |> Option.map(cameraFar) |> Option.getWithDefault(1.0), linear = false }
    }

    /// View の絵に、一番大きい場面の画面の上の技の入力を入れた物（SSAO の奥行きが無ければそのまま）。
    def screenWorldOf(f: Fields, far: Option[DepthSource], largestAt: Option[Int32], world: List[Render.PlacedItem]): List[Render.PlacedItem] =
        let show = if (f#debugView == DebugView.AmbientOcclusion) Some(ScreenEffects3d.ScreenDebug.AmbientOcclusion) else None;
        match (far, largestAt) {
            case (Some(d), Some(i)) =>
                withScreenInputsAt(i, Scene3d.screenInputsForTarget({ depth = d#name, depthRange = d#range, ambientOcclusion = f#ambientOcclusion, show = show, reflections = not isLowQuality(f) }, isHdrNeeded(f)), world)
            // WhyNot: 奥行きの Pass を作らない Low の PostStack でも入力を入れる — 材質の映り込みを環境マップへ戻す印だけを運ぶ（depth は空・ambientOcclusion は None で、描き手は mask を作らない）。
            case (None, Some(i)) if isLowQuality(f) =>
                withScreenInputsAt(i, Scene3d.screenInputs({ depth = "", depthRange = 1.0, ambientOcclusion = None, show = None, reflections = false }), world)
            case _                  => world
        }

    def isLowQuality(f: Fields): Bool = match f#quality { case Quality.Low => true case _ => false }

    def farEntryOf(far: Option[DepthSource], largest: Option[(Vec2.Vec2, Scene3d.Scene3dCmd)]): Option[Entry] = match (far, largest) {
        case (Some(d), Some(s)) => Some(entryOf(d#name, clearWhite(), depthItemOf(s, 0.0, d#range, true) :: Nil, r32Target()))
        case _                  => None
    }

    /// ps_depth に描く奥行きの絵（奥行きのぼかしの物・無ければ、読む物がある時だけ一番大きい場面の物）。
    def depthItemFor(focus: Option[Focus], needsDepth: Bool, largest: Option[(Vec2.Vec2, Scene3d.Scene3dCmd)]): Option[Render.PlacedItem] = match focus {
        case Some(fo) => fo#depthItem
        case None     => if (needsDepth) largest |> Option.map(s -> depthItemOf(s, 0.0, cameraFar(s), false)) else None
    }

    /// fogFull = 霧が窓の画素の ps_depth を読むか（無ければ半分に縮める）。
    def depthEntriesOf(tune: Tuning, fogFull: Bool, depthItem: Option[Render.PlacedItem]): List[Entry] = match depthItem {
        case Some(item) => entryOf(depthPass(), clearWhite(), item :: Nil, if (fogFull) hdrAt(1.0) else shrunk(tune#basis, 0.5)) :: Nil
        case None       => Nil
    }

    def fogDepthEntriesOf(fogOwnDepth: Bool, fogScene: Option[(PostStack.HeightFog, (Vec2.Vec2, Scene3d.Scene3dCmd))]): List[Entry] = match fogScene {
        case Some((_, s)) if fogOwnDepth => entryOf(fogDepthPass(), clearWhite(), depthItemOf(s, 0.0, cameraFar(s), false) :: Nil, hdrAt(1.0)) :: Nil
        case _                           => Nil
    }

    def fogEntriesOf(size: Vec2.Vec2, f: Fields, source: String, fogSource: DepthSource, target: RenderTarget.Descriptor,
                     fogScene: Option[(PostStack.HeightFog, (Vec2.Vec2, Scene3d.Scene3dCmd))], previous: Option[PostStack.Internal.Fog.Cached]): (List[Entry], Option[PostStack.Internal.Fog.Cached]) = match fogScene {
        case Some((fo, s)) =>
            let (item, scatter, cached) = PostStack.Internal.Fog.surface(fo, f#lightGrid, f#sunShafts, size, f#time, s, source, fogSource#name, fogSource#range, isLinear(f#viewTransform), previous);
            let composite = entryOf(fogPass(), clearBlack(), item :: Nil, target) :: Nil;
            match scatter {
                case Some(light) => (entryOf(PostStack.Internal.Fog.scatterName(), clearBlack(), light :: Nil, hdrAt(0.5)) :: composite, Some(cached))
                case None => (composite, Some(cached))
            }
        case None => (Nil, None)
    }

    def distortEntriesOf(size: Vec2.Vec2, time: Float64, target: RenderTarget.Descriptor, distortion: Option[Distortion], bare: Option[Render.PlacedItem]): List[Entry] =
        match (distortion, bare) {
            case (Some(d), Some(item)) => entryOf(distortPass(), clearBlack(), Render.withShaderParams(distortParams(size, time, d), item) :: Nil, target) :: Nil
            case _                     => Nil
        }

    /// 本編の面の後ろ: ps_post と自分の AfterViewTransform の Pass、画面へ置く面。crt があれば FXAA の後（FXAA は ps_fxaa へ描く）に CRT のにじみの面を置く。
    def finishingOf(size: Vec2.Vec2, fxaa: Bool, crt: Option[PostStack.Crt], main: Render.PlacedItem, after: List[CustomPass]):
            { passes = List[(Render.Pass, RenderTarget.Descriptor)], present = Render.PlacedItem } =
        let black = RenderTarget.LoadOp.Clear(Color.rgb(0.0, 0.0, 0.0));
        if (not fxaa and List.isEmpty(after) and Option.isEmpty(crt)) { passes = Nil, present = main }
        else {
            let post = ({ name = PostStack.postName(), clear = black, items = main :: Nil }, RenderTarget.windowDescriptor());
            let afterPasses = after |> List.map(c ->
                ({ name = c#name, clear = black, items = fullFill(size, c#spec) :: Nil }, { scale = c#scale | RenderTarget.windowDescriptor() }));
            let last = after |> List.map(c -> c#name) |> List.last |> Option.getWithDefault(PostStack.postName());
            match crt {
                case None    =>
                    let present = if (fxaa) fullFill(size, PostProcess.fxaaSpec(last)) else fullFill(size, copySpec(last));
                    { passes = post :: afterPasses, present = present }
                case Some(c) =>
                    let fxaaPasses = if (fxaa) ({ name = crtSourcePass(), clear = black, items = fullFill(size, PostProcess.fxaaSpec(last)) :: Nil }, RenderTarget.windowDescriptor()) :: Nil else Nil;
                    let source = if (fxaa) crtSourcePass() else last;
                    { passes = List.append(post :: afterPasses, fxaaPasses), present = fullFill(size, PostStack.Internal.Crt.spec(size, source, c)) }
            }
        }

    /// CRT のにじみの前に FXAA を描く Pass（FXAA と CRT の両方がある時だけ）。
    def crtSourcePass(): String = "ps_fxaa"

    def isCrtVisible(c: PostStack.Crt): Bool = c#compositeBlur > 0.0 or c#scanlines > 0.0 or c#chromaBleed > 0.0

    /// source が Pass のブルームは名前の Pass を 8 bit のまま読むので、場面を 16F にする理由にしない。
    def isLuminanceBloom(b: Bloom): Bool = match b#source {
        case BloomSource.Luminance => true
        case BloomSource.Pass(_)   => false
    }

    /// 場面の Pass を 1 を超える値を持てる形にするか（ブルーム・露出・曲線が 1 を超える値を読む時と、自分の Spec がある時）。
    def isHdrNeeded(f: Fields): Bool =
        f#screenSpaceGi > 0.0 or Option.exists(isLuminanceBloom, f#bloom) or not isStandard(f#viewTransform) or f#exposure != 0.0 or not List.isEmpty(f#custom)

    def isStandard(v: ViewTransform): Bool = match v {
        case ViewTransform.Standard => true
        case _                      => false
    }

    /// 場面の値を線形へ戻してから掛けるか（Blender の view transform の物）。
    def isLinear(v: ViewTransform): Bool = match v {
        case ViewTransform.AcesNarkowicz(_) => false
        case _                              => true
    }

    def samplesOf(m: Msaa): Int32 = match m {
        case Msaa.Off => 1
        case Msaa.X4  => 4
    }

    /// 本編の面に渡す数（毎コマ動かしても Spec の形は変わらない物）。
    def paramsOf(f: Fields, dynamicGrade: Bool): Map[String, Float64] =
        let satAfter = match f#viewTransform {
            case ViewTransform.AcesNarkowicz(a) => 1.0 + a#saturationAfter
            case _                              => 1.0
        };
        Map#{ "ps_exposure" => Float64.pow(base = 2.0, f#exposure),
              "ps_bloom" => f#bloom |> Option.map(b -> b#strength) |> Option.getWithDefault(0.0),
              "ps_vignette" => f#vignette |> Option.map(v -> v#strength) |> Option.getWithDefault(0.0),
              "ps_saturation" => f#colorGrade |> Option.map(c -> c#saturation) |> Option.getWithDefault(1.0),
              "ps_satAfter" => satAfter } |> Map.union(f#colorGrade |> Option.map(gradeParams(dynamicGrade)) |> Option.getWithDefault(Map.empty()))

    def spreadOf(c: ColorGrade): Float64 =
        1.0 + Float64.max(-100.0, Float64.min(100.0, c#contrast)) / 100.0

    def isNeutralBalance(c: ColorGrade): Bool =
        let white = (x: Color) -> x#r == 1.0 and x#g == 1.0 and x#b == 1.0;
        white(c#lift) and white(c#gamma) and white(c#gain)

    def gradeParams(dynamicGrade: Bool): ColorGrade -> Map[String, Float64] = c -> {
        let wb = whiteBalanceParams(c);
        if (not dynamicGrade) wb else
            Map.union(wb, Map#{ "ps_gainR" => c#gain#r, "ps_gainG" => c#gain#g, "ps_gainB" => c#gain#b,
                "ps_spread" => spreadOf(c), "ps_applyContrast" => if (c#contrast == 0.0) 0.0 else 1.0,
                "ps_applyBalance" => if (isNeutralBalance(c)) 0.0 else 1.0 })
    }

    /// 色温度の 3 × 3 の行列（線形の rgb → LMS → 白の点を合わせる → 線形の rgb。Unity の ColorUtilities.ComputeColorBalance と同じ式で、色味の tint は 0）を ps_wb0..8 に。
    /// temperature が 0 なら空（面にも式を置かない）。
    def whiteBalanceParams(c: ColorGrade): Map[String, Float64] =
        if (c#temperature == 0.0) Map.empty()
        else {
            let t1 = c#temperature / 60.0;
            let x = 0.31271 - t1 * (if (t1 < 0.0) 0.1 else 0.05);
            let y = 2.87 * x - 3.0 * x * x - 0.27509507;
            let cx = x / y;
            let cz = (1.0 - x - y) / y;
            let bl = 0.949237 / (0.7328 * cx + 0.4296 - 0.1624 * cz);
            let bm = 1.03542 / (-0.7036 * cx + 1.6975 + 0.0061 * cz);
            let bs = 1.08728 / (0.0030 * cx + 0.0136 + 0.9834 * cz);
            let toLms = Vector#{0.390405, 0.549941, 0.00892632, 0.0708416, 0.963172, 0.00135775, 0.0231082, 0.128021, 0.936245};
            let toLin = Vector#{2.85847, -1.62879, -0.024891, -0.210182, 1.1582, 0.000324281, -0.041812, -0.118169, 1.06867};
            let at = (m: Vector[Float64], i: Int32, j: Int32) -> Vector.get(i * 3 + j, m);
            let bal = Vector#{bl, bm, bs};
            List.range(0, 9) |> List.map(n -> {
                let (i, j) = (n / 3, Int32.remainder(n, 3));
                ("ps_wb${n}", List.range(0, 3) |> List.foldLeft((acc, q) -> acc + at(toLin, i, q) * Vector.get(q, bal) * at(toLms, q, j), 0.0))
            }) |> List.toMap
        }

    // ── 3D の場面と奥行きの絵 ──

    /// View の絵の中の 3D の場面（一番上と、切り抜きの中）。置き場所つき。
    def scenesOf(items: List[Render.PlacedItem]): List[(Vec2.Vec2, Scene3d.Scene3dCmd)] =
        items |> List.filterMap(p -> sceneIn(p#at, p#item))

    def sceneIn(at: Vec2.Vec2, item: Render.Item): Option[(Vec2.Vec2, Scene3d.Scene3dCmd)] = match item {
        case Render.Item.Scene3d(cmd) => Some((at, cmd))
        case Render.Item.Clipped(c)   => sceneIn(at, c#inner)
        case Render.Item.Sprite(_) => None
        case Render.Item.Text(_) => None
        case Render.Item.Styled(_) => None
        case Render.Item.Box(_) => None
        case Render.Item.Poly(_) => None
        case Render.Item.Shader(_) => None
        case Render.Item.MultiMesh2d(_) => None
    }

    /// 一番大きい場面の、scenesOf の並びの中の番号（同じ大きさなら先の物）。
    def largestSceneIndex(scenes: List[(Vec2.Vec2, Scene3d.Scene3dCmd)]): Option[Int32] =
        List.zipWithIndex(scenes) |> List.foldLeft((best, entry) -> {
            let (i, s) = entry;
            match best {
                case Some((_, b)) if area(snd(b)) >= area(snd(s)) => best
                case _                                           => Some((i, s))
            }
        }, None) |> Option.map(fst)

    /// items の中の n 番目の 3D の場面（scenesOf と同じ数え方）に画面の上の技の入力 inputs を入れた物。
    def withScreenInputsAt(n: Int32, inputs: Scene3d.ScreenInputs, items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        let (_, placed) = items |> List.foldLeft((acc, p) -> {
            let (count, done) = acc;
            let (next, item) = sceneInputsIn(n, inputs, count, p#item);
            (next, { item = item | p } :: done)
        }, (0, Nil));
        List.reverse(placed)

    def sceneInputsIn(n: Int32, inputs: Scene3d.ScreenInputs, count: Int32, item: Render.Item): (Int32, Render.Item) = match item {
        case Render.Item.Scene3d(cmd) => (count + 1, if (count == n) Render.Item.Scene3d({ screenInputs = Some(inputs) | cmd }) else item)
        case Render.Item.Clipped(c)   =>
            let (next, inner) = sceneInputsIn(n, inputs, count, c#inner);
            (next, Render.Item.Clipped({ inner = inner | c }))
        case Render.Item.Sprite(_) => (count, item)
        case Render.Item.Text(_) => (count, item)
        case Render.Item.Styled(_) => (count, item)
        case Render.Item.Box(_) => (count, item)
        case Render.Item.Poly(_) => (count, item)
        case Render.Item.Shader(_) => (count, item)
        case Render.Item.MultiMesh2d(_) => (count, item)
    }

    def area(cmd: Scene3d.Scene3dCmd): Float64 = cmd#size#x * cmd#size#y

    /// 場面 s が Native の解像度か（画面の上の技は Native の場面だけに掛かる・Scene3d.preloadVariantOf の WhyNot）。
    def isNativeScene(s: (Vec2.Vec2, Scene3d.Scene3dCmd)): Bool = snd(s)#resolution == Scene3d.Resolution.Native

    def cameraFar(s: (Vec2.Vec2, Scene3d.Scene3dCmd)): Float64 = snd(s)#camera#far

    /// 場面 s の奥行きの絵（目からの距離が near で黒・near + range で白）。光・空・景色は持たない（奥行きに要らない）。
    /// withPsx = PS1 風の頂点の丸めも持ち越すか（SSAO の奥行きは色の場面と同じ形でないと輪郭に筋が出る）。
    // WhyNot: 霧と奥行きのぼかしの奥行きの絵に psx を持ち越さない — 今の絵（丸めない奥行き）が変わる。
    def depthItemOf(s: (Vec2.Vec2, Scene3d.Scene3dCmd), near: Float64, range: Float64, withPsx: Bool): Render.PlacedItem =
        let (at, cmd) = s;
        let base = Scene3d.scene(cmd#camera, cmd#size);
        Render.scene3d(at, { instances = cmd#instances, groups = cmd#groups, multiMeshes = cmd#multiMeshes, billboards = cmd#billboards, textures = cmd#textures,
                             time = cmd#time, shaderParams = cmd#shaderParams, resolution = cmd#resolution, zIndex = cmd#zIndex, unitsPerMeter = cmd#unitsPerMeter,
                             psx = if (withPsx) cmd#psx else base#psx,
                             output = Scene3d.Output.Depth({ near = near, range = range }) | base })

    /// 奥行きのぼかしの奥行きの絵と離れ具合。ぼかさない値（blur ≤ 0・F 値 ≤ 0・ピントが目の前）なら None。
    /// far = SSAO の奥行きの Pass（Some なら Physical はそれを読み、自分の奥行きの絵を描かない。DepthBand は帯に切った自分の絵を描く）。
    def focusOf(d: DepthOfField, s: (Vec2.Vec2, Scene3d.Scene3dCmd), far: Option[DepthSource]): Option[Focus] = match d {
        case DepthOfField.DepthBand(b) =>
            if (b#blur <= 0.0) None
            else {
                // ピントの奥行き（灰色の 0.5）からの離れ具合（0 = ピント・1 = 帯の端）。
                let away = mul(k(2.0), Field.Un({ op = UnOp.Abs, of = sub(Field.Ref("ps_depth"), k(0.5)) }));
                Some({ depthItem = Some(depthItemOf(s, b#focusDistance - b#range, 2.0 * b#range, false)),
                       depth = depthField({ name = depthPass(), range = 1.0, linear = true }),
                       amount = Field.Smoothstep({ lo = b#band, hi = b#band + b#soft, of = away }), blur = b#blur, params = Map.empty(),
                       source = { name = depthPass(), range = 1.0, linear = true } })
            }
        case DepthOfField.Physical(cam) =>
            let cmd = snd(s);
            let unit = cmd#unitsPerMeter;
            let focusMm = cam#focusDistance * 1000.0;
            let focalMm = sensorHeightMm() / 2.0 * Num.cos(cmd#camera#fovY / 2.0) / Num.sin(cmd#camera#fovY / 2.0);
            if (cam#fStop <= 0.0 or focusMm <= focalMm or unit <= 0.0) None
            else {
                // 薄いレンズのぼけの径 c = f² / (N (s − f)) × |d − s| / d（mm）を、画面の高さの割合の半径にし、ぼかした場面の半径で割る。
                let gain = focalMm * focalMm / (cam#fStop * (focusMm - focalMm)) / sensorHeightMm() / 2.0 / physicalBlur();
                let source = far |> Option.getWithDefault({ name = depthPass(), range = cmd#camera#far, linear = true });
                let dist = mul(Field.Ref("ps_depth"), k(source#range));
                let ratio = Field.Bin({ op = BinOp.Div, a = Field.Un({ op = UnOp.Abs, of = sub(dist, p("ps_focus")) }), b = dist });
                Some({ depthItem = if (Option.isEmpty(far)) Some(depthItemOf(s, 0.0, cmd#camera#far, false)) else None, depth = depthField(source), amount = Field.Un({ op = UnOp.Sat, of = mul(ratio, p("ps_cocGain")) }), blur = physicalBlur(),
                       params = Map#{ "ps_focus" => cam#focusDistance * unit, "ps_cocGain" => gain }, source = source })
            }
    }

    // ── 画面の歪み ──

    def isFogVisible(h: PostStack.HeightFog): Bool = h#density > 0.0 and h#maxOpacity > 0.0

    def isDepthBand(d: Option[DepthOfField]): Bool = match d {
        case Some(DepthOfField.DepthBand(_)) => true
        case _                               => false
    }

    def isDistortionVisible(d: Distortion): Bool =
        d#noiseSize > 0.0 and (d#strength#x != 0.0 or d#strength#y != 0.0)

    /// 横のずれ（u）と縦のずれ（v）を作る波の組（向きと長さを散らし、重ねて 1 本ずつの縞が見えないようにした数）。長さは noiseSize に掛ける倍率。
    def distortWaves(): (List[Wave], List[Wave]) =
        let pi = Num.pi();
        ({ angle = 0.42 * pi, length = 2.0, weight = 0.4, phase0 = 0.0 } :: { angle = 0.61 * pi, length = 1.37, weight = 0.3, phase0 = 1.3 }
             :: { angle = 0.17 * pi, length = 0.91, weight = 0.2, phase0 = 2.9 } :: { angle = 0.83 * pi, length = 0.59, weight = 0.1, phase0 = 4.1 } :: Nil,
         { angle = 0.55 * pi, length = 1.83, weight = 0.4, phase0 = 0.7 } :: { angle = 0.31 * pi, length = 1.21, weight = 0.3, phase0 = 2.2 }
             :: { angle = 0.72 * pi, length = 0.83, weight = 0.2, phase0 = 3.6 } :: { angle = 0.06 * pi, length = 0.53, weight = 0.1, phase0 = 5.3 } :: Nil)

    /// 面に渡す数: ps_distortX・Y = ずらす最大の量（uv）・ps_dph<i> = 波 i の、時刻ぶん流した位相（0..2π）。
    def distortParams(size: Vec2.Vec2, time: Float64, d: Distortion): Map[String, Float64] =
        let (wu, wv) = distortWaves();
        List.append(wu, wv) |> List.zipWithIndex
            |> List.foldLeft((m, e) -> { let (i, w) = e; Map.insert("ps_dph${i}", Waves.phaseAt(d#noiseSize, d#speed, time, w), m) },
                             Map#{ "ps_distortX" => d#strength#x / size#x, "ps_distortY" => d#strength#y / size#y })

    /// 歪みを掛ける重み（0..1・画素の位置で読む）。
    def distortWeight(m: DistortionMask): Field = match m {
        case DistortionMask.Full          => k(1.0)
        // WhyNot: soft = 0 をそのまま渡さない — GLSL の smoothstep は lo ≥ hi の答えが決まっていない。
        case DistortionMask.BottomBand(b) => Field.Smoothstep({ lo = b#top, hi = b#top + Float64.max(0.001, b#soft), of = Field.Uv({ axis = Axis.V }) })
        case DistortionMask.Texture(name) => linear(Field.Tex({ name = name, chan = TexChan.R }))
    }

    /// 画面の px の上の揺らぎ（−1..1）。波 i の位相は Param ps_dph<first + i>。
    // WhyNot: Waves.field に u × W を渡さない — 画素ごとの掛け算が波 1 本に 1 つ増える。px への倍率を波の数に畳んで Const にする。
    def waveSum(size: Vec2.Vec2, d: Distortion, first: Int32, waves: List[Wave]): Field =
        let u = Field.Uv({ axis = Axis.U });
        let v = Field.Uv({ axis = Axis.V });
        waves |> List.zipWithIndex |> List.map(e -> {
            let (i, w) = e;
            let (kx, ky) = Waves.waveNumber(d#noiseSize, w);
            let arg = add(add(mul(u, k(kx * size#x)), mul(v, k(ky * size#y))), p("ps_dph${first + i}"));
            mul(k(w#weight), Field.Un({ op = UnOp.Sin, of = arg }))
        }) |> List.reduceLeft(add) |> Option.getWithDefault(k(0.0))

    /// 画素ごとの読む位置のずれ（uv）を ps_du・ps_dv に置く binding。
    def distortOffsetBindings(size: Vec2.Vec2, d: Distortion): List[(String, Field)] =
        let (wu, wv) = distortWaves();
        ("ps_dw", distortWeight(d#mask))
            :: ("ps_du", mul(waveSum(size, d, 0, wu), mul(p("ps_distortX"), Field.Ref("ps_dw"))))
            :: ("ps_dv", mul(waveSum(size, d, List.length(wu), wv), mul(p("ps_distortY"), Field.Ref("ps_dw")))) :: Nil

    /// source をずらして読み、そのまま写す面。
    // WhyNot: 奥行きの絵（ps_depth）は歪めない — 3D の場面から直に作るので、ぼかしの縁が strength px ほど歪んだ場面とずれる。数 px なので、
    // 本編の面でノイズをもう 1 回組んで奥行きを同じずれで読む値段を払わない。
    def distortSpec(size: Vec2.Vec2, source: String, d: Distortion): ShaderDoc.Spec =
        let read = chan -> Field.Shift({ dx = Field.Ref("ps_du"), dy = Field.Ref("ps_dv"), of = linear(Field.Tex({ name = source, chan = chan })) });
        { name = "ps_distort", cycleRate = 0.0, bindings = distortOffsetBindings(size, d),
          out = rgbOf(read(TexChan.R), read(TexChan.G), read(TexChan.B)) }

    // ── 面 ──

    def fullFill(size: Vec2.Vec2, spec: ShaderDoc.Spec): Render.PlacedItem =
        Render.shaderFill(spec, { position = Vec2.zero(), size = size }, 0.0, 0)

    // WhyNot: jittering the final screen would move HUD elements and leave the depth prepass misaligned.
    def nativeCamera(input: PostStack.BuildInput): Option[Camera3d.Camera3d] = match input#world {
        case placed :: Nil => match placed#item {
            case Render.Item.Scene3d(s) if s#resolution == Scene3d.Resolution.Native and
                    placed#at#x == 0.0 and placed#at#y == 0.0 and s#size#x == input#size#x and s#size#y == input#size#y => Some(s#camera)
            // catch-all-ok: 再投影と間接光は全画面の 3D だけに使える。
            case _ => None
        }
        case _ => None
    }

    // 前回実際に描いたカメラを使う。露出やグレードの変更で Stack が作り直されても、カットでなければ継続する。
    def autoTemporal(pixels: Vec2.Vec2, prev: Option[Skel], input: PostStack.BuildInput, f: Fields): (Fields, Option[CameraHistory]) =
        match f#taa {
            case None => (f, None)
            case Some((weight, near)) => match nativeCamera(input) {
                case Some(cam) if pixels#x > 0.0 and pixels#y > 0.0 =>
                    let old = prev |> Option.flatMap(k -> k#history) |> Option.filter(h ->
                        h#pixels#x == pixels#x and h#pixels#y == pixels#y and
                        Vec3.distanceSquared(h#camera#eye, cam#eye) < 4.0 and
                        Vec3.dot(Camera3d.forward(h#camera), Camera3d.forward(cam)) > 0.90 and
                        Float64.abs(h#camera#fovY - cam#fovY) < 0.12);
                    let frame = match old { case None => 0 case Some(h) => if (h#frame == 8) 5 else h#frame + 1 };
                    let t = { previous = old |> Option.map(h -> h#camera), frame = frame, pixels = pixels, historyWeight = weight, shutter = 0.0, protectNear = near };
                    ({ temporal = Some(t) | f }, Some({ camera = cam, pixels = pixels, frame = frame }))
                case _ => (f, None)
            }
        }

    def temporalWorld(input: PostStack.BuildInput, f: Fields): (PostStack.BuildInput, Fields) =
        if (Option.isEmpty(f#temporal) and f#screenSpaceGi <= 0.0) (input, f)
        else match (nativeCamera(input), f#temporal, input#world) {
            case (None, _, _) => (input, { temporal = None, screenSpaceGi = 0.0 | f })
            case (Some(cam), Some(t), placed :: Nil) => match placed#item {
                case Render.Item.Scene3d(s) =>
                    let item = Render.Item.Scene3d({ camera = jittered(cam, t, t#frame) | s });
                    ({ world = { item = item | placed } :: Nil | input }, f)
                // catch-all-ok: nativeCamera で全画面の 3D であることを確認済み。
                case _ => (input, f)
            }
            case _ => (input, f)
        }

    def jittered(c: Camera3d.Camera3d, t: PostStack.Temporal, frame: Int32): Camera3d.Camera3d =
        if (t#historyWeight <= 0.0 or frame == 0) c else
        let i = frame - (frame / 4) * 4;
        let (x, y) = match i {
            case 0 => (-0.375, -0.125)
            case 1 => (0.125, -0.375)
            case 2 => (0.375, 0.125)
            case _ => (-0.125, 0.375)
        };
        { lensShift = { x = c#lensShift#x + x / t#pixels#x, y = c#lensShift#y + y / t#pixels#y } | c }

    // WhyNot: the depth texture contains radial distance, not view-space Z.
    def reprojectionParams(t: PostStack.Temporal, cam: Camera3d.Camera3d, size: Vec2.Vec2, depthRange: Float64): Map[String, Float64] =
        let prev = Option.getWithDefault(cam, t#previous);
        let old = jittered(prev, t, t#frame - 1);
        let delta = Vec3.sub(cam#eye, prev#eye);
        let ty = Num.sin(cam#fovY * 0.5) / Num.cos(cam#fovY * 0.5);
        let tx = ty * size#x / size#y;
        let py = Num.sin(prev#fovY * 0.5) / Num.cos(prev#fovY * 0.5);
        let px = py * size#x / size#y;
        // 軸ごとの一時 Map と union を省き、カメラの基底は各 1 回だけ求める。
        let right = Camera3d.right(cam);
        let up = Camera3d.up(cam);
        let forward = Camera3d.forward(cam);
        let prevRight = Camera3d.right(prev);
        let prevUp = Camera3d.up(prev);
        let prevForward = Camera3d.forward(prev);
        let currOffset = jittered({ lensShift = Vec2.zero() | cam }, t, t#frame)#lensShift;
        let valid = if (Option.nonEmpty(t#previous) and t#frame > 0) 1.0 else 0.0;
        Map#{ "tr_tx" => tx, "tr_ty" => ty, "tr_sx" => cam#lensShift#x, "tr_sy" => cam#lensShift#y,
              "tr_px" => 0.5 / px, "tr_py" => -0.5 / py, "tr_ox" => 0.5 - old#lensShift#x, "tr_oy" => 0.5 + old#lensShift#y,
              "tr_jx" => old#lensShift#x - prev#lensShift#x - currOffset#x,
              "tr_jy" => prev#lensShift#y - old#lensShift#y + currOffset#y,
              "tr_cx" => 0.0 - currOffset#x, "tr_cy" => currOffset#y,
              "tr_range" => depthRange, "tr_weight" => valid * t#historyWeight,
              "tr_shutter" => valid * t#shutter, "tr_near" => t#protectNear,
              "tr_rx" => Vec3.dot(right, prevRight),
              "tr_ry" => Vec3.dot(up, prevRight),
              "tr_rz" => Vec3.dot(forward, prevRight),
              "tr_rd" => Vec3.dot(delta, prevRight),
              "tr_ux" => Vec3.dot(right, prevUp),
              "tr_uy" => Vec3.dot(up, prevUp),
              "tr_uz" => Vec3.dot(forward, prevUp),
              "tr_ud" => Vec3.dot(delta, prevUp),
              "tr_fx" => Vec3.dot(right, prevForward),
              "tr_fy" => Vec3.dot(up, prevForward),
              "tr_fz" => Vec3.dot(forward, prevForward),
              "tr_fd" => Vec3.dot(delta, prevForward) }

    pub def quotient(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Div, a = a, b = b })
    pub def magnitude(a: Field): Field = Field.Un({ op = ShaderDoc.UnOp.Abs, of = a })
    pub def saturate(v: Field): Field = Field.Un({op = ShaderDoc.UnOp.Sat, of = v})
    pub def insideUnit(a: Field): Field = Field.Bin({ op = BinOp.Step, a = magnitude(sub(a,k(0.5))), b = k(0.5) })

    def reprojectionBindings(): List[(String, Field)] =
        let r = Field.Ref;
        let u = Field.Uv({ axis = Axis.U });
        let v = Field.Uv({ axis = Axis.V });
        let viewCoord = name -> add(p(name + "d"), mul(r("tr_z"), add(p(name + "z"),
            add(mul(r("tr_x"), p(name + "x")), mul(r("tr_y"), p(name + "y"))))));
        let sq = a -> mul(a,a);
        ("tr_dist", mul(p("tr_range"), Field.Tex({name = farDepthPass(), chan = TexChan.R}))) ::
        ("tr_x", mul(p("tr_tx"), sub(mul(k(2.0),add(u,p("tr_sx"))), k(1.0)))) ::
        ("tr_y", mul(p("tr_ty"), sub(k(1.0),mul(k(2.0),sub(v,p("tr_sy")))))) ::
        ("tr_z", quotient(r("tr_dist"),Field.Un({op = ShaderDoc.UnOp.Sqrt, of = add(k(1.0),add(sq(r("tr_x")),sq(r("tr_y"))))}))) ::
        ("tr_front", viewCoord("tr_f")) ::
        ("tr_inv", quotient(k(1.0),maxF(k(0.001),r("tr_front")))) ::
        ("tr_u", add(p("tr_ox"),mul(p("tr_px"),mul(viewCoord("tr_r"),r("tr_inv"))))) ::
        ("tr_v", add(p("tr_oy"),mul(p("tr_py"),mul(viewCoord("tr_u"),r("tr_inv"))))) ::
        ("tr_mask", mul(Field.Bin({op = BinOp.Step, a = k(0.001), b = r("tr_front")}),
            minF(k(1.0),maxF(k(0.0),quotient(sub(r("tr_dist"),p("tr_near")),maxF(k(0.001),mul(k(0.25),p("tr_near")))))))) :: Nil

    def historySample(name: String, chan: TexChan): Field =
        linear(Field.At({u = Field.Ref("tr_u"), v = Field.Ref("tr_v"), of = Field.Tex({name = name, chan = chan})}))

    def temporalResolve(source: String, history: String): ShaderDoc.Spec =
        let r = Field.Ref;
        let bounds = mul(insideUnit(r("tr_u")),insideUnit(r("tr_v")));
        let valid = mul(bounds, historySample(history,TexChan.A));
        // 履歴との色差が大きい画素では、動く物体や点滅する光の残像を弱める。
        let change = c -> magnitude(sub(Field.Tex({name = source, chan = c}),historySample(history,c)));
        let delta = maxF(change(TexChan.R),maxF(change(TexChan.G),change(TexChan.B)));
        let trust = sub(k(1.0),mul(k(0.80),saturate(mul(k(2.4),sub(delta,k(0.10))))));
        let weight = mul(mul(p("tr_weight"),valid),trust);
        let resolve = chan -> {
            let center = Field.Tex({name = source, chan = chan});
            let taps = ((0.0,-1.0) :: (0.0,1.0) :: (-1.0,0.0) :: (1.0,0.0) :: Nil)
                |> List.map(at -> tapAt(source,false,1.0,at,chan));
            let lo = List.foldLeft(minF,center,taps);
            let hi = List.foldLeft(maxF,center,taps);
            let clipped = minF(hi,maxF(lo,historySample(history,chan)));
            let stable = linear(Field.Shift({dx = p("tr_cx"), dy = p("tr_cy"), of = center}));
            let accumulated = Field.Blend({a = center, b = clipped, by = r("tr_mix")});
            Field.Blend({a = stable, b = accumulated, by = r("tr_mask")})
        };
        { name = "ps_temporalResolve", cycleRate = 0.0,
          bindings = List.append(reprojectionBindings(), ("tr_mix",weight) :: Nil),
          out = rgbOf(resolve(TexChan.R),resolve(TexChan.G),resolve(TexChan.B)) }

    // WhyNot: camera jitter must not blur a stationary scene. Never feed the blurred result into history.
    def cameraBlur(source: String): ShaderDoc.Spec =
        let r = Field.Ref;
        let velocity = (axis,coord,offset) ->
            mul(sub(add(r(coord),p(offset)),Field.Uv({axis = axis})),mul(p("tr_shutter"),r("tr_mask")));
        let pixels = (axis,n) -> mul(magnitude(r(n)),Field.TexSize({name = source,axis = axis}));
        let peak = maxF(pixels(Axis.U,"tr_vx"),pixels(Axis.V,"tr_vy"));
        let scale = quotient(k(24.0),maxF(k(24.0),peak));
        let offsets = ("a",-0.5) :: ("b",-0.25) :: ("c",0.25) :: ("d",0.5) :: Nil;
        let sample = (name, chan, t) -> Field.Shift({dx = mul(k(t),r("tr_dx")), dy = mul(k(t),r("tr_dy")),
                                                    of = Field.Tex({name = name, chan = chan})});
        // WhyNot: samples across a depth discontinuity drag the silhouette of a nearby subject into the background.
        let gates = offsets |> List.map(match (id,t) -> {
            let depth = mul(p("tr_range"),sample(farDepthPass(),TexChan.R,t));
            let gap = magnitude(sub(depth,r("tr_dist")));
            ("tr_gate" + id,Field.Bin({op = BinOp.Step,a = gap,b = mul(k(0.12),r("tr_dist"))}))
        });
        let blur = chan -> {
            let center = Field.Tex({name = source, chan = chan});
            let taps = offsets |> List.map(match (id,t) ->
                Field.Blend({a = center,b = linear(sample(source,chan,t)),by = r("tr_gate" + id)}));
            mul(k(0.2),List.foldLeft(add,center,taps))
        };
        let motion = ("tr_vx",velocity(Axis.U,"tr_u","tr_jx")) :: ("tr_vy",velocity(Axis.V,"tr_v","tr_jy")) ::
                     ("tr_scale",scale) :: ("tr_dx",mul(r("tr_scale"),r("tr_vx"))) ::
                     ("tr_dy",mul(r("tr_scale"),r("tr_vy"))) :: gates;
        { name = "ps_cameraBlur", cycleRate = 0.0, bindings = List.append(reprojectionBindings(),motion),
          out = rgbOf(blur(TexChan.R),blur(TexChan.G),blur(TexChan.B)) }

    def sceneEntries(specs: ScreenSpecs, f: Fields, size: Vec2.Vec2, scene: Entry, largest: Option[(Vec2.Vec2, Scene3d.Scene3dCmd)], far: Option[DepthSource]): List[Entry] =
        match (largest, far) {
            case (Some((_,cmd)), Some(d)) if f#screenSpaceGi > 0.0 =>
                let (pass,desc) = scene;
                let half = cmd#camera#fovY * 0.5;
                let params = Map#{ "gi_range" => d#range, "gi_spanY" => 2.0 * Num.sin(half) / Num.cos(half),
                                   "gi_aspect" => size#y/size#x };
                let fill = (spec,ps) -> Render.withShaderParams(ps,fullFill(size,spec)) :: Nil;
                let gather = entryOf("ps_bounce",clearBlack(),fill(force specs#gather,params),hdrAt(0.5));
                let compose = entryOf(PostStack.sceneName(),clearBlack(),fill(force specs#composite,
                    Map#{ "gi_range" => d#range, "gi_strength" => f#screenSpaceGi }),hdrAt(1.0));
                ({name = "ps_direct" | pass},desc) :: gather :: temporalEntries(specs,f,size,compose,largest,far)
            case _ => temporalEntries(specs,f,size,scene,largest,far)
        }

    def temporalEntries(specs: ScreenSpecs, f: Fields, size: Vec2.Vec2, scene: Entry, largest: Option[(Vec2.Vec2, Scene3d.Scene3dCmd)], far: Option[DepthSource]): List[Entry] =
        match (f#temporal, largest, far) {
            case (Some(t), Some((_,cmd)), Some(d)) =>
                let params = reprojectionParams(t,cmd#camera,size,d#range);
                let raw = "ps_current";
                let (pass,desc) = scene;
                let first = ({ name = raw | pass },desc);
                let make = (name,spec) -> entryOf(name,clearBlack(),Render.withShaderParams(params,fullFill(size,spec)) :: Nil,hdrAt(1.0));
                let resolved = if (t#shutter > 0.0) "ps_taa" else PostStack.sceneName();
                let taa = if (t#historyWeight > 0.0)
                    make(resolved, if (t#shutter > 0.0) force specs#taaBeforeBlur else force specs#taa) :: Nil else Nil;
                let blur = if (t#shutter > 0.0)
                    make(PostStack.sceneName(), if (List.isEmpty(taa)) force specs#blur else force specs#blurAfterTaa) :: Nil else Nil;
                first :: List.append(taa,blur)
            case _ => scene :: Nil
        }

    pub def k(v: Float64): Field = Field.Const(v)
    pub def p(name: String): Field = Field.Param({ name = name })
    pub def add(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Add, a = a, b = b })
    pub def sub(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Sub, a = a, b = b })
    pub def mul(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Mul, a = a, b = b })
    pub def maxF(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Max, a = a, b = b })
    pub def minF(a: Field, b: Field): Field = Field.Bin({ op = BinOp.Min, a = a, b = b })
    def linear(f: Field): Field = Field.Sampler({ filter = ShaderDoc.FilterMode.Linear, of = f })
    pub def rgbOf(r: Field, g: Field, b: Field): Out = Out.Fill({ shade = Shade.Rgb({ r = r, g = g, b = b }), alpha = k(1.0) })

    def copySpec(source: String): ShaderDoc.Spec =
        let t = chan -> Field.Tex({ name = source, chan = chan });
        { name = "ps_copy:${source}", cycleRate = 0.0, bindings = Nil, out = rgbOf(t(TexChan.R), t(TexChan.G), t(TexChan.B)) }

    /// 場面の値を線形へ戻して写す面（ぼかした場面の元）。
    def linearSpec(source: String): ShaderDoc.Spec =
        let t = chan -> toLinear(Field.Tex({ name = source, chan = chan }));
        { name = "ps_linear", cycleRate = 0.0, bindings = Nil, out = rgbOf(t(TexChan.R), t(TexChan.G), t(TexChan.B)) }

    /// 明るい所: 元を 13 点で縮め（Karis の重み）、Luminance なら明るさが threshold から threshold + smoothness の間でなめらかに 0 → 1 で残す。
    /// toLin = 線形へ戻してから縮める。reach = 13 点の間隔（元のテクセルの数）。
    // WhyNot: Pass の元を threshold で切らない — 光る物だけの Pass は光らせたい物しか持たないので、切ると暗い灯りがにじまなくなるだけ。
    // WhyNot: Pass の元に gain を持たない — 倍率は最後に strength が掛かるので同じ絵になり、8 bit で作り直された環境では gain を掛けた所が 1 で切られる。
    def brightSpec(current: String, toLin: Bool, reach: Float64, b: Bloom): ShaderDoc.Spec =
        let (source, keep) = match b#source {
            case BloomSource.Luminance => (current, Some((b#threshold, b#threshold + Float64.max(0.01, b#smoothness))))
            case BloomSource.Pass(p)   => (p#name, None)
        };
        let down = downBindings(source, toLin, reach, true);
        let kept = keep |> Option.map(lohi -> ("over", Field.Smoothstep({ lo = fst(lohi), hi = snd(lohi), of = PostProcess.luma709(Field.Ref("dn_r"), Field.Ref("dn_g"), Field.Ref("dn_b")) })) :: Nil)
            |> Option.getWithDefault(Nil);
        let out = c -> if (List.isEmpty(kept)) Field.Ref("dn_${chanName(c)}") else mul(Field.Ref("dn_${chanName(c)}"), Field.Ref("over"));
        { name = brightPass(), cycleRate = 0.0, bindings = List.append(down, kept), out = rgbOf(out(TexChan.R), out(TexChan.G), out(TexChan.B)) }

    /// 1 段縮める面（13 点・重みは Jimenez の 0.5 と 0.125 × 4）。
    def downSpec(name: String, source: String): ShaderDoc.Spec =
        { name = name, cycleRate = 0.0, bindings = downBindings(source, false, 1.0, false),
          out = rgbOf(Field.Ref("dn_r"), Field.Ref("dn_g"), Field.Ref("dn_b")) }

    /// 1 段戻す面: 深い段（wide）を 1-2-1 の 9 点のテントで広げ、同じ大きさの段（sharp）と spread で混ぜる。
    def upSpec(name: String, sharp: String, wide: String, spread: Float64): ShaderDoc.Spec =
        let tent = c -> mul(k(1.0 / 16.0), sumOf(tentPoints() |> List.map(pt -> { let (dx, dy, w) = pt; mul(k(w), tapAt(wide, false, 1.0, (dx, dy), c)) })));
        let mixed = c -> Field.Mix({ a = linear(Field.Tex({ name = sharp, chan = c })), b = tent(c), t = spread });
        { name = name, cycleRate = 0.0, bindings = Nil, out = rgbOf(mixed(TexChan.R), mixed(TexChan.G), mixed(TexChan.B)) }

    /// 13 点の位置（元のテクセルの数・縮めた 1 画素の真ん中から）。
    def downPoints(): Vector[(Float64, Float64)] = Vector#{
        (-2.0, -2.0), (0.0, -2.0), (2.0, -2.0), (-1.0, -1.0), (1.0, -1.0), (-2.0, 0.0), (0.0, 0.0),
        (2.0, 0.0), (-1.0, 1.0), (1.0, 1.0), (-2.0, 2.0), (0.0, 2.0), (2.0, 2.0)
    }

    /// 13 点を 4 点ずつ 5 つの箱に分けた添字と重み（真ん中の箱 0.5・四隅の箱 0.125）。
    def downBoxes(): List[(Float64, List[Int32])] =
        (0.5, 3 :: 4 :: 8 :: 9 :: Nil) :: (0.125, 0 :: 1 :: 5 :: 6 :: Nil) :: (0.125, 1 :: 2 :: 6 :: 7 :: Nil)
            :: (0.125, 5 :: 6 :: 10 :: 11 :: Nil) :: (0.125, 6 :: 7 :: 11 :: 12 :: Nil) :: Nil

    def tentPoints(): List[(Float64, Float64, Float64)] =
        (-1.0, -1.0, 1.0) :: (0.0, -1.0, 2.0) :: (1.0, -1.0, 1.0) :: (-1.0, 0.0, 2.0) :: (0.0, 0.0, 4.0)
            :: (1.0, 0.0, 2.0) :: (-1.0, 1.0, 1.0) :: (0.0, 1.0, 2.0) :: (1.0, 1.0, 1.0) :: Nil

    /// 13 点で縮めた色を dn_r・dn_g・dn_b に置く束。karis = 箱ごとに 1 / (1 + 明るさ) を重みに掛けて、1 画素の高い明るさが弾けるのを抑える（Karis の平均）。
    /// 1 点の r・g・b は同じ式の読みなので、GLSL・WGSL では 1 回の texture にまとまる（ShaderGen が同じ読みを変数へ出す）。
    def downBindings(source: String, toLin: Bool, reach: Float64, karis: Bool): List[(String, Field)] =
        let tap = (i: Int32, c: TexChan) -> Field.Ref("dn_t${Int32.toString(i)}${chanName(c)}");
        let taps = Vector.toList(Vector.mapWithIndex((i, pt) -> rgbChans() |> List.map(c -> ("dn_t${Int32.toString(i)}${chanName(c)}", tapAt(source, toLin, reach, pt, c))), downPoints()))
            |> List.flatten;
        let boxes = List.zip(List.range(0, 5), downBoxes());
        let box = (n: Int32, c: TexChan) -> Field.Ref("dn_b${Int32.toString(n)}${chanName(c)}");
        let boxAverages = boxes |> List.flatMap(nb -> { let (n, (_, idx)) = nb; rgbChans() |> List.map(c -> ("dn_b${Int32.toString(n)}${chanName(c)}", mul(k(0.25), sumOf(List.map(i -> tap(i, c), idx))))) });
        let weightOf = (n: Int32, w: Float64) -> if (karis) mul(k(w), Field.Bin({ op = BinOp.Div, a = k(1.0), b = add(k(1.0), PostProcess.luma709(box(n, TexChan.R), box(n, TexChan.G), box(n, TexChan.B))) })) else k(w);
        let weights = boxes |> List.map(nb -> { let (n, (w, _)) = nb; ("dn_w${Int32.toString(n)}", weightOf(n, w)) });
        let weight = (n: Int32) -> Field.Ref("dn_w${Int32.toString(n)}");
        let total = sumOf(List.map(nb -> weight(fst(nb)), boxes));
        let colors = rgbChans() |> List.map(c -> ("dn_${chanName(c)}", Field.Bin({ op = BinOp.Div, a = sumOf(List.map(nb -> mul(weight(fst(nb)), box(fst(nb), c)), boxes)), b = total })));
        List.flatten(taps :: boxAverages :: weights :: colors :: Nil)

    /// source を、今の uv から元のテクセルで (dx, dy) × reach だけずらした所で Linear に読む。
    def tapAt(source: String, toLin: Bool, reach: Float64, at: (Float64, Float64), chan: TexChan): Field =
        let (dx, dy) = at;
        let texel = (axis: Axis) -> Field.Bin({ op = BinOp.Div, a = k(reach), b = Field.TexSize({ name = source, axis = axis }) });
        let t = linear(Field.Shift({ dx = mul(k(dx), texel(Axis.U)), dy = mul(k(dy), texel(Axis.V)), of = Field.Tex({ name = source, chan = chan }) }));
        if (toLin) toLinear(t) else t

    def rgbChans(): List[TexChan] = TexChan.R :: TexChan.G :: TexChan.B :: Nil

    def chanName(c: TexChan): String = match c {
        case TexChan.R => "r"
        case TexChan.G => "g"
        case TexChan.B => "b"
        case TexChan.A => "a"
    }

    pub def sumOf(xs: List[Field]): Field = match xs {
        case x :: rest => List.foldLeft(add, x, rest)
        case Nil       => k(0.0)
    }

    /// Physical のみ。円盤に等面積で点を置き、線形 HDR の明部を最大 4 倍まで重く読む。
    /// 3 色に同じ重みを使い、重みの合計で割るので一様な面の明るさ・色は変わらない。
    def lensSpec(aspect: Float64, src: String, radius: Float64, taps: Int32): ShaderDoc.Spec =
        let count = ShaderDoc.blurTaps(taps);
        let ids = List.range(0, count);
        let samples = ids |> List.flatMap(i -> {
            let t = Int32.toFloat64(i);
            let r = if (count == 1) 0.0 else radius * Num.sqrt((t + 0.5) / Int32.toFloat64(count));
            let angle = t * 2.39996323;
            let read = c -> linear(Field.Shift({ dx = k(Num.cos(angle) * r / aspect), dy = k(Num.sin(angle) * r),
                                                  of = Field.Tex({ name = src, chan = c }) }));
            let peak = maxF(Field.Ref("lr${i}"), maxF(Field.Ref("lg${i}"), Field.Ref("lb${i}")));
            ("lr${i}", read(TexChan.R)) :: ("lg${i}", read(TexChan.G)) :: ("lb${i}", read(TexChan.B)) ::
            ("lw${i}", add(k(1.0), minF(k(3.0), maxF(k(0.0), sub(peak, k(0.7)))))) :: Nil
        });
        let total = sumOf(List.map(i -> Field.Ref("lw${i}"), ids));
        let mix = c -> Field.Bin({ op = BinOp.Div, a = sumOf(List.map(i -> mul(Field.Ref("l${c}${i}"), Field.Ref("lw${i}")), ids)), b = Field.Ref("lsum") });
        { name = "ps_lens", cycleRate = 0.0, bindings = List.append(samples, ("lsum", total) :: Nil), out = rgbOf(mix("r"), mix("g"), mix("b")) }

    /// 前の Pass を Linear で読んでぼかし、そのまま写す面（ぼかした場面とブルームの 2 段で共用）。
    def blurSpec(aspect: Float64, name: String, src: String, radius: Float64, taps: Int32): ShaderDoc.Spec =
        let b = chan -> linear(Field.TexBlur({ name = src, chan = chan, radius = { x = radius / aspect, y = radius },
                                               taps = ShaderDoc.blurTaps(taps), amount = k(1.0) }));
        { name = "ps_blur_${name}", cycleRate = 0.0, bindings = Nil, out = rgbOf(b(TexChan.R), b(TexChan.G), b(TexChan.B)) }

    /// 本編の面: 場面（奥行きでぼかした物）にブルームを足し、色を仕上げ、ビネットを掛け、露出と曲線で表示の値にする。
    def mainSpec(aspect: Float64, current: String, f: Fields, dynamicGrade: Bool, focus: Option[Focus]): ShaderDoc.Spec =
        let scene = (chan: TexChan) -> if (isLinear(f#viewTransform)) toLinear(Field.Tex({ name = current, chan = chan })) else Field.Tex({ name = current, chan = chan });
        let sharp = (chan: TexChan) -> match focus {
            case Some(_) => Field.Blend({ a = scene(chan), b = linear(Field.Tex({ name = softPass(), chan = chan })), by = Field.Ref("ps_blurAmount") })
            case None    => scene(chan)
        };
        let bloomed = (chan: TexChan) -> match f#bloom {
            case Some(_) => add(sharp(chan), mul(p("ps_bloom"), linear(Field.Tex({ name = bloomPass(), chan = chan }))))
            case None    => sharp(chan)
        };
        let vignetted = (x: Field) -> match f#vignette {
            case Some(_) => mul(x, Field.Ref("ps_vig"))
            case None    => x
        };
        let focusBindings = focus |> Option.map(fo -> ("ps_depth", fo#depth) :: ("ps_blurAmount", fo#amount) :: Nil)
            |> Option.getWithDefault(Nil);
        let vigBindings = f#vignette |> Option.map(v -> ("ps_vig", vignetteField(aspect, v)) :: Nil) |> Option.getWithDefault(Nil);
        let colorBindings = match f#colorGrade {
            case Some(c) =>
                ("ps_r0", bloomed(TexChan.R)) :: ("ps_g0", bloomed(TexChan.G)) :: ("ps_b0", bloomed(TexChan.B))
                    :: List.append(gradeBindings(c, dynamicGrade, Field.Ref("ps_r0"), Field.Ref("ps_g0"), Field.Ref("ps_b0")),
                                   ("ps_r", vignetted(Field.Ref("ps_cr"))) :: ("ps_g", vignetted(Field.Ref("ps_cg"))) :: ("ps_b", vignetted(Field.Ref("ps_cb"))) :: Nil)
            case None =>
                ("ps_r", vignetted(bloomed(TexChan.R))) :: ("ps_g", vignetted(bloomed(TexChan.G))) :: ("ps_b", vignetted(bloomed(TexChan.B))) :: Nil
        };
        let mapped = mappedBindings(f#viewTransform);
        { name = "ps_main", cycleRate = 0.0,
          bindings = List.flatten(focusBindings :: vigBindings :: colorBindings :: mapped :: Nil),
          out = outOf(f, focus) }

    /// ビネットの重み（1 = そのまま）。
    def vignetteField(aspect: Float64, v: Vignette): Field =
        sub(k(1.0), mul(p("ps_vignette"), Field.Smoothstep({ lo = v#inner, hi = v#outer,
            of = Field.RadialAspect({ cx = v#center#x, cy = v#center#y, aspect = aspect }) })))

    /// ps_tr・ps_tg・ps_tb に、露出を掛けて曲線で表示の値にした色を置く。
    // WhyNot: PostProcess.tonemappedWith を使わない — 露出を Const で書き込むので、毎コマ露出を動かすと描き手が program を作り直す。
    def mappedBindings(v: ViewTransform): List[(String, Field)] =
        let ref = Field.Ref;
        let exposed = (ch: String) -> mul(ref(ch), p("ps_exposure"));
        match v {
            case ViewTransform.Standard =>
                ("ps_tr", toSrgb(exposed("ps_r"))) :: ("ps_tg", toSrgb(exposed("ps_g"))) :: ("ps_tb", toSrgb(exposed("ps_b"))) :: Nil
            case ViewTransform.KhronosNeutral =>
                ("ps_er", exposed("ps_r")) :: ("ps_eg", exposed("ps_g")) :: ("ps_eb", exposed("ps_b"))
                    :: List.append(neutralBindings(), ("ps_tr", toSrgb(ref("ps_nr"))) :: ("ps_tg", toSrgb(ref("ps_ng"))) :: ("ps_tb", toSrgb(ref("ps_nb"))) :: Nil)
            case ViewTransform.AgX =>
                ("ps_agx_exposed_r", exposed("ps_r")) :: ("ps_agx_exposed_g", exposed("ps_g")) :: ("ps_agx_exposed_b", exposed("ps_b"))
                    :: List.append(agxBindings(), ("ps_tr", toSrgb(ref("ps_agx_out_r"))) :: ("ps_tg", toSrgb(ref("ps_agx_out_g"))) :: ("ps_tb", toSrgb(ref("ps_agx_out_b"))) :: Nil)
            case ViewTransform.AcesNarkowicz(a) =>
                let curve = (ch: String) -> PostProcess.tonemapCurve(PostProcess.Tonemap.AcesFitted, a#whitePoint, maxF(exposed(ch), k(0.0)));
                ("ps_tr", curve("ps_r")) :: ("ps_tg", curve("ps_g")) :: ("ps_tb", curve("ps_b")) :: Nil
        }

    /// 3 つの binding（ps_<stage>_r・_g・_b）に、行列 m（行ごと）を ps_<source>_r・_g・_b に掛けた値を置く。
    def matrixBindings(stage: String, source: String, m: List[(Float64, Float64, Float64)]): List[(String, Field)] =
        let ref = Field.Ref;
        let row = (r: (Float64, Float64, Float64)) -> {
            let (a, b, c) = r;
            add(add(mul(k(a), ref("${source}_r")), mul(k(b), ref("${source}_g"))), mul(k(c), ref("${source}_b")))
        };
        List.zip("r" :: "g" :: "b" :: Nil, m) |> List.map(e -> ("${stage}_${fst(e)}", row(snd(e))))

    /// 3 つの binding に、ps_<source> の成分ごとに f を掛けた値を置く。
    def perChannel(stage: String, source: String, f: Field -> Field): List[(String, Field)] =
        ("r" :: "g" :: "b" :: Nil) |> List.map(ch -> ("${stage}_${ch}", f(Field.Ref("${source}_${ch}"))))

    /// AgX の Base。ps_agx_exposed_r・_g・_b（露出を掛けた線形の sRGB）から ps_agx_out_r・_g・_b（線形の sRGB）を作る。
    /// Rec.2020 へ移し、色を少し内へ寄せ（inset）、log2 で中間の灰色の −10〜+6.5 stop を 0..1 に詰め、S 字の曲線（中間の灰色で傾き 2.4・
    /// 両端は 1.5 乗の双曲線で 0 と 1 に寄る）を掛け、2.4 乗で線形へ戻し、色を外へ戻して（outset）sRGB へ戻す。
    /// inset・outset の行列は three.js（MIT）と Filament（Apache-2.0）が公開している AgX の行列。
    def agxBindings(): List[(String, Field)] =
        let lo = -12.47393;
        let hi = 4.026069;
        List.flatten(
            matrixBindings("ps_agx_rec2020", "ps_agx_exposed", agxFromSrgb())
                :: matrixBindings("ps_agx_inset", "ps_agx_rec2020", agxInset())
                :: perChannel("ps_agx_log", "ps_agx_inset", x -> Field.Un({ op = UnOp.Sat, of = mul(sub(Field.Un({ op = UnOp.Log2, of = x }), k(lo)), k(1.0 / (hi - lo))) }))
                :: perChannel("ps_agx_curve", "ps_agx_log", agxCurve(lo, hi))
                :: perChannel("ps_agx_linear", "ps_agx_curve", x -> Field.Pow({ of = x, p = 2.4 }))
                :: matrixBindings("ps_agx_outset", "ps_agx_linear", agxOutset())
                :: matrixBindings("ps_agx_out", "ps_agx_outset", agxToSrgb())
                :: Nil)

    /// AgX の S 字の曲線（0..1 → 0..1）。中間の灰色（0.18）の位置で 0.18^(1/2.4) を通り、そこでの傾きが 2.4。
    /// 両側は t / (1 + |t|^1.5)^(1/1.5) の形で、0 と 1 にちょうど届くよう倍率を決める。
    def agxCurve(lo: Float64, hi: Float64): Field -> Field = x -> {
        let slope = 2.4;
        let power = 1.5;
        let xp = (Num.log(0.18) / Num.log(2.0) - lo) / (hi - lo);
        let yp = Float64.pow(base = 0.18, 1.0 / 2.4);
        let side = (xs: Float64, ys: Float64) -> {
            let u = Float64.pow(base = Float64.pow(base = slope * xs / ys, power) - 1.0, 1.0 / power);
            let scale = slope * xs / u;
            let w = mul(sub(x, k(xp)), k(slope / scale));
            add(k(yp), mul(k(scale), Field.Bin({ op = BinOp.Div, a = w,
                b = Field.Pow({ of = add(k(1.0), Field.Pow({ of = Field.Un({ op = UnOp.Abs, of = w }), p = power })), p = 1.0 / power }) })))
        };
        Field.Blend({ a = side(xp, yp), b = side(1.0 - xp, 1.0 - yp), by = Field.Bin({ op = BinOp.Step, a = k(xp), b = x }) })
    }

    def agxFromSrgb(): List[(Float64, Float64, Float64)] =
        (0.6274040, 0.3292820, 0.0433136) :: (0.0690970, 0.9195400, 0.0113612) :: (0.0163916, 0.0880132, 0.8955950) :: Nil

    def agxToSrgb(): List[(Float64, Float64, Float64)] =
        (1.6604910, -0.5876411, -0.0728499) :: (-0.1245505, 1.1328999, -0.0083494) :: (-0.0181508, -0.1005789, 1.1187297) :: Nil

    def agxInset(): List[(Float64, Float64, Float64)] =
        (0.856627153315983, 0.0951212405381588, 0.0482516061458583)
            :: (0.137318972929847, 0.761241990602591, 0.101439036467562)
            :: (0.11189821299995, 0.0767994186031903, 0.811302368396859) :: Nil

    def agxOutset(): List[(Float64, Float64, Float64)] =
        (1.1271005818144368, -0.11060664309660323, -0.016493938717834573)
            :: (-0.1413297634984383, 1.157823702216272, -0.016493938717834257)
            :: (-0.14132976349843826, -0.11060664309660294, 1.2519364065950405) :: Nil

    /// Khronos PBR Neutral（Khronos の仕様の式）。ps_er・ps_eg・ps_eb（露出を掛けた線形の値）から ps_nr・ps_ng・ps_nb（線形の値）を作る。
    /// 一番暗い成分で暗い所を少し沈め、一番明るい成分が 0.76 を超えたら肩で 1 へ寄せ、寄せた分だけ白へ近づける。
    def neutralBindings(): List[(String, Field)] =
        let ref = Field.Ref;
        let start = 0.8 - 0.04;
        let d = 1.0 - start;
        let lo = minF(ref("ps_er"), minF(ref("ps_eg"), ref("ps_eb")));
        let offset = Field.Blend({ a = k(0.04), b = sub(ref("ps_lo"), mul(k(6.25), mul(ref("ps_lo"), ref("ps_lo")))),
                                   by = Field.Bin({ op = BinOp.Step, a = ref("ps_lo"), b = k(0.08) }) });
        let peak = maxF(ref("ps_kr"), maxF(ref("ps_kg"), ref("ps_kb")));
        let newPeak = sub(k(1.0), Field.Bin({ op = BinOp.Div, a = k(d * d), b = add(ref("ps_pk"), k(d - start)) }));
        let toWhite = sub(k(1.0), Field.Bin({ op = BinOp.Div, a = k(1.0), b = add(mul(k(0.15), sub(ref("ps_pk"), ref("ps_np"))), k(1.0)) }));
        let compressed = (ch: String) -> Field.Blend({ a = mul(ref(ch), Field.Bin({ op = BinOp.Div, a = ref("ps_np"), b = ref("ps_pk") })), b = ref("ps_np"), by = ref("ps_wh") });
        let pick = (ch: String) -> Field.Blend({ a = ref(ch), b = compressed(ch), by = Field.Bin({ op = BinOp.Step, a = k(start), b = ref("ps_pk") }) });
        ("ps_lo", lo) :: ("ps_off", offset)
            :: ("ps_kr", sub(ref("ps_er"), ref("ps_off"))) :: ("ps_kg", sub(ref("ps_eg"), ref("ps_off"))) :: ("ps_kb", sub(ref("ps_eb"), ref("ps_off")))
            :: ("ps_pk", peak) :: ("ps_np", newPeak) :: ("ps_wh", toWhite)
            :: ("ps_nr", pick("ps_kr")) :: ("ps_ng", pick("ps_kg")) :: ("ps_nb", pick("ps_kb")) :: Nil

    /// 面の出力（途中の絵を見る時はその絵）。
    def outOf(f: Fields, focus: Option[Focus]): Out =
        let ref = Field.Ref;
        match (f#debugView, f#bloom, focus) {
            case (DebugView.Scene, _, _)       => rgbOf(ref("ps_r"), ref("ps_g"), ref("ps_b"))
            case (DebugView.Bloom, Some(_), _) =>
                let t = chan -> linear(Field.Tex({ name = bloomPass(), chan = chan }));
                rgbOf(t(TexChan.R), t(TexChan.G), t(TexChan.B))
            case (DebugView.Depth, _, Some(_)) => rgbOf(ref("ps_depth"), ref("ps_depth"), ref("ps_depth"))
            // 3D の描き手が場面の色の代わりに mask の灰色を描いた場面の Pass を、曲線を掛けずに出す。
            case (DebugView.AmbientOcclusion, _, _) if Option.nonEmpty(f#ambientOcclusion) =>
                let t = chan -> Field.Tex({ name = PostStack.sceneName(), chan = chan });
                rgbOf(t(TexChan.R), t(TexChan.G), t(TexChan.B))
            case _                             => finalOut(f#viewTransform)
        }

    /// 仕上がりの色（AcesNarkowicz は曲線の後に 0..1 の色の彩度を足す）。
    def finalOut(v: ViewTransform): Out =
        let (r, g, b) = (Field.Ref("ps_tr"), Field.Ref("ps_tg"), Field.Ref("ps_tb"));
        match v {
            case ViewTransform.AcesNarkowicz(a) if a#saturationAfter != 0.0 =>
                let lum = PostProcess.luma709(r, g, b);
                let graded = (c: Field) -> add(lum, mul(sub(c, lum), p("ps_satAfter")));
                rgbOf(graded(r), graded(g), graded(b))
            case _ => rgbOf(r, g, b)
        }

    // ── 色の仕上げ（Blender の Color Balance の Lift / Gamma / Gain と、Hue/Saturation/Value の Saturation） ──

    /// 線形の値 → sRGB の曲線で縮めた値（負は 0）。
    pub def toSrgb(c: Field): Field =
        let lin = mul(c, k(12.92));
        let curved = sub(mul(k(1.055), Field.Pow({ of = c, p = 1.0 / 2.4 })), k(0.055));
        Field.Blend({ a = maxF(lin, k(0.0)), b = curved, by = Field.Bin({ op = BinOp.Step, a = k(0.0031308), b = c }) })

    /// sRGB の曲線で縮めた値 → 線形の値（負は 0）。
    pub def toLinear(c: Field): Field =
        let lin = mul(c, k(1.0 / 12.92));
        let curved = Field.Pow({ of = mul(add(c, k(0.055)), k(1.0 / 1.055)), p = 2.4 });
        Field.Blend({ a = maxF(lin, k(0.0)), b = curved, by = Field.Bin({ op = BinOp.Step, a = k(0.04045), b = c }) })

    /// ps_cr・ps_cg・ps_cb に仕上げた色を置く（temperature と contrast は lift の前）。lift・gain は sRGB の曲線の上で掛け（Blender の式どおり 1 往復する）、gamma は線形へ戻した後の累乗。
    /// saturation は HSV の S への掛け算と同じ（一番明るい成分を保ち、ほかを近づける・遠ざける。S が 1 を超える所で止める）。
    def gradeBindings(c: ColorGrade, dynamicGrade: Bool, r0: Field, g0: Field, b0: Field): List[(String, Field)] =
        let balanced = if (c#temperature == 0.0) Nil else {
            let row = (i: Int32) -> maxF(k(0.0), add(add(mul(p("ps_wb${i * 3}"), r0), mul(p("ps_wb${i * 3 + 1}"), g0)), mul(p("ps_wb${i * 3 + 2}"), b0)));
            ("ps_wbr", row(0)) :: ("ps_wbg", row(1)) :: ("ps_wbb", row(2)) :: Nil
        };
        let (r1, g1, b1) = if (c#temperature == 0.0) (r0, g0, b0) else (Field.Ref("ps_wbr"), Field.Ref("ps_wbg"), Field.Ref("ps_wbb"));
        // WhyNot: 0.5 を軸にしない — 線形の値の中間の灰は 0.18 で、0.5 を軸にすると暗い場面ほど全体が沈む。
        // WhyNot: ゼロを通るたびに式を外すと、境界でパイプラインを作り直す。
        let skip = not dynamicGrade and c#contrast == 0.0;
        let contrasted = if (skip) Nil else {
            let one = (x: Field) -> {
                let base = mul(x, k(1.0 / 0.18));
                if (not dynamicGrade) mul(k(0.18), Field.Pow({ of = base, p = spreadOf(c) })) else
                    Field.Blend({ a = x, b = mul(k(0.18), Field.Bin({ op = BinOp.PowPositive, a = base, b = p("ps_spread") })), by = p("ps_applyContrast") })
            };
            ("ps_ctr", one(r1)) :: ("ps_ctg", one(g1)) :: ("ps_ctb", one(b1)) :: Nil
        };
        let (r, g, b) = if (skip) (r1, g1, b1) else (Field.Ref("ps_ctr"), Field.Ref("ps_ctg"), Field.Ref("ps_ctb"));
        List.flatten(balanced :: contrasted :: balanceBindings(c, dynamicGrade, r, g, b) :: Nil)

    def balanceBindings(c: ColorGrade, dynamicGrade: Bool, r: Field, g: Field, b: Field): List[(String, Field)] =
        // WhyNot: lift・gamma・gain が全部 1 の時も 1 往復の式を通さない — 画素ごとに sRGB の曲線を 2 回と累乗を 3 回払い、saturation だけの preset でスマホが重い。
        let neutralBalance = not dynamicGrade and isNeutralBalance(c);
        let one = (x: Field, lift: Float64, gamma: Float64, gain: Float64, channel: String) -> if (neutralBalance) x else {
            let y = maxF(mul(add(mul(sub(toSrgb(x), k(1.0)), k(2.0 - lift)), k(1.0)), if (dynamicGrade) p(channel) else k(gain)), k(0.0));
            let corrected = Field.Pow({ of = toLinear(y), p = if (gamma <= 0.0) 1000000.0 else 1.0 / gamma });
            if (dynamicGrade) Field.Blend({ a = x, b = corrected, by = p("ps_applyBalance") }) else corrected
        };
        let mx = maxF(Field.Ref("ps_lr"), maxF(Field.Ref("ps_lg"), Field.Ref("ps_lb")));
        let mn = minF(Field.Ref("ps_lr"), minF(Field.Ref("ps_lg"), Field.Ref("ps_lb")));
        let limit = Field.Bin({ op = BinOp.Div, a = Field.Ref("ps_mx"), b = maxF(sub(Field.Ref("ps_mx"), mn), k(0.000001)) });
        let toward = (ch: String) -> sub(Field.Ref("ps_mx"), mul(Field.Ref("ps_sk"), sub(Field.Ref("ps_mx"), Field.Ref(ch))));
        ("ps_lr", one(r, c#lift#r, c#gamma#r, c#gain#r, "ps_gainR")) :: ("ps_lg", one(g, c#lift#g, c#gamma#g, c#gain#g, "ps_gainG")) :: ("ps_lb", one(b, c#lift#b, c#gamma#b, c#gain#b, "ps_gainB"))
            :: ("ps_mx", mx) :: ("ps_sk", minF(p("ps_saturation"), limit))
            :: ("ps_cr", toward("ps_lr")) :: ("ps_cg", toward("ps_lg")) :: ("ps_cb", toward("ps_lb")) :: Nil
}
