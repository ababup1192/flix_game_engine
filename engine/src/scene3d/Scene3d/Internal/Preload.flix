// Scene3d.Internal.Preload — 描き出しを先に作る組（PreloadVariant）の判定。Scene3d の preloadVariantOf・preloadVariantKey の中身。

pub mod Scene3d.Internal.Preload {
    use Scene3d.{LightUnits, Output, PreloadVariant, Resolution, Scene3dCmd, scene, screenInputsFieldsOf}

    /// 色を書き出す場面か（Output.Color）。
    pub def isColorOutput(o: Output): Bool = match o {
        case Output.Color    => true
        case Output.Depth(_) => false
    }

    pub def preloadVariantOf(scene: Scene3dCmd): PreloadVariant =
        { pointShadows = Option.nonEmpty(scene#pointShadows), physicalUnits = scene#lightUnits == LightUnits.Physical, psx = Scene3d.Psx.isOn(scene#psx),
          skyIrradiance = Scene3d.Internal.SkyIrradiance.isOn(scene),
          bakedShadows = Option.nonEmpty(scene#pointShadows) and Option.exists(Scene3d.Internal.Baked.isApplied, scene#bakedShadows),
          ambientOcclusion = isColorOutput(scene#output) and scene#resolution == Resolution.Native and (scene#screenInputs |> Option.exists(s -> Option.nonEmpty(screenInputsFieldsOf(s)#ambientOcclusion))),
          softShadows = isColorOutput(scene#output) and (Scene3d.Backend.directionalLightOf(scene) |> Option.exists(l -> l#shadow |> Option.exists(s -> s#mapSize > 0 and Float64.isFinite(s#softness) and s#softness > 0.0))) }

    pub def preloadVariantKey(v: PreloadVariant): String =
        (if (v#pointShadows) "+ps" else "") + (if (v#physicalUnits) "+pu" else "") + (if (v#psx) "+psx" else "") + (if (v#skyIrradiance) "+sh" else "")
            + (if (v#ambientOcclusion) "+ao" else "") + (if (v#bakedShadows) "+smask" else "") + (if (v#softShadows) "+pcss" else "")
}
