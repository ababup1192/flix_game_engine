// SoftRaster3d — 3D の場面（Scene3d.RenderCmd）1 つを CPU で画素に塗り、SoftRaster の下地へ重ねる。
// GL を使わない描き出し（スナップショット・テスト）で、Render3d（GL）と同じ場面を同じ光の式で描く。
// GL と画素は一致させない（Shader 面と同じ扱い）。比べは CPU の絵どうしで行う。
//
// 光・かすみ・空の式は LightModel3d の木（光の量 light・fog・空の色）。CPU はその木から生成した SoftRaster3dLight を画素ごとに呼ぶ。
// ここに書くのは木の外（入力の作り方と、光を色に掛ける所）:
//
//   色     = 頂点の色 × tint × light
//   材質のある置いた物: 色 = albedo × tint × light（頂点の色は掛けない。材質の Spec が VertexColor で読む）・fog の後に emission を足す
//            albedo・α・emission = ShaderEval.evalMaterial3d(world の点・法線・uv・頂点の色, 時刻)。cutout なら α < 材質のしきい値の画素を捨てる（深度も書かない）
//            材質の Tex の名前は "tex3d:" なら場面の textures、ほかは全体の登録から引いた絵（drawScene の textures）。
//            段つきの絵は lod を求めて段を読む（ShaderEval.evalMaterial3dMip。右隣と下隣の画素の入力は、三角形の重みを外へ延ばして求める）。
//            cutout の α は段 0 で読む。
//            1 つの材質が読む絵の組は Scene3d.Backend.maxMaterialTextures() まで（後ろの組は 0。GL と同じ）。
//            法線マップ（uv つきの形だけ・材質の wrap・Linear）: T = normalize(T − N (N·T))・B = cross(N, T) × w・c = 絵の rgb・
//            m = ((c.x·2 − 1)·s, (c.y·2 − 1)·s, c.z·2 − 1)・n' = normalize(T m.x + B m.y + N m.z)。光の計算は n'、Spec の Normal は当てる前の N。
//            lightmap（Scene3d.lightmapOf が Some の物だけ）: light = LightModel3d.lightmapLightingModel
//              s = lightmap の絵を 2 本目の uv で段つきの Linear・Clamp で読んだ rgb（段は min(段の数, その lightmap の maxLevels)。
//              lod は 2 本目の uv の右隣と下隣との差から Mip.lodOf）。名前が場面の textures に無い絵は 0 で読む。
//              法線マップの n' は点光源とスポットにだけ効く。
//   fog    = LightModel3d.fogModel（fog が None なら掛けない）
//   3D の色（Scene3d の頭の「3D の色」）: 光の color・ambient・かすみ・空の 3 色・tint は場面ごと・物ごとに 1 回、
//            材質の無い物の頂点の色は頂点ごとに、材質の albedo.rgb・emission とビルボードの絵の rgb は画素ごとに線形の量へ戻し、
//            emission には戻した後に emissionIntensity を掛ける。色を作った直後（shadePixel の色の枝・Blended.blendRow で重ねる前・skyFill）に
//            1 回だけ画面の値へ戻す。background・Output.Depth の灰色・法線マップは変換しない。
//   Output.Depth の灰色 = clamp((|点 − 目| − near) / max(range, 1e-6), 0, 1)（目からの直線の距離。view の z ではない）
//
// 半透明（材質の blend）: 不透明の物とビルボードで画素ごとの勝者と深度を決めて色を塗った後（1 段目）、2 段目で半透明の物を
//   Scene3d.Backend.blendOrderOf の順（遠い物から・同じ距離なら並びの前）に、1 つの物の中は三角形の並びのまま、不透明の深度より手前の画素だけに重ねる
//   （深度は書かない。半透明どうしは並びの順で重なる）。色 = src × α + dst × (1 − α)・α = α + dst の α × (1 − α)（src も dst も画面の値）
//   （dst の α が 1 なら GL の glBlendFuncSeparate(SRC_ALPHA, ONE_MINUS_SRC_ALPHA, ONE, ONE_MINUS_SRC_ALPHA) と同じ値。dst が透明でも
//   下地へ Normal で重ねた時に GL の画面への直の重ねと同じ色になるよう、色は α で割り戻して持つ）。α は材質の α（段つきで読んだ値）。
//   cutout も真なら α < 材質のしきい値の画素は捨てる。半透明の三角形の縁の画素は、2 枚が分け合う縁を片方だけが持つ（左と上の縁）。
//   半透明の物は影を落とさず、Output.Depth には描かない。
// 両面（材質の doubleSided）: その物の裏の三角形も捨てない。裏の三角形（画面で反時計回り）は光の計算の法線（法線マップの前の n）を裏返す。
// 空（Scene3d.Scene3dCmd の sky が Some）: 何も描かれない画素を、画素の真ん中の NDC の向き（Scene3d.Backend.skyDirectionOf）の LightModel3d.skyModel の色（α 1）で塗る（background は使わない）。
//   Output.Depth では白（一番奥）。かすみは掛けない。
// ビルボード: 絵の α が billboardCutoff() 未満の画素は捨てる（深度も書かない）。lit が真なら法線をカメラへ向けて同じ光と fog を当てる。
// 光は Scene3d.Backend.pickLights（点光源は視野と画面中央への近さ、スポットはカメラからの距離）で選んだ物だけを使う。
// 間引き（GL の Render3d と同じ判定）: Scene3d.isOutsideFrustum が真の置いた物（場面のカメラの視錐台の外）と、
//   isBillboardOutsideFrustum が真のビルボードは三角形を作らない。影の地図は Scene3d.Backend.shadowFrustumOf の視錐台で同じく間引く。
//   外れる側に倒した判定（画素を 1 つも出さない物だけを間引く）なので、絵は間引かない時と同じ。
// ジョイント: Scene3d.skinningOf が Some の置いた物は、頂点を GL の Render3d と同じ式で曲げてから写す（式は placedOf の doc。影の地図も同じ形）。
//
// 影（GL の Render3d と同じ約束。本文は Scene3d.Backend.shadowMatrix の doc・地図を作るのは SoftRaster3d.ShadowMaps）:
//   影を落とすのは、pickLights の後の並びで shadow が Some の最初のスポット 1 本だけ（2 本目以降の shadow は無視）。
//   地図 = mapSize × mapSize。置いた物の三角形を表も裏も shadowMatrix で写して near で切り、画素ごとに一番近い z × 0.5 + 0.5。
//          何も無い画素は 1。ビルボードはスポットの影を落とさない。
//   地図の画素 = ((x × 0.5 + 0.5) × mapSize, (y × 0.5 + 0.5) × mapSize) の切り捨て（NDC の x・y）。行 0 が NDC の y = −1 側（GL のテクスチャと同じ向き）。
//   pcf の周りの画素が地図の外に出たら端の画素を読む（GL の CLAMP_TO_EDGE）。
//   castShadows のビルボードは太陽の影の地図にだけ描く: 板を地面に垂直に立て、横を Scene3d.Backend.billboardShadowRightOf の向きにして、絵の α が billboardCutoff() 未満の画素を捨てる。
//   receiveShadows のビルボード（lit の時）は、画素の絵の中の縦の位置の Scene3d.Backend.billboardShadowPointOf で太陽の影を引く（点をずらす向きは太陽への向き）。
//   光の w が 0 以下（光の後ろ）の点は、NDC の外と同じく影にしない。
//   影はスポットの光の量（att × facing × cone）に掛け、環境光・半球・点光源には掛けない。Output.Depth では地図を作らない。
// 太陽（Scene3d.Backend.directionalLightOf が Some の時。式は LightModel3d の頭・影の地図の約束は Scene3d.Backend.directionalShadowOf の doc・判定は SoftRaster3d.Sun）:
//   拡散と鏡面は光の式の木が足す（lightmap の面は拡散を足さず鏡面だけ）。影の割合 sunLit は木の外で画素ごとに 1 回だけ求めて木へ渡す
//   （法線マップを当てる前の法線で点をずらして地図を引く。ビルボードは receiveShadows の物だけが受け、ほかは 1）。
//   地図は Scene3d.Backend.directionalShadowOf の正射影の行列で、半透明でない置いた物と castShadows のビルボードから作る（Output.Depth では作らない）。
// WhyNot: 半透明の混ぜを線形の量どうしで行わない — GL は描き先の画面の値の上でハードウェアで混ぜ、MSAA の平均も画面の値どうし。
//   線形で混ぜるには 3D を別の float の描き先へ描いて貼り直す形が要り、背景の無い場面の縁は 2D の上で結局画面の値で混ざる。
pub mod SoftRaster3d {
    use SoftRaster3d.Internal.Pixel.{coverRow, shadePixel, surfaceAt, worldAt}
    use SoftRaster3d.Internal.{bendVertices, vec3At, vec4At}
    import java.util.Objects
    import java.awt.image.BufferedImage
    import java.lang.System
    import java.util.function.IntConsumer
    import java.util.stream.IntStream

    /// ビルボードの絵の α がこれ未満の画素は捨てる。
    pub def billboardCutoff(): Float64 = 0.5

    // ════════════════════════════════════════════════════════
    // 光の式（pub の口は GL の担当と値を突き合わせるため）
    // ════════════════════════════════════════════════════════

    /// 光の量を 1 点で求める材料（engine の開発用の口。gl-parity の式の行と engine_tools のテストが GL と値をそろえて確かめる）。
    /// units と unitsPerMeter = 光の量の読み方（光の単位と 1 m あたりの場面の長さ）・
    /// sun = 太陽（toward = 点から太陽への向き（長さ 1）・color = 太陽の color × intensity を書いた値のまま・lit = 太陽の影の割合。影の地図は場面の置いた物から作るので呼ぶ側が決める）。
    /// 字で全部の欄を書かず、`{ units = Scene3d.LightUnits.Physical | SoftRaster3d.lightProbe(env, points, spots) }` の形で書く。
    pub type alias LightProbe = { environment = Scene3d.Environment3d, pointLights = List[Scene3d.PointLight], spotLights = List[Scene3d.SpotLight],
                                  units = Scene3d.LightUnits, unitsPerMeter = Float64,
                                  sun = Option[{ toward = Vec3.Vec3, color = Vec3.Vec3, lit = Float64 }] }

    /// Legacy・unitsPerMeter 1・太陽なしの材料。
    pub def lightProbe(env: Scene3d.Environment3d, pointLights: List[Scene3d.PointLight], spotLights: List[Scene3d.SpotLight]): LightProbe =
        { environment = env, pointLights = pointLights, spotLights = spotLights, units = Scene3d.LightUnits.Legacy, unitsPerMeter = 1.0, sun = None }

