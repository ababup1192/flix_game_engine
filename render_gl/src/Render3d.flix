// Render3d — GL と WebGPU が共有する描画データ、座標変換、予算と診断。GL の実行は GlRenderer。
mod Render3d {
    use Render3d.ProgramKey.{ShaderVariant}
    use Render3d.Counts.{count}
    use Render3d.Uniforms.{UniformLocations}

    /// シェーダーの字の種類（言語を持たない鍵・鍵の字は Render3d.ShaderSourceKey.toKeyString）。新しい pass のシェーダーは case を足し、
    /// 字を引く API の 2 つの実体（Render3dShaders.makeRuntimeProvider と書き出しの表）の match に足す。LitVertex(骨つきか, PS1 風か)・LitFragment(場面の変種)・BillboardVertex(変種, 板の横の向き)・BillboardFragment(ビルボードの変種)・
    /// MeshVertex(骨つきか)・MaterialVertex(材質の頂点の形。wind = 風で揺らす版・tint = 頂点ごとの tint を掛ける版)・MaterialFragmentTemplate(材質の形, 材質が絵を読むか)・ScreenPassFragment(画面の上の pass)。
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
        case MaterialVertex({ skinned = Bool, uv = Bool, lightmap = Bool, psx = Bool, wind = Bool, tint = Bool })
        case MaterialFragmentTemplate(Render3d.ProgramKey.ProgramKind, Bool)
        case ScreenPassFragment(Render3d.ScreenPasses.ScreenPassKind)
    }

    /// 鍵 → 字の API。その言語に無い種類（GL だけの blit・WebGPU だけのビルボードの影の frag など）と、表に無い鍵は None。
    pub type alias ShaderSourceProvider = { glsl = ShaderSourceKey -> Option[String], wgsl = ShaderSourceKey -> Option[String] }

    /// GPU に置いたメッシュ 1 つ（Render3d.MeshTable の番号で引く）。vbo は位置・法線・色の 9 個ずつを交互に並べた物。
    /// skin = ジョイントの番号と重みの VBO（ジョイントの無い形は None）。
    /// surface = uv（location 5）の VBO（uv の無い形は None）。tangents = タンジェント（location 6）の VBO（要素 1 つ・0 はまだ上げていない）。
    /// uv2 = 2 本目の uv（location 7）の VBO・tint = 頂点ごとの線形の tint（location 8・Scene3d.StaticBatch が繋いだ形だけ）の VBO（無い形は None）。
    // WhyNot: uv を位置・法線・色の並びへ混ぜない — uv の無い形まで stride が伸び、uv の無い形の頂点バッファの中身が変わる。
    // WhyNot: タンジェントを uv と同じ VBO で形を上げる時に上げない — 法線マップの材質で描く時まで求めずに済ませる（Mesh3d が初めて読む時に求める）。
    pub type alias MeshEntry = {
        vao = Int32, vbo = Int32, ibo = Int32, skin = Option[SkinBuffers], surface = Option[Int32], tangents = Array[Int32, Global], uv2 = Option[Int32],
        tint = Option[Int32], indexCount = Int32, vertexCount = Int32
    }

    /// 頂点ごとのジョイントの番号（ivec4・location 3）と重み（vec4・location 4）の VBO。
    // WhyNot: 位置・法線・色の交互の並びへ混ぜない — 番号は整数の属性で、float の並びに入れると骨の無い形まで stride が伸びる。
    pub type alias SkinBuffers = { joints = Int32, weights = Int32 }

    /// GL の左下原点の画素の矩形。
    pub type alias PixelBox = { x = Int32, y = Int32, width = Int32, height = Int32 }

    /// 塗りのシェーダーへ渡す影。tex = 影の地図（深度テクスチャ）・matrix = Scene3d.Backend.shadowMatrix（列優先 16 個）・
    /// spotIndex = pickLights の後のスポットの並びの何番目に掛けるか。
    pub type alias ShadowUse = {
        tex = Int32, matrix = Array[Float32, Global], bias = Float64, pcfRadius = Int32, strength = Float64, spotIndex = Int32
    }

    /// 塗りのシェーダーへ渡す太陽の影（Scene3d.Backend.directionalShadowOf の値）。bias = 地図の値から引く量（z の単位）・
    /// normalShift = 受ける点を法線の向きへずらす world の長さ・forward = カメラの前の向き・fade = (distance, fadeWidth)。
    pub type alias SunShadowUse = {
        tex = Int32, matrix = Array[Float32, Global], bias = Float64, normalShift = Float64, pcfRadius = Int32, strength = Float64,
        forward = Array[Float32, Global], distance = Float64, fadeWidth = Float64, softnessScale = Float64
    }

    /// 塗りのシェーダーへ渡す点光源の影（Scene3d.PointShadows.atlasOf の値を uniform の並びにした物・pointShadowUseOf）。tex = atlas（深度の 2d-array）・
    /// lights = uPointShadow の点光源 8 本分の (slot, A, B, strength)（影を落とさない灯りは slot −1）・atlas = uPointShadowAtlas の (S, 灯り 1 本の面の数, s, pcf)・
    /// bias = uPointShadowBias の (bias, normalBias)・baked = ベイクした影の灯りの枠の表（uBaked の元。ベイクした影の無い場面は空）。
    pub type alias PointShadowUse = { tex = Int32, lights = Vector[(Float32, Float32, Float32, Float32)], atlas = (Float32, Float32, Float32, Float32), bias = (Float32, Float32),
                                      baked = Vector[Scene3d.Internal.Baked.Slot] }

    /// 場面 1 つの影の地図（影を落とすスポットと、太陽と、点光源の atlas。無ければ None）。
    pub type alias SceneShadows = { spot = Option[ShadowUse], sun = Option[SunShadowUse], point = Option[PointShadowUse] }

    /// 影の地図を落とす光の種類。Spot = pickLights の後のスポットの並びの番号・Sun = 太陽（その地図の約束 Scene3d.Backend.directionalShadowOf の値）・
    /// Point = 点光源の影の atlas の 1 面（light の面 face。0〜5・unread = その灯りの地図をベイクした物しか受けず、面に動く物を描かないか（持ち越した集まりは描く）・
    /// slots = 場面のベイクした影の灯りの枠の表（Scene3d.Internal.Baked.slotsOf。ベイクした影の無い場面は空）。
    enum ShadowLight {
        case Spot(Int32)
        case Sun(Scene3d.SunShadowSetup)
        case Point({ atlas = Scene3d.PointShadows.Atlas, light = Scene3d.PointShadows.ShadowedPointLight, face = Int32, unread = Bool, slots = Vector[Scene3d.Internal.Baked.Slot] })
    }

    /// 灯り light の地図をベイクした物しか受けない点光源の面か（その面は集まりの外の物と影を落とすビルボードを選ばず、並べない）。
    def isUnreadFace(light: ShadowLight): Bool = match light {
        case ShadowLight.Point(p) => p#unread
        case _                    => false
    }

    /// 影の地図の描き先 1 枚（深度テクスチャだけを付けた FBO）。width と height = 画素（2d-array は layer 1 枚の大きさ）・layers = 2d-array の layer の数（0 は 2D の絵）。
    /// 作る・捨てるのは寿命の表（Render3d.ShadowMaps）が決める。
    pub type alias ShadowTarget = { fbo = Int32, tex = Int32, width = Int32, height = Int32, layers = Int32 }

    /// 影を落とす光 1 つ（光の種類に依らない）。matrix = world → 光の clip（Scene3d が Float64 で出す）・
    /// frustum = 影を落とす物の間引き・settings = mapSize・bias・pcfRadius・strength。
    type alias ShadowCaster = { matrix = Mat4.Mat4, frustum = Frustum.Frustum, settings = Scene3d.ShadowMap }

    /// 影の地図を描く材料。light = 影を落とす光・plain = 骨の無い物・skinned = 骨つきの物（描く順）。
    type alias ShadowPlan[b] = { caster = ShadowCaster, light = ShadowLight, plain = List[b], skinned = List[b] }

    /// 組んだプログラムと、その GLSL が宣言した uniform の location（Render3d.Uniforms の handle で引く）。program が 0 なら組めなかった（locs は空）。
    pub type alias ProgramUniforms = { program = Int32, locs = UniformLocations }

    /// 1 つの場面の目と光と影（置いた物を描くプログラムへ渡す物）。variant = 場面のシェーダーの変種（shaderVariantOf）。
    pub type alias CameraData = { view = Array[Float32, Global], proj = Array[Float32, Global], lights = LightData, shadows = SceneShadows, variant = ShaderVariant, shaderParams = Map[String, Float64] }

    /// 骨つきの版のプログラム。
    pub type alias SkinnedPrograms = { lit = ProgramUniforms, depth = ProgramUniforms }

    /// 置いた物 1 つと、描く時に曲げる Pose（Scene3d.skinningOf。None なら骨の無い版で曲げずに描く）と、その joint texture の行（骨の無い物は 0）。
    /// culled = 視錐台の外なので描かない（形と絵は今のコマで使った物として数え、GPU から捨てない）。
    type alias MeshDraw = { fields = Scene3d.InstanceFields, pose = Option[Pose3d.Pose3d], poseRow = Int32, culled = Bool }

    /// 組んだ材質のプログラム 1 つ。built = 組んだ時の材質の木と、同じ GLSL を生むと確かめた材質の参照（Render3d.MaterialCacheCheck が次に来た材質と比べる）。
    /// paramNames = ShaderGen.compile3d が uParamN に割り当てた名前の並び・texReads = uTexN に貼る (名前, 補間) の並び
    /// （組んだ時の材質の名前。同じプログラムを名前だけ違う材質が使うので、貼る名前は描く材質から引き直す）。
    /// uniforms#program が 0 なら組めなかった。uParamN は paramNames の並び・uTexN・uTexFlipN・uTexLevelsN は texReads の並びの番号（R3dUniform.Param(i) など）。
    pub type alias MaterialEntry = {
        built = Render3d.MaterialCacheCheck.Built, paramNames = List[String],
        texReads = List[(String, ShaderDoc.FilterMode)], normalMapped = Bool, lightmapped = Bool, coverage = Bool, uniforms = ProgramUniforms, lastUsed = Int64
    }

    /// 材質の Tex の名前を絵に引く元。textureOf = 全体の登録（project.json・レンダーターゲット）・
    /// own = 場面の textures（Texture3d.name → 絵）。
    pub type alias TextureSource = { textureOf = String -> Option[Scene3dRenderer.RegisteredTexture] \ IO, own = Map[String, Texture3d.Texture3d] }

    /// 材質の 1 枚を貼る材料。levels = 段の数（1 なら段の無い sampler で段 0 を読む）。
    type alias BoundTexture = { texId = Int32, flipped = Bool, levels = Int32 }

    /// 材質のプログラムを何のために使うか。Color = 光を当てた色・Depth = cutout で抜いた奥行きの灰色。
    pub enum MaterialPass {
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
    /// （その組の形を meshes に足した物）・kept = 作り終えた組の控え・形・絵の lastUsed（毎コマ今の世代にして、置き場の上限と idle で捨てられないようにする）。
    pub type alias PreloadState = {
        builtKey = Option[DrawCmd.StaticKey], meshes = Set[String], programs = Set[Int32], textures = Set[TextureSlot], rebuilds = List[Int64],
        pairs = Vector[(Scene3d.StaticGroup, Scene3d.Scene3dCmd)], settled = Set[Int32], kept = Vector[Array[Int64, Global]]
    }

    // pointCount, pointPos, pointColor, pointRange, spotCount, spotPos, spotDir, spotColor, spotRange, spotCone
    enum LocalLightValues {
        case LocalLightValues(Int32, Array[Float32, Global], Array[Float32, Global], Array[Float32, Global], Int32, Array[Float32, Global], Array[Float32, Global], Array[Float32, Global], Array[Float32, Global], Array[Float32, Global])
    }

    // reflectZenith, reflectHorizon, reflectGround, reflectCurve, skySunDir, skySunDisk, skySunGlow, envOn, envBoxOn, envBoxMin, envBoxMax, envBoxCenter, envLevels, envIntensity, envSrgb
    enum ReflectionValues {
        case ReflectionValues(Array[Float32, Global], Array[Float32, Global], Array[Float32, Global], Float32, Array[Float32, Global], Array[Float32, Global], Array[Float32, Global], Int32, Int32, Array[Float32, Global], Array[Float32, Global], Array[Float32, Global], Float32, Float32, Int32)
    }

    /// 1 つの場面の光を uniform へ渡す形にした物（点光源・スポットは Scene3d.Backend.pickLights で選んだ後）。
    pub type alias LightData = {
        ambient = Array[Float32, Global], hemisphere = Float32, toonSteps = Int32,
        localLights = LocalLightValues,
        fogOn = Int32, fogColor = Array[Float32, Global], fogRange = Array[Float32, Global], eye = Array[Float32, Global],
        reflections = ReflectionValues,
        sunDir = Array[Float32, Global], sunColor = Array[Float32, Global], inverseUnitsPerMeterSquared = Float32,
        psx = Array[Float32, Global], psxTarget = Array[Float32, Global], copyFrame = Array[Float32, Global], vertexSnap = Float32,
        sh = Array[Float32, Global], skyContribution = Float32, aoValues = Array[Float32, Global]
    }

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

    /// 点光源の影の atlas（2d-array）を貼るテクスチャの unit（0〜13 は使用中。GL 3.3 と WebGL2 が約束する 16 の内）。
    /// 影の無い間も、sampler2DArray は 2D の絵と同じ unit を指せないので（draw が INVALID_OPERATION）、この unit に blank の 2d-array を貼っておく。
    def pointShadowTextureUnit(): Int32 = 14

    /// 材質の法線マップを貼るテクスチャの unit（材質の絵は 0〜5）。
    def normalMapTextureUnit(): Int32 = 6

    /// ベイクした光（lightmap）を貼るテクスチャの unit（0〜5 は材質の絵・6 は法線マップ・7 は影の地図）。
    def lightmapTextureUnit(): Int32 = 8

    /// 影の無い場面で影の地図の代わりに使う unit（1 × 1 の透明な黒を貼ったままにする）。
    def blankTextureUnit(): Int32 = 9

    /// 環境マップ（周りの景色のパノラマ）を貼るテクスチャの unit（1 つの場面に 1 枚）。
    def environmentTextureUnit(): Int32 = 12

    /// ベイクした影の絵の 1 枚目と 2 枚目を貼るテクスチャの unit（色の pass の間、+smask の材質の frag のために貼っておく）。
    /// 16 を超える番号は、GL 3.3 と WebGL2 が約束する unit の合計（32 以上）の内。1 つの frag で使える sampler の上限 16 に対して、+smask の材質の frag は
    /// 材質の絵 6・法線マップ・スポットと太陽と点光源の影・環境マップ・SSAO の mask・写し・ベイクした影 2 の 15 まで（lightmap と骨は +smask の物に付かない）で、余りは 1。
    // WhyNot: lightmap の unit と共有しない — 1 つの場面の中で lightmap つきの物とベイクした物が並び、材質ごとに貼り直すことになる。
    def bakedTextureUnits(): (Int32, Int32) = (17, 18)

    /// joint texture を貼るテクスチャの unit。
    pub def jointTextureUnit(): Int32 = 10

    /// 1 体ごとの値のテクスチャを貼るテクスチャの unit。
    pub def instanceTextureUnit(): Int32 = 11

    def maxShadowMapSize(): Int32 = Scene3d.shadowLimits()#mapSize

    def maxShadowPcfRadius(): Int32 = Scene3d.shadowLimits()#pcfRadius

    /// 場面の絵の置き場の上限。megabytes = GPU に持つ量（MB。project.json の scene3dTextureBudgetMB）・
    /// count = 枚数（scene3dTextureBudgetCount）。超えたら今と前のコマで使っていない古い物から捨てる。
    pub type alias TextureBudget = { megabytes = Int32, count = Int32 }

    /// EngineConfig（project.json）の 2 つのキーから場面の絵の置き場の上限を組む。
    pub def textureBudgetOf(config: GameEngine.EngineConfig): TextureBudget =
        { megabytes = config#scene3dTextureBudgetMB, count = config#scene3dTextureBudgetCount }

    /// 場面のどれかのビルボードが、名前が isName に当たる絵を貼るか（材質の Tex は数えない）。
    pub def readsTexture(isName: String -> Bool, scenes: List[Scene3d.RenderCmd]): Bool =
        List.exists(cmd -> List.exists(b -> isName(Scene3d.billboardFieldsOf(b)#texture), cmd#scene#billboards), scenes)

    /// 場面の矩形（at・size）を描き先の画素へ写す（量子化は 2D の clip と同じ DrawCmd.clipPixels）。
    pub def sceneRect(vp: Scene3dRenderer.Viewport, cmd: Scene3d.RenderCmd): PixelBox =
        let (x0, y0, x1, y1) = DrawCmd.clipPixels({ scaleX = vp#scaleX, scaleY = vp#scaleY },
                                                  { position = cmd#at, size = cmd#scene#size });
        { x = vp#x + x0, y = vp#y + vp#height - y1, width = x1 - x0, height = y1 - y0 }

    /// scissor = 場面の矩形 ∩ clip ∩ design 領域（clip が外へはみ出しても黒帯を侵さない）。
    pub def clipBox(vp: Scene3dRenderer.Viewport, rect: PixelBox, clip: Option[Rect2.Rect2]): PixelBox =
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

    /// 列優先 16 個の float の並び（glUniformMatrix4fv に transpose = false で渡す形）。
    pub def matrixArray(m: Mat4.Mat4): Array[Float32, Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let out = Array.repeat(Global, 16, 0.0f32);
        Mat4.toColumns(m) |> Vector.forEachWithIndex((i, v) -> Array.put(RenderUtil.f32(v), i, out));
        out
    }

    // ── メッシュの置き場 ──

    /// ビルボードの絵 name が見つからない時の知らせ（GL と WebGPU の backend が同じ字で出す）。
    pub def missingBillboardTextureLine(name: String): String =
        "scene3d: ビルボードのテクスチャ '${name}' が見つからない — 描かない（project.json の textures に同名の宣言があるか確認）"
}
