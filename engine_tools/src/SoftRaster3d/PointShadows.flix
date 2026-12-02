// SoftRaster3d.PointShadows — CPU の描き手（SoftRaster3d）の点光源の影（面ごとの地図と、画素ごとの影の割合）。約束は Scene3d.PointShadows.atlasOf の doc。
mod SoftRaster3d.PointShadows {
    use SoftRaster3d.{LightEye, Placed, Projection}

    /// 場面の点光源の影。atlas の値と、点光源の番号（pickLights の後の並び・maxPointLights() 個）ごとの影を落とす灯りと面 6 枚の地図（影を落とさない灯りは None）と、
    /// ベイクした影（BakedReads）。面の地図は tileSize × tileSize（行 0 が ndc.y = −1 側）で、atlas の塊の 1 面と同じ画素の並び。
    pub enum PointShadowMaps {
        case PointShadowMaps(Scene3d.PointShadows.Atlas, Vector[Option[(Scene3d.PointShadows.ShadowedPointLight, Vector[Vector[Float64]])]], BakedReads)
    }

    /// ベイクした影を読む材料。slots = 灯りの枠の表（Scene3d.Internal.Baked.slotsOf。GPU の uBaked と同じ表・ベイクした影の無い場面は空）・
    /// pages = ベイクした絵のレベル 0（channel 3 つごとに 1 枚・先頭から）。
    pub type alias BakedReads = { slots = Vector[Scene3d.Internal.Baked.Slot], pages = Vector[ShaderEval.TexData] }

    /// 影の割合がどの灯りも 1 の並び（影の無い場面は画素ごとに作らずこれを使い回す）。
    pub def allLit(): Vector[Float64] = Vector.repeat(Scene3d.maxPointLights(), 1.0)

