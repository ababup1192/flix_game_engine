// Render3d — 3D の場面（Scene3d.RenderCmd）を GL で深度つきで描く。メッシュの置き場・3D のプログラムを持つ。
// makeRenderer で Scene3dRenderer.Renderer として 2D の描き手へ渡り、2D の並びの z の 1 点で draw が呼ばれる。その中だけ深度で前後を決めて、GL の状態を元へ戻して返す。
// 座標の約束（左手系・表の面は時計回り）は engine の scene3d/Scene3d.flix の頭。
// 光の uniform は Render3d.Light・影の地図は Render3d.Shadow・材質のある置いた物と場面の絵は Render3d.Material（render_gl/src/Render3d/）・シェーダーの字は Render3dGlsl。
// 置いた物を batch に分けて並べる計画（GL を呼ばない）は Render3d.ScenePlan・不透明の batch の行は Render3d.SceneList・その行を GL で流すのは Render3d.GlRows。
//
// 光・かすみ・空の式の元は engine の LightModel3d の木。GLSL は木から作り（Render3dGlsl）、CPU の描き手は木から生成した関数を回す。
//   色 = 頂点の色 × tint × light。
//   材質のある物は 色 = fog(albedo × tint × light) + emission（頂点の色は掛けない）。cutout なら α < 材質のしきい値（既定 0.5）を捨てる。
//   材質の Tex は unit 0〜5（ShaderDoc.materialTexReads の並び・上限 Scene3d.maxMaterialTextures()）に貼り、材質を描いた後に
//   その unit の sampler を外して unit 0 へ戻す（ビルボードと 2D の面が unit 0 で読む）。法線マップは unit 6・スポットの影の地図は unit 7・太陽の影の地図は unit 13・
//   点光源の影の atlas は unit 14。
//   骨つきの物の joint 行列は unit 10 の絵（Render3d.GlRows.JointTexture・行の割り当ては Render3d.PoseRows）を頂点シェーダーが読む。行は prepare の中で 1 回だけ決めて MeshDraw に持たせる。
//   同じ形と材質の物は batch （Render3d.Batch）にして 1 回の instanced draw で描き、batch にならない物も instance 数 1 で同じプログラムで描く。world・法線の行列・tint・emissionIntensity・joint の行は
//   1 体ごとの値で、unit 11 の絵（Render3d.GlRows.Instancing・並びは Render3d.InstanceValues）を頂点シェーダーが uInstanceBase + gl_InstanceID で読む。
//   法線マップ（uv つきの形だけ）: T = normalize(T − N (N·T))・B = cross(N, T) × w・c = 絵の rgb・
//   m = ((c.x·2 − 1)·s, (c.y·2 − 1)·s, c.z·2 − 1)・n' = normalize(T m.x + B m.y + N m.z)。光の計算は n'、Spec の Normal は当てる前の N。
//   ビルボードの法線はカメラへ向く向き（−forward）。Output.Depth の灰色は目からの距離で (d − near) / range。
//   半透明（材質の blend）・両面（doubleSided）・空（sky）の約束は SoftRaster3d の頭と同じ:
//   描く順は 不透明（頂点の色 → 材質をプログラムごと）→ ビルボード（来た順の行）→ 半透明（計画 Render3d.ScenePlan が Scene3d.blendOrderOf で並べた行の順・深度は読むが書かない・
//   glBlendFuncSeparate(SRC_ALPHA, ONE_MINUS_SRC_ALPHA, ONE, ONE_MINUS_SRC_ALPHA)・出す α は材質の albedo.a）。
//   両面の材質は GL_CULL_FACE をその物だけ切り、裏の面（!gl_FrontFacing）は光の計算の法線を裏返す。
//   空は深度を消した後、深度を書かずに場面の矩形いっぱいの四角で塗る（向きは Scene3d.skyBasisOf・式は LightModel3d.skyModel）。
// 先に上げた物（Render3d.Preload）は、置き場の上限で捨てる順を後ろへ回す。形と絵は上限に足りなければそれらも捨てて 1 回知らせ、材質のプログラムは大きさの上限が無いので必ず守る。
mod Render3d {
    import fge.gl.GlConst
    import fge.gl.GlContext
    use Render3d.ShaderLibrary.{ShaderSources, glslOrBug}
    use Render3d.Light.{lightDataOf, putLights}
    use Render3d.ProgramKey.{ProgramKind, ShaderVariant, defaultShaderVariant, shaderVariantOf, passVariantOf, billboardVariantOf, lightVariantOf, variantKeyOf, materialKey}
    use Render3d.Batch.{MaterialBatch, MeshBatch}
    use Render3d.ScenePlan.{PlanCaps, ScenePassSpec, coverageOf, groupScenesWith, planScenes}
    use Render3d.SceneList.{SceneList, billboardAt, buildScenePasses, contextOf, firstBillboardRowOf, firstBlendedRowOf, valuesAt}
    use Render3d.GlRows.{SceneInputs, SceneItem, SceneTarget, drawBlendedRows, drawRows, uploadRows}
    use Render3d.Shadow.{bindShadowMap, renderShadows, sweepShadowTargets, unbindShadowMap}
    use Render3d.Material.{MaterialTable, bindEnvironmentMap, releaseEnvironmentMap, blankTextureId, budgetEvictions, resolveMaterials, sweepMaterials, sweepTextures3d}
    use Render3d.Counts.{BatchBreak, Counter, Phase, breakSlotOf, count, countDrawCall, countDrawCallAt, noteDroppedLights, takeCounts, timed}
    use Render3d.Uniforms.{R3dUniform, UniformLocations, put1f, put1i, put2f, put3f, put4f, putMatrix4}

    // ── 型 ──

    /// シェーダーの字の種類（言語を持たない鍵・鍵の字は Render3d.ShaderSourceKey.toKeyString）。新しい pass のシェーダーは case を足し、
    /// 字を引く API の 2 つの実体（Render3dShaders.makeRuntimeProvider と書き出しの表）の match に足す。LitVertex(骨つきか, PS1 風か)・LitFragment(場面の変種)・BillboardVertex(変種, 板の横の向き)・BillboardFragment(ビルボードの変種)・
    /// MeshVertex(骨つきか)・MaterialVertex(材質の頂点の形。wind = 風で揺らす版)・MaterialFragmentTemplate(材質の形, 材質が絵を読むか)・ScreenPassFragment(画面の上の pass)。
    /// MaterialFragmentTemplate の字は材質の部品の所が空いた物（Render3d.ShaderLibrary.withMaterialPart で埋める）。
    pub enum ShaderSourceKey {
        case LitVertex(Bool, Bool)
        case LitFragment(Render3d.ProgramKey.ShaderVariant)
        case BillboardVertex(Render3d.ProgramKey.ShaderVariant, Render3dShaders.BillboardRight)
        case BillboardFragment(Render3d.ProgramKey.ShaderVariant)
        case BillboardShadowFragment
        case SkyVertex
        case SkyFragment
        case DepthFragment
        case BlitVertex
        case BlitFragment
        case MeshVertex(Bool)
        case MaterialVertex({ skinned = Bool, uv = Bool, lightmap = Bool, psx = Bool, wind = Bool })
        case MaterialFragmentTemplate(Render3d.ProgramKey.ProgramKind, Bool)
        case ScreenPassFragment(Render3d.ScreenPasses.ScreenPassKind)
    }

    /// 鍵 → 字の API。その言語に無い種類（GL だけの blit・WebGPU だけのビルボードの影の frag など）と、表に無い鍵は None。
    pub type alias ShaderSourceProvider = { glsl = ShaderSourceKey -> Option[String], wgsl = ShaderSourceKey -> Option[String] }

    /// GPU に置いたメッシュ 1 つ（Render3d.MeshTable の番号で引く）。vbo は位置・法線・色の 9 個ずつを交互に並べた物。
    /// skin = ジョイントの番号と重みの VBO（ジョイントの無い形は None）。
    /// surface = uv（location 5）の VBO（uv の無い形は None）。tangents = タンジェント（location 6）の VBO（要素 1 つ・0 はまだ上げていない）。
    // WhyNot: uv を位置・法線・色の並びへ混ぜない — uv の無い形まで stride が伸び、uv の無い形の頂点バッファの中身が変わる。
    // WhyNot: タンジェントを uv と同じ VBO で形を上げる時に上げない — 法線マップの材質で描く時まで求めずに済ませる（Mesh3d が初めて読む時に求める）。
    pub type alias MeshEntry = {
        vao = Int32, vbo = Int32, ibo = Int32, skin = Option[SkinBuffers], surface = Option[Int32], tangents = Array[Int32, Static], uv2 = Option[Int32],
        indexCount = Int32, vertexCount = Int32
    }

    /// 頂点ごとのジョイントの番号（ivec4・location 3）と重み（vec4・location 4）の VBO。
    // WhyNot: 位置・法線・色の交互の並びへ混ぜない — 番号は整数の属性で、float の並びに入れると骨の無い形まで stride が伸びる。
    pub type alias SkinBuffers = { joints = Int32, weights = Int32 }

    /// GL の左下原点の画素の矩形。
    pub type alias PixelBox = { x = Int32, y = Int32, width = Int32, height = Int32 }

    /// 塗りのシェーダーへ渡す影。tex = 影の地図（深度テクスチャ）・matrix = Scene3d.shadowMatrix（列優先 16 個）・
    /// spotIndex = pickLights の後のスポットの並びの何番目に掛けるか。
    pub type alias ShadowUse = {
        tex = Int32, matrix = Array[Float32, Static], bias = Float64, pcfRadius = Int32, strength = Float64, spotIndex = Int32
    }

    /// 塗りのシェーダーへ渡す太陽の影（Scene3d.directionalShadowOf の値）。bias = 地図の値から引く量（z の単位）・
    /// normalShift = 受ける点を法線の向きへずらす world の長さ・forward = カメラの前の向き・fade = (distance, fadeWidth)。
    pub type alias SunShadowUse = {
        tex = Int32, matrix = Array[Float32, Static], bias = Float64, normalShift = Float64, pcfRadius = Int32, strength = Float64,
        forward = Array[Float32, Static], distance = Float64, fadeWidth = Float64
    }

    /// 塗りのシェーダーへ渡す点光源の影（Scene3d.PointShadows.atlasOf の値を uniform の並びにした物・pointShadowUseOf）。tex = atlas（深度テクスチャ）・
    /// lights = uPointShadow の点光源 8 本分の (slot, A, B, strength)（影を落とさない灯りは slot −1）・atlas = uPointShadowAtlas の (S, 塊の横の数, s, pcf)・
    /// bias = uPointShadowBias の (bias, normalBias)。
    pub type alias PointShadowUse = { tex = Int32, lights = Vector[(Float32, Float32, Float32, Float32)], atlas = (Float32, Float32, Float32, Float32), bias = (Float32, Float32) }

    /// 場面 1 つの影の地図（影を落とすスポットと、太陽と、点光源の atlas。無ければ None）。
    pub type alias SceneShadows = { spot = Option[ShadowUse], sun = Option[SunShadowUse], point = Option[PointShadowUse] }

    /// 影の地図を落とす光の種類。Spot = pickLights の後のスポットの並びの番号・Sun = 太陽（その地図の約束 Scene3d.directionalShadowOf の値）・
    /// Point = 点光源の影の atlas の 1 面（light の面 face。0〜5）。
    enum ShadowLight {
        case Spot(Int32)
        case Sun(Scene3d.SunShadowSetup)
        case Point({ atlas = Scene3d.PointShadows.Atlas, light = Scene3d.PointShadows.ShadowedPointLight, face = Int32 })
    }

    /// 影の地図の描き先 1 枚（深度テクスチャだけを付けた FBO）。width と height = 画素。作る・捨てるのは寿命の表（Render3d.ShadowMaps）が決める。
    type alias ShadowTarget = { fbo = Int32, tex = Int32, width = Int32, height = Int32 }

    /// 影を落とす光 1 つ（光の種類に依らない）。matrix = world → 光の clip（Scene3d が Float64 で出す）・
    /// frustum = 影を落とす物の間引き・settings = mapSize・bias・pcfRadius・strength。
    type alias ShadowCaster = { matrix = Mat4.Mat4, frustum = Frustum.Frustum, settings = Scene3d.ShadowMap }

