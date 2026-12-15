// LightModel3d — 3D の場面（Scene3d）の部品。座標の約束は scene3d/Scene3d.flix の頭。

/// 3D の光の式を 1 回だけ書く小さな式の木と、その出口（GL のシェーダーの字・CPU の描き手が使う Flix のソース）。
///
/// 式（木は下を足す順まで写す。CPU の描き手は生成した SoftRaster3dLight でこの木をそのまま回す）:
///
///   light  = toon(ambient + hemisphere × max(0, n.y) + Σ 点光源 + Σ スポット + 太陽)
///   ambient = 変種 skyIrradiance で SkyContribution > 0 なら ambient + (irradiance − ambient) × SkyContribution（ほかは ambient のまま）
///   irradiance = max(0, Σ_{i<9} IrradianceSh(i) × Y_i(n))（基底は SphericalHarmonics の doc・係数は環境マップの強さを掛けた後）
///   太陽   = SunColor × facing × sunLit                        SunColor = color × intensity・facing = clamp01(wrap + n·l)・l = 点から太陽への向き（SunDirection）
///   sunLit = n·l > 0 かつ影の地図がある時だけ 1 − strength × fade × (1 − 照らされる割合)（ほかは 1。木の外で画素ごとに 1 回。Scene3d.Backend.directionalShadowOf）
///   点光源 = color × intensity × att × facing × pointLit
///   スポット = color × intensity × att × facing × cone × shadowLit
///   att    = (max(0, 1 − d² / max(range², 1e−12)))²            d = 光の位置 − 点・range² = max(range, 1e−6)²
///   pointLit = 点光源の影の割合（変種 pointShadows の時だけ掛ける。木の外で画素ごとに 1 回・Scene3d.PointShadows.atlasOf）
///   Physical の光（変種 lightUnits）: att = clamp01(1 − (d² / max(range², 1e−12))²)² / max(d² × InverseUnitsPerMeterSquared, 1e−4)、
///     点光源・スポット・太陽の拡散に 1/π（鏡面は同じ）。Legacy は上の式のまま。
///   facing = clamp01(wrap + n·l)                               l = d / |d|（|d|² < 1e−24 なら 0）
///   cone   = smoothstep(outerCos, innerCos, −(l·spotDir))        縁の cos は Scene3d.Backend.spotConeOf
///   shadowLit = att × facing と cone が共に正の時だけ地図を引く（ほかは 1）
///   toon   = toonSteps > 0 なら各成分を floor(x × steps + 0.5) / steps
///   lightmap つき: toon(baked + Σ 点光源 + Σ スポット)・baked = linearToSrgb(max(0, toLinear(s) × intensity))
///   変種 ambientOcclusion（画面の上の SSAO・ScreenEffects3d）: 環境の光（ambient + hemisphere・lightmap は baked）に ao を、
///     直接光（Σ 点光源・Σ スポット・太陽）に aoDirect = 1 − lightAffect × (1 − ao) を掛ける（toon の内側。ao と aoDirect は木の外で画素ごとに 1 回）
///   変種 materialOcclusion（材質の AO の絵・Scene3d.withOcclusionTexture）: 環境の光（ambient + hemisphere・lightmap は baked）に MaterialOcclusion を掛ける（SSAO の後・toon の内側）。
///     直接光には掛けない。pbrModel の映り込みにも掛ける（下）
///   fog    = c + (fogColor − c) × clamp01((|点 − 目| − near) / max(far − near, 1e−6))（fog が無い時は呼ぶ側が c のまま返す）
///   空     = horizon + (toward − horizon) × min(1, |dir.y|^curve)・toward = dir.y ≥ 0 なら zenith、ほかは ground
///   空の太陽 = SkySunGlowPower > 0 の時だけ 空 + disk × smoothstep(outerCos, innerCos, c) + glow × (c₊^P + c₊^(8P)) / 2
///            c = dir · SkySunDirection・c₊ = max(0, c)・P = SkySunGlowPower（値は skySunValuesOf）
///
/// metallic と roughness を持つ材質（pbrModel）の色は、上の light を入力にして次の順で足す（かすみと emission はこの後に今までどおり）:
///   色     = albedo × (1 − metallic) × light + Σ 鏡面（点光源・スポット）+ 太陽の鏡面 + 映り込み        albedo = 材質の色 × tint（線形の量）
///   鏡面   = color × intensity × att × cone × shadowLit × F × D × G / (4 × n·v)           n·l は D × G × F / (4 × n·l × n·v) の n·l と相殺して消す
///   太陽の鏡面 = SunColor × sunLit × F × D × G / (4 × n·v)（facing が正の時だけ。lightmap の面にも足す）
///   α      = max(roughness², 0.002)・D = α² / (π × ((n·h)² × (α² − 1) + 1)²)・G = G1(n·l) × G1(n·v)・G1(x) = x / (x × (1 − α / 2) + α / 2)
///   F      = F0 + (1 − F0) × (1 − v·h)^5・F0 = mix(0.04, albedo, metallic)             h = normalize(l + v)・v = 目への向き
///   映り込み = 空(normalize(mix(r, n, roughness²)))（変種 screenReflections の材質だけ「空の太陽」を足した空） × (F0 + (max(1 − roughness, F0) − F0) × (1 − n·v)^5)    r = reflect(−v, n)
///            （粗いほど向きを法線へ寄せる。空の全体の平均へ寄せると、粗い金属が明るく平たく見える）
///   環境マップがあれば（ScalarInput.EnvironmentOn = 1）、映り込みの「空(…)」は環境マップの色 EnvironmentColor に替わる:
///     EnvironmentColor = toLinear(絵(environmentUvOf(d), 段 = roughness × (段の数 − 1))) × 強さ・d = environmentDirection
///     d = 箱が無ければ normalize(mix(r, n, roughness²))・箱があれば p + t × (その向き) の box.center からの向き（t = 向かう側の面までの距離を軸ごとに測った最小・0 以上）
///   変種 materialOcclusion なら 映り込み × MaterialOcclusion（環境から来る光なので。点光源・スポット・太陽の鏡面には掛けない）。
///   toon は light だけに掛かり、鏡面と映り込みは段付けしない。lightmap の面も鏡面と映り込みは同じに足す（ベイクした光は拡散の側）。
///
/// 木の外に置く物（2 つの描き手がそれぞれ書く）: 絵を読む所（lightmap の段つきの読み・法線マップの絵・環境マップの絵）・法線マップの TBN・
/// 影の地図の PCF（スポットの ShadowLit・太陽の SunLit）・裏の面の法線の反転。木はその結果を入力（Vec3Input.Normal・LightmapColor・ScalarInput.ShadowLit・SunLit）として受ける。
/// 光を色に掛ける所（色 = 頂点の色か albedo × tint × light）と、かすみの後に emission を足す所は、metallic と roughness を持たない面では木の外（呼ぶ側が書く）。
/// 持つ面は光を掛ける所まで pbrModel（木の中）が決め、かすみと emission は呼ぶ側が同じに続ける。
// WhyNot: enum を `Vec3`・`Scalar` と名付けない — mod の中で上の `Vec3` モジュールを隠し、Vec3.v3 などが引けなくなる。
// WhyNot: 1 本の enum に vec3 とスカラーを混ぜない — Flix に GADT が無く、スカラーと vec3 を取り違えた木を型で止められない。
pub mod LightModel3d {

    /// スカラーの値の式。
    pub enum ScalarExpr with Eq {
        case Num(Float64)
        case In(ScalarInput)
        /// 光のループ（Vec3Expr.SumPoints・SumSpots）の中の、今の光の欄。
        case LightField(ScalarLightField)
        case Add(ScalarExpr, ScalarExpr)
        case Sub(ScalarExpr, ScalarExpr)
        case Mul(ScalarExpr, ScalarExpr)
        case Div(ScalarExpr, ScalarExpr)
        case Max(ScalarExpr, ScalarExpr)
        case Min(ScalarExpr, ScalarExpr)
        /// 底・指数。
        case Pow(ScalarExpr, ScalarExpr)
        case Sqrt(ScalarExpr)
        /// 1 / sqrt(x)。
        case InverseSqrt(ScalarExpr)
        case Clamp01(ScalarExpr)
        /// 下の端・上の端・x。両端が同じなら x ≥ 上の端で 1、ほかは 0（GLSL の smoothstep は値が決まらないので、端は Scene3d.Backend.spotConeOf が離す）。
        case Smoothstep(ScalarExpr, ScalarExpr, ScalarExpr)
        /// x × x + y × y + z × z の順に足す。
        case Dot(Vec3Expr, Vec3Expr)
        case Length(Vec3Expr)
        case X(Vec3Expr)
        case Y(Vec3Expr)
        case Z(Vec3Expr)
        /// 条件が真なら左、偽なら右（選ばない側は計算しない）。
        case Select(Cond, ScalarExpr, ScalarExpr)
        /// 名前・値・その名前を使える式。
        case Let(String, ScalarExpr, ScalarExpr)
        case LetVec3(String, Vec3Expr, ScalarExpr)
        case Ref(String)
    }

