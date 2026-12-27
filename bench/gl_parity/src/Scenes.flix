// 突き合わせに使う場面（scene）の宣言。GL と SoftRaster の両方が同じこの列を描き出す。
//
// A 段階（バイト一致を主張する層）の scene 規約:
//   1. 整数座標・整数寸法・整数倍率のみ（小数の丸めの差を測るのは B 段階の仕事）。
//      倍率 = texel→画素の拡大率が整数、の意味（sprite の scale 値そのものではない —
//      blitRegion の scale が 0.5 でも、貼り先/切り出し元の比が整数なら規約内）
//   2. 色は k/255 で表せる値のみ・alpha は 1.0（8bit に落ちない中間値は正規化で ±1 が出うる）
//   3. 縞は軸平行（dir=1/2）と市松だけ。45° 縞・角丸・枠は GL だけ AA が掛かるので入れない
//   4. 時刻は固定値（アニメ無し — 2 回描き出して同じ絵になることが決定性検証の前提）
mod Scenes {

    use fge::{Camera3d, Color, Decal3d, DrawCmd, Gltf, HeadlessLoad, Light, Mat4, Mesh3d, Model3d, MultiMesh3d, Pose3d, PostProcess, PxSprite, PxSpriteDoc, RawDraw, Render, RenderTarget, RenderUtil, Scene3d, ShaderDoc, Shadow, Skin3d, Texture3d, Num, Vec2, Vec3, Water3d}

    // 寸法の権威は整数側 — Float 側を権威にすると Int へ戻す丸めが要る。
    pub def designWi(): Int32 = 320
    pub def designHi(): Int32 = 180

    pub def designW(): Float64 = Int32.toFloat64(designWi())
    pub def designH(): Float64 = Int32.toFloat64(designHi())