    /// 影の地図を描く材料。light = 影を落とす光・plain = 骨の無い物・skinned = 骨つきの物（描く順）。
    type alias ShadowPlan[b] = { caster = ShadowCaster, light = ShadowLight, plain = List[b], skinned = List[b] }

    /// 組んだプログラムと、その GLSL が宣言した uniform の location（Render3d.Uniforms の handle で引く）。program が 0 なら組めなかった（locs は空）。
    pub type alias ProgramUniforms = { program = Int32, locs = UniformLocations }

    /// 1 つの場面の目と光と影（置いた物を描くプログラムへ渡す物）。variant = 場面のシェーダーの変種（shaderVariantOf）。
    type alias CameraData = { view = Array[Float32, Static], proj = Array[Float32, Static], lights = LightData, shadows = SceneShadows, variant = ShaderVariant }

    /// billboardVao = 板の VAO（location 0 = 四角の角・1〜4 = 板ごとの値）・billboardVbo = 板ごとの値の VBO・billboardBuf = それへ送る前に詰める入れ物。
    // WhyNot: 板ごとの値の attribute を quadVao に持たせない — quadVao は Design の重ねも使い、そちらは location 1〜4 を読まない。
    type alias Programs = { lit = ProgramUniforms, depth = ProgramUniforms, billboard = ProgramUniforms, blit = ProgramUniforms, quadVao = Int32, quadVbo = Int32,
                            billboardVao = Int32, billboardVbo = Int32, billboardBuf = RenderBuf.Buf }

    /// 骨つきの版のプログラム。
    type alias SkinnedPrograms = { lit = ProgramUniforms, depth = ProgramUniforms }

    /// 置いた物 1 つと、描く時に曲げる Pose（Scene3d.skinningOf。None なら骨の無い版で曲げずに描く）と、その joint texture の行（骨の無い物は 0）。
    /// culled = 視錐台の外なので描かない（形と絵は今のコマで使った物として数え、GPU から捨てない）。
    type alias MeshDraw = { fields = Scene3d.InstanceFields, pose = Option[Pose3d.Pose3d], poseRow = Int32, culled = Bool }

    /// 組んだ材質のプログラム 1 つ。spec・emission・metallicRoughness（材質の metallicRoughnessShade）は組んだ時の物（次に来た材質と比べる）。
    /// known = 同じ GLSL を生むと確かめた材質の参照（最近使った順・Render3d.Material.knownMaterialLimit 個まで。参照が合えば木を比べない）。
    /// paramNames = ShaderGen.compile3d が uParamN に割り当てた名前の並び・texReads = uTexN に貼る (名前, 補間) の並び
    /// （組んだ時の材質の名前。同じプログラムを名前だけ違う材質が使うので、貼る名前は描く材質から引き直す）。
    /// uniforms#program が 0 なら組めなかった。uParamN は paramNames の並び・uTexN・uTexFlipN・uTexLevelsN は texReads の並びの番号（R3dUniform.Param(i) など）。
    type alias MaterialEntry = {
        spec = ShaderDoc.Spec, emission = Option[ShaderDoc.Shade], metallicRoughness = Option[ShaderDoc.Shade],
        known = List[(ShaderDoc.Spec, Option[ShaderDoc.Shade], Option[ShaderDoc.Shade])], paramNames = List[String],
        texReads = List[(String, ShaderDoc.FilterMode)], normalMapped = Bool, lightmapped = Bool, coverage = Bool, uniforms = ProgramUniforms, lastUsed = Int64
    }

    /// 材質の Tex の名前を絵に引く元。textureOf = 全体の登録（project.json・レンダーターゲット）・
    /// own = 場面の textures（Texture3d.name → 絵）。
    type alias TextureSource = { textureOf = String -> Option[Scene3dRenderer.RegisteredTexture] \ IO, own = Map[String, Texture3d.Texture3d] }


    /// 材質の 1 枚を貼る材料。levels = 段の数（1 なら段の無い sampler で段 0 を読む）。
    type alias BoundTexture = { texId = Int32, flipped = Bool, levels = Int32 }

    /// 材質のプログラムを何のために使うか。Color = 光を当てた色・Depth = cutout で抜いた奥行きの灰色。
    enum MaterialPass {
        case Color
        case Depth({ near = Float64, range = Float64 })
    }

    /// 置いた物をどう描くか。Instanced = batch にして 1 回の instanced draw・OneByOne = 全部の物を batch にせず、物ごとの材質で来た順に描く（batch の鍵と順の確かめの比べ相手）。
    pub enum DrawMode with Eq {
        case Instanced
        case OneByOne
    }

    /// 置き場の上限に数える絵の鍵（Render3d.TextureTable3d の鍵）。Scene = 場面の絵（Texture3d の contentHash と段の作り方）・
    /// Copy = 全体の登録の絵の段つきの写し（名前と段の作り方。元の絵が作り直されたら写しも作り直す）。
    // WhyNot: 全体の登録の絵の元のテクスチャに段を足さない — 2D の sprite と面は段の無い元の絵を読む決まりで、そちらの絵を変えない。
    pub enum TextureSlot with Eq, Order, ToString {
        case Scene(String)
        case Copy(String)
    }

    /// 材質の絵 1 枚の読み方 (知らせの中の呼び名, 名前, 使い方)。
    pub type alias TextureRead = (String, String, Texture3d.TextureUse)

    /// 先に上げた物の控え。builtKey = 最後に上げた宣言の key・meshes・programs・textures = 上げた物（置き場の鍵か、材質のプログラムの番号）・
    /// rebuilds = 組み直した世代（新しい物が頭・rebuildStreakLimit() 個まで）・pairs = 先に作る集まりと場面の組・settled = 作り終えた組の番号
    /// （その組の形を meshes に足した物）。
    pub type alias PreloadState = {
        builtKey = Option[DrawCmd.StaticKey], meshes = Set[String], programs = Set[Int32], textures = Set[TextureSlot], rebuilds = List[Int64],
        pairs = Vector[(Scene3d.StaticGroup, Scene3d.Scene3dCmd)], settled = Set[Int32]
    }

    /// 1 つの場面の光を uniform へ渡す形にした物（点光源・スポットは Scene3d.pickLights で選んだ後）。
    type alias LightData = {
        ambient = Array[Float32, Static], hemisphere = Float32, toonSteps = Int32,
        pointCount = Int32, pointPos = Array[Float32, Static], pointColor = Array[Float32, Static], pointRange = Array[Float32, Static],
        spotCount = Int32, spotPos = Array[Float32, Static], spotDir = Array[Float32, Static], spotColor = Array[Float32, Static],
        spotRange = Array[Float32, Static], spotCone = Array[Float32, Static],
        fogOn = Int32, fogColor = Array[Float32, Static], fogRange = Array[Float32, Static], eye = Array[Float32, Static],
        reflectZenith = Array[Float32, Static], reflectHorizon = Array[Float32, Static], reflectGround = Array[Float32, Static], reflectCurve = Float32,
        envOn = Int32, envBoxOn = Int32, envBoxMin = Array[Float32, Static], envBoxMax = Array[Float32, Static], envBoxCenter = Array[Float32, Static],
        envLevels = Float32, envIntensity = Float32, envSrgb = Int32,
        sunDir = Array[Float32, Static], sunColor = Array[Float32, Static], inverseUnitsPerMeterSquared = Float32,
        psx = Array[Float32, Static], psxTarget = Array[Float32, Static], vertexSnap = Float32,
        sh = Array[Float32, Static], skyContribution = Float32, aoValues = Array[Float32, Static]
    }

    /// 3D の描き手の状態（GL の文脈ごとに 1 つ）。meshes = 形の置き場の表（番号と上限）・meshEntriesRef = 表の番号 → GPU に置いたメッシュ。
    pub type alias State = {
        meshes = Render3d.MeshTable.Table,
        meshEntriesRef = Ref[Map[Int32, MeshEntry], Static],
        // 場面の絵を GPU に持つ量の上限（バイト）。
        textureByteBudget = Int64,
        // 場面の絵の置き場の枚数の上限（project.json の scene3dTextureBudgetCount）。
        textureCountBudget = Int32,
        // [新しい鍵を上げたコマが続いた数, 知らせ済みなら 1, このコマで新しい鍵を上げたら 1]。
        uploadStreak = Array[Int32, Static],
        // uploadStreak と同じ形の、材質のプログラムを新しく組んだコマの続き。
        materialStreak = Array[Int32, Static],
        // 初めての場面で組む（3D を使わないゲームは GLSL のコンパイルを払わない）。
        programsRef = Ref[Option[Programs], Static],
        // 骨つきの物を初めて描く時に組む（ジョイントを使わない場面は骨つきの版のコンパイルを払わない）。
        skinnedRef = Ref[Option[SkinnedPrograms], Static],
        // 空を初めて描く時に組む（空を使わない場面は空のプログラムのコンパイルを払わない）。
        skyRef = Ref[Option[ProgramUniforms], Static],
        screenPasses = Render3d.GlScreenPasses.Data,
        // 変種の頂点の色のプログラム（(variantKeyOf, 骨つきか) → location）。その変種の場面を初めて描く時に組む。
        variantLitRef = Ref[Map[(String, Bool), ProgramUniforms], Static],
        // 変種のビルボードのプログラム（variantKeyOf → location）。
        variantBillboardRef = Ref[Map[String, ProgramUniforms], Static],
        // Design の解像度の描き先の寿命の表（(そのコマの Design の場面の並びの番号, 形式の名前) → FBO。形が同じなら使い回す）。
        designTargets = Render3d.SceneTargets.Table[(Int32, String), RenderTargetGl.Entry],
        // 見つからないと知らせたビルボードのテクスチャの名前。
        missingTexturesRef = Ref[Set[String], Static],
        // "3d:" + spec の名前 → 材質のプログラム（2D の Shader 面のキャッシュとは分ける）。
        materialsRef = Ref[Map[String, MaterialEntry], Static],
        // 鍵から外れた材質のプログラム。同じコマの先の物がまだ使うので、endFrame で消す。
        retiredMaterialsRef = Ref[List[Int32], Static],
        // 同じコマで中身の違う材質が同じ名前で来たと知らせた鍵。
        thrashWarnedRef = Ref[Set[String], Static],
        // 材質の uTime（秒）。prepareScenes が毎回置く。
        timeHolder = Array[Float64, Static],
        // 影の地図の描き先の寿命の表（鍵 = (mapSize, 同じ prepareScenes の中で同じ mapSize の何枚目か)）。
        shadowMaps = Render3d.ShadowMaps.Table,
        // 影の地図の鍵 → FBO。
        shadowTargetsRef = Ref[Map[Render3d.ShadowMaps.Key, ShadowTarget], Static],
        // 場面の絵と段つきの写しの表（番号・上限・試し直し）。
        textures3d = Render3d.TextureTable3d.Table,
        // 絵の表の番号 → GL のテクスチャ。
        textureIdsRef = Ref[Map[Int32, Int32], Static],
        // 材質の値の並びの元（Render3d.MaterialValues。計画が行の values を書く時に引く）。
        layoutsRef = Render3d.MaterialValues.Layouts,
        // 材質の絵の sampler（[Repeat Nearest, Repeat Linear, Clamp Nearest, Clamp Linear] の段なし 4 つ・段つき 4 つ。0 は未作成）。
        materialSamplers = Array[Int32, Static],

        // 見つからない材質の絵に貼る 1 × 1 の透明な黒（0 は未作成）。
        blankTexture = Array[Int32, Static],

        // 前に takeCounts してからの数・CPU の区間の時間・組んだ材質のプログラムと、区間を測る時計（FrameDiagnostics.Diagnostics.scene3dCounts の元）。
        counts = Render3d.Counts.Holders,
        // 先に上げた物の控え。
        preloadRef = Ref[PreloadState, Static],
        // joint texture の置き場。
        joints = Render3d.GlRows.DataTexture.DataTextures,
        // 1 体ごとの値のテクスチャの置き場。
        instances = Render3d.GlRows.DataTexture.DataTextures,
        // 計画の側の状態（置いた物の描き方と知らせ済みの鍵。GL の物を持たない）。
        planner = Render3d.ScenePlan.Planner,
        // 動かない物の集まりの持ち越し（Render3d.GlStatic）。
        statics = Render3d.GlStatic.StaticCache,
        // シェーダーの字を引く API（PC はその場で作る・ブラウザは書き出しの時に作った表）。
        shaders = ShaderSources,
        // 続けて描く MultiMesh の詰めた並びの控え（Render3d.InstanceValues.MultiCarry）。
        multiCarry = Render3d.InstanceValues.MultiCarry
    }