    /// vec3 の値の式（色・位置・向き）。成分ごとの計算は x・y・z を同じ式で回す。
    pub enum Vec3Expr with Eq {
        case Make(ScalarExpr, ScalarExpr, ScalarExpr)
        case In(Vec3Input)
        /// 光のループの中の、今の光の欄。
        case LightField(Vec3LightField)
        case Add(Vec3Expr, Vec3Expr)
        case Sub(Vec3Expr, Vec3Expr)
        case Mul(Vec3Expr, Vec3Expr)
        case Max(Vec3Expr, Vec3Expr)
        case Min(Vec3Expr, Vec3Expr)
        /// 成分ごとに × スカラー。
        case Scale(Vec3Expr, ScalarExpr)
        /// a + (b − a) × t。
        case Mix(Vec3Expr, Vec3Expr, ScalarExpr)
        /// 場面の点光源（Scene3d.maxPointLights() まで）ごとに中の式を計算し、並びの順に 0 から足す。中の式は外の Let の名前も読める（ループの外で 1 回だけ計算した値）。ループは入れ子にできない。
        case SumPoints(Vec3Expr)
        /// 場面のスポット（Scene3d.maxSpotLights() まで）ごとに中の式を計算し、並びの順に 0 から足す。中の式は外の Let の名前も読める（ループの外で 1 回だけ計算した値）。ループは入れ子にできない。
        case SumSpots(Vec3Expr)
        /// 場面の toonSteps の段に丸める（0 以下なら丸めない）。
        case Toon(Vec3Expr)
        case SrgbToLinear(Vec3Expr)
        case LinearToSrgb(Vec3Expr)
        case Select(Cond, Vec3Expr, Vec3Expr)
        case Let(String, Vec3Expr, Vec3Expr)
        case LetScalar(String, ScalarExpr, Vec3Expr)
        case Ref(String)
    }

    /// Select の条件。
    pub enum Cond with Eq {
        /// 左 > 右。
        case Greater(ScalarExpr, ScalarExpr)
        /// 左 ≥ 右。
        case AtLeast(ScalarExpr, ScalarExpr)
        /// 両方が真（左が偽なら右を見ない）。右には文の要らない式（名前・数・入力・四則と max などの組み合わせ）だけを置ける（Let・文の要る Select・Length は不可）。
        case And(Cond, Cond)
    }

    /// 画素ごと・場面ごとのスカラーの入力。
    pub enum ScalarInput with Eq, Order {
        case Hemisphere
        /// 今のスポットの光に掛ける影の割合（SumSpots の中だけ・影を落とさないスポットは 1）。
        case ShadowLit
        /// 太陽の光に掛ける影の割合（太陽の拡散と鏡面の両方が読む。影を落とさない・届く光が無い・影を受けないビルボードは 1。木の外で画素ごとに 1 回だけ求める）。
        case SunLit
        case FogNear
        case FogFar
        /// Scene3d.Backend.skyCurveOf の値。
        case SkyCurve
        /// 空の太陽の円盤の縁の内側と外側の cos（skySunValuesOf。内側より中が円盤の色いっぱい・外側より外は 0）。
        case SkySunInnerCos
        case SkySunOuterCos
        /// 空の太陽のにじみの広い山の指数（skySunValuesOf。0 なら太陽を描かない）。
        case SkySunGlowPower
        /// lightmap を Srgb で読むなら 1、Linear なら 0。
        case LightmapSrgb
        case LightmapIntensity
        /// 環境マップがあれば 1、無ければ 0（pbrModel の映り込みの選び）。
        case EnvironmentOn
        /// 環境マップの箱の補正があれば 1、無ければ 0（environmentDirection の選び）。
        case EnvironmentBoxOn
        /// 今の点光源の光に掛ける影の割合（SumPoints の中だけ・変種 pointShadows の時だけ読む。影を落とさない灯りは 1。木の外で画素ごとに 1 回だけ求める）。
        case PointShadowLit
        /// Physical の光なら 1、Legacy なら 0（変種 lightUnits が None の時だけ読む）。
        case PhysicalUnits
        /// 1 / unitsPerMeter²（Physical の逆二乗を m で測る）。
        case InverseUnitsPerMeterSquared
        /// 拡散の光に景色を混ぜる割合（Scene3d.withSkyContribution。変種 skyIrradiance の時だけ読む・拡散の光が求められない場面は 0）。
        case SkyContribution
        /// 画面の上の SSAO の値（環境の光に掛ける。変種 ambientOcclusion の時だけ読む・mask の無い画素は 1。木の外で画素ごとに 1 回）。
        case ScreenAmbientOcclusion
        /// 直接光に掛ける SSAO の値 1 − lightAffect × (1 − ScreenAmbientOcclusion)（変種 ambientOcclusion の時だけ読む）。
        case ScreenAmbientOcclusionDirect
        /// 材質の AO の絵の値（0..1・環境の光と映り込みに掛ける。変種 materialOcclusion の時だけ読む・絵の無い材質は 1。木の外で画素ごとに 1 回）。
        case MaterialOcclusion
    }

    /// 画素ごと・場面ごとの vec3 の入力。
    pub enum Vec3Input with Eq, Order {
        /// world の点。
        case Position
        /// 光の計算に使う法線（法線マップと裏の面の反転を当てた後・長さ 1）。
        case Normal
        case Eye
        case Ambient
        /// lightmap の絵から読んだ rgb（段つきの読みの後・0..1）。
        case LightmapColor
        /// かすみを掛ける前の色。
        case Color
        case FogColor
        /// 目から見た向き（長さ 1）。
        case SkyDirection
        case SkyZenith
        case SkyHorizon
        case SkyGround
        /// 空の太陽への向き（長さ 1・skySunValuesOf）。
        case SkySunDirection
        /// 空の太陽の円盤の色（線形の量・color × intensity）。
        case SkySunDisk
        /// 空の太陽のにじみの色（線形の量・color × glow）。
        case SkySunGlow
        /// 材質の色 × tint（線形の量。pbrModel の入力）。
        case Albedo
        /// 拡散の光（lightingModel か lightmapLightingModel の値。pbrModel の入力）。
        case Light
        /// x = metallic・y = roughness（0..1。z は使わない。pbrModel の入力）。
        case MetallicRoughness
        /// 環境マップを跳ね返りの向きで読んだ色（線形の量・強さを掛けた後。pbrModel の入力。絵を読むのは木の外）。
        case EnvironmentColor
        /// 環境マップの箱（world。environmentDirection の入力）。
        case EnvironmentBoxMin
        case EnvironmentBoxMax
        case EnvironmentBoxCenter
        /// 点から太陽へ向かう向き（長さ 1。太陽が無い時は 0 — 拡散も鏡面も 0 になる）。
        case SunDirection
        /// 太陽の color × intensity（線形の量。太陽が無い時は 0）。
        case SunColor
        /// 景色の拡散の光の係数 i 番（0..8・線形の rgb・環境マップの強さを掛けた後。変種 skyIrradiance の時だけ読む）。
        case IrradianceSh(Int32)
        /// 写しの上で辿った映り込みの、確からしさを掛けた色（線形の量。変種 screenReflections の時だけ読む。木の外で画素ごとに 1 回）。
        case ScreenReflectionColor
        /// 環境の映り込みに残す割合 1 − 確からしさ（vec3 の 3 成分が同じ値。変種 screenReflections の時だけ読む）。
        case ScreenReflectionKeep
    }

