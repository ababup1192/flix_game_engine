mod Render3d.Shadow {
    use Render3d.{PointShadowUse}
    use Render3d.ShadowMaps.{ShadowSampling}

    /// ベイクした影の枠の表 slots の点光源の番号 i の uBaked の (channel, 動く物があれば 1)（表の外・ベイクしていない枠は (−1, 0)）。GL と WebGPU が同じ値を渡す。
    pub def bakedValuesAt(slots: Vector[Scene3d.Internal.Baked.Slot], i: Int32): (Float32, Float32) =
        if (i >= Vector.length(slots)) (-1.0f32, 0.0f32)
        else {
            let s = Vector.get(i, slots);
            (Int32.toFloat32(s#channel), if (s#moving) 1.0f32 else 0.0f32)
        }

    /// 色の pass の影の読み samplings の、ベイクした影の枠の表（ベイクした影の無い場面は空）。
    pub def bakedSlotsOf(samplings: List[ShadowSampling]): Vector[Scene3d.Internal.Baked.Slot] =
        samplings |> List.findMap(s -> match s {
            case ShadowSampling.Point(_, slots) => Some(slots)
            case _                              => None
        }) |> Option.getWithDefault(Vector.empty())

    /// 枠の表 slots の、ベイクした値で受ける枠の数と、そのうち灯りの範囲に動く物がある枠の数（FrameDiagnostics の bakedSlots・bakedMovingSlots）。
    pub def bakedCountsOf(slots: Vector[Scene3d.Internal.Baked.Slot]): (Int32, Int32) =
        (Vector.count(s -> s#channel >= 0, slots), Vector.count(s -> s#channel >= 0 and s#moving, slots))

    /// atlas（描いた深度テクスチャ tex）を塗りのシェーダーの uniform の並びにする。点光源の番号 i の (slot, A, B, strength)・影を落とさない灯りは slot −1。
    pub def pointShadowUseOf(tex: Int32, atlas: Scene3d.PointShadows.Atlas, slots: Vector[Scene3d.Internal.Baked.Slot]): PointShadowUse =
        let f = RenderUtil.f32;
        let byIndex = atlas#lights |> List.map(l -> (l#pointIndex, l)) |> List.toMap;
        let lights = Vector.range(0, Scene3d.maxPointLights()) |> Vector.map(i -> match Map.get(i, byIndex) {
            case None    => (-1.0f32, 0.0f32, 0.0f32, 0.0f32)
            case Some(l) =>
                let (a, b) = Scene3d.PointShadows.depthTermsOf(l);
                (Int32.toFloat32(l#slot), f(a), f(b), f(l#strength))
        });
        { tex = tex, lights = lights,
          atlas = (Int32.toFloat32(atlas#tileSize), Int32.toFloat32(Render3d.ShadowMaps.facesPerLight()), f(atlas#guardScale), Int32.toFloat32(atlas#pcfRadius)),
          bias = (f(atlas#bias), f(atlas#normalBias)), baked = slots }
}
