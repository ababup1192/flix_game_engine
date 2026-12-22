mod Render3d.Light {
    use Render3d.{LightData}

    /// 場面の PS1 風の値の uniform（色の段の数 2^bits − 1・ディザの表の番号・ディザの強さ・アフィンの割合）。GL の uPsx と WGSL の R3dLight の psx。
    pub def psxValuesOf(scene: Scene3d.Scene3dCmd): Array[Float32, Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let psx = scene#psx;
        Array#{ RenderUtil.f32(Int32.toFloat64(Int32.leftShift(1, Scene3d.Psx.colorDepthOf(psx)) - 1)), RenderUtil.f32(Int32.toFloat64(Scene3d.Psx.patternCode(psx#dither))),
                RenderUtil.f32(Scene3d.Psx.ditherStrengthOf(psx)), RenderUtil.f32(Scene3d.Psx.affineOf(psx)) } @ Global
    }

    /// 光を uniform の並びへ詰める（点光源・スポットは選んだ後の物）。PS1 風の値（psx・vertexSnap）も詰める。psxTarget（描き先の矩形）は 0 のままで、描き手が描き先を決めた所で入れる。光の color・ambient・かすみの色は線形の量へ戻してから詰める
    /// （hemisphere・intensity・range は線形の量のまま）。
    /// environmentLevels = 場面の環境マップの絵の段の数（環境マップが無い場面は 0。Render3d.GlMaterial.bindEnvironmentMap の答え）。
    pub def lightDataOf(scene: Scene3d.Scene3dCmd, environmentLevels: Int32): LightData \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let toLinear = Texture3d.srgbToLinearColor;
        let env = { ambient = toLinear(scene#environment#ambient),
                    fog = scene#environment#fog |> Option.map(f -> { color = toLinear(f#color) | f }) | scene#environment };
        let eye = scene#camera#eye;
        let points = scene#pointLights |> List.map(l -> { color = toLinear(l#color) | l });
        let spots = scene#spotLights |> List.map(l -> { color = toLinear(l#color) | l });
        let pointPos = Array.repeat(Global, 3 * Scene3d.maxPointLights(), 0.0f32);
        let pointColor = Array.repeat(Global, 3 * Scene3d.maxPointLights(), 0.0f32);
        let pointRange = Array.repeat(Global, Scene3d.maxPointLights(), 1.0f32);
        points |> List.forEachWithIndex((i, l) -> {
            fillVec3(pointPos, i, l#position);
            fillVec3(pointColor, i, Vec3.mul(colorVec(l#color), l#intensity));
            Array.put(RenderUtil.f32(Float64.max(0.000001, l#range)), i, pointRange)
        });
        let spot = spotArrays(spots);
        let fogColor = Array.repeat(Global, 3, 0.0f32);
        let fogRange = Array.repeat(Global, 2, 0.0f32);
        env#fog |> Option.forEach(f -> {
            fillVec3(fogColor, 0, colorVec(f#color));
            Array.put(RenderUtil.f32(f#near), 0, fogRange);
            Array.put(RenderUtil.f32(f#far), 1, fogRange)
        });
        let ambient = Array.repeat(Global, 3, 0.0f32);
        fillVec3(ambient, 0, colorVec(env#ambient));
        let eyeArray = Array.repeat(Global, 3, 0.0f32);
        fillVec3(eyeArray, 0, eye);
        let reflection = LightModel3d.reflectionSkyOf(scene);
        let skySun = skySunUniformsOf(scene#sky);
        let reflectArray = (c: Color) -> { let a = Array.repeat(Global, 3, 0.0f32); fillVec3(a, 0, colorVec(c)); a };
        let environment = environmentUniforms(scene, environmentLevels);
        let sun = sunUniforms(scene);
        let (skyContribution, sh) = Scene3d.Internal.SkyIrradiance.valuesOf(scene);
        { psx = psxValuesOf(scene), sh = Vector.toArray(Global, Vector.map(RenderUtil.f32, sh)), skyContribution = RenderUtil.f32(skyContribution),
          psxTarget = Array.repeat(Global, 4, 0.0f32), copyFrame = Array.repeat(Global, 4, 0.0f32), aoValues = Array.repeat(Global, 4, 0.0f32), vertexSnap = RenderUtil.f32(Scene3d.Psx.vertexSnapOf(scene#psx)),
          sunDir = sun#direction, sunColor = sun#color, inverseUnitsPerMeterSquared = RenderUtil.f32(inverseUnitsPerMeterSquaredOf(scene)), ambient = ambient, hemisphere = RenderUtil.f32(env#hemisphere), toonSteps = env#toonSteps,
          localLights = Render3d.LocalLightValues.LocalLightValues(List.length(points), pointPos, pointColor, pointRange,
              List.length(spots), spot#position, spot#direction, spot#color,
              spot#range, spot#cone),
          fogOn = if (Option.isEmpty(env#fog)) 0 else 1, fogColor = fogColor, fogRange = fogRange, eye = eyeArray,
          reflections = Render3d.ReflectionValues.ReflectionValues(reflectArray(reflection#zenith), reflectArray(reflection#horizon), reflectArray(reflection#ground),
              RenderUtil.f32(reflection#curve),
              skySun#direction, skySun#disk, skySun#glow,
              environment#on, environment#boxOn, environment#boxMin, environment#boxMax,
              environment#boxCenter, environment#levels, environment#intensity,
              environmentSrgbOf(scene#environmentMap)) }
    }

    /// 空の太陽の uniform（uSkySunDir = 太陽への向きと glowPower・uSkySunDisk = 円盤の色と innerCos・uSkySunGlow = にじみの色と outerCos。値は LightModel3d.skySunValuesOf）。
    pub def skySunUniformsOf(sky: Option[Scene3d.Sky3d]): { direction = Array[Float32, Global], disk = Array[Float32, Global], glow = Array[Float32, Global] } \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let v = LightModel3d.skySunValuesOf(sky);
        let four = (a: Float64, b: Float64, c: Float64, w: Float64) -> Array#{ RenderUtil.f32(a), RenderUtil.f32(b), RenderUtil.f32(c), RenderUtil.f32(w) } @ Global;
        { direction = four(v#toSun#x, v#toSun#y, v#toSun#z, v#glowPower), disk = four(v#disk#r, v#disk#g, v#disk#b, v#innerCos),
          glow = four(v#glow#r, v#glow#g, v#glow#b, v#outerCos) }
    }

    /// 環境マップの絵を sRGB から線形へ戻して読むなら 1（8bit の絵）・そのまま読むなら 0（half の絵）。環境マップが無ければ 1（読まれない）。
    pub def environmentSrgbOf(e: Option[Scene3d.EnvironmentMap]): Int32 =
        if (e |> Option.exists(m -> Scene3d.environmentMapFieldsOf(m)#colorSpace == Texture3d.ColorSpace.Linear)) 0 else 1

    /// Physical の光の逆二乗を m で測る 1 / unitsPerMeter²（unitsPerMeter² が 1e−12 より小さければ 1e−12 で割る）。
    pub def inverseUnitsPerMeterSquaredOf(scene: Scene3d.Scene3dCmd): Float64 =
        1.0 / Float64.max(scene#unitsPerMeter * scene#unitsPerMeter, 1.0e-12)

    /// 太陽の uniform（点から太陽への向きと color × intensity。式は Scene3d.Backend.sunTermsOf）。太陽が無い場面は両方 0（拡散も鏡面も 0 になる）。
    def sunUniforms(scene: Scene3d.Scene3dCmd): { direction = Array[Float32, Global], color = Array[Float32, Global] } \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let direction = Array.repeat(Global, 3, 0.0f32);
        let color = Array.repeat(Global, 3, 0.0f32);
        Scene3d.Backend.directionalLightOf(scene) |> Option.forEach(l -> {
            let t = Scene3d.Backend.sunTermsOf(l);
            fillVec3(direction, 0, t#toward);
            fillVec3(color, 0, t#color)
        });
        { direction = direction, color = color }
    }

    /// 環境マップの uniform（強さ・箱・段の数）。環境マップが無い場面は on = 0（箱の値は使われない）。
    def environmentUniforms(scene: Scene3d.Scene3dCmd, levels: Int32): { on = Int32, boxOn = Int32, boxMin = Array[Float32, Global], boxMax = Array[Float32, Global],
                                                                      boxCenter = Array[Float32, Global], levels = Float32, intensity = Float32 } \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let boxMin = Array.repeat(Global, 3, 0.0f32);
        let boxMax = Array.repeat(Global, 3, 0.0f32);
        let boxCenter = Array.repeat(Global, 3, 0.0f32);
        let box = scene#environmentMap |> Option.flatMap(e -> Scene3d.environmentMapFieldsOf(e)#box) |> Option.map(Scene3d.Backend.environmentBoxOf);
        box |> Option.forEach(b -> { fillVec3(boxMin, 0, b#min); fillVec3(boxMax, 0, b#max); fillVec3(boxCenter, 0, b#center) });
        let intensity = scene#environmentMap |> Option.map(Scene3d.Backend.environmentIntensityOf) |> Option.getWithDefault(0.0);
        { on = if (Option.isEmpty(scene#environmentMap)) 0 else 1, boxOn = if (Option.isEmpty(box)) 0 else 1,
          boxMin = boxMin, boxMax = boxMax, boxCenter = boxCenter,
          levels = RenderUtil.f32(Int32.toFloat64(Int32.max(1, levels))), intensity = RenderUtil.f32(intensity) }
    }

    def spotArrays(spots: List[Scene3d.SpotLight]): { position = Array[Float32, Global], direction = Array[Float32, Global],
                                                       color = Array[Float32, Global], range = Array[Float32, Global],
                                                       cone = Array[Float32, Global] } \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let n = Scene3d.maxSpotLights();
        let position = Array.repeat(Global, 3 * n, 0.0f32);
        let direction = Array.repeat(Global, 3 * n, 0.0f32);
        let color = Array.repeat(Global, 3 * n, 0.0f32);
        let range = Array.repeat(Global, n, 1.0f32);
        let cone = Array.repeat(Global, 2 * n, 0.0f32);
        spots |> List.forEachWithIndex((i, l) -> {
            fillVec3(position, i, l#position);
            fillVec3(direction, i, Vec3.normalized(Vec3.sub(l#target, l#position)));
            fillVec3(color, i, Vec3.mul(colorVec(l#color), l#intensity));
            Array.put(RenderUtil.f32(Float64.max(0.000001, l#range)), i, range);
            let edge = Scene3d.Backend.spotConeOf(l);
            Array.put(RenderUtil.f32(edge#outerCos), 2 * i, cone);
            Array.put(RenderUtil.f32(edge#innerCos), 2 * i + 1, cone)
        });
        { position = position, direction = direction, color = color, range = range, cone = cone }
    }

    def colorVec(c: Color): Vec3.Vec3 = Vec3.v3(c#r, c#g, c#b)

    def fillVec3(out: Array[Float32, Global], i: Int32, v: Vec3.Vec3): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array.put(RenderUtil.f32(v#x), 3 * i, out);
        Array.put(RenderUtil.f32(v#y), 3 * i + 1, out);
        Array.put(RenderUtil.f32(v#z), 3 * i + 2, out)
    }

    /// 光の値 d の aoValues を、場面の描き先の大きさ width × height と scene の SSAO の lightAffect にする（+ao の frag の uAo）。
    pub def withScreenAo(width: Int32, height: Int32, scene: Scene3d.Scene3dCmd, d: LightData): LightData \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let affect = scene#screenInputs |> Option.flatMap(s -> Scene3d.screenInputsFieldsOf(s)#ambientOcclusion)
                     |> Option.map(ScreenEffects3d.lightAffectOf) |> Option.getWithDefault(0.0);
        { aoValues = Array#{ Int32.toFloat32(width), Int32.toFloat32(height), RenderUtil.f32(affect), 0.0f32 } @ Global | d }
    }
}