    /// pass 名の一覧。pass は常に design 寸なので、寸法引きはこの名前だけで足りる。
    pub def passNames(): List[String] =
        all() |> List.flatMap(sc -> sc#passes) |> List.map(p -> p#name)

    /// 画面口（FLIX_GE_FRAME_SHOT）で撮るか、ターゲット口（GlReadback 直呼び）で撮るか。
    pub enum ShotVia with Eq {
        case ViaTarget
        case ViaScreen
    }

    pub type alias Scene = {
        name = String,
        via = ShotVia,
        passes = List[Render.Pass],
        // GL で Pass の列を何コマ描いてから撮るか（2 以上 = 前のコマの中身が見えていないことを確かめる場面）。
        repeats = Int32,
        // Pass の名前 → ターゲットの作り方（倍率）。
        targets = Map[String, RenderTarget.Descriptor],
        // A 段階（バイト一致を主張する）か。false は B 段階（差の数だけ報告し、落とさない）。
        exact = Bool,
        items = List[Render.PlacedItem]
    }

    pub def all(): List[Scene] =
        boxes() :: spriteNearest() :: passPaste() :: texField() :: lightMap() :: radial() :: veil()
            :: passChain() :: passLaterRead() :: passMask() :: passHalf() :: passQuarterOdd() :: linearRead()
            :: castShadow() :: paramRead() :: depthRed() :: afterScene3d() :: sceneBetweenBoxes() :: materialStripes() :: sceneParams3d() :: spotShadow() :: skinBend()
            :: texturedBox() :: normalBump() :: skinNormal()
            :: mipFloor() :: mipFloorScaled() :: mipFloorWorld() :: psxFloor3d() :: psxBox3d() :: psxSkin3d() :: vertexColorTexture3d() :: gltfTextured() :: windowPass3d()
            :: hdrPass() :: hdrWindowHalf() :: hdrMultiply() :: texSizeScaled() :: rectBayer() :: tonemap() :: fxaa()
            :: lightmapBaked3d() :: lightmapNormal3d() :: spotSoftEdge3d() :: gltfEmissive3d() :: cullOffscreen3d()
            :: skyGradient3d() :: glassPane3d() :: doubleSided3d() :: msaaEdges()
            :: linearOverlap3d() :: mipSrgbAverage3d() :: emissionIntensity3d() :: skinCrowd() :: skinCrowdRows() :: instanceRows() :: batchKeys3d() :: sameDepthOrder3d()
            :: pbrSpheres3d() :: pbrNoSky3d() :: pbrMapped3d() :: pbrOcclusion3d() :: gltfPbr3d() :: pbrEnvironment3d() :: pbrEnvironmentBox3d() :: pbrEnvironmentSky3d() :: skyIrradiance3d() :: hdrEnvironment3d() :: lightmapHdrRect3d()
            :: sunLit3d() :: sunShadow3d() :: sunSpotShadow3d() :: sunPbr3d() :: pointShadowPhysical3d()
            :: billboardShadowOf(BillboardShadowYard.SunSide.Axis, "billboardShadowAxis")
            :: billboardShadowOf(BillboardShadowYard.SunSide.Diagonal, "billboardShadowDiagonal")
            :: billboardShadowOf(BillboardShadowYard.SunSide.Side, "billboardShadowSide")
            :: PostScenes.postStackLook() :: PostScenes.postStackDepthBand() :: PostScenes.postStackCrt() :: PostScenes.postStackGlowPass() :: PostScenes.bloomCmpLuminance() :: PostScenes.bloomCmpLuminanceLow() :: PostScenes.bloomCmpPass()
            :: PostScenes.ambientOcclusionMask3d() :: PostScenes.ambientOcclusion3d()
            :: PostScenes.ambientOcclusionFog3d() :: PostScenes.ambientOcclusionFocus3d() :: PostScenes.ambientOcclusionBandFog3d()
            :: PostScenes.ambientOcclusionSkyFog3d() :: PostScenes.ambientOcclusionBackgroundFog3d() :: PostScenes.ambientOcclusionSkyDepth3d()
            :: PostScenes.decalAmbientOcclusion3d() :: decal3d()
            :: staticBatch3d() :: staticBatchInstances3d() :: staticBatchShared3d() :: staticBatchSharedInstances3d() :: screenReflectionVersions3d() :: screenReflectionRough3d() :: windSway3d() :: normalLayers3d() :: opaqueCopy3d() :: opaqueCopyStatic3d() :: opaqueCopyStaticOnly3d() :: opaqueCopyMsaa3d() :: opaqueCopyDecal3d() :: opaqueCopyTwoStage3d() :: opaqueCopyLensShift3d() :: screenReflection3d() :: screenReflectionMutual3d() :: screenReflectionMutualMsaa3d() :: water3d() :: water3dFlat() :: skySun3d() :: waves3d() :: waveCrestFoam3d() :: castShadowsOff3d() :: hashCollide3d() :: TexPolyScenes.texturedPolygon() :: Nil

    /// B 段階の scene のうち、違う画素の数に上限を置く物（名前 → 許す画素数）。3D の場面は GL と CPU で三角形の縁の
    /// 画素の取り方と浮動小数の丸めが違い、バイトでは一致しない（docs/backend-parity.md の Shader 面と同じ扱い）。
    /// 上限は縁の画素の数から決める（この 2 つは軸にそろった縁で、Apple Silicon では 0 px だった）— 前後や状態の漏れが
    /// 崩れると、面の中が丸ごと違って桁が変わる。mip の 3 つは、段の境目の帯で GPU が lod の小数と混ぜる重みを丸める ±1 が
    /// 数百 px 出る（段を 1 つ取り違えると ±40 の差が千 px を超える）。
    /// HDR の Pass を補間で読む 2 つ（hdrWindowHalf・tonemap）は、half と float32 / float64 の丸めが 8bit の境目に落ちた平らな面が
    /// まとめて ±1 になり千 px の桁が出る（式を取り違えると ±10 を超える差が面ごとに出る）。fxaa は斜めの縁の画素だけが割れる
    /// （FXAA が効かないと縁の全部が割れて数百 px を超える）。texSizeScaled は寸法を取り違えると縁が 1 画素ずれて百 px を超える。
    /// lightmap の 2 つは、GPU の補間の重みの丸めの ±1 が段差の縁に出る（lightmapBaked3d は約 400 px で、全部が市松の升の境・
    /// 材質の絵の texel の境・板のふちの 1 px 以内。lightmapNormal3d は約 260 px で、ほぼ同じ）。環境光か hemisphere を足す・
    /// 色空間や intensity を取り違えると、板（約 4,700 px と 7,700 px）の中が丸ごと違い、差も ±1 を超える。
    /// spotSoftEdge3d は床の輪の縁のなめらかな坂で丸めの ±1 が約 20 px 出る。内側の角を取り違えると左の輪の縁の帯（数千 px）が丸ごと違う。
    /// 段 4 の 4 つ（Apple Silicon で skyGradient3d 0 px・glassPane3d 0 px・doubleSided3d 4 px・msaaEdges 652 px）: 空は向きの丸めの ±1 が
    /// 坂に散る。半透明と両面は縁の 1 px 以内。msaaEdges は GL だけが縁を標本で混ぜるので、差は棒と縞の縁の画素の数（minDiffOf も見る）。
    /// 線形の色の 3 つ（Apple Silicon で linearOverlap3d 23 px・mipSrgbAverage3d 1,591 px・emissionIntensity3d 0 px）: 光の重なりは暗い坂の丸めの ±1 が
    /// 散る。白黒の市松の床は段の境目の帯で GPU の混ぜる重みの丸めが ±3 まで出る（灰の市松の mipFloor より濃淡が倍なので差も倍）。
    /// 片方だけ線形へ戻し忘れると、板・ビルボード・遠くの床・光る板の面が丸ごと違い、差は面の画素の数（千 px の桁）になる。
    /// 3D の色を線形の量で計算すると、mipFloor の 3 つは約 720 px・skinNormal は約 330 px（暗い所の丸めの ±1 が sRGB の曲線の傾きで増える）。
    /// 骨つきの群れの 2 つと四角の群れ（Apple Silicon で skinCrowd 797 px・skinCrowdRows 42 px・instanceRows 178 px）: GL と CPU の三角形の縁の取り方の差で、板の縁と影の縁に出る。
    /// metallic と roughness の 3 つ（Apple Silicon で pbrSpheres3d 80 px・pbrNoSky3d 34 px・pbrMapped3d 259 px）: 球は鏡面の坂の丸めの ±1 が散る。pbrNoSky3d は toonSteps が 3 なので、
    /// 拡散の段の境目に落ちた画素が Float32 と Float64 の丸めで 1 段（±19 まで）割れる（鏡面は段付けしない）。pbrMapped3d は絵の B と G を読む縁の ±1。
    /// 式を取り違えると球の中（1 個で約 1,700 px）が丸ごと違い、差は千 px を超える。
    /// 材質の AO の pbrOcclusion3d（Apple Silicon で 349 px・max ±1）: 324 px が板と箱の縁と市松の絵の升の境（Linear の補間の坂）に、残りが平らな面の丸めの ±1 に出る。
    ///   AO の成分や丸めを取り違えると板と箱の中（約 2,000 px）が丸ごと違い、max も ±1 を超える。
    /// 環境マップの 3 つ（Apple Silicon で pbrEnvironment3d 112 px・pbrEnvironmentBox3d 112 px・pbrEnvironmentSky3d 1,323 px）: 球は絵の補間の ±1〜2。
    /// pbrEnvironmentSky3d は背景の全画素（33,600 px）が絵の補間（Float32 と Float64）の丸めで ±1 割れる。向きを取り違えると背景が丸ごと別の絵になり、max が桁で変わる。
    /// 太陽の 4 つ（Apple Silicon で sunLit3d 0 px・sunShadow3d 0 px・sunSpotShadow3d 45 px・sunPbr3d 87 px）: 影の縁の画素が地図の奥行きの比べ（Float32 と Float64）で割れるのと、
    /// 球の鏡面の坂の丸め（±3 まで）。太陽の項か影の地図の箱を取り違えると、床の面（数千 px）が丸ごと違い、桁が変わる。
    /// batch の頭の物の tint か emission で描くと板 1 枚で 300 px を超えて列ごとに違い、行を取り違えると板の曲がりが変わって縁の数が桁で増える。
    /// PostStack の 2 つ（Apple Silicon で postStackLook 11,890 px ±8・postStackDepthBand 547 px ±72）: 前者は tonemap と同じ HDR の補間の丸めの ±1〜8 が
    /// 平らな面とブルームの坂に出る。後者は奥行きの絵の縁（板と床の境・床の奥の端）で、くっきりとぼかした場面の混ぜ方が奥行きの丸めで割れる 1〜2 px の帯。
    /// 奥行きの帯の取り違え（near・range）やブルームの足し忘れは面の全部（数万 px）が違う。
    /// PS1 風の 3 つ（Apple Silicon で psxFloor3d 424 px・psxBox3d 6 px・psxSkin3d 29 px）: 色の丸めは 8 bit の ±1 を段の境目で 1 段（5 ビットで ±8）に
    /// 広げ、頂点の丸めは Float32 と Float64 の丸めが格子の真ん中に落ちた頂点を 1 画素ずらす（縁の 1 列が丸ごと割れる）。アフィンの床は Nearest の絵の
    /// texel の境が画面の上で長い斜めの線になり、その線の上の画素が GPU の補間の丸めで隣の texel を読む（max ±214 は色の違う texel どうし）。
    /// 色の丸めかアフィンを取り違えると床の面（数万 px）が丸ごと違う。
    /// postStackCrt（Apple Silicon で 54 px ±63）: 元の psxBox3d の縁の割れ（6 px）を横のぼかしが 5 点に広げた物。ぼかしの向きか半径を取り違えると面の縁の全部（千 px の桁）が違う。
    /// lightmapHdrRect3d（Apple Silicon で 28 px ±1）: 縞の縁の補間の丸め。矩形か half の読みを取り違えると板の面（千 px の桁）が違う。
    /// hdrEnvironment3d（Apple Silicon で 267 px ±2）: 球の縁と粗い球の段の混ぜの丸め（half と Float64）。sRGB から戻すのを取り違えると球と背景の全部が違う。
    /// skyIrradiance3d（Apple Silicon で 3 px ±1）: 球の坂の丸めの ±1。基底の並びを取り違えると球と床の面（千 px の桁）が違う。
    /// vertexColorTexture3d（Apple Silicon で 32 px ±1）: 頂点の色の坂の補間の丸め。頂点の色を掛け忘れる・2 倍を取り違えると板の面（千 px の桁）が違う。
    /// SSAO の 5 つ（Apple Silicon で ambientOcclusionMask3d 200 px ±4・ambientOcclusion3d 90 px ±1・ambientOcclusionFog3d 63 px ±1・
    /// ambientOcclusionFocus3d 110 px ±1・ambientOcclusionBandFog3d 2,108 px ±35）: mask は tap の角の cos・sin と ign の fract（f32 と Float64）が
    /// 丸めの境目に落ちた画素で 1 tap だけ別の画素を読む ±1〜4 で、奥行きの段差（箱の縁・壁と床の境）の近くにだけ出る。仕上がりは mask の ±1 が
    /// 環境の光に掛かった ±1。BandFog は DepthBand の帯の縁（postStackDepthBand と同じ割れ）。法線の向き・半径の単位・掛ける項を取り違えると
    /// 床と壁の面（数千 px）が丸ごと違い、桁が変わる。
    /// デカールの 2 つ（Apple Silicon で decal3d 183 px ±108・decalAmbientOcclusion3d 214 px ±1）: decal3d の ±1 は lightmap の板の texel の境の補間の丸め
    /// （lightmapBaked3d と同じ）・±108 は浅い角で見る床の板の Nearest の texel の境の 1 列（7 px・psxFloor3d と同じ割れ）。板を片方だけ描き落とすと、
    /// 一番小さい cutout の板（1.5 角）でも約 410 px が違う。decalAmbientOcclusion3d は SSAO の場面と同じ mask の ±1。板が SSAO を受けるのを片方だけ落とすと、約 640 px（±17）が違う。
    /// hashCollide3d（Apple Silicon で 0 px）: 軸にそろった板だけ。make hash-collide-check で鍵がぶつかった時に確かめが外れると、列の板が隣の色になり 2,000 px を超える。
    /// texturedPolygon（Apple Silicon で 310 px ±1）: 絵の色の境目の双線形の坂で、GPU の重みの丸め（小数部 8 bit 程度）と Float64 の差が ±1 に割れる。
    /// uv の向き・絵の取り違え・色の掛け忘れは貼った面（数千 px）が丸ごと違う。
    pub def toleranceOf(name: String): Option[Int32] = match name {
        case "texturedPolygon"           => Some(500)
        case "decal3d"                   => Some(300)
        case "decalAmbientOcclusion3d"   => Some(320)
        case "ambientOcclusionMask3d"    => Some(300)
        case "ambientOcclusion3d"        => Some(150)
        case "ambientOcclusionFog3d"     => Some(100)
        case "ambientOcclusionFocus3d"   => Some(170)
        case "ambientOcclusionBandFog3d" => Some(3200)
        case "psxFloor3d"      => Some(800)
        case "psxBox3d"        => Some(20)
        case "psxSkin3d"       => Some(60)
        case "vertexColorTexture3d" => Some(64)
        case "depthRed"        => Some(300)
        case "afterScene3d"    => Some(200)
        case "materialStripes" => Some(300)
        case "sceneParams3d" => Some(300)
        case "spotShadow"      => Some(300)
        case "skinBend"        => Some(400)
        case "texturedBox"     => Some(400)
        case "normalBump"      => Some(400)
        case "skinNormal"      => Some(450)
        case "mipFloor"        => Some(950)
        case "mipFloorScaled"  => Some(950)
        case "mipFloorWorld"   => Some(950)
        case "gltfTextured"    => Some(400)
        case "windowPass3d"    => Some(300)
        case "hdrWindowHalf"   => Some(3500)
        case "texSizeScaled"   => Some(100)
        case "rectBayer"       => Some(0)
        case "tonemap"         => Some(7000)
        case "fxaa"            => Some(300)
        // WhyNot: postStackLook を 3,000 px に戻さない — ブルームは 15 段の半精度の Pass を通り、段ごとの補間の丸めが溜まって ±1〜8 が画面の 2 割に出る。
        case "postStackLook"      => Some(13000)
        case "postStackDepthBand" => Some(800)
        case "postStackCrt"       => Some(110)
        case "lightmapBaked3d" => Some(600)
        case "lightmapNormal3d" => Some(400)
        case "spotSoftEdge3d"  => Some(100)
        case "gltfEmissive3d"  => Some(200)
        case "cullOffscreen3d" => Some(100)
        case "skyGradient3d"   => Some(300)
        case "glassPane3d"     => Some(200)
        case "doubleSided3d"   => Some(100)
        case "msaaEdges"       => Some(1200)
        case "linearOverlap3d" => Some(100)
        case "mipSrgbAverage3d" => Some(2100)
        case "emissionIntensity3d" => Some(100)
        case "skinCrowd"       => Some(1000)
        case "skinCrowdRows"   => Some(100)
        case "instanceRows"    => Some(250)
        case "batchKeys3d"     => Some(100)
        case "staticBatch3d"   => Some(100)
        case "staticBatchInstances3d" => Some(100)
        // 測った差は 32 px（最大 ±6・2026-12-02）。staticBatch3d と同じ許容差にする。
        case "staticBatchShared3d" => Some(100)
        case "staticBatchSharedInstances3d" => Some(100)
        case "windSway3d"      => Some(300)
        case "normalLayers3d"  => Some(2400)
        // 測った差は 205 px（最大 ±19・2026-12-02）。違うのは「ずらした先が物の縁にかかるガラスの画素」と「距離が smoothstep の幅の内にある煙の床際の 1 行」で、
        // どちらも GL の 24bit の奥行きと CPU の Float64 の奥行きが縁で入れ替わると、写しの距離か色が隣の物から読まれて値が跳ねる。
        // WhyNot: 縁にかかる画素を結果と独立に数えて上限にしない — 場面の三角形の縁の数え方（L 計画 3.4 の (a)）を別に作る手間に見合わず、測った値に余裕（約 1.5 倍）を持たせた。
        case "opaqueCopy3d"    => Some(300)
        // Static は opaqueCopy3d と同じ差（205 px）で、持ち越した行を写しの前後に分けても絵は変わらない。
        case "opaqueCopyStatic3d" => Some(300)
        case "opaqueCopyStaticOnly3d" => Some(300)
        // 測った差は 1713 px（最大 ±157・2026-12-02）。opaqueCopy3d の 205 px に、4 標本の GL と標本なしの CPU の物の縁の差（msaaEdges と同じ種類）が乗る。
        // 写しの後の水の中まで違えば、標本をまとめた色か深度の写し方が違う。
        case "opaqueCopyMsaa3d" => Some(2200)
        // 測った差は 191 px（最大 ±19・2026-12-02）。デカールを写しの前に描かないと水越しの赤い板が消えて、板の面積（千 px 以上）が違う。
        case "opaqueCopyDecal3d" => Some(500)
        // 測った差は opaqueCopyTwoStage3d が 169 px（最大 ±92）・screenReflection3d が 579 px（最大 ±6・2026-12-02）。写しの 2 段目と反射の線の当たりが無いと、床の映り込みか水の中の床が丸ごと違って桁が変わる。
        // 当たりの境の画素（確からしさ 0.05〜0.95）を結果と独立に数える形は作らず、測った値の約 2.5 倍を上限にした。
        case "opaqueCopyTwoStage3d" => Some(300)
        // 測った差は 322 px（最大 ±18・2026-12-03）。opaqueCopy3d と同じ縁の割れに、映り込みの床の当たりの境の画素が乗る。測った値の約 1.5 倍を上限にした。
        case "opaqueCopyLensShift3d" => Some(500)
        case "screenReflection3d" => Some(900)
        // 測った差は 506 px（最大 ±87）で、504 px が ±8 以内（反射の色の丸め）・残る 2 px は柱の縁。写しの前の先行描画が抜けると、床の柱の映りの面（約 1700 px）が丸ごと違う。
        case "screenReflectionMutual3d" => Some(800)
        // 測った差は 1386 px（最大 ±126）。上の差に、4 標本の GL と標本なしの CPU の物の縁の差が乗る。
        case "screenReflectionMutualMsaa3d" => Some(2100)
        // 測った差は 2067 px（最大 ±157）。右半分の 4 標本の物の縁と、反射の色の丸め。
        case "screenReflectionVersions3d" => Some(3100)
        // 測った差は 657 px（最大 ±159）。細い柱と横木の縁と、反射の色の丸め。
        case "screenReflectionRough3d" => Some(1500)
        // 測った差は 4252 px（最大 ±151・2026-12-02）。ほとんどが式の丸めの ±1 で、水の面が画面の大半を占めるので数が出る。±151 は岸の縁と反射の当たりの境の画素。式の取り違えは water3dFlat の maxDeltaOf が見る。
        case "water3d" => Some(5000)
        // 測った差は 4820 px（最大 ±76）で、4,626 px が ±1。透けの式（指数・Fresnel・反射）を片方だけ取り違えると、水の面の全体が ±数十ずれる（maxDeltaOf が見る）。
        case "water3dFlat" => Some(9000)
        // 測った差は 3993 px（最大 ±125・2026-12-03）。空（円盤とにじみ）は 0 px で、差は海の面の式の丸めの ±1 と、写しの当たりの境の画素（water3d と同じ）。
        // 円盤の向きを取り違えると空の帯の数千 px が丸ごと違う。
        case "skySun3d" => Some(6000)
        // 測った差は 3232 px（最大 ±77・2026-12-03）。海の面の式の丸めの ±1 と写しの当たりの境の画素で、頂点の動きと法線は GL と CPU が同じ式。
        // 頂点を動かす式か法線の式を片方だけ取り違えると、海の面の全体の明暗の縞がずれて桁が変わる。
        case "waves3d" => Some(5000)
        // 測った差は 6093 px（最大 ±74・2026-12-04）。±1 が 3369 px・±2〜8 が約 2000 px・±9〜16 が 505 px・それより大きいのは 199 px（山の先の泡の坂の上で、
        // 動かした高さの補間の小さなずれが泡の濃さに出る）。高さの読みを取り違えると泡の縞が海の全体でずれ、±16 を超える画素が桁で増える。
        case "waveCrestFoam3d" => Some(8000)
        case "castShadowsOff3d" => Some(100)
        case "hashCollide3d"   => Some(400)
        case "sameDepthOrder3d" => Some(400)
        case "pbrSpheres3d"    => Some(200)
        case "pbrNoSky3d"      => Some(100)
        case "pbrMapped3d"     => Some(400)
        case "pbrOcclusion3d"  => Some(500)
        case "gltfPbr3d"       => Some(400)
        case "pbrEnvironment3d" => Some(400)
        case "pbrEnvironmentBox3d" => Some(400)
        case "pbrEnvironmentSky3d" => Some(2000)
        case "skyIrradiance3d" => Some(100)
        case "hdrEnvironment3d" => Some(600)
        case "lightmapHdrRect3d" => Some(100)
        case "sunLit3d"        => Some(100)
        case "sunShadow3d"     => Some(100)
        case "sunSpotShadow3d" => Some(200)
        case "sunPbr3d"        => Some(300)
        case "pointShadowPhysical3d" => Some(300)
        case "billboardShadowAxis"     => Some(100)
        case "billboardShadowDiagonal" => Some(100)
        case "billboardShadowSide"     => Some(100)
        case _                 => None
    }

    /// 差の最大（成分の差・/255）に上限を置く scene（名前 → 上限）。画素の数が ±1 の丸めで膨らむ場面で、式の取り違え（面の全体が ±数十ずれる）を数でなく大きさで止める。
    /// water3dFlat は測った最大 ±76（岸の縁と反射の当たりの境の画素）。
    pub def maxDeltaOf(name: String): Option[Int32] = match name {
        case "water3dFlat" => Some(100)
        case _             => None
    }

    /// 差が少なくともこの数の画素に出るはずの scene（名前 → 画素数）。GL の側だけが持つ物（MSAA）が効いているかを、CPU との差で見る。
    /// msaaEdges は GL だけが縁を標本で混ぜるので、縁の画素が CPU（MSAA なし・既存の 3D の行と同じ絵）と違う。差が 0 なら MSAA が効いていない。
    pub def minDiffOf(name: String): Option[Int32] = match name {
        case "msaaEdges" => Some(300)
        case _           => None
    }

    /// GL の描き手が描いた置いた物の数（FrameDiagnostics の scene3dCounts#drawn）の期待値を持つ scene（名前 → 数）。
    /// 視錐台の外の物を間引けていなければ数が増え、中の物まで間引くと減る（絵の差では間引きの効き目が見えない）。
    pub def expectedDrawnOf(name: String): Option[Int32] = match name {
        case "cullOffscreen3d" => Some(2)
        case _                 => None
    }

    /// 8bit の値そのままの色（k/255）。A 段階の規約 2 をこの入口で守る。
    def c8(r: Int32, g: Int32, b: Int32): Color =
        { r = f255(r), g = f255(g), b = f255(b) }

    def f255(k: Int32): Float64 =
        Int32.toFloat64(k) / 255.0

    def at(x: Float64, y: Float64, item: Render.Item): Render.PlacedItem =
        { at = { x = x, y = y }, item = item }

    // ── scene 1: 単色 box の重なり（塗り・並び順・ブレンド式・軸平行縞・市松）──

    def boxes(): Scene =
        { name = "boxes", via = ShotVia.ViaTarget, repeats = 1, targets = Map.empty(), exact = true, passes = Nil, items =
            // 左上の白枠なし赤箱 = 向きの目印（gl/soft で同じ隅に出なければ上下反転を疑う）
            at(8.0, 8.0, RawDraw.box({ x = 16.0, y = 16.0 }, c8(255, 64, 64), 10)) ::
            // zIndex 交差: 青(z1) の上に 緑(z2)
            at(40.0, 30.0, RawDraw.box({ x = 80.0, y = 60.0 }, c8(40, 80, 200), 1)) ::
            at(80.0, 60.0, RawDraw.box({ x = 80.0, y = 60.0 }, c8(40, 180, 90), 2)) ::
            // Add: 暗色ベース + 加算（飽和しない値で式そのものを見る）
            at(180.0, 20.0, RawDraw.box({ x = 60.0, y = 40.0 }, c8(60, 60, 60), 1)) ::
            at(200.0, 30.0, RawDraw.box({ x = 60.0, y = 40.0 }, c8(120, 80, 40), 2)
                |> Render.blended(DrawCmd.BlendMode.Add)) ::
            // Multiply: 白ベース × 灰（積が 8bit で割り切れる組）
            at(180.0, 90.0, RawDraw.box({ x = 60.0, y = 40.0 }, c8(255, 255, 255), 1)) ::
            at(200.0, 100.0, RawDraw.box({ x = 60.0, y = 40.0 }, c8(100, 100, 100), 2)
                |> Render.blended(DrawCmd.BlendMode.Multiply)) ::
            // 軸平行の縞（横 dir=1・縦 dir=2）と市松
            at(20.0, 130.0, RawDraw.box({ x = 48.0, y = 40.0 }, c8(200, 60, 140), 3)
                |> Render.striped({ color = c8(255, 255, 255), alpha = 1.0,
                                    width = 4.0, period = 8.0, dir = 1 })) ::
            at(80.0, 130.0, RawDraw.box({ x = 48.0, y = 40.0 }, c8(60, 140, 200), 3)
                |> Render.striped({ color = c8(255, 255, 255), alpha = 1.0,
                                    width = 4.0, period = 8.0, dir = 2 })) ::
            at(140.0, 130.0, RawDraw.box({ x = 48.0, y = 40.0 }, c8(220, 180, 60), 3)
                |> Render.checker({ color = c8(0, 0, 0), alpha = 1.0, cell = 4.0 })) ::
            Nil }

    // ── scene 2: 市松アトラスの sprite（UV 解決と NEAREST・反転・整数倍率）──

    /// アトラスの辺長（assets/atlas.png と対で決める）。
    pub def atlasSide(): Float64 = 16.0

    def atlasSprite(spec: { srcPos = Vec2.Vec2, srcSize = Vec2.Vec2, sx = Float64, sy = Float64,
                            fH = Bool, fV = Bool, z = Int32 }): Render.Item =
        Render.Item.Sprite({ texture = "atlas", tint = { r = 1.0, g = 1.0, b = 1.0 },
            alpha = 1.0, scale = { x = spec#sx, y = spec#sy }, rotation = 0.0, centered = true,
            flipH = spec#fH, flipV = spec#fV,
            sourceRect = Some({ position = spec#srcPos, size = spec#srcSize }),
            zIndex = spec#z, blend = DrawCmd.BlendMode.Normal, maskPolys = Nil, squashY = 1.0, fit = None })

    def fullAtlas(sx: Float64, fH: Bool, fV: Bool, z: Int32): Render.Item =
        atlasSprite({ srcPos = { x = 0.0, y = 0.0 }, srcSize = { x = 16.0, y = 16.0 },
                      sx = sx, sy = sx, fH = fH, fV = fV, z = z })

    def spriteNearest(): Scene =
        { name = "spriteNearest", via = ShotVia.ViaTarget, repeats = 1, targets = Map.empty(), exact = true, passes = Nil, items =
            // 等倍の全面（sourceRect = 全面）
            at(40.0, 40.0, fullAtlas(1.0, false, false, 1)) ::
            // 左上 8x8 の区画を 2 倍
            at(80.0, 40.0, atlasSprite({ srcPos = { x = 0.0, y = 0.0 }, srcSize = { x = 8.0, y = 8.0 },
                                         sx = 2.0, sy = 2.0, fH = false, fV = false, z = 1 })) ::
            // 右上 8x8 の区画を 3 倍
            at(120.0, 40.0, atlasSprite({ srcPos = { x = 8.0, y = 0.0 }, srcSize = { x = 8.0, y = 8.0 },
                                          sx = 3.0, sy = 3.0, fH = false, fV = false, z = 1 })) ::
            // 反転 3 種（白 texel の目印が移る隅で判別できる）
            at(170.0, 40.0, fullAtlas(2.0, true, false, 1)) ::
            at(220.0, 40.0, fullAtlas(2.0, false, true, 1)) ::
            at(270.0, 40.0, fullAtlas(2.0, true, true, 1)) ::
            // 右下区画 4 倍と、角に掛からない途中区画（uvOffset が端でない値）
            at(80.0, 120.0, atlasSprite({ srcPos = { x = 8.0, y = 8.0 }, srcSize = { x = 8.0, y = 8.0 },
                                          sx = 4.0, sy = 4.0, fH = false, fV = false, z = 1 })) ::
            at(170.0, 120.0, atlasSprite({ srcPos = { x = 4.0, y = 4.0 }, srcSize = { x = 8.0, y = 8.0 },
                                           sx = 2.0, sy = 2.0, fH = false, fV = false, z = 1 })) ::
            Nil }

    // ── scene 3: ターゲットに描いて本編へ NEAREST 拡大で貼る ──

    def passPaste(): Scene =
        let p3: Render.Pass = { name = "p3", clear = RenderTarget.LoadOp.Clear(c8(16, 24, 40)), items =
            at(0.0, 0.0, RawDraw.box({ x = 40.0, y = 20.0 }, c8(200, 60, 60), 1)) ::
            at(40.0, 0.0, RawDraw.box({ x = 40.0, y = 20.0 }, c8(60, 200, 60), 1)) ::
            at(0.0, 20.0, RawDraw.box({ x = 80.0, y = 25.0 }, c8(60, 60, 200), 1)) ::
            at(10.0, 5.0, RawDraw.box({ x = 8.0, y = 8.0 }, c8(255, 255, 255), 2)) ::
            Nil };
        { name = "passPaste", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = true, passes = p3 :: Nil, items =
            // 左上 80x45 を 2 倍（整数倍）で画面中央へ
            Render.blitRegion({ name = "p3",
                                src = { position = { x = 0.0, y = 0.0 }, size = { x = 80.0, y = 45.0 } },
                                at = { x = 160.0, y = 90.0 }, size = { x = 160.0, y = 90.0 }, z = 2 }) ::
            Nil }

    // ── scene 4: pass に模様を描き出し、シェーダー面の tex 場が素通しで読む（Wave D の主役）──

    /// pass を r/g/b 素通しで読む Spec。テクスチャ値以降の float 合成をほぼ無くし、
    /// 標本の量子化 4 点（NEAREST・CLAMP・8bit 正規化・上下逆の吸収）だけを見る。
    def passthroughSpec(texName: String): ShaderDoc.Spec =
        { name = "parity_passthrough",
          cycleRate = 0.0,
          bindings = Nil,
          out = ShaderDoc.Out.Fill({
              shade = ShaderDoc.Shade.Rgb({
                  r = ShaderDoc.Field.Tex({ name = texName, chan = ShaderDoc.TexChan.R }),
                  g = ShaderDoc.Field.Tex({ name = texName, chan = ShaderDoc.TexChan.G }),
                  b = ShaderDoc.Field.Tex({ name = texName, chan = ShaderDoc.TexChan.B }) }),
              alpha = ShaderDoc.Field.Const(1.0) }) }

    def texField(): Scene =
        let p4: Render.Pass = { name = "p4", clear = RenderTarget.LoadOp.Clear(c8(0, 0, 0)), items =
            at(0.0, 0.0, RawDraw.box({ x = 160.0, y = 90.0 }, c8(200, 40, 40), 1)) ::
            at(160.0, 0.0, RawDraw.box({ x = 160.0, y = 90.0 }, c8(40, 200, 40), 1)) ::
            at(0.0, 90.0, RawDraw.box({ x = 160.0, y = 90.0 }, c8(40, 40, 200), 1)) ::
            at(160.0, 90.0, RawDraw.box({ x = 160.0, y = 90.0 }, c8(200, 200, 40), 1)) ::
            // 白の目印（左上）と市松（texel が細かく変わる領域）
            at(8.0, 8.0, RawDraw.box({ x = 16.0, y = 16.0 }, c8(255, 255, 255), 2)) ::
            at(120.0, 60.0, RawDraw.box({ x = 80.0, y = 60.0 }, c8(90, 90, 90), 2)
                |> Render.checker({ color = c8(30, 30, 30), alpha = 1.0, cell = 4.0 })) ::
            Nil };
        { name = "texField", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = true, passes = p4 :: Nil, items =
            Render.shaderFill(passthroughSpec("p4"),
                { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } },
                0.0, 1) ::
            Nil }

    // ── scene 5: 光マップの配管（Light.lightMapPass → Multiply blit。Wave F の主役）──
    //
    // A 段階に載せるのは配管（環境光 → pass 内 Add → Multiply 貼り）だけ:
    //   - 影ポリゴンは載せない（斜め縁は GL だけ AA が掛かる — 規約 3）
    //   - 放射（Render.lightAt の組み込み放射テクスチャ）はここでは Add の単色 box で
    //     代役し、放射そのものは radial scene が単体で見る（配管と放射で不一致の源を
    //     切り分けたまま保つ）
    //   - Multiply 貼りの下地は白 1 面（Multiply が恒等になり光マップ値がそのまま画面へ通る）
    // 影の正しさは純関数テスト（TestLight）と feature_lab の目視が担う。

    def lightMap(): Scene =
        let white = c8(255, 255, 255);
        let cfg: Light.LightMapConfig = {
            lights = Nil,
            occluders = Nil,
            viewport = { x = designW(), y = designH() },
            ambient = c8(16, 16, 24),
            shadowStrength = 1.0,
            extrudeLength = 2000.0,
            passName = "lm",
            z = 5 };
        // 灯りの代役 = Add の単色 box 2 枚（重なりの領域で Add の積み上がりも見る）。
        // lightMapPass の items へ追記できることは公式の拡張口（Pass はただのレコード）。
        let base = Light.lightMapPass(cfg);
        let lamps =
            at(48.0, 45.0, RawDraw.box({ x = 128.0, y = 90.0 }, c8(96, 96, 64), 10)
                |> Render.blended(DrawCmd.BlendMode.Add)) ::
            at(144.0, 45.0, RawDraw.box({ x = 128.0, y = 90.0 }, c8(64, 80, 96), 10)
                |> Render.blended(DrawCmd.BlendMode.Add)) ::
            Nil;
        let p = { items = List.append(base#items, lamps) | base };
        { name = "lightmap", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = true,
          passes = p :: Nil,
          items =
            at(0.0, 0.0, RawDraw.box({ x = designW(), y = designH() }, white, 1)) ::
            Light.lightMapOverlay(cfg) ::
            Nil }

    // ── scene 6: 組み込み放射テクスチャ（Render.lightAt / darkAt）──
    //
    // 一致が成り立つ土台 = 放射テクスチャの alpha が常に 255（RadialBuiltin）。
    //   - lightAt（Add）は d+s の整数の足し算になり、下地が何色でも一致する。
    //     重ね置き（Add の積み上がり）と飽和クランプもここで一緒に見る
    //   - darkAt（Multiply）の d×s/255 が割り切れるのは下地が白か黒のときだけ。
    //     下地をその 2 色に限り、光の当たった画素へ掛からないよう z 順を
    //     darkAt → lightAt にする（Add は何にでも exact に乗るが、逆は成り立たない）
    //   - radius = 128 で拡大率 1.0（texel→画素が等倍）。tint 白・strength 1.0 のみ
    //     （中間の tint / strength は float 乗算が入り 8bit に落ちない — 規約 2）
    //   - 四角の左上は画面内（負にしない）。SoftRaster の出力矩形の丸め
    //     （SoftRaster.ri = 0 方向切り捨て）が負座標で 1px 内側にずれ、貼りが等倍で
    //     なくなる — 右下への はみ出しは正の座標のままなので等倍が保たれる

    def radial(): Scene =
        { name = "radial", via = ShotVia.ViaTarget, repeats = 1, targets = Map.empty(), exact = true, passes = Nil, items =
            // 右側の白下地（darkAt の Multiply が exact になる面）
            at(192.0, 0.0, RawDraw.box({ x = 128.0, y = 180.0 }, c8(255, 255, 255), 2)) ::
            // 翳り: 白と黒の下地にだけ掛かる
            Render.darkAt({ at = { x = 256.0, y = 128.0 }, radius = 128.0,
                            strength = 1.0, z = 3 }) ::
            // 明かり 2 枚（重なりで Add の積み上がり・白下地に掛かる所で飽和クランプ）
            Render.lightAt({ at = { x = 128.0, y = 128.0 }, radius = 128.0,
                             color = c8(255, 255, 255), strength = 1.0, z = 4 }) ::
            Render.lightAt({ at = { x = 174.0, y = 158.0 }, radius = 128.0,
                             color = c8(255, 255, 255), strength = 1.0, z = 5 }) ::
            Nil }

    // ── scene 7: 窓の後ろを薄める半透明の幕（Render.fade・α 0.5）──
    // 画面いっぱいの幕を、色の箱と sprite の上に重ねる（ゲームの「確認の窓の後ろを暗くする」と同じ形）。
    // 規約 2 の例外: α は 0.5 だけ使い、色は偶数の k/255 にして、重ねた答えが 8bit で割り切れるようにする
    // （0.5·src + 0.5·dst が整数になる組 —— 丸めの差を出さずに、重ね方そのものの違いだけを見る）。
    def veil(): Scene =
        { name = "veil", via = ShotVia.ViaTarget, repeats = 1, targets = Map.empty(), exact = true, passes = Nil, items =
            at(20.0, 20.0, RawDraw.box({ x = 120.0, y = 80.0 }, c8(200, 120, 60), 1)) ::
            at(160.0, 40.0, RawDraw.box({ x = 100.0, y = 100.0 }, c8(40, 160, 220), 1)) ::
            at(60.0, 110.0, atlasSprite({ srcPos = { x = 0.0, y = 0.0 }, srcSize = { x = 16.0, y = 16.0 },
                                          sx = 4.0, sy = 4.0, fH = false, fV = false, z = 2 })) ::
            at(0.0, 0.0, RawDraw.box({ x = designW(), y = designH() }, c8(40, 20, 60), 10) |> Render.fade(0.5)) ::
            Nil }

    // ── scene 8: Pass の連鎖（前の Pass を次の Pass の面が tex で素通しに読む・3 段）──
    // 素通しの tex 場は A 段階（texField）と同じ標本の量子化だけを見る。段を重ねても 1 段ごとに同じ texel を写すこと。

    def passChain(): Scene =
        let c1: Render.Pass = { name = "c1", clear = RenderTarget.LoadOp.Clear(c8(0, 0, 0)), items =
            at(0.0, 0.0, RawDraw.box({ x = 160.0, y = 90.0 }, c8(200, 40, 40), 1)) ::
            at(160.0, 90.0, RawDraw.box({ x = 160.0, y = 90.0 }, c8(40, 200, 40), 1)) ::
            at(8.0, 8.0, RawDraw.box({ x = 16.0, y = 16.0 }, c8(255, 255, 255), 2)) ::
            at(120.0, 60.0, RawDraw.box({ x = 80.0, y = 60.0 }, c8(90, 90, 90), 2)
                |> Render.checker({ color = c8(30, 30, 30), alpha = 1.0, cell = 4.0 })) ::
            Nil };
        let full = { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } };
        let copyOf = (name, src) -> ({ name = name, clear = RenderTarget.LoadOp.Clear(c8(0, 0, 0)), items =
            Render.shaderFill(passthroughSpec(src), full, 0.0, 1) :: Nil }: Render.Pass);
        { name = "passChain", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = true,
          passes = c1 :: copyOf("c2", "c1") :: copyOf("c3", "c2") :: Nil, items =
            Render.shaderFill(passthroughSpec("c3"), full, 0.0, 1) :: Nil }

    // ── scene 9: まだ描いていない Pass を読む（forward reference）は、面は黒・sprite は貼らない ──
    // GL は Pass の列を 2 コマ描いてから撮る。前のコマの lb の中身が見えていたら右半分・左半分に赤が出て割れる。

    def passLaterRead(): Scene =
        let la: Render.Pass = { name = "la", clear = RenderTarget.LoadOp.Clear(c8(40, 40, 40)), items =
            Render.shaderFill(passthroughSpec("lb"), { position = { x = 0.0, y = 0.0 }, size = { x = 160.0, y = designH() } }, 0.0, 1) ::
            Render.blitRegion({ name = "lb",
                                src = { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } },
                                at = { x = 240.0, y = 90.0 }, size = { x = 160.0, y = designH() }, z = 2 }) ::
            Nil };
        let lb: Render.Pass = { name = "lb", clear = RenderTarget.LoadOp.Clear(c8(200, 60, 60)), items = Nil };
        { name = "passLaterRead", via = ShotVia.ViaScreen, repeats = 2, targets = Map.empty(), exact = true, passes = la :: lb :: Nil, items =
            Render.blit("la", { x = designW(), y = designH() }, 1) :: Nil }

    // ── scene 10: Pass の中の mask 付きの面（ターゲットにもステンシルがある）──
    // 整数座標の矩形 2 枚で抜く（斜めの縁は GL だけ AA が掛かる — 規約 3）。

    def passMask(): Scene =
        let solid: ShaderDoc.Spec = { name = "parity_solid", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(c8(60, 200, 120)), alpha = ShaderDoc.Field.Const(1.0) }) };
        let rect = (x, y, w, h) -> { x = x, y = y } :: { x = x + w, y = y } :: { x = x + w, y = y + h } :: { x = x, y = y + h } :: Nil;
        let pm: Render.Pass = { name = "pm", clear = RenderTarget.LoadOp.Clear(c8(20, 20, 40)), items =
            Render.shaderFillMasked(solid, { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } },
                rect(20.0, 20.0, 100.0, 60.0) :: rect(180.0, 100.0, 80.0, 50.0) :: Nil, 0.0, 1) :: Nil };
        { name = "passMask", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = true, passes = pm :: Nil, items =
            Render.blit("pm", { x = designW(), y = designH() }, 1) :: Nil }

    // ── scene 11: 半分の解像度の Pass（RenderTarget.Descriptor の scale = 0.5）──
    // 整数座標の箱と市松を半分のターゲットに描き、左半分は面の tex 場（Nearest）で・右半分は sprite で貼る。
    // GL はテクセル i を design の点 2i+1 で塗り、描き出しは design で描いてその点を拾う — 整数の縁なら同じテクセルになる。

    def halfItems(): List[Render.PlacedItem] =
        at(0.0, 0.0, RawDraw.box({ x = 160.0, y = 90.0 }, c8(200, 40, 40), 1)) ::
        at(160.0, 90.0, RawDraw.box({ x = 160.0, y = 90.0 }, c8(40, 200, 40), 1)) ::
        at(9.0, 7.0, RawDraw.box({ x = 15.0, y = 13.0 }, c8(255, 255, 255), 2)) ::
        // 市松の升目の境（箱の中心から cell ごと）は偶数にそろえる — 縁が標本点 2i+1 にちょうど乗ると、
        // 升目の色が GL の式の浮動小数の端で決まって割れる（箱の縁は pickedPixel で合わせてあるが、升目は面の中の式）。
        at(122.0, 62.0, RawDraw.box({ x = 80.0, y = 56.0 }, c8(90, 90, 90), 2)
            |> Render.checker({ color = c8(30, 30, 30), alpha = 1.0, cell = 4.0 })) ::
        Nil

    def scaledScene(name: String, scale: Float64, exact: Bool): Scene =
        let pass: Render.Pass = { name = name + "T", clear = RenderTarget.LoadOp.Clear(c8(16, 24, 40)), items = halfItems() };
        { name = name, via = ShotVia.ViaScreen, repeats = 1,
          targets = Map#{ name + "T" => { scale = scale | RenderTarget.defaultDescriptor() } }, exact = exact,
          passes = pass :: Nil, items =
            Render.shaderFill(passthroughSpec(name + "T"), { position = { x = 0.0, y = 0.0 }, size = { x = 160.0, y = designH() } }, 0.0, 1) ::
            Render.blitRegion({ name = name + "T",
                                src = { position = { x = 160.0, y = 0.0 }, size = { x = 160.0, y = designH() } },
                                at = { x = 240.0, y = 90.0 }, size = { x = 160.0, y = designH() }, z = 1 }) ::
            Nil }

    def passHalf(): Scene = scaledScene("passHalf", 0.5, true)

    // ── scene 12: 割り切れない倍率（320 × 0.33 → 106・180 × 0.33 → 60）。B 段階（縦横の倍率が少し違い、整数の縁でも割れうる）──

    def passQuarterOdd(): Scene = scaledScene("passQuarterOdd", 0.33, false)

    // ── scene 13: 半分の Pass を Linear で全面へ読む（sampler 節）。B 段階 — 読む点は同じだが、GPU は補間の重みを
    // 固定小数に丸めるので ±1/255 程度ずれうる ──

    def linearRead(): Scene =
        let lin = chan -> ShaderDoc.Field.Sampler({ filter = ShaderDoc.FilterMode.Linear,
                                                    of = ShaderDoc.Field.Tex({ name = "lrT", chan = chan }) });
        let spec: ShaderDoc.Spec = { name = "parity_linear", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = lin(ShaderDoc.TexChan.R), g = lin(ShaderDoc.TexChan.G),
                                                                     b = lin(ShaderDoc.TexChan.B) }),
                                       alpha = ShaderDoc.Field.Const(1.0) }) };
        let pass: Render.Pass = { name = "lrT", clear = RenderTarget.LoadOp.Clear(c8(16, 24, 40)), items = halfItems() };
        { name = "linearRead", via = ShotVia.ViaScreen, repeats = 1,
          targets = Map#{ "lrT" => { scale = 0.5 | RenderTarget.defaultDescriptor() } }, exact = false,
          passes = pass :: Nil, items =
            Render.shaderFill(spec, { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } }, 0.0, 1) :: Nil }

    // ── scene: 灯りの反対へ倒した影（Shadow.projectedRuns）──
    // 影の帯は斜めの縁と頂点ごとの濃さ（gradPolygon）なので B 段階（差の数だけ報告）。

    /// 人の形（8×12）。'h' 髪・'s' 肌・'c' 服・'p' 脚。
    def heroDoc(): PxSpriteDoc.Doc =
        { version = 1, note = None,
          legend = Map#{ 'h' => "hair", 's' => "skin", 'c' => "cloth", 'p' => "leg" },
          sprites = Map#{ "hero" => { anchor = Vec2.zero(), clips = Map.empty(), frames = Map#{ "idle" =>
              ("..hhhh.." :: ".hhhhhh." :: ".hssssh." :: ".ssssss." :: "..ssss.." :: ".cccccc." ::
               "cccccccc" :: "cccccccc" :: "s.cccc.s" :: "..cccc.." :: "..pp.pp." :: "..pp.pp." :: Nil) } } } }

    def heroColor(key: String): Color = match key {
        case "hair"  => c8(60, 40, 40)
        case "skin"  => c8(200, 150, 120)
        case "cloth" => c8(80, 90, 140)
        case "leg"   => c8(60, 50, 60)
        case _       => c8(255, 255, 255)
    }

    def castShadow(): Scene =
        let foot = { x = 160.0, y = 130.0 };
        let heroAt = { x = 144.0, y = 82.0 };
        let runs = PxSprite.runs(heroDoc(), "hero", "idle", heroAt, false, 4);
        let shadowOf = light -> Shadow.projectedRuns({ runs = runs, foot = foot, light = light, reach = 0.8, depth = 0.3,
                                                       ink = c8(40, 30, 60), alpha = 0.7, z = 1 });
        { name = "castShadow", via = ShotVia.ViaTarget, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            at(0.0, 0.0, RawDraw.box({ x = designW(), y = designH() }, c8(150, 140, 120), 0))
                :: List.flatten(shadowOf({ x = 100.0, y = 110.0 }) :: shadowOf({ x = 230.0, y = 100.0 })
                    :: PxSprite.draw(heroDoc(), "hero", "idle", heroAt, false, 4, heroColor, 2) :: Nil) }

    // ── scene: 面に渡す数（Field.Param / Render.withShaderParams）──
    // 同じ Spec（同じ program）の面 3 枚に別の値を渡す: GL は uniform を描く直前に差し、描き出しは Const に置き換える。
    // 値は 8bit で半分に乗らない数（0.6 → 153・0.2 → 51・0.25 → 64）。右端は値を渡さない（0 で描く）。

    def paramSpec(): ShaderDoc.Spec =
        { name = "parity_param", cycleRate = 0.0, bindings = Nil,
          out = ShaderDoc.Out.Fill({
              shade = ShaderDoc.Shade.Rgb({ r = ShaderDoc.Field.Param({ name = "red" }),
                                            g = ShaderDoc.Field.Param({ name = "green" }),
                                            b = ShaderDoc.Field.Const(0.0) }),
              alpha = ShaderDoc.Field.Const(1.0) }) }

    def paramFill(x: Float64, params: Map[String, Float64]): Render.PlacedItem =
        Render.shaderFill(paramSpec(), { position = { x = x, y = 40.0 }, size = { x = 80.0, y = 100.0 } }, 0.0, 1)
            |> Render.withShaderParams(params)

    def paramRead(): Scene =
        { name = "paramRead", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = true, passes = Nil, items =
            paramFill(20.0, Map#{ "red" => 0.6, "green" => 0.2 })
                :: paramFill(120.0, Map#{ "red" => 0.25, "green" => 0.6 })
                :: paramFill(220.0, Map.empty()) :: Nil }

    // ── scene 16 / 17: 3D の場面（Render.scene3d → GL は Platform.Draw3d.drawScene3d・CPU は SoftRaster3d）。B 段階（toleranceOf）──
    // 光は白の環境光だけ（光の式の差を持ち込まず、前後と状態だけを見る）。目は原点で +Z を向く。

    /// z（world）の平面に立つ、目の側（−Z）を向く四角。x0..x1・y0..y1 は world の範囲。
    def facingQuad(x0: Float64, x1: Float64, y0: Float64, y1: Float64, z: Float64, color: Color): Mesh3d.Polygon =
        { points = Vec3.v3(x0, y0, z) :: Vec3.v3(x0, y1, z) :: Vec3.v3(x1, y1, z) :: Vec3.v3(x1, y0, z) :: Nil, color = color }

    def flatCamera(): Camera3d.Camera3d =
        { eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 1.0, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 }

    def flatScene(size: Vec2.Vec2, z: Int32, instances: List[Scene3d.Instance3d], billboards: List[Scene3d.Billboard3d]): Scene3d.Scene3dCmd =
        { instances = instances, billboards = billboards, zIndex = z,
          environment = { ambient = c8(255, 255, 255), hemisphere = 0.0, toonSteps = 0, fog = None, background = Some(c8(10, 10, 30)) }
          | Scene3d.scene(flatCamera(), size) }

    def shape(polys: List[Mesh3d.Polygon]): Scene3d.Instance3d =
        Scene3d.meshInstance(Mesh3d.fromPolygons(polys), Mat4.identity())

    // 手前（z = 10）の赤い板の後に、奥（z = 20）の青い板を渡す — 渡した順に塗ると青が勝つ。深度で赤が勝てば真ん中は赤。
    // 赤と青の間（z = 15）に市松アトラスのビルボードを立てる（青より手前・赤より奥）。
    def depthRed(): Scene =
        let red = shape(facingQuad(-3.0, 1.0, -2.0, 2.0, 10.0, c8(220, 30, 30)) :: Nil);
        let blue = shape(facingQuad(-8.0, 8.0, -6.0, 6.0, 20.0, c8(30, 60, 220)) :: Nil);
        let board = Scene3d.billboard("atlas", { position = { x = 0.0, y = 0.0 }, size = { x = 16.0, y = 16.0 } },
                                      Vec3.v3(1.5, -2.0, 15.0), { x = 3.0, y = 3.0 }) |> Scene3d.unlit;
        { name = "depthRed", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, flatScene({ x = 240.0, y = 140.0 }, 1, red :: blue :: Nil, board :: Nil)) :: Nil }

    // 3D の場面の後に、同じコマで場面に重なる箱・sprite・mask 付きの面・tex を読む面を描く。深度判定・面の向きでの間引き・blend・
    // ステンシルが場面の後に残っていると、2D が欠けるか色が変わる。場面の中では Linear で読む絵つきの材質（unit 0）の後に
    // NEAREST のビルボードを立てる — 材質の sampler が unit 0 に残ると、ビルボードと sprite の市松がにじむ。
    def afterScene3d(): Scene =
        let solid: ShaderDoc.Spec = { name = "parity_after3d", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(c8(60, 200, 120)), alpha = ShaderDoc.Field.Const(1.0) }) };
        let rect = (x, y, w, h) -> { x = x, y = y } :: { x = x + w, y = y } :: { x = x + w, y = y + h } :: { x = x, y = y + h } :: Nil;
        let plate = shape(facingQuad(-4.0, 4.0, -3.0, 3.0, 10.0, c8(200, 120, 40)) :: Nil);
        let painted = Scene3d.meshInstance(texturedQuad(-5.8, -4.4, 3.4, 4.8, 10.0, 0.0, 1.0), Mat4.identity())
            |> Scene3d.withMaterial(Scene3d.texturedMaterial("atlas", ShaderDoc.FilterMode.Linear));
        let board = Scene3d.billboard("atlas", { position = { x = 0.0, y = 0.0 }, size = { x = 16.0, y = 16.0 } },
                                      Vec3.v3(4.6, -5.0, 9.0), { x = 1.6, y = 1.6 }) |> Scene3d.unlit;
        { name = "afterScene3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, flatScene({ x = 200.0, y = 180.0 }, 1, plate :: painted :: Nil, board :: Nil)) ::
            at(60.0, 60.0, RawDraw.box({ x = 40.0, y = 40.0 }, c8(240, 240, 240), 2)) ::
            at(150.0, 90.0, fullAtlas(4.0, false, false, 2)) ::
            Render.shaderFillMasked(solid, { position = { x = 120.0, y = 20.0 }, size = { x = 180.0, y = 140.0 } },
                rect(130.0, 30.0, 60.0, 40.0) :: rect(220.0, 100.0, 60.0, 50.0) :: Nil, 0.0, 3) ::
            Render.shaderFill(passthroughSpec("atlas"), { position = { x = 208.0, y = 152.0 }, size = { x = 48.0, y = 24.0 } }, 0.0, 3) ::
            Nil }

    // 同じ色・同じ blend の 2 つの箱で、地の色だけの 3D の場面（z = 2）を挟む。前の箱（z = 1）は場面の下に隠れ、後の箱（z = 3）は場面の上に出る。
    // 2 つの箱が場面をまたいで 1 つの run にまとまると、後の箱も場面より先に描かれて隠れ、重なりの 40 × 40 が地の色になる。
    def sceneBetweenBoxes(): Scene =
        { name = "sceneBetweenBoxes", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = true, passes = Nil, items =
            at(40.0, 40.0, RawDraw.box({ x = 80.0, y = 60.0 }, c8(240, 200, 40), 1)) ::
            Render.scene3d({ x = 100.0, y = 60.0 }, flatScene({ x = 120.0, y = 80.0 }, 2, Nil, Nil)) ::
            at(180.0, 100.0, RawDraw.box({ x = 80.0, y = 60.0 }, c8(240, 200, 40), 3)) ::
            Nil }

    /// z の平面に立つ、目の側（−Z）を向く uv つきの四角。左上の角が uv (lo, lo)・右下の角が (hi, hi)（0..1 の外は wrap で読む）。
    def texturedQuad(x0: Float64, x1: Float64, y0: Float64, y1: Float64, z: Float64, lo: Float64, hi: Float64): Mesh3d.Mesh3d =
        let quad = { points = Vec3.v3(x0, y0, z) :: Vec3.v3(x0, y1, z) :: Vec3.v3(x1, y1, z) :: Vec3.v3(x1, y0, z) :: Nil,
                     uvs = { x = lo, y = hi } :: { x = lo, y = lo } :: { x = hi, y = lo } :: { x = hi, y = hi } :: Nil,
                     color = c8(255, 255, 255) };
        match Mesh3d.fromTexturedPolygons(quad :: Nil) {
            case Ok(mesh) => mesh
            case Err(e)   => bug!(e)
        }

    // ── 頂点の色をベイクした絵つきの板（glTF の COLOR_0 → Mesh3d の頂点の色。材質は絵 × 頂点の色）。B 段階 ──
    // 左の板は頂点ごとに暗い灰・橙・青・明るい灰の色、右の板は同じ色に Mesh3d.scaleColors(2.0)（PS1 の 2 倍の掛け算・1 を超える頂点の色）。
    // 光は白の環境光だけ（ベイクした明るさで見せる場面の形）。頂点の色の補間か 2 倍を取り違えると板の面（数千 px）が丸ごと違う。
    def bakedQuad(x0: Float64, x1: Float64, y0: Float64, y1: Float64, z: Float64): Mesh3d.Mesh3d =
        let positions = Vector#{ x0, y0, z, x0, y1, z, x1, y1, z, x1, y0, z };
        let normals = Vector#{ 0.0, 0.0, -1.0, 0.0, 0.0, -1.0, 0.0, 0.0, -1.0, 0.0, 0.0, -1.0 };
        let colors = Vector#{ 0.2, 0.2, 0.2, 1.0, 0.6, 0.3, 0.5, 0.5, 1.0, 0.45, 0.45, 0.45 };
        let built = Mesh3d.fromArrays({ positions = positions, normals = normals, colors = colors, indices = Vector#{ 0, 1, 2, 0, 2, 3 }, skin = None })
            |> Result.flatMap(Mesh3d.withUvs(Vector#{ 0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0 }));
        match built {
            case Ok(mesh) => mesh
            case Err(e)   => bug!(e)
        }

    def vertexColorTexture3d(): Scene =
        let tex = parityTexture();
        let material = Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Nearest);
        let left = Scene3d.meshInstance(bakedQuad(-4.6, -0.6, -2.4, 2.4, 10.0), Mat4.identity()) |> Scene3d.withMaterial(material);
        let right = Scene3d.meshInstance(Mesh3d.scaleColors(2.0, bakedQuad(0.6, 4.6, -2.4, 2.4, 10.0)), Mat4.identity()) |> Scene3d.withMaterial(material);
        let scene = { textures = tex :: Nil | flatScene({ x = 240.0, y = 140.0 }, 1, left :: right :: Nil, Nil) };
        { name = "vertexColorTexture3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 18: 3D の材質（Scene3d.withMaterial → GL は材質のプログラム・CPU は ShaderEval の材質）。B 段階 ──
    // 左の板は World.x の 1 単位ごとの縞（赤と黄）。右の板は cutout で World.y の縞の半分を抜き、色は Param で渡す。
    // 抜けた所から奥の青い板（頂点の色）が見える。光は白の環境光だけなので、色は albedo そのまま。

    /// World の軸 axis の 1 単位ごとに 0 と 1 が入れ替わる縞。
    def worldStripe(axis: ShaderDoc.Axis3): ShaderDoc.Field =
        ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Step, a = ShaderDoc.Field.Const(0.5),
                              b = ShaderDoc.Field.Un({ op = ShaderDoc.UnOp.Fract, of = ShaderDoc.Field.World({ axis = axis }) }) })

    def stripeMaterial(): Scene3d.Material3d =
        Scene3d.material({ name = "parity_stripe3d", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Ramp({ lo = c8(220, 40, 40), hi = c8(240, 220, 60),
                                                                                     field = worldStripe(ShaderDoc.Axis3.X) }),
                                                      alpha = ShaderDoc.Field.Const(1.0) }) })

    def cutoutMaterial(): Scene3d.Material3d =
        Scene3d.material({ name = "parity_cutout3d", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = ShaderDoc.Field.Param({ name = "red" }),
                                                                                    g = ShaderDoc.Field.Const(0.2),
                                                                                    b = ShaderDoc.Field.Const(0.8) }),
                                                      alpha = worldStripe(ShaderDoc.Axis3.Y) }) })
            |> Scene3d.withParams(Map#{ "red" => 0.6 })
            |> Scene3d.withCutout(true)

    def materialStripes(): Scene =
        let back = shape(facingQuad(-8.0, 8.0, -6.0, 6.0, 20.0, c8(30, 60, 220)) :: Nil);
        let stripes = shape(facingQuad(-4.5, -0.5, -2.5, 2.5, 10.0, c8(255, 255, 255)) :: Nil) |> Scene3d.withMaterial(stripeMaterial());
        let cut = shape(facingQuad(0.5, 4.5, -2.5, 2.5, 10.0, c8(255, 255, 255)) :: Nil) |> Scene3d.withMaterial(cutoutMaterial());
        { name = "materialStripes", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, flatScene({ x = 240.0, y = 140.0 }, 1, back :: stripes :: cut :: Nil, Nil)) :: Nil }

    // 場面の共通の値（Scene3d.withShaderParams）。1 つの集まりと 1 つの物を、値の違う 2 つの場面で描く。
    // 赤は場面だけ・緑は両方にあり材質の 0.6 が勝つ・青はどちらにも無く 0。場面をまたいで値が残ると左右の赤が同じになる。
    def sceneParams3d(): Scene =
        let p = (name: String) -> ShaderDoc.Field.Param({ name = name });
        let m = Scene3d.material({ name = "parity_sceneParams3d", cycleRate = 0.0, bindings = Nil,
                                   out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = p("red"), g = p("green"), b = p("blue") }), alpha = ShaderDoc.Field.Const(1.0) }) })
            |> Scene3d.withParams(Map#{ "green" => 0.6 });
        let quad = (x0: Float64, x1: Float64) -> shape(facingQuad(x0, x1, -2.5, 2.5, 10.0, c8(255, 255, 255)) :: Nil) |> Scene3d.withMaterial(m);
        let g = Scene3d.staticGroup("sceneParams3d", ("a", quad(-3.0, -0.5)) :: Nil);
        let half = (x: Float64, red: Float64) ->
            Render.scene3d({ x = x, y = 20.0 }, { groups = g :: Nil | flatScene({ x = 130.0, y = 140.0 }, 1, quad(0.5, 3.0) :: Nil, Nil) }
                |> Scene3d.withShaderParams(Map#{ "red" => red, "green" => 0.2 }));
        { name = "sceneParams3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            half(20.0, 0.8) :: half(170.0, 0.4) :: Nil }

    // ── scene 19: スポットライトの影（SpotLight.shadow → GL は影の地図・CPU は SoftRaster3d）。B 段階 ──
    // 真上から下を向くスポットの下に床を敷き、左の場面だけ光と床の間に板を置く。左の床の板の真下は暗く、右は明るい。
    // 左右とも同じ mapSize の影を持つ — 同じコマの 2 つの場面が地図を取り違えると、左の影が消える。

    /// 高さ y の水平な四角（上を向く。x0..x1・z0..z1 は world の範囲）。
    def upQuad(x0: Float64, x1: Float64, z0: Float64, z1: Float64, y: Float64, color: Color): Mesh3d.Polygon =
        { points = Vec3.v3(x0, y, z0) :: Vec3.v3(x0, y, z1) :: Vec3.v3(x1, y, z1) :: Vec3.v3(x1, y, z0) :: Nil, color = color }

    def shadowSpot(): Scene3d.SpotLight =
        { position = Vec3.v3(0.0, 8.0, 10.0), target = Vec3.v3(0.0, -2.0, 10.0), fovY = 1.4, innerFovY = None, color = c8(255, 255, 255),
          intensity = 1.0, range = 20.0, shadow = Some({ mapSize = 512, bias = 0.0015, pcfRadius = 1, strength = 0.8 }) }

    def shadowScene(withBoard: Bool): Scene3d.Scene3dCmd =
        let camera = { eye = Vec3.v3(0.0, 7.0, 0.0), yaw = 0.0, pitch = 0.73, fovY = 1.0, near = 1.0, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        let floor = shape(upQuad(-8.0, 8.0, 2.0, 18.0, -2.0, c8(200, 200, 200)) :: Nil);
        let board = shape(upQuad(-1.5, 1.5, 8.5, 11.5, 2.0, c8(200, 80, 60)) :: Nil);
        { instances = if (withBoard) floor :: board :: Nil else floor :: Nil, spotLights = shadowSpot() :: Nil, zIndex = 1,
          environment = { ambient = c8(40, 40, 40), hemisphere = 0.0, toonSteps = 0, fog = None, background = Some(c8(10, 10, 30)) }
          | Scene3d.scene(camera, { x = 160.0, y = 180.0 }) }

    def spotShadow(): Scene =
        { name = "spotShadow", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, shadowScene(true)) ::
            Render.scene3d({ x = 160.0, y = 0.0 }, shadowScene(false)) :: Nil }

    // ── 太陽（平行光源）。B 段階 ──
    // 太陽の向きは斜め下（+z の奥へ進む）。影の地図は mapSize 512・pcf 1。distance は目から 40（床の奥まで入る）。

    /// 太陽。withShadow が真なら影を落とす。
    def sunOf(withShadow: Bool): Scene3d.DirectionalLight =
        { intensity = 1.1, color = c8(255, 240, 215),
          shadow = if (withShadow) Some({ mapSize = 512, pcfRadius = 1, distance = 40.0, casterReach = 30.0 | Scene3d.directionalShadow() }) else None
          | Scene3d.directionalLight(Vec3.v3(0.35, -1.0, 0.45)) }

    def sunScene(sun: Scene3d.DirectionalLight, withBoard: Bool, withSpot: Bool): Scene3d.Scene3dCmd =
        { spotLights = if (withSpot) shadowSpot() :: Nil else Nil, directionalLight = Some(sun) | shadowScene(withBoard) }

    // 影なしの太陽: 床と板の上の面が拡散で明るい（左）。右は intensity 0 の太陽 = 太陽なしと同じ絵（ambient だけ）。
    def sunLit3d(): Scene =
        { name = "sunLit3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, sunScene(sunOf(false), true, false)) ::
            Render.scene3d({ x = 160.0, y = 0.0 }, sunScene({ intensity = 0.0 | sunOf(false) }, true, false)) :: Nil }

    // 太陽の影: 板の影が床に落ちる（左）。右は板なし（影なし）。
    def sunShadow3d(): Scene =
        { name = "sunShadow3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, sunScene(sunOf(true), true, false)) ::
            Render.scene3d({ x = 160.0, y = 0.0 }, sunScene(sunOf(true), false, false)) :: Nil }

    // 太陽の影とスポットの影が 1 つの場面に並ぶ（地図が 2 枚）: 左は板あり・右は板なし。
    def sunSpotShadow3d(): Scene =
        { name = "sunSpotShadow3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, sunScene(sunOf(true), true, true)) ::
            Render.scene3d({ x = 160.0, y = 0.0 }, sunScene(sunOf(true), false, true)) :: Nil }

    // ビルボードの太陽の影（BillboardShadowYard）: 左は影の欄なし（今までの絵）・右は影の欄つき（日なたの人が地面へ人の形の影を落とし、屋根の影の中の人が暗くなる）。
    def billboardShadowOf(side: BillboardShadowYard.SunSide, name: String): Scene =
        let half = { x = designW() * 0.5, y = designH() };
        { name = name, via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = BillboardShadowYard.charPass() :: Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, BillboardShadowYard.scene(side, half, false)) ::
            Render.scene3d({ x = half#x, y = 0.0 }, BillboardShadowYard.scene(side, half, true)) :: Nil }

    // 太陽と PBR の球: 鏡面ハイライトが太陽の向きに出て、球どうしが影を落とす。
    def sunPbr3d(): Scene =
        let sky = Scene3d.gradientSky(c8(70, 110, 200), c8(220, 200, 170), c8(60, 50, 40)) |> Scene3d.withSkyCurve(0.8);
        let lit = pbrLit(pbrSphereGrid(), Nil);
        let sun = { intensity = 1.4, shadow = Some({ mapSize = 512, pcfRadius = 1, distance = 40.0, casterReach = 20.0 | Scene3d.directionalShadow() })
                    | Scene3d.directionalLight(Vec3.v3(-0.5, -0.6, 0.7)) };
        let scene = { sky = Some(sky), pointLights = Nil, spotLights = Nil, directionalLight = Some(sun),
                      environment = { background = None, ambient = c8(60, 60, 70) | lit#environment } | lit };
        { name = "sunPbr3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── 点光源の影と Physical の光。B 段階 ──
    // 床の上に点光源を 2 本置き、間に柱と浮いた板を立てる。左は影つき（柱と板の影が 2 本の光から放射状に床へ伸びる。atlas の塊が 2 つ —
    // 灯りと塊を取り違えると片方の影の向きが逆になる）・右は Physical の光（逆二乗 × 窓・拡散の 1/π。intensity は 4π 倍。床の光の溜まりの形が違う）。

    def lampOf(x: Float64): Scene3d.PointLight =
        { position = Vec3.v3(x, 1.5, 10.0), color = c8(255, 220, 180), intensity = 1.2, range = 14.0 }

    /// 箱 1 つ（上と 4 方の側の 5 面。外を向く）。
    def boxOf(lo: Vec3.Vec3, hi: Vec3.Vec3, color: Color): List[Mesh3d.Polygon] =
        let v = Vec3.v3;
        let quadOf = (a: Vec3.Vec3, b: Vec3.Vec3, c: Vec3.Vec3, d: Vec3.Vec3) -> { points = a :: b :: c :: d :: Nil, color = color };
        quadOf(v(lo#x, hi#y, lo#z), v(lo#x, hi#y, hi#z), v(hi#x, hi#y, hi#z), v(hi#x, hi#y, lo#z)) ::
        quadOf(v(hi#x, lo#y, hi#z), v(hi#x, hi#y, hi#z), v(lo#x, hi#y, hi#z), v(lo#x, lo#y, hi#z)) ::
        quadOf(v(lo#x, lo#y, lo#z), v(lo#x, hi#y, lo#z), v(hi#x, hi#y, lo#z), v(hi#x, lo#y, lo#z)) ::
        quadOf(v(hi#x, lo#y, lo#z), v(hi#x, hi#y, lo#z), v(hi#x, hi#y, hi#z), v(hi#x, lo#y, hi#z)) ::
        quadOf(v(lo#x, lo#y, hi#z), v(lo#x, hi#y, hi#z), v(lo#x, hi#y, lo#z), v(lo#x, lo#y, lo#z)) :: Nil

    def lampScene(): Scene3d.Scene3dCmd =
        { pointLights = lampOf(-3.0) :: lampOf(3.0) :: Nil, spotLights = Nil,
          instances = shape(upQuad(-8.0, 8.0, 2.0, 18.0, -2.0, c8(200, 200, 200)) :: Nil) ::
                      shape(boxOf(Vec3.v3(-0.4, -2.0, 9.6), Vec3.v3(0.4, 1.0, 10.4), c8(120, 120, 140))) ::
                      shape(upQuad(-1.2, 1.2, 6.5, 7.5, -0.5, c8(200, 80, 60)) :: Nil) :: Nil | shadowScene(false) }

    def pointShadowPhysical3d(): Scene =
        let shadowed = { pointShadows = Some({ maxShadowedLights = 2, mapSize = 256, bias = 0.03 | Scene3d.pointShadowMap() }) | lampScene() };
        let physical = { lightUnits = Scene3d.LightUnits.Physical, pointLights = lampScene()#pointLights |> List.map(l -> { intensity = l#intensity * 12.566370614359172 | l }) | lampScene() };
        { name = "pointShadowPhysical3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, shadowed) ::
            Render.scene3d({ x = 160.0, y = 0.0 }, physical) :: Nil }

    // ── 影を落とさない置いた物（Scene3d.withInstanceCastShadows）。B 段階 ──
    // 床の上の箱の中に影つきの点光源を置く。左は箱が影を落とす（箱の外の床は暗い）・右は箱だけ影を落とさない（箱の外の床も照らされる）。

    def castShadowsBoxScene(quiet: Bool): Scene3d.Scene3dCmd =
        let lamp = { position = Vec3.v3(0.0, 1.0, 10.0), color = c8(255, 220, 180), intensity = 1.4, range = 14.0 };
        let box = shape(boxOf(Vec3.v3(-1.5, -2.0, 8.5), Vec3.v3(1.5, 2.5, 11.5), c8(120, 120, 140)))
            |> (if (quiet) Scene3d.withInstanceCastShadows(false) else x -> x);
        let floor = shape(upQuad(-8.0, 8.0, 2.0, 18.0, -2.0, c8(200, 200, 200)) :: Nil);
        { pointShadows = Some({ maxShadowedLights = 1, mapSize = 256, bias = 0.03 | Scene3d.pointShadowMap() }), pointLights = lamp :: Nil, spotLights = Nil, instances = floor :: box :: Nil | shadowScene(false) }

    def castShadowsOff3d(): Scene =
        { name = "castShadowsOff3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, castShadowsBoxScene(false)) ::
            Render.scene3d({ x = 160.0, y = 0.0 }, castShadowsBoxScene(true)) :: Nil }

    // ── scene 20: ジョイントで曲げた板（Scene3d.withPose → GL は骨つきの版のプログラム・CPU は SoftRaster3d のスキニング）。B 段階 ──
    // 縦に長い板 2 枚を、根のジョイント（下の端）と上のジョイント（真ん中）で曲げる。左は頂点の色・右は材質（縞）で、
    // 上のジョイントを左は反時計回り・右は時計回りに回す。影を落とすスポットを目の上に置き、曲がった影を奥の板に落とす。
    // 曲げずに描くと板はまっすぐ立ち、影もまっすぐになる。

    /// 板の行の高さ（形の座標の y）。真ん中の行だけ 2 つのジョイントに半分ずつ掛かる。
    def skinRows(): List[Float64] = -3.0 :: -1.5 :: 0.0 :: 1.5 :: 3.0 :: Nil

    def skinWeightOfRow(y: Float64): (Float64, Float64) =
        if (y < -0.5) (1.0, 0.0) else if (y > 0.5) (0.0, 1.0) else (0.5, 0.5)

    /// 幅 2.4・高さ 6 の、目の側（−Z）を向く板（z = 10）。行ごとに左右 2 頂点・色は下の橙から上の水色へ。
    def skinPlate(): Mesh3d.Mesh3d =
        let rows = skinRows();
        let count = List.length(rows);
        let positions = rows |> List.flatMap(y -> -1.2 :: y :: 10.0 :: 1.2 :: y :: 10.0 :: Nil) |> List.toVector;
        let normals = rows |> List.flatMap(_ -> 0.0 :: 0.0 :: -1.0 :: 0.0 :: 0.0 :: -1.0 :: Nil) |> List.toVector;
        let colors = rows |> List.mapWithIndex((i, _) -> {
            let t = Int32.toFloat64(i) / Int32.toFloat64(count - 1);
            let c = (0.86 - 0.7 * t) :: (0.47 + 0.24 * t) :: (0.16 + 0.62 * t) :: Nil;
            List.append(c, c)
        }) |> List.flatten |> List.toVector;
        let indices = List.range(0, count - 1)
            |> List.flatMap(r -> { let a = 2 * r; a :: a + 2 :: a + 3 :: a :: a + 3 :: a + 1 :: Nil })
            |> List.toVector;
        let joints = rows |> List.flatMap(_ -> 0 :: 1 :: 0 :: 0 :: 0 :: 1 :: 0 :: 0 :: Nil) |> List.toVector;
        let weights = rows |> List.flatMap(y -> {
            let (w0, w1) = skinWeightOfRow(y);
            w0 :: w1 :: 0.0 :: 0.0 :: w0 :: w1 :: 0.0 :: 0.0 :: Nil
        }) |> List.toVector;
        match Mesh3d.fromArrays({ positions = positions, normals = normals, colors = colors, indices = indices,
                                  skin = Some({ joints = joints, weights = weights }) }) {
            case Ok(mesh) => mesh
            case Err(e)   => bug!(e)
        }

    /// 根（板の下の端）と、その 3 上のジョイント（板の真ん中）。逆バインド行列はレストポーズから求めさせる。
    def skinPlateSkin(): Skin3d.Skin3d =
        let still = { x = 0.0, y = 0.0, z = 0.0, w = 1.0 };
        let one = Vec3.v3(1.0, 1.0, 1.0);
        match Skin3d.make({ names = Vector#{"root", "upper"}, parents = Vector#{-1, 0},
                            rest = Vector#{ { translation = Vec3.v3(0.0, -3.0, 10.0), rotation = still, scale = one },
                                            { translation = Vec3.v3(0.0, 3.0, 0.0), rotation = still, scale = one } },
                            inverseBinds = None, rootTransform = Mat4.identity() }) {
            case Ok(skin) => skin
            case Err(e)   => bug!(e)
        }

    /// 上のジョイントだけを z 軸まわりに angle（ラジアン）回した Pose（bend の途中）。
    def skinBendPose(angle: Float64): Pose3d.Pose3d =
        let skin = skinPlateSkin();
        let half = angle / 2.0;
        let bent = Skin3d.restPose(skin) |> Vector.mapWithIndex((i, rest) ->
            if (i == 1) { rotation = { x = 0.0, y = 0.0, z = Num.sin(half), w = Num.cos(half) } | rest } else rest);
        Pose3d.compute(skin, bent)

    def skinBendSpot(): Scene3d.SpotLight =
        { position = Vec3.v3(0.0, 3.0, 0.0), target = Vec3.v3(0.0, 0.0, 20.0), fovY = 1.2, innerFovY = None, color = c8(255, 255, 255),
          intensity = 1.0, range = 40.0, shadow = Some({ mapSize = 512, bias = 0.0015, pcfRadius = 1, strength = 0.8 }) }

    def skinBend(): Scene =
        let back = shape(facingQuad(-8.0, 8.0, -6.0, 6.0, 20.0, c8(200, 200, 200)) :: Nil);
        let left = Scene3d.meshInstance(skinPlate(), Mat4.translate(Vec3.v3(-2.5, 0.0, 0.0))) |> Scene3d.withPose(skinBendPose(0.7));
        let right = Scene3d.meshInstance(skinPlate(), Mat4.translate(Vec3.v3(2.5, 0.0, 0.0)))
            |> Scene3d.withMaterial(stripeMaterial()) |> Scene3d.withPose(skinBendPose(-0.7));
        let scene = { instances = back :: left :: right :: Nil, spotLights = skinBendSpot() :: Nil, zIndex = 1,
                      environment = { ambient = c8(90, 90, 90), hemisphere = 0.0, toonSteps = 0, fog = None, background = Some(c8(10, 10, 30)) }
                      | Scene3d.scene(flatCamera(), { x = 240.0, y = 140.0 }) };
        { name = "skinBend", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 21: 絵つきの材質（Scene3d.texturedMaterial → GL は uTexN と sampler・CPU は ShaderEval の 3D の Tex）。B 段階 ──
    // 左は箱投影の uv（Mesh3d.withBoxUvs。uv が −0.5..0.5 なので REPEAT で回り込む）の箱を NEAREST で、
    // 右は uv が −0.25..1.25 の板を Linear + Clamp で読む。絵は場面の textures（Texture3d）から。
    // 左上の象限が赤・対角が白なので、uv の上下・左右の取り違えと鏡写しは色の位置で分かる。

    /// 8 × 8 の絵。象限ごとに赤・黄・青・緑で、対角（x = y）が白。
    def parityTexture(): Texture3d.Texture3d =
        let argbOf = (c: Color) -> {
            let k = (x: Float64) -> Float64.round(x * 255.0) |> Float64.tryToInt32 |> Option.getWithDefault(0);
            Int32.bitwiseOr(Int32.bitwiseOr(Int32.leftShift(255, 24), Int32.leftShift(k(c#r), 16)),
                            Int32.bitwiseOr(Int32.leftShift(k(c#g), 8), k(c#b)))
        };
        let texel = (x: Int32, y: Int32) ->
            if (x == y) c8(255, 255, 255)
            else if (y < 4) (if (x < 4) c8(220, 40, 40) else c8(240, 220, 60))
            else if (x < 4) c8(40, 80, 220) else c8(60, 200, 90);
        let pixels = Vector.range(0, 64) |> Vector.map(k -> argbOf(texel(Int32.remainder(k, 8), k / 8)));
        match Texture3d.fromArgb(8, 8, pixels) {
            case Ok(t)  => t
            case Err(e) => bug!(e)
        }

    /// 1 辺 2 の箱（6 面とも外から見て時計回り）。
    def boxMesh(): Mesh3d.Mesh3d =
        let p = (x: Float64, y: Float64, z: Float64) -> Vec3.v3(x, y, z);
        let face = (pts: List[Vec3.Vec3]) -> { points = pts, color = c8(255, 255, 255) };
        Mesh3d.fromPolygons(
            face(p(1.0, -1.0, -1.0) :: p(1.0, 1.0, -1.0) :: p(1.0, 1.0, 1.0) :: p(1.0, -1.0, 1.0) :: Nil) ::
            face(p(-1.0, -1.0, 1.0) :: p(-1.0, 1.0, 1.0) :: p(-1.0, 1.0, -1.0) :: p(-1.0, -1.0, -1.0) :: Nil) ::
            face(p(-1.0, 1.0, -1.0) :: p(-1.0, 1.0, 1.0) :: p(1.0, 1.0, 1.0) :: p(1.0, 1.0, -1.0) :: Nil) ::
            face(p(-1.0, -1.0, 1.0) :: p(-1.0, -1.0, -1.0) :: p(1.0, -1.0, -1.0) :: p(1.0, -1.0, 1.0) :: Nil) ::
            face(p(1.0, -1.0, 1.0) :: p(1.0, 1.0, 1.0) :: p(-1.0, 1.0, 1.0) :: p(-1.0, -1.0, 1.0) :: Nil) ::
            face(p(-1.0, -1.0, -1.0) :: p(-1.0, 1.0, -1.0) :: p(1.0, 1.0, -1.0) :: p(1.0, -1.0, -1.0) :: Nil) ::
            Nil)

    def texturedBox(): Scene =
        let tex = parityTexture();
        let world = Mat4.mul(Mat4.translate(Vec3.v3(-2.3, 0.0, 10.0)), Mat4.mul(Mat4.rotateX(0.45), Mat4.rotateY(0.6)));
        let box = Scene3d.meshInstance(Mesh3d.withBoxUvs(0.5, boxMesh()), world)
            |> Scene3d.withMaterial(Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Nearest));
        let plate = Scene3d.meshInstance(texturedQuad(0.8, 4.6, -2.4, 2.4, 10.0, -0.25, 1.25), Mat4.identity())
            |> Scene3d.withMaterial(Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Linear) |> Scene3d.withWrap(Scene3d.Wrap.Clamp));
        let scene = { textures = tex :: Nil, environment = { hemisphere = 0.3, ambient = c8(180, 180, 180) | flatScene({ x = 240.0, y = 140.0 }, 1, Nil, Nil)#environment }
                      | flatScene({ x = 240.0, y = 140.0 }, 1, box :: plate :: Nil, Nil) };
        { name = "texturedBox", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 22: 法線マップ（Scene3d.withNormalMap → GL は unit 6 と frag の傾け・CPU は SoftRaster3d の同じ式）。B 段階 ──
    // 半球の出っ張りを並べた法線マップを、uv 0..2（REPEAT で 2 × 2 個）の板に貼り、左から点光源を当てる。
    // 出っ張りは灯りの側（左）が明るく、反対の側（右）が暗い。向きを取り違えると明暗が逆になる。

    /// 32 × 32 の、真ん中に半径 0.8 の半球の出っ張りがある法線マップ（タンジェント空間・緑が絵の上）。
    def bumpTexture(): Texture3d.Texture3d =
        let channel = (x: Float64) -> Float64.round((x * 0.5 + 0.5) * 255.0) |> Float64.tryToInt32 |> Option.getWithDefault(0);
        let texel = (k: Int32) -> {
            let fx = (Int32.toFloat64(Int32.remainder(k, 32)) + 0.5) / 32.0 * 2.0 - 1.0;
            let fy = 0.0 - ((Int32.toFloat64(k / 32) + 0.5) / 32.0 * 2.0 - 1.0);
            let (px, py) = (fx / 0.8, fy / 0.8);
            let inside = px * px + py * py < 1.0;
            let (nx, ny, nz) = if (inside) (px, py, Num.sqrt(1.0 - px * px - py * py)) else (0.0, 0.0, 1.0);
            Int32.bitwiseOr(Int32.bitwiseOr(Int32.leftShift(255, 24), Int32.leftShift(channel(nx), 16)),
                            Int32.bitwiseOr(Int32.leftShift(channel(ny), 8), channel(nz)))
        };
        match Texture3d.fromArgb(32, 32, Vector.range(0, 1024) |> Vector.map(texel)) {
            case Ok(t)  => t
            case Err(e) => bug!(e)
        }

    def bumpMaterial(texture: Texture3d.Texture3d): Scene3d.Material3d =
        Scene3d.material({ name = "parity_bump3d", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(c8(220, 220, 220)), alpha = ShaderDoc.Field.Const(1.0) }) })
            |> Scene3d.withNormalMap({ texture = Texture3d.name(texture), strength = 1.0 })

    def normalBump(): Scene =
        let tex = bumpTexture();
        let plate = Scene3d.meshInstance(texturedQuad(-4.0, 4.0, -3.0, 3.0, 10.0, 0.0, 2.0), Mat4.identity())
            |> Scene3d.withMaterial(bumpMaterial(tex));
        let light = { position = Vec3.v3(-7.0, 1.0, 8.0), color = c8(255, 255, 255), intensity = 1.2, range = 20.0 };
        let base = flatScene({ x = 240.0, y = 140.0 }, 1, plate :: Nil, Nil);
        let scene = { textures = tex :: Nil, pointLights = light :: Nil, environment = { ambient = c8(40, 40, 40) | base#environment } | base };
        { name = "normalBump", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 23: 骨で曲げた板の法線マップ（skinBend の板に uv と法線マップ）。B 段階 ──
    // タンジェントがジョイントの回転で曲がらないと、曲げた上半分の出っ張りの明暗の向きがずれる。

    /// skinPlate に uv を付けた物（左の辺が u = 0・右の辺が u = 1・上の端が v = 0 で、下へ 2.5 まで）。
    def skinPlateWithUvs(): Mesh3d.Mesh3d =
        let uvs = skinRows() |> List.flatMap(y -> { let v = (3.0 - y) / 6.0 * 2.5; 0.0 :: v :: 1.0 :: v :: Nil }) |> List.toVector;
        match Mesh3d.withUvs(uvs, skinPlate()) {
            case Ok(mesh) => mesh
            case Err(e)   => bug!(e)
        }

    def skinNormal(): Scene =
        let tex = bumpTexture();
        let back = shape(facingQuad(-8.0, 8.0, -6.0, 6.0, 20.0, c8(200, 200, 200)) :: Nil);
        let left = Scene3d.meshInstance(skinPlateWithUvs(), Mat4.translate(Vec3.v3(-2.5, 0.0, 0.0)))
            |> Scene3d.withMaterial(bumpMaterial(tex)) |> Scene3d.withPose(skinBendPose(0.7));
        let right = Scene3d.meshInstance(skinPlateWithUvs(), Mat4.translate(Vec3.v3(2.5, 0.0, 0.0)))
            |> Scene3d.withMaterial(stripeMaterial() |> Scene3d.withNormalMap({ texture = Texture3d.name(tex), strength = 1.0 }))
            |> Scene3d.withPose(skinBendPose(-0.7));
        let light = { position = Vec3.v3(-6.0, 2.0, 6.0), color = c8(255, 255, 255), intensity = 1.0, range = 20.0 };
        let scene = { instances = back :: left :: right :: Nil, spotLights = skinBendSpot() :: Nil, pointLights = light :: Nil,
                      textures = tex :: Nil, zIndex = 1,
                      environment = { ambient = c8(60, 60, 60), hemisphere = 0.0, toonSteps = 0, fog = None, background = Some(c8(10, 10, 30)) }
                      | Scene3d.scene(flatCamera(), { x = 240.0, y = 140.0 }) };
        { name = "skinNormal", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 24〜26: 段つきの絵（mipmap。GL は sg_texMip と段つきの sampler・CPU は ShaderEval.evalMaterial3dMip）。B 段階 ──
    // 遠くまで伸びる床に、1 テクセルごとの濃淡の市松を貼る。段が効けば遠くは中間の灰に落ち着き、効かなければ市松がざらつく。
    // 素の uv（mipFloor）・Scaled で uv を何倍にもした座標（mipFloorScaled）・shared に書いた atWorld の world の座標（mipFloorWorld）の 3 通りで、
    // GL の dFdx と CPU の隣の画素の評価が同じ段を選ぶかを見る。

    /// 32 × 32 の、1 テクセルごとの明るい灰（170）と暗い灰（90）の市松。
    // WhyNot: 白黒の市松にしない — GPU は lod の小数と混ぜる重みを 8 bit ほどに丸めるので、段の境目の帯の画素が ±2 ずつ食い違い、
    //   段を 1 つ取り違えた時の差（灰の差の半分 ≈ ±40）との見分けが px の数でつかなくなる。濃淡を半分にすると丸めの差は ±1 以下に沈む。
    def checkerTexture(): Texture3d.Texture3d =
        let light = Int32.bitwiseOr(Int32.leftShift(255, 24), 170 * 65793);
        let dark = Int32.bitwiseOr(Int32.leftShift(255, 24), 90 * 65793);
        let pixels = Vector.range(0, 1024) |> Vector.map(k -> if (Int32.remainder(Int32.remainder(k, 32) + k / 32, 2) == 0) light else dark);
        match Texture3d.fromArgb(32, 32, pixels) {
            case Ok(t)  => t
            case Err(e) => bug!(e)
        }

    /// 目の少し下（y = −1.5）を奥へ伸びる床（x −8..8・z 1.5..60）。uvRepeat = Some(n) なら uv を x 方向に n・z 方向に n × 4 まで振る。
    def floorMesh(uvRepeat: Option[Float64]): Mesh3d.Mesh3d =
        let points = Vec3.v3(-8.0, -1.5, 1.5) :: Vec3.v3(-8.0, -1.5, 60.0) :: Vec3.v3(8.0, -1.5, 60.0) :: Vec3.v3(8.0, -1.5, 1.5) :: Nil;
        match uvRepeat {
            case None => Mesh3d.fromPolygons({ points = points, color = c8(255, 255, 255) } :: Nil)
            case Some(n) =>
                let uvs = { x = 0.0, y = n * 4.0 } :: { x = 0.0, y = 0.0 } :: { x = n, y = 0.0 } :: { x = n, y = n * 4.0 } :: Nil;
                match Mesh3d.fromTexturedPolygons({ points = points, uvs = uvs, color = c8(255, 255, 255) } :: Nil) {
                    case Ok(mesh) => mesh
                    case Err(e)   => bug!(e)
                }
        }

    def floorScene(name: String, mesh: Mesh3d.Mesh3d, material: Scene3d.Material3d, tex: Texture3d.Texture3d): Scene =
        { name = name, via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, floorScene3d(mesh, material, tex)) :: Nil }

    /// 奥へ伸びる床 1 枚の 3D の場面（floorScene の中身）。
    def floorScene3d(mesh: Mesh3d.Mesh3d, material: Scene3d.Material3d, tex: Texture3d.Texture3d): Scene3d.Scene3dCmd =
        let camera = { eye = Vec3.zero(), yaw = 0.0, pitch = 0.2, fovY = 1.0, near = 1.0, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        let floor = Scene3d.meshInstance(mesh, Mat4.identity()) |> Scene3d.withMaterial(material);
        { instances = floor :: Nil, textures = tex :: Nil, zIndex = 1,
          environment = { ambient = c8(255, 255, 255), hemisphere = 0.0, toonSteps = 0, fog = None, background = Some(c8(10, 10, 30)) }
          | Scene3d.scene(camera, { x = 240.0, y = 140.0 }) }

    /// 絵の r・g・b を f で包んで読む材質（f = 読む座標を変える場）。
    def checkerMaterial(name: String, wrapRead: ShaderDoc.Field -> ShaderDoc.Field, tex: Texture3d.Texture3d): Scene3d.Material3d =
        let read = (c: ShaderDoc.TexChan) -> wrapRead(ShaderDoc.Field.Tex({ name = Texture3d.name(tex), chan = c }));
        Scene3d.material({ name = name, cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = read(ShaderDoc.TexChan.R), g = read(ShaderDoc.TexChan.G),
                                                                                    b = read(ShaderDoc.TexChan.B) }),
                                                      alpha = ShaderDoc.Field.Const(1.0) }) })

    def mipFloor(): Scene =
        let tex = checkerTexture();
        floorScene("mipFloor", floorMesh(Some(4.0)), Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Nearest), tex)

    def mipFloorScaled(): Scene =
        let tex = checkerTexture();
        let scaled = (f: ShaderDoc.Field) -> ShaderDoc.Field.Scaled({ factor = 4.0, scroll = { x = 0.0, y = 0.0 }, of = f });
        floorScene("mipFloorScaled", floorMesh(Some(1.0)), checkerMaterial("parity_mipScaled", scaled, tex), tex)

    def mipFloorWorld(): Scene =
        let tex = checkerTexture();
        let lit = ShaderDoc.atWorld((ShaderDoc.Axis3.X, ShaderDoc.Axis3.Z),
            ShaderDoc.Field.Scaled({ factor = 0.25, scroll = { x = 0.0, y = 0.0 }, of = ShaderDoc.Field.Tex({ name = Texture3d.name(tex), chan = ShaderDoc.TexChan.R }) }));
        let material = Scene3d.material({ name = "parity_mipWorld", cycleRate = 0.0, bindings = ("lit", lit) :: Nil,
                                          out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = ShaderDoc.Field.Ref("lit"), g = ShaderDoc.Field.Ref("lit"),
                                                                                                   b = ShaderDoc.Field.Ref("lit") }),
                                                                     alpha = ShaderDoc.Field.Const(1.0) }) });
        floorScene("mipFloorWorld", floorMesh(None), material, tex)

    // ── PS1 風の描き方（Scene3d.PsxLook）。B 段階 ──
    // psxFloor3d: 奥へ伸びる象限の絵（parityTexture）の床に全部の手（15 ビットの色・PS1 の表のディザ・1 画素の頂点の丸め・完全なアフィン）。床は 2 枚の三角形で、
    //   アフィンの uv は三角形の対角線で折れる（遠近の補正が無い）。アフィンを取り違えると床の模様が丸ごと別の形になる。
    // psxBox3d: Design の解像度（FBO の画素がディザの格子）で、絵つきの箱を staticGroup に入れ（持ち越した行にも頂点の丸めが掛かる）、
    //   アフィン 0.5・Bayer のディザ・2 画素の格子・市松のビルボード（角も丸める）。
    // psxSkin3d: 骨つきの板（Pose）に頂点の丸めと色の丸め。
    def psxFloor3d(): Scene =
        let tex = parityTexture();
        let scene = { psx = Scene3d.psxPreset() | floorScene3d(floorMesh(Some(1.0)), Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Nearest), tex) };
        { name = "psxFloor3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    def psxBox3d(): Scene =
        let tex = parityTexture();
        let world = Mat4.mul(Mat4.translate(Vec3.v3(-2.3, 0.0, 10.0)), Mat4.mul(Mat4.rotateX(0.45), Mat4.rotateY(0.6)));
        let box = Scene3d.meshInstance(Mesh3d.withBoxUvs(0.5, boxMesh()), world)
            |> Scene3d.withMaterial(Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Nearest));
        let plate = Scene3d.meshInstance(texturedQuad(0.8, 4.6, -2.4, 2.4, 10.0, -0.25, 1.25), Mat4.identity())
            |> Scene3d.withMaterial(Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Nearest));
        let board = Scene3d.billboard("atlas", { position = { x = 0.0, y = 0.0 }, size = { x = 16.0, y = 16.0 } },
                                      Vec3.v3(0.3, -2.6, 8.0), { x = 1.7, y = 1.7 }) |> Scene3d.unlit;
        let flat = flatScene({ x = 240.0, y = 140.0 }, 1, plate :: Nil, board :: Nil);
        let look = { affineTextureMapping = 0.5, dither = Scene3d.DitherPattern.Bayer4x4, vertexSnap = 2.0 | Scene3d.psxPreset() };
        let scene = { psx = look, textures = tex :: Nil, groups = Scene3d.staticGroup("psxBox", ("box", box) :: Nil) :: Nil, resolution = Scene3d.Resolution.Design,
                      environment = { hemisphere = 0.3, ambient = c8(180, 180, 180) | flat#environment } | flat };
        { name = "psxBox3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    def psxSkin3d(): Scene =
        let back = shape(facingQuad(-8.0, 8.0, -6.0, 6.0, 20.0, c8(200, 200, 200)) :: Nil);
        let left = Scene3d.meshInstance(skinPlate(), Mat4.translate(Vec3.v3(-2.5, 0.0, 0.0))) |> Scene3d.withPose(skinBendPose(0.7));
        let right = Scene3d.meshInstance(skinPlate(), Mat4.translate(Vec3.v3(2.5, 0.0, 0.0)))
            |> Scene3d.withMaterial(stripeMaterial()) |> Scene3d.withPose(skinBendPose(-0.7));
        let scene = { psx = { affineTextureMapping = 0.0 | Scene3d.psxPreset() }, instances = back :: left :: right :: Nil, spotLights = skinBendSpot() :: Nil, zIndex = 1,
                      environment = { ambient = c8(90, 90, 90), hemisphere = 0.0, toonSteps = 0, fog = None, background = Some(c8(10, 10, 30)) }
                      | Scene3d.scene(flatCamera(), { x = 240.0, y = 140.0 }) };
        { name = "psxSkin3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 27: Blender で書き出した絵つきの glb（Gltf.loadTexturedUsing → parts の材質と textures）。B 段階 ──
    // 板 A（4 × 4 の絵・左上が赤・NEAREST・法線マップ）と板 B（baseColorFactor の水色・材質なし）。glb の板の表は engine の +Z を向くので、
    // Y 軸まわりに半周させて目へ向ける。絵の左上の赤が画面の左上に来れば、uv の向きと X の反転がそろっている。

    /// assets の glb（engine/test/data と同じ物）を絵つきで読む。
    // WhyNot: Scenes.all を IO にしない — 場面の宣言は GL と SoftRaster と名前の付け替えの 3 か所から何度も引く純粋な列で、
    //   1 枚の資材を読むために全部の呼び手の効果を広げることになる。読むのは小さな glb 1 つで、何度読んでも同じ物になる。
    def texturedModel(path: String): Model3d.Model3d =
        let loaded = unsafe IO { run Fs.FileRead.readBytes(path) |> Result.mapErr(e -> "${path}: 読めない（${e}）") |> Result.flatMap(Gltf.decodeWith(HeadlessLoad.stbDecoder(), Gltf.defaultLoadOptions(), None)) with Fs.FileRead.runWithIO };
        match loaded {
            case Ok(m)  => m
            case Err(e) => bug!(e)
        }

    /// texturedModel の、metallic・roughness も読む（pbr = true）版。
    def texturedPbrModel(path: String): Model3d.Model3d =
        let loaded = unsafe IO { run Fs.FileRead.readBytes(path) |> Result.mapErr(e -> "${path}: 読めない（${e}）") |> Result.flatMap(Gltf.decodeWith(HeadlessLoad.stbDecoder(), { pbr = true | Gltf.defaultLoadOptions() }, None)) with Fs.FileRead.runWithIO };
        match loaded {
            case Ok(m)  => m
            case Err(e) => bug!(e)
        }

    /// model の parts を world で置き、材質のある part に材質を付ける。
    def placedParts(model: Model3d.Model3d, world: Mat4.Mat4): List[Scene3d.Instance3d] =
        model#parts |> List.map(part -> {
            let placed = Scene3d.meshInstance(part#mesh, world);
            match part#material {
                case Some(m) => Scene3d.withMaterial(m, placed)
                case None    => placed
            }
        })

    def gltfTextured(): Scene =
        let model = texturedModel("assets/textured_two_materials.glb");
        let world = Mat4.mul(Mat4.translate(Vec3.v3(0.0, -0.5, 4.0)), Mat4.rotateY(Num.pi()));
        let instances = placedParts(model, world);
        let light = { position = Vec3.v3(0.0, 2.0, 1.0), color = c8(255, 255, 255), intensity = 0.6, range = 10.0 };
        let base = flatScene({ x = 240.0, y = 140.0 }, 1, instances, Nil);
        let scene = { textures = model#textures, pointLights = light :: Nil,
                      environment = { ambient = c8(170, 170, 170) | base#environment } | base };
        { name = "gltfTextured", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // glb の metallic・roughness（loadTexturedPbrUsing）: gltfTextured と同じ glb・同じ光を、metallic 0・roughness 0.5 の材質（板 B は頂点の色の土台）で。
    // 白いハイライトと空の映り込みが、gltfTextured より足される。
    def gltfPbr3d(): Scene =
        let model = texturedPbrModel("assets/textured_two_materials.glb");
        let world = Mat4.mul(Mat4.translate(Vec3.v3(0.0, -0.5, 4.0)), Mat4.rotateY(Num.pi()));
        let light = { position = Vec3.v3(0.0, 2.0, 1.0), color = c8(255, 255, 255), intensity = 0.6, range = 10.0 };
        let base = flatScene({ x = 240.0, y = 140.0 }, 1, placedParts(model, world), Nil);
        let scene = { textures = model#textures, pointLights = light :: Nil,
                      environment = { ambient = c8(170, 170, 170) | base#environment } | base };
        { name = "gltfPbr3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 28: 描き先の画素を基準にした Pass（RenderTarget.windowDescriptor）の中に 3D の場面を描き、後処理の面で画面に出す。B 段階 ──
    // GL は Target.pixelScale・CPU は RenderConfig#scale で寸法を決める（この harness はどちらも 1 なので design と同じ寸法）。
    // 基準の欄が描き出しの側（Render.passSpecsOf → HeadlessRender）と実機の側（renderPasses）の両方に届くかを、同じ絵で見る。
    def windowPass3d(): Scene =
        let red = shape(facingQuad(-3.0, 1.0, -2.0, 2.0, 10.0, c8(220, 30, 30)) :: Nil);
        let blue = shape(facingQuad(-8.0, 8.0, -6.0, 6.0, 20.0, c8(30, 60, 220)) :: Nil);
        let p: Render.Pass = { name = "w3d", clear = RenderTarget.LoadOp.Clear(c8(0, 0, 0)), items =
            Render.scene3d({ x = 40.0, y = 20.0 }, flatScene({ x = 240.0, y = 140.0 }, 1, red :: blue :: Nil, Nil)) :: Nil };
        { name = "windowPass3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map#{ "w3d" => RenderTarget.windowDescriptor() },
          exact = false, passes = p :: Nil, items =
            Render.shaderFill(passthroughSpec("w3d"), { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } }, 0.0, 1) :: Nil }

    // ── scene 29: Rgba16Float の Pass（RenderTarget.withHdr）。A 段階 ──
    // Pass に Add の箱を重ね（180/255 × 2 ≈ 1.41・200/255 × 3 ≈ 2.35）、1 を超える色の面（1.5, 2.0, 0.25）を置き、本編の面が
    // 0.5 倍して読む。Rgba8Unorm なら 1 に切られて 128 になる所が 180・255 などになる（切っていないことを絵で示す）。
    // 値は half の丸めと 8bit の丸めがどちらの経路でも同じ側に落ちる数（×255 が .5 から離れる）にしてある。
    /// HDR の Pass に描く 2D の絵（PostScenes の後がけの場面も読む）。
    pub def hdrWorld(): List[Render.PlacedItem] = hdrPassItems()

    /// PS1 風の箱の場面（psxBox3d）の描き物（PostScenes の CRT のにじみの場面が読む）。
    pub def psxWorld(): List[Render.PlacedItem] = psxBox3d()#items

    /// 床・奥の壁・左の壁と、床に置いた箱 3 つ（1 つは部屋の隅）の部屋（240 × 140・PostScenes の SSAO の場面が読む）。
    /// 環境の光が強く、太陽は影を落とさない（SSAO が暗くする所 = 箱の足元・壁と床の境・部屋の隅が、ほかの暗さと混ざらない）。
    pub def roomWorld(): List[Render.PlacedItem] = Render.scene3d({ x = 40.0, y = 20.0 }, roomScene()) :: Nil

    /// roomWorld の奥の壁に窓の穴（x -1.5〜1.5・y 0.5〜2.5）を開け、グラデーションの空を足した部屋（窓から空が見える・SSAO と高さの霧の場面が読む）。
    /// withSky = false は空を足さず、窓から environment の background（暗い青）が見える版。
    pub def roomWindowWorld(withSky: Bool): List[Render.PlacedItem] = Render.scene3d({ x = 40.0, y = 20.0 }, roomWindowScene(withSky)) :: Nil

    def roomWindowScene(withSky: Bool): Scene3d.Scene3dCmd =
        let room = roomScene();
        let v = Vec3.v3;
        let wall = c8(190, 200, 210);
        let frame = shape(boxOf(v(-6.0, -2.0, 16.0), v(-1.5, 4.0, 16.5), wall) ::: boxOf(v(1.5, -2.0, 16.0), v(6.0, 4.0, 16.5), wall)
                          ::: boxOf(v(-1.5, -2.0, 16.0), v(1.5, 0.5, 16.5), wall) ::: boxOf(v(-1.5, 2.5, 16.0), v(1.5, 4.0, 16.5), wall));
        let floor = shape(upQuad(-6.0, 6.0, 4.0, 16.5, -2.0, c8(200, 196, 188)) :: Nil);
        let leftWall = shape(boxOf(v(-6.5, -2.0, 4.0), v(-6.0, 4.0, 16.5), c8(210, 200, 190)));
        let boxes = shape(boxOf(v(-2.0, -2.0, 9.0), v(0.0, -0.6, 11.0), c8(180, 90, 70)) ::: boxOf(v(1.5, -2.0, 11.5), v(3.5, 1.0, 13.5), c8(80, 130, 180))
                          ::: boxOf(v(-5.9, -2.0, 14.0), v(-4.0, 0.0, 15.9), c8(120, 170, 90)));
        let sky = Scene3d.gradientSky(c8(40, 70, 150), c8(230, 190, 150), c8(60, 40, 30));
        { instances = floor :: frame :: leftWall :: boxes :: Nil, sky = if (withSky) Some(sky) else None | room }

    /// roomWorld の場面（デカールの場面が的の列を足して描く）。
    pub def roomScene(): Scene3d.Scene3dCmd =
        let camera = { eye = Vec3.v3(0.5, 3.0, 0.0), yaw = 0.15, pitch = 0.32, fovY = 1.0, near = 1.0, far = 60.0, lensShift = Vec2.zero(), roll = 0.0 };
        let v = Vec3.v3;
        let floor = shape(upQuad(-6.0, 6.0, 4.0, 16.5, -2.0, c8(200, 196, 188)) :: Nil);
        let walls = shape(boxOf(v(-6.0, -2.0, 16.0), v(6.0, 4.0, 16.5), c8(190, 200, 210)) ::: boxOf(v(-6.5, -2.0, 4.0), v(-6.0, 4.0, 16.5), c8(210, 200, 190)));
        let boxes = shape(boxOf(v(-2.0, -2.0, 9.0), v(0.0, -0.6, 11.0), c8(180, 90, 70)) ::: boxOf(v(1.5, -2.0, 11.5), v(3.5, 1.0, 13.5), c8(80, 130, 180))
                          ::: boxOf(v(-5.9, -2.0, 14.0), v(-4.0, 0.0, 15.9), c8(120, 170, 90)));
        let sun = { intensity = 0.6 | Scene3d.directionalLight(Vec3.v3(0.4, -0.8, 0.45)) };
        { instances = floor :: walls :: boxes :: Nil, directionalLight = Some(sun), zIndex = 1,
          environment = { ambient = c8(170, 170, 175), hemisphere = 0.25, toonSteps = 0, fog = None, background = Some(c8(10, 10, 30)) }
          | Scene3d.scene(camera, { x = 240.0, y = 140.0 }) }

    /// 太陽で照らした床と板の 3D の場面を画面いっぱいに 1 つ（PostScenes の奥行きのぼかしの場面が読む）。
    pub def sunWorld(): List[Render.PlacedItem] =
        Render.scene3d({ x = 0.0, y = 0.0 }, { size = { x = designW(), y = designH() } | sunScene(sunOf(false), true, false) }) :: Nil

    def hdrPassItems(): List[Render.PlacedItem] =
        let add = (x, y, w, h, c) -> at(x, y, RawDraw.box({ x = w, y = h }, c, 1) |> Render.blended(DrawCmd.BlendMode.Add));
        let bright: ShaderDoc.Spec = { name = "parity_bright", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 1.5, g = 2.0, b = 0.25 }), alpha = ShaderDoc.Field.Const(1.0) }) };
        add(20.0, 20.0, 120.0, 60.0, c8(180, 90, 30)) ::
        add(20.0, 20.0, 120.0, 60.0, c8(180, 90, 30)) ::
        add(80.0, 50.0, 100.0, 80.0, c8(200, 200, 200)) ::
        add(80.0, 50.0, 100.0, 80.0, c8(200, 200, 200)) ::
        add(80.0, 50.0, 100.0, 80.0, c8(200, 200, 200)) ::
        at(220.0, 30.0, RawDraw.box({ x = 60.0, y = 40.0 }, c8(40, 120, 220), 1)) ::
        Render.shaderFill(bright, { position = { x = 200.0, y = 100.0 }, size = { x = 100.0, y = 60.0 } }, 0.0, 2) ::
        Nil

    /// name の絵の rgb を 0.5 倍して出す面（読み方は filter）。
    def halfReadSpec(name: String, filter: ShaderDoc.FilterMode): ShaderDoc.Spec =
        let read = chan -> ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, b = ShaderDoc.Field.Const(0.5),
            a = ShaderDoc.Field.Sampler({ filter = filter, of = ShaderDoc.Field.Tex({ name = name, chan = chan }) }) });
        { name = "parity_half_read", cycleRate = 0.0, bindings = Nil,
          out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = read(ShaderDoc.TexChan.R), g = read(ShaderDoc.TexChan.G),
                                                                   b = read(ShaderDoc.TexChan.B) }),
                                     alpha = ShaderDoc.Field.Const(1.0) }) }

    def hdrPass(): Scene =
        let p: Render.Pass = { name = "hdrP", clear = RenderTarget.LoadOp.Clear(c8(0, 0, 0)), items = hdrPassItems() };
        { name = "hdrPass", via = ShotVia.ViaScreen, repeats = 1,
          targets = Map#{ "hdrP" => RenderTarget.withHdr(RenderTarget.defaultDescriptor()) }, exact = true, passes = p :: Nil, items =
            Render.shaderFill(halfReadSpec("hdrP", ShaderDoc.FilterMode.Nearest),
                              { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } }, 0.0, 1) :: Nil }

    // ── scene 30: Window の基準・scale 0.5 の Rgba16Float の Pass を Linear と TexBlur で読む。B 段階（補間の重みの丸め）──
    def hdrWindowHalf(): Scene =
        let p: Render.Pass = { name = "hdrW", clear = RenderTarget.LoadOp.Clear(c8(0, 0, 0)), items = hdrPassItems() };
        let mips = chan -> ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, b = ShaderDoc.Field.Const(0.5),
            a = ShaderDoc.Field.TexBlur({ name = "hdrW", chan = chan, radius = { x = 0.02, y = 0.035 }, taps = 8,
                                          amount = ShaderDoc.Field.Const(1.0) }) });
        let blurSpec: ShaderDoc.Spec = { name = "parity_hdr_blur", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = mips(ShaderDoc.TexChan.R), g = mips(ShaderDoc.TexChan.G),
                                                                     b = mips(ShaderDoc.TexChan.B) }),
                                       alpha = ShaderDoc.Field.Const(1.0) }) };
        { name = "hdrWindowHalf", via = ShotVia.ViaScreen, repeats = 1,
          targets = Map#{ "hdrW" => RenderTarget.withHdr({ scale = 0.5 | RenderTarget.windowDescriptor() }) }, exact = false,
          passes = p :: Nil, items =
            Render.shaderFill(halfReadSpec("hdrW", ShaderDoc.FilterMode.Linear),
                              { position = { x = 0.0, y = 0.0 }, size = { x = 160.0, y = designH() } }, 0.0, 1) ::
            Render.shaderFill(blurSpec, { position = { x = 160.0, y = 0.0 }, size = { x = 160.0, y = designH() } }, 0.0, 1) :: Nil }

    // ── scene 31: 1 を超えた dst へ Multiply（Rgba16Float の Pass）。B 段階 ──
    // Add で ≈ 1.41 にした所へ 128/255 の箱を Multiply すると ≈ 0.71 が残る（Rgba8Unorm なら 1 に切られてから掛けて ≈ 0.5）。
    def hdrMultiply(): Scene =
        let add = at(20.0, 20.0, RawDraw.box({ x = 280.0, y = 140.0 }, c8(180, 180, 180), 1) |> Render.blended(DrawCmd.BlendMode.Add));
        let p: Render.Pass = { name = "hdrM", clear = RenderTarget.LoadOp.Clear(c8(0, 0, 0)), items =
            add :: add ::
            at(60.0, 40.0, RawDraw.box({ x = 120.0, y = 100.0 }, c8(128, 64, 255), 2) |> Render.blended(DrawCmd.BlendMode.Multiply)) :: Nil };
        { name = "hdrMultiply", via = ShotVia.ViaScreen, repeats = 1,
          targets = Map#{ "hdrM" => RenderTarget.withHdr(RenderTarget.defaultDescriptor()) }, exact = false, passes = p :: Nil, items =
            Render.shaderFill(halfReadSpec("hdrM", ShaderDoc.FilterMode.Nearest),
                              { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } }, 0.0, 1) :: Nil }

    // ── scene 32: 縮んだ Pass（scale 0.5 → 160 × 90 テクセル）を TexSize で 1 テクセルずつずらして読む。B 段階 ──
    // r は右へ 1 テクセル・g はそのまま・b は下へ 1 テクセルずらして読む。寸法を design（320 × 180）で取り違えると、ずらしが半分になって縁が 1 画素ずれる。
    def texSizeScaled(): Scene =
        let pass: Render.Pass = { name = "tszT", clear = RenderTarget.LoadOp.Clear(c8(16, 24, 40)), items = halfItems() };
        let texel = axis -> ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Div, a = ShaderDoc.Field.Const(1.0),
                                                   b = ShaderDoc.Field.TexSize({ name = "tszT", axis = axis }) });
        let read = (dx, dy, chan) -> ShaderDoc.Field.Shift({ dx = dx, dy = dy, of = ShaderDoc.Field.Tex({ name = "tszT", chan = chan }) });
        let zero = ShaderDoc.Field.Const(0.0);
        let spec: ShaderDoc.Spec = { name = "parity_texsize", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = read(texel(ShaderDoc.Axis.U), zero, ShaderDoc.TexChan.R),
                                                                     g = read(zero, zero, ShaderDoc.TexChan.G),
                                                                     b = read(zero, texel(ShaderDoc.Axis.V), ShaderDoc.TexChan.B) }),
                                       alpha = ShaderDoc.Field.Const(1.0) }) };
        { name = "texSizeScaled", via = ShotVia.ViaScreen, repeats = 1,
          targets = Map#{ "tszT" => { scale = 0.5 | RenderTarget.defaultDescriptor() } }, exact = false, passes = pass :: Nil, items =
            Render.shaderFill(spec, { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } }, 0.0, 1) :: Nil }

    // ── scene 32b: 大きさの違う 2 つの面に、面の左上から数えた design の px の Bayer 4×4（ShaderDoc.bayer4）で、横の坂を 2 値に丸めて塗る。B 段階 ──
    // RectSize を取り違える（面の大きさでなく窓や design の大きさで数える）と、目の周期が px とずれて面の中が丸ごと違う。
    def rectBayer(): Scene =
        let px = axis -> ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = ShaderDoc.Field.Uv({ axis = axis }), b = ShaderDoc.Field.RectSize({ axis = axis }) });
        let level = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Add, a = ShaderDoc.Field.Const(0.1),
                                          b = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = ShaderDoc.Field.Const(0.8), b = ShaderDoc.Field.Uv({ axis = ShaderDoc.Axis.U }) }) });
        let dither = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Step, a = ShaderDoc.bayer4(px(ShaderDoc.Axis.U), px(ShaderDoc.Axis.V)), b = level });
        let spec: ShaderDoc.Spec = { name = "parity_rect_bayer", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = dither, g = dither, b = ShaderDoc.Field.Const(0.5) }),
                                       alpha = ShaderDoc.Field.Const(1.0) }) };
        { name = "rectBayer", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.shaderFill(spec, { position = { x = 8.0, y = 8.0 }, size = { x = 150.0, y = 70.0 } }, 0.0, 1) ::
            Render.shaderFill(spec, { position = { x = 170.0, y = 20.0 }, size = { x = 130.0, y = 150.0 } }, 0.0, 1) :: Nil }

    // ── scene 33: Rgba16Float の Pass を AcesFitted（既定の露出・白の点）でトーンマップして画面へ。B 段階（曲線の式の float32 と float64 の丸め）──
    def tonemap(): Scene =
        let p: Render.Pass = { name = "tmP", clear = RenderTarget.LoadOp.Clear(c8(0, 0, 0)), items = hdrPassItems() };
        let spec = PostProcess.tonemapped(PostProcess.Tonemap.AcesFitted, PostProcess.defaultExposure(), PostProcess.defaultWhitePoint(),
                                          passthroughSpec("tmP"));
        { name = "tonemap", via = ShotVia.ViaScreen, repeats = 1,
          targets = Map#{ "tmP" => RenderTarget.withHdr(RenderTarget.defaultDescriptor()) }, exact = false, passes = p :: Nil, items =
            Render.shaderFill(spec, { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } }, 0.0, 1) :: Nil }

    // ── scene 34: 斜めの縁（Step の段々）を窓の画素の Pass に描き、FXAA の面で画面へ。B 段階（Linear の重みの丸め・明るさの比べの境目）──
    def fxaa(): Scene =
        let u = ShaderDoc.Field.Uv({ axis = ShaderDoc.Axis.U });
        let v = ShaderDoc.Field.Uv({ axis = ShaderDoc.Axis.V });
        let lin = (cu, cv, k) -> ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Add, a = ShaderDoc.Field.Const(k),
            b = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Add,
                a = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = ShaderDoc.Field.Const(cu), b = u }),
                b = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = ShaderDoc.Field.Const(cv), b = v }) }) });
        let edge = (field) -> ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Step, a = ShaderDoc.Field.Const(0.5), b = field });
        let jaggy: ShaderDoc.Spec = { name = "parity_jaggy", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = edge(lin(0.8, 0.35, 0.0)), g = edge(lin(-0.25, 0.9, 0.2)),
                                                                     b = ShaderDoc.Field.Const(0.3) }),
                                       alpha = ShaderDoc.Field.Const(1.0) }) };
        let p: Render.Pass = { name = "fxP", clear = RenderTarget.LoadOp.Clear(c8(0, 0, 0)), items =
            Render.shaderFill(jaggy, { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } }, 0.0, 1) :: Nil };
        { name = "fxaa", via = ShotVia.ViaScreen, repeats = 1,
          targets = Map#{ "fxP" => RenderTarget.windowDescriptor() }, exact = false, passes = p :: Nil, items =
            Render.shaderFill(PostProcess.fxaaSpec("fxP"), { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } }, 0.0, 1) :: Nil }

    // ── scene 35: ベイクした光（Scene3d.withLightmap → GL は unit 8 と frag の bakedLight・CPU は SoftRaster3d の同じ式）。B 段階 ──
    // 左右は同じ形・同じ材質で、lightmap の絵と intensity だけが違う（置いた物ごとの uniform の入れ直しが漏れると右が左の絵で出る）。
    // 環境光は白・hemisphere は 1 だが、lightmap つきの物には足さない（足すと板が白く飛ぶ）。点光源は右の板にだけ届く。
    // 板は 0.5 rad 上へ向けて法線の y を正にする（正面向きのままだと hemisphere × max(0, n.y) が 0 で、足しても絵に出ない）。

    /// 8 × 8 升の市松（明 200・暗 40 の灰。1 升 = 4 × 4 texel の 32 × 32）。brightFirst なら左上の升が明るい。
    // WhyNot: 1 升 = 1 texel の 8 × 8 にしない — 板（約 46 px）へ引き伸ばすと板の全部が Linear の明暗の坂になり、GPU の補間の重みの
    //   丸めの ±1 が板じゅうに散って、式の取り違えとの差が 4 倍ほどしか開かない。升の中を平らにして、±1 を升の境の帯に寄せる。
    def bakedChecker(brightFirst: Bool): Texture3d.Texture3d =
        let gray = (v: Int32) -> Int32.bitwiseOr(Int32.leftShift(255, 24), v * 65536 + v * 256 + v);
        let texel = (k: Int32) -> {
            let even = Int32.remainder(Int32.remainder(k, 32) / 4 + k / 128, 2) == 0;
            if (even == brightFirst) gray(200) else gray(40)
        };
        match Texture3d.fromArgb(32, 32, Vector.range(0, 1024) |> Vector.map(texel)) {
            case Ok(t)  => t
            case Err(e) => bug!(e)
        }

    /// mesh の 1 本目の uv に k を掛けた値を、2 本目の uv として付けた形。
    def withScaledUvs2(k: Float64, mesh: Mesh3d.Mesh3d): Mesh3d.Mesh3d =
        let uvs = Mesh3d.uvs(mesh) |> Option.getWithDefault(Vector.empty()) |> Vector.map(x -> x * k);
        match Mesh3d.withUvs2(uvs, mesh) {
            case Ok(m)  => m
            case Err(e) => bug!(e)
        }

    def lightmapBaked3d(): Scene =
        let tex = parityTexture();
        let left = bakedChecker(true);
        let right = bakedChecker(false);
        let mesh = withScaledUvs2(1.0, texturedQuad(-1.8, 1.8, -2.2, 2.2, 0.0, 0.0, 1.0));
        // WhyNot: 材質の絵を Linear で読まない — 板じゅうが albedo の坂になり、補間の丸めの ±1 が lightmap の差に混ざって見分けにくい。
        let material = Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Nearest);
        let plateAt = (x: Float64, lm: Scene3d.Lightmap) ->
            Scene3d.meshInstance(mesh, Mat4.mul(Mat4.translate(Vec3.v3(x, 0.0, 10.0)), Mat4.rotateX(0.5)))
                |> Scene3d.withMaterial(material) |> Scene3d.withLightmap(lm);
        let plates = plateAt(-2.2, Scene3d.lightmap(Texture3d.name(left)))
            :: plateAt(2.2, { intensity = 1.6 | Scene3d.lightmap(Texture3d.name(right)) }) :: Nil;
        let light = { position = Vec3.v3(2.2, 0.5, 8.5), color = c8(255, 200, 150), intensity = 0.8, range = 3.0 };
        let base = flatScene({ x = 240.0, y = 140.0 }, 1, plates, Nil);
        let scene = { textures = tex :: left :: right :: Nil, pointLights = light :: Nil,
                      environment = { hemisphere = 1.0 | base#environment } | base };
        { name = "lightmapBaked3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    /// 横 32・縦 16 の half の lightmap（左の半分は 1 を超える暖色の縦縞・右の半分は寒色の横縞）。
    def hdrAtlas(): Texture3d.Texture3d =
        let texel = (x: Int32, y: Int32) ->
            if (x < 16) (if (Int32.remainder(x / 2, 2) == 0) Vector#{2.5, 1.6, 0.8, 1.0} else Vector#{0.6, 0.4, 0.2, 1.0})
            else (if (Int32.remainder(y / 2, 2) == 0) Vector#{0.3, 0.5, 1.4, 1.0} else Vector#{0.1, 0.15, 0.3, 1.0});
        let rgba = Vector.range(0, 32 * 16) |> Vector.flatMap(k -> texel(Int32.remainder(k, 32), k / 32));
        match Texture3d.fromRgba16Float(32, 16, rgba) {
            case Ok(t)  => t
            case Err(e) => bug!(e)
        }

    // half の lightmap と atlas の矩形（Lightmap の uvRect）: 同じ形の板 2 枚が 1 枚の half の lightmap の左と右の半分を読む（左は暖色の縦縞・右は寒色の横縞）。
    // 矩形の当て方（× 大きさ + 位置）か half の読み（sRGB から戻さない）を取り違えると、板の面（千 px の桁）が丸ごと違う。
    def lightmapHdrRect3d(): Scene =
        let tex = parityTexture();
        let atlas = hdrAtlas();
        let mesh = withScaledUvs2(1.0, texturedQuad(-1.8, 1.8, -2.2, 2.2, 0.0, 0.0, 1.0));
        let material = Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Nearest);
        let plateAt = (x: Float64, offset: Float64) ->
            Scene3d.meshInstance(mesh, Mat4.mul(Mat4.translate(Vec3.v3(x, 0.0, 10.0)), Mat4.rotateX(0.5)))
                |> Scene3d.withMaterial(material)
                |> Scene3d.withLightmap({ uvRect = { position = Vec2.v2(offset, 0.0), size = Vec2.v2(0.5, 1.0) }, maxLevels = 1
                                         | Scene3d.lightmap(Texture3d.name(atlas)) });
        let base = flatScene({ x = 64.0, y = 48.0 }, 1, plateAt(-2.2, 0.0) :: plateAt(2.2, 0.5) :: Nil, Nil);
        let scene = { textures = tex :: atlas :: Nil, environment = { ambient = c8(40, 40, 40) | base#environment } | base };
        { name = "lightmapHdrRect3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 36: 法線マップとベイクした光（normalBump の板に lightmap）。B 段階 ──
    // 法線マップは動く光（左の点光源）にだけ効くので、出っ張りの明暗は灯りの側だけに出て、市松のベイクした光は平らなまま足される。
    def lightmapNormal3d(): Scene =
        let tex = bumpTexture();
        let checker = bakedChecker(true);
        let plate = Scene3d.meshInstance(withScaledUvs2(0.5, texturedQuad(-4.0, 4.0, -3.0, 3.0, 10.0, 0.0, 2.0)), Mat4.identity())
            |> Scene3d.withMaterial(bumpMaterial(tex))
            |> Scene3d.withLightmap({ intensity = 0.5 | Scene3d.lightmap(Texture3d.name(checker)) });
        let light = { position = Vec3.v3(-7.0, 1.0, 8.0), color = c8(255, 255, 255), intensity = 1.2, range = 20.0 };
        let base = flatScene({ x = 240.0, y = 140.0 }, 1, plate :: Nil, Nil);
        let scene = { textures = tex :: checker :: Nil, pointLights = light :: Nil, environment = { ambient = c8(40, 40, 40) | base#environment } | base };
        { name = "lightmapNormal3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 37: スポットの内側の角（SpotLight.innerFovY → GL は uSpotCone の y・CPU は SoftRaster3d の cone）。B 段階 ──
    // 真上から床を照らすスポット 2 本。左は innerFovY = fovY × 0.3（輪の縁が広くぼける）・右は None（fovY × 0.8 の今の縁）。
    // 内側の角を読み落とすと、左の輪が右と同じ狭い縁になる。

    def softEdgeSpot(x: Float64, innerFovY: Option[Float64]): Scene3d.SpotLight =
        { range = 20.0, innerFovY = innerFovY | Scene3d.spotLight(Vec3.v3(x, 6.0, 10.0), Vec3.v3(x, -2.0, 10.0), 1.0) }

    def spotSoftEdge3d(): Scene =
        let camera = { eye = Vec3.v3(0.0, 9.0, 1.0), yaw = 0.0, pitch = 0.9, fovY = 1.0, near = 1.0, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        let floor = shape(upQuad(-12.0, 12.0, 0.0, 22.0, -2.0, c8(200, 200, 200)) :: Nil);
        let scene = { instances = floor :: Nil, spotLights = softEdgeSpot(-4.0, Some(0.3)) :: softEdgeSpot(4.0, None) :: Nil, zIndex = 1,
                      environment = { ambient = c8(30, 30, 30), hemisphere = 0.0, toonSteps = 0, fog = None, background = Some(c8(10, 10, 30)) }
                      | Scene3d.scene(camera, { x = 320.0, y = 180.0 }) };
        { name = "spotSoftEdge3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, scene) :: Nil }

    // ── scene 38: glb の emissive（loadTextured が emissive を emission にする）。B 段階 ──
    // assets の emissive_plates.glb（engine/test/data/testdata と同じ物）: 左は灰色の絵 × emissiveTexture（上の行が橙）× 強さ 2・
    // 右は uv の無い emissive だけの材質（頂点の色の材質 + 定数の emission）。環境光を暗くして、光るのが emission だけで見えるようにする。
    // emissive を読み落とすと、左の上の行と右の板が暗い灰色の面になる。
    def gltfEmissive3d(): Scene =
        let model = texturedModel("assets/emissive_plates.glb");
        let world = Mat4.mul(Mat4.translate(Vec3.v3(0.0, 0.0, 4.0)), Mat4.rotateY(Num.pi()));
        let base = flatScene({ x = 240.0, y = 140.0 }, 1, placedParts(model, world), Nil);
        let scene = { textures = model#textures, environment = { ambient = c8(40, 40, 40) | base#environment } | base };
        { name = "gltfEmissive3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 39: 視錐台の外の置いた物を間引く（Scene3d.isOutsideFrustum）。B 段階 ──
    // 画面の中に同じ材質（同じプログラム）・同じ形の板 2 枚をぴったり重ねる（赤が先・青が後。深度が同じなので先に描いた赤が勝ち、青は見えない）。
    // 外（後ろ・左右・上・far の向こう）に同じ材質の板 200 枚を、中の 2 枚の前・間・後ろに挟む。GL が描いた数は 2（expectedDrawnOf）。
    // GL は材質の物をプログラムで並べ替えてから描く（安定でない並べ替え）。間引く物を並べる前に除くと、赤と青の順が入れ替わりうり、板が青くなる。
    def cullOffscreen3d(): Scene =
        let spec: ShaderDoc.Spec = { name = "parity:cull", cycleRate = 0.0, bindings = Nil, out = ShaderDoc.Out.Fill({
            shade = ShaderDoc.Shade.Rgb({ r = ShaderDoc.Field.VertexColor({ chan = ShaderDoc.TexChan.R }),
                                          g = ShaderDoc.Field.VertexColor({ chan = ShaderDoc.TexChan.G }),
                                          b = ShaderDoc.Field.VertexColor({ chan = ShaderDoc.TexChan.B }) }),
            alpha = ShaderDoc.Field.Const(1.0) }) };
        let painted = (quad: Mesh3d.Polygon) -> shape(quad :: Nil) |> Scene3d.withMaterial(Scene3d.material(spec));
        let red = painted(facingQuad(-3.0, 1.0, -1.5, 1.5, 10.0, c8(220, 30, 30)));
        let blue = painted(facingQuad(-3.0, 1.0, -1.5, 1.5, 10.0, c8(30, 60, 220)));
        let outside = List.range(0, 200) |> List.map(k -> {
            let offset = Int32.toFloat64(k);
            painted(match Int32.remainder(k, 5) {
                case 0 => facingQuad(-1.0, 1.0, -1.0, 1.0, -5.0 - offset, c8(30, 200, 30))
                case 1 => facingQuad(40.0 + offset, 42.0 + offset, -1.0, 1.0, 10.0, c8(30, 200, 30))
                case 2 => facingQuad(-42.0 - offset, -40.0 - offset, -1.0, 1.0, 10.0, c8(30, 200, 30))
                case 3 => facingQuad(-1.0, 1.0, 30.0 + offset, 32.0 + offset, 10.0, c8(30, 200, 30))
                case _ => facingQuad(-1.0, 1.0, -1.0, 1.0, 150.0 + offset, c8(30, 200, 30))
            })
        });
        let instances = List.flatten(List.take(70, outside) :: (red :: Nil) :: List.take(60, List.drop(70, outside)) :: (blue :: Nil) :: List.drop(130, outside) :: Nil);
        { name = "cullOffscreen3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, flatScene({ x = 240.0, y = 140.0 }, 1, instances, Nil)) :: Nil }

    // ── scene 40: 空のグラデーション（Scene3dCmd.sky → GL は空のプログラム・CPU は SoftRaster3d の skyFill）。B 段階 ──
    // 見下ろし 20°・天頂は濃い藍・地平は明るい橙・地面は暗い茶。地平（向きの y = 0）は画面の真ん中より上の
    // NDC の y = tan(20°) / tan(0.7)（場面の上から約 32 % の行）に来る。画角を広く取り、上の端で天頂の色へ寄る所まで写す。手前に赤い箱を 1 つ置き、空が物の後ろだけに出ることも見る。
    // 空の向きを取り違える（pitch の符号・縦横の比）と地平の行がずれ、天頂と地面の色の帯（数千 px）が丸ごと違う。
    def skyGradient3d(): Scene =
        let camera = { eye = Vec3.v3(0.0, 2.0, 0.0), yaw = 0.3, pitch = 20.0 * Num.pi() / 180.0, fovY = 1.4, near = 0.5, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
        let box = shape(facingQuad(-1.0, 1.0, 0.5, 2.5, 8.0, c8(200, 40, 40)) :: Nil);
        let sky = Scene3d.gradientSky(c8(20, 30, 90), c8(240, 180, 120), c8(60, 40, 30)) |> Scene3d.withSkyCurve(0.7);
        let scene = { instances = box :: Nil, sky = Some(sky), zIndex = 1 | Scene3d.scene(camera, { x = 320.0, y = 180.0 }) };
        { name = "skyGradient3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, scene) :: Nil }

    /// デカール（Decal3d）: 左は頂点の色の壁と床の角に斜めに投げた 1 枚（両方の面に掛かる）と cutout の 1 枚・
    /// 真ん中は 1 枚の atlas（parityTexture の象限）から読む 3 枚（1 枚は 20 度回す）・右は lightmap つきの板に貼った 1 枚（板の lightmap を写す）。
    def decal3d(): Scene =
        let tex = parityTexture();
        let baked = bakedChecker(true);
        let atlas = Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Nearest);
        let v = Vec3.v3;
        let quarter = (x: Float64, y: Float64) -> { position = Vec2.v2(x, y), size = Vec2.v2(0.5, 0.5) };
        let corner = shape(facingQuad(-8.5, -2.5, -4.0, 1.5, 12.0, c8(170, 160, 150)) :: upQuad(-8.5, -2.5, 6.0, 12.0, -4.0, c8(150, 140, 120)) :: Nil)
            |> Scene3d.withName("corner");
        let middle = shape(facingQuad(-2.0, 3.0, -2.0, 4.0, 12.0, c8(200, 200, 200)) :: Nil) |> Scene3d.withName("middle");
        let lit = Scene3d.meshInstance(withScaledUvs2(1.0, texturedQuad(3.5, 8.0, -3.0, 1.5, 12.0, 0.0, 1.0)), Mat4.identity())
            |> Scene3d.withMaterial(Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Nearest))
            |> Scene3d.withLightmap(Scene3d.lightmap(Texture3d.name(baked))) |> Scene3d.withName("lit");
        let decals =
            { size = v(3.0, 3.0, 3.0), angleCutoff = 80.0 | Decal3d.decal(atlas, v(-5.5, -4.0, 12.0), v(0.0, 0.7071067811865476, -0.7071067811865476)) }
            :: { size = v(1.5, 1.5, 0.5) | Decal3d.decal(atlas |> Scene3d.withCutout(true), v(-5.5, 0.0, 12.0), v(0.0, 0.0, -1.0)) }
            :: { size = v(1.8, 1.8, 0.5), uvRect = quarter(0.0, 0.0) | Decal3d.decal(atlas, v(-0.8, 2.6, 12.0), v(0.0, 0.0, -1.0)) }
            :: { size = v(1.8, 1.8, 0.5), uvRect = quarter(0.5, 0.0), rotation = 20.0 | Decal3d.decal(atlas, v(1.6, 1.0, 12.0), v(0.0, 0.0, -1.0)) }
            :: { size = v(1.8, 1.8, 0.5), uvRect = quarter(0.0, 0.5) | Decal3d.decal(atlas, v(-0.4, -0.6, 12.0), v(0.0, 0.0, -1.0)) }
            :: { size = v(2.4, 2.4, 0.5), uvRect = quarter(0.5, 0.5) | Decal3d.decal(atlas, v(5.75, -0.75, 12.0), v(0.0, 0.0, -1.0)) } :: Nil;
        let targets = corner :: middle :: lit :: Nil;
        let base = flatScene({ x = 240.0, y = 140.0 }, 1, targets ::: Decal3d.buildInstances(decals, targets), Nil);
        let scene = { textures = tex :: baked :: Nil, environment = { ambient = c8(200, 200, 200), hemisphere = 0.3 | base#environment } | base };
        { name = "decal3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    /// 色 c・α a の半透明の材質。
    def glassMaterial(name: String, c: Color, a: Float64): Scene3d.Material3d =
        Scene3d.material({ name = name, cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(c), alpha = ShaderDoc.Field.Const(a) }) })
            |> Scene3d.withAlphaBlend(true)

    // ── scene 41: 窓ガラス（Scene3d.withAlphaBlend → GL は深度を書かない混ぜ・CPU は 2 段目）。B 段階 ──
    // 奥に不透明の緑の箱（の面）・その手前に青いガラス（α 0.5）・さらに手前に一部が重なる赤いガラス（α 0.4）。赤いガラスを先に渡す
    // （遠い順に並べ替えないと、赤の後に青を重ねて重なりの色が変わる）。左の半分は地の色の上（background）・右の半分は緑の面の上。
    // 深度を書くと、赤の後ろの青が欠ける。重ね方を取り違えると重なりの帯（数千 px）が丸ごと違う。
    // 右下の小さな場面は Design の解像度・地の色なしで、半分が 2D の白い箱に、半分が何も無い所に重なる赤いガラス
    // （GL は透明から描いた FBO を α を掛けた色として重ねる。Normal で重ねると何も無い所の赤が 2 回 α を掛けて暗くなる）。
    def glassPane3d(): Scene =
        let back = shape(facingQuad(0.0, 6.0, -3.0, 3.0, 20.0, c8(40, 200, 80)) :: Nil);
        let blue = shape(facingQuad(-4.0, 3.0, -2.5, 2.0, 14.0, c8(255, 255, 255)) :: Nil)
            |> Scene3d.withMaterial(glassMaterial("parity:glass:blue", c8(60, 100, 240), 0.5));
        let red = shape(facingQuad(-2.0, 1.0, -1.5, 2.5, 10.0, c8(255, 255, 255)) :: Nil)
            |> Scene3d.withMaterial(glassMaterial("parity:glass:red", c8(230, 60, 40), 0.4));
        let smallRed = shape(facingQuad(-3.0, 3.0, -3.0, 3.0, 10.0, c8(255, 255, 255)) :: Nil)
            |> Scene3d.withMaterial(glassMaterial("parity:glass:red", c8(230, 60, 40), 0.4));
        let small = flatScene({ x = 40.0, y = 40.0 }, 2, smallRed :: Nil, Nil);
        let designScene = { resolution = Scene3d.Resolution.Design, environment = { background = None | small#environment } | small };
        { name = "glassPane3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, flatScene({ x = 240.0, y = 140.0 }, 1, red :: back :: blue :: Nil, Nil)) ::
            at(270.0, 130.0, RawDraw.box({ x = 20.0, y = 40.0 }, c8(240, 240, 240), 1)) ::
            Render.scene3d({ x = 270.0, y = 130.0 }, designScene) :: Nil }

    // ── scene 42: 両面（Scene3d.withDoubleSided → GL は GL_CULL_FACE を切る・裏の面の法線を裏返す）。B 段階 ──
    // 裏をカメラへ向けた板 2 枚（左は両面・右は表だけ）。環境光は暗く、目の所に点光源。左の板は裏の面の法線を裏返すので照らされ、
    // 右の板は捨てられて地の色。裏返さないと左の板が環境光だけの暗い色になる。
    def doubleSided3d(): Scene =
        let backQuad = (x0: Float64, x1: Float64) -> { points = Vec3.v3(x1, -2.0, 10.0) :: Vec3.v3(x1, 2.0, 10.0) :: Vec3.v3(x0, 2.0, 10.0) :: Vec3.v3(x0, -2.0, 10.0) :: Nil,
                                                       color = c8(255, 255, 255) };
        let plateMaterial = (sides: Bool) -> Scene3d.material({ name = "parity:sides", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(c8(220, 180, 60)), alpha = ShaderDoc.Field.Const(1.0) }) })
            |> Scene3d.withDoubleSided(sides);
        let left = shape(backQuad(-5.0, -0.5) :: Nil) |> Scene3d.withMaterial(plateMaterial(true));
        let right = shape(backQuad(0.5, 5.0) :: Nil) |> Scene3d.withMaterial(plateMaterial(false));
        let base = flatScene({ x = 240.0, y = 140.0 }, 1, left :: right :: Nil, Nil);
        let scene = { environment = { ambient = c8(30, 30, 30) | base#environment },
                      pointLights = { position = Vec3.zero(), color = c8(255, 255, 255), intensity = 1.0, range = 30.0 } :: Nil | base };
        { name = "doubleSided3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 43: MSAA（RenderTarget.withMsaa(4) の Pass）。B 段階・GL の側だけが縁をならす ──
    // 窓の画素の Pass に、斜めの細い棒 3 本（手すり）と cutout の縞の板（金網・alpha to coverage）を描き、面で画面へ写す。
    // CPU は MSAA をしない（既存の 3D の行と同じ固い縁）ので、差は縁の画素だけに出る（minDiffOf と toleranceOf の間）。
    // withMsaa を外すと差は 0 px（Apple Silicon で測った）なので、下限 300 は MSAA が効いていない時を確実に拾う
    // （resolve し忘れ・標本の FBO を作れていない）。面の中まで違えば resolve の写し方か alpha to coverage の α が違う。
    def msaaEdges(): Scene =
        let bar = (x: Float64, tilt: Float64) -> { points = Vec3.v3(x, -4.0, 12.0) :: Vec3.v3(x + tilt, 4.0, 12.0)
                                                            :: Vec3.v3(x + tilt + 0.15, 4.0, 12.0) :: Vec3.v3(x + 0.15, -4.0, 12.0) :: Nil,
                                                   color = c8(230, 230, 230) };
        let rails = shape(bar(-6.0, 3.0) :: bar(-4.0, 2.0) :: bar(-2.0, 1.2) :: Nil);
        let net = shape(facingQuad(1.0, 7.0, -3.0, 3.0, 12.0, c8(255, 255, 255)) :: Nil) |> Scene3d.withMaterial(cutoutMaterial());
        let p: Render.Pass = { name = "msaaP", clear = RenderTarget.LoadOp.Clear(c8(0, 0, 0)), items =
            Render.scene3d({ x = 0.0, y = 0.0 }, flatScene({ x = 320.0, y = 180.0 }, 1, rails :: net :: Nil, Nil)) :: Nil };
        { name = "msaaEdges", via = ShotVia.ViaScreen, repeats = 1, targets = Map#{ "msaaP" => RenderTarget.withMsaa(4, RenderTarget.windowDescriptor()) },
          exact = false, passes = p :: Nil, items =
            Render.shaderFill(passthroughSpec("msaaP"), { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } }, 0.0, 1) :: Nil }

    // ── scene 44: 線形の光の重なり（色の絵の材質・点光源 2 本・光を当てるビルボード）。B 段階 ──
    // 象限ごとに色の違う絵（parityTexture）を貼った板を、左右から暖色と寒色の点光源で照らし、真ん中で 2 本の光を重ねる。
    // 手前に光を当てるビルボード（市松のアトラス）を 1 枚立てる。GL と CPU の片方だけ絵・光・ビルボードの色を線形へ戻し忘れると、
    // 板かビルボードの面が丸ごと違う（重なりの帯は線形と sRGB で明るさが一番違う所）。
    def linearOverlap3d(): Scene =
        let tex = parityTexture();
        let plate = Scene3d.meshInstance(texturedQuad(-6.0, 6.0, -4.0, 4.0, 14.0, 0.0, 1.0), Mat4.identity())
            |> Scene3d.withMaterial(Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Nearest));
        let board = Scene3d.billboard("atlas", { position = { x = 0.0, y = 0.0 }, size = { x = 16.0, y = 16.0 } },
                                      Vec3.v3(0.0, -1.5, 11.0), { x = 2.4, y = 2.4 });
        let warm = { position = Vec3.v3(-1.8, 0.5, 12.2), color = c8(255, 190, 120), intensity = 1.4, range = 6.0 };
        let cool = { position = Vec3.v3(1.8, 0.5, 12.2), color = c8(120, 170, 255), intensity = 1.4, range = 6.0 };
        let base = flatScene({ x = 240.0, y = 140.0 }, 1, plate :: Nil, board :: Nil);
        let scene = { textures = tex :: Nil, pointLights = warm :: cool :: Nil,
                      environment = { ambient = c8(40, 40, 40) | base#environment } | base };
        { name = "linearOverlap3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    /// 32 × 32 の、1 テクセルごとの白と黒の市松。
    def blackWhiteChecker(): Texture3d.Texture3d =
        let white = Int32.bitwiseOr(Int32.leftShift(255, 24), 255 * 65793);
        let black = Int32.leftShift(255, 24);
        let pixels = Vector.range(0, 1024) |> Vector.map(k -> if (Int32.remainder(Int32.remainder(k, 32) + k / 32, 2) == 0) white else black);
        match Texture3d.fromArgb(32, 32, pixels) {
            case Ok(t)  => t
            case Err(e) => bug!(e)
        }

    // ── scene 45: 白黒の市松の床を遠くまで（色の絵の mip の段を線形で平均する）。B 段階 ──
    // 遠くの段は白と黒の平均になる。線形で平均すると灰は 188（sRGB で平均すると 128）なので、GL と CPU の片方だけ
    // 平均の仕方が違うと、遠くの床の帯（数千 px）が ±60 ほど違う。白黒なので段の境目の帯の丸めの差は mipFloor より大きく出る。
    def mipSrgbAverage3d(): Scene =
        let tex = blackWhiteChecker();
        floorScene("mipSrgbAverage3d", floorMesh(Some(4.0)), Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Nearest), tex)

    // ── scene 46: emission の強さ（Scene3d.withEmissionIntensity）。B 段階 ──
    // 暗い環境光の中に、同じ暗い橙の emission の板を 2 枚。左は強さ 40（glTF の emissive_strength 40 と同じ）・右は 1。
    // 線形へ戻した emission に強さを掛けるので、左は明るい橙（1 に切られない）・右はほぼ地の板の色。強さを読み落とすと左右が同じになり、
    // 線形へ戻す前に掛けると左が白く飛ぶ。
    def emissionIntensity3d(): Scene =
        let glow = (k: Float64) -> Scene3d.material({ name = "parity:emission", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(c8(60, 60, 60)), alpha = ShaderDoc.Field.Const(1.0) }) })
            |> Scene3d.withEmission(ShaderDoc.Shade.Solid(c8(30, 12, 4)))
            |> Scene3d.withEmissionIntensity(k);
        let left = shape(facingQuad(-5.0, -0.5, -2.5, 2.5, 10.0, c8(255, 255, 255)) :: Nil) |> Scene3d.withMaterial(glow(40.0));
        let right = shape(facingQuad(0.5, 5.0, -2.5, 2.5, 10.0, c8(255, 255, 255)) :: Nil) |> Scene3d.withMaterial(glow(1.0));
        let base = flatScene({ x = 240.0, y = 140.0 }, 1, left :: right :: Nil, Nil);
        let scene = { environment = { ambient = c8(40, 40, 40) | base#environment } | base };
        { name = "emissionIntensity3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 48: 同じ形の骨つきの物の群れ（GL は同じ材質の物を 1 回の instanced draw にまとめる）。B 段階 ──
    // 同じ板を 12 枚。上 2 段の 8 枚は頂点の色で tint 2 色・下の段の 4 枚は同じ材質で 1 枚だけ emissionIntensity が違う。姿勢は 3 つを順に回す。
    // 半透明の板 1 枚と、骨の無い四角 1 つが混ざる。tint や emission を batch の頭の物の値で描くと、列ごとに色が丸ごと違う。
    // 影を落とすスポットで、影の道の batch も通す。

    def crowdPose(i: Int32): Pose3d.Pose3d = skinBendPose(Int32.toFloat64(Int32.remainder(i, 3) - 1) * 0.6)

    def crowdPlace(column: Int32, row: Int32): Mat4.Mat4 =
        Mat4.mul(Mat4.translate(Vec3.v3(Int32.toFloat64(column) * 3.0 - 4.5, Int32.toFloat64(row) * 3.2 - 3.2, 2.0)), Mat4.scale(Vec3.v3(0.5, 0.5, 0.5)))

    def crowdGlow(k: Float64): Scene3d.Material3d =
        Scene3d.material({ name = "parity:crowd", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(c8(120, 120, 120)), alpha = ShaderDoc.Field.Const(1.0) }) })
            |> Scene3d.withEmission(ShaderDoc.Shade.Solid(c8(60, 24, 8)))
            |> Scene3d.withEmissionIntensity(k)

    def skinCrowd(): Scene =
        let back = shape(facingQuad(-10.0, 10.0, -7.0, 7.0, 20.0, c8(200, 200, 200)) :: Nil);
        let colored = List.range(0, 8) |> List.map(i ->
            Scene3d.meshInstance(skinPlate(), crowdPlace(Int32.remainder(i, 4), 1 + i / 4)) |> Scene3d.withPose(crowdPose(i))
                |> Scene3d.withTint(if (Int32.remainder(i, 2) == 0) c8(255, 255, 255) else c8(120, 200, 255)));
        let glowing = List.range(0, 4) |> List.map(i ->
            Scene3d.meshInstance(skinPlate(), crowdPlace(i, 0)) |> Scene3d.withPose(crowdPose(i))
                |> Scene3d.withMaterial(crowdGlow(if (i == 2) 6.0 else 1.0)));
        let pane = shape(facingQuad(-2.2, -0.8, -1.0, 1.0, 5.0, c8(255, 255, 255)) :: Nil)
            |> Scene3d.withMaterial(glassMaterial("parity:crowd:glass", c8(60, 100, 240), 0.4));
        let single = shape(facingQuad(2.0, 5.0, 1.0, 4.0, 8.0, c8(220, 180, 60)) :: Nil);
        let scene = { instances = List.flatten(colored :: glowing :: (back :: pane :: single :: Nil) :: Nil), spotLights = skinBendSpot() :: Nil, zIndex = 1,
                      environment = { ambient = c8(90, 90, 90), hemisphere = 0.0, toonSteps = 0, fog = None, background = Some(c8(10, 10, 30)) }
                      | Scene3d.scene(flatCamera(), { x = 240.0, y = 140.0 }) };
        { name = "skinCrowd", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 49: 違う姿勢が joint texture の最低の高さの行を超える群れ。B 段階 ──
    // 同じ板を 24 枚、全部違う姿勢で並べる。17 行目より後ろの行が読めないと、上の段の板が同じ曲がりにそろうか崩れる。
    def skinCrowdRows(): Scene =
        let plates = List.range(0, 24) |> List.map(i ->
            Scene3d.meshInstance(skinPlate(), Mat4.mul(Mat4.translate(Vec3.v3(Int32.toFloat64(Int32.remainder(i, 8)) * 1.8 - 6.3, Int32.toFloat64(i / 8) * 3.2 - 3.2, 2.0)),
                                                      Mat4.scale(Vec3.v3(0.4, 0.45, 0.5))))
                |> Scene3d.withPose(skinBendPose(Int32.toFloat64(i) * 0.06 - 0.7)));
        let scene = { instances = plates, zIndex = 1,
                      environment = { ambient = c8(200, 200, 200), hemisphere = 0.0, toonSteps = 0, fog = None, background = Some(c8(10, 10, 30)) }
                      | Scene3d.scene(flatCamera(), { x = 240.0, y = 140.0 }) };
        { name = "skinCrowdRows", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 50: 1 体ごとの値のテクスチャの 2 行目以降と確保し直しを通す群れ。B 段階 ──
    // 同じ四角を 30 × 20 = 600 枚、1 枚ごとに違う tint で並べる。1 行 32 体なので 19 行使い、最低の高さ 16 行を超える。前の場面たちが作った高さ 16 のテクスチャを高さ 32 へ確保し直す（どの場面が先かに頼る。GL の控えで unit 11 の texImageRgba32f 256 32 が 1 回出る）。
    // 2 行目以降の番号の引き方を誤ると、色の階段が 32 枚ごとに崩れる。
    def instanceRows(): Scene =
        let tile = Mesh3d.fromPolygons(facingQuad(-0.14, 0.14, -0.14, 0.14, 0.0, c8(255, 255, 255)) :: Nil);
        let tiles = List.range(0, 600) |> List.map(i -> {
            let (column, row) = (Int32.remainder(i, 30), i / 30);
            Scene3d.meshInstance(tile, Mat4.translate(Vec3.v3(Int32.toFloat64(column) * 0.33 - 4.8, Int32.toFloat64(row) * 0.33 - 3.1, 8.0)))
                |> Scene3d.withTint(c8(40 + column * 7, 40 + row * 10, 240 - Int32.remainder(i, 32) * 7))
        });
        let scene = { instances = tiles, zIndex = 1,
                      environment = { ambient = c8(255, 255, 255), hemisphere = 0.0, toonSteps = 0, fog = None, background = Some(c8(10, 10, 30)) }
                      | Scene3d.scene(flatCamera(), { x = 240.0, y = 140.0 }) };
        { name = "instanceRows", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 51: batch の鍵の欄。B 段階 ──
    // 同じ形の板を 2 枚ずつ 5 組。組ごとに鍵の欄を 1 つだけ変えた材質を貼る（上から params・wrap・cutout・法線マップの強さ・絵の名前）。
    // 鍵から欄が漏れると、右の板が左の板の値で描かれ、組の右の面が丸ごと違う。FGE_INSTANCING=off は物ごとの材質で描くので、on との SHA も割れる。
    def batchKeys3d(): Scene =
        let (tex, bump) = (parityTexture(), bumpTexture());
        let plate = texturedQuad(-1.5, 1.5, -0.55, 0.55, 0.0, -0.25, 1.25);
        let paramMaterial = (red: Float64) -> Scene3d.material({ name = "parity:keys:param", cycleRate = 0.0, bindings = Nil,
            out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = ShaderDoc.Field.Param({ name = "red" }), g = ShaderDoc.Field.Const(0.3), b = ShaderDoc.Field.Const(0.3) }),
                                       alpha = ShaderDoc.Field.Const(1.0) }) }) |> Scene3d.withParams(Map#{ "red" => red });
        let textured = (t: Texture3d.Texture3d) -> Scene3d.texturedMaterial(Texture3d.name(t), ShaderDoc.FilterMode.Nearest);
        let bumped = (strength: Float64) -> bumpMaterial(bump) |> Scene3d.withNormalMap({ texture = Texture3d.name(bump), strength = strength });
        let pairs = (paramMaterial(0.2), paramMaterial(0.9))
            :: (textured(tex) |> Scene3d.withWrap(Scene3d.Wrap.Repeat), textured(tex) |> Scene3d.withWrap(Scene3d.Wrap.Clamp))
            :: (cutoutMaterial() |> Scene3d.withCutout(false), cutoutMaterial())
            :: (bumped(1.0), bumped(0.15))
            :: (textured(tex), textured(bump)) :: Nil;
        let placeAt = (x: Float64, row: Int32, m: Scene3d.Material3d) ->
            Scene3d.meshInstance(plate, Mat4.translate(Vec3.v3(x, 2.6 - Int32.toFloat64(row) * 1.3, 10.0))) |> Scene3d.withMaterial(m);
        let plates = pairs |> List.mapWithIndex((row, pair) -> placeAt(-1.7, row, fst(pair)) :: placeAt(1.7, row, snd(pair)) :: Nil) |> List.flatten;
        let light = { position = Vec3.v3(-7.0, 1.0, 8.0), color = c8(255, 255, 255), intensity = 1.2, range = 20.0 };
        let base = flatScene({ x = 240.0, y = 140.0 }, 1, plates, Nil);
        let scene = { textures = tex :: bump :: Nil, pointLights = light :: Nil, environment = { ambient = c8(120, 120, 120) | base#environment } | base };
        { name = "batchKeys3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 52: 同じ平面の形 X・Y・X。B 段階 ──
    // 同じ深さの面の順は約束しない（docs/backend-parity.md）。GL は X・X・Y の順に描くので右の重なりは X が勝ち、CPU と FGE_INSTANCING=off は来た順なので Y が勝つ。
    // 差の数は重なりの画素の数で決まる。on と off の SHA が割れるのが正しいので、全一致の比べから外す。
    def sameDepthOrder3d(): Scene =
        let x = Mesh3d.fromPolygons(facingQuad(-1.0, 1.0, -1.5, 1.5, 10.0, c8(220, 60, 40)) :: Nil);
        let y = Mesh3d.fromPolygons(facingQuad(-1.2, 1.2, -1.0, 1.0, 10.0, c8(40, 100, 230)) :: Nil);
        let placeAt = (mesh: Mesh3d.Mesh3d, at: Float64) -> Scene3d.meshInstance(mesh, Mat4.translate(Vec3.v3(at, 0.0, 0.0)));
        let scene = flatScene({ x = 240.0, y = 140.0 }, 1, placeAt(x, -2.0) :: placeAt(y, 0.0) :: placeAt(x, 1.0) :: Nil, Nil);
        { name = "sameDepthOrder3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 50〜52: metallic と roughness（Scene3d.withMetallicRoughness → GL は +mr のプログラム・CPU は SoftRaster3dLight.pbrAt）。B 段階 ──

    /// 半径 1 の球（緯度 14 分割・経度 20 分割・滑らかな法線）。
    def sphereMesh(): Mesh3d.Mesh3d =
        let rings = 14;
        let segments = 20;
        let point = (i: Int32, j: Int32) -> {
            let theta = Num.pi() * Int32.toFloat64(i) / Int32.toFloat64(rings);
            let phi = 2.0 * Num.pi() * Int32.toFloat64(j) / Int32.toFloat64(segments);
            Vec3.v3(Num.sin(theta) * Num.cos(phi), Num.cos(theta), Num.sin(theta) * Num.sin(phi))
        };
        let index = (i: Int32, j: Int32) -> i * (segments + 1) + j;
        let vertices = List.range(0, rings + 1) |> List.flatMap(i -> List.range(0, segments + 1) |> List.map(j -> point(i, j)));
        let triple = (v: Vec3.Vec3) -> v#x :: v#y :: v#z :: Nil;
        let coords = vertices |> List.flatMap(triple) |> List.toVector;
        // 三角形は外から見て時計回り（cross(b − a, c − a) が外を向く）になるよう、向きを見て b と c を入れ替える。
        let facing = (a: Int32, b: Int32, c: Int32) -> {
            let va = Vec3.v3(Vector.get(a * 3, coords), Vector.get(a * 3 + 1, coords), Vector.get(a * 3 + 2, coords));
            let vb = Vec3.v3(Vector.get(b * 3, coords), Vector.get(b * 3 + 1, coords), Vector.get(b * 3 + 2, coords));
            let vc = Vec3.v3(Vector.get(c * 3, coords), Vector.get(c * 3 + 1, coords), Vector.get(c * 3 + 2, coords));
            let outward = Vec3.dot(Vec3.cross(Vec3.sub(vb, va), Vec3.sub(vc, va)), Vec3.add(va, Vec3.add(vb, vc)));
            if (outward >= 0.0) a :: b :: c :: Nil else a :: c :: b :: Nil
        };
        let triangles = List.range(0, rings) |> List.flatMap(i -> List.range(0, segments) |> List.flatMap(j ->
            List.append(facing(index(i, j), index(i, j + 1), index(i + 1, j)), facing(index(i, j + 1), index(i + 1, j + 1), index(i + 1, j)))));
        let white = vertices |> List.flatMap(_ -> 1.0 :: 1.0 :: 1.0 :: Nil) |> List.toVector;
        match Mesh3d.fromArrays({ positions = coords, normals = coords, colors = white, indices = List.toVector(triangles), skin = None }) {
            case Ok(mesh) => mesh
            case Err(e)   => bug!(e)
        }

    /// 色 c の材質（Solid）。
    def solidMaterial(name: String, c: Color): Scene3d.Material3d =
        Scene3d.material({ name = name, cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(c), alpha = ShaderDoc.Field.Const(1.0) }) })

    /// 球を metallic（左から 0・0.5・1）× roughness（上から 0.3・0.5・0.75・1）で 3 列 × 4 行に並べた置いた物。
    def pbrSphereGrid(): List[Scene3d.Instance3d] =
        let gold = solidMaterial("parity:pbr", c8(230, 180, 70));
        List.range(0, 4) |> List.flatMap(row -> List.range(0, 3) |> List.map(column -> {
            let metallic = Int32.toFloat64(column) * 0.5;
            let roughness = Vector.get(row, Vector#{0.3, 0.5, 0.75, 1.0});
            let world = Mat4.mul(Mat4.translate(Vec3.v3((Int32.toFloat64(column) - 1.0) * 2.2, (1.5 - Int32.toFloat64(row)) * 2.0, 14.0)),
                                 Mat4.scale(Vec3.v3(0.85, 0.85, 0.85)));
            Scene3d.meshInstance(sphereMesh(), world) |> Scene3d.withMaterial(gold |> Scene3d.withMetallicRoughness(metallic, roughness))
        }))

    /// 球の列を照らす光（左上の点光源と右の spot）と環境。
    def pbrLit(instances: List[Scene3d.Instance3d], textures: List[Texture3d.Texture3d]): Scene3d.Scene3dCmd =
        let base = flatScene({ x = 240.0, y = 140.0 }, 1, instances, Nil);
        { pointLights = { position = Vec3.v3(-6.0, 6.0, 6.0), color = c8(255, 240, 220), intensity = 1.6, range = 40.0 } :: Nil,
          spotLights = { color = c8(200, 220, 255), intensity = 1.2, range = 40.0 | Scene3d.spotLight(Vec3.v3(7.0, 4.0, 5.0), Vec3.v3(0.0, 0.0, 14.0), 1.2) } :: Nil,
          textures = textures,
          environment = { ambient = c8(60, 60, 70), hemisphere = 0.2 | base#environment } | base }

    // 空あり: 球の鏡面ハイライトと空の映り込み（球の上は天頂の青・下は地面の茶）。roughness が大きいほど平均の色へ寄り、metallic が大きいほど拡散が消えて albedo の色が映る。
    // 式を取り違えると、球の中（1 個で約 1,700 px）が丸ごと違う。
    def pbrSpheres3d(): Scene =
        let sky = Scene3d.gradientSky(c8(70, 110, 200), c8(220, 200, 170), c8(60, 50, 40)) |> Scene3d.withSkyCurve(0.8);
        let scene = { sky = Some(sky), environment = { background = None | pbrLit(pbrSphereGrid(), Nil)#environment } | pbrLit(pbrSphereGrid(), Nil) };
        { name = "pbrSpheres3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // 空なし: 映り込みの色は ambient + hemisphere（真っ黒にしない）。toonSteps 3 でも鏡面は段付けしない（拡散だけが段になる）。
    def pbrNoSky3d(): Scene =
        let lit = pbrLit(pbrSphereGrid(), Nil);
        let scene = { environment = { toonSteps = 3 | lit#environment } | lit };
        { name = "pbrNoSky3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // 絵で読む: 市松の絵の B が metallic・G が roughness（glTF の metallicRoughnessTexture と同じ決まり）。回した板と箱に、絵 × 係数で付ける。
    def pbrMapped3d(): Scene =
        let tex = parityTexture();
        let mapped = solidMaterial("parity:pbrmap", c8(200, 200, 210)) |> Scene3d.withMetallicRoughness(1.0, 1.0) |> Scene3d.withMetallicRoughnessTexture(Texture3d.name(tex));
        let plate = Scene3d.meshInstance(texturedQuad(-2.0, 2.0, -2.2, 2.2, 0.0, 0.0, 1.0), Mat4.mul(Mat4.translate(Vec3.v3(-3.2, 0.0, 12.0)), Mat4.rotateY(0.5)))
            |> Scene3d.withMaterial(mapped);
        let box = Scene3d.meshInstance(Mesh3d.withBoxUvs(0.5, boxMesh()),
                                       Mat4.mul(Mat4.translate(Vec3.v3(3.2, 0.0, 12.0)), Mat4.mul(Mat4.rotateX(0.4), Mat4.mul(Mat4.rotateY(0.6), Mat4.scale(Vec3.v3(1.6, 1.6, 1.6))))))
            |> Scene3d.withMaterial(mapped);
        let sky = Scene3d.gradientSky(c8(70, 110, 200), c8(220, 200, 170), c8(60, 50, 40));
        let lit = pbrLit(plate :: box :: Nil, tex :: Nil);
        let scene = { sky = Some(sky), environment = { background = None | lit#environment } | lit };
        { name = "pbrMapped3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // 材質の AO の絵（Scene3d.withOcclusionTexture → GL は +occ のプログラムで metalRough.z を r3d_materialOcclusion へ・CPU は ShaderEval の b を pbrAt と光の木へ）。
    // 左の板は ARM の 1 枚（市松の絵の B = metallic・G = roughness・R = AO）・真ん中の箱は別の絵の AO（strength 0.8）・右の板は lightmap つき（+occ+lm）。
    // 環境光と空の映り込みを強く・点光源とスポットを弱くして、AO が掛かる環境の光が絵の大半を占めるようにする。
    // 取り違え（z と別の成分・丸め・CPU の glossyFogged へ渡す値・lightmap の木の変種）は、板と箱の中が丸ごと違って出る。
    def pbrOcclusion3d(): Scene =
        let tex = parityTexture();
        let checker = bakedChecker(true);
        let baked = bakedChecker(false);
        let arm = solidMaterial("parity:pbr-arm", c8(200, 200, 210)) |> Scene3d.withMetallicRoughness(1.0, 1.0)
            |> Scene3d.withMetallicRoughnessTexture(Texture3d.name(tex)) |> Scene3d.withOcclusionTexture(Texture3d.name(tex), 1.0);
        let separate = solidMaterial("parity:pbr-ao", c8(210, 190, 170)) |> Scene3d.withMetallicRoughness(0.0, 0.6)
            |> Scene3d.withOcclusionTexture(Texture3d.name(checker), 0.8);
        let plate = Scene3d.meshInstance(texturedQuad(-1.6, 1.6, -2.0, 2.0, 0.0, 0.0, 1.0), Mat4.mul(Mat4.translate(Vec3.v3(-4.2, 0.0, 12.0)), Mat4.rotateY(0.5)))
            |> Scene3d.withMaterial(arm);
        let box = Scene3d.meshInstance(Mesh3d.withBoxUvs(0.5, boxMesh()),
                                       Mat4.mul(Mat4.translate(Vec3.v3(0.0, 0.0, 12.0)), Mat4.mul(Mat4.rotateX(0.4), Mat4.mul(Mat4.rotateY(0.6), Mat4.scale(Vec3.v3(1.4, 1.4, 1.4))))))
            |> Scene3d.withMaterial(separate);
        let lit = Scene3d.meshInstance(withScaledUvs2(1.0, texturedQuad(-1.6, 1.6, -2.0, 2.0, 0.0, 0.0, 1.0)),
                                       Mat4.mul(Mat4.translate(Vec3.v3(4.2, 0.0, 12.0)), Mat4.rotateX(0.5)))
            |> Scene3d.withMaterial(arm) |> Scene3d.withLightmap(Scene3d.lightmap(Texture3d.name(baked)));
        let sky = Scene3d.gradientSky(c8(70, 110, 200), c8(220, 200, 170), c8(60, 50, 40));
        let base = pbrLit(plate :: box :: lit :: Nil, tex :: checker :: baked :: Nil);
        let scene = { sky = Some(sky), pointLights = List.map(l -> { intensity = 0.4 | l }, base#pointLights), spotLights = List.map(l -> { intensity = 0.3 | l }, base#spotLights),
                      environment = { background = None, ambient = c8(170, 170, 180), hemisphere = 0.4 | base#environment } | base };
        { name = "pbrOcclusion3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── scene 53〜54: 環境マップ（Scene3d.environmentMap → GL は uEnvMap を textureLod で読む・CPU は SoftRaster3d.Internal.environmentColorAt）。B 段階 ──

    /// 横 128・縦 64 の正距円筒のパノラマ。上半分は青の空・下半分は茶の床・地平の帯は赤と黄の縦縞（東西南北が見分けられる）・南（絵の真ん中）の上に白い窓。
    def parityPanorama(): Texture3d.Texture3d =
        let argbOf = (c: Color) -> {
            let k = (x: Float64) -> Float64.round(x * 255.0) |> Float64.tryToInt32 |> Option.getWithDefault(0);
            Int32.bitwiseOr(Int32.bitwiseOr(Int32.leftShift(255, 24), Int32.leftShift(k(c#r), 16)),
                            Int32.bitwiseOr(Int32.leftShift(k(c#g), 8), k(c#b)))
        };
        let texel = (x: Int32, y: Int32) ->
            if (x >= 56 and x < 72 and y >= 14 and y < 26) c8(255, 255, 255)
            else if (y >= 28 and y < 36) (if (Int32.remainder(x / 8, 2) == 0) c8(220, 60, 50) else c8(240, 210, 70))
            else if (y < 32) c8(70, 110 + y * 2, 200)
            else c8(110 - (y - 32), 80 - (y - 32) / 2, 50);
        let pixels = Vector.range(0, 128 * 64) |> Vector.map(k -> argbOf(texel(Int32.remainder(k, 128), k / 128)));
        match Texture3d.fromArgb(128, 64, pixels) {
            case Ok(t)  => t
            case Err(e) => bug!(e)
        }

    // 箱なし: 球の列（metallic 0・0.5・1 × roughness 0.3・0.5・0.75・1）が周りの景色を映す。roughness が大きいほど景色がぼける（段を roughness で選ぶ）。
    // 式を取り違えると（向き・段・強さ）球の中が丸ごと違う。
    def pbrEnvironment3d(): Scene =
        let tex = parityPanorama();
        let scene = { environmentMap = Some(Scene3d.environmentMap(tex)) | pbrLit(pbrSphereGrid(), tex :: Nil) };
        { name = "pbrEnvironment3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // 箱つき: 同じ球の列を、球の周りの部屋（12 × 10 × 12）の箱で補正して映す。箱なしと違い、壁に近い球ほど景色の位置がずれる。強さ 0.8。
    def pbrEnvironmentBox3d(): Scene =
        let tex = parityPanorama();
        let box = { min = Vec3.v3(-6.0, -5.0, 8.0), max = Vec3.v3(6.0, 5.0, 20.0), center = Vec3.v3(0.0, 0.0, 14.0) };
        let env = Scene3d.environmentMap(tex) |> Scene3d.withEnvironmentBox(box) |> Scene3d.withEnvironmentIntensity(0.8);
        let scene = { environmentMap = Some(env) | pbrLit(pbrSphereGrid(), tex :: Nil) };
        { name = "pbrEnvironmentBox3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // 背景: 景色を空として描く（asBackground）。球は景色を映し、何も描かれない画素にも同じ景色が出る（段 0・強さ 0.9）。
    def pbrEnvironmentSky3d(): Scene =
        let tex = parityPanorama();
        let env = Scene3d.environmentMap(tex) |> Scene3d.withEnvironmentAsBackground(true) |> Scene3d.withEnvironmentIntensity(0.9);
        let scene = { environmentMap = Some(env) | pbrLit(pbrSphereGrid(), tex :: Nil) };
        { name = "pbrEnvironmentSky3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    /// 横 128・縦 64 の空（上半分は青・下半分は橙の地面・東の半分だけ明るい）。景色の拡散の光の元。
    def skyGroundPanorama(): Texture3d.Texture3d =
        let argb = (r: Int32, g: Int32, b: Int32) -> Int32.bitwiseOr(Int32.leftShift(255, 24), Int32.bitwiseOr(Int32.leftShift(r, 16), Int32.bitwiseOr(Int32.leftShift(g, 8), b)));
        let texel = (x: Int32, y: Int32) ->
            if (y < 32) (if (x >= 64) argb(150, 200, 255) else argb(60, 100, 200))
            else (if (x >= 64) argb(240, 150, 60) else argb(120, 70, 30));
        let pixels = Vector.range(0, 128 * 64) |> Vector.map(k -> texel(Int32.remainder(k, 128), k / 128));
        match Texture3d.fromArgb(128, 64, pixels) {
            case Ok(t)  => t
            case Err(e) => bug!(e)
        }

    // 景色の拡散の光（withSkyContribution 1・hemisphere 0）: 白い球の上は空の青・下は地面の橙を拾い、東（右）の半分が明るい。床は上向きで青い。
    // 基底の並びか係数の向きを取り違えると、球の上下か左右の色が入れ替わり、面の全部（千 px の桁）が違う。
    def skyIrradiance3d(): Scene =
        let tex = skyGroundPanorama();
        let white = c8(255, 255, 255);
        let ball = Scene3d.meshInstance(sphereMesh(), Mat4.translate(Vec3.v3(0.0, 0.2, 5.0)));
        let floor = Scene3d.meshInstance(staticBox(8.0, 0.2, 8.0, white), Mat4.translate(Vec3.v3(0.0, -1.2, 7.0)));
        let base = flatScene({ x = 64.0, y = 48.0 }, 1, ball :: floor :: Nil, Nil);
        let env = Scene3d.environmentMap(tex) |> Scene3d.withSkyContribution(1.0);
        let scene = { textures = tex :: Nil, environmentMap = Some(env), environment = { ambient = c8(40, 40, 40), hemisphere = 0.0 | base#environment } | base };
        { name = "skyIrradiance3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    /// 横 64・縦 32 の half の景色（上は 0.2〜0.6 の青・下は 0.15 の茶・東の上に 8 の明るい太陽の 4 × 4）。
    def hdrPanorama(): Texture3d.Texture3d =
        let texel = (x: Int32, y: Int32) ->
            if (x >= 44 and x < 48 and y >= 6 and y < 10) Vector#{8.0, 7.5, 6.0, 1.0}
            else if (y < 16) { let k = 0.2 + 0.4 * Int32.toFloat64(y) / 16.0; Vector#{k * 0.6, k * 0.8, k * 1.2, 1.0} }
            else Vector#{0.15, 0.1, 0.06, 1.0};
        let rgba = Vector.range(0, 64 * 32) |> Vector.flatMap(k -> texel(Int32.remainder(k, 64), k / 64));
        match Texture3d.fromRgba16Float(64, 32, rgba) {
            case Ok(t)  => t
            case Err(e) => bug!(e)
        }

    // HDR の環境マップ（Texture3d.fromRgba16Float → GL・WebGPU は RGBA16F・CPU は half の段）: 鏡の球（左）は太陽を 1 を超える明るさのまま映し、
    // 粗い球（右）は段の平均でぼけた景色を映す。背景も同じ景色。sRGB から戻すのを取り違えると球と背景の全部（千 px の桁）が違う。
    def hdrEnvironment3d(): Scene =
        let tex = hdrPanorama();
        let mirror = solidMaterial("parity:hdr-mirror", c8(230, 230, 230)) |> Scene3d.withMetallicRoughness(1.0, 0.1);
        let rough = solidMaterial("parity:hdr-rough", c8(230, 230, 230)) |> Scene3d.withMetallicRoughness(1.0, 0.7);
        let left = Scene3d.meshInstance(sphereMesh(), Mat4.translate(Vec3.v3(-1.2, 0.0, 5.0))) |> Scene3d.withMaterial(mirror);
        let right = Scene3d.meshInstance(sphereMesh(), Mat4.translate(Vec3.v3(1.2, 0.0, 5.0))) |> Scene3d.withMaterial(rough);
        let base = flatScene({ x = 64.0, y = 48.0 }, 1, left :: right :: Nil, Nil);
        let env = Scene3d.environmentMap(tex) |> Scene3d.withEnvironmentAsBackground(true);
        let scene = { textures = tex :: Nil, environmentMap = Some(env), environment = { ambient = c8(30, 30, 30), background = None | base#environment } | base };
        { name = "hdrEnvironment3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }

    // ── 動かない物のつなぎ（Scene3d.StaticBatch）。B 段階 ──
    // staticBatch3d: 形の違う箱 48 個（頂点の色の物と、絵つきで tint 3 種の物）を staticGroup に入れる。GL は 1 回しか使わない形を 1 つの形につなぎ、CPU はつながない。
    // staticBatchInstances3d: 同じ物を instances に置く（GL もつながない）。2 つの許容差を同じにして、つないでも絵が変わらないことを見る。

    /// 0..1 の決まった数（k 番目・s は種類）。
    def staticRnd(k: Int32, s: Int32): Float64 =
        let x = Num.sin(Int32.toFloat64(k) * 12.9898 + Int32.toFloat64(s) * 78.233) * 43758.5453;
        x - Float64.floor(x)

    /// 幅 w・高さ h・奥行き d の箱（面ごとに色を少し変える。外から見て時計回り）。
    def staticBox(w: Float64, h: Float64, d: Float64, color: Color): Mesh3d.Mesh3d =
        let (x, y, z) = (w / 2.0, h / 2.0, d / 2.0);
        let p = (a: Float64, b: Float64, c: Float64) -> Vec3.v3(a, b, c);
        let shade = (k: Float64) -> { r = color#r * k, g = color#g * k, b = color#b * k };
        Mesh3d.fromPolygons(
            { points = p(-x, -y, -z) :: p(-x, y, -z) :: p(x, y, -z) :: p(x, -y, -z) :: Nil, color = shade(1.0) } ::
            { points = p(x, -y, z) :: p(x, y, z) :: p(-x, y, z) :: p(-x, -y, z) :: Nil, color = shade(0.9) } ::
            { points = p(-x, -y, z) :: p(-x, y, z) :: p(-x, y, -z) :: p(-x, -y, -z) :: Nil, color = shade(0.8) } ::
            { points = p(x, -y, -z) :: p(x, y, -z) :: p(x, y, z) :: p(x, -y, z) :: Nil, color = shade(0.85) } ::
            { points = p(-x, y, -z) :: p(-x, y, z) :: p(x, y, z) :: p(x, y, -z) :: Nil, color = shade(0.95) } ::
            { points = p(-x, -y, z) :: p(-x, -y, -z) :: p(x, -y, -z) :: p(x, -y, z) :: Nil, color = shade(0.7) } :: Nil)

    def staticBatchItems(tex: Texture3d.Texture3d): List[Scene3d.Instance3d] =
        let material = Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Nearest);
        let tints = c8(255, 255, 255) :: c8(255, 200, 160) :: c8(170, 210, 255) :: Nil;
        List.range(0, 48) |> List.map(k -> {
            let color = { r = 0.35 + 0.6 * staticRnd(k, 1), g = 0.35 + 0.6 * staticRnd(k, 2), b = 0.35 + 0.6 * staticRnd(k, 3) };
            let mesh = staticBox(0.5 + 0.9 * staticRnd(k, 4), 0.5 + 0.9 * staticRnd(k, 5), 0.5 + 0.9 * staticRnd(k, 6), color);
            let world = Mat4.mul(Mat4.translate(Vec3.v3(Int32.toFloat64(Int32.remainder(k, 8)) * 1.6 - 5.6, Int32.toFloat64(k / 8) * 1.0 - 2.5, 12.0 + 2.0 * staticRnd(k, 7))),
                        Mat4.mul(Mat4.rotateY(6.28 * staticRnd(k, 8)), Mat4.rotateX(0.8 * (staticRnd(k, 9) - 0.5))));
            let tint = List.nth(Int32.remainder(k / 2, 3), tints) |> Option.getWithDefault(c8(255, 255, 255));
            if (Int32.remainder(k, 2) == 0) Scene3d.meshInstance(mesh, world) |> Scene3d.withTint(tint)
            else Scene3d.meshInstance(Mesh3d.withBoxUvs(0.5, mesh), world) |> Scene3d.withMaterial(material) |> Scene3d.withTint(tint)
        })

    def staticBatchScene(grouped: Bool): Scene3d.Scene3dCmd =
        let tex = parityTexture();
        let items = staticBatchItems(tex);
        let base = { textures = tex :: Nil, directionalLight = Some({ intensity = 0.8 | Scene3d.directionalLight(Vec3.v3(-0.4, -1.0, 0.6)) }),
                     environment = { ambient = c8(110, 110, 120), hemisphere = 0.0, toonSteps = 0, fog = None, background = Some(c8(10, 10, 30)) }
                     | Scene3d.scene(flatCamera(), { x = 240.0, y = 140.0 }) };
        if (grouped) { groups = Scene3d.staticGroup("parity:static", List.mapWithIndex((i, it) -> (Int32.toString(i), it), items)) :: Nil, zIndex = 1 | base }
        else { instances = items, zIndex = 1 | base }

    /// GL の絵どうしを 0 px で比べる場面の組（同じ物を違う道で描いて、GL の中で絵が変わらないことを見る）。
    pub def glPairs(): List[(String, String)] = ("staticBatch3d", "staticBatchInstances3d") :: ("staticBatchShared3d", "staticBatchSharedInstances3d") :: Nil

    def staticBatch3d(): Scene =
        { name = "staticBatch3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, staticBatchScene(true)) :: Nil }

    def staticBatchInstances3d(): Scene =
        { name = "staticBatchInstances3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, staticBatchScene(false)) :: Nil }

    // staticBatchShared3d: 同じ形を何回も使う小さな物（同じ箱を 6 回ずつ違う tint で置いた頂点の色の物と絵つきの物・同じタイル 64 枚の床）を staticGroup に入れ、
    // 影を落とすスポットで箱の影を床に落とす。GL は使う回数 × 頂点の数が小さい形も繋ぎ（S2）、CPU はつながない。
    // staticBatchSharedInstances3d: 同じ物を instances に置く（GL もつながない）。GL どうしを 0 px で比べる。

    def staticBatchSharedItems(tex: Texture3d.Texture3d): List[Scene3d.Instance3d] =
        let material = Scene3d.texturedMaterial(Texture3d.name(tex), ShaderDoc.FilterMode.Nearest);
        let tints = c8(255, 255, 255) :: c8(255, 200, 160) :: c8(170, 210, 255) :: c8(200, 255, 170) :: c8(255, 170, 220) :: c8(230, 230, 150) :: Nil;
        let plainBox = staticBox(0.9, 1.2, 0.9, { r = 0.8, g = 0.7, b = 0.5 });
        let texturedBox = Mesh3d.withBoxUvs(0.5, staticBox(0.8, 0.8, 0.8, { r = 1.0, g = 1.0, b = 1.0 }));
        let tile = Mesh3d.fromPolygons(upQuad(-1.0, 1.0, -1.0, 1.0, 0.0, c8(200, 200, 200)) :: Nil);
        let tintAt = (k: Int32) -> List.nth(Int32.remainder(k, 6), tints) |> Option.getWithDefault(c8(255, 255, 255));
        let boxAt = (k: Int32, mesh: Mesh3d.Mesh3d, z: Float64) ->
            Scene3d.meshInstance(mesh, Mat4.mul(Mat4.translate(Vec3.v3(Int32.toFloat64(k) * 1.5 - 3.75, -1.4, z)), Mat4.rotateY(0.4 * Int32.toFloat64(k))));
        let plain = List.range(0, 6) |> List.map(k -> boxAt(k, plainBox, 8.5) |> Scene3d.withTint(tintAt(k)));
        let textured = List.range(0, 6) |> List.map(k -> boxAt(k, texturedBox, 11.0) |> Scene3d.withMaterial(material) |> Scene3d.withTint(tintAt(k + 2)));
        let tiles = List.range(0, 64) |> List.map(k ->
            Scene3d.meshInstance(tile, Mat4.translate(Vec3.v3(Int32.toFloat64(Int32.remainder(k, 8)) * 2.0 - 7.0, -2.0, Int32.toFloat64(k / 8) * 2.0 + 3.0))));
        plain ::: textured ::: tiles

    def staticBatchSharedScene(grouped: Bool): Scene3d.Scene3dCmd =
        let tex = parityTexture();
        let items = staticBatchSharedItems(tex);
        let base = { textures = tex :: Nil | shadowScene(false) };
        if (grouped) { groups = Scene3d.staticGroup("parity:shared", List.mapWithIndex((i, it) -> (Int32.toString(i), it), items)) :: Nil, instances = Nil | base }
        else { instances = items | base }

    // repeats = 3: GL は前の控えの無い集まりを 1 コマ目に仮の控え（小さな形を繋がない）で描き、次のコマに繋いだ控えへ替える（Render3d.StaticRows.quickPlannerOf）。
    def staticBatchShared3d(): Scene =
        { name = "staticBatchShared3d", via = ShotVia.ViaScreen, repeats = 3, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 80.0, y = 0.0 }, staticBatchSharedScene(true)) :: Nil }

    def staticBatchSharedInstances3d(): Scene =
        { name = "staticBatchSharedInstances3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 80.0, y = 0.0 }, staticBatchSharedScene(false)) :: Nil }

    // ── 風で揺らす材質（Scene3d.withWind → GL・WebGPU は頂点シェーダー・CPU は Scene3d.windOffsetAt）。B 段階 ──
    // 同じ草の場面を 3 つの時刻（0・0.6・1.3 秒）で横に並べる。草の板は根元（形の y = 0）が地面に付き、上ほど +x へ揺れる。
    // 草は全部同じ形と同じ材質の木: MultiMesh の草（幅 0.35）・instances の草（幅 0.7）・staticGroup の草（幅 0.35。つながずに描く）。
    // 値の違う風の材質を 1 回の draw に混ぜると、instances と staticGroup の草が同じ幅で揺れる。灰色の板は風の無い材質（揺れてはいけない）。
    // 時刻か風の値を取り違える・片方の描き手だけ揺らす・根元まで動かすと、板の上の半分（1 つの場面で数百 px）が丸ごとずれる。

    /// 根元が原点で高さ 1.2・幅 0.3 の、目の側（−Z）を向く白い板。
    def grassCard(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(-0.15, 0.0, 0.0) :: Vec3.v3(-0.15, 1.2, 0.0) :: Vec3.v3(0.15, 1.2, 0.0) :: Vec3.v3(0.15, 0.0, 0.0) :: Nil,
                              color = c8(255, 255, 255) } :: Nil)

    /// 色 c の草の材質（両面）。wind が Some なら揺らす。
    def grassMaterial(c: Color, wind: Option[Scene3d.Wind]): Scene3d.Material3d =
        let m = Scene3d.material({ name = "parity:grass", cycleRate = 0.0, bindings = Nil,
                                   out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(c), alpha = ShaderDoc.Field.Const(1.0) }) })
            |> Scene3d.withDoubleSided(true);
        match wind {
            case Some(w) => Scene3d.withWind(w, m)
            case None    => m
        }

    def windOfStrength(strength: Float64): Scene3d.Wind =
        { direction = { x = 1.0, y = 0.2 }, strength = strength, frequency = 0.5, wavelength = 3.0, weight = Scene3d.WindWeight.Height(1.2) }

    def windSwayScene(time: Float64): Scene3d.Scene3dCmd =
        let at = (x: Float64, z: Float64) -> Mat4.translate(Vec3.v3(x, -1.6, z));
        let field = MultiMesh3d.build(grassCard(), 12, i -> at(-2.2 + Int32.toFloat64(Int32.remainder(i, 4)) * 0.45, 7.0 + Int32.toFloat64(i / 4) * 0.8))
            |> MultiMesh3d.withMaterial(grassMaterial(c8(90, 200, 70), Some(windOfStrength(0.35))));
        let tall = List.range(0, 3) |> List.map(i ->
            Scene3d.meshInstance(grassCard(), at(0.1 + Int32.toFloat64(i) * 0.45, 7.4 + Int32.toFloat64(i) * 0.5))
                |> Scene3d.withMaterial(grassMaterial(c8(90, 200, 70), Some(windOfStrength(0.7)))));
        let still = Scene3d.meshInstance(grassCard(), at(-0.3, 6.6)) |> Scene3d.withMaterial(grassMaterial(c8(150, 150, 150), None));
        let grouped = List.range(0, 3) |> List.map(i ->
            (Int32.toString(i), Scene3d.meshInstance(grassCard(), at(1.6 + Int32.toFloat64(i) * 0.4, 7.2 + Int32.toFloat64(i) * 0.6))
                |> Scene3d.withMaterial(grassMaterial(c8(90, 200, 70), Some(windOfStrength(0.35))))));
        let ground = shape(upQuad(-4.0, 4.0, 5.0, 12.0, -1.6, c8(70, 50, 40)) :: Nil);
        { instances = ground :: still :: tall, multiMeshes = field :: Nil, groups = Scene3d.staticGroup("parity:wind", grouped) :: Nil, zIndex = 1, time = time,
          environment = { ambient = c8(255, 255, 255), hemisphere = 0.0, toonSteps = 0, fog = None, background = Some(c8(10, 10, 30)) }
          | Scene3d.scene(flatCamera(), { x = 104.0, y = 180.0 }) }

    def windSway3d(): Scene =
        { name = "windSway3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, windSwayScene(0.0)) ::
            Render.scene3d({ x = 108.0, y = 0.0 }, windSwayScene(0.6)) ::
            Render.scene3d({ x = 216.0, y = 0.0 }, windSwayScene(1.3)) :: Nil }

    /// 流れる法線マップ（Scene3d.withNormalLayers）の板 1 枚の場面。time = 場面の時刻・a と b = 2 通り（b が None なら 1 通り）。
    def normalLayersScene(time: Float64, a: Scene3d.NormalLayer, b: Option[Scene3d.NormalLayer]): Scene3d.Scene3dCmd =
        let tex = bumpTexture();
        let material = Scene3d.material({ name = "parity_normal_layers3d", cycleRate = 0.0, bindings = Nil,
                                          out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(c8(220, 220, 220)), alpha = ShaderDoc.Field.Const(1.0) }) })
            |> Scene3d.withNormalLayers(Texture3d.name(tex), a, b);
        let plate = Scene3d.meshInstance(texturedQuad(-4.0, 4.0, -6.0, 6.0, 10.0, 0.0, 2.0), Mat4.identity()) |> Scene3d.withMaterial(material);
        let light = { position = Vec3.v3(-7.0, 1.0, 8.0), color = c8(255, 255, 255), intensity = 1.2, range = 20.0 };
        let base = flatScene({ x = 104.0, y = 180.0 }, 1, plate :: Nil, Nil);
        { textures = tex :: Nil, pointLights = light :: Nil, time = time, environment = { ambient = c8(40, 40, 40) | base#environment } | base }

    /// 不透明の写しの場面の部品。pond = 水の板・slope = 水の下の坂・floor = 床。
    type alias CopyParts = { tex = Texture3d.Texture3d, wall = Scene3d.Instance3d, floor = Scene3d.Instance3d, slope = Scene3d.Instance3d, pond = Scene3d.Instance3d,
                             pane = Scene3d.Instance3d, plume = Scene3d.Instance3d }

    def opaqueCopyParts(): CopyParts =
        let tex = bumpTexture();
        let none = ShaderDoc.Field.Const(0.0);
        let behind = (c: ShaderDoc.TexChan, k: Float64) -> ShaderDoc.Field.SceneColor({ chan = c, refraction = k, dx = none, dy = none });
        let fill = (name: String, shade: ShaderDoc.Shade, alpha: ShaderDoc.Field) ->
            Scene3d.material({ name = name, cycleRate = 0.0, bindings = Nil, out = ShaderDoc.Out.Fill({ shade = shade, alpha = alpha }) });
        let glass = fill("parity_copy_glass", ShaderDoc.Shade.Solid(c8(10, 10, 10)), ShaderDoc.Field.Const(1.0))
            |> Scene3d.withNormalMap({ texture = Texture3d.name(tex), strength = 1.0 })
            |> Scene3d.withEmission(ShaderDoc.Shade.Rgb({ r = behind(ShaderDoc.TexChan.R, 0.12), g = behind(ShaderDoc.TexChan.G, 0.12), b = behind(ShaderDoc.TexChan.B, 0.12) }));
        let edge = ShaderDoc.Field.Smoothstep({ lo = 0.0, hi = 0.8, of = ShaderDoc.Field.SceneDepthDifference({ vertical = false }) });
        let smoke = fill("parity_copy_smoke", ShaderDoc.Shade.Solid(c8(230, 230, 230)), ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = ShaderDoc.Field.Const(0.85), b = edge }))
            |> Scene3d.withAlphaBlend(true);
        let depthTint = ShaderDoc.Field.Smoothstep({ lo = 0.0, hi = 6.0, of = ShaderDoc.Field.SceneDepthDifference({ vertical = false }) });
        let scale = (f: ShaderDoc.Field, k: Float64) -> ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = f, b = ShaderDoc.Field.Const(k) });
        let water = fill("parity_copy_water", ShaderDoc.Shade.Solid(c8(0, 0, 0)), ShaderDoc.Field.Const(1.0))
            |> Scene3d.withEmission(ShaderDoc.Shade.Rgb({ r = scale(behind(ShaderDoc.TexChan.R, 0.0), 0.6), g = scale(behind(ShaderDoc.TexChan.G, 0.0), 0.8),
                                                         b = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Add, a = scale(behind(ShaderDoc.TexChan.B, 0.0), 0.9), b = scale(depthTint, 0.25) }) }));
        let cell = (i: Int32, j: Int32) -> facingQuad(-6.0 + 2.0 * Int32.toFloat64(i), -4.0 + 2.0 * Int32.toFloat64(i), -4.0 + 2.0 * Int32.toFloat64(j), -2.0 + 2.0 * Int32.toFloat64(j), 20.0,
                                                      if (Int32.remainder(i + j, 2) == 0) c8(230, 230, 230) else c8(40, 60, 160));
        let wall = shape(List.range(0, 6) |> List.flatMap(i -> List.range(0, 4) |> List.map(j -> cell(i, j))));
        let flat = (x0: Float64, x1: Float64, y: Float64, z0: Float64, z1: Float64) ->
            Mesh3d.fromPolygons({ points = Vec3.v3(x0, y, z0) :: Vec3.v3(x0, y, z1) :: Vec3.v3(x1, y, z1) :: Vec3.v3(x1, y, z0) :: Nil, color = c8(255, 255, 255) } :: Nil);
        let floor = Scene3d.meshInstance(flat(0.5, 6.0, -3.0, 6.0, 20.0), Mat4.identity())
            |> Scene3d.withMaterial(fill("parity_copy_floor", ShaderDoc.Shade.Solid(c8(150, 120, 80)), ShaderDoc.Field.Const(1.0)) |> Scene3d.withDoubleSided(true));
        let slope = Scene3d.meshInstance(Mesh3d.fromPolygons({ points = Vec3.v3(-6.0, -3.5, 8.0) :: Vec3.v3(-6.0, -1.0, 18.0) :: Vec3.v3(-1.0, -1.0, 18.0) :: Vec3.v3(-1.0, -3.5, 8.0) :: Nil, color = c8(160, 140, 90) } :: Nil), Mat4.identity())
            |> Scene3d.withMaterial(fill("parity_copy_slope", ShaderDoc.Shade.Solid(c8(160, 140, 90)), ShaderDoc.Field.Const(1.0)) |> Scene3d.withDoubleSided(true));
        let pond = Scene3d.meshInstance(flat(-6.0, -1.0, -2.2, 8.0, 18.0), Mat4.identity()) |> Scene3d.withMaterial(water |> Scene3d.withDoubleSided(true));
        let pane = Scene3d.meshInstance(texturedQuad(-4.0, -0.5, -2.2, 2.2, 12.0, 0.0, 2.0), Mat4.identity()) |> Scene3d.withMaterial(glass);
        let plume = Scene3d.meshInstance(Mesh3d.fromPolygons(facingQuad(1.5, 5.5, -4.0, 0.5, 14.0, c8(255, 255, 255)) :: Nil), Mat4.identity()) |> Scene3d.withMaterial(smoke);
        { tex = tex, wall = wall, floor = floor, slope = slope, pond = pond, pane = pane, plume = plume }

    def copyScene(parts: CopyParts, loose: List[Scene3d.Instance3d], groups: List[Scene3d.StaticGroup]): Scene3d.Scene3dCmd =
        let base = flatScene({ x = 240.0, y = 140.0 }, 1, loose, Nil);
        { textures = parts#tex :: Nil, groups = groups, environment = { ambient = c8(255, 255, 255) | base#environment } | base }

    /// 不透明の写しを読む材質の場面: 市松の壁の前に SceneColor で歪めるガラスの板・床に刺さる煙の板（床との距離で縁を薄くする）・坂の岸の水の板。
    def opaqueCopy3d(): Scene =
        let parts = opaqueCopyParts();
        { name = "opaqueCopy3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, copyScene(parts, parts#wall :: parts#floor :: parts#slope :: parts#pond :: parts#pane :: parts#plume :: Nil, Nil)) :: Nil }

    /// opaqueCopy3d の水・坂・床を staticGroup に入れた場面（持ち越した行のうち写しを読む水は写しの後に描き、読まない坂と床は写しの前に描く）。
    def opaqueCopyStatic3d(): Scene =
        let parts = opaqueCopyParts();
        let group = Scene3d.staticGroup("parity:copy", ("pond", parts#pond) :: ("slope", parts#slope) :: ("floor", parts#floor) :: Nil);
        { name = "opaqueCopyStatic3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, copyScene(parts, parts#wall :: parts#pane :: parts#plume :: Nil, group :: Nil)) :: Nil }

    /// 写しを読む物が全部 staticGroup の中にある場面（opaqueCopyStatic3d からガラスと煙を外した形。窓へ直に描くので、持ち越した行だけで写しを作る道を通る）。
    def opaqueCopyStaticOnly3d(): Scene =
        let parts = opaqueCopyParts();
        let group = Scene3d.staticGroup("parity:copy", ("pond", parts#pond) :: ("slope", parts#slope) :: ("floor", parts#floor) :: Nil);
        { name = "opaqueCopyStaticOnly3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, copyScene(parts, parts#wall :: Nil, group :: Nil)) :: Nil }

    /// opaqueCopy3d の場面を 4 標本の Pass へ描き、窓へ貼る場面（標本つきの色と深度から写しを作る）。
    def opaqueCopyMsaa3d(): Scene =
        let parts = opaqueCopyParts();
        let p: Render.Pass = { name = "copyMsaaP", clear = RenderTarget.LoadOp.Clear(c8(0, 0, 0)), items =
            Render.scene3d({ x = 40.0, y = 20.0 }, copyScene(parts, parts#wall :: parts#floor :: parts#slope :: parts#pond :: parts#pane :: parts#plume :: Nil, Nil)) :: Nil };
        { name = "opaqueCopyMsaa3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map#{ "copyMsaaP" => RenderTarget.withMsaa(4, RenderTarget.windowDescriptor()) },
          exact = false, passes = p :: Nil, items =
            Render.shaderFill(passthroughSpec("copyMsaaP"), { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } }, 0.0, 1) :: Nil }

    /// 水の下の坂と、水の脇の床に貼ったデカール（写しの前に描くので、水越しにも見える）。
    def opaqueCopyDecal3d(): Scene =
        let parts = opaqueCopyParts();
        let v = Vec3.v3;
        let red = Scene3d.material({ name = "parity_copy_decal", cycleRate = 0.0, bindings = Nil,
                                     out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(c8(230, 40, 40)), alpha = ShaderDoc.Field.Const(0.9) }) });
        let slope = parts#slope |> Scene3d.withName("slope");
        let floor = parts#floor |> Scene3d.withName("floor");
        let decals =
            { size = v(3.0, 3.0, 3.0), angleCutoff = 80.0 | Decal3d.decal(red, v(-3.5, -3.0, 10.0), v(0.0, 0.970, -0.243)) }
            :: { size = v(2.5, 2.5, 2.5), angleCutoff = 80.0 | Decal3d.decal(red, v(3.0, -3.0, 12.0), v(0.0, 1.0, 0.0)) } :: Nil;
        let targets = slope :: floor :: Nil;
        let loose = parts#wall :: parts#pond :: parts#pane :: parts#plume :: targets ::: Decal3d.buildInstances(decals, targets);
        { name = "opaqueCopyDecal3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, copyScene(parts, loose, Nil)) :: Nil }

    /// 映り込みを ScreenSpace にした濡れた床の材質（roughness 0.1・金属でない）。
    def wetFloorMaterial(): Scene3d.Material3d =
        Scene3d.material({ name = "parity_wet_floor", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(c8(40, 44, 56)), alpha = ShaderDoc.Field.Const(1.0) }) })
            |> Scene3d.withMetallicRoughness(0.0, 0.1)
            |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace)

    /// 濡れた床の上に色の違う柱 3 本と光る箱 1 つを置いた場面。pitch = 目の下向きの角度（0 で水平・低い角度）。
    def screenReflectionScene(pitch: Float64, size: Vec2.Vec2): Scene3d.Scene3dCmd =
        let floor = Scene3d.meshInstance(Mesh3d.fromPolygons(upQuad(-9.0, 9.0, 4.0, 27.3, -2.0, c8(255, 255, 255)) :: Nil), Mat4.identity()) |> Scene3d.withMaterial(wetFloorMaterial());
        let pillar = (x: Float64, color: Color) -> shape(boxOf(Vec3.v3(x - 0.6, -2.0, 12.0), Vec3.v3(x + 0.6, 2.0, 13.2), color));
        let glow = shape(boxOf(Vec3.v3(4.6, -2.0, 9.0), Vec3.v3(5.8, -0.8, 10.2), c8(255, 236, 140)));
        let base = flatScene(size, 1, floor :: pillar(-3.0, c8(220, 40, 40)) :: pillar(0.0, c8(40, 200, 70)) :: pillar(3.0, c8(50, 90, 230)) :: glow :: Nil, Nil);
        let camera = { eye = Vec3.v3(0.0, -0.3, 0.0), pitch = pitch | flatCamera() };
        { camera = camera, environment = { ambient = c8(200, 200, 200) | base#environment } | base }

    /// 画面の上の映り込み（Scene3d.withReflections）: 左は水平に近い低い角度・右は上からの角度。柱と光る箱が床に映る。
    def screenReflection3d(): Scene =
        { name = "screenReflection3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, screenReflectionScene(0.0, { x = 104.0, y = 140.0 })) ::
            Render.scene3d({ x = 108.0, y = 0.0 }, screenReflectionScene(0.35, { x = 104.0, y = 140.0 })) :: Nil }

    /// 粗い床の映り込みのにじみ（左は粗さ 0.2・右は 0.24）。柱の根元はくっきり、離れるほど広くにじむ。
    def screenReflectionRough3d(): Scene =
        let size = { x = 155.0, y = 179.0 };
        let base = screenReflectionScene(0.1, size);
        let floor = (roughness: Float64) -> Scene3d.meshInstance(Mesh3d.fromPolygons(upQuad(-9.0, 9.0, 4.0, 27.3, -2.0, c8(255, 255, 255)) :: Nil), Mat4.identity())
            |> Scene3d.withMaterial(wetFloorMaterial() |> Scene3d.withMetallicRoughness(0.0, roughness));
        let half = (roughness: Float64) -> { instances = floor(roughness) :: List.drop(1, base#instances) | base };
        { name = "screenReflectionRough3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 2.0, y = 0.0 }, half(0.2)) :: Render.scene3d({ x = 162.0, y = 0.0 }, half(0.24)) :: Nil }

    /// 床と柱の全部が映り込みを辿る場面（柱は写しの前に環境マップ版で描くので床に映る）。柱は左から、置いた物・staticGroup・MultiMesh（2 体）・縁を抜いた cutout。
    def mutualReflectionScene(size: Vec2.Vec2): Scene3d.Scene3dCmd =
        let base = screenReflectionScene(0.2, size);
        let floor = Scene3d.meshInstance(Mesh3d.fromPolygons(upQuad(-9.0, 9.0, 4.0, 27.3, -2.0, c8(255, 255, 255)) :: Nil), Mat4.identity()) |> Scene3d.withMaterial(wetFloorMaterial());
        let glossy = (name: String, color: Color) -> Scene3d.material({ name = name, cycleRate = 0.0, bindings = Nil,
                out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(color), alpha = ShaderDoc.Field.Const(1.0) }) })
            |> Scene3d.withMetallicRoughness(0.0, 0.1) |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace);
        let box = (x: Float64) -> boxOf(Vec3.v3(x - 0.6, -2.0, 12.0), Vec3.v3(x + 0.6, 2.0, 13.2), c8(255, 255, 255));
        let loose = shape(box(-3.6)) |> Scene3d.withMaterial(glossy("parity_mutual_red", c8(220, 40, 40)));
        let grouped = shape(box(-1.4)) |> Scene3d.withMaterial(glossy("parity_mutual_green", c8(40, 200, 70)));
        let crowd = MultiMesh3d.build(Mesh3d.fromPolygons(box(0.0)), 2, i -> Mat4.translate(Vec3.v3(0.8 + 1.5 * Int32.toFloat64(i), 0.0, 0.0)))
            |> MultiMesh3d.withMaterial(glossy("parity_mutual_blue", c8(50, 90, 230)));
        let cut = shape(box(4.6)) |> Scene3d.withMaterial(glossy("parity_mutual_yellow", c8(230, 200, 60)) |> Scene3d.withCutout(true) |> Scene3d.withDoubleSided(true));
        { instances = floor :: loose :: cut :: Nil, multiMeshes = crowd :: Nil, groups = Scene3d.staticGroup("parity:mutual", ("green", grouped) :: Nil) :: Nil | base }

    /// 映り込みを持つ物どうしの映り込み。
    def screenReflectionMutual3d(): Scene =
        { name = "screenReflectionMutual3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, mutualReflectionScene({ x = 160.0, y = 120.0 })) :: Nil }

    /// 床と物の全部が映り込みを辿り、頂点と抜きの版が 1 つずつ違う場面。左から、縞で抜いた cutout・骨つきの板・風で揺れる板・網目の透過・2 つを 1 つの形につなぐ staticGroup。
    /// 描き直しが写しの前の深度と合わないと、その版の面に環境マップの映り込みが残る。
    def mutualVersionsScene(size: Vec2.Vec2): Scene3d.Scene3dCmd =
        let base = screenReflectionScene(0.2, size);
        let floor = Scene3d.meshInstance(Mesh3d.fromPolygons(upQuad(-9.0, 9.0, 4.0, 27.3, -2.0, c8(255, 255, 255)) :: Nil), Mat4.identity()) |> Scene3d.withMaterial(wetFloorMaterial());
        let glossy = (name: String, color: Color, alpha: ShaderDoc.Field) -> Scene3d.material({ name = name, cycleRate = 0.0, bindings = Nil,
                out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(color), alpha = alpha }) })
            |> Scene3d.withMetallicRoughness(0.0, 0.1) |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace);
        let solid = ShaderDoc.Field.Const(1.0);
        let box = (x: Float64) -> shape(boxOf(Vec3.v3(x - 0.5, -2.0, 12.0), Vec3.v3(x + 0.5, 2.0, 13.0), c8(255, 255, 255)));
        let cut = box(-4.4) |> Scene3d.withMaterial(glossy("parity_versions_cut", c8(230, 200, 60), worldStripe(ShaderDoc.Axis3.Y)) |> Scene3d.withCutout(true) |> Scene3d.withDoubleSided(true));
        let skinned = Scene3d.meshInstance(skinPlate(), Mat4.translate(Vec3.v3(-2.2, 1.0, 2.0))) |> Scene3d.withPose(skinBendPose(0.3))
            |> Scene3d.withMaterial(glossy("parity_versions_skin", c8(220, 40, 40), solid));
        let swaying = box(0.0) |> Scene3d.withMaterial(glossy("parity_versions_wind", c8(40, 200, 70), solid) |> Scene3d.withWind(windOfStrength(0.35)));
        let faded = box(2.0) |> Scene3d.withMaterial(glossy("parity_versions_fade", c8(200, 90, 220), solid)) |> Scene3d.withDitherOpacity(0.5);
        let pair = (k: Int32) -> (Int32.toString(k), box(3.8 + 1.4 * Int32.toFloat64(k)) |> Scene3d.withMaterial(glossy("parity_versions_group", c8(50, 90, 230), solid)));
        { instances = floor :: cut :: skinned :: swaying :: faded :: Nil, groups = Scene3d.staticGroup("parity:versions", pair(0) :: pair(1) :: Nil) :: Nil, time = 0.6 | base }

    /// 頂点と抜きの版ごとの描き直し。左は標本なし・右は 4 標本の Pass。
    def screenReflectionVersions3d(): Scene =
        let p: Render.Pass = { name = "versionsMsaaP", clear = RenderTarget.LoadOp.Clear(c8(0, 0, 0)), items =
            Render.scene3d({ x = 162.0, y = 30.0 }, mutualVersionsScene({ x = 156.0, y = 117.0 })) :: Nil };
        { name = "screenReflectionVersions3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map#{ "versionsMsaaP" => RenderTarget.withMsaa(4, RenderTarget.windowDescriptor()) },
          exact = false, passes = p :: Nil, items =
            Render.shaderFill(passthroughSpec("versionsMsaaP"), { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } }, 0.0, 1)
                :: Render.scene3d({ x = 2.0, y = 30.0 }, mutualVersionsScene({ x = 156.0, y = 117.0 })) :: Nil }

    /// screenReflectionMutual3d を 4 標本の Pass へ描いて貼る場面（描き直しが標本ごとの深度と合わないと、物の縁か面に穴が開く）。
    def screenReflectionMutualMsaa3d(): Scene =
        let p: Render.Pass = { name = "mutualMsaaP", clear = RenderTarget.LoadOp.Clear(c8(0, 0, 0)), items =
            Render.scene3d({ x = 40.0, y = 20.0 }, mutualReflectionScene({ x = 160.0, y = 120.0 })) :: Nil };
        { name = "screenReflectionMutualMsaa3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map#{ "mutualMsaaP" => RenderTarget.withMsaa(4, RenderTarget.windowDescriptor()) },
          exact = false, passes = p :: Nil, items =
            Render.shaderFill(passthroughSpec("mutualMsaaP"), { position = { x = 0.0, y = 0.0 }, size = { x = designW(), y = designH() } }, 0.0, 1) :: Nil }

    /// 写しの 2 段目: 床（映り込みだけを読む）と、その脇の水（奥が透ける）と、床に貼ったデカール 1 枚。水の屈折の縁には床が写り、デカールは床の映り込みには入らない。
    def opaqueCopyTwoStage3d(): Scene =
        let parts = opaqueCopyParts();
        let v = Vec3.v3;
        let flat = Mesh3d.fromPolygons({ points = v(0.5, -3.0, 6.0) :: v(0.5, -3.0, 20.0) :: v(6.0, -3.0, 20.0) :: v(6.0, -3.0, 6.0) :: Nil, color = c8(255, 255, 255) } :: Nil);
        let wet = Scene3d.meshInstance(flat, Mat4.identity()) |> Scene3d.withMaterial(wetFloorMaterial() |> Scene3d.withDoubleSided(true)) |> Scene3d.withName("wet");
        let red = Scene3d.material({ name = "parity_two_stage_decal", cycleRate = 0.0, bindings = Nil,
                                     out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(c8(230, 40, 40)), alpha = ShaderDoc.Field.Const(0.9) }) });
        let decals = { size = v(2.5, 2.5, 2.5), angleCutoff = 80.0 | Decal3d.decal(red, v(3.0, -3.0, 12.0), v(0.0, 1.0, 0.0)) } :: Nil;
        let loose = parts#wall :: parts#slope :: parts#pond :: wet :: Decal3d.buildInstances(decals, wet :: Nil);
        { name = "opaqueCopyTwoStage3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, copyScene(parts, loose, Nil)) :: Nil }

    /// レンズシフトのあるカメラ（射影の [2][0]・[2][1] が 0 でない）で写しを読む場面: opaqueCopy3d のガラス・煙・水に、opaqueCopyTwoStage3d の映り込みだけを読む床を足す。
    /// 写しの距離（目からの直線の距離）を戻す式がシフトを略すと、煙の床際の薄まり・水の奥の青み・床の映り込みの当たりが画面の片側でずれる。
    def opaqueCopyLensShift3d(): Scene =
        let parts = opaqueCopyParts();
        let v = Vec3.v3;
        let flat = Mesh3d.fromPolygons({ points = v(0.5, -3.0, 6.0) :: v(0.5, -3.0, 20.0) :: v(6.0, -3.0, 20.0) :: v(6.0, -3.0, 6.0) :: Nil, color = c8(255, 255, 255) } :: Nil);
        let wet = Scene3d.meshInstance(flat, Mat4.identity()) |> Scene3d.withMaterial(wetFloorMaterial() |> Scene3d.withDoubleSided(true));
        let base = copyScene(parts, parts#wall :: parts#slope :: parts#pond :: wet :: parts#pane :: parts#plume :: Nil, Nil);
        let camera = { lensShift = Vec2.v2(0.12, -0.08) | base#camera };
        { name = "opaqueCopyLensShift3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, { camera = camera | base }) :: Nil }

    /// 水の板（Water3d.material の既定値）: 市松の壁の前に、坂の岸（縁に泡）・水を貫く柱・水の中の底。pitch = 目の下向きの角度（0 は水平に近い低い角度）。
    def waterScene(pitch: Float64, size: Vec2.Vec2, look: { refraction = Float64, foamWidth = Float64 }): Scene3d.Scene3dCmd =
        let tex = bumpTexture();
        let v = Vec3.v3;
        let wall = shape(List.range(0, 6) |> List.flatMap(i -> List.range(0, 4) |> List.map(j ->
            facingQuad(-6.0 + 2.0 * Int32.toFloat64(i), -4.0 + 2.0 * Int32.toFloat64(i), -4.0 + 2.0 * Int32.toFloat64(j), -2.0 + 2.0 * Int32.toFloat64(j), 20.0,
                       if (Int32.remainder(i + j, 2) == 0) c8(230, 230, 230) else c8(40, 60, 160)))));
        let slope = shape({ points = v(-12.0, -6.0, 2.0) :: v(-12.0, -1.0, 18.0) :: v(12.0, -1.0, 18.0) :: v(12.0, -6.0, 2.0) :: Nil, color = c8(160, 140, 90) } :: Nil);
        let pillar = shape(boxOf(v(-1.0, -5.0, 11.0), v(-0.2, 0.0, 11.8), c8(200, 80, 60)));
        let surface = match Mesh3d.fromTexturedPolygons({ points = v(-12.0, -2.2, 2.0) :: v(-12.0, -2.2, 18.0) :: v(12.0, -2.2, 18.0) :: v(12.0, -2.2, 2.0) :: Nil,
                                                          uvs = { x = 0.0, y = 0.0 } :: { x = 0.0, y = 1.0 } :: { x = 1.0, y = 1.0 } :: { x = 1.0, y = 0.0 } :: Nil,
                                                          color = c8(255, 255, 255) } :: Nil) {
            case Ok(mesh) => mesh
            case Err(e)   => bug!(e)
        };
        let settings = { normalTexture = Texture3d.name(tex), refraction = look#refraction, foamWidth = look#foamWidth | Water3d.defaults() };
        let water = Scene3d.meshInstance(surface, Mat4.identity()) |> Scene3d.withMaterial(Water3d.material(settings) |> Scene3d.withDoubleSided(true));
        let lamp = { position = v(1.0, 1.5, 11.0), color = c8(255, 220, 160), intensity = 1.6, range = 30.0 };
        let base = flatScene(size, 1, wall :: slope :: pillar :: water :: Nil, Nil);
        let camera = { eye = v(0.0, -0.3, 0.0), pitch = pitch | flatCamera() };
        { camera = camera, textures = tex :: Nil, pointLights = lamp :: Nil, time = 2.0, environment = { ambient = c8(90, 100, 120) | base#environment } | base }

    /// 水のプリセット（Water3d.material）: 左は水平に近い低い角度・右は上からの角度。底が透け、岸と柱に泡が立ち、灯りと柱が映る。
    def water3d(): Scene =
        { name = "water3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, waterScene(0.0, { x = 104.0, y = 140.0 }, defaultLook())) ::
            Render.scene3d({ x = 108.0, y = 0.0 }, waterScene(0.35, { x = 104.0, y = 140.0 }, defaultLook())) :: Nil }

    def defaultLook(): { refraction = Float64, foamWidth = Float64 } =
        { refraction = Water3d.defaults()#refraction, foamWidth = Water3d.defaults()#foamWidth }

    /// 屈折（refraction 0）と泡（foamWidth 0）を切った水。ずらした先の標本と泡の縁が無いので、透けの式（指数・Fresnel・反射）だけで GL と CPU を突き合わせる。
    def water3dFlat(): Scene =
        let flat = { refraction = 0.0, foamWidth = 0.0 };
        { name = "water3dFlat", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, waterScene(0.0, { x = 104.0, y = 140.0 }, flat)) ::
            Render.scene3d({ x = 108.0, y = 0.0 }, waterScene(0.35, { x = 104.0, y = 140.0 }, flat)) :: Nil }

    /// 夕焼けの空の太陽（Scene3d.withSkySun）と、それを映す海（Water3d.material・Reflections.ScreenSpace）。太陽の向きは DirectionalLight と同じ値。
    /// sun = 太陽の値・pitch = 目の下向きの角度。海の照り返しは太陽の鏡面（GGX）・円盤は写しで当たらない所の空の映り込み。
    def skySunScene(sun: Scene3d.SkySun, pitch: Float64, size: Vec2.Vec2): Scene3d.Scene3dCmd =
        let tex = bumpTexture();
        let v = Vec3.v3;
        let surface = match Mesh3d.fromTexturedPolygons({ points = v(-60.0, -2.0, 1.0) :: v(-60.0, -2.0, 95.0) :: v(60.0, -2.0, 95.0) :: v(60.0, -2.0, 1.0) :: Nil,
                                                          uvs = { x = 0.0, y = 0.0 } :: { x = 0.0, y = 8.0 } :: { x = 8.0, y = 8.0 } :: { x = 8.0, y = 0.0 } :: Nil,
                                                          color = c8(255, 255, 255) } :: Nil) {
            case Ok(mesh) => mesh
            case Err(e)   => bug!(e)
        };
        let settings = { normalTexture = Texture3d.name(tex), shallowColor = { r = 0.10, g = 0.32, b = 0.38 }, deepColor = { r = 0.02, g = 0.08, b = 0.16 },
                         roughness = 0.07, foamWidth = 0.0 | Water3d.defaults() };
        let sea = Scene3d.meshInstance(surface, Mat4.identity()) |> Scene3d.withMaterial(Water3d.material(settings));
        let rock = shape(boxOf(v(3.0, -2.5, 30.0), v(6.0, 1.5, 33.0), c8(70, 50, 45)));
        let sky = Scene3d.gradientSky(c8(40, 50, 110), c8(250, 150, 90), c8(30, 30, 50)) |> Scene3d.withSkyCurve(0.6) |> Scene3d.withSkySun(sun);
        let light = { color = c8(255, 170, 110), intensity = 1.5 | Scene3d.directionalLight(sun#direction) };
        let base = flatScene(size, 1, sea :: rock :: Nil, Nil);
        { camera = { pitch = pitch | flatCamera() }, textures = tex :: Nil, sky = Some(sky), directionalLight = Some(light), time = 1.0,
          environment = { ambient = c8(70, 60, 80), background = None | base#environment } | base }

    /// 夕焼けの空の太陽: 左は低い太陽（円盤 4 度）と海の照り返し・右は円盤を小さく、にじみを広く強くした太陽。
    /// 円盤の向き（−direction）を取り違えると円盤とにじみが画面の外か別の所に出て、空の帯の数千 px が違う。
    def skySun3d(): Scene =
        let low = { angularDiameter = 4.0 | Scene3d.skySun(Vec3.v3(0.15, -0.12, -1.0)) };
        let wide = { angularDiameter = 1.5, glow = 1.2, glowSpread = 25.0 | Scene3d.skySun(Vec3.v3(-0.2, -0.2, -1.0)) };
        { name = "skySun3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, skySunScene(low, 0.04, { x = 156.0, y = 140.0 })) ::
            Render.scene3d({ x = 160.0, y = 0.0 }, skySunScene(wide, 0.0, { x = 156.0, y = 140.0 })) :: Nil }

    /// y = -2 の水平な格子（x は -30..30・z は 2..62 を n × n の升に割る。uv は升ごとに 0..1 を 6 回繰り返す形）。波で揺らす板。
    def seaGrid(n: Int32): Mesh3d.Mesh3d =
        let v = Vec3.v3;
        let step = 60.0 / Int32.toFloat64(n);
        let uvStep = 6.0 / Int32.toFloat64(n);
        let quad = (i: Int32, j: Int32) -> {
            let (x0, z0) = (-30.0 + step * Int32.toFloat64(i), 2.0 + step * Int32.toFloat64(j));
            let (u0, w0) = (uvStep * Int32.toFloat64(i), uvStep * Int32.toFloat64(j));
            { points = v(x0, -2.0, z0) :: v(x0, -2.0, z0 + step) :: v(x0 + step, -2.0, z0 + step) :: v(x0 + step, -2.0, z0) :: Nil,
              uvs = { x = u0, y = w0 } :: { x = u0, y = w0 + uvStep } :: { x = u0 + uvStep, y = w0 + uvStep } :: { x = u0 + uvStep, y = w0 } :: Nil,
              color = c8(255, 255, 255) }
        };
        match Mesh3d.fromTexturedPolygons(List.range(0, n) |> List.flatMap(i -> List.range(0, n) |> List.map(j -> quad(i, j)))) {
            case Ok(mesh) => mesh
            case Err(e)   => bug!(e)
        }

    /// Gerstner 波の海（Scene3d.withWaves）を夕焼けの空の太陽の下で。time = 場面の時刻・chop = とがり。
    def wavesScene(time: Float64, chop: Float64, size: Vec2.Vec2): Scene3d.Scene3dCmd =
        let tex = bumpTexture();
        let settings = { normalTexture = Texture3d.name(tex), shallowColor = { r = 0.10, g = 0.32, b = 0.38 }, deepColor = { r = 0.02, g = 0.08, b = 0.16 },
                         roughness = 0.07, foamWidth = 0.0, flowA = { strength = 0.25 | Water3d.defaults()#flowA }, flowB = { strength = 0.15 | Water3d.defaults()#flowB } | Water3d.defaults() };
        let waves = { direction = { x = 0.3, y = -1.0 }, choppiness = chop | Scene3d.waves(9.0, 0.35) };
        let sea = Scene3d.meshInstance(seaGrid(60), Mat4.identity()) |> Scene3d.withMaterial(Water3d.material(settings) |> Scene3d.withWaves(waves));
        let sun = { angularDiameter = 4.0 | Scene3d.skySun(Vec3.v3(0.15, -0.16, -1.0)) };
        let sky = Scene3d.gradientSky(c8(40, 50, 110), c8(250, 150, 90), c8(30, 30, 50)) |> Scene3d.withSkyCurve(0.6) |> Scene3d.withSkySun(sun);
        let light = { color = c8(255, 170, 110), intensity = 1.5 | Scene3d.directionalLight(sun#direction) };
        let base = flatScene(size, 1, sea :: Nil, Nil);
        { camera = { eye = Vec3.v3(0.0, 0.5, 0.0), pitch = 0.12 | flatCamera() }, textures = tex :: Nil, sky = Some(sky), directionalLight = Some(light), time = time,
          environment = { ambient = c8(70, 60, 80), background = None | base#environment } | base }

    /// Gerstner 波（Scene3d.withWaves）: 左と真ん中は同じ波の時刻 0 と 1.7・右はとがり 0（横に動かない sin の波）。
    /// 頂点を動かす式か法線の式を片方だけ取り違えると、海の面の全体の明暗の縞（数千 px）がずれる。
    def waves3d(): Scene =
        { name = "waves3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, wavesScene(0.0, 1.0, { x = 104.0, y = 140.0 })) ::
            Render.scene3d({ x = 108.0, y = 0.0 }, wavesScene(1.7, 1.0, { x = 104.0, y = 140.0 })) ::
            Render.scene3d({ x = 216.0, y = 0.0 }, wavesScene(1.7, 0.0, { x = 104.0, y = 140.0 })) :: Nil }

    /// 波の頂の泡（Water3d の waves と crestFoam・ShaderDoc の PositionOffset）の海を夕焼けの空の下で。time = 場面の時刻。
    def crestFoamScene(time: Float64, size: Vec2.Vec2): Scene3d.Scene3dCmd =
        let tex = bumpTexture();
        let settings = { normalTexture = Texture3d.name(tex), shallowColor = { r = 0.10, g = 0.32, b = 0.38 }, deepColor = { r = 0.02, g = 0.08, b = 0.16 },
                         roughness = 0.07, foamWidth = 0.0, flowA = { strength = 0.2 | Water3d.defaults()#flowA }, flowB = { strength = 0.1 | Water3d.defaults()#flowB },
                         waves = { direction = { x = 0.3, y = -1.0 } | Scene3d.waves(9.0, 0.45) }, crestFoam = 0.9, crestStart = 0.3 | Water3d.defaults() };
        let sea = Scene3d.meshInstance(seaGrid(60), Mat4.identity()) |> Scene3d.withMaterial(Water3d.material(settings));
        let base = wavesScene(time, 1.0, size);
        { instances = sea :: Nil | base }

    /// 波の頂の泡: 時刻 0 と 1.7 の海。泡は頂点を動かした高さ（PositionOffset の Y）で決まり、GL は varying・CPU は頂点の欄で同じ値を読む。
    /// 高さの読みを取り違えると、泡の縞（山の列）の位置か濃さが海の全体でずれる。
    def waveCrestFoam3d(): Scene =
        { name = "waveCrestFoam3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, crestFoamScene(0.0, { x = 156.0, y = 140.0 })) ::
            Render.scene3d({ x = 160.0, y = 0.0 }, crestFoamScene(1.7, { x = 156.0, y = 140.0 })) :: Nil }

    /// 同じ 1 枚の絵を 2 通りの倍率と流れで重ねる板（時刻 0・3.7）と、1 通りを倍率 3 で流す板（時刻 1.3）。
    def normalLayers3d(): Scene =
        let first = { strength = 1.0, tiling = 1.0, scroll = { x = 0.2, y = -0.1 } };
        let second = { strength = 0.6, tiling = 2.5, scroll = { x = -0.15, y = 0.1 } };
        { name = "normalLayers3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 0.0, y = 0.0 }, normalLayersScene(0.0, first, Some(second))) ::
            Render.scene3d({ x = 108.0, y = 0.0 }, normalLayersScene(3.7, first, Some(second))) ::
            Render.scene3d({ x = 216.0, y = 0.0 }, normalLayersScene(1.3, { tiling = 3.0, scroll = { x = 0.05, y = 0.0 } | first }, None)) :: Nil }

    // ── 中身の違う形・材質・絵が同じ鍵になる場面（make hash-collide-check は鍵を下位 4 bit に絞るので、18 個の中で必ずぶつかる）。B 段階 ──
    // 上から: 頂点の色の違う 18 枚の形（材質なし）・同じ形に色の木の違う 18 個の材質・同じ形に色の違う 18 枚の絵・
    // staticGroup の中で材質 18 個に 2 枚ずつ（1 回しか使わない形をつなぐ単位）。鍵で引き当てた後に確かめないと、ぶつかった列の板が隣の色で描かれる。
    def collideColor(k: Int32): Color = c8(40 + k * 11, 230 - k * 9, 60 + Int32.remainder(k * 37, 180))

    def collideColumnX(k: Int32): Float64 = -9.8 + Int32.toFloat64(k) * 1.15

    def collideSolid(k: Int32): Scene3d.Material3d =
        Scene3d.material({ name = "parity:collide:${k}", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(collideColor(k)), alpha = ShaderDoc.Field.Const(1.0) }) })

    def collideTexture(k: Int32): Texture3d.Texture3d =
        let c = collideColor(17 - k);
        let k8 = (x: Float64) -> Float64.round(x * 255.0) |> Float64.tryToInt32 |> Option.getWithDefault(0);
        let argb = Int32.bitwiseOr(Int32.bitwiseOr(Int32.leftShift(255, 24), Int32.leftShift(k8(c#r), 16)), Int32.bitwiseOr(Int32.leftShift(k8(c#g), 8), k8(c#b)));
        match Texture3d.fromArgb(2, 2, Vector#{ argb, argb, argb, argb }) {
            case Ok(t)  => t
            case Err(e) => bug!(e)
        }

    def hashCollide3d(): Scene =
        let z = 12.0;
        let shapes = List.range(0, 18) |> List.map(k ->
            shape(facingQuad(collideColumnX(k), collideColumnX(k) + 0.9, 3.4, 5.4, z, collideColor(k)) :: Nil));
        let plate = Mesh3d.fromPolygons(facingQuad(0.0, 0.9, 0.0, 2.0, z, c8(255, 255, 255)) :: Nil);
        let solids = List.range(0, 18) |> List.map(k ->
            Scene3d.meshInstance(plate, Mat4.translate(Vec3.v3(collideColumnX(k), 1.0, 0.0))) |> Scene3d.withMaterial(collideSolid(k)));
        let textures = List.range(0, 18) |> List.map(collideTexture);
        let painted = texturedQuad(0.0, 0.9, 0.0, 2.0, z, 0.0, 1.0);
        let pictures = textures |> List.mapWithIndex((k, t) ->
            Scene3d.meshInstance(painted, Mat4.translate(Vec3.v3(collideColumnX(k), -1.4, 0.0)))
                |> Scene3d.withMaterial(Scene3d.texturedMaterial(Texture3d.name(t), ShaderDoc.FilterMode.Nearest)));
        let grouped = List.range(0, 36) |> List.map(k -> {
            let (column, half) = (k / 2, Int32.remainder(k, 2));
            let y0 = -5.4 + Int32.toFloat64(half) * 1.05;
            (Int32.toString(k), shape(facingQuad(collideColumnX(column), collideColumnX(column) + 0.9, y0, y0 + 0.95, z, c8(255, 255, 255)) :: Nil)
                |> Scene3d.withMaterial(collideSolid(17 - column)))
        });
        let base = flatScene({ x = 240.0, y = 140.0 }, 1, List.flatten(shapes :: solids :: pictures :: Nil), Nil);
        let scene = { textures = textures, groups = Scene3d.staticGroup("parity:collide", grouped) :: Nil | base };
        { name = "hashCollide3d", via = ShotVia.ViaScreen, repeats = 1, targets = Map.empty(), exact = false, passes = Nil, items =
            Render.scene3d({ x = 40.0, y = 20.0 }, scene) :: Nil }
}
