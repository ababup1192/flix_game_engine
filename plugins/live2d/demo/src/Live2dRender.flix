// Live2dRender — Live2dBatch.MergedMesh 列を Flix_GE の Render.PlacedItem 列へ変換する。

pub mod Live2dRender {
    use fge::{DrawCmd, Render, Vec2}

    /// テクスチャ番号 -> 登録テクスチャ名 の関数と基準 zIndex を受け取り、
    /// バッチ化された Live2D メッシュ列を Render.texturedPolygon の列へ変換する。
    pub def toItems(textureNameOf: Int32 -> String, baseZ: Int32, batches: List[Live2dBatch.MergedMesh]): List[Render.PlacedItem] =
        let zero = Vec2.v2(0.0, 0.0);
        List.mapWithIndex((idx, b) -> {
            let tex = textureNameOf(b#textureIndex);
            let verts = List.map(v -> { pos = Vec2.v2(v#x, v#y), uv = Vec2.v2(v#u, v#v) }, b#vertices);
            let blend = match b#blend {
                case Live2dCore.BlendMode.Normal   => DrawCmd.BlendMode.Normal
                case Live2dCore.BlendMode.Add      => DrawCmd.BlendMode.Add
                case Live2dCore.BlendMode.Multiply => DrawCmd.BlendMode.Multiply
            };
            let item = Render.texturedPolygon(tex, verts, b#triangles, baseZ + idx)
                |> Render.tinted({ r = b#multiplyR, g = b#multiplyG, b = b#multiplyB })
                |> Render.fade(b#opacity)
                |> Render.blended(blend);
            Render.at(zero, item)
        }, batches)
}