    /// world の点 position・法線 normal（長さ 1）に probe の光が当てる量（色ごと。toonSteps の丸めまで済ませた値）。太陽の拡散は lightmap の面には足さない。
    // WhyNot: ここで影を見ない — 影の地図は場面の置いた物から作るので、光の並びだけでは作れない。影は drawScene の道でだけ付く（太陽の影は probe#sun#lit で受ける）。
    pub def lightAt(probe: LightProbe, position: Vec3.Vec3, normal: Vec3.Vec3): Color =
        let sun = probe#sun |> Option.map(s -> SoftRaster3d.Sun.raw(s#toward, s#color, None)) |> Option.getWithDefault(SoftRaster3d.Sun.none());
        let sunLit = probe#sun |> Option.map(s -> s#lit) |> Option.getWithDefault(1.0);
        let scene = { lightUnits = probe#units, unitsPerMeter = probe#unitsPerMeter
                      | Scene3d.scene({ eye = Vec3.zero(), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 10.0, lensShift = Vec2.zero(), roll = 0.0 }, Vec2.v2(1.0, 1.0)) };
        let lights = SoftRaster3d.PointShadows.withSceneLighting(None, scene, compileLights(probe#environment, probe#pointLights, probe#spotLights, None, sun));
        let (r, g, b) = evalLight(lights, SoftRaster3d.PointShadows.allLit(), position#x, position#y, position#z, normal#x, normal#y, normal#z, sunLit, unoccluded());
        { r = r, g = g, b = b }

    /// 3D の色を作る最後の組み立て（GL の r3d_surfaceOut と同じ式。gl-parity の式の行が値をそろえて確かめる）:
    /// 色 = albedoLinear × tint × light（fogOn なら env#fog のかすみ。かすみの色は線形の量へ戻す）+ 線形へ戻した emission × intensity を、
    /// 画面の値へ戻した色。tint と light は呼ぶ側が線形の量にして渡す（GL の uniform と同じ）。
    // WhyNot: 画素ごとの塗り（materialColor・shadePixel）からこの関数を呼ばない — 画素ごとの変換は表（Texture3d.colorLut）で行い、
    //   場面ごとの値は外で 1 回だけ組む。式の並びは同じで、TestSoftRaster3dLinear が材質の画素をこの関数の値と突き合わせる。
    pub def surfaceOutAt(env: Scene3d.Environment3d, eye: Vec3.Vec3, position: Vec3.Vec3,
                         albedoLinear: Color, tint: Color, light: Color, emission: Color, intensity: Float64, fogOn: Bool): Color =
        let (r, g, b) = (albedoLinear#r * tint#r * light#r, albedoLinear#g * tint#g * light#g, albedoLinear#b * tint#b * light#b);
        let (fr, fg, fb) = if (fogOn) applyFog(compileLinearFog(env#fog), eye#x, eye#y, eye#z, position#x, position#y, position#z, r, g, b) else (r, g, b);
        let toL = Texture3d.srgbToLinear;
        let toS = Texture3d.linearToSrgb;
        Color.rgb(toS(fr + toL(emission#r) * intensity), toS(fg + toL(emission#g) * intensity), toS(fb + toL(emission#b) * intensity))

    // WhyNot: 光をレコードの列のまま画素ごとに読まない — レコードの欄は名前で引くので、画素 × 光の数だけ重くなる。
    //   並べ方は LightModel3d.packPointLights・packSpotLights（生成した SoftRaster3dLight の輪が番号で読む）。
    enum Lights {
        // ambient r, g, b・hemisphere・toonSteps・点光源の並び・スポットの並び・影・太陽・点光源の影・全部 1 の影の割合（使い回す）・
        // Physical なら 1（Legacy は 0）・1 / unitsPerMeter²・景色の拡散の光の係数 27 個と混ぜる割合（Scene3d.Internal.SkyIrradiance.valuesOf）
        case Lights(Float64, Float64, Float64, Float64, Int32, Vector[Float64], Vector[Float64], SpotShadow, SoftRaster3d.Sun.Light,
                    Option[SoftRaster3d.PointShadows.PointShadowMaps], Vector[Float64], Float64, Float64, Vector[Float64], Float64)
    }

    /// 影を落とすスポット 1 本の地図と判定に要る値。スポットの並びの中の位置（spots の Vector の先頭からの欄の数）・
    /// shadowMatrix の 16 個（行優先）・mapSize・bias・pcfRadius・strength・地図（行 0 が NDC の y = −1 側）。
    enum Shadow { case Shadow(Int32, Vector[Float64], Int32, Float64, Int32, Float64, Vector[Float64]) }

    /// 場面の影（影を落とすスポットが無ければ None）。生成した SoftRaster3dLight がスポットごとに shadowFactorAt へ渡す。
    pub type alias SpotShadow = Option[Shadow]

    /// ambient と光の color を書いた値のまま並べる（pub の光の式の口のため）。
    def compileLights(env: Scene3d.Environment3d, pointLights: List[Scene3d.PointLight],
                      spotLights: List[Scene3d.SpotLight], shadow: SpotShadow, sun: SoftRaster3d.Sun.Light): Lights =
        Lights.Lights(env#ambient#r, env#ambient#g, env#ambient#b, env#hemisphere, env#toonSteps,
                      LightModel3d.packPointLights(pointLights), LightModel3d.packSpotLights(spotLights), shadow, sun,
                      None, SoftRaster3d.PointShadows.allLit(), 0.0, 1.0, Scene3d.Internal.SkyIrradiance.zeros(), 0.0)

    /// ambient と光の color を線形の量へ戻してから並べる（hemisphere・intensity・range は線形の量のまま。sun は線形の量にした物）。
    def compileLinearLights(env: Scene3d.Environment3d, pointLights: List[Scene3d.PointLight],
                            spotLights: List[Scene3d.SpotLight], shadow: SpotShadow, sun: SoftRaster3d.Sun.Light): Lights =
        compileLights({ ambient = Texture3d.srgbToLinearColor(env#ambient) | env },
                      pointLights |> List.map(l -> { color = Texture3d.srgbToLinearColor(l#color) | l }),
                      spotLights |> List.map(l -> { color = Texture3d.srgbToLinearColor(l#color) | l }), shadow, sun)

    /// 不透明の画素の色 (r, g, b, 1)（3 成分を画面の値へ。toSrgbColor と同じ変換で、組を作り直さない）。
    def toSrgbOpaque(lut: Texture3d.ColorLut, r: Float64, g: Float64, b: Float64): (Float64, Float64, Float64, Float64) =
        (Texture3d.linearToSrgbLut(lut, r), Texture3d.linearToSrgbLut(lut, g), Texture3d.linearToSrgbLut(lut, b), 1.0)

    /// 3D の色を作った直後の 1 回の変換（3 成分を画面の値へ）。
    pub def toSrgbColor(lut:Texture3d.ColorLut, c: (Float64, Float64, Float64)): (Float64, Float64, Float64) =
        let (r, g, b) = c;
        (Texture3d.linearToSrgbLut(lut, r), Texture3d.linearToSrgbLut(lut, g), Texture3d.linearToSrgbLut(lut, b))

    /// 画素の光に掛ける暗さ。screen = SSAO の環境の光の値・screenDirect = SSAO の直接光の値・material = 材質の AO の絵の値（環境の光と映り込み）。無い物は 1。
    type alias Occlusions = { screen = Float64, screenDirect = Float64, material = Float64 }

    /// 何も暗くしない Occlusions。
    def unoccluded(): Occlusions = { screen = 1.0, screenDirect = 1.0, material = 1.0 }

    /// sunLit = 太陽の光に掛ける影の割合（SoftRaster3d.Sun.litAt。影を受けない物は 1）・ao = SSAO と材質の AO の値。
    def evalLight(lights: Lights, pointLit: Vector[Float64], px: Float64, py: Float64, pz: Float64,
                  nx: Float64, ny: Float64, nz: Float64, sunLit: Float64, ao: Occlusions): (Float64, Float64, Float64) =
        let Lights.Lights(ar, ag, ab, hemi, steps, points, spots, shadow, sun, _, _, physical, inverseUnits, sh, skyContribution) = lights;
        let (tx, ty, tz, cr, cg, cb) = SoftRaster3d.Sun.terms(sun);
        SoftRaster3dLight.lightAt(steps, points, spots, shadow, pointLit, px, py, pz, nx, ny, nz, ar, ag, ab, hemi, tx, ty, tz, cr, cg, cb, sunLit,
                                  physical, inverseUnits, sh, skyContribution, ao#screen, ao#screenDirect, ao#material)

    /// 点 p へ届く太陽の光に掛ける影の割合（g = 法線マップを当てる前の法線・n = 光の計算の法線）。
    def sunLitOf(lights: Lights, p: (Float64, Float64, Float64), g: Vec3.Vec3, n: Vec3.Vec3): Float64 =
        let Lights.Lights(_, _, _, _, _, _, _, _, sun, _, _, _, _, _, _) = lights;
        let (px, py, pz) = p;
        SoftRaster3d.Sun.litAt(sun, px, py, pz, g#x, g#y, g#z, n#x, n#y, n#z)

    /// lightmap つきの物に当たる光。sample = lightmap の絵から段つきで読んだ rgb。
    def evalLightBaked(lights: Lights, pointLit: Vector[Float64], bake: Baked, sample: (Float64, Float64, Float64), px: Float64, py: Float64, pz: Float64,
                       nx: Float64, ny: Float64, nz: Float64, ao: Occlusions): (Float64, Float64, Float64) =
        let Lights.Lights(_, _, _, _, steps, points, spots, shadow, _, _, _, physical, inverseUnits, _, _) = lights;
        let (sr, sg, sb) = sample;
        SoftRaster3dLight.lightmapLightAt(steps, points, spots, shadow, pointLit, px, py, pz, nx, ny, nz, sr, sg, sb,
                                    if (bake#srgb) 1.0 else 0.0, bake#intensity, physical, inverseUnits, ao#screen, ao#screenDirect, ao#material)

    /// スポットの並びの位置 offset のスポットが、world の点 (px, py, pz) へ届ける光に掛ける割合（影を落とさないスポットは 1）。
    pub def shadowFactorAt(shadow: SpotShadow, offset: Int32, px: Float64, py: Float64, pz: Float64): Float64 = match shadow {
        case Some(Shadow.Shadow(at, m, n, bias, radius, strength, map)) if at == offset =>
            1.0 - strength * (1.0 - shadowLitFractionAt(m, n, bias, radius, map, 0.0, px, py, pz, 0.0, 0.0, 0.0))
        case _ => 1.0
    }

    /// world の点 (px, py, pz) を法線 (nx, ny, nz) の向きに shift だけずらした点が、影の地図で照らされている割合
    /// （pcf の (2r+1)² 画素のうち照らされている数の割合。地図の外と光の後ろは 1。スポットは shift = 0 で、点を動かさない）。
    /// m = 光の行列の 16 個（行優先・rowMajorOf）・地図 map は n × n（行 0 が NDC の y = −1 側）・r = pcfRadius。
    /// GL の shadowLitFraction（Render3dGlsl）と同じ数え方で、gl-parity の式の行が値をそろえて確かめる。
    // WhyNot: 地図と値をレコードにまとめて渡さない — 画素 × スポットの数だけレコードを作ることになる。
    pub def shadowLitFractionAt(m: Vector[Float64], n: Int32, bias: Float64, pcfRadius: Int32, map: Vector[Float64], shift: Float64,
                                px0: Float64, py0: Float64, pz0: Float64, nx: Float64, ny: Float64, nz: Float64): Float64 =
        let px = px0 + nx * shift;
        let py = py0 + ny * shift;
        let pz = pz0 + nz * shift;
        let row = k -> Vector.get(k * 4, m) * px + Vector.get(k * 4 + 1, m) * py + Vector.get(k * 4 + 2, m) * pz + Vector.get(k * 4 + 3, m);
        let w = row(3);
        let (sx, sy, sz) = if (w <= 0.0) (2.0, 2.0, 0.0) else (row(0) / w, row(1) / w, row(2) / w);
        if (sx < -1.0 or sx > 1.0 or sy < -1.0 or sy > 1.0) 1.0
        else {
            let r = Int32.max(0, pcfRadius);
            let side = 2 * r + 1;
            let lit = SoftRaster3d.Internal.countLit(map, n, SoftRaster3d.Internal.mapTexel(n, sx) - r, SoftRaster3d.Internal.mapTexel(n, sy) - r, side, sz * 0.5 + 0.5 - bias, 0, 0);
            Int32.toFloat64(lit) / Int32.toFloat64(side * side)
        }

    /// スポットの並びの位置 offset のスポットが落とす影（引数は shadowLitFractionAt と同じ・strength = 影の濃さ）。
    pub def spotShadowOf(offset: Int32, m: Vector[Float64], n: Int32, bias: Float64, pcfRadius: Int32, strength: Float64,
                         map: Vector[Float64]): SpotShadow =
        Some(Shadow.Shadow(offset, m, n, bias, pcfRadius, strength, map))

    /// 行列 m の 16 個（行優先）。shadowLitFractionAt の rows の形。
    pub def rowMajorOf(m: Mat4.Mat4): Vector[Float64] =
        let c = Mat4.toColumns(m);
        Vector.range(0, 16) |> Vector.map(k -> { let row = k / 4; Vector.get((k - row * 4) * 4 + row, c) })

    // fog があるか・色 r, g, b・near・far。
    enum Fog { case Fog(Bool, Float64, Float64, Float64, Float64, Float64) }

    /// かすみの色を書いた値のまま（pub の光の式の口のため）。
    def compileFog(fog: Option[Scene3d.DistanceFog]): Fog = match fog {
        case None    => Fog.Fog(false, 0.0, 0.0, 0.0, 0.0, 0.0)
        case Some(f) => Fog.Fog(true, f#color#r, f#color#g, f#color#b, f#near, f#far)
    }

    /// かすみの色を線形の量へ戻した Fog。
    def compileLinearFog(fog: Option[Scene3d.DistanceFog]): Fog =
        compileFog(fog |> Option.map(f -> { color = Texture3d.srgbToLinearColor(f#color) | f }))

    def applyFog(fog: Fog, ex: Float64, ey: Float64, ez: Float64, px: Float64, py: Float64, pz: Float64,
                 r: Float64, g: Float64, b: Float64): (Float64, Float64, Float64) =
        let Fog.Fog(on, fr, fg, fb, near, far) = fog;
        if (not on) (r, g, b)
        else SoftRaster3dLight.fogAt(px, py, pz, ex, ey, ez, r, g, b, fr, fg, fb, near, far)


    // ════════════════════════════════════════════════════════
    // 場面 1 つを下地へ
    // ════════════════════════════════════════════════════════

    /// 場面 cmd を image へ重ねる。sf = design px → 出力の画素の倍率。textures = ビルボードと材質が引く絵（(名前, 段の平均の色空間) → 段の列。
    /// 段 0 が元の絵。鍵の色空間は Texture3d.mipSpaceOf）。
    /// time = 材質の Spec に渡す秒（Shader 面の time と同じ物）。
    /// Native は出力の画素で塗り、Design は design の画素で塗ってから最も近い画素で広げる。
    /// 何も描かれない画素は background が Some ならその色、None なら透明（下地が見える）。重ね方は Shader 面と同じ blendPixel。
    pub def drawScene(image: BufferedImage, sf: Float64, textures: Map[(String, Texture3d.ColorSpace), Vector[ShaderEval.TexData]],
                      time: Float64, cmd: Scene3d.RenderCmd): Unit \ IO = drawSceneWithPasses(image, sf, textures, Map.empty(), time, cmd)

    /// drawScene の、R32Float の Pass の絵 floatPasses（名前 → 絵）を読める版（画面の上の技の奥行き）。
    pub def drawSceneWithPasses(image: BufferedImage, sf: Float64, textures: Map[(String, Texture3d.ColorSpace), Vector[ShaderEval.TexData]],
                             floatPasses: Map[String, ShaderEval.HdrTexture], time: Float64, cmd: Scene3d.RenderCmd): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        region rc {
        let scene = cmd#scene;
        let (rx0, ry0, rx1, ry1) = DrawCmd.clipPixels({ scaleX = sf, scaleY = sf }, { position = cmd#at, size = scene#size });
        let dw = rx1 - rx0;
        let dh = ry1 - ry0;
        let (cx0, cy0, cx1, cy1) = match cmd#clip {
            case None    => (rx0, ry0, rx1, ry1)
            case Some(r) => DrawCmd.clipPixels({ scaleX = sf, scaleY = sf }, r)
        };
        let x0 = Int32.max(0, Int32.max(rx0, cx0));
        let y0 = Int32.max(0, Int32.max(ry0, cy0));
        let x1 = Int32.min(image.getWidth(), Int32.min(rx1, cx1));
        let y1 = Int32.min(image.getHeight(), Int32.min(ry1, cy1));
        let w = x1 - x0;
        let h = y1 - y0;
        if (dw <= 0 or dh <= 0 or w <= 0 or h <= 0 or scene#size#x <= 0.0 or scene#size#y <= 0.0) ()
        else {
            let (lw, lh) = match scene#resolution {
                case Scene3d.Resolution.Native => (dw, dh)
                case Scene3d.Resolution.Design =>
                    (Int32.max(1, SoftRaster3d.Internal.roundInt(scene#size#x)), Int32.max(1, SoftRaster3d.Internal.roundInt(scene#size#y)))
            };
            let layer: Array[Int32, Global] = Array.repeat(Global, lw * lh, 0);
            let ao = SoftRaster3d.ScreenEffects.computeSceneMask(floatPasses, scene, (rx0, ry0, dw, dh), (lw, lh));
            renderLayerOrMask(scene, lw, lh, textures, time, ao, LayerOut.Argb(layer));
            let buf: Array[Int32, rc] = Array.empty(rc, w * h);
            discard image.getRGB(x0, y0, w, h, buf, 0, w);
            List.range(0, h) |> List.forEach(j -> {
                let ly = nearestIndex(y0 + j - ry0, dh, lh);
                List.range(0, w) |> List.forEach(i -> {
                    let lx = nearestIndex(x0 + i - rx0, dw, lw);
                    let k = j * w + i;
                    Array.put(SoftRaster.blendPixel(DrawCmd.BlendMode.Normal, Array.get(ly * lw + lx, layer), Array.get(k, buf)), k, buf)
                })
            });
            image.setRGB(x0, y0, w, h, buf, 0, w)
        }
    }
    }

    /// 層の画素の置き場。Argb = 8bit（argbOfRgba で 0..1 に切る）・Rgba = 1 画素に r, g, b, α の 4 つ（切らない）。
    enum LayerOut {
        case Argb(Array[Int32, Global])
        case Rgba(Array[Float64, Global])
    }

    /// renderLayer の、場面が色の代わりに SSAO の mask を出す時（PostStack.DebugView.AmbientOcclusion）は mask の灰色で層を埋める版（GPU は色の pass の代わりに mask を描く）。
    def renderLayerOrMask(scene: Scene3d.Scene3dCmd, lw: Int32, lh: Int32, textures: Map[(String, Texture3d.ColorSpace), Vector[ShaderEval.TexData]],
                          time: Float64, ao: Option[SoftRaster3d.ScreenEffects.Mask], out: LayerOut): Unit \ IO =
        let shown = scene#screenInputs |> Option.exists(s -> Scene3d.screenInputsFieldsOf(s)#show == Some(ScreenEffects3d.ScreenDebug.AmbientOcclusion));
        match ao {
            case Some(m) if shown =>
                List.range(0, lw * lh) |> List.forEach(i -> putGray(out, i, SoftRaster3d.ScreenEffects.valueAt(m, Int32.remainder(i, lw), i / lw)))
            case _ => renderLayer(scene, lw, lh, textures, time, ao, out)
        }

    /// 層の画素 i を不透明な灰色 v にする。
    def putGray(out: LayerOut, i: Int32, v: Float64): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match out {
        case LayerOut.Argb(a) => Array.put(SoftRaster.argbOfRgba(v, v, v, 1.0), i, a)
        case LayerOut.Rgba(a) => { Array.put(v, i * 4, a); Array.put(v, i * 4 + 1, a); Array.put(v, i * 4 + 2, a); Array.put(1.0, i * 4 + 3, a) }
    }
    }

    /// 層の画素 i に (r, g, b, a) を書く。
    def putLayer(out: LayerOut, i: Int32, r: Float64, g: Float64, b: Float64, a: Float64): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match out {
            case LayerOut.Argb(argb) => Array.put(SoftRaster.argbOfRgba(r, g, b, a), i, argb)
            case LayerOut.Rgba(rgba) =>
                Array.put(r, i * 4, rgba);
                Array.put(g, i * 4 + 1, rgba);
                Array.put(b, i * 4 + 2, rgba);
                Array.put(a, i * 4 + 3, rgba)
        }
    }

    /// 出力の画素 o（0..outN−1）が拾う層の画素（0..srcN−1）。同じ数なら o のまま。
    def nearestIndex(o: Int32, outN: Int32, srcN: Int32): Int32 =
        if (outN == srcN) o
        else Int32.max(0, Int32.min(srcN - 1, SoftRaster3d.Internal.floorInt((Int32.toFloat64(o) + 0.5) * Int32.toFloat64(srcN) / Int32.toFloat64(outN))))

    // ════════════════════════════════════════════════════════
    // 場面 1 つを lw × lh の ARGB へ
    // ════════════════════════════════════════════════════════

    // 1 頂点の欄の数。clip の段では (clip x, y, z, w, world x, y, z, 法線 x, y, z, 色 r, g, b, uv u, v, タンジェント x, y, z, w, 2 本目の uv u, v, アフィンの uv の材料 u × w, v × w, 頂点を動かした量 x, y, z)、
    // 画面へ写した後は先頭 4 つが (画面 x, y, NDC の z, 1 / w) に替わる。
    // 材質の無い物の色の欄は 頂点の色 × tint（両方を線形の量へ戻してから）・材質のある物は頂点の色だけ（tint は Mat）・ビルボードは白で、uv の欄に絵の px。
    // 2 本目の uv の無い形とビルボードは 2 本目の uv が (0, 0)・アフィンを切った場面とビルボードのアフィンの欄は 0。
    def stride(): Int32 = 26

    def colorSlot(): Int32 = 10

    def uvSlot(): Int32 = 13

    def tangentSlot(): Int32 = 15

    def uv2Slot(): Int32 = 19

    def affineSlot(): Int32 = 21

    /// 頂点を動かした量（ShaderDoc の PositionOffset）の xyz の置き場。
    def offsetSlot(): Int32 = 23

    /// 画面へ写した三角形 1 枚。頂点 3 つ（stride() 個ずつ）・符号つきの面積（画面の px²）・
    /// ビルボードの番号（メッシュは −1）・材質の番号（材質の無い物とビルボードは −1）・画素の模様で残す割合（置いた物の ditherOpacity・ビルボードと影の地図は 1）。
    // WhyNot: 割合を Mat に持たせない — 材質の無い物（頂点の色）も透かす。
    enum Tri { case Tri(Vector[Float64], Float64, Int32, Int32, Float64) }

    /// 置いた物 1 つの材質。組み直した Spec（Param は値に置き換え済み）・cutout の境の α（cutout でなければ 0。Scene3d.Backend.cutoutUniformOf）・置いた物の tint r, g, b（線形の量）・法線マップ・emissionIntensity・screenSpaceReflections・transmissionFresnel・clearcoat。
    enum Mat { case Mat(ShaderEval.CompiledSpec, Float64, Float64, Float64, Float64, Option[NormalMapping], Float64, Bool, Bool, Option[Scene3d.Clearcoat]) }

    /// 当てる法線マップ。絵の段の列・strength・0..1 の外の uv を繰り返すか・流れる 2 通りまでの値（Scene3d.withNormalLayers。None なら止めて 1 通り）。
    type alias NormalMapping = { texture = Vector[ShaderEval.TexData], strength = Float64, repeat = Bool, flows = Option[(Scene3d.NormalLayer, Option[Scene3d.NormalLayer])] }

    /// 置いた物 1 つに貼る lightmap。絵の段の列（half の絵は Linear）・Srgb で読むか・intensity・読む段の数の上限・atlas の中の矩形。
    type alias Baked = { texture = SoftRaster3d.Internal.MipChain, srgb = Bool, intensity = Float64, maxLevels = Int32, uvRect = Rect2.Rect2 }

    /// 材質のある置いた物 1 つの、置いた物ごとの光の材料。lightmap = 貼る lightmap・shadowmask = ベイクした影を 2 本目の uv で読む物か（Scene3d.Internal.Baked.isBakedFields）。
    type alias PlacedBake = { lightmap = Option[Baked], shadowmask = Bool }

    /// 置いた物 f の lightmap（Scene3d.Backend.lightmapOfFields が Some の時だけ）。絵が無ければ透明な黒で読む（GL の代わりの絵と同じ）。
    /// halves = 場面の half の絵の段（SoftRaster3d.Internal.halfChainsOf）。half の絵は colorSpace を見ず線形の量として読む。
    def bakedOf(textures: Map[(String, Texture3d.ColorSpace), Vector[ShaderEval.TexData]], halves: Map[String, Vector[ShaderEval.HdrTexture]],
                f: Scene3d.InstanceFields): Option[Baked] =
        Scene3d.Backend.lightmapOfFields(f) |> Option.map(lm -> match Map.get(lm#texture, halves) {
            case Some(hdr) =>
                { texture = SoftRaster3d.Internal.MipChain.Linear(hdr), srgb = false, intensity = lm#intensity, maxLevels = lm#maxLevels, uvRect = lm#uvRect }
            case None =>
                { texture = SoftRaster3d.Internal.MipChain.Srgb(Map.getWithDefault((lm#texture, Texture3d.mipSpaceOf(Texture3d.TextureUse.Lightmap(lm#colorSpace))), blackTexture(), textures)),
                  srgb = lm#colorSpace == Texture3d.ColorSpace.Srgb, intensity = lm#intensity, maxLevels = lm#maxLevels, uvRect = lm#uvRect }
        })

    /// hasUv = 形が uv を持つか（uv の無い形には法線マップを当てない。GL と同じ）。法線マップの絵が無ければ透明な黒で読む（GL の代わりの絵と同じ）。
    /// materialTextures = 材質の Tex が名前で引く絵（textures の材質の絵の鍵の物）・textures = 法線マップを引く全部の絵。
    /// shared = 場面の共通の値（Scene3dCmd#shaderParams）。
    /// copy = 不透明の写し（Some なら写しを読む葉が値を返す。写しは不透明の物を描き終えてからできるので、写しを読む材質だけ後から組み直す）。
    def matOf(shared: Map[String, Float64], textures: Map[(String, Texture3d.ColorSpace), Vector[ShaderEval.TexData]], materialTextures: Map[String, Vector[ShaderEval.TexData]],
              tint: Color, hasUv: Bool, copy: Option[ShaderEval.HdrTexture], m: Scene3d.Material3d): Mat =
        let f = Scene3d.materialFieldsOf(m);
        let (spec, emission, metallicRoughness) = ShaderDoc.limitMaterialTexReads(Scene3d.Backend.maxMaterialTextures(), f#spec, f#emission, f#metallicRoughnessShade);
        let repeat = f#wrap == Scene3d.Wrap.Repeat;
        // WhyNot: 上限つきの材質で全部の絵の表を作り直さない — matOf は置いた物ごとに呼ばれ、置いた物 × 場面の絵の数になる。材質が読む名前だけを差し替える。
        let capped = if (f#maxMipLevels == Int32.maxValue()) materialTextures
                     else ShaderDoc.materialTexReads(spec, emission, metallicRoughness) |> List.foldLeft((acc, nf) ->
                         Map.get(fst(nf), materialTextures) |> Option.map(levels -> Map.insert(fst(nf), Vector.take(Scene3d.Backend.materialMipLevelsOf(f, Vector.length(levels)), levels), acc))
                             |> Option.getWithDefault(acc), materialTextures);
        let input = { spec = spec, emission = emission, metallicRoughness = metallicRoughness, readsMaterialOcclusion = Scene3d.Backend.hasMaterialOcclusion(f),
                      params = if (Map.isEmpty(shared)) f#params else Map.union(f#params, shared), textures = capped, repeat = repeat };
        let compiled = match copy {
            case Some(image) => ShaderEval.compileMaterialWithCopy(input, image)
            case None        => ShaderEval.compileMaterial(input)
        };
        let normal = if (not hasUv) None else f#normalMap |> Option.map(n ->
            { texture = Map.getWithDefault((n#texture, Texture3d.mipSpaceOf(Texture3d.TextureUse.NormalMap)), blackTexture(), textures),
              strength = n#strength, repeat = repeat, flows = f#normalFlows });
        let t = Texture3d.srgbToLinearColor(tint);
        let cc = if (Scene3d.Backend.hasClearcoat(f)) f#clearcoat else None;
        Mat.Mat(compiled, Scene3d.Backend.cutoutUniformOf(f), t#r, t#g, t#b, normal, f#emissionIntensity, f#reflections == Scene3d.Reflections.ScreenSpace and Option.nonEmpty(f#metallicRoughnessShade), f#transmissionFresnel and Option.nonEmpty(f#metallicRoughnessShade), cc)

    /// 無い絵の代わり（透明な黒 1 × 1。GL の代わりの絵と同じ）。
    def blackTexture(): Vector[ShaderEval.TexData] = Vector#{ { width = 1, height = 1, pixels = Vector#{0} } }

    /// textures のうち材質の絵の鍵（Texture3d.mipSpaceOf(MaterialTexture)）の物を、名前 → 段の列にした物（ShaderEval が名前で引く）。
    def materialTexturesOf(textures: Map[(String, Texture3d.ColorSpace), Vector[ShaderEval.TexData]]): Map[String, Vector[ShaderEval.TexData]] =
        let space = Texture3d.mipSpaceOf(Texture3d.TextureUse.MaterialTexture);
        textures |> Map.foldLeftWithKey((acc, key, levels) -> if (snd(key) == space) Map.insert(fst(key), levels, acc) else acc, Map.empty())

    /// 置いた物ごとの材質の番号（材質の無い物は −1）。番号は材質のある物だけを前から数える。
    def numberMaterials(placed: List[Placed]): List[(Placed, Int32)] =
        let (_, numbered) = placed |> List.foldLeft((acc, p) -> {
            let (next, out) = acc;
            if (Option.isEmpty(p#fields#material)) (next, (p, -1) :: out) else (next + 1, (p, next) :: out)
        }, (0, Nil));
        List.reverse(numbered)

    /// 置いた物 1 つの中身と、ジョイントで曲げた後の頂点の位置と法線（形の座標・頂点ごとに 3 つ。曲げない物は形のまま）と
    /// タンジェント（頂点ごとに 4 つ・w はそのまま。uv の無い形は None）。
    type alias Placed = { fields = Scene3d.InstanceFields, positions = Vector[Float64], normals = Vector[Float64],
                          tangents = Option[Vector[Float64]] }

    /// 置いた物 i を、Scene3d.skinningOf が Some なら曲げて Placed にする（GL の Render3d の頂点シェーダーと同じ式）:
    ///   位置 = Σ w_k × (jointMatrices[j_k] × p)・法線とタンジェントの xyz = Σ w_k × (jointMatrices[j_k] の左上 3×3 × n)
    /// world と normalMatrix(world) は instanceTris が後から掛ける。
    // WhyNot: instanceTris の中で曲げない — 影の地図と画面の 2 回通るので、置いた物ごとに 1 回で済むようここで曲げる。
    // WhyNot: 法線に skin の逆行列の転置を使わない — ジョイントの倍率が軸ごとに違うと少しずれるが、GL も左上 3×3 のままで、両方の絵がそろう方を取る。
    def placedOf(i: Scene3d.Instance3d): Placed =
        let f = Scene3d.instanceFieldsOf(i);
        let bent = forM (
            pose <- Scene3d.skinningOf(i);
            joints <- Mesh3d.skinJoints(f#mesh);
            weights <- Mesh3d.skinWeights(f#mesh)
        ) yield bendVertices(Pose3d.jointMatrices(pose), joints, weights, f#mesh);
        let (positions, normals, tangents) = Option.getWithDefault((Mesh3d.positions(f#mesh), Mesh3d.normals(f#mesh), Mesh3d.tangents(f#mesh)), bent);
        { fields = f, positions = positions, normals = normals, tangents = tangents }

    /// ビルボード 1 枚の絵。画素・region の px 矩形（x0, y0, x1, y1。x1・y1 は含まない）・tint r, g, b・光を当てるか・太陽の影を受けるか（lit の時だけ真）・
    /// ビルボードの中身（影を受ける点を求める）。
    enum Ink { case Ink(ShaderEval.TexData, Int32, Int32, Int32, Int32, Float64, Float64, Float64, Bool, Bool, Scene3d.BillboardFields) }

    /// 場面を lw × lh（行優先）の out に塗る。ao = 画面の上の SSAO の mask（lw × lh の画素で読む・+ao の場面だけ）。
    def renderLayer(scene: Scene3d.Scene3dCmd, lw: Int32, lh: Int32,
                    textures: Map[(String, Texture3d.ColorSpace), Vector[ShaderEval.TexData]], time: Float64, ao: Option[SoftRaster3d.ScreenEffects.Mask],
                    out: LayerOut): Unit \ IO =
        let {billboards = sceneBillboards, camera = cam, environment = sceneEnvironment, output = output, psx = scenePsx, sky = sceneSky | _} = scene;
        let picked = Scene3d.Backend.pickLights(scene);
        let view = Camera3d.viewMatrix(cam);
        let proj = Camera3d.projectionMatrix(cam, Scene3d.aspectOf(scene));
        let isDepth = match output {
            case Scene3d.Output.Color    => false
            case Scene3d.Output.Depth(_) => true
        };
        // WhyNot: 奥行きの書き出しの場面で頂点を丸めない — GPU の描き手は奥行きの書き出しを既定のプログラム（PS1 風の変種の外）で描く。
        let psx = if (isDepth) Scene3d.psxOff() else scenePsx;
        let screen = { w = Int32.toFloat64(lw), h = Int32.toFloat64(lh), projection = Projection.Perspective(cam#near),
                       vertexSnap = Scene3d.Psx.vertexSnapOf(psx), affine = Scene3d.Psx.affineOf(psx) };
        let frustum = Scene3d.frustumOf(scene);
        let materialTextures = materialTexturesOf(textures);
        let placed = billboardsInViewOf(frustum, materialTextures, sceneBillboards);
        let inks = placed |> List.map(pair -> inkOf(snd(pair), fst(pair))) |> List.toVector;
        let numbered = numberMaterials(Scene3d.instancesOf(scene) |> List.map(placedOf));
        // WhyNot: 半透明の物を 1 段目の勝者の選びに入れない — 勝者は画素に 1 つで、奥の物の色が残らない。
        let (blendedNumbered, solidNumbered) = List.partition(pair -> Scene3d.Backend.isBlendedFields(fst(pair)#fields), numbered);
        // 写しを読む材質のある場面（奥行きの書き出しは写さない）は、不透明の物のうち写しを読まない物と読む物に分ける。読む物と半透明の物は写しを作った後に塗る。
        let ssrOn = not Scene3d.Internal.ScreenInputs.reflectionsOff(scene);
        let copying = not isDepth and List.exists(pair -> seesThrough(fst(pair)) or (ssrOn and readsSsr(fst(pair))), numbered);
        let (seeNumbered, notSeeNumbered) = if (copying) List.partition(pair -> seesThrough(fst(pair)), solidNumbered) else (Nil, solidNumbered);
        // 映り込みだけを読む不透明の物は、写し 1 の前に環境マップの色で塗って写しに入れ、写し 1 の後に塗り直す。奥が透ける物は写し 2 の後に塗る（GPU の描き手と同じ段）。
        let (earlyNumbered, plainNumbered) = if (copying) List.partition(pair -> ssrOn and readsSsr(fst(pair)), notSeeNumbered) else (Nil, notSeeNumbered);
        // デカールの板は写しの前に塗って写しに入れる（GPU の描き手と同じ。写しを読む材質のある場面だけ）。
        let (decalNumbered, laterBlended) = if (copying) List.partition(pair -> isDecal(fst(pair)), blendedNumbered) else (Nil, blendedNumbered);
        region rc {
        // WhyNot: 表を場面ごとに作り直すのを JVM で 1 つに控えない — Flix に top-level の値が無く、作るのは 8194 回の pow（場面 1 つに 1 回）で済む。
        let lut = hoist(rc, Texture3d.colorLut());
        let mats = hoist(rc, materialsOf(scene#shaderParams, textures, materialTextures, numbered));
        let aoOnBlend = hoist(rc, aoOnBlendOf(numbered));
        let halves = SoftRaster3d.Internal.halfChainsOf(scene);
        let bakes = hoist(rc, bakesOf(textures, halves, numbered));
        let meshTris = solidTrisOf(view, proj, screen, lut, isDepth, scene#time, frustum, List.append(plainNumbered, earlyNumbered));
        let earlyTris = hoist(rc, solidTrisOf(view, proj, screen, lut, isDepth, scene#time, frustum, earlyNumbered) |> List.toVector);
        let earlyBins = hoist(rc, binRows(rc, lh, earlyTris));
        let seeTris = hoist(rc, solidTrisOf(view, proj, screen, lut, isDepth, scene#time, frustum, seeNumbered) |> List.toVector);
        let seeBins = hoist(rc, binRows(rc, lh, seeTris));
        let blendedTris = hoist(rc, if (isDepth) Vector.empty() else blendedTrisOf(view, proj, screen, lut, scene#time, frustum, cam#eye, laterBlended));
        let blendedBins = hoist(rc, binRows(rc, lh, blendedTris));
        let decalTris = hoist(rc, if (isDepth) Vector.empty() else blendedTrisOf(view, proj, screen, lut, scene#time, frustum, cam#eye, decalNumbered));
        let decalBins = hoist(rc, binRows(rc, lh, decalTris));
        let billboardTris = billboardsTrisOf(view, proj, screen, cam, placed);
        let tris = hoist(rc, List.append(meshTris, billboardTris) |> List.toVector);
        let bins = hoist(rc, binRows(rc, lh, tris));
        let lights = hoist(rc, sceneLightsOf(scene, picked, isDepth, materialTextures, solidNumbered |> List.map(fst)));
        let fog = hoist(rc, compileLinearFog(sceneEnvironment#fog));
        let inkTable = hoist(rc, inks);
        let eye = hoist(rc, (cam#eye#x, cam#eye#y, cam#eye#z));
        let background = hoist(rc, match sceneEnvironment#background {
            case Some(c) => (c#r, c#g, c#b, 1.0)
            case None    => (0.0, 0.0, 0.0, 0.0)
        });
        let sky = hoist(rc, sceneSky |> Option.map(sk -> (SoftRaster3d.Internal.linearSkyColorsOf(sk), Scene3d.Backend.skyBasisOf(scene))));
        let reflection = hoist(rc, SoftRaster3d.Internal.reflectionColorsOf(scene));
        let environment = hoist(rc, SoftRaster3d.Internal.environmentLookupOf(textures, halves, scene));
        let shadeEnv = hoist(rc, { time = time, lights = lights, fog = fog, eye = eye, lut = lut, reflection = reflection, environment = environment, affine = screen#affine,
                                   ao = if (isDepth) None else ao, copy = { active = false, right = Vec3.zero(), up = Vec3.zero(), height = 0.0, ssr = None } });
        let backgroundMap = hoist(rc, Scene3d.Backend.backgroundEnvironmentOf(scene) |> Option.flatMap(_ -> environment) |> Option.map(e -> (e, Scene3d.Backend.skyBasisOf(scene))));
        let fillAt = (x: Int32, y: Int32) -> match backgroundMap {
            case Some((e, basis)) => SoftRaster3d.Internal.environmentBackgroundAt(e, basis, isDepth, (lw, lh), (x, y))
            case None             => SoftRaster3d.Internal.skyFill(sky, lut, isDepth, (lw, lh), (x, y)) |> Option.getWithDefault(background)
        };
        let depthBand = hoist(rc, match output {
            case Scene3d.Output.Color    => None
            case Scene3d.Output.Depth(d) => Some((d#near, d#range))
        });
        let rows = hoist(rc, { lw = lw, tris = tris, bins = bins, inks = inkTable,
                               blended = { tris = blendedTris, mats = mats, bakes = bakes, env = shadeEnv, glassEnv = { ao = None | shadeEnv }, aoOnBlend = aoOnBlend,
                                           psx = hoist(rc, SoftRaster3d.Psx.colorOf(psx)) },
                               blendedBins = blendedBins, fill = fillAt, depthBand = depthBand,
                               depthOut = unsafe { Read[Global], Write[Global] } as IO { Array.empty(Global, 0) } });
        if (copying) renderWithCopy(scene#shaderParams, rows, lw, lh, out, textures, materialTextures, numbered, view, proj, cam, if (ssrOn) Some(ScreenEffects3d.ReflectionTrace.ssrSteps()) else None, earlyTris, earlyBins, seeTris, seeBins, decalTris, decalBins)
        else forEachRow(lh, renderRow(rows, out))
    }

    /// 写しを読む材質のある場面を塗る。1 段目で写しを読まない不透明の物と、映り込みだけを読む不透明の物の環境マップ版とビルボードを塗って写し 1 を作り、映り込みだけを読む不透明の物（同じ深度の上へ塗り直す）とデカールの板を重ね、
    /// 写し 2 を作ってから、奥が透ける不透明の物（深度を書く）と半透明の物を重ねる。映り込みだけを読む物が無い場面は、デカールの板を 1 段目で塗り、写しは 1 回だけ作る。
    // WhyNot: renderLayer の本文に書かない — renderLayer の最適化が本文のラムダを全部抱えて、1 つの def の予算を超える。
    @DontInline
    def renderWithCopy(shared: Map[String, Float64], rows: RowShading, lw: Int32, lh: Int32, out: LayerOut, textures: Map[(String, Texture3d.ColorSpace), Vector[ShaderEval.TexData]],
                       materialTextures: Map[String, Vector[ShaderEval.TexData]], numbered: List[(Placed, Int32)], view: Mat4.Mat4, proj: Mat4.Mat4, cam: Camera3d.Camera3d, ssrSteps: Option[Int32],
                       earlyTris: Vector[Tri], earlyBins: Vector[List[Int32]],
                       seeTris: Vector[Tri], seeBins: Vector[List[Int32]], decalTris: Vector[Tri], decalBins: Vector[List[Int32]]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let base: Array[Float64, Global] = Array.repeat(Global, lw * lh * 4, 0.0);
        let depth: Array[Float64, Global] = Array.repeat(Global, lw * lh, 2.0);
        let first = rows#blended;
        let hasEarly = Vector.length(earlyTris) > 0;
        let firstDecalBins = if (hasEarly) Vector.repeat(lh, Nil) else decalBins;
        forEachRow(lh, renderRow({ blendedBins = firstDecalBins, depthOut = depth, blended = { tris = decalTris | first } | rows }, LayerOut.Rgba(base)));
        let m = rowMajorOf(proj);
        let clampColor = match out {
            case LayerOut.Argb(_) => true
            case LayerOut.Rgba(_) => false
        };
        let corner = Vector#{ Vector.get(0, m), Vector.get(5, m), Vector.get(10, m), Vector.get(11, m), Vector.get(2, m), Vector.get(6, m) };
        let makeCopy = () -> SoftRaster3d.OpaqueCopy.build(lw, lh, base, depth, corner, clampColor, rowFn -> forEachRow(lh, rowFn));
        let mipsOf = (copy: ShaderEval.HdrTexture) -> if (Option.isEmpty(ssrSteps)) Vector.empty() else SoftRaster3d.OpaqueCopy.mipsOf(copy, (rowCount, rowFn) -> forEachRow(rowCount, rowFn));
        let frameOf = (copy: ShaderEval.HdrTexture, mips: Vector[ShaderEval.HdrTexture]) -> { active = true, right = Camera3d.right(cam), up = Camera3d.up(cam), height = Int32.toFloat64(lh),
                                                         ssr = ssrSteps |> Option.map(steps -> { copy = copy, view = rowMajorOf(view), proj = m, steps = steps, mips = mips }) };
        let blended = rows#blended;
        let copy1 = makeCopy();
        if (hasEarly) {
            let frame1 = frameOf(copy1, mipsOf(copy1));
            let early = { lw = lw, tris = earlyTris, bins = earlyBins, inks = rows#inks,
                          blended = { tris = decalTris, env = { copy = frame1 | blended#env }, glassEnv = { copy = frame1 | blended#glassEnv } | blended },
                          blendedBins = decalBins, base = base, depth = depth, commitDepth = true };
            forEachRow(lh, renderSeeRow(early, LayerOut.Rgba(base)))
        } else ();
        let copy2 = if (hasEarly) makeCopy() else copy1;
        let frame = frameOf(copy2, if (List.exists(pair -> readsSsr(fst(pair)) and seesThrough(fst(pair)), numbered)) mipsOf(copy2) else Vector.empty());
        let see = { lw = lw, tris = seeTris, bins = seeBins, inks = rows#inks,
                    blended = { mats = matsWithCopy(shared, textures, materialTextures, numbered, blended#mats, copy2), env = { copy = frame | blended#env },
                                glassEnv = { copy = frame | blended#glassEnv } | blended },
                    blendedBins = rows#blendedBins, base = base, depth = depth, commitDepth = false };
        forEachRow(lh, renderSeeRow(see, out))
    }

    /// 行 y の 2 段目: 1 段目の色と奥行きの上へ、写しを読む不透明の物を手前のものだけ塗り（深度を書く）、半透明の物を重ねる。
    def renderSeeRow(rows: SeeShading, out: LayerOut, y: Int32): Unit \ IO = region rr {
        let lw = rows#lw;
        let tris = rows#tris;
        let inks = rows#inks;
        let blended = rows#blended;
        let mats = blended#mats;
        let bakes = blended#bakes;
        let env = blended#env;
        let psx = blended#psx;
        let quantize = psx#bits > 0;
        let depth: Array[Float64, rr] = Array.repeat(rr, lw, 2.0);
        let winner: Array[Int32, rr] = Array.repeat(rr, lw, -1);
        let w0: Array[Float64, rr] = Array.repeat(rr, lw, 0.0);
        let w1: Array[Float64, rr] = Array.repeat(rr, lw, 0.0);
        let rgba: Array[Float64, rr] = Array.repeat(rr, lw * 4, 0.0);
        unsafe { Read[Global], Write[Global] } as IO {
            List.range(0, lw) |> List.forEach(x -> {
                let i = y * lw + x;
                Array.put(Array.get(i, rows#depth), x, depth);
                Array.put(Array.get(i * 4, rows#base), x * 4, rgba);
                Array.put(Array.get(i * 4 + 1, rows#base), x * 4 + 1, rgba);
                Array.put(Array.get(i * 4 + 2, rows#base), x * 4 + 2, rgba);
                Array.put(Array.get(i * 4 + 3, rows#base), x * 4 + 3, rgba)
            })
        };
        let py = Int32.toFloat64(y) + 0.5;
        Vector.get(y, rows#bins) |> List.forEach(ti -> coverRow(rows#commitDepth, lw, py, tris, inks, mats, env#time, env#affine, ti, depth, winner, w0, w1));
        List.range(0, lw) |> List.forEach(x -> {
            let ti = Array.get(x, winner);
            if (ti >= 0) {
                let (r, g, b, a) = shadePixel(Vector.get(ti, tris), inks, mats, bakes, env, env#lights, env#fog, env#eye, env#lut, None, (x, y), Array.get(x, w0), Array.get(x, w1));
                let (qr, qg, qb) = if (quantize) SoftRaster3d.Psx.quantized(psx, x, y, (r, g, b)) else (r, g, b);
                Array.put(qr, x * 4, rgba);
                Array.put(qg, x * 4 + 1, rgba);
                Array.put(qb, x * 4 + 2, rgba);
                Array.put(a, x * 4 + 3, rgba)
            } else ()
        });
        Vector.get(y, rows#blendedBins) |> List.forEach(ti -> SoftRaster3d.Blended.blendRow(lw, y, blended, ti, depth, rgba));
        // WhyNot: 最後の段は深度を書き戻さない — 読む段が無く、行ごとに lw 回の書き込みが無駄になる。
        if (rows#commitDepth) unsafe { Read[Global], Write[Global] } as IO { List.range(0, lw) |> List.forEach(x -> Array.put(Array.get(x, depth), y * lw + x, rows#depth)) } else ();
        List.range(0, lw) |> List.forEach(x ->
            putLayer(out, y * lw + x, Array.get(x * 4, rgba), Array.get(x * 4 + 1, rgba), Array.get(x * 4 + 2, rgba), Array.get(x * 4 + 3, rgba)))
    }

    /// 視錐台の中にあって絵の引けるビルボードと、その絵の 1 段目。
    // WhyNot: renderLayer の本文に書かない — renderLayer の最適化が本文のラムダを全部抱えて、1 つの def の予算を超える。下の @DontInline の def も同じ。
    @DontInline
    def billboardsInViewOf(frustum: Frustum.Frustum, materialTextures: Map[String, Vector[ShaderEval.TexData]],
                           billboards: List[Scene3d.Billboard3d]): List[(Scene3d.BillboardFields, ShaderEval.TexData)] =
        billboards |> List.filter(b -> not Scene3d.isBillboardOutsideFrustum(frustum, b)) |> List.filterMap(b -> {
            let f = Scene3d.billboardFieldsOf(b);
            Map.get(f#texture, materialTextures) |> Option.flatMap(Vector.head) |> Option.map(tex -> (f, tex))
        })

    /// 材質のある置いた物ごとの Mat（材質の番号の順）。
    // WhyNot: 同じ Spec の材質を 1 つに束ねない — Spec に Eq が無く、束ねる鍵（JSON の字）を作る手間が組み直しと同じくらいかかる。
    @DontInline
    def materialsOf(shared: Map[String, Float64], textures: Map[(String, Texture3d.ColorSpace), Vector[ShaderEval.TexData]], materialTextures: Map[String, Vector[ShaderEval.TexData]],
                    numbered: List[(Placed, Int32)]): Vector[Mat] =
        numbered |> List.filterMap(pair -> {
            let fields = fst(pair)#fields;
            fields#material |> Option.map(matOf(shared, textures, materialTextures, fields#tint, Option.nonEmpty(Mesh3d.uvs(fields#mesh)), None))
        }) |> List.toVector

    /// mats のうち写しを読む材質（seesThroughPair）だけ、写し copy を渡して組み直した Mat（材質の番号の順）。ほかは mats のまま。
    @DontInline
    def matsWithCopy(shared: Map[String, Float64], textures: Map[(String, Texture3d.ColorSpace), Vector[ShaderEval.TexData]], materialTextures: Map[String, Vector[ShaderEval.TexData]],
                     numbered: List[(Placed, Int32)], mats: Vector[Mat], copy: ShaderEval.HdrTexture): Vector[Mat] =
        numbered |> List.filterMap(pair -> {
            let fields = fst(pair)#fields;
            fields#material |> Option.map(m ->
                if (seesThrough(fst(pair))) matOf(shared, textures, materialTextures, fields#tint, Option.nonEmpty(Mesh3d.uvs(fields#mesh)), Some(copy), m)
                else Vector.get(snd(pair), mats))
        }) |> List.toVector

    /// 材質のある置いた物ごとの screenAoOnBlend（材質の番号の順）。
    @DontInline
    def aoOnBlendOf(numbered: List[(Placed, Int32)]): Vector[Bool] =
        numbered |> List.filterMap(pair ->
            fst(pair)#fields#material |> Option.map(m -> Scene3d.materialFieldsOf(m)#screenAoOnBlend)) |> List.toVector

    /// 材質のある置いた物ごとの lightmap とベイクした影の旗（材質の番号の順）。
    // WhyNot: lightmap を Mat に入れない — Mat は材質の中身で、lightmap は置いた物ごと（同じ材質を別の光の場所に置く）。
    @DontInline
    def bakesOf(textures: Map[(String, Texture3d.ColorSpace), Vector[ShaderEval.TexData]], halves: Map[String, Vector[ShaderEval.HdrTexture]],
                numbered: List[(Placed, Int32)]): Vector[PlacedBake] =
        numbered |> List.filterMap(pair -> {
            let fields = fst(pair)#fields;
            fields#material |> Option.map(_ -> { lightmap = bakedOf(textures, halves, fields), shadowmask = Scene3d.Internal.Baked.isBakedFields(fields) })
        }) |> List.toVector

    /// 不透明の置いた物の三角形（視錐台の外と模様で消えた物は除く）。
    // WhyNot: 間引いた物を numberMaterials の前に除かない — 材質の番号（mats の並び）を置いた物の並びのまま保つ。
    @DontInline
    def solidTrisOf(view: Mat4.Mat4, proj: Mat4.Mat4, screen: Screen, lut: Texture3d.ColorLut, isDepth: Bool, windTime: Float64,
                    frustum: Frustum.Frustum, solidNumbered: List[(Placed, Int32)]): List[Tri] =
        solidNumbered |> List.flatMap(pair ->
            if (Scene3d.Backend.isOutsideFrustumFields(frustum, fst(pair)#fields) or Scene3d.Backend.isDitheredOutFields(fst(pair)#fields)) Nil
            else instanceTris(view, proj, screen, Some(lut), not isDoubleSided(fst(pair)), meshOpacityOf(isDepth, pair), Some(windTime), fst(pair), snd(pair)))

    /// 半透明の置いた物の三角形を、目 eye から遠い順に並べた物（視錐台の外と模様で消えた物は除く）。
    @DontInline
    def blendedTrisOf(view: Mat4.Mat4, proj: Mat4.Mat4, screen: Screen, lut: Texture3d.ColorLut, windTime: Float64,
                      frustum: Frustum.Frustum, eye: Vec3.Vec3, blendedNumbered: List[(Placed, Int32)]): Vector[Tri] =
        Scene3d.Backend.blendOrderOf(eye, pair -> fst(pair)#fields, blendedNumbered)
            |> List.filter(pair -> not Scene3d.Backend.isOutsideFrustumFields(frustum, fst(pair)#fields) and not Scene3d.Backend.isDitheredOutFields(fst(pair)#fields))
            |> List.flatMap(pair -> instanceTris(view, proj, screen, Some(lut), not isDoubleSided(fst(pair)), fst(pair)#fields#ditherOpacity, Some(windTime), fst(pair), snd(pair)))
            |> List.toVector

    /// ビルボードの三角形（placed の並びの番号を Ink の番号に使う）。
    @DontInline
    def billboardsTrisOf(view: Mat4.Mat4, proj: Mat4.Mat4, screen: Screen, cam: Camera3d.Camera3d,
                         placed: List[(Scene3d.BillboardFields, ShaderEval.TexData)]): List[Tri] =
        List.zipWithIndex(placed) |> List.flatMap(entry -> {
            let (index, (f, _)) = entry;
            billboardTris(view, proj, screen, cam, index, f)
        })

    /// 場面の光（影の地図を描いた後の物）。picked = Scene3d.Backend.pickLights で選んだ場面。奥行きの書き出し（isDepth）ではスポットと点光源の影を描かない。
    @DontInline
    def sceneLightsOf(scene: Scene3d.Scene3dCmd, picked: Scene3d.Scene3dCmd, isDepth: Bool, materialTextures: Map[String, Vector[ShaderEval.TexData]],
                      solid: List[Placed]): Lights \ IO =
        let textureOf = (name: String) -> Map.get(name, materialTextures) |> Option.flatMap(Vector.head);
        let casters = List.filter(castsShadow, solid);
        let shadow = if (isDepth) None else SoftRaster3d.ShadowMaps.buildSpotShadow(casters, picked#spotLights);
        let sun = SoftRaster3d.ShadowMaps.buildSunLight(casters, textureOf, scene);
        let pointShadows = if (isDepth) None else SoftRaster3d.PointShadows.build(casters, textureOf, picked);
        SoftRaster3d.PointShadows.withSceneLighting(pointShadows, picked, compileLinearLights(picked#environment, picked#pointLights, picked#spotLights, shadow, sun))

    /// 置いた物が影の地図に描かれるか（withInstanceCastShadows）。
    def castsShadow(p: Placed): Bool = Scene3d.Internal.Instances.castsShadowFields(p#fields)

    /// デカールの板の材質を持つ置いた物か。
    def isDecal(p: Placed): Bool = p#fields#material |> Option.exists(m -> Scene3d.materialFieldsOf(m)#decal)

    /// 置いた物の材質が映り込みを写しの上で辿るか（ScreenSpace で、metallicRoughness が付いている）。辿る物は写し 1 を読むので、写し 1 の後に描く。
    def readsSsr(p: Placed): Bool = p#fields#material |> Option.exists(m -> {
        let f = Scene3d.materialFieldsOf(m);
        f#reflections == Scene3d.Reflections.ScreenSpace and Option.nonEmpty(f#metallicRoughnessShade)
    })

    /// 置いた物の材質が奥の透ける読み（SceneColor・SceneDepthDifference）を持つか。持つ物は不透明の物を描き終えた写しを読むので、写しの後に描く。
    def seesThrough(p: Placed): Bool = p#fields#material |> Option.exists(m -> force Scene3d.materialFieldsOf(m)#seesThrough)

    /// 置いた物の材質が両面（doubleSided）か。
    def isDoubleSided(p: Placed): Bool =
        p#fields#material |> Option.exists(m -> Scene3d.materialFieldsOf(m)#doubleSided)

    /// 1 行を塗る時に要る、場面ごとに 1 回だけ組んだ物（lw = 層の幅・不透明の三角形と行ごとの番号・半透明の物と行ごとの番号・
    /// 何も覆わない画素の色・深さの帯）。材質・lightmap・塗りの材料は blended と同じ物を使う。
    type alias RowShading = { lw = Int32, tris = Vector[Tri], bins = Vector[List[Int32]], inks = Vector[Ink],
                              blended = SoftRaster3d.Blended.BlendedShading, blendedBins = Vector[List[Int32]],
                              fill = Int32 -> Int32 -> (Float64, Float64, Float64, Float64), depthBand = Option[(Float64, Float64)],
                              depthOut = Array[Float64, Global] }

    /// 写しの後に塗る物の材料（写しを読む不透明の物と半透明の物）。base = 写しの前の層（1 画素に r, g, b, α の 4 つ・上が 0 の行）・depth = 写しの前の奥行き（NDC・何も覆わない画素は 2）。
    /// blended の mats は写しを読む材質を写しつきで組み直した物・blended の env と glassEnv は写しの入力を持つ。
    type alias SeeShading = { lw = Int32, tris = Vector[Tri], bins = Vector[List[Int32]], inks = Vector[Ink], blended = SoftRaster3d.Blended.BlendedShading,
                              blendedBins = Vector[List[Int32]], base = Array[Float64, Global], depth = Array[Float64, Global], commitDepth = Bool }

    /// 写しを読む葉の入力のうち場面ごとに決まる物。active = 写しを持つ描きか・right・up = 目の向きの右と上（長さ 1）・height = 層の高さ（行は下が 0）。
    type alias CopyFrame = { active = Bool, right = Vec3.Vec3, up = Vec3.Vec3, height = Float64, ssr = Option[SoftRaster3d.Internal.ScreenReflections.Source] }

    /// 写しを読む葉の画素ごとの入力（ShaderEval.evalMaterial3dMipCopy の引数）。
    type alias CopyInput = { active = Bool, fragX = Float64, fragY = Float64, bendX = Float64, bendY = Float64, viewDistance = Float64, viewY = Float64 }

    /// 行 y を塗って out へ書く。1 段目で画素ごとに一番手前の不透明の三角形を選んで塗り、その行に半透明の物があれば上に重ねる。
    // WhyNot: renderLayer のラムダの中に書かない — 場面の値と行の配列を 1 つのラムダで閉じると、型推論の式が新しい Flix の上限
    // （E7352）を超える。欄は行ごとに 1 回だけ引き、画素のループには取り出した値を渡す（shadePixel の WhyNot）。
    def renderRow(rows: RowShading, out: LayerOut, y: Int32): Unit \ IO = region rr {
        let lw = rows#lw;
        let tris = rows#tris;
        let inks = rows#inks;
        let blended = rows#blended;
        let mats = blended#mats;
        let bakes = blended#bakes;
        let env = blended#env;
        let lights = env#lights;
        let fog = env#fog;
        let eye = env#eye;
        let lut = env#lut;
        let depthBand = rows#depthBand;
        let fill = rows#fill;
        let psx = blended#psx;
        let quantize = psx#bits > 0 and Option.isEmpty(depthBand);
        let depth: Array[Float64, rr] = Array.repeat(rr, lw, 2.0);
        let winner: Array[Int32, rr] = Array.repeat(rr, lw, -1);
        let w0: Array[Float64, rr] = Array.repeat(rr, lw, 0.0);
        let w1: Array[Float64, rr] = Array.repeat(rr, lw, 0.0);
        let py = Int32.toFloat64(y) + 0.5;
        Vector.get(y, rows#bins) |> List.forEach(ti -> coverRow(false, lw, py, tris, inks, mats, env#time, env#affine, ti, depth, winner, w0, w1));
        let depthOut = rows#depthOut;
        if (Array.length(depthOut) > 0) unsafe { Read[Global], Write[Global] } as IO { List.range(0, lw) |> List.forEach(x -> Array.put(Array.get(x, depth), y * lw + x, depthOut)) } else ();
        let blendedRow = Vector.get(y, rows#blendedBins);
        let shadeAt = (x: Int32) -> {
            let ti = Array.get(x, winner);
            if (ti < 0) fill(x, y)
            else if (quantize) {
                let (r, g, b, a) = shadePixel(Vector.get(ti, tris), inks, mats, bakes, env, lights, fog, eye, lut, depthBand, (x, y),
                                              Array.get(x, w0), Array.get(x, w1));
                let (qr, qg, qb) = SoftRaster3d.Psx.quantized(psx, x, y, (r, g, b));
                (qr, qg, qb, a)
            }
            else shadePixel(Vector.get(ti, tris), inks, mats, bakes, env, lights, fog, eye, lut, depthBand, (x, y), Array.get(x, w0), Array.get(x, w1))
        };
        if (List.isEmpty(blendedRow))
            List.range(0, lw) |> List.forEach(x -> {
                let (r, g, b, a) = shadeAt(x);
                putLayer(out, y * lw + x, r, g, b, a)
            })
        else {
            let rgba: Array[Float64, rr] = Array.repeat(rr, lw * 4, 0.0);
            List.range(0, lw) |> List.forEach(x -> {
                let (r, g, b, a) = shadeAt(x);
                Array.put(r, x * 4, rgba);
                Array.put(g, x * 4 + 1, rgba);
                Array.put(b, x * 4 + 2, rgba);
                Array.put(a, x * 4 + 3, rgba)
            });
            blendedRow |> List.forEach(ti -> SoftRaster3d.Blended.blendRow(lw, y, blended, ti, depth, rgba));
            List.range(0, lw) |> List.forEach(x ->
                putLayer(out, y * lw + x, Array.get(x * 4, rgba), Array.get(x * 4 + 1, rgba), Array.get(x * 4 + 2, rgba), Array.get(x * 4 + 3, rgba)))
        }
    }

    /// 画素ループの外で 1 回だけ計算した値を、そのまま返す。
    // WhyNot: `let x = 式` で直に置かない — Flix 0.78 の最適化は、純粋な let の値がラムダの中で 1 回だけ使われると
    // 式をラムダの中へ書き写すので、三角形の組み立てが行ごとに走る（SoftRaster.onceOutsideLoop と同じ罠）。
    def hoist(rc: Region[r], x: a): a \ Read[r] + Write[r] = Ref.get(Ref.fresh(rc, x))

    /// 行 0..n−1 を rowFn で塗る。行どうしは互いの画素を読まないので、Java の並列ストリームでコアの数だけ並べる
    /// （SoftRaster.shadeAll と同じく FGE_SOFT_SERIAL=1 なら 1 本で回す）。
    def forEachRow(n: Int32, rowFn: Int32 -> Unit \ IO): Unit \ IO =
        let serial = System.getenv("FGE_SOFT_SERIAL");
        let range = IntStream.range(0, n);
        let stream = if (not Objects.isNull(serial) and serial == "1") range else range.parallel();
        stream.forEach(new IntConsumer {
            def accept(_this: IntConsumer, i: Int32): Unit \ IO = rowFn(i)
        })

    /// 置いた物を光の目 eye から見た n × n の深度の地図（SoftRaster3d.ShadowMaps.buildShadowMap と同じ形。視錐台の間引きは eye の行列から作る）。
    /// engine の開発用の口: 正射影の三角形の道を gl-parity と単体テストが確かめる。
    pub def buildDepthMap(instances: List[Scene3d.Instance3d], eye: LightEye, n: Int32): Vector[Float64] \ IO =
        SoftRaster3d.ShadowMaps.buildShadowMap(instances |> List.map(placedOf), SoftRaster3d.ShadowMaps.noBillboards(), eye, Frustum.ofClipMatrix(Mat4.mul(eye#proj, eye#view)), n)

    def inkOf(tex: ShaderEval.TexData, f: Scene3d.BillboardFields): Ink =
        let r = f#sourceRect;
        let x0 = Int32.max(0, Int32.min(tex#width - 1, SoftRaster3d.Internal.floorInt(r#position#x)));
        let y0 = Int32.max(0, Int32.min(tex#height - 1, SoftRaster3d.Internal.floorInt(r#position#y)));
        let x1 = Int32.max(x0 + 1, Int32.min(tex#width, SoftRaster3d.Internal.floorInt(r#position#x + r#size#x)));
        let y1 = Int32.max(y0 + 1, Int32.min(tex#height, SoftRaster3d.Internal.floorInt(r#position#y + r#size#y)));
        let tint = Texture3d.srgbToLinearColor(f#tint);
        Ink.Ink(tex, x0, y0, x1, y1, tint#r, tint#g, tint#b, f#lit, f#lit and f#receiveShadows, f)

    // ── 三角形を組む ─────────────────────────────────────

    /// 三角形の道の射影の種類。Perspective(near) は w = 目の座標の −z で w ≥ near の側を残す・Orthographic は w = 1 で z ≥ −w の側を残す。
    // WhyNot: 正射影の道を Mat4 の 4 行目から読み分けない — Mat4 は閉じた型で 4 行目を読めない。
    pub enum Projection {
        case Perspective(Float64)
        case Orthographic
    }

    /// 三角形を写す画面。vertexSnap = 頂点の x・y を丸める格子（画素。0 で丸めない）・affine = 材質の uv をアフィンへ寄せる割合（Scene3d.PsxLook。0 なら頂点にアフィンの材料を書かない）。
    type alias Screen = { w = Float64, h = Float64, projection = Projection, vertexSnap = Float64, affine = Float64 }

    /// 影の地図を描く光の目。
    pub type alias LightEye = { view = Mat4.Mat4, proj = Mat4.Mat4, projection = Projection }

    /// clip の段の頂点（stride() 個）。w は透視なら目の座標の −z（Mat4.perspective の 4 行目が (0, 0, −1, 0)）・正射影なら 1。
    /// restOf = w を受けて、色 3・uv 2・タンジェント 4・2 本目の uv 2・アフィンの uv の材料 2 の欄を返す。
    // WhyNot: proj × view の 1 本の行列で w を出さない — Mat4 は閉じた型で 4 行目を読めず、apply は w を返さない。
    // WhyNot: アフィンの材料を clip の後で足さない — 頂点ごとに欄の写しが 1 回増え、アフィンを切った場面まで重くなる。
    def clipVertex(projection: Projection, view: Mat4.Mat4, proj: Mat4.Mat4, p: Vec3.Vec3, n: Vec3.Vec3, restOf: Float64 -> Vector[Float64]): Vector[Float64] =
        let e = Mat4.apply(view, p);
        let c = Mat4.apply(proj, e);
        let w = match projection {
            case Projection.Perspective(_) => 0.0 - e#z
            case Projection.Orthographic   => 1.0
        };
        Vector.append(Vector#{ c#x, c#y, c#z, w, p#x, p#y, p#z, n#x, n#y, n#z }, restOf(w))

    /// 不透明の物 pair（置いた物, 材質の番号）を塗る時の、画素の模様で残す割合。奥行きの書き出しでは材質の無い物を透かさない
    /// （GL と WebGPU の奥行きだけの frag が透かさないのと同じ。docs/scene3d.md の「画素の模様で透かす」）。
    def meshOpacityOf(isDepth: Bool, pair: (Placed, Int32)): Float64 =
        let (placed, mat) = pair;
        if (isDepth and mat < 0) 1.0 else placed#fields#ditherOpacity

    /// 置いた物 placed の三角形（頂点は placedOf で曲げた後の物）。opacity = 画素の模様で残す割合（Scene3d.withDitherOpacity。1 で全部）・mat = 材質の番号（−1 なら頂点の色 × tint を色の欄に、それ以外は頂点の色だけを入れる）。
    /// lut が Some なら、材質の無い物の頂点の色と tint を線形の量へ戻してから掛ける（材質のある物の頂点の色は戻さない — Spec の出口で戻す）。
    /// None は色を読まない影の地図の道。
    /// タンジェントの xyz は world の左上 3×3 で写し（法線の normalMatrix ではない）、world が裏返す行列なら w の符号も裏返す。
    /// cull が真なら裏の三角形を捨てる。windTime = 材質の頂点の変形（Scene3d.withWind・withWaves）で world の頂点を動かす時刻（場面の time。GPU の uTime と同じ値）・
    /// 波の材質は法線を波の式で置き換え、タンジェントをその法線に垂直へ直す（GPU の頂点シェーダーと同じ）・
    /// None なら動かさない（影の地図の道。GPU の影の pass も材質を見ずに描く）。
    def instanceTris(view: Mat4.Mat4, proj: Mat4.Mat4, screen: Screen, lut: Option[Texture3d.ColorLut], cull: Bool, opacity: Float64, windTime: Option[Float64],
                     placed: Placed, mat: Int32): List[Tri] =
        let f = placed#fields;
        let world = f#world;
        let wind = windTime |> Option.flatMap(t -> f#material |> Option.map(Scene3d.materialFieldsOf) |> Option.filter(Scene3d.Internal.Wind.isOffset)
                                               |> Option.map(m -> (Scene3d.Internal.Wind.uniformOf(m), t)));
        let waves = wind |> Option.filter(vt -> Scene3d.Internal.Wind.isWaves(fst(vt)));
        let rawColors = Mesh3d.colors(f#mesh);
        let offsetAt = (k: Int32) -> match wind {
            case None         => Vec3.zero()
            case Some((v, t)) =>
                let local = vec3At(placed#positions, k);
                Scene3d.Internal.Wind.offsetOfAny(v, local, Mat4.apply(world, local), Vector.get(k * 3, rawColors), t)
        };
        let worldAt = (k: Int32) -> Vec3.add(Mat4.apply(world, vec3At(placed#positions, k)), offsetAt(k));
        let nm = Mat4.normalMatrix(world);
        let normalAt = (k: Int32) -> match waves {
            case None         => Vec3.normalized(Mat4.applyDir(nm, vec3At(placed#normals, k)))
            case Some((v, t)) => Scene3d.Internal.Wind.waveNormalOfValues(v, Mat4.apply(world, vec3At(placed#positions, k)), Vector.get(k * 3, rawColors), t)
        };
        let tangentAt = (k: Int32, xyz: Vec3.Vec3) -> {
            let moved = Vec3.normalized(Mat4.applyDir(world, xyz));
            if (Option.isEmpty(waves)) moved
            else { let n = normalAt(k); Vec3.normalized(Vec3.sub(moved, Vec3.mul(n, Vec3.dot(n, moved)))) }
        };
        let flip = if (SoftRaster3d.Internal.linearDeterminant(world) < 0.0) -1.0 else 1.0;
        let cs = match (mat < 0, lut) {
            case (true, Some(table)) => Mesh3d.colors(f#mesh) |> Vector.map(c -> Texture3d.srgbToLinearLut(table, c))
            case _                   => Mesh3d.colors(f#mesh)
        };
        let uvs = Mesh3d.uvs(f#mesh);
        let uvs2 = Mesh3d.uvs2(f#mesh);
        let tint = if (mat < 0 and Option.nonEmpty(lut)) Texture3d.srgbToLinearColor(f#tint)
                   else if (mat < 0) f#tint
                   else { r = 1.0, g = 1.0, b = 1.0 };
        let affineOn = screen#affine > 0.0;
        let surfaceAt = (k: Int32, cw: Float64) -> {
            let (u, v) = match uvs {
                case Some(uv) => (Vector.get(k * 2, uv), Vector.get(k * 2 + 1, uv))
                case None     => (0.0, 0.0)
            };
            let (t, w) = match placed#tangents {
                case Some(ts) => let (xyz, tw) = vec4At(ts, k); (tangentAt(k, xyz), tw * flip)
                case None     => (Vec3.zero(), 0.0)
            };
            let (u2, v2) = match uvs2 {
                case Some(uv) => (Vector.get(k * 2, uv), Vector.get(k * 2 + 1, uv))
                case None     => (0.0, 0.0)
            };
            let d = offsetAt(k);
            Vector#{ Vector.get(k * 3, cs) * tint#r, Vector.get(k * 3 + 1, cs) * tint#g, Vector.get(k * 3 + 2, cs) * tint#b,
                     u, v, t#x, t#y, t#z, w, u2, v2, if (affineOn) u * cw else 0.0, if (affineOn) v * cw else 0.0, d#x, d#y, d#z }
        };
        let vertices = List.range(0, Mesh3d.vertexCount(f#mesh)) |> List.map(k ->
            snapVertex(screen, clipVertex(screen#projection, view, proj, worldAt(k),
                                          normalAt(k), cw -> surfaceAt(k, cw))))
            |> List.toVector;
        let idx = Mesh3d.indices(f#mesh);
        List.range(0, Vector.length(idx) / 3) |> List.flatMap(t ->
            screenTris(screen, cull, -1, mat, opacity,
                       Vector.get(Vector.get(t * 3, idx), vertices) ::
                       Vector.get(Vector.get(t * 3 + 1, idx), vertices) ::
                       Vector.get(Vector.get(t * 3 + 2, idx), vertices) :: Nil))

    /// ビルボード 1 枚の三角形 2 枚。四角はカメラの right / up に沿って立て、anchor の点を position に合わせる。
    /// uv の欄には絵の px（region の中）を入れる。
    // WhyNot: 裏を捨てない — 四角はいつもカメラへ向くので、裏になるのは size が負の時だけで、それは左右・上下の反転として描く。
    def billboardTris(view: Mat4.Mat4, proj: Mat4.Mat4, screen: Screen, cam: Camera3d.Camera3d,
                      index: Int32, f: Scene3d.BillboardFields): List[Tri] =
        billboardQuadTris(view, proj, screen, { right = Camera3d.right(cam), up = Camera3d.up(cam), facing = Vec3.mul(Camera3d.forward(cam), -1.0) }, index, f)

    /// ビルボード 1 枚の三角形 2 枚を、板の横 right・縦 up・法線 facing で立てる（見える板はカメラの向き・影の地図の板は太陽へ向けた向き）。
    def billboardQuadTris(view: Mat4.Mat4, proj: Mat4.Mat4, screen: Screen, basis: { right = Vec3.Vec3, up = Vec3.Vec3, facing = Vec3.Vec3 },
                  index: Int32, f: Scene3d.BillboardFields): List[Tri] =
        let right = basis#right;
        let up = basis#up;
        let facing = basis#facing;
        let r = f#sourceRect;
        let corner = (u: Float64, v: Float64) -> {
            let p = Vec3.add(f#position, Vec3.add(Vec3.mul(right, (u - f#anchor#x) * f#size#x),
                                                  Vec3.mul(up, (f#anchor#y - v) * f#size#y)));
            snapVertex(screen, clipVertex(screen#projection, view, proj, p, facing,
                                          _ -> Vector#{ 1.0, 1.0, 1.0, r#position#x + u * r#size#x, r#position#y + v * r#size#y, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0 }))
        };
        let tl = corner(0.0, 0.0);
        let tr = corner(1.0, 0.0);
        let br = corner(1.0, 1.0);
        let bl = corner(0.0, 1.0);
        List.append(screenTris(screen, false, index, -1, 1.0, tl :: tr :: br :: Nil),
                    screenTris(screen, false, index, -1, 1.0, tl :: br :: bl :: Nil))

    def snapVertex(screen: Screen, v: Vector[Float64]): Vector[Float64] = SoftRaster3d.Psx.snapVertex(screen#vertexSnap, (screen#w, screen#h), v)

    /// clip の段の三角形を手前の面で切り（clipNear）、扇に割って画面へ写す。cull が真なら画面で反時計回り（裏）の物を捨てる。
    def screenTris(screen: Screen, cull: Bool, ink: Int32, mat: Int32, opacity: Float64, tri: List[Vector[Float64]]): List[Tri] =
        match List.map(projectVertex(screen), clipNear(screen#projection, tri)) {
            case v0 :: rest =>
                List.zip(rest, List.drop(1, rest)) |> List.filterMap(pair -> {
                    let (v1, v2) = pair;
                    let area = SoftRaster3d.Internal.signedArea(v0, v1, v2);
                    if (Float64.abs(area) < 1.0e-12 or (cull and area < 0.0)) None
                    else Some(Tri.Tri(Vector.append(v0, Vector.append(v1, v2)), area, ink, mat, opacity))
                })
            case Nil => Nil
        }

    /// 多角形を手前の面の内側だけ残して切る（Sutherland–Hodgman。欄は全部 clip 空間でまっすぐつなぐ）。
    /// 透視は w ≥ near・正射影は z ≥ −w（far 側は切らない — どちらも今の道が奥を切らない）。
    def clipNear(projection: Projection, poly: List[Vector[Float64]]): List[Vector[Float64]] =
        let inside = (v: Vector[Float64]) -> match projection {
            case Projection.Perspective(near) => Vector.get(3, v) >= near
            case Projection.Orthographic      => Vector.get(2, v) + Vector.get(3, v) >= 0.0
        };
        let next = List.append(List.drop(1, poly), List.take(1, poly));
        List.zip(poly, next) |> List.flatMap(edge -> {
            let (a, b) = edge;
            let cut = _ -> {
                let t = match projection {
                    case Projection.Perspective(near) =>
                        let wa = Vector.get(3, a);
                        let wb = Vector.get(3, b);
                        (near - wa) / (wb - wa)
                    case Projection.Orthographic      =>
                        let da = Vector.get(2, a) + Vector.get(3, a);
                        let db = Vector.get(2, b) + Vector.get(3, b);
                        da / (da - db)
                };
                Vector.zipWith((x, y) -> x + (y - x) * t, a, b)
            };
            match (inside(a), inside(b)) {
                case (true, true)   => b :: Nil
                case (true, false)  => cut(()) :: Nil
                case (false, true)  => cut(()) :: b :: Nil
                case (false, false) => Nil
            }
        })

    /// clip の段の頂点を画面の段へ（先頭 4 つを 画面 x, y・NDC の z・1 / w に替える）。
    def projectVertex(screen: Screen, v: Vector[Float64]): Vector[Float64] =
        let invW = 1.0 / Vector.get(3, v);
        let sx = (Vector.get(0, v) * invW + 1.0) / 2.0 * screen#w;
        let sy = (1.0 - Vector.get(1, v) * invW) / 2.0 * screen#h;
        let sz = Vector.get(2, v) * invW;
        Vector.mapWithIndex((i, x) -> if (i == 0) sx else if (i == 1) sy else if (i == 2) sz else if (i == 3) invW else x, v)

    /// 行ごとに、その行の画素の中心を通る三角形の番号（番号の小さい順）。
    def binRows(rc: Region[r], lh: Int32, tris: Vector[Tri]): Vector[List[Int32]] \ Read[r] + Write[r] =
        let bins: Array[List[Int32], r] = Array.repeat(rc, lh, Nil);
        // 後ろの三角形から先頭へ積むので、各行の並びは番号の小さい順になる（同じ深さなら先に渡した物が勝つ）。
        List.range(0, Vector.length(tris)) |> List.reverse |> List.forEach(ti -> {
            let Tri.Tri(v, _, _, _, _) = Vector.get(ti, tris);
            let s = stride();
            let ys = Vector.get(1, v) :: Vector.get(1 + s, v) :: Vector.get(1 + s * 2, v) :: Nil;
            let lo = Int32.max(0, SoftRaster3d.Internal.ceilInt(List.foldLeft(Float64.min, 1.0e18, ys) - 0.5));
            let hi = Int32.min(lh - 1, SoftRaster3d.Internal.floorInt(List.foldLeft(Float64.max, -1.0e18, ys) - 0.5));
            List.range(lo, hi + 1) |> List.forEach(y -> Array.put(ti :: Array.get(y, bins), y, bins))
        });
        Array.toVector(bins)

    // ── 塗る ─────────────────────────────────────────────

    /// 奥行きで補正した重み（perspectiveWeights の値）の、横隣と縦隣の画素の組。
    type alias NeighborWeights = ((Float64, Float64, Float64, Float64), (Float64, Float64, Float64, Float64))

    /// 外向きの法線 n（長さ 1）を、同じ法線マップの絵を 2 通りで読んだ rgb a・b とタンジェント raw・w で傾けた法線（GL の applyNormalLayers と同じ式）。
    /// 2 通りの傾き (x, y, z) を足して（x・y は足し算・z は掛け算。Unity の Normal Blend の既定と同じ）長さ 1 に戻す。strengths = (1 通り目, 2 通り目) の強さ。
    /// 2 通り目の強さが 0 なら 2 通り目の z は 1（足さない）。
    // WhyNot: Reoriented Normal Mapping にしない — 水や細かい凹凸の小さな傾きでは差が見えず、式が長くなって GPU と CPU の照らしが増える。
    pub def applyNormalLayers(n: Vec3.Vec3, raw: Vec3.Vec3, w: Float64, strengths: (Float64, Float64), a: (Float64, Float64, Float64), b: (Float64, Float64, Float64)): Vec3.Vec3 =
        let ortho = Vec3.sub(raw, Vec3.mul(n, Vec3.dot(n, raw)));
        if (Vec3.dot(ortho, ortho) < 1.0e-12) n
        else {
            let t = Vec3.normalized(ortho);
            let bitangent = Vec3.mul(Vec3.cross(n, t), w);
            let (sa, sb) = strengths;
            let ((ar, ag, ab), (br, bg, bb)) = (a, b);
            let (mx, my) = ((ar * 2.0 - 1.0) * sa + (br * 2.0 - 1.0) * sb, (ag * 2.0 - 1.0) * sa + (bg * 2.0 - 1.0) * sb);
            let mz = (ab * 2.0 - 1.0) * (if (0.0 < sb) bb * 2.0 - 1.0 else 1.0);
            let p = Vec3.add(Vec3.add(Vec3.mul(t, mx), Vec3.mul(bitangent, my)), Vec3.mul(n, mz));
            if (Vec3.dot(p, p) < 1.0e-12) n else Vec3.normalized(p)
        }

    /// 外向きの法線 n（長さ 1）を、タンジェント raw（長さはそろえない）・w（±1）と法線マップの rgb c で傾けた法線（式はファイルの頭）。
    /// GL の applyNormalMap（Render3dGlsl）と同じ式で、gl-parity の式の行が値をそろえて確かめる。
    // WhyNot: 長さ 0 のタンジェントで傾けない — 長さ 1 にそろえられず、画素の法線が 0 になる。GL も同じ画素は n のまま。
    pub def applyNormalMap(n: Vec3.Vec3, raw: Vec3.Vec3, w: Float64, strength: Float64, c: (Float64, Float64, Float64)): Vec3.Vec3 =
        let ortho = Vec3.sub(raw, Vec3.mul(n, Vec3.dot(n, raw)));
        if (Vec3.dot(ortho, ortho) < 1.0e-12) n
        else {
            let t = Vec3.normalized(ortho);
            let b = Vec3.mul(Vec3.cross(n, t), w);
            let (cr, cg, cb) = c;
            let (mx, my, mz) = ((cr * 2.0 - 1.0) * strength, (cg * 2.0 - 1.0) * strength, cb * 2.0 - 1.0);
            let p = Vec3.add(Vec3.add(Vec3.mul(t, mx), Vec3.mul(b, my)), Vec3.mul(n, mz));
            if (Vec3.dot(p, p) < 1.0e-12) n else Vec3.normalized(p)
        }

    /// 画素の色を塗る時に場面ごとに決まっている物。lut = 頂点ごと・画素ごとの色の変換の表。
    /// reflection = metallic と roughness を持つ材質の映り込みに使う空の 3 色と curve（線形の量。LightModel3d.reflectionSkyOf）。
    /// environment = 場面の環境マップ（Some なら映り込みは空の 3 色の代わりに絵を読む）。
    /// affine = 材質の uv をアフィンへ寄せる割合（Scene3d.Psx.affineOf・奥行きの書き出しの場面は 0）。
    /// ao = 画面の上の SSAO の mask（+ao の場面の不透明の物だけ。半透明の物の env は None）・copy = 写しを読む葉の入力（写しの後に塗る時だけ active）。
    type alias ShadeEnv = { time = Float64, lights = Lights, fog = Fog, eye = (Float64, Float64, Float64), lut = Texture3d.ColorLut,
                            reflection = SoftRaster3d.Internal.SkyColors, environment = Option[SoftRaster3d.Internal.EnvironmentLookup], affine = Float64,
                            ao = Option[SoftRaster3d.ScreenEffects.Mask], copy = CopyFrame }

}
