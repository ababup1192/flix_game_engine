// SoftRaster3d.Internal.Shadowmask — 動かない点光源の影をベイクする時の、CPU の描き手の点光源の影の地図と影の割合。SoftRaster3d の中身。

pub mod SoftRaster3d.Internal.Shadowmask {

    /// 灯り 1 本の影の材料と面 6 枚の地図。
    pub type alias LightMaps = (Scene3d.PointShadows.ShadowedPointLight, Vector[Vector[Float64]])

    /// 場面 scene の全部の点光源（影の濃さ 1。番号と slot は点光源の並びのまま）の 6 面の地図と、地図の設定（atlas の lights は使わない）。
    /// 影を落とす物は場面の置いた物のうち影の地図に描かれる物の全部（ビルボードは入れない — 動く物として遊ぶ時の地図で描く）。点光源の影が無い場面・置いた物の無い場面は None。
    pub def mapsOf(scene: Scene3d.Scene3dCmd): Option[(Scene3d.PointShadows.Atlas, List[LightMaps])] \ IO =
        Scene3d.PointShadows.atlasOf(scene) |> Option.map(atlas -> {
            let casters = Scene3d.instancesOf(scene) |> List.map(SoftRaster3d.placedOf) |> List.filter(SoftRaster3d.castsShadow);
            let maps = scene#pointLights |> List.zipWithIndex |> List.map(entry -> {
                let (index, light) = entry;
                let shadowed = Scene3d.Internal.PointLights.shadowedPointLightOf(atlas#guardScale, index, index, 1.0, light);
                (shadowed, SoftRaster3d.PointShadows.facesOf(casters, Nil, atlas, shadowed))
            });
            (atlas, maps)
        })

    /// 点 p（g = 形の法線・n = 光の計算の法線）の 1 本の灯りの影の割合（遊ぶ時の CPU の描き手と同じ式）。
    pub def litAt(atlas: Scene3d.PointShadows.Atlas, entry: LightMaps, p: Vec3.Vec3, g: Vec3.Vec3, n: Vec3.Vec3): Float64 =
        SoftRaster3d.PointShadows.litOf(atlas, Some(entry), p, g, n)
}