    /// 場面（pickLights の後）の点光源の影の地図を描く（影が無ければ None）。instances = 影を落とす不透明の物・
    /// textureOf = ビルボードの絵の名前 → 段 0 の絵（castShadows のビルボードを光の方へ向けて描く）。
    pub def build(instances: List[Placed], textureOf: String -> Option[ShaderEval.TexData], scene: Scene3d.Scene3dCmd): Option[PointShadowMaps] \ IO =
        Scene3d.PointShadows.atlasOf(scene) |> Option.map(atlas -> {
            let maps = atlas#lights |> List.map(light -> {
                let casters = Scene3d.PointShadows.castingBillboardsOf(scene, light)
                    |> List.filterMap(pair -> { let (f, right) = pair; textureOf(f#texture) |> Option.map(tex -> (f, tex, right)) });
                (light#pointIndex, (light, facesOf(instances, casters, atlas, light)))
            }) |> List.toMap;
            PointShadowMaps.PointShadowMaps(atlas, Vector.range(0, Scene3d.maxPointLights()) |> Vector.map(i -> Map.get(i, maps)), bakedReadsOf(textureOf, scene, atlas))
        })

    /// 場面 scene（applyTo の後）のベイクした影を読む材料（+smask でない場面は空）。絵が見つからない場面は表を空にして、どの物も地図で受ける
    /// （GL と WebGPU も同じ: Scene3d.Internal.Baked.slotsOf が、絵が場面の textures に無ければどの枠も channel −1 にする）。
    def bakedReadsOf(textureOf: String -> Option[ShaderEval.TexData], scene: Scene3d.Scene3dCmd, atlas: Scene3d.PointShadows.Atlas): BakedReads =
        let none = { slots = Vector.empty(), pages = Vector.empty() };
        if (not Scene3d.preloadVariantOf(scene)#bakedShadows) none
        else match scene#bakedShadows {
            case None    => none
            case Some(b) =>
                let textures = Scene3d.Internal.Baked.texturesOf(b);
                let pages = textures |> List.map(Texture3d.name) |> List.filterMap(textureOf) |> List.toVector;
                if (Vector.length(pages) < List.length(textures)) none
                else { slots = Scene3d.Internal.Baked.slotsOf(b, Scene3d.Internal.Baked.frameOf(b, scene), atlas#lights), pages = pages }
        }

    pub def facesOf(instances: List[Placed], casters: List[(Scene3d.BillboardFields, ShaderEval.TexData, Vec3.Vec3)],
                atlas: Scene3d.PointShadows.Atlas, light: Scene3d.PointShadows.ShadowedPointLight): Vector[Vector[Float64]] \ IO =
        let billboards = { casters = casters, basis = { right = Vec3.v3(1.0, 0.0, 0.0), up = Vec3.v3(0.0, 1.0, 0.0), facing = Vec3.v3(0.0, 0.0, -1.0) } };
        Vector.range(0, 6) |> Vector.map(face -> {
            let eye: LightEye = { view = Scene3d.PointShadows.faceViewOf(light#position, face),
                                  proj = Scene3d.PointShadows.faceProjectionOf(light#near, light#far, atlas#guardScale),
                                  projection = Projection.Perspective(light#near) };
            SoftRaster3d.ShadowMaps.buildShadowMap(instances, billboards, eye, Vector.get(face, light#frustums), atlas#tileSize)
        })

    /// 点 p（g = 形の法線・n = 光の計算の法線）で、点光源の番号ごとの影の割合（maxPointLights() 個。影を落とさない・光が届かない・面が背を向けた灯りは 1）。
    /// baked = 受ける物がベイクした物の時、その画素の 2 本目の uv（ベイクした絵の中の位置）。ベイクした値の枠は、地図の代わりにベイクした値 × 濃さを使い、
    /// 灯りの範囲に動く物がある枠だけ地図と比べて暗い方を使う（GPU の r3d_pointShadowsBaked と同じ表と式）。
    pub def litAt(set: Option[PointShadowMaps], baked: Option[(Float64, Float64)], p: Vec3.Vec3, g: Vec3.Vec3, n: Vec3.Vec3): Vector[Float64] = match set {
        case None => allLit()
        case Some(PointShadowMaps.PointShadowMaps(atlas, lights, reads)) => match baked {
            case Some(uv2) if not Vector.isEmpty(reads#slots) =>
                let texels = reads#pages |> Vector.map(page -> ShaderEval.sampleMipRgb(Vector#{page}, { linear = true, repeat = false }, 0.0, fst(uv2), snd(uv2)));
                Vector.mapWithIndex((i, entry) -> bakedLitOf(atlas, entry, Vector.get(i, reads#slots), texels, p, g, n), lights)
            case _ => Vector.map(entry -> litOf(atlas, entry, p, g, n), lights)
        }
    }

    /// ベイクした物の 1 本の灯りの影の割合（slot の channel が −1 か影を落とさない灯りは地図の値）。texels = 画素の位置で読んだ絵ごとの rgb。
    def bakedLitOf(atlas: Scene3d.PointShadows.Atlas, entry: Option[(Scene3d.PointShadows.ShadowedPointLight, Vector[Vector[Float64]])],
                   slot: Scene3d.Internal.Baked.Slot, texels: Vector[(Float64, Float64, Float64)], p: Vec3.Vec3, g: Vec3.Vec3, n: Vec3.Vec3): Float64 = match entry {
        case Some((light, _)) if slot#channel >= 0 =>
            let per = Scene3d.Internal.Baked.channelsPerTexture();
            let page = slot#channel / per;
            let (r, gr, b) = if (page < Vector.length(texels)) Vector.get(page, texels) else (1.0, 1.0, 1.0);
            let k = Int32.remainder(slot#channel, per);
            let v = if (k == 0) r else if (k == 1) gr else b;
            let lit = 1.0 - light#strength * (1.0 - v);
            if (slot#moving) Float64.min(lit, litOf(atlas, entry, p, g, n)) else lit
        case _ => litOf(atlas, entry, p, g, n)
    }

    pub def litOf(atlas: Scene3d.PointShadows.Atlas, entry: Option[(Scene3d.PointShadows.ShadowedPointLight, Vector[Vector[Float64]])],
              p: Vec3.Vec3, g: Vec3.Vec3, n: Vec3.Vec3): Float64 = match entry {
        case None => 1.0
        case Some((light, faces)) =>
            let (depthA, depthB) = Scene3d.PointShadows.depthTermsOf(light);
            let position = light#position;
            SoftRaster3dLight.pointShadowLitAt(faces, atlas#tileSize, atlas#pcfRadius, atlas#guardScale, atlas#bias, atlas#normalBias,
                                               position#x, position#y, position#z, light#range, light#near, depthA, depthB, light#strength,
                                               p#x, p#y, p#z, g#x, g#y, g#z, n#x, n#y, n#z)
    }

    /// lights に場面の点光源の影と光の量の読み方（Physical か・1 / max(unitsPerMeter², 1e−12)）と景色の拡散の光（GL の uniform と同じ値）を入れた物。
    pub def withSceneLighting(points: Option[PointShadowMaps], scene: Scene3d.Scene3dCmd, lights: SoftRaster3d.Lights): SoftRaster3d.Lights =
        let SoftRaster3d.Lights.Lights(ar, ag, ab, hemi, steps, packedPoints, spots, shadow, sun, _, ones, _, _, _, _) = lights;
        let physical = if (scene#lightUnits == Scene3d.LightUnits.Physical) 1.0 else 0.0;
        let upm = scene#unitsPerMeter;
        let (skyContribution, sh) = Scene3d.Internal.SkyIrradiance.valuesOf(scene);
        SoftRaster3d.Lights.Lights(ar, ag, ab, hemi, steps, packedPoints, spots, shadow, sun, points, ones, physical, 1.0 / Float64.max(upm * upm, 1.0e-12),
                                   sh, skyContribution)

    /// どの点光源も影の割合 1 の並び（ビルボード）。
    pub def unshadowedPointsOf(lights: SoftRaster3d.Lights): Vector[Float64] =
        let SoftRaster3d.Lights.Lights(_, _, _, _, _, _, _, _, _, _, ones, _, _, _, _) = lights;
        ones

    /// 点 p（g = 形の法線・n = 光の計算の法線・baked = ベイクした物の画素の 2 本目の uv）の点光源ごとの影の割合（影の無い場面は全部 1 の並びを使い回す）。
    pub def pointLitOf(lights: SoftRaster3d.Lights, baked: Option[(Float64, Float64)], p: (Float64, Float64, Float64), g: Vec3.Vec3, n: Vec3.Vec3): Vector[Float64] =
        let SoftRaster3d.Lights.Lights(_, _, _, _, _, _, _, _, _, points, ones, _, _, _, _) = lights;
        match points {
            case None => ones
            case Some(_) =>
                let (px, py, pz) = p;
                litAt(points, baked, Vec3.v3(px, py, pz), g, n)
        }
}
