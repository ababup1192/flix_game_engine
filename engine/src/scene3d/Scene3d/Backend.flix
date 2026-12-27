/// 描画バックエンドと診断ツールが共有する判定と計算。ゲームは Scene3d で場面を組むだけでよい。
pub mod Scene3d.Backend {
    use Scene3d.{BillboardFields, DirectionalLight, EnvironmentBox, EnvironmentMap, Instance3d, InstanceFields, Lightmap, MaterialFields, PreloadVariant, Scene3dCmd, Sky3d, SkyBasis, SpotLight, SunShadowSetup}
    use Scene3d.{environmentMapFieldsOf, instanceFieldsOf, materialFieldsOf, maxPointLights, skyFieldsOf, staticGroupFieldsOf}
    use Scene3d.Internal.Instances.worldBoundsOfFields

    /// スポットの円錐の縁の cos（GL と CPU が同じ物を使う）。cone = smoothstep(outerCos, innerCos, dot(−l, スポットの向き))。
    /// outerCos = cos(fovY / 2)・innerCos = cos(innerFovY / 2)。innerFovY は fovY より大きければ fovY に、
    /// 0 未満と NaN は 0 に直す。None は fovY × 0.8。
    /// 内と外が同じ cos になる時は innerCos に 1e-6 を足す（GLSL の smoothstep は両端が同じだと値が決まらない）。
    pub def spotConeOf(spot: SpotLight): { outerCos = Float64, innerCos = Float64 } = Scene3d.Internal.SpotLights.coneOf(spot)