    /// 光のループの中で読めるスカラーの欄。
    pub enum ScalarLightField with Eq {
        /// max(range, 1e−6)²。
        case RangeSquared
        /// スポットの外の縁の cos。
        case OuterCos
        /// スポットの内の縁の cos。
        case InnerCos
    }

    /// 光のループの中で読める vec3 の欄。
    pub enum Vec3LightField with Eq {
        case Position
        /// color × intensity。
        case Color
        /// スポットの向き（長さ 1）。
        case Direction
    }

    // ════════════════════════════════════════════════════════
    // 式
    // ════════════════════════════════════════════════════════

    /// 光が面を回り込む量（facing の wrap）。Environment3d に欄が無いので固定。
    def wrap(): Float64 = 0.0

    /// 木の変種（Unity の shader variant に当たる）。pointShadows = 点光源の光に影の割合（ScalarInput.PointShadowLit）を掛けるか・
    /// lightUnits = 光の量の読み方（Some なら木に書き込む・None なら ScalarInput.PhysicalUnits で画素ごとに選ぶ）・
    /// skyIrradiance = ambient に景色の拡散の光を混ぜる（ScalarInput.SkyContribution と Vec3Input.IrradianceSh を読む）・
    /// ambientOcclusion = 画面の上の SSAO を掛ける（ScalarInput.ScreenAmbientOcclusion と ScreenAmbientOcclusionDirect を読む）・
    /// materialOcclusion = 材質の AO の絵を掛ける（ScalarInput.MaterialOcclusion を読む。場面でなく材質で決まる）・
    /// screenReflections = 映り込みの色を写しの上で辿った色と混ぜる（Vec3Input.ScreenReflectionColor と ScreenReflectionKeep を読む。材質で決まる）。
    /// GL と WebGPU は場面ごとに Some の変種のプログラムを組み、CPU は cpuVariant() の木 1 本を回す（Legacy では Select と × 1.0 だけが増え、値は同じ）。
    pub type alias LightVariant = { pointShadows = Bool, lightUnits = Option[Scene3d.LightUnits], skyIrradiance = Bool, ambientOcclusion = Bool,
                                    materialOcclusion = Bool, screenReflections = Bool }

    /// 点光源の影なし・Legacy の変種（lightingModel() などと同じ木）。
    pub def legacyVariant(): LightVariant =
        { pointShadows = false, lightUnits = Some(Scene3d.LightUnits.Legacy), skyIrradiance = false, ambientOcclusion = false, materialOcclusion = false, screenReflections = false }

    /// CPU の描き手が回す変種（点光源の影の割合を読み・光の量の読み方を入力で選ぶ・景色の拡散の光は SkyContribution が 0 なら ambient のまま・
    /// SSAO の無い画素と AO の絵の無い材質は 1 を渡す）。
    pub def cpuVariant(): LightVariant = { pointShadows = true, lightUnits = None, skyIrradiance = true, ambientOcclusion = true, materialOcclusion = true, screenReflections = true }