    // ── 決まりの数 ──

    /// この数の画面のコマ使われなかった描き先（影の地図と場面の描き先）は GPU から捨てる。
    def idleTargetFrames(): Int64 = 128i64

    /// 置き場の頂点の合計の上限。超えたら古い物から捨てる。
    def vertexBudget(): Int32 = 4000000

    /// 新しい形か材質のプログラムがこの数のコマ続けて作られたら、毎コマ作り直していると知らせる。
    def rebuildStreakLimit(): Int32 = 30

    /// 影の地図を貼るテクスチャの unit（2D の Shader 面は 0 から順に使い、描いた後に unit 0 へ戻す）。
    def shadowTextureUnit(): Int32 = 7

    /// 太陽の影の地図を貼るテクスチャの unit（0〜12 と 14 は使用中。GL 3.3 と WebGL2 が約束する 16 の内）。
    def sunShadowTextureUnit(): Int32 = 13

    /// 点光源の影の atlas を貼るテクスチャの unit（0〜13 は使用中。GL 3.3 と WebGL2 が約束する 16 の内）。
    def pointShadowTextureUnit(): Int32 = 14

    /// 材質の法線マップを貼るテクスチャの unit（材質の絵は 0〜5）。
    def normalMapTextureUnit(): Int32 = 6

    /// ベイクした光（lightmap）を貼るテクスチャの unit（0〜5 は材質の絵・6 は法線マップ・7 は影の地図）。
    def lightmapTextureUnit(): Int32 = 8

    /// 影の無い場面で影の地図の代わりに使う unit（1 × 1 の透明な黒を貼ったままにする）。
    def blankTextureUnit(): Int32 = 9

    /// 環境マップ（周りの景色のパノラマ）を貼るテクスチャの unit（1 つの場面に 1 枚）。
    def environmentTextureUnit(): Int32 = 12

    /// joint texture を貼るテクスチャの unit。
    def jointTextureUnit(): Int32 = 10

    /// 1 体ごとの値のテクスチャを貼るテクスチャの unit。
    def instanceTextureUnit(): Int32 = 11

    def maxShadowMapSize(): Int32 = Scene3d.maxShadowMapSize()

    def maxShadowPcfRadius(): Int32 = Scene3d.maxShadowPcfRadius()

    /// 場面の絵の置き場の上限。megabytes = GPU に持つ量（MB。project.json の scene3dTextureBudgetMB）・
    /// count = 枚数（scene3dTextureBudgetCount）。超えたら今と前のコマで使っていない古い物から捨てる。
    pub type alias TextureBudget = { megabytes = Int32, count = Int32 }