    /// 描く時に使う太陽（使える時だけ Some。direction は長さ 1 にした光の進む向き）。GL・CPU・描き出しの鍵はこれだけを読む。
    /// 向きの長さが 0 か有限でない・intensity が 0 以下か有限でない・色が黒の時は None（太陽なしと同じ。影の地図も描かない）。
    pub def directionalLightOf(scene: Scene3dCmd): Option[DirectionalLight] =
        scene#directionalLight |> Option.filter(l -> Option.isEmpty(Scene3d.Internal.SunShadow.problemOf(l)))
            |> Option.map(l -> { direction = Vec3.normalized(l#direction) | l })

    /// 太陽を使わない理由（1 行）。使える時と、太陽が無い時は None。毎コマ通るので、呼ぶ側が鍵（"@sun:direction"）ごとに初回 1 回だけ出す
    /// （GL は warnSceneOnce・CPU の描き出しも同じ文面）。
    // WhyNot: 純粋な関数の中で Log.warnThen を使わない — 毎コマ通る道で初回だけを覚えられない。
    pub def directionalLightWarning(scene: Scene3dCmd): Option[String] =
        scene#directionalLight |> Option.flatMap(Scene3d.Internal.SunShadow.problemOf)

    /// 太陽の光（directionalLightOf の値）が、点から光源へ向かう向き（長さ 1）と、線形の量にした color × intensity。GL の uniform と CPU の引数に同じ値を入れる。
    pub def sunTermsOf(l: DirectionalLight): { toward = Vec3.Vec3, color = Vec3.Vec3 } =
        let c = Texture3d.srgbToLinearColor(l#color);
        { toward = Vec3.mul(l#direction, -1.0), color = Vec3.v3(c#r * l#intensity, c#g * l#intensity, c#b * l#intensity) }

    /// 太陽の影の地図の約束（GL と CPU で同じ。スポットの shadowMatrix の判定 1〜4 と同じ読み方で、行列だけ正射影）:
    ///   箱の横: カメラの視錐台のうち、目の前の向きの奥行き d が near..D（D = min(distance, far)）の部分の 8 つの角を囲む球。
    ///     k = sqrt(1 + aspect²) × tan(fovY / 2)・k² ≥ (D − near) / (D + near) なら 中心 = 目 + 前 × D・r = D × k、
    ///     ほかは 中心 = 目 + 前 × (D + near) / 2 × (1 + k²)・r = sqrt((D − near)² + 2 (D² + near²) k² + (D + near)² k⁴) / 2。
    ///     r はカメラの向きに依らない（回しても地図の幅が変わらない）。
    ///   箱の奥行き: 光の向きに 球の中心の奥行き − r − casterReach（光の側へ延ばす）から 球の中心の奥行き + r まで。
    ///   丸め: 地図の 1 画素の幅 = 2r / mapSize。光の空間（光の向きの軸・原点は world の原点）での球の中心の x・y を floor(c / 幅) × 幅 に。
    ///     カメラを動かしても world の点が地図の画素の中で動かない（ちらつかない）。太陽の向きを毎コマ変える場面は、軸が回るのでちらつく。
    ///   判定: 点を normalShift だけ法線へずらして matrix で写し、NDC の x・y が −1..1 の外なら影にしない。z × 0.5 + 0.5 − depthBias が地図の値以下なら照らされる。
    ///   薄め: カメラの前の向きの深さ d で fade = clamp01((distance − d) / fadeWidth)。受ける点の光の量に 1 − strength × fade × (1 − 照らされる割合) を掛ける。
    /// Output.Depth・置いた物の無い場面・mapSize が 0 以下・太陽を使えない時・distance が near 以下の時は None。
    pub def directionalShadowOf(scene: Scene3dCmd): Option[SunShadowSetup] = Scene3d.Internal.SunShadow.directionalShadowOf(scene)

    /// 材質の絵を段の数 textureLevels の絵で読む時の段の数（GL の uniform・WebGPU の values・CPU の描き手が同じ数を使う）。
    pub def materialMipLevelsOf(m: MaterialFields, textureLevels: Int32): Int32 = Int32.min(textureLevels, m#maxMipLevels)

    /// 材質 m が読む絵の (名前, 補間) の組（ShaderDoc.materialTexReads と同じ並び・上限で切る前）。材質の値ごとに 1 回だけ数える。
    pub def materialTexReadsOf(m: MaterialFields): List[(String, ShaderDoc.FilterMode)] = force m#texReads

    /// 材質 m の Field.Param の名前 name に渡す値。材質の値 → 場面の値 shared（Scene3dCmd#shaderParams）→ 0 の順（3 つの描き手が同じ物を呼ぶ）。
    pub def paramOf(name: String, m: MaterialFields, shared: Map[String, Float64]): Float64 = match Map.get(name, m#params) {
        case Some(v) => v
        case None    => Map.getWithDefault(name, 0.0, shared)
    }

    /// 描き手が uCutout に入れる値: cutout なら境の α・cutout でなければ 0（GL・WebGPU・CPU の描き手が同じ値を使う）。
    pub def cutoutUniformOf(m: MaterialFields): Float64 = if (m#cutout) m#cutoutThreshold else 0.0

    /// cutoutThreshold の既定（Scene3d.material が入れる値）。
    pub def defaultCutoutThreshold(): Float64 = 0.5

    /// 材質の AO を描くか（AO の絵と metallicRoughness の両方を持つ）。真なら metallicRoughnessShade の b が AO の値（描き手は b を読む）。
    pub def hasMaterialOcclusion(f: MaterialFields): Bool = Option.nonEmpty(f#occlusion) and Option.nonEmpty(f#metallicRoughness)

    /// 描き手がクリアコートの段を描くか（withMetallicRoughness が付いていて、clearcoat の強さが 0 より大きい時だけ真）。
    pub def hasClearcoat(m: MaterialFields): Bool =
        Option.nonEmpty(m#metallicRoughnessShade) and match m#clearcoat {
            case Some(c) => c#strength > 0.0
            case None    => false
        }

    /// 描き手が uClearcoat に入れる値 (strength, roughness)（GL・WebGPU・CPU の描き手が同じ値を使う）。
    pub def clearcoatUniformOf(m: MaterialFields): (Float64, Float64) = match m#clearcoat {
        case Some(c) => (c#strength, c#roughness)
        case None    => (0.0, 0.0)
    }

    /// 1 つの材質が読める (テクスチャ名, 補間) の組の上限（ShaderDoc.materialTexReads の並びの前から。法線マップは別枠）。
    /// 超えた組は描く時に 0 になり、材質ごとに 1 回知らせる（GL と CPU で同じ）。寸法だけを引く TexSize の名前も 1 組として数える（寸法は段 0 の数）。
    pub def maxMaterialTextures(): Int32 = 6

    /// 色の pass に描かない物か（ditherOpacity が 0 以下か 2 以上。影の地図には描く）。GL・WebGPU・CPU の描き手が同じ判定を使う。
    // WhyNot: 補いの判定の関数を増やさず、同じ口の値域を (1, 2] へ広げた — 3 つの描き手が呼ぶ口が 1 つのままで、読み忘れが起きない。
    pub def isDitheredOutFields(r: InstanceFields): Bool = r#ditherOpacity <= 0.0 or r#ditherOpacity >= 2.0

    /// 描き先の左上を 0 とする画素 (x, y) を、割合 opacity の物で残すか（GPU の frag の discard と同じ式）。
    /// opacity が 1 超なら補い（しきい値が opacity − 1 以上の画素を残す）。
    pub def ditherKeepsPixel(x: Int32, y: Int32, opacity: Float64): Bool =
        if (opacity > 1.0) Dither.bayer4(x, y) >= opacity - 1.0
        else opacity >= 1.0 or Dither.bayer4(x, y) < opacity

    /// skinningOf がジョイントの数の食い違いでバインドポーズへ落とす時の、知らせる 1 行（落とさない時は None）。
    /// 毎コマ通るので、呼ぶ側が形の contentHash ごとに初回 1 回だけ出す。
    // WhyNot: skinningOf の中で Log へ出さない — 純粋な関数は「初回だけ」を覚えられず、毎コマ同じ行が流れる。
    pub def skinningWarning(i: Instance3d): Option[String] = Scene3d.Internal.Instances.skinningWarning(i)

    /// 置いた物の、描く順を決める点（world の境界の真ん中。骨つきと頂点の無い形は world の原点）。
    pub def drawCenterOf(r: InstanceFields): Vec3.Vec3 =
        worldBoundsOfFields(r)
            |> Option.map(b -> Vec3.mul(Vec3.add(b#min, b#max), 0.5))
            |> Option.getWithDefault(Mat4.apply(r#world, Vec3.zero()))

    /// 半透明の物を描く順に並べる（drawCenterOf が目 eye から遠い順・同じ距離なら並びの前）。GL と CPU が同じ物を使う。
    /// fieldsOf = 要素から置いた物の中身を引く関数。
    pub def blendOrderOf(eye: Vec3.Vec3, fieldsOf: a -> InstanceFields, xs: List[a]): List[a] =
        xs |> Sort.sortStableBy(x -> 0.0 - Vec3.distanceSquared(drawCenterOf(fieldsOf(x)), eye))

    /// 半透明の材質（withAlphaBlend）が付いた置いた物か。
    pub def isBlendedFields(r: InstanceFields): Bool =
        r#material |> Option.exists(m -> materialFieldsOf(m)#blend)

    /// isOutsideFrustum の本体（置いた物の中身から。CPU の描き手が使う）。
    pub def isOutsideFrustumFields(f: Frustum.Frustum, r: InstanceFields): Bool = Scene3d.Internal.Instances.isOutsideFrustumFields(f, r)

    pub def isBeyondFog(eye: Vec3.Vec3, fogFar: Float64, i: Instance3d): Bool = Scene3d.Internal.Instances.isBeyondFog(eye, fogFar, i)

    /// スポットの影の地図を描く目の視錐台（縦横の比は 1）。目に見えない物も影は落とすので、影の地図はこちらで間引く。
    pub def shadowFrustumOf(spot: SpotLight): Frustum.Frustum =
        Camera3d.frustum(shadowCamera(spot), 1.0)

    /// lightmapOf の本体（置いた物の中身から。描き出しの鍵が使う）。
    pub def lightmapOfFields(f: InstanceFields): Option[Lightmap] = Scene3d.Internal.Instances.lightmapOfFields(f)

    /// 付けたのに使わない理由（1 行）。理由が重なる時は 1 行だけ（材質が無い → 骨つき → 2 本目の uv が無い → tex3d: でない の順）。
    /// 毎コマ通るので、呼ぶ側が名前ごとに初回 1 回だけ出す。
    /// 使える lightmap の uvRect が誤り（大きさが 0 以下・NaN・無限）なら、絵の全部で読んで最後にその 1 行。
    pub def lightmapWarning(i: Instance3d): Option[String] = Scene3d.Internal.Instances.lightmapWarning(i)

    /// 置いた物が読む絵の名前（材質の tex 場と emission・法線マップ・使える lightmap）。材質の絵の上限（maxMaterialTextures）で切らずに全部。
    /// 描き出しが読む絵の組・描き出しの鍵の絵の一覧は、これから数える。
    pub def textureNamesOf(i: Instance3d): List[String] =
        let fields = instanceFieldsOf(i);
        let fromMaterial = fields#material |> Option.toList |> List.flatMap(m -> {
            let f = materialFieldsOf(m);
            List.append(materialTexReadsOf(f) |> List.map(fst), f#normalMap |> Option.toList |> List.map(n -> n#texture))
        });
        List.append(fromMaterial, lightmapOfFields(fields) |> Option.toList |> List.map(lm -> lm#texture))

    /// 影の地図に描く時の板（size に shadowCasterScale を掛けた物）。描き手は影の地図にこの値を描く。
    pub def shadowCasterFieldsOf(f: BillboardFields): BillboardFields =
        { size = Vec2.v2(f#size#x * f#shadowCasterScale#x, f#size#y * f#shadowCasterScale#y) | f }

    /// 影の地図に描くビルボードの板の横の向き（長さ 1・水平）。toward = 点から太陽への向き・fallback = 太陽が真上の時の向き（カメラの right）。
    /// 太陽がカメラの後ろにある時にカメラの right と同じ向きになる（影の絵が見える絵と左右で合う）。
    // WhyNot: 太陽が前（逆光）の時にカメラの right へそろえ直さない — 光の側から見た板の絵は左右が返るのが本当の影の向きで、
    //   そろえ直すと太陽が真横を回る所で影の絵がぱっと左右に入れ替わる。
    pub def billboardShadowRightOf(toward: Vec3.Vec3, fallback: Vec3.Vec3): Vec3.Vec3 = Scene3d.Internal.Instances.billboardShadowRightOf(toward, fallback)

    /// 場面の太陽の影の地図に描くビルボードの板の横の向き（太陽の無い場面はカメラの right。roll は 0 として）。GL・WebGPU・CPU の描き手がこれ 1 つを読む。
    pub def billboardShadowRightOfScene(scene: Scene3dCmd): Vec3.Vec3 =
        // WhyNot: roll のあるカメラの right をそのまま使わない — 傾いた向きになり、影の板が地面に垂直に立たなくなる。
        let fallback = Camera3d.right({ roll = 0.0 | scene#camera });
        directionalLightOf(scene) |> Option.map(l -> billboardShadowRightOf(sunTermsOf(l)#toward, fallback)) |> Option.getWithDefault(fallback)

    /// ビルボードが太陽の影を受ける点: 絵の中の縦の位置 v（0 = 絵の上・1 = 絵の下）の、影の地図に描いた板の真ん中の縦の線の上の点を、
    /// 太陽の方へ billboardShadowOffsetOf(f) / max(toward の水平の長さ, billboardShadowMinFlat()) だけ進めた点。GL・WebGPU・CPU の描き手が画素ごとに同じ式で求める。
    /// 板から水平に幅の半分だけ離れるので、太陽の高さ約 75° までは pcf の周りの画素でも自分の影を拾わない（それより高い太陽では足元から拾い始める）。
    // WhyNot: 見えている板（カメラへ向く）の上の点で引かない — 影の地図の板は太陽へ向けて立てた別の向きで、見えている板の半分が自分の影に入る。
    // WhyNot: 太陽の方へ進めずに板の上の点で引かない — 点が自分の影の板の上に乗り、pcf の周りの画素で板の傾きの分だけ自分の影を拾う。
    // WhyNot: 太陽が高いほど進める長さを上限なしに伸ばさない — 点が上へ逃げ、軒下に立った板が軒の影から抜けて明るくなる。
    pub def billboardShadowPointOf(f: BillboardFields, toward: Vec3.Vec3, v: Float64): Vec3.Vec3 = Scene3d.Internal.Instances.billboardShadowPointOf(f, toward, v)

    /// 影を受ける点を板から水平に離す長さ（板の幅の半分）。billboardShadowPointOf が太陽の高さで割って太陽の方へ進める。
    pub def billboardShadowOffsetOf(f: BillboardFields): Float64 = 0.5 * Float64.abs(f#size#x)

    /// billboardShadowPointOf が割る、太陽への向きの水平の長さの下限（太陽の高さ約 75.5°）。GLSL・WGSL の字にも同じ数を書く。
    pub def billboardShadowMinFlat(): Float64 = 0.25

    /// 太陽の影の地図に描くビルボード（castShadows が真で、影を落とす物の視錐台 frustum の中の物。来た順）。大きさは shadowCasterFieldsOf の物。
    pub def shadowCastingBillboardsOf(frustum: Frustum.Frustum, scene: Scene3dCmd): List[BillboardFields] = Scene3d.Internal.Instances.shadowCastingBillboardsOf(frustum, scene)

    /// 場面に描く物が 1 つでもあるか（集まりは外していない鍵が 1 つでもあるか・MultiMesh は 1 体でもあるか。先頭で止まり、描く物の列を作らない。描き手が影を落とすかを決める）。
    pub def hasDrawnInstance(scene: Scene3dCmd): Bool =
        not List.isEmpty(scene#instances) or
        List.exists(hasVisibleItem, scene#groups) or
        List.exists(mm -> MultiMesh3d.countOf(mm) > 0, scene#multiMeshes)

    // 各グループ自身の項目だけを調べる。除外がなければ先頭の有無だけで決まる。
    def hasVisibleItem(group: Scene3d.StaticGroup): Bool =
        let r = staticGroupFieldsOf(group);
        if (Set.isEmpty(r#removed)) not List.isEmpty(r#items)
        else List.exists(kv -> not Set.memberOf(fst(kv), r#removed), r#items)

    /// 描く時に使う強さ（負・NaN・無限は 0）。GL と CPU が同じ値を使う。
    pub def environmentIntensityOf(e: EnvironmentMap): Float64 =
        let k = environmentMapFieldsOf(e)#intensity;
        if (Float64.isFinite(k) and k > 0.0) k else 0.0

    /// 場面の環境マップが読む絵の名前（無ければ空）。描き出しが読む絵の組・描き出しの鍵の絵の一覧は、材質の絵（textureNamesOf）とこれから数える。
    pub def environmentTextureNamesOf(scene: Scene3dCmd): List[String] =
        scene#environmentMap |> Option.toList |> List.map(e -> environmentMapFieldsOf(e)#texture)

    /// 空の代わりに背景へ景色を描く時の環境マップ（asBackground が真で、sky が無い時だけ Some。sky があれば sky が勝つ）。
    pub def backgroundEnvironmentOf(scene: Scene3dCmd): Option[EnvironmentMap] = Scene3d.Internal.Environment.backgroundOf(scene)

    /// 描き手が空として塗る物（sky があれば sky・無くて景色を背景に描くなら黒の空 — 色は景色の絵が上書きするので使われない）。
    pub def drawnSkyOf(scene: Scene3dCmd): Option[Sky3d] = Scene3d.Internal.Environment.drawnSkyOf(scene)

    /// 環境マップの箱の 3 点を GL の uniform と CPU の引数に渡す形にそろえる（min と max は軸ごとに小さい方を min に）。
    pub def environmentBoxOf(b: EnvironmentBox): EnvironmentBox = Scene3d.Internal.Environment.boxOf(b)

    /// 描く時に使う曲がり（0 以下・NaN・無限は 1）。GL と CPU が同じ値を使う。
    pub def skyCurveOf(s: Sky3d): Float64 =
        let c = skyFieldsOf(s)#curve;
        if (Float64.isFinite(c) and c > 0.0) c else 1.0

    /// 場面 scene のカメラと縦横の比（aspectOf）で、空の画素の向きを組む材料を作る。GL と CPU が同じ物を使う。
    pub def skyBasisOf(scene: Scene3dCmd): SkyBasis = Scene3d.Internal.Environment.skyBasisOf(scene)

    /// NDC の点 ndc（−1..1・y は上へ）を通って目から伸びる向き（長さ 1）。
    pub def skyDirectionOf(b: SkyBasis, ndc: Vec2.Vec2): Vec3.Vec3 =
        Vec3.normalized(Vec3.add(b#forward, Vec3.add(Vec3.mul(b#right, ndc#x), Vec3.mul(b#up, ndc#y))))

    /// sky と environment の background が両方 Some の時の、知らせる 1 行（background は使わない）。毎コマ通るので呼ぶ側が初回 1 回だけ出す。
    pub def skyWarning(scene: Scene3dCmd): Option[String] = Scene3d.Internal.Environment.skyWarningOf(scene)

    /// スポットライトから見たカメラ（影の地図を描く目）。位置から target を向き、fovY の角で見る。far は max(2, range)・near は min(1, far / 100)。
    /// target が位置と同じ所なら真下を向く。
    pub def shadowCamera(spot: SpotLight): Camera3d.Camera3d = Scene3d.Internal.SpotLights.cameraOf(spot)

    /// スポットの影の判定で地図の値と比べる時に引く値（ShadowMap の bias を、shadowCamera の near で縮めた物）。GL・WebGPU・CPU の描き手がこの値を使う。
    /// bias × near × (far − 1) / (far − near)。near が 1 の光（range 100 以上）は bias のまま。
    pub def spotShadowDepthBiasOf(spot: SpotLight, bias: Float64): Float64 = Scene3d.Internal.SpotLights.depthBiasOf(spot, bias)

    /// 影の地図の行列（world → 光の clip 空間。縦横の比は 1）。GL と CPU が同じ物を使う。
    /// 影の判定の約束（GL と CPU で同じ）:
    ///   1. world の点 p をこの行列で写し、w で割った NDC の x・y が −1..1 の外なら光の外（影にしない）
    ///   2. 地図の値 = 光から見た一番近い面の NDC の z を 0..1 にした物（z × 0.5 + 0.5）
    ///   3. 画素の z（同じく 0..1）から bias を引いた値が、地図の値以下なら照らされている
    ///   4. pcfRadius = r なら周りの (2r+1)² 個の地図の画素で 3 を数え、照らされている割合 f を出す
    ///   5. そのスポットの光の量に (1 − strength × (1 − f)) を掛ける（点光源・環境光には掛けない）
    pub def shadowMatrix(spot: SpotLight): Mat4.Mat4 = Scene3d.Internal.SpotLights.matrixOf(spot)

    pub def effectiveMaxPointLights(cmd: Scene3dCmd): Int32 = cmd#maxPointLights |> Option.map(n -> Int32.max(1, Int32.min(maxPointLights(), n))) |> Option.getWithDefault(maxPointLights())

    /// 描画時に自動適用。上限を超えた場合のみ、点光源は視野と画面中央への近さ、スポットはカメラからの距離で選ぶ。
    /// 選んだ光の順序は保ち、点光源は境界で減光する。通常はシーンに光を登録するだけでよい。
    // スポットは先頭の光だけが影を持つため、光量だけを減らすと影が濃く残る。
    pub def pickLights(cmd: Scene3dCmd): Scene3dCmd = Scene3d.Internal.PointLights.pickLights(cmd)

    /// 落とす光があれば、種類ごとに (鍵, 知らせる 1 行)。毎コマ通るので、呼ぶ側が鍵ごとに初回 1 回だけ出す（GL と CPU で同じ文面）。
    pub def droppedLightsWarnings(cmd: Scene3dCmd): List[(String, String)] = Scene3d.Internal.PointLights.droppedWarningsOf(cmd)

    /// 変種 v の字（"" = 既定・+ps・+pu・+psx・+sh・+ao の組。描き手のプログラムの鍵と同じ並び）。
    pub def preloadVariantKey(v: PreloadVariant): String = Scene3d.Internal.Preload.preloadVariantKey(v)
}