    /// 場面 scene に使う GPU の変種（pointShadows が Some なら影の割合を読む・光の量の読み方は場面のまま。materialOcclusion は材質のプログラムが足す）。
    pub def variantOf(scene: Scene3d.Scene3dCmd): LightVariant =
        { pointShadows = Option.nonEmpty(scene#pointShadows), lightUnits = Some(scene#lightUnits), skyIrradiance = Scene3d.Internal.SkyIrradiance.isOn(scene),
          ambientOcclusion = Scene3d.preloadVariantOf(scene)#ambientOcclusion, materialOcclusion = false, screenReflections = false }

    /// lightmap の無い面に当たる光（ファイルの頭の light）。
    pub def lightingModel(): Vec3Expr = lightingModelFor(legacyVariant())

    /// 変種 v の lightingModel。
    pub def lightingModelFor(v: LightVariant): Vec3Expr = lightingModelForSheet(v, false)

    /// 薄い面では直接光の拡散成分だけに透過を加える。
    pub def lightingModelForSheet(v: LightVariant, thin: Bool): Vec3Expr =
        Vec3Expr.LetScalar("sky", ScalarExpr.Mul(ScalarExpr.In(ScalarInput.Hemisphere),
                                                 ScalarExpr.Max(ScalarExpr.Num(0.0), ScalarExpr.Y(Vec3Expr.In(Vec3Input.Normal)))),
            Vec3Expr.Toon(Vec3Expr.Add(Vec3Expr.Add(Vec3Expr.Add(occluded(v, Vec3Expr.Add(ambientLight(v),
                                                                 Vec3Expr.Make(ScalarExpr.Ref("sky"), ScalarExpr.Ref("sky"), ScalarExpr.Ref("sky")))),
                                                    occludedDirect(v, Vec3Expr.SumPoints(pointLight(thin, v)))),
                                       occludedDirect(v, Vec3Expr.SumSpots(spotLight(thin, v)))), occludedDirect(v, sunLight(thin, v)))))

    /// 環境の光 light に SSAO の値と材質の AO を掛けた物（変種 ambientOcclusion・materialOcclusion でない方は掛けない）。
    // WhyNot: SSAO の無い場面でも × 1 を通さない — 変種で分けると、SSAO を使わない場面の GPU のプログラムの字が変わらない（CPU は 1 を掛けて値はビットで同じ）。
    def occluded(v: LightVariant, light: Vec3Expr): Vec3Expr =
        let screen = if (v#ambientOcclusion) Vec3Expr.Scale(light, ScalarExpr.In(ScalarInput.ScreenAmbientOcclusion)) else light;
        materialOccluded(v, screen)

    /// 映り込みに SSAO の鏡面遮蔽（Lagarde / Frostbite の specular occlusion: clamp01((n·v + ao)^(roughness²) − 1 + ao)）を掛ける。
    /// withSurface の中（nv と roughness が束縛された範囲）で使う。変種 ambientOcclusion でなければ light のまま（SSAO を使わない場面の字は 1 字も変わらない）。
    def screenSpecularOccluded(v: LightVariant, light: Vec3Expr): Vec3Expr =
        if (not v#ambientOcclusion) light
        else {
            let ao = ScalarExpr.In(ScalarInput.ScreenAmbientOcclusion);
            let r = ScalarExpr.Ref("roughness");
            let base = ScalarExpr.Add(ScalarExpr.Ref("nv"), ao);
            let factor = ScalarExpr.Clamp01(ScalarExpr.Add(ScalarExpr.Sub(ScalarExpr.Pow(base, ScalarExpr.Mul(r, r)), ScalarExpr.Num(1.0)), ao));
            Vec3Expr.Scale(light, factor)
        }

    /// light に材質の AO を掛けた物（変種 materialOcclusion でなければ light のまま）。
    def materialOccluded(v: LightVariant, light: Vec3Expr): Vec3Expr =
        if (v#materialOcclusion) Vec3Expr.Scale(light, ScalarExpr.In(ScalarInput.MaterialOcclusion)) else light

    /// 直接光 light に SSAO の直接光の値を掛けた物（変種 ambientOcclusion でなければ light のまま）。
    def occludedDirect(v: LightVariant, light: Vec3Expr): Vec3Expr =
        if (v#ambientOcclusion) Vec3Expr.Scale(light, ScalarExpr.In(ScalarInput.ScreenAmbientOcclusionDirect)) else light

    /// 拡散の環境の光（変種 skyIrradiance なら景色の拡散の光を SkyContribution の割合で混ぜる）。
    // WhyNot: SkyContribution が 0 の時も Mix を通さない — 係数を読まずに ambient をそのまま返せば、景色の拡散を使わない場面の値はビットで同じ。
    def ambientLight(v: LightVariant): Vec3Expr =
        let ambient = Vec3Expr.In(Vec3Input.Ambient);
        if (not v#skyIrradiance) ambient
        else {
            let k = ScalarExpr.In(ScalarInput.SkyContribution);
            Vec3Expr.Select(Cond.Greater(k, ScalarExpr.Num(0.0)), Vec3Expr.Mix(ambient, skyIrradiance(), k), ambient)
        }

    /// 法線 n の面が受ける景色の拡散の光（式は頭の説明。SphericalHarmonics.irradianceAt と同じ式）。
    def skyIrradiance(): Vec3Expr =
        let n = Vec3Expr.In(Vec3Input.Normal);
        let (x, y, z) = (ScalarExpr.X(n), ScalarExpr.Y(n), ScalarExpr.Z(n));
        let basis = SphericalHarmonics.Internal.basisWith(ScalarExpr.Num, (a, b) -> ScalarExpr.Mul(a, b), (a, b) -> ScalarExpr.Sub(a, b), x, y, z);
        let terms = List.zipWithIndex(basis) |> List.map(entry -> { let (i, b) = entry; Vec3Expr.Scale(Vec3Expr.In(Vec3Input.IrradianceSh(i)), b) });
        let zero = Vec3Expr.Make(ScalarExpr.Num(0.0), ScalarExpr.Num(0.0), ScalarExpr.Num(0.0));
        match terms {
            case first :: rest => Vec3Expr.Max(zero, List.foldLeft((acc, t) -> Vec3Expr.Add(acc, t), first, rest))
            case Nil           => zero
        }

    /// lightmap のある面に当たる光（ambient と hemisphere の代わりにベイクした光を足す）。
    pub def lightmapLightingModel(): Vec3Expr = lightmapLightingModelFor(legacyVariant())

    /// 変種 v の lightmapLightingModel。
    pub def lightmapLightingModelFor(v: LightVariant): Vec3Expr = lightmapLightingModelForSheet(v, false)

    /// 薄い面では直接光の拡散成分だけに透過を加える。
    pub def lightmapLightingModelForSheet(v: LightVariant, thin: Bool): Vec3Expr =
        Vec3Expr.Toon(Vec3Expr.Add(Vec3Expr.Add(occluded(v, bakedLight()), occludedDirect(v, Vec3Expr.SumPoints(pointLight(thin, v)))),
                                   occludedDirect(v, Vec3Expr.SumSpots(spotLight(thin, v)))))

    /// 色 Color に距離のかすみを掛けた色。
    pub def fogModel(): Vec3Expr =
        let distance = ScalarExpr.Length(Vec3Expr.Sub(Vec3Expr.In(Vec3Input.Position), Vec3Expr.In(Vec3Input.Eye)));
        let near = ScalarExpr.In(ScalarInput.FogNear);
        let span = ScalarExpr.Max(ScalarExpr.Sub(ScalarExpr.In(ScalarInput.FogFar), near), ScalarExpr.Num(1.0e-6));
        Vec3Expr.Mix(Vec3Expr.In(Vec3Input.Color), Vec3Expr.In(Vec3Input.FogColor),
                     ScalarExpr.Clamp01(ScalarExpr.Div(ScalarExpr.Sub(distance, near), span)))

    /// 向き SkyDirection の空の色（太陽の円盤とにじみを足した後）。
    pub def skyModel(): Vec3Expr =
        let dir = Vec3Expr.In(Vec3Input.SkyDirection);
        withSkySunToward(dir, skyColorToward(dir))

    /// 空の色 base に、向き dir（長さ 1）の太陽の円盤とにじみを足した色（太陽の無い場面は base のまま）。
    // WhyNot: 太陽の無い場面でも 0 を足さない — Select で base をそのまま返せば、太陽を使わない場面の空の値はビットで同じ。
    def withSkySunToward(dir: Vec3Expr, base: Vec3Expr): Vec3Expr =
        let sky = Vec3Expr.Ref("skyBase");
        Vec3Expr.Let("skyBase", base,
            Vec3Expr.Select(Cond.Greater(ScalarExpr.In(ScalarInput.SkySunGlowPower), ScalarExpr.Num(0.0)), Vec3Expr.Add(sky, skySunToward(dir)), sky))

    /// 向き dir の太陽の円盤とにじみの色（式は頭の説明）。
    def skySunToward(dir: Vec3Expr): Vec3Expr =
        let c = ScalarExpr.Ref("sunCos");
        let power = ScalarExpr.In(ScalarInput.SkySunGlowPower);
        let disk = ScalarExpr.Smoothstep(ScalarExpr.In(ScalarInput.SkySunOuterCos), ScalarExpr.In(ScalarInput.SkySunInnerCos), c);
        let toward = ScalarExpr.Ref("sunToward");
        let glow = ScalarExpr.Mul(ScalarExpr.Num(0.5), ScalarExpr.Add(ScalarExpr.Pow(toward, power), ScalarExpr.Pow(toward, ScalarExpr.Mul(ScalarExpr.Num(skySunTightRatio()), power))));
        Vec3Expr.LetScalar("sunCos", ScalarExpr.Dot(dir, Vec3Expr.In(Vec3Input.SkySunDirection)),
        Vec3Expr.LetScalar("sunToward", ScalarExpr.Max(ScalarExpr.Num(0.0), c),
            Vec3Expr.Add(Vec3Expr.Scale(Vec3Expr.In(Vec3Input.SkySunDisk), disk), Vec3Expr.Scale(Vec3Expr.In(Vec3Input.SkySunGlow), glow))))

    /// にじみの狭い山の指数が広い山の何倍か（狭い山は glowSpread の約 1 / 3 の角で半分に落ちる）。
    def skySunTightRatio(): Float64 = 8.0

    /// 向き dir（長さ 1）の空の色。
    def skyColorToward(dir: Vec3Expr): Vec3Expr =
        let height = ScalarExpr.Y(dir);
        let curve = ScalarExpr.In(ScalarInput.SkyCurve);
        let up = Cond.AtLeast(height, ScalarExpr.Num(0.0));
        let toward = Vec3Expr.Select(up, Vec3Expr.In(Vec3Input.SkyZenith), Vec3Expr.In(Vec3Input.SkyGround));
        // WhyNot: 上下で別の Pow を Select で選ばない — 条件の比べが up と t で 2 回になる（生成した字に同じ比べが 2 つ出る）。
        let t = ScalarExpr.Pow(ScalarExpr.Max(height, ScalarExpr.Sub(ScalarExpr.Num(0.0), height)), curve);
        Vec3Expr.Mix(Vec3Expr.In(Vec3Input.SkyHorizon), toward, ScalarExpr.Min(ScalarExpr.Num(1.0), t))

    // ════════════════════════════════════════════════════════
    // metallic と roughness を持つ材質の色
    // ════════════════════════════════════════════════════════

    /// metallic と roughness を持つ材質の、かすみの前の色（式は頭の説明）。入力は Albedo・Light・MetallicRoughness（画素ごと）と、
    /// Position・Normal・Eye・空の 3 色と SkyCurve。空の 3 色は場面に空が無ければ ambient + hemisphere の色（reflectionSkyOf）。
    pub def pbrModel(): Vec3Expr = pbrModelFor(legacyVariant())

    /// 変種 v の pbrModel（Light の入力は同じ変種の lightingModelFor か lightmapLightingModelFor の値）。
    pub def pbrModelFor(v: LightVariant): Vec3Expr =
        let light = Vec3Expr.In(Vec3Input.Light);
        let diffuse = Vec3Expr.Scale(Vec3Expr.Mul(Vec3Expr.In(Vec3Input.Albedo), light), ScalarExpr.Sub(ScalarExpr.Num(1.0), ScalarExpr.Ref("metallic")));
        withSurface(Vec3Expr.Add(Vec3Expr.Add(diffuse, Vec3Expr.Add(Vec3Expr.Add(Vec3Expr.SumPoints(pointSpecular(v)), Vec3Expr.SumSpots(spotSpecular(v))), sunSpecular())),
                                 materialOccluded(v, screenSpecularOccluded(v, skyReflection(v)))))

    /// 面の値（metallic・roughness・α・α²・F0・目への向き v・n·v・見る側の項 viewTerm・分布の係数 dScale）を body の中で使えるようにする。
    /// 光のループの中の式は、これらをループの外で 1 回だけ計算した値として読む（光 1 本ごとに計算し直さない）。
    // WhyNot: 目への向きと n·v を画素ごとの入力にしない — 呼ぶ側（GL と CPU）が式を 2 か所に書くことになる。
    def withSurface(body: Vec3Expr): Vec3Expr =
        let n = Vec3Expr.In(Vec3Input.Normal);
        let metallicRoughness = Vec3Expr.In(Vec3Input.MetallicRoughness);
        let roughness = ScalarExpr.Ref("roughness");
        let alpha = ScalarExpr.Ref("alpha");
        let nv = ScalarExpr.Ref("nv");
        let toEye = Vec3Expr.Ref("toEye");
        let alphaSq = ScalarExpr.Ref("alphaSq");
        Vec3Expr.LetScalar("metallic", ScalarExpr.X(metallicRoughness),
        Vec3Expr.LetScalar("roughness", ScalarExpr.Y(metallicRoughness),
        Vec3Expr.LetScalar("alpha", ScalarExpr.Max(ScalarExpr.Num(minAlpha()), ScalarExpr.Mul(roughness, roughness)),
        Vec3Expr.LetScalar("alphaSq", ScalarExpr.Mul(alpha, alpha),
        Vec3Expr.Let("fZero", Vec3Expr.Mix(Vec3Expr.Make(ScalarExpr.Num(dielectricF0()), ScalarExpr.Num(dielectricF0()), ScalarExpr.Num(dielectricF0())),
                                           Vec3Expr.In(Vec3Input.Albedo), ScalarExpr.Ref("metallic")),
        Vec3Expr.Let("toEye", Vec3Expr.Sub(Vec3Expr.In(Vec3Input.Eye), Vec3Expr.In(Vec3Input.Position)),
        Vec3Expr.LetScalar("toEyeSq", ScalarExpr.Dot(toEye, toEye),
        Vec3Expr.LetScalar("invToEye", ScalarExpr.Select(Cond.Greater(ScalarExpr.Num(1.0e-24), ScalarExpr.Ref("toEyeSq")), ScalarExpr.Num(0.0),
                                                         ScalarExpr.InverseSqrt(ScalarExpr.Ref("toEyeSq"))),
        Vec3Expr.Let("v", Vec3Expr.Scale(toEye, ScalarExpr.Ref("invToEye")),
        Vec3Expr.LetScalar("nv", ScalarExpr.Max(ScalarExpr.Num(minNormalView()), ScalarExpr.Dot(n, Vec3Expr.Ref("v"))),
        Vec3Expr.LetScalar("viewTerm", ScalarExpr.Div(smithOne(nv, alpha), ScalarExpr.Mul(ScalarExpr.Num(4.0), nv)),
        Vec3Expr.LetScalar("dScale", ScalarExpr.Div(alphaSq, ScalarExpr.Num(Num.pi())), body))))))))))))

    /// Schlick-GGX の G1(x) = x / (x × (1 − α / 2) + α / 2)。
    def smithOne(x: ScalarExpr, alpha: ScalarExpr): ScalarExpr =
        let half = ScalarExpr.Mul(ScalarExpr.Num(0.5), alpha);
        ScalarExpr.Div(x, ScalarExpr.Add(ScalarExpr.Mul(x, ScalarExpr.Sub(ScalarExpr.Num(1.0), half)), half))

    /// 映り込み（式は頭の説明）。withSurface の中で使う。環境マップがあれば絵から読んだ色（EnvironmentColor）・無ければ空の色。
    def skyReflection(v: LightVariant): Vec3Expr =
        let nv = ScalarExpr.Ref("nv");
        let roughness = ScalarExpr.Ref("roughness");
        let fZero = Vec3Expr.Ref("fZero");
        let smooth = ScalarExpr.Sub(ScalarExpr.Num(1.0), roughness);
        let ceiling = Vec3Expr.Max(Vec3Expr.Make(smooth, smooth, smooth), fZero);
        let fresnel = Vec3Expr.Add(fZero, Vec3Expr.Scale(Vec3Expr.Sub(ceiling, fZero), fifthPower(ScalarExpr.Sub(ScalarExpr.Num(1.0), nv))));
        // WhyNot: 写しで辿らない材質の映り込みに太陽の円盤を足さない — 粗い面の太陽は GGX の鏡面（sunSpecular）が受け持ち、足すと太陽を使わない場面の材質の字まで変わる。
        let reflectedSky = if (v#screenReflections) withSkySunToward(Vec3Expr.Ref("r"), skyColorToward(Vec3Expr.Ref("r"))) else skyColorToward(Vec3Expr.Ref("r"));
        let sky = Vec3Expr.Let("r", reflectionDirection(), reflectedSky);
        let environment = Vec3Expr.Select(Cond.Greater(ScalarExpr.In(ScalarInput.EnvironmentOn), ScalarExpr.Num(0.0)), Vec3Expr.In(Vec3Input.EnvironmentColor), sky);
        let seen = if (v#screenReflections) Vec3Expr.Add(Vec3Expr.Mul(environment, Vec3Expr.In(Vec3Input.ScreenReflectionKeep)), Vec3Expr.In(Vec3Input.ScreenReflectionColor)) else environment;
        Vec3Expr.Mul(seen, fresnel)

    /// 跳ね返りの向き（長さ 1）。粗いほど向きを法線の側へ寄せる（r と n の間を roughness² でつなぎ、長さ 1 にそろえる）。withSurface の中で使う。
    def reflectionDirection(): Vec3Expr =
        let n = Vec3Expr.In(Vec3Input.Normal);
        let reflected = Vec3Expr.Sub(Vec3Expr.Scale(n, ScalarExpr.Mul(ScalarExpr.Num(2.0), ScalarExpr.Ref("nv"))), Vec3Expr.Ref("v"));
        let bent = Vec3Expr.Mix(reflected, n, ScalarExpr.Mul(ScalarExpr.Ref("roughness"), ScalarExpr.Ref("roughness")));
        normalized("q", bent)

    /// 長さ 1 にそろえた v（長さがほぼ 0 の時は 0 のまま。名前 name は一時の Let の名前）。
    def normalized(name: String, v: Vec3Expr): Vec3Expr =
        Vec3Expr.Let(name, v, Vec3Expr.Scale(Vec3Expr.Ref(name),
            ScalarExpr.InverseSqrt(ScalarExpr.Max(ScalarExpr.Dot(Vec3Expr.Ref(name), Vec3Expr.Ref(name)), ScalarExpr.Num(1.0e-12)))))

    /// 環境マップを読む向き（長さ 1・world）。入力は Position・Normal・Albedo・Eye・MetallicRoughness（pbrModel と同じ）と箱の 4 つ（EnvironmentBox…・EnvironmentBoxOn）。
    /// 箱が無ければ跳ね返りの向き。箱があれば、点から跳ね返りの向きへ伸ばした線が箱の内側の面と交わる点の、箱の center からの向き（Unity の Box Projection と同じ）。
    pub def environmentDirection(): Vec3Expr =
        withSurface(Vec3Expr.Select(Cond.Greater(ScalarExpr.In(ScalarInput.EnvironmentBoxOn), ScalarExpr.Num(0.0)),
                                    boxProjected(), reflectionDirection()))

    /// 点から跳ね返りの向きへ出る線が箱の面（向かう側の面）と交わる所までの距離 t で、箱の中の点 p + r × t の center からの向き（長さ 1）。
    /// 点が箱の外にあって t が負になる時は 0 にする（点そのものから見る）。軸に平行な線（成分が 1e−9 以下）はその軸の面に当たらない。
    def boxProjected(): Vec3Expr =
        let r = Vec3Expr.Ref("reflected");
        let hit = Vec3Expr.Add(Vec3Expr.In(Vec3Input.Position), Vec3Expr.Scale(r, ScalarExpr.Ref("reach")));
        let reach = ScalarExpr.Max(ScalarExpr.Num(0.0), ScalarExpr.Min(slabDistance(ScalarExpr.X), ScalarExpr.Min(slabDistance(ScalarExpr.Y), slabDistance(ScalarExpr.Z))));
        Vec3Expr.Let("reflected", reflectionDirection(),
        Vec3Expr.LetScalar("reach", reach,
            normalized("offset", Vec3Expr.Sub(hit, Vec3Expr.In(Vec3Input.EnvironmentBoxCenter)))))

    /// 1 軸の、点から跳ね返りの向きへ出る線が箱の面に当たるまでの距離（pick = その軸の成分を取る）。向かう側の面（成分が正なら max・負なら min）で測る。
    def slabDistance(pick: Vec3Expr -> ScalarExpr): ScalarExpr =
        let r = pick(Vec3Expr.Ref("reflected"));
        let plane = ScalarExpr.Select(Cond.Greater(r, ScalarExpr.Num(0.0)), pick(Vec3Expr.In(Vec3Input.EnvironmentBoxMax)), pick(Vec3Expr.In(Vec3Input.EnvironmentBoxMin)));
        let parallel = Cond.Greater(ScalarExpr.Num(1.0e-9), ScalarExpr.Max(r, ScalarExpr.Sub(ScalarExpr.Num(0.0), r)));
        ScalarExpr.Select(parallel, ScalarExpr.Num(1.0e30), ScalarExpr.Div(ScalarExpr.Sub(plane, pick(Vec3Expr.In(Vec3Input.Position))), r))

    /// 向き d（長さ 1）で環境マップ（正距円筒）を読む座標。u = 0.5 + atan2(d.x, −d.z) / 2π・v = 0.5 − asin(d.y) / π（v = 0 が絵の上 = 真上）。
    /// 向きは座標の約束（Scene3d の頭）のまま: 絵の真ん中（u = 0.5）が −Z・u = 0.75 が +X・u = 0 と 1 の継ぎ目が +Z。
    pub def environmentUvOf(d: Vec3.Vec3): (Float64, Float64) =
        (0.5 + Num.atan2(d#x, 0.0 - d#z) / (2.0 * Num.pi()), 0.5 - Num.asin(Float64.max(-1.0, Float64.min(1.0, d#y))) / Num.pi())

    /// 環境マップを読む段（roughness × 最後の段。levels = 段の数）。GPU は Render3dShaders.environmentColorAt が同じ式を木で書く。
    pub def environmentLodOf(roughness: Float64, levels: Int32): Float64 =
        roughness * Int32.toFloat64(Int32.max(1, levels) - 1)

    /// 点光源 1 本の鏡面（withSurface の中の光のループで使う）。
    def pointSpecular(v: LightVariant): Vec3Expr =
        bindAttenuationAndFacing(false, v, whenReached(Cond.Greater(ScalarExpr.Ref("k"), ScalarExpr.Num(0.0)),
            specularTerm(pointShadowed(v, Vec3Expr.Scale(Vec3Expr.LightField(Vec3LightField.Color), ScalarExpr.Ref("att"))))))

    def spotSpecular(v: LightVariant): Vec3Expr =
        spotGate(false, v, whenReached(Cond.And(Cond.Greater(ScalarExpr.Ref("k"), ScalarExpr.Num(0.0)), Cond.Greater(ScalarExpr.Ref("cone"), ScalarExpr.Num(0.0))),
            specularTerm(
                Vec3Expr.Scale(Vec3Expr.Scale(Vec3Expr.Scale(Vec3Expr.LightField(Vec3LightField.Color), ScalarExpr.Ref("att")), ScalarExpr.Ref("cone")),
                               ScalarExpr.Ref("lit")))))

    /// 太陽の鏡面（withSurface の中。点光源・スポットと同じ式で、l = 太陽への向き・power = SunColor × SunLit）。太陽が無い時は l = 0 で facing = 0 になり、重い式を飛ばす。
    def sunSpecular(): Vec3Expr =
        Vec3Expr.Let("l", Vec3Expr.In(Vec3Input.SunDirection),
        Vec3Expr.LetScalar("facing", sunFacing(),
            whenReached(Cond.Greater(ScalarExpr.Ref("facing"), ScalarExpr.Num(0.0)),
                        specularTerm(Vec3Expr.Scale(Vec3Expr.In(Vec3Input.SunColor), ScalarExpr.In(ScalarInput.SunLit))))))

    /// 太陽の拡散（lightingModel の足し算の最後・Toon の内側）。color × intensity × facing × sunLit。lightmap の面（lightmapLightingModel）には足さない
    /// （ベイクに含めるのが普通で二重になる。鏡面は足す）。太陽が無い時は SunColor = 0 なので 0 を足すだけ。
    def sunLight(thin: Bool, v: LightVariant): Vec3Expr =
        Vec3Expr.LetScalar("sunFacing", sheetFacing(thin, sunFacing(), Vec3Expr.In(Vec3Input.SunDirection)),
            diffuseScaled(v, Vec3Expr.Scale(Vec3Expr.Scale(Vec3Expr.In(Vec3Input.SunColor), ScalarExpr.Ref("sunFacing")), ScalarExpr.In(ScalarInput.SunLit))))

    /// 太陽の facing = clamp01(wrap + n·l)（点光源・スポットと同じ形）。
    def sheetFacing(thin: Bool, front: ScalarExpr, direction: Vec3Expr): ScalarExpr =
        if (not thin) front else
            let back = ScalarExpr.Clamp01(ScalarExpr.Sub(ScalarExpr.Num(0.0), ScalarExpr.Dot(Vec3Expr.In(Vec3Input.Normal), direction)));
            ScalarExpr.Add(front, ScalarExpr.Mul(ScalarExpr.Num(0.55), back))

    def sunFacing(): ScalarExpr =
        ScalarExpr.Clamp01(ScalarExpr.Add(ScalarExpr.Num(wrap()), ScalarExpr.Dot(Vec3Expr.In(Vec3Input.Normal), Vec3Expr.In(Vec3Input.SunDirection))))

    /// reached が真の時だけ body を計算し、偽なら 0（光が届かない・面が光に背を向けている時に、鏡面の重い式を飛ばす。値は変わらない — facing か att か cone が 0 なら鏡面も 0）。
    def whenReached(reached: Cond, body: Vec3Expr): Vec3Expr =
        Vec3Expr.Select(reached, body, Vec3Expr.Make(ScalarExpr.Num(0.0), ScalarExpr.Num(0.0), ScalarExpr.Num(0.0)))

    /// x の 5 乗（Fresnel の項）。
    // WhyNot: Pow(x, 5) を使わない — GLSL の pow は log2 と exp2 の 2 つの重い命令で、光 1 本ごとに走る。掛け算 3 回で済む。
    def fifthPower(x: ScalarExpr): ScalarExpr =
        let a = ScalarExpr.Ref("base");
        ScalarExpr.Let("base", x, ScalarExpr.Mul(ScalarExpr.Mul(ScalarExpr.Mul(a, a), ScalarExpr.Mul(a, a)), a))

    /// 光 1 本の鏡面。power = color × intensity × att（スポットは × cone × shadowLit）。bindAttenuationAndFacing の中で、withSurface の値を読んで使う。
    def specularTerm(power: Vec3Expr): Vec3Expr =
        let n = Vec3Expr.In(Vec3Input.Normal);
        let one = ScalarExpr.Num(1.0);
        let alpha = ScalarExpr.Ref("alpha");
        let alphaSq = ScalarExpr.Ref("alphaSq");
        let h = Vec3Expr.Ref("h");
        let hSq = ScalarExpr.Ref("hSq");
        let normalized = (e: ScalarExpr) -> ScalarExpr.Max(ScalarExpr.Num(0.0), ScalarExpr.Mul(e, ScalarExpr.Ref("invH")));
        let spread = ScalarExpr.Add(ScalarExpr.Mul(ScalarExpr.Mul(ScalarExpr.Ref("nh"), ScalarExpr.Ref("nh")), ScalarExpr.Sub(alphaSq, one)), one);
        let fZero = Vec3Expr.Ref("fZero");
        let fresnel = Vec3Expr.Add(fZero, Vec3Expr.Scale(Vec3Expr.Sub(Vec3Expr.Make(one, one, one), fZero), fifthPower(ScalarExpr.Sub(one, ScalarExpr.Ref("vh")))));
        let amount = ScalarExpr.Mul(ScalarExpr.Div(ScalarExpr.Ref("dScale"), ScalarExpr.Mul(ScalarExpr.Ref("spread"), ScalarExpr.Ref("spread"))),
                                    ScalarExpr.Mul(smithOne(ScalarExpr.Ref("facing"), alpha), ScalarExpr.Ref("viewTerm")));
        Vec3Expr.Let("h", Vec3Expr.Add(Vec3Expr.Ref("l"), Vec3Expr.Ref("v")),
        Vec3Expr.LetScalar("hSq", ScalarExpr.Dot(h, h),
        Vec3Expr.LetScalar("invH", ScalarExpr.Select(Cond.Greater(ScalarExpr.Num(1.0e-24), hSq), ScalarExpr.Num(0.0), ScalarExpr.InverseSqrt(hSq)),
        Vec3Expr.LetScalar("nh", normalized(ScalarExpr.Dot(n, h)),
        Vec3Expr.LetScalar("vh", normalized(ScalarExpr.Dot(Vec3Expr.Ref("v"), h)),
        Vec3Expr.LetScalar("spread", spread,
            Vec3Expr.Scale(Vec3Expr.Mul(power, fresnel), amount)))))))

    /// α の下限（roughness 0 の鏡で D が無限にならないように）。
    def minAlpha(): Float64 = 0.002

    /// 絶縁体の F0（水・ガラス・樹脂の標準の 4%）。
    def dielectricF0(): Float64 = LightModel3d.Internal.dielectricF0()

    /// n·v の下限（縁で 0 割りにならないように）。
    def minNormalView(): Float64 = LightModel3d.Internal.minNormalView()


    /// 映り込みに使う空の 3 色（線形の量）と curve。場面に空があればその空・無ければ ambient + hemisphere の色（真っ黒にしない）。
    /// GL の uniform と CPU の描き手の引数は、この値を同じに入れる。
    pub def reflectionSkyOf(scene: Scene3d.Scene3dCmd): { zenith = Color, horizon = Color, ground = Color, curve = Float64 } =
        match scene#sky {
            case Some(sky) =>
                let f = Scene3d.skyFieldsOf(sky);
                { zenith = Texture3d.srgbToLinearColor(f#zenith), horizon = Texture3d.srgbToLinearColor(f#horizon),
                  ground = Texture3d.srgbToLinearColor(f#ground), curve = Scene3d.Backend.skyCurveOf(sky) }
            case None =>
                let a = Texture3d.srgbToLinearColor(scene#environment#ambient);
                let h = scene#environment#hemisphere;
                let c = { r = a#r + h, g = a#g + h, b = a#b + h };
                { zenith = c, horizon = c, ground = c, curve = 1.0 }
        }

    /// 空の太陽の値（SkySunDirection・SkySunDisk・SkySunGlow・SkySunInnerCos・SkySunOuterCos・SkySunGlowPower に入れる値）。
    /// toSun = 太陽への向き（長さ 1）・disk と glow = 線形の量の色・glowPower = にじみの広い山の指数（0 なら描かない）。
    pub type alias SkySunValues = { toSun = Vec3.Vec3, disk = Color, glow = Color, innerCos = Float64, outerCos = Float64, glowPower = Float64 }

    /// 空 sky の太陽の値（空が無い・太陽が無い・向きの長さが 0・円盤もにじみも 0 以下なら描かない値）。GL・WebGPU の uniform と CPU の描き手の引数は、この値を同じに入れる。
    /// 円盤の縁は半径の ±15% でなめらかにつなぐ。にじみの指数 P は cos(glowSpread)^P = 1 / 2 になる数（glowSpread は 0.1〜89 度に丸める）。
    pub def skySunValuesOf(sky: Option[Scene3d.Sky3d]): SkySunValues =
        let off = { toSun = Vec3.zero(), disk = { r = 0.0, g = 0.0, b = 0.0 }, glow = { r = 0.0, g = 0.0, b = 0.0 }, innerCos = 1.0, outerCos = 1.0, glowPower = 0.0 };
        sky |> Option.flatMap(s -> Scene3d.skyFieldsOf(s)#sun) |> Option.map(skySunValuesFrom(off)) |> Option.getWithDefault(off)

    def skySunValuesFrom(off: SkySunValues, sun: Scene3d.SkySun): SkySunValues =
        let len = Vec3.length(sun#direction);
        let intensity = Float64.max(0.0, sun#intensity);
        let glow = Float64.max(0.0, sun#glow);
        if (not (len > 1.0e-12) or (intensity <= 0.0 and glow <= 0.0)) off
        else {
            let toRadians = (deg: Float64) -> deg * Num.pi() / 180.0;
            let radius = toRadians(Num.clamp(0.0, 179.0, sun#angularDiameter)) * 0.5;
            let innerCos = Num.cos(radius * 0.85);
            let outerCos = Float64.min(Num.cos(radius * 1.15), innerCos - 1.0e-4);
            let spread = toRadians(Num.clamp(0.1, 89.0, sun#glowSpread));
            let linear = Texture3d.srgbToLinearColor(sun#color);
            let scaled = (k: Float64) -> { r = linear#r * k, g = linear#g * k, b = linear#b * k };
            { toSun = Vec3.mul(sun#direction, -1.0 / len), disk = scaled(intensity), glow = scaled(glow),
              innerCos = innerCos, outerCos = outerCos, glowPower = Num.log(0.5) / Num.log(Num.cos(spread)) }
        }

    /// lightmap から読んだ値を、光の足し算に入れる線形の量へ。
    def bakedLight(): Vec3Expr =
        let s = Vec3Expr.In(Vec3Input.LightmapColor);
        let linear = Vec3Expr.Select(Cond.Greater(ScalarExpr.In(ScalarInput.LightmapSrgb), ScalarExpr.Num(0.0)), Vec3Expr.SrgbToLinear(s), s);
        let zero = Vec3Expr.Make(ScalarExpr.Num(0.0), ScalarExpr.Num(0.0), ScalarExpr.Num(0.0));
        Vec3Expr.Max(zero, Vec3Expr.Scale(linear, ScalarExpr.In(ScalarInput.LightmapIntensity)))

    def pointLight(thin: Bool, v: LightVariant): Vec3Expr =
        bindAttenuationAndFacing(thin, v, pointShadowed(v, diffuseScaled(v, Vec3Expr.Scale(Vec3Expr.LightField(Vec3LightField.Color), ScalarExpr.Ref("k")))))

    def spotLight(thin: Bool, v: LightVariant): Vec3Expr =
        spotGate(thin, v, diffuseScaled(v, Vec3Expr.Scale(Vec3Expr.Scale(Vec3Expr.Scale(Vec3Expr.LightField(Vec3LightField.Color), ScalarExpr.Ref("k")), ScalarExpr.Ref("cone")),
                                                    ScalarExpr.Ref("lit"))))

    /// 点光源 1 本の光 e に影の割合を掛ける（変種 pointShadows の時だけ）。
    // WhyNot: k > 0 の Select で囲まない — 割合は木の外で画素ごとに 1 回求めた値を読むだけで、引く重さはループの中に無い。
    def pointShadowed(v: LightVariant, e: Vec3Expr): Vec3Expr =
        if (v#pointShadows) Vec3Expr.Scale(e, ScalarExpr.In(ScalarInput.PointShadowLit)) else e

    /// 拡散の光 e に、Physical なら 1/π を掛ける（Legacy は掛けない。入力で選ぶ変種は Select で 1/π か 1）。
    def diffuseScaled(v: LightVariant, e: Vec3Expr): Vec3Expr = match v#lightUnits {
        case Some(Scene3d.LightUnits.Legacy)   => e
        case Some(Scene3d.LightUnits.Physical) => Vec3Expr.Scale(e, ScalarExpr.Num(1.0 / Num.pi()))
        case None => Vec3Expr.Scale(e, ScalarExpr.Select(Cond.Greater(ScalarExpr.In(ScalarInput.PhysicalUnits), ScalarExpr.Num(0.0)),
                                                         ScalarExpr.Num(1.0 / Num.pi()), ScalarExpr.Num(1.0)))
    }

    /// スポット 1 本の cone と shadowLit を、bindAttenuationAndFacing の名前に足して body の中で使えるようにする。
    def spotGate(thin: Bool, v: LightVariant, body: Vec3Expr): Vec3Expr =
        let cone = ScalarExpr.Smoothstep(ScalarExpr.LightField(ScalarLightField.OuterCos), ScalarExpr.LightField(ScalarLightField.InnerCos),
                                         ScalarExpr.Sub(ScalarExpr.Num(0.0), ScalarExpr.Dot(Vec3Expr.Ref("l"), Vec3Expr.LightField(Vec3LightField.Direction))));
        // WhyNot: 地図をいつも引かない — 掛ける先が 0 なので結果は同じで、pcf の (2r+1)² 回が無駄になる。
        let lit = ScalarExpr.Select(Cond.And(Cond.Greater(ScalarExpr.Ref("k"), ScalarExpr.Num(0.0)), Cond.Greater(ScalarExpr.Ref("cone"), ScalarExpr.Num(0.0))),
                                    ScalarExpr.In(ScalarInput.ShadowLit), ScalarExpr.Num(1.0));
        bindAttenuationAndFacing(thin, v, Vec3Expr.LetScalar("cone", cone, Vec3Expr.LetScalar("lit", lit, body)))

    /// 今の光から点へ届く量 k = att × facing と、点から光への向き l（長さ 1）を body の中で使えるようにする。
    // WhyNot: 向きを Sqrt で長さを出してから 1 / 長さ で求めない — GL で sqrt と割り算の 2 つになり、光 1 本ごとに重い演算が 1 つ増える
    //   （fragment の重い部屋の窓で 1 コマの時間が約 7% 増えた）。InverseSqrt は GL の inversesqrt 1 つ。
    def bindAttenuationAndFacing(thin: Bool, v: LightVariant, body: Vec3Expr): Vec3Expr =
        let dSq = ScalarExpr.Ref("dSq");
        let ratio = ScalarExpr.Div(dSq, ScalarExpr.Max(ScalarExpr.LightField(ScalarLightField.RangeSquared), ScalarExpr.Num(1.0e-12)));
        let window = ScalarExpr.Let("ratio", ratio,
                     ScalarExpr.Let("window", ScalarExpr.Clamp01(ScalarExpr.Sub(ScalarExpr.Num(1.0), ScalarExpr.Mul(ScalarExpr.Ref("ratio"), ScalarExpr.Ref("ratio")))),
                         ScalarExpr.Div(ScalarExpr.Mul(ScalarExpr.Ref("window"), ScalarExpr.Ref("window")),
                                        ScalarExpr.Max(ScalarExpr.Mul(dSq, ScalarExpr.In(ScalarInput.InverseUnitsPerMeterSquared)), ScalarExpr.Num(1.0e-4)))));
        let legacyFalloff = ScalarExpr.Max(ScalarExpr.Num(0.0), ScalarExpr.Sub(ScalarExpr.Num(1.0), ratio));
        // WhyNot: Legacy の時も falloff を att の Let の中へ畳まない — 生成する字の名前と並びが変わり、既定の GLSL の字が変える前とずれる。
        let legacyBody = Vec3Expr.LetScalar("falloff", legacyFalloff,
                         Vec3Expr.LetScalar("att", ScalarExpr.Mul(ScalarExpr.Ref("falloff"), ScalarExpr.Ref("falloff")), facingAndBody(thin, body)));
        let attBody = (att: ScalarExpr) -> Vec3Expr.LetScalar("att", att, facingAndBody(thin, body));
        let afterDistance = match v#lightUnits {
            case Some(Scene3d.LightUnits.Legacy)   => legacyBody
            case Some(Scene3d.LightUnits.Physical) => attBody(window)
            case None => attBody(ScalarExpr.Select(Cond.Greater(ScalarExpr.In(ScalarInput.PhysicalUnits), ScalarExpr.Num(0.0)), window,
                                                   ScalarExpr.Let("falloff", legacyFalloff, ScalarExpr.Mul(ScalarExpr.Ref("falloff"), ScalarExpr.Ref("falloff")))))
        };
        Vec3Expr.Let("d", Vec3Expr.Sub(Vec3Expr.LightField(Vec3LightField.Position), Vec3Expr.In(Vec3Input.Position)),
        Vec3Expr.LetScalar("dSq", ScalarExpr.Dot(Vec3Expr.Ref("d"), Vec3Expr.Ref("d")), afterDistance))

    /// att と d・dSq を束ねた後の、向き l・facing・k を body の中で使えるようにする。
    def facingAndBody(thin: Bool, body: Vec3Expr): Vec3Expr =
        let dSq = ScalarExpr.Ref("dSq");
        Vec3Expr.LetScalar("inv", ScalarExpr.Select(Cond.Greater(ScalarExpr.Num(1.0e-24), dSq), ScalarExpr.Num(0.0), ScalarExpr.InverseSqrt(dSq)),
        Vec3Expr.Let("l", Vec3Expr.Scale(Vec3Expr.Ref("d"), ScalarExpr.Ref("inv")),
        Vec3Expr.LetScalar("facing", sheetFacing(thin, ScalarExpr.Clamp01(ScalarExpr.Add(ScalarExpr.Num(wrap()), ScalarExpr.Dot(Vec3Expr.In(Vec3Input.Normal), Vec3Expr.Ref("l")))), Vec3Expr.Ref("l")),
        Vec3Expr.LetScalar("k", ScalarExpr.Mul(ScalarExpr.Ref("att"), ScalarExpr.Ref("facing")), body))))

    // ════════════════════════════════════════════════════════
    // CPU の描き手へ渡す光の並び
    // ════════════════════════════════════════════════════════

    /// 点光源 1 本の欄の数（位置 3・color × intensity 3・range²）。
    pub def pointStride(): Int32 = 7

    /// スポット 1 本の欄の数（位置 3・向き 3・外の cos・内の cos・color × intensity 3・range²）。
    pub def spotStride(): Int32 = 12

    /// 点光源を 1 本の Vector に並べた物（1 本 = pointStride() 個）。生成した SoftRaster3dLight の点光源の輪が読む。
    // WhyNot: 光をレコードの列のまま画素ごとに読ませない — レコードの欄は名前で引くので、画素 × 光の数だけ重くなる。
    pub def packPointLights(lights: List[Scene3d.PointLight]): Vector[Float64] =
        lights |> List.flatMap(l ->
            l#position#x :: l#position#y :: l#position#z ::
            l#color#r * l#intensity :: l#color#g * l#intensity :: l#color#b * l#intensity ::
            rangeSquared(l#range) :: Nil) |> List.toVector

    /// スポットを 1 本の Vector に並べた物（1 本 = spotStride() 個）。
    pub def packSpotLights(lights: List[Scene3d.SpotLight]): Vector[Float64] =
        lights |> List.flatMap(l -> {
            let dir = Vec3.normalized(Vec3.sub(l#target, l#position));
            let edge = Scene3d.Backend.spotConeOf(l);
            l#position#x :: l#position#y :: l#position#z :: dir#x :: dir#y :: dir#z ::
            edge#outerCos :: edge#innerCos ::
            l#color#r * l#intensity :: l#color#g * l#intensity :: l#color#b * l#intensity ::
            rangeSquared(l#range) :: Nil
        }) |> List.toVector

    def rangeSquared(range: Float64): Float64 =
        let r = Float64.max(range, 1.0e-6);
        r * r

    /// 光の種類。
    enum LightKind with Eq, Order {
        case Point
        case Spot
    }

    def strideOf(kind: LightKind): Int32 = match kind {
        case LightKind.Point => pointStride()
        case LightKind.Spot  => spotStride()
    }

    /// 欄の並びの中の位置（その種類の光に無い欄は None）。
    def vec3FieldOffset(kind: LightKind, field: Vec3LightField): Option[Int32] = match (kind, field) {
        case (LightKind.Point, Vec3LightField.Position)  => Some(0)
        case (LightKind.Point, Vec3LightField.Color)     => Some(3)
        case (LightKind.Point, Vec3LightField.Direction) => None
        case (LightKind.Spot, Vec3LightField.Position)   => Some(0)
        case (LightKind.Spot, Vec3LightField.Direction)  => Some(3)
        case (LightKind.Spot, Vec3LightField.Color)      => Some(8)
    }

    def scalarFieldOffset(kind: LightKind, field: ScalarLightField): Option[Int32] = match (kind, field) {
        case (LightKind.Point, ScalarLightField.RangeSquared) => Some(6)
        case (LightKind.Point, ScalarLightField.OuterCos)     => None
        case (LightKind.Point, ScalarLightField.InnerCos)     => None
        case (LightKind.Spot, ScalarLightField.OuterCos)      => Some(6)
        case (LightKind.Spot, ScalarLightField.InnerCos)      => Some(7)
        case (LightKind.Spot, ScalarLightField.RangeSquared)  => Some(11)
    }
}