    /// EngineConfig（project.json）の 2 つのキーから場面の絵の置き場の上限を組む。
    def textureBudgetOf(config: GameEngine.EngineConfig): TextureBudget =
        { megabytes = config#scene3dTextureBudgetMB, count = config#scene3dTextureBudgetCount }

    /// 3D の描き手を、空の置き場で作る（textureBudget = 場面の絵の置き場の上限）。
    def fresh(textureBudget: TextureBudget, drawMode: DrawMode, shaders: ShaderSources): State \ IO =
        { shaders = shaders, textureByteBudget = Int32.toInt64(Int32.max(1, textureBudget#megabytes)) * 1048576i64,
          textureCountBudget = Int32.max(1, textureBudget#count), meshes = Render3d.MeshTable.fresh(), meshEntriesRef = Ref.fresh(Static, Map.empty()),
          uploadStreak = Array#{0, 0, 0} @ Static, materialStreak = Array#{0, 0, 0} @ Static, programsRef = Ref.fresh(Static, None),
          skinnedRef = Ref.fresh(Static, None), skyRef = Ref.fresh(Static, None), screenPasses = Render3d.GlScreenPasses.fresh(),
          variantLitRef = Ref.fresh(Static, Map.empty()), variantBillboardRef = Ref.fresh(Static, Map.empty()),
          designTargets = Render3d.SceneTargets.fresh(), missingTexturesRef = Ref.fresh(Static, Set.empty()),
          materialsRef = Ref.fresh(Static, Map.empty()), retiredMaterialsRef = Ref.fresh(Static, Nil),
          thrashWarnedRef = Ref.fresh(Static, Set.empty()), timeHolder = Array#{0.0} @ Static,
          shadowMaps = Render3d.ShadowMaps.fresh(), shadowTargetsRef = Ref.fresh(Static, Map.empty()), textures3d = Render3d.TextureTable3d.fresh(), textureIdsRef = Ref.fresh(Static, Map.empty()),
          layoutsRef = Render3d.MaterialValues.freshLayouts(),
          materialSamplers = Array#{0, 0, 0, 0, 0, 0, 0, 0} @ Static,
          blankTexture = Array#{0} @ Static, counts = Render3d.Counts.freshHolders(), preloadRef = Ref.fresh(Static, Render3d.Preload.empty()),
          joints = Render3d.GlRows.DataTexture.freshTextures(), instances = Render3d.GlRows.DataTexture.freshTextures(),
          planner = Render3d.ScenePlan.freshPlanner(drawMode), statics = Render3d.GlStatic.fresh(), multiCarry = Render3d.InstanceValues.freshMultiCarry() }

    /// 2D の描き手へ渡す 3D の描き手を、空の置き場で作る。場面の絵の置き場の上限は config（project.json）から読む。
    /// シェーダーの字はその場で木から作る（環境変数 FLIX_GE_SHADER_VARIANTS があれば使った鍵を記録する・Render3d.ShaderLibrary.recordingFromEnv）。
    pub def makeRenderer(gl: GlContext, config: GameEngine.EngineConfig, drawMode: DrawMode): Scene3dRenderer.Renderer \ IO =
        makeRendererFrom(gl, config, drawMode, Render3d.ShaderLibrary.recordingFromEnv(Render3dShaders.makeRuntimeProvider()))

    /// makeRenderer の、シェーダーの字を provider から引く版（ブラウザの描き手は書き出しの時に作った表を渡す。記録しない）。
    // WhyNot: makeRenderer に provider の引数を足して 1 本にしない — ブラウザの束から木で字を作る道（makeRuntimeProvider）へ届くと、wasm に木と printer が残る。
    pub def makeRendererWith(gl: GlContext, config: GameEngine.EngineConfig, drawMode: DrawMode, provider: ShaderSourceProvider): Scene3dRenderer.Renderer \ IO =
        makeRendererFrom(gl, config, drawMode, Render3d.ShaderLibrary.withoutRecording(provider))

    def makeRendererFrom(gl: GlContext, config: GameEngine.EngineConfig, drawMode: DrawMode, shaders: ShaderSources): Scene3dRenderer.Renderer \ IO =
        let state = fresh(textureBudgetOf(config), drawMode, shaders);
        { prepare = (gen, textureOf, dest, cmds) -> prepareNumbered(gl, state, gen, textureOf, dest, cmds),
          endFrame = gen -> endFrame(gl, state, gen),
          takeCounts = () -> takeCounts(state#counts),
          readsTexture = readsTexture,
          preload = (gen, textureOf, cmd) -> Render3d.Preload.preload(gl, state, gen, textureOf, cmd) }

    /// 場面のどれかのビルボードが、名前が isName に当たる絵を貼るか（材質の Tex は数えない）。
    pub def readsTexture(isName: String -> Bool, scenes: List[Scene3d.RenderCmd]): Bool =
        List.exists(cmd -> List.exists(b -> isName(Scene3d.billboardFieldsOf(b)#texture), cmd#scene#billboards), scenes)

    /// 場面を先に描いておき、番号で引いて描く形にする。
    def prepareNumbered(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                        dest: Scene3dRenderer.Dest, cmds: List[Scene3d.RenderCmd]): Scene3dRenderer.Prepared \ IO =
        if (List.isEmpty(cmds)) Scene3dRenderer.noScenes()
        else {
            let items = List.toVector(prepareScenes(gl, state, gen, textureOf, dest, cmds));
            { zIndexes = Vector.map(item -> item#cmd#scene#zIndex, items),
              draw = (vp, index) -> { let item = Vector.get(index, items); dest#measure(Render3d.GpuSpans.sceneSpanOf(item#cmd#scene), () -> drawItem(gl, state, gen, textureOf, vp, item)) } }
        }

    // ── 場面を描く（2D の並びの中から）──

    /// Design の解像度の場面を、そのテクスチャへ先に描いておく（2D の並びを描き始める前に呼ぶ）。
    /// dest#framebuffer = 描き終えた後に戻す描き先（今開いているレンダーターゲットか画面）・dest#format = その形式
    /// （Design の中継の描き先も同じ形式で作る — HDR の Pass の中で、中継だけ 0..1 に切られないように）。
    // WhyNot: 2D の並びの途中で FBO を替えて描かない — タイル型の GPU で描き先の出し入れが重く、viewport と scissor の戻し漏れも増える。
    def prepareScenes(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                      dest: Scene3dRenderer.Dest, cmds: List[Scene3d.RenderCmd]): List[SceneItem] \ IO =
        let { counts = counts | _ } = state;
        let { samples = samples, measure = measure, framebuffer = framebuffer, format = format | _ } = dest;
        // 影の地図は全部の場面の姿勢を上げた後に描く — 影の道も同じ行を読む。
        let { plans = plans, lists = lists, materials = materials, jointTexture = jointTexture, instanceTexture = instanceTexture,
              shadowPasses = shadowPasses, carried = carried | _ } = timed(counts, Phase.Split, () -> planFrame(gl, state, gen, textureOf, samples, cmds));
        // 影の地図は Design の場面より先に描く — Design の場面の塗りがその地図を読む。
        let shadows = timed(counts, Phase.Shadows, () -> renderShadows(gl, state, gen, instanceTexture, measure, List.zip(shadowPasses, carried)));
        let designCount = Array#{0} @ Static;
        let shared = { materials = materials, jointTexture = jointTexture, instanceTexture = instanceTexture, framebuffer = framebuffer };
        let items = List.zip(List.zip(plans, lists), List.zip(shadows, carried))
            |> List.map(sceneItemOfPlan(gl, state, gen, textureOf, format, designCount, shared));
        let movedTarget = Array.get(0, designCount) > 0 or List.exists(hasShadowMap, shadows);
        if (movedTarget) gl.bindFramebuffer(GlConst.FRAMEBUFFER, framebuffer) else ();
        items

    /// prepareScenes の、どの場面にも同じ inputs の欄。
    type alias SharedInputs = { materials = MaterialTable, jointTexture = Option[Int32], instanceTexture = Option[Int32], framebuffer = Int32 }

    /// 場面 1 つの計画・行・影の地図・持ち越した集まり（pls）から 2D の並びへ出す形（sceneItemOf）。
    def sceneItemOfPlan(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                        format: RenderTarget.Format, designCount: Array[Int32, Static], shared: SharedInputs,
                        pls: ((Render3d.ScenePlan.ScenePlan[MeshBatch], Render3d.SceneList.ScenePasses), (SceneShadows, List[Render3d.GlStatic.CarriedDraw]))): SceneItem \ IO =
        let ((plan, passes), (shadow, cs)) = pls;
        let inputs = { passes = passes, materials = shared#materials, shadows = shadow, jointTexture = shared#jointTexture,
                       instanceTexture = shared#instanceTexture, carried = cs, framebuffer = shared#framebuffer };
        sceneItemOf(gl, state, gen, textureOf, format, designCount, inputs, plan#cmd)

    /// s が影の地図を 1 枚でも持つか（描き先を替えた）。
    def hasShadowMap(s: SceneShadows): Bool = Option.nonEmpty(s#spot) or Option.nonEmpty(s#sun) or Option.nonEmpty(s#point)

    /// prepareScenes の前半の答え（どれも場面と同じ並び）。plans = 1 体ごとの値の番号を振った計画・lists = 場面の pass と行・
    /// shadowPasses = 影の地図の pass・carried = 持ち越した集まり。
    type alias FramePlan = {
        plans = List[Render3d.ScenePlan.ScenePlan[MeshBatch]], lists = List[Render3d.SceneList.ScenePasses], materials = MaterialTable,
        jointTexture = Option[Int32], instanceTexture = Option[Int32],
        shadowPasses = List[List[Render3d.ShadowMaps.ShadowPass]], carried = List[List[Render3d.GlStatic.CarriedDraw]]
    }

    /// 場面 cmds を計画し、行を組み、姿勢と 1 体ごとの値を上げる（samples = 描き先の標本の数）。
    def planFrame(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                  samples: Int32, cmds: List[Scene3d.RenderCmd]): FramePlan \ IO =
        let caps: PlanCaps = planCapsOf(gl, state);
        let tables: Render3d.SceneList.Tables = tablesOf(gl, state, gen, textureOf);
        let carried: List[List[Render3d.GlStatic.CarriedDraw]] = carriedOfCmds(gl, state, gen, tables, caps, samples, cmds);
        let grouped: Render3d.ScenePlan.Grouped = groupScenesWith(state#planner, caps, samples, perFrameOfCmds(cmds, carried));
        let materials: MaterialTable = resolveMaterials(gl, state, gen, grouped#requests);
        planGrouped(gl, state, gen, tables, caps, materials, grouped, carried)

    // WhyNot: planFrame の本文に後半を並べない — 計画・行・影の地図の呼び先と lambda が 1 つの本文へ展開され、planFrame の Simplifier が重い（下の 2 つも同じ）。
    @DontInline
    def planGrouped(gl: GlContext, state: State, gen: Int64, tables: Render3d.SceneList.Tables, caps: PlanCaps, materials: MaterialTable,
                    grouped: Render3d.ScenePlan.Grouped, carried: List[List[Render3d.GlStatic.CarriedDraw]]): FramePlan \ IO =
        let planner = state#planner;
        let (planned, rows) = planScenes(planner, caps, materials#orders, grouped);
        let joints = Render3d.GlRows.JointTexture.upload(gl, state, gen, rows);
        let (numbered, instances) = Render3d.GlRows.Instancing.upload(gl, state, gen, planned, grouped#members);
        let contexts = List.map(contextOfPlan(tables), numbered);
        let lists = List.zipWith(buildScenePasses, contexts, numbered);
        let shadowPasses = shadowPassesOf(planner, contexts, numbered);
        { plans = numbered, lists = lists, materials = materials, jointTexture = joints, instanceTexture = instances, shadowPasses = shadowPasses, carried = carried }

    @DontInline
    def carriedOfCmds(gl: GlContext, state: State, gen: Int64, tables: Render3d.SceneList.Tables, caps: PlanCaps, samples: Int32,
                      cmds: List[Scene3d.RenderCmd]): List[List[Render3d.GlStatic.CarriedDraw]] \ IO =
        List.map(carriedOfCmd(gl, state, gen, tables, caps, samples), cmds)

    @DontInline
    def perFrameOfCmds(cmds: List[Scene3d.RenderCmd], carried: List[List[Render3d.GlStatic.CarriedDraw]]): List[(Scene3d.RenderCmd, List[Scene3d.Instance3d])] = List.zipWith(perFrameOfCmd, cmds, carried)

    // WhyNot: planFrame の lambda のまま置かない — 呼び先が lambda ごと planFrame へ展開され、planFrame の Simplifier が重い（下の 4 つも同じ）。
    @DontInline
    def carriedOfCmd(gl: GlContext, state: State, gen: Int64, tables: Render3d.SceneList.Tables, caps: PlanCaps, samples: Int32,
                     cmd: Scene3d.RenderCmd): List[Render3d.GlStatic.CarriedDraw] \ IO =
        Render3d.GlStatic.carriedOf(gl, state, gen, tables, coverageOf(caps, samples, cmd#scene), cmd#scene)

    @DontInline
    def perFrameOfCmd(cmd: Scene3d.RenderCmd, cs: List[Render3d.GlStatic.CarriedDraw]): (Scene3d.RenderCmd, List[Scene3d.Instance3d]) =
        (cmd, Render3d.StaticRows.perFrameOf(cmd#scene, List.map(c -> c#carried#rows, cs)))

    def contextOfPlan(tables: Render3d.SceneList.Tables, plan: Render3d.ScenePlan.ScenePlan[MeshBatch]): Render3d.SceneList.Context =
        contextOf(tables, plan#cmd#scene)

    @DontInline
    def shadowPassesOf(planner: Render3d.ScenePlan.Planner, contexts: List[Render3d.SceneList.Context],
                       numbered: List[Render3d.ScenePlan.ScenePlan[MeshBatch]]): List[List[Render3d.ShadowMaps.ShadowPass]] \ IO =
        let shadowUses = Render3d.ShadowMaps.assign(planner, List.map(plan -> plan#shadowPlans, numbered));
        List.zipWith((ctxUses, plan) -> Render3d.ShadowMaps.buildPasses(fst(ctxUses), snd(ctxUses), plan), List.zip(contexts, shadowUses), numbered)

    /// 場面 cmd を 2D の並びへ出す形にする。Design の場面はここで描き先へ描き、designCount（このコマの Design の場面の数）を 1 つ進める。
    def sceneItemOf(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                    format: RenderTarget.Format, designCount: Array[Int32, Static], inputs: SceneInputs, cmd: Scene3d.RenderCmd): SceneItem \ IO =
        let target = match cmd#scene#resolution {
            case Scene3d.Resolution.Native => SceneTarget.Native(inputs)
            case Scene3d.Resolution.Design =>
                let index = Array.get(0, designCount);
                Array.put(index + 1, 0, designCount);
                SceneTarget.Design(renderDesign(gl, state, gen, textureOf, (index, format), inputs, cmd))
        };
        { cmd = cmd, target = target }

    /// 前半の行の番号を振る表（世代 gen）。
    def tablesOf(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO): Render3d.SceneList.Tables \ IO =
        let { meshes = meshes, textures3d = textures3d, layoutsRef = layoutsRef | _ } = state;
        { meshes = meshes, textures = textures3d, layouts = layoutsRef, gen = gen, gpuMip = gl.prefersGpuMipmap(), textureOf = textureOf, flipsTargetV = true }

    /// 計画が backend に聞く描き先の能力。
    def planCapsOf(gl: GlContext, state: State): PlanCaps \ IO =
        let { joints = joints | _ } = state;
        { alphaToOne = gl.hasAlphaToOne(), poseRowLimit = Render3d.GlRows.DataTexture.rowLimit(gl, joints) }

    /// 場面 1 つを 2D の並びの中で描く。描き終えたら viewport を vp へ、scissor を切り、blend を Normal へ戻す。
    def drawItem(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                 vp: Scene3dRenderer.Viewport, item: SceneItem): Unit \ IO =
        let scene = item#cmd#scene;
        let rect = sceneRect(vp, item#cmd);
        let scissor = clipBox(vp, rect, item#cmd#clip);
        if (rect#width <= 0 or rect#height <= 0 or scissor#width <= 0 or scissor#height <= 0) ()
        else match item#target {
            case SceneTarget.Native(inputs)       => timed(state#counts, Phase.Draw, () -> drawScene(gl, state, gen, textureOf,
                                                         { viewport = rect, scissor = scissor, fillBackground = true }, inputs, scene))
            case SceneTarget.Design(Some(target)) => blitDesign(gl, state, rect, scissor, target)
            case SceneTarget.Design(None)         => ()
        };
        gl.viewport(vp#x, vp#y, vp#width, vp#height);
        gl.disable(GlConst.SCISSOR_TEST);
        gl.enable(GlConst.BLEND);
        RenderSprite.applyBlend(gl, DrawCmd.BlendMode.Normal)

    /// 場面の矩形（at・size）を描き先の画素へ写す（量子化は 2D の clip と同じ DrawCmd.clipPixels）。
    def sceneRect(vp: Scene3dRenderer.Viewport, cmd: Scene3d.RenderCmd): PixelBox =
        let (x0, y0, x1, y1) = DrawCmd.clipPixels({ scaleX = vp#scaleX, scaleY = vp#scaleY },
                                                  { position = cmd#at, size = cmd#scene#size });
        { x = vp#x + x0, y = vp#y + vp#height - y1, width = x1 - x0, height = y1 - y0 }

    /// scissor = 場面の矩形 ∩ clip ∩ design 領域（clip が外へはみ出しても黒帯を侵さない）。
    def clipBox(vp: Scene3dRenderer.Viewport, rect: PixelBox, clip: Option[Rect2.Rect2]): PixelBox =
        let area = { x = vp#x, y = vp#y, width = vp#width, height = vp#height };
        let base = intersect(rect, area);
        match clip {
            case None    => base
            case Some(c) =>
                let (x0, y0, x1, y1) = DrawCmd.clipPixels({ scaleX = vp#scaleX, scaleY = vp#scaleY }, c);
                intersect(base, { x = vp#x + x0, y = vp#y + vp#height - y1, width = x1 - x0, height = y1 - y0 })
        }

    def intersect(a: PixelBox, b: PixelBox): PixelBox =
        let x0 = Int32.max(a#x, b#x);
        let y0 = Int32.max(a#y, b#y);
        let x1 = Int32.min(a#x + a#width, b#x + b#width);
        let y1 = Int32.min(a#y + a#height, b#y + b#height);
        { x = x0, y = y0, width = Int32.max(0, x1 - x0), height = Int32.max(0, y1 - y0) }

    // ── Design の解像度 ──

    /// Design の場面を design px の FBO に透明から描く。大きさが 0 以下なら None。1 画素に満たない辺は CPU の描き手と同じ 1 画素で描く。
    def renderDesign(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                     slot: (Int32, RenderTarget.Format), inputs: SceneInputs, cmd: Scene3d.RenderCmd): Option[RenderTargetGl.Entry] \ IO =
        let w = Int32.max(1, Num.floorInt(cmd#scene#size#x + 0.5));
        let h = Int32.max(1, Num.floorInt(cmd#scene#size#y + 0.5));
        if (cmd#scene#size#x <= 0.0 or cmd#scene#size#y <= 0.0) None
        else {
            let target = designTarget(gl, state, gen, slot, w, h);
            RenderTargetGl.bind(gl, target);
            let full = { x = 0, y = 0, width = w, height = h };
            gl.viewport(0, 0, w, h);
            gl.disable(GlConst.SCISSOR_TEST);
            gl.clearColor(0.0f32, 0.0f32, 0.0f32, 0.0f32);
            gl.clear(GlConst.COLOR_BUFFER_BIT);
            timed(state#counts, Phase.Draw, () -> drawScene(gl, state, gen, textureOf, { viewport = full, scissor = full, fillBackground = true }, inputs, cmd#scene));
            gl.disable(GlConst.SCISSOR_TEST);
            Some(target)
        }

    /// (番号, 形式) の Design の描き先（寿命の表 Render3d.SceneTargets。大きさが変わったら作り直し、古い方は捨てる）。gen = 今の世代。
    /// WhyNot: 鍵を番号だけにしない — 画面（Rgba8Unorm）と HDR の Pass で同じ番号の場面を描くと、コマごとに作り直しが続く。
    /// 鍵の形式は Format の名前（Map の鍵には Order が要り、Format は Eq と ToString だけを持つ）。
    def designTarget(gl: GlContext, state: State, gen: Int64, slot: (Int32, RenderTarget.Format), w: Int32, h: Int32): RenderTargetGl.Entry \ IO =
        let (index, format) = slot;
        let shape = { width = w, height = h, format = format, samples = 1 };
        let { designTargets = designTargets, counts = counts | _ } = state;
        let (target, made) = Render3d.SceneTargets.ensure(designTargets, designAllocator(gl), gen, (index, ToString.toString(format)), shape);
        if (made) count(counts, Counter.TargetRebuilds, 1) else ();
        target

    def designAllocator(gl: GlContext): Render3d.SceneTargets.Allocator[RenderTargetGl.Entry] =
        { create = shape -> RenderTargetGl.create(gl, shape#width, shape#height, shape#format), destroy = e -> RenderTargetGl.destroy(gl, e) }

    /// Design の FBO のテクスチャを、場面の矩形へ最も近い画素で α で重ねる。FBO の色は α を掛けた後の値として重ねる
    /// （GL_ONE, GL_ONE_MINUS_SRC_ALPHA）: 透明から描いた FBO に半透明を重ねると、色は src × α・α は α になるため。
    /// 半透明の無い場面の FBO の画素は α が 0（色も 0）か 1 なので、Normal で重ねた時と 1 bit も同じ。
    def blitDesign(gl: GlContext, state: State, rect: PixelBox, scissor: PixelBox, target: RenderTargetGl.Entry): Unit \ IO =
        let programs = programsOf(gl, state);
        if (programs#blit#program == 0) ()
        else {
            gl.viewport(rect#x, rect#y, rect#width, rect#height);
            gl.enable(GlConst.SCISSOR_TEST);
            gl.scissor(scissor#x, scissor#y, scissor#width, scissor#height);
            // WhyNot: R32Float の描き先へ blend で重ねない — WebGL2 は EXT_float_blend が無いと float32 の描き先への blend を誤りにする（奥行きは置き換えで描く）。
            if (target#storedFormat == RenderTarget.Format.R32Float) gl.disable(GlConst.BLEND)
            else {
                gl.enable(GlConst.BLEND);
                gl.blendFunc(GlConst.ONE, GlConst.ONE_MINUS_SRC_ALPHA)
            };
            gl.useProgram(programs#blit#program);
            gl.activeTexture(GlConst.TEXTURE0);
            gl.bindTexture(GlConst.TEXTURE_2D, target#tex);
            gl.bindVertexArray(programs#quadVao);
            put1i(gl, programs#blit#locs, R3dUniform.Image, 0);
            gl.drawArrays(GlConst.TRIANGLES, 0, 6);
            gl.bindVertexArray(0);
            gl.useProgram(0)
        }

    // ── 1 つの場面 ──

    /// 場面 1 つを、今 bind されている描き先の area へ描く。描き終えたら深度・カリングを切り、blend・program・VAO を戻す。
    /// viewport と scissor は呼ぶ側が戻す。stencil には触らない（mask 付きの Shader 面が使う）。
    def drawScene(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                  area: { viewport = PixelBox, scissor = PixelBox, fillBackground = Bool }, inputs: SceneInputs,
                  scene: Scene3d.Scene3dCmd): Unit \ IO =
        let { timeHolder = timeHolder, counts = counts, planner = planner | _ } = state;
        let { time = time, sky = sky, environment = environment, textures = sceneTextures, camera = sceneCamera | _ } = scene;
        let { viewport = viewport, scissor = scissor, fillBackground = fillBackground | _ } = area;
        let { shadows = shadows, framebuffer = framebuffer | _ } = inputs;
        Array.put(time, 0, timeHolder);
        discard programsOf(gl, state);
        let background = if (fillBackground and Option.isEmpty(sky)) environment#background else None;
        let variant = passVariantOf(scene);
        let aoMask = if (variant#ambientOcclusion) Some(Render3d.GlScreenPasses.renderMask(gl, state, textureOf, viewport, framebuffer, scene)) else None;
        beginScene(gl, viewport, scissor, background);
        let source = { textureOf = textureOf, own = sceneTextures |> List.map(t -> (Texture3d.name(t), t)) |> List.toMap };
        let environmentLevels = bindEnvironmentMap(gl, state, gen, source, scene);
        if (fillBackground) drawSky(gl, state, viewport, scene) else ();
        noteDroppedLights(state, scene);
        Render3d.ScenePlan.noteStaticGroupHint(planner, Render3d.StaticRows.itemCountOf(scene), scene);
        let camera = cameraOf(viewport, scene, environmentLevels, shadows, variant);
        uploadSceneRows(gl, state, gen, source, inputs, scene);
        let ctx = { camera = camera, eye = sceneCamera#eye, source = source, billboard = Render3d.VariantPrograms.billboardProgramFor(gl, state, variant), scene = scene,
                    aoMask = aoMask };
        let (callsBefore, meshBefore) = Render3d.Counts.drawCallsSoFar(counts);
        if (Render3d.GpuSpans.skipsColorDraws()) ()
        else if (Render3d.ScreenPasses.isShown(scene)) aoMask |> Option.forEach(Render3d.GlScreenPasses.drawShow(gl, state, viewport, scene))
        else drawPasses(gl, state, gen, ctx, inputs);
        let (callsAfter, meshAfter) = Render3d.Counts.drawCallsSoFar(counts);
        Render3d.ScenePlan.noteDrawCallHint(planner, callsAfter - callsBefore, meshAfter - meshBefore);
        releaseEnvironmentMap(gl, scene);
        endScene(gl)

    /// 場面 scene を viewport へ描く時の目と光の値（environmentLevels = 環境マップの段の数・bindEnvironmentMap）。
    def cameraOf(viewport: PixelBox, scene: Scene3d.Scene3dCmd, environmentLevels: Int32, shadows: SceneShadows, variant: ShaderVariant): CameraData \ IO =
        let sceneCamera = scene#camera;
        let picked = Scene3d.pickLights(scene);
        let lights = Render3d.Light.withScreenAo(viewport#width, viewport#height, scene, withPsxTarget(viewport, lightDataOf(picked, environmentLevels)));
        let view = matrixArray(Camera3d.viewMatrix(sceneCamera));
        let proj = matrixArray(Camera3d.projectionMatrix(sceneCamera, Scene3d.aspectOf(scene)));
        { view = view, proj = proj, lights = lights, shadows = shadows, variant = variant }

    /// 場面の joint texture と 1 体ごとの値のテクスチャを貼り、持ち越した集まりの行と場面の行の形と絵を上げる。
    def uploadSceneRows(gl: GlContext, state: State, gen: Int64, source: TextureSource, inputs: SceneInputs, scene: Scene3d.Scene3dCmd): Unit \ IO =
        let carried = inputs#carried;
        Render3d.GlRows.DataTexture.bind(gl, jointTextureUnit(), inputs#jointTexture);
        Render3d.GlRows.DataTexture.bind(gl, instanceTextureUnit(), inputs#instanceTexture);
        Render3d.GlStatic.setTime(scene#time, carried);
        carried |> List.forEach(c -> uploadRows(gl, state, gen, source, Render3d.GlStatic.inputsOf(inputs, c), 0));
        Render3d.Counts.countInstances(state#counts, 0, List.sumWith(c -> c#carried#rows#combinedAway, carried));
        uploadRows(gl, state, gen, source, inputs, Render3d.StaticRows.itemCountOf(scene) + Render3d.StaticRows.multiMeshCountOf(scene))

    def drawPasses(gl: GlContext, state: State, gen: Int64, ctx: PassContext, inputs: SceneInputs): Unit \ IO =
        inputs#passes |> List.forEach(match (spec, list) -> drawPass(gl, state, gen, ctx, MutSet.empty(Static), inputs, spec, list))

    /// 光の値 d の psxTarget を、描き先の矩形 viewport（GL の左下が原点の画素）にする（PS1 風の変種のディザの格子と頂点の丸めの描き先）。
    def withPsxTarget(viewport: PixelBox, d: LightData): LightData \ IO =
        { psxTarget = Array#{ Int32.toFloat32(viewport#x), Int32.toFloat32(viewport#y), Int32.toFloat32(viewport#width), Int32.toFloat32(viewport#height) } @ Static | d }

    /// drawPass が場面 1 つの中で pass をまたいで使う物。billboard = ビルボードのプログラム・aoMask = SSAO の mask の絵（+ao の場面だけ）。
    type alias PassContext = { camera = CameraData, eye = Vec3.Vec3, source = TextureSource, billboard = ProgramUniforms, scene = Scene3d.Scene3dCmd,
                               aoMask = Option[Int32] }

    /// 場面の pass spec の行 list を描く（形は uploadRows で上げてある）。色の pass は不透明の行 → ビルボードの行 → 半透明の行・奥行きの書き出しは不透明の行 → ビルボードの行。
    /// 持ち越した集まり（inputs#carried）の行は、不透明の行の前に描く（Render3d.GlStatic の頭）。
    // WhyNot: ビルボードの灰色と空の白を spec でなく scene#output で決めたままにする — 場面の pass が 1 つで spec と output が 1 対 1（空は行になっていない）。
    def drawPass(gl: GlContext, state: State, gen: Int64, ctx: PassContext, ready: Render3d.GlRows.PassPrograms,
                 inputs: SceneInputs, spec: ScenePassSpec, list: SceneList): Unit \ IO =
        let camera = ctx#camera;
        match spec {
            case ScenePassSpec.Color =>
                bindShadowMap(gl, inputs#shadows);
                Render3d.GlScreenPasses.bindMask(gl, ctx#aoMask);
                drawCarriedRows(gl, state, gen, ctx, MaterialPass.Color, ready, inputs);
                drawRows(gl, state, gen, camera, MaterialPass.Color, ctx#eye, ctx#source, ready, inputs, list);
                drawBillboards(gl, state, ctx#billboard, camera, ctx#scene, list);
                drawBlendedRows(gl, state, gen, camera, ctx#eye, ctx#source, ready, inputs, list);
                Render3d.GlScreenPasses.bindMask(gl, ctx#aoMask |> Option.map(_ -> 0));
                unbindShadowMap(gl, inputs#shadows)
            case ScenePassSpec.DepthOut(dr) =>
                drawCarriedRows(gl, state, gen, ctx, MaterialPass.Depth(dr), ready, inputs);
                drawRows(gl, state, gen, camera, MaterialPass.Depth(dr), ctx#eye, ctx#source, ready, inputs, list);
                drawBillboards(gl, state, ctx#billboard, camera, ctx#scene, list)
        }

    def drawCarriedRows(gl: GlContext, state: State, gen: Int64, ctx: PassContext, pass: MaterialPass, ready: Render3d.GlRows.PassPrograms, inputs: SceneInputs): Unit \ IO =
        Render3d.GlStatic.withValues(gl, inputs#instanceTexture, c ->
            drawRows(gl, state, gen, ctx#camera, pass, ctx#eye, ctx#source, ready, Render3d.GlStatic.inputsOf(inputs, c), c#carried#rows#list), inputs#carried)

    /// プログラム entry と材質 m で頭の物 head の batch を描く時に貼る絵の (知らせの中の呼び名, 名前, 使い方)（材質の絵・法線マップ・lightmap。描く時の知らせと同じ呼び名・同じ段の鍵）。
    def materialTextureNames(entry: MaterialEntry, m: Scene3d.MaterialFields, head: MeshDraw): List[TextureRead] =
        let reads = if (List.isEmpty(entry#texReads)) Nil
                    else Scene3d.materialTexReadsOf(m) |> List.take(Scene3d.maxMaterialTextures())
                        |> List.map(nf -> ("材質の絵", fst(nf), Texture3d.TextureUse.MaterialTexture));
        let normal = if (entry#normalMapped) m#normalMap |> Option.toList |> List.map(n -> ("材質の絵", n#texture, Texture3d.TextureUse.NormalMap)) else Nil;
        let baked = if (entry#lightmapped) Scene3d.lightmapOfFields(head#fields) |> Option.toList
                        |> List.map(lm -> ("lightmap の絵", lm#texture, Texture3d.TextureUse.Lightmap(lm#colorSpace))) else Nil;
        List.flatten(reads :: normal :: baked :: Nil)

    /// 深度を使い始める: viewport と scissor を合わせ、地の色と深度を scissor の中だけ消し、深度とカリングを有効にする。
    def beginScene(gl: GlContext, viewport: PixelBox, scissor: PixelBox, background: Option[Color]): Unit \ IO =
        gl.viewport(viewport#x, viewport#y, viewport#width, viewport#height);
        gl.enable(GlConst.SCISSOR_TEST);
        gl.scissor(scissor#x, scissor#y, scissor#width, scissor#height);
        background |> Option.forEach(c -> {
            gl.clearColor(RenderUtil.f32(c#r), RenderUtil.f32(c#g), RenderUtil.f32(c#b), 1.0f32);
            gl.clear(GlConst.COLOR_BUFFER_BIT)
        });
        gl.depthMask(true);
        gl.clearDepth(1.0);
        gl.clear(GlConst.DEPTH_BUFFER_BIT);
        gl.enable(GlConst.DEPTH_TEST);
        gl.depthFunc(GlConst.LESS);
        gl.enable(GlConst.CULL_FACE);
        gl.frontFace(GlConst.CW);
        gl.cullFace(GlConst.BACK);
        gl.disable(GlConst.BLEND)

    /// 場面の sky が Some なら、今の scissor の中を空で塗る（深度は書かない・深度の判定もしない）。beginScene の後に呼ぶ。
    /// Output.Depth では白（一番奥）。sky と background が両方 Some なら 1 回だけ知らせる（background は beginScene に渡さない）。
    def drawSky(gl: GlContext, state: State, viewport: PixelBox, scene: Scene3d.Scene3dCmd): Unit \ IO =
        Scene3d.skyWarning(scene) |> Option.forEach(line -> warnSceneOnce(state, "@sky+background", line));
        Scene3d.drawnSkyOf(scene) |> Option.forEach(sky -> {
            let sp = skyProgramOf(gl, state);
            if (sp#program == 0) ()
            else {
                let locs = sp#locs;
                let f = Scene3d.skyFieldsOf(sky);
                let basis = Scene3d.skyBasisOf(scene);
                gl.disable(GlConst.DEPTH_TEST);
                gl.disable(GlConst.CULL_FACE);
                gl.useProgram(sp#program);
                put4f(gl, locs, R3dUniform.Viewport, Int32.toFloat32(viewport#x), Int32.toFloat32(viewport#y),
                      Int32.toFloat32(viewport#width), Int32.toFloat32(viewport#height));
                putVec3(gl, locs, R3dUniform.Forward, basis#forward);
                putVec3(gl, locs, R3dUniform.Right, basis#right);
                putVec3(gl, locs, R3dUniform.Up, basis#up);
                putLinearizedColor(gl, locs, R3dUniform.Zenith, f#zenith);
                putLinearizedColor(gl, locs, R3dUniform.Horizon, f#horizon);
                putLinearizedColor(gl, locs, R3dUniform.Ground, f#ground);
                put1f(gl, locs, R3dUniform.Curve, RenderUtil.f32(Scene3d.skyCurveOf(sky)));
                let background = Scene3d.backgroundEnvironmentOf(scene);
                put1i(gl, locs, R3dUniform.EnvOn, if (Option.isEmpty(background)) 0 else 1);
                put1f(gl, locs, R3dUniform.EnvIntensity, RenderUtil.f32(background |> Option.map(Scene3d.environmentIntensityOf) |> Option.getWithDefault(0.0)));
                put1i(gl, locs, R3dUniform.EnvSrgb, Render3d.Light.environmentSrgbOf(background));
                put1i(gl, locs, R3dUniform.DepthOut, match scene#output {
                    case Scene3d.Output.Color    => 0
                    case Scene3d.Output.Depth(_) => 1
                });
                // WhyNot: 空の三角形のために空の VAO を作らない — GL core は draw の時に何かの VAO を求め、四角の VAO の属性は空の頂点シェーダーが読まない。
                gl.bindVertexArray(programsOf(gl, state)#quadVao);
                gl.drawArrays(GlConst.TRIANGLES, 0, 3);
                countDrawCall(state#counts, BatchBreak.Sky);
                gl.bindVertexArray(0);
                gl.useProgram(0);
                gl.enable(GlConst.CULL_FACE);
                gl.enable(GlConst.DEPTH_TEST)
            }
        })

    /// 深度とカリングを切り、blend を 2D の既定（Normal）へ、program と VAO を外す。
    def endScene(gl: GlContext): Unit \ IO =
        gl.disable(GlConst.DEPTH_TEST);
        gl.disable(GlConst.CULL_FACE);
        gl.depthMask(true);
        gl.enable(GlConst.BLEND);
        RenderSprite.applyBlend(gl, DrawCmd.BlendMode.Normal);
        gl.useProgram(0);
        gl.bindVertexArray(0)

    /// victims に先に上げた形 preloaded が入っていたら、planner で 1 回だけ知らせる（GL と WebGPU の両方が呼ぶ）。
    pub def warnDroppedMeshes(planner: Render3d.ScenePlan.Planner, victims: List[String], preloaded: Set[String]): Unit \ IO =
        if (List.exists(k -> Set.memberOf(k, preloaded), victims))
            Render3d.ScenePlan.warnOnce(planner, "@preload-dropped-mesh", "scene3d: 先に上げた形を、頂点の上限 ${vertexBudget()} が足りないので捨てた — 次に出るコマで上げ直す（先に上げる形を減らす）")
        else ()

    /// victims に先に上げた絵 preloaded が入っていたら、planner で 1 回だけ知らせる（GL と WebGPU の両方が呼ぶ）。
    pub def warnDroppedTextures(planner: Render3d.ScenePlan.Planner, victims: List[TextureSlot], preloaded: Set[TextureSlot]): Unit \ IO =
        if (List.exists(k -> Set.memberOf(k, preloaded), victims))
            Render3d.ScenePlan.warnOnce(planner, "@preload-dropped-texture", "scene3d: 先に上げた絵を、置き場の上限が足りないので捨てた — 次に出るコマで上げ直す"
                + "（先に上げる絵を減らすか、project.json の scene3dTextureBudgetCount / scene3dTextureBudgetMB を上げる）")
        else ()

    def warnSceneOnce(state: State, key: String, message: String): Unit \ IO = Render3d.ScenePlan.warnOnce(state#planner, key, message)

    // ── 置いた物 ──

    def putColor(gl: GlContext, locs: UniformLocations, u: R3dUniform, c: Color): Unit \ IO =
        put3f(gl, locs, u, RenderUtil.f32(c#r), RenderUtil.f32(c#g), RenderUtil.f32(c#b))

    /// 場面の色（tint・空の色）を線形へ戻してから入れる（光の色・ambient・かすみは lightDataOf）。
    def putLinearizedColor(gl: GlContext, locs: UniformLocations, u: R3dUniform, c: Color): Unit \ IO =
        putColor(gl, locs, u, Texture3d.srgbToLinearColor(c))

    /// uDepthRange へ (near, range) を入れる。
    def putDepthRange(gl: GlContext, locs: UniformLocations, depthRange: { near = Float64, range = Float64 }): Unit \ IO =
        put2f(gl, locs, R3dUniform.DepthRange, RenderUtil.f32(depthRange#near), RenderUtil.f32(Float64.max(0.000001, depthRange#range)))

    def useMeshProgram(gl: GlContext, p: ProgramUniforms, view: Array[Float32, Static], proj: Array[Float32, Static]): Unit \ IO =
        gl.useProgram(p#program);
        putMatrix4(gl, p#locs, R3dUniform.View, view);
        putMatrix4(gl, p#locs, R3dUniform.Proj, proj)


    /// 置き場の形 mesh = (VAO, 添え字の数) の、1 体ごとの値の first 番から count 体を 1 回の instanced draw で描く（どちらかが 0 以下なら何もしない）。
    /// why = 分かれた理由の Counts.breakSlotOf の番号（数えるだけ）。
    def drawMeshRange(gl: GlContext, state: State, locs: UniformLocations, why: Int32, mesh: (Int32, Int32), first: Int32, count: Int32): Unit \ IO =
        let (vao, indexCount) = mesh;
        if (indexCount <= 0 or count <= 0) ()
        else {
            put1i(gl, locs, R3dUniform.InstanceBase, first);
            gl.bindVertexArray(vao);
            gl.drawElementsInstanced(GlConst.TRIANGLES, indexCount, GlConst.UNSIGNED_INT, 0, count);
            countDrawCallAt(state#counts, why)
        }

    /// 列優先 16 個の float の並び（glUniformMatrix4fv に transpose = false で渡す形）。
    def matrixArray(m: Mat4.Mat4): Array[Float32, Static] \ IO =
        let out = Array.repeat(Static, 16, 0.0f32);
        Mat4.toColumns(m) |> Vector.forEachWithIndex((i, v) -> Array.put(RenderUtil.f32(v), i, out));
        out

    // ── メッシュの置き場 ──

    /// 形の表で引き（無ければ番号を振って上げる）、GPU に置いたメッシュを返す。どちらでも lastUsed を今の世代にする。
    def meshEntry(gl: GlContext, state: State, gen: Int64, mesh: Mesh3d.Mesh3d): MeshEntry \ IO =
        let { meshes = meshes, meshEntriesRef = meshEntriesRef | _ } = state;
        meshEntryIn(meshEntriesRef, Render3d.MeshTable.ensure(meshes, meshAllocator(gl, state), gen, mesh))

    /// 形の表の番号 handle のメッシュ（Render3d.SceneList の形の番号の欄。行を流す前に meshEntry で上げてある）。
    /// 上げていない番号は添え字 0 の空の形（drawMeshRange が描かずに飛ばす）。
    def meshEntryAt(state: State, handle: Int32): MeshEntry \ IO =
        let { meshEntriesRef = meshEntriesRef | _ } = state;
        meshEntryIn(meshEntriesRef, handle)

    def meshEntryIn(meshEntriesRef: Ref[Map[Int32, MeshEntry], Static], handle: Int32): MeshEntry \ IO =
        Map.get(handle, Ref.get(meshEntriesRef)) |> Option.getWithDefault(
            { vao = 0, vbo = 0, ibo = 0, skin = None, surface = None, tangents = Array#{0} @ Static, uv2 = None, indexCount = 0, vertexCount = 0 })

    /// 形の表（Render3d.MeshTable）へ渡す、GL のメッシュを作る・捨てる関数の組。
    def meshAllocator(gl: GlContext, state: State): Render3d.MeshTable.MeshAllocator =
        let { uploadStreak = uploadStreak, counts = counts, meshEntriesRef = meshEntriesRef | _ } = state;
        { create = (handle, mesh) -> {
              Array.put(1, 2, uploadStreak);
              count(counts, Counter.MeshUploads, 1);
              let made = uploadMesh(gl, mesh);
              Ref.put(Map.insert(handle, made, Ref.get(meshEntriesRef)), meshEntriesRef);
              made#vertexCount
          },
          destroy = handle -> {
              Map.get(handle, Ref.get(meshEntriesRef)) |> Option.forEach(deleteMesh(gl));
              Ref.put(Map.remove(handle, Ref.get(meshEntriesRef)), meshEntriesRef)
          } }

    /// 形を GPU へ上げる（位置・法線・色を 9 個ずつ交互に並べた vbo と、添え字の ibo）。
    def uploadMesh(gl: GlContext, mesh: Mesh3d.Mesh3d): MeshEntry \ IO =
        let n = Mesh3d.vertexCount(mesh);
        let vertices = interleave(mesh, n);
        let indices = Mesh3d.indices(mesh);
        let indexArray = Array.repeat(Static, Int32.max(1, Vector.length(indices)), 0);
        indices |> Vector.forEachWithIndex((i, v) -> Array.put(v, i, indexArray));
        let vao = gl.createVertexArray();
        let vbo = gl.createBuffer();
        let ibo = gl.createBuffer();
        gl.bindVertexArray(vao);
        gl.bindBuffer(GlConst.ARRAY_BUFFER, vbo);
        gl.bufferData(GlConst.ARRAY_BUFFER, vertices, GlConst.STATIC_DRAW);
        gl.enableVertexAttribArray(0);
        gl.vertexAttribPointer(0, 3, GlConst.FLOAT, false, 36, 0);
        gl.enableVertexAttribArray(1);
        gl.vertexAttribPointer(1, 3, GlConst.FLOAT, false, 36, 12);
        gl.enableVertexAttribArray(2);
        gl.vertexAttribPointer(2, 3, GlConst.FLOAT, false, 36, 24);
        let skin = uploadSkin(gl, mesh);
        let surface = uploadSurface(gl, mesh);
        let uv2 = uploadUv2(gl, mesh);
        gl.bindBuffer(GlConst.ELEMENT_ARRAY_BUFFER, ibo);
        gl.bufferData(GlConst.ELEMENT_ARRAY_BUFFER, indexArray, GlConst.STATIC_DRAW);
        gl.bindVertexArray(0);
        gl.bindBuffer(GlConst.ARRAY_BUFFER, 0);
        gl.bindBuffer(GlConst.ELEMENT_ARRAY_BUFFER, 0);
        { vao = vao, vbo = vbo, ibo = ibo, skin = skin, surface = surface, tangents = Array#{0} @ Static, uv2 = uv2, indexCount = Vector.length(indices),
          vertexCount = n }

    /// ジョイントの番号と重みを、bind 中の VAO の location 3・4 へ上げる（ジョイントの無い形は None・何もしない）。
    /// 骨の無い版のプログラムはこの 2 つを宣言しないので、同じ VAO のまま曲げずに描ける。
    def uploadSkin(gl: GlContext, mesh: Mesh3d.Mesh3d): Option[SkinBuffers] \ IO =
        Mesh3d.skinJoints(mesh) |> Option.flatMap(joints ->
            Mesh3d.skinWeights(mesh) |> Option.map(weights -> uploadSkinArrays(gl, joints, weights)))

    def uploadSkinArrays(gl: GlContext, joints: Vector[Int32], weights: Vector[Float64]): SkinBuffers \ IO =
        let jointArray = Array.repeat(Static, Int32.max(1, Vector.length(joints)), 0);
        joints |> Vector.forEachWithIndex((i, j) -> Array.put(j, i, jointArray));
        let weightArray = Array.repeat(Static, Int32.max(1, Vector.length(weights)), 0.0f32);
        weights |> Vector.forEachWithIndex((i, w) -> Array.put(RenderUtil.f32(w), i, weightArray));
        let jointVbo = gl.createBuffer();
        gl.bindBuffer(GlConst.ARRAY_BUFFER, jointVbo);
        gl.bufferData(GlConst.ARRAY_BUFFER, jointArray, GlConst.STATIC_DRAW);
        gl.enableVertexAttribArray(3);
        // WhyNot: glVertexAttribPointer で渡さない — float に直されて、シェーダーの ivec4 では番号として読めない。
        gl.vertexAttribIPointer(3, 4, GlConst.INT, 16, 0);
        let weightVbo = gl.createBuffer();
        gl.bindBuffer(GlConst.ARRAY_BUFFER, weightVbo);
        gl.bufferData(GlConst.ARRAY_BUFFER, weightArray, GlConst.STATIC_DRAW);
        gl.enableVertexAttribArray(4);
        gl.vertexAttribPointer(4, 4, GlConst.FLOAT, false, 16, 0);
        { joints = jointVbo, weights = weightVbo }

    /// 2 本目の uv（lightmap を読む UV）を、bind 中の VAO の location 7 へ別の vbo で上げる（2 本目の uv の無い形は None・何もしない）。
    // WhyNot: 位置・法線・色や uv とタンジェントの vbo に混ぜない — 2 本目の uv の無い形の頂点バッファの中身を変えない。
    def uploadUv2(gl: GlContext, mesh: Mesh3d.Mesh3d): Option[Int32] \ IO =
        Mesh3d.uvs2(mesh) |> Option.map(uvs -> {
            let data = Array.repeat(Static, Int32.max(1, Vector.length(uvs)), 0.0f32);
            uvs |> Vector.forEachWithIndex((i, v) -> Array.put(RenderUtil.f32(v), i, data));
            let vbo = gl.createBuffer();
            gl.bindBuffer(GlConst.ARRAY_BUFFER, vbo);
            gl.bufferData(GlConst.ARRAY_BUFFER, data, GlConst.STATIC_DRAW);
            gl.enableVertexAttribArray(7);
            gl.vertexAttribPointer(7, 2, GlConst.FLOAT, false, 8, 0);
            vbo
        })

    /// uv を、bind 中の VAO の location 5 へ上げる（uv の無い形は None・何もしない）。
    /// 頂点の色と骨の無い版のプログラムは uv とタンジェントを宣言しないので、同じ VAO のまま描ける。
    def uploadSurface(gl: GlContext, mesh: Mesh3d.Mesh3d): Option[Int32] \ IO =
        Mesh3d.uvs(mesh) |> Option.map(uvs -> {
            let data = Array.repeat(Static, Int32.max(1, Vector.length(uvs)), 0.0f32);
            uvs |> Vector.forEachWithIndex((i, v) -> Array.put(RenderUtil.f32(v), i, data));
            let vbo = gl.createBuffer();
            gl.bindBuffer(GlConst.ARRAY_BUFFER, vbo);
            gl.bufferData(GlConst.ARRAY_BUFFER, data, GlConst.STATIC_DRAW);
            gl.enableVertexAttribArray(5);
            gl.vertexAttribPointer(5, 2, GlConst.FLOAT, false, 8, 0);
            vbo
        })

    /// 形 mesh のタンジェントを、置き場の VAO の location 6 へ上げる（上げてある・uv の無い形は何もしない）。法線マップの材質で描く前に呼ぶ。
    /// uv つきで法線マップの無いプログラムも aTangent を宣言するが、読んだ値は色に効かないので、上げていない間の既定の値のままで同じ絵になる。
    def ensureTangents(gl: GlContext, state: State, gen: Int64, mesh: Mesh3d.Mesh3d): Unit \ IO =
        let entry = meshEntry(gl, state, gen, mesh);
        if (Array.get(0, entry#tangents) != 0) ()
        else Mesh3d.tangents(mesh) |> Option.forEach(tangents -> {
            let data = Array.repeat(Static, Int32.max(1, Vector.length(tangents)), 0.0f32);
            tangents |> Vector.forEachWithIndex((i, v) -> Array.put(RenderUtil.f32(v), i, data));
            let vbo = gl.createBuffer();
            gl.bindVertexArray(entry#vao);
            gl.bindBuffer(GlConst.ARRAY_BUFFER, vbo);
            gl.bufferData(GlConst.ARRAY_BUFFER, data, GlConst.STATIC_DRAW);
            gl.enableVertexAttribArray(6);
            gl.vertexAttribPointer(6, 4, GlConst.FLOAT, false, 16, 0);
            gl.bindVertexArray(0);
            gl.bindBuffer(GlConst.ARRAY_BUFFER, 0);
            Array.put(vbo, 0, entry#tangents)
        })

    def interleave(mesh: Mesh3d.Mesh3d, n: Int32): Array[Float32, Static] \ IO =
        let out = Array.repeat(Static, Int32.max(1, n * 9), 0.0f32);
        let put = (offset: Int32, values: Vector[Float64]) ->
            values |> Vector.forEachWithIndex((i, v) -> Array.put(RenderUtil.f32(v), (i / 3) * 9 + offset + Int32.remainder(i, 3), out));
        put(0, Mesh3d.positions(mesh));
        put(3, Mesh3d.normals(mesh));
        put(6, Mesh3d.colors(mesh));
        out

    def deleteMesh(gl: GlContext, entry: MeshEntry): Unit \ IO =
        gl.deleteVertexArray(entry#vao);
        gl.deleteBuffer(entry#vbo);
        gl.deleteBuffer(entry#ibo);
        entry#skin |> Option.forEach(s -> {
            gl.deleteBuffer(s#joints);
            gl.deleteBuffer(s#weights)
        });
        entry#surface |> Option.forEach(vbo -> gl.deleteBuffer(vbo));
        if (Array.get(0, entry#tangents) != 0) gl.deleteBuffer(Array.get(0, entry#tangents)) else ();
        entry#uv2 |> Option.forEach(vbo -> gl.deleteBuffer(vbo))

    /// 画面のコマを描き終えた後に 1 回呼ぶ。上限を超えた分のメッシュを捨て、毎コマの作り直しを知らせる。
    // WhyNot: しばらく使わなかった形を捨てない — たまにしか出ない物（蹴りの脚・手榴弾）を出すたびに上げ直し、そのコマが跳ねる。
    //   毎コマ新しい形を作るゲームは、上限で古い物から押し出される。
    def endFrame(gl: GlContext, state: State, gen: Int64): Unit \ IO =
        let { counts = counts | _ } = state;
        timed(counts, Phase.EndFrame, () -> endFrameNow(gl, state, gen))

    def endFrameNow(gl: GlContext, state: State, gen: Int64): Unit \ IO =
        let { uploadStreak = uploadStreak, materialStreak = materialStreak, planner = planner, designTargets = designTargets,
              joints = joints, instances = instances, textures3d = textures3d, statics = statics, meshes = meshes | _ } = state;
        noteUploadStreak(uploadStreak);
        noteMaterialStreak(materialStreak);
        Render3d.ScenePlan.endPlannerFrame(planner);
        sweepMaterials(gl, state, gen);
        sweepShadowTargets(gl, state, gen);
        discard Render3d.SceneTargets.sweep(designTargets, designAllocator(gl), gen);
        sweepTextures3d(gl, state, gen);
        Render3d.GlRows.DataTexture.endFrame(gl, joints, gen);
        Render3d.GlRows.DataTexture.endFrame(gl, instances, gen);
        discard trimToBudget(gl, state, gen);
        // WhyNot: 捨てた絵の番号で持ち越した集まりを外さない — GL は材質の絵を描く時に名前で引き（Render3d.Material）、持ち越した行の絵の番号を読まない。
        discard Render3d.TextureTable3d.takeDropped(textures3d);
        Render3d.GlStatic.endFrame(gl, statics, gen, Render3d.MeshTable.takeDropped(meshes))

    /// 頂点の合計が上限に収まるまで、形を捨てる（捨てる順は meshEvictions・選ぶのは Render3d.MeshTable.trim）。捨てた形があれば真。
    def trimToBudget(gl: GlContext, state: State, gen: Int64): Bool \ IO =
        let { preloadRef = preloadRef, meshes = meshes, counts = counts, planner = planner | _ } = state;
        let preloaded = Ref.get(preloadRef)#meshes;
        let victims = Render3d.MeshTable.trim(meshes, meshAllocator(gl, state), gen, vertexBudget(), preloaded);
        // WhyNot: 捨てる物が無いコマで知らせない — 今のコマで使う形だけで上限を超えていると、毎コマ同じ知らせが出る。
        if (List.isEmpty(victims)) false
        else {
            noteEvictions(counts, planner, victims, preloaded);
            true
        }

    def noteEvictions(counts: Render3d.Counts.Holders, planner: Render3d.ScenePlan.Planner, victims: List[String], preloaded: Set[String]): Unit \ IO =
        count(counts, Counter.MeshEvictions, List.length(victims));
        warnDroppedMeshes(planner, victims, preloaded);
        Log.warn("scene3d: メッシュの置き場が頂点 ${vertexBudget()} を超えたので、古い形を ${List.length(victims)} 個捨てた")

    /// entries = (鍵, 頂点の数, 最後に使った世代)。頂点の合計を vertexLimit に収めるために捨てる形の鍵。今と前のコマで使った物
    /// （Pass の場面は画面のコマの 1 つ前の世代で描かれる）は選ばず、先に上げていない物から、最後に使ったのが古い順に選ぶ。
    def meshEvictions(vertexLimit: Int32, gen: Int64, preloaded: Set[String], entries: List[(String, Int32, Int64)]): List[String] =
        budgetEvictions({ count = Int32.maxValue(), size = Int32.toInt64(vertexLimit) }, gen - 1i64, entries |> List.map(e -> {
            let (key, vertexCount, lastUsed) = e;
            (key, { lastUsed = lastUsed, size = Int32.toInt64(vertexCount), counted = false, preloaded = Set.memberOf(key, preloaded) })
        }))

    def noteUploadStreak(uploadStreak: Array[Int32, Static]): Unit \ IO =
        noteStreak(uploadStreak, "scene3d: 新しい形（Mesh3d）が ${rebuildStreakLimit()} コマ続けて GPU へ上がっている"
            + " — 形を毎コマ作り直している。動きは形を作り直さず、置いた物の行列か tint で付ける")

    /// 材質のプログラムを rebuildStreakLimit() コマ続けて新しく組んだら 1 回知らせる（鍵は木の中身なので、木の数を毎コマ変えると毎コマ組む）。
    def noteMaterialStreak(materialStreak: Array[Int32, Static]): Unit \ IO =
        noteStreak(materialStreak, "scene3d: 材質のプログラムを ${rebuildStreakLimit()} コマ続けて新しく組んでいる"
            + " — 材質の木（spec か emission）の数を毎コマ変えている。毎コマ変わる数は ShaderDoc の param にして Scene3d.withParams で渡す（数に NaN があっても毎コマ組む）")

    /// streak = [このことが続いたコマの数, 知らせ済みなら 1, このコマで起きたら 1]。コマの終わりに 1 回呼び、続いた数が上限に届いたら 1 回だけ message を出す。
    def noteStreak(streak: Array[Int32, Static], message: String): Unit \ IO =
        let happened = Array.get(2, streak) == 1;
        Array.put(0, 2, streak);
        let next = if (happened) Array.get(0, streak) + 1 else 0;
        Array.put(next, 0, streak);
        if (next >= rebuildStreakLimit() and Array.get(1, streak) == 0) {
            Array.put(1, 1, streak);
            Log.warn(message)
        } else ()

    // ── ビルボード ──

    /// 行 list のビルボードの行（firstBillboardRowOf から firstBlendedRowOf の前まで・同じ絵の板の並び）を描く（drawBillboardRuns）。
    def drawBillboards(gl: GlContext, state: State, p: ProgramUniforms, camera: CameraData, scene: Scene3d.Scene3dCmd, list: SceneList): Unit \ IO =
        let first = firstBillboardRowOf(list);
        let end = firstBlendedRowOf(list);
        if (first >= end or p#program == 0) ()
        else {
            let locs = p#locs;
            // WhyNot: ビルボードに裏の面の間引き（GL_CULL_FACE）を掛けない — 四角はいつもカメラを向くので裏は来ず、頂点の巻き方を合わせる手間だけが増える。
            gl.disable(GlConst.CULL_FACE);
            useMeshProgram(gl, p, camera#view, camera#proj);
            putLights(gl, locs, camera#lights);
            Render3d.Shadow.putSunShadow(gl, locs, camera#shadows#sun);
            putVec3(gl, locs, R3dUniform.Right, Camera3d.right(scene#camera));
            putVec3(gl, locs, R3dUniform.Up, Camera3d.up(scene#camera));
            put1i(gl, locs, R3dUniform.RightPerBillboard, 0);
            putVec3(gl, locs, R3dUniform.Facing, Vec3.mul(Camera3d.forward(scene#camera), -1.0));
            putBillboardOutput(gl, locs, scene#output);
            Render3d.GlRows.drawBillboardRuns(gl, state, list, BatchBreak.Billboard);
            gl.enable(GlConst.CULL_FACE)
        }

    def putBillboardOutput(gl: GlContext, locs: UniformLocations, output: Scene3d.Output): Unit \ IO =
        match output {
            case Scene3d.Output.Color => put1i(gl, locs, R3dUniform.DepthOut, 0)
            case Scene3d.Output.Depth(dr) =>
                put1i(gl, locs, R3dUniform.DepthOut, 1);
                putDepthRange(gl, locs, dr)
        }

    def warnMissingTexture(state: State, name: String): Unit \ IO =
        let { missingTexturesRef = missingTexturesRef | _ } = state;
        let warned = Ref.get(missingTexturesRef);
        if (Set.memberOf(name, warned)) ()
        else {
            Ref.put(Set.insert(name, warned), missingTexturesRef);
            Log.warn(missingBillboardTextureLine(name))
        }

    /// ビルボードの絵 name が見つからない時の知らせ（GL と WebGPU の backend が同じ字で出す）。
    def missingBillboardTextureLine(name: String): String =
        "scene3d: ビルボードのテクスチャ '${name}' が見つからない — 描かない（project.json の textures に同名の宣言があるか確認）"

    def putVec3(gl: GlContext, locs: UniformLocations, u: R3dUniform, v: Vec3.Vec3): Unit \ IO =
        put3f(gl, locs, u, RenderUtil.f32(v#x), RenderUtil.f32(v#y), RenderUtil.f32(v#z))

    // ── プログラム ──

    /// プログラムを初めて要る時に組む。組めなかったプログラムは 0 になり、その描き物は描かない（ゲームは止めない）。
    def programsOf(gl: GlContext, state: State): Programs \ IO =
        let { programsRef = programsRef | _ } = state;
        match Ref.get(programsRef) {
            case Some(p) => p
            case None    => buildProgramsOnce(gl, state, programsRef)
        }

    def buildProgramsOnce(gl: GlContext, state: State, programsRef: Ref[Option[Programs], Static]): Programs \ IO =
        let { shaders = shaders | _ } = state;
        let made = buildPrograms(gl, shaders);
        gl.activeTexture(GlConst.TEXTURE0 + blankTextureUnit());
        gl.bindTexture(GlConst.TEXTURE_2D, blankTextureId(gl, state));
        gl.activeTexture(GlConst.TEXTURE0);
        Ref.put(Some(made), programsRef);
        made

    def buildPrograms(gl: GlContext, shaders: ShaderSources): Programs \ IO =
        let v = defaultShaderVariant();
        let glsl = glslOrBug(shaders);
        let lit = compileProgram(gl, glsl(ShaderSourceKey.LitVertex(false, false)), glsl(ShaderSourceKey.LitFragment(v)), "scene3d:lit");
        let depth = compileProgram(gl, glsl(ShaderSourceKey.MeshVertex(false)), glsl(ShaderSourceKey.DepthFragment), "scene3d:depth");
        let billboard = compileProgram(gl, glsl(ShaderSourceKey.BillboardVertex(v, Render3dShaders.BillboardRight.ByUniform)), glsl(ShaderSourceKey.BillboardFragment(v)),
                                       "scene3d:billboard");
        let blit = compileProgram(gl, glsl(ShaderSourceKey.BlitVertex), glsl(ShaderSourceKey.BlitFragment), "scene3d:blit");
        bindDataTextureUnits(gl, lit);
        bindDataTextureUnits(gl, depth);
        bindUnits(gl, billboard, (R3dUniform.Image, 0) :: Nil);
        let (quadVao, quadVbo) = buildQuad(gl);
        let (billboardVao, billboardVbo) = Render3d.GlRows.buildBillboardVao(gl, quadVbo);
        { lit = lit, depth = depth, billboard = billboard, blit = blit, quadVao = quadVao, quadVbo = quadVbo,
          billboardVao = billboardVao, billboardVbo = billboardVbo, billboardBuf = RenderBuf.make(gl, 64 * Render3d.SceneList.billboardValueFloats()) }

    /// 空のプログラムを初めて要る時に組む。組めなかったプログラムは 0（空を描かず、地の色も塗らない）。
    def skyProgramOf(gl: GlContext, state: State): ProgramUniforms \ IO =
        let { skyRef = skyRef, shaders = shaders | _ } = state;
        match Ref.get(skyRef) {
            case Some(p) => p
            case None =>
                let made = compileProgram(gl, glslOrBug(shaders, ShaderSourceKey.SkyVertex), glslOrBug(shaders, ShaderSourceKey.SkyFragment), "scene3d:sky");
                bindUnits(gl, made, (R3dUniform.EnvMap, environmentTextureUnit()) :: Nil);
                Ref.put(Some(made), skyRef);
                made
        }

    /// 骨つきの版を初めて要る時に組む。組めなかったプログラムは 0（骨つきの物はその種類だけ描かない）。
    def skinnedProgramsOf(gl: GlContext, state: State): SkinnedPrograms \ IO =
        let { skinnedRef = skinnedRef, shaders = shaders | _ } = state;
        match Ref.get(skinnedRef) {
            case Some(p) => p
            case None =>
                let made = buildSkinnedPrograms(gl, shaders);
                Ref.put(Some(made), skinnedRef);
                made
        }

    def buildSkinnedPrograms(gl: GlContext, shaders: ShaderSources): SkinnedPrograms \ IO =
        let glsl = glslOrBug(shaders);
        let lit = compileProgram(gl, glsl(ShaderSourceKey.LitVertex(true, false)), glsl(ShaderSourceKey.LitFragment(defaultShaderVariant())), "scene3d:lit:skin");
        let depth = compileProgram(gl, glsl(ShaderSourceKey.MeshVertex(true)), glsl(ShaderSourceKey.DepthFragment), "scene3d:depth:skin");
        bindDataTextureUnits(gl, lit);
        bindDataTextureUnits(gl, depth);
        { lit = lit, depth = depth }

    /// 置いた物のプログラムの uInstanceTexture と、骨つきの版の uJointTexture をそれぞれの unit へ向ける（プログラムごとに 1 回。組めなかったプログラムは何もしない）。
    def bindDataTextureUnits(gl: GlContext, p: ProgramUniforms): Unit \ IO =
        bindUnits(gl, p, (R3dUniform.InstanceTexture, instanceTextureUnit()) :: (R3dUniform.JointTexture, jointTextureUnit()) :: Nil)

    /// プログラム p の sampler の uniform を (handle, unit) の unit へ向ける（プログラムごとに 1 回。組めなかったプログラムは何もしない）。
    def bindUnits(gl: GlContext, p: ProgramUniforms, units: List[(R3dUniform, Int32)]): Unit \ IO =
        if (p#program == 0) ()
        else {
            gl.useProgram(p#program);
            units |> List.forEach(uu -> put1i(gl, p#locs, fst(uu), snd(uu)));
            gl.useProgram(0)
        }

    def compile(gl: GlContext, vertex: String, fragment: String, label: String): Int32 \ IO =
        match RenderShader.tryCreateProgram(gl, vertex, fragment, label) {
            case Some(p) => p
            case None =>
                Log.warnThen("scene3d: プログラム '${label}' が組めなかった — この種類の 3D の描き物は描かない", 0)
        }

    /// vertex と fragment のプログラムを組み、その GLSL が宣言した uniform の location を引く（組めなければ program が 0）。
    def compileProgram(gl: GlContext, vertex: String, fragment: String, label: String): ProgramUniforms \ IO =
        programUniformsOf(gl, compile(gl, vertex, fragment, label), vertex :: fragment :: Nil)

    /// 組んだプログラム program と、その GLSL の字 sources が宣言した uniform の location。
    // WhyNot: 組めなかったプログラム（0）の location を GL に聞かない — 0 は GL のプログラムでないので、聞いても −1 が返るだけで GL への呼び出しが増える。
    def programUniformsOf(gl: GlContext, program: Int32, sources: List[String]): ProgramUniforms \ IO =
        { program = program, locs = if (program == 0) Render3d.Uniforms.noLocations() else Render3d.Uniforms.locationsOf(gl, program, sources) }

    /// 四角の 6 頂点（角の 0〜1。y は下向き = 絵の上が 0）。ビルボードと Design の重ねで共有する。
    def buildQuad(gl: GlContext): (Int32, Int32) \ IO =
        let vao = gl.createVertexArray();
        let vbo = gl.createBuffer();
        let corners = Array#{
            0.0f32, 0.0f32,  1.0f32, 0.0f32,  1.0f32, 1.0f32,
            0.0f32, 0.0f32,  1.0f32, 1.0f32,  0.0f32, 1.0f32
        } @ Static;
        gl.bindVertexArray(vao);
        gl.bindBuffer(GlConst.ARRAY_BUFFER, vbo);
        gl.bufferData(GlConst.ARRAY_BUFFER, corners, GlConst.STATIC_DRAW);
        gl.enableVertexAttribArray(0);
        gl.vertexAttribPointer(0, 2, GlConst.FLOAT, false, 8, 0);
        gl.bindBuffer(GlConst.ARRAY_BUFFER, 0);
        gl.bindVertexArray(0);
        (vao, vbo)

}
