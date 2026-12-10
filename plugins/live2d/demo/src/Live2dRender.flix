// Live2dRender — Live2dBatch.MergedMesh 列と Live2dMask.MaskAtlasPlan を Flix_GE の Render 要素へ変換する。

pub mod Live2dRender {
    use fge::{DrawCmd, Render, RenderTarget, Vec2}

    /// テクスチャ番号 -> 登録テクスチャ名 の関数と基準 zIndex・マスクスロット表を受け取り、
    /// バッチ化された Live2D メッシュ列を Render.texturedPolygon（必要なら alphaMasked 付き）の列へ変換する。
    /// Live2dBatch.ScreenVertex は Render.texturedPolygon の頂点型と構造同型なのでゼロコピーで渡す。
    pub def toItems(textureNameOf: Int32 -> String, baseZ: Int32,
                    maskSlots: Map[Vector[Int32], Live2dMask.MaskSlot],
                    batches: List[Live2dBatch.MergedMesh]): List[Render.PlacedItem] =
        let zero = Vec2.v2(0.0, 0.0);
        let passName = Live2dMask.atlasPassName();
        toItemsLoop(textureNameOf, passName, baseZ, zero, maskSlots, batches, Nil) |> List.reverse

    def toItemsLoop(textureNameOf: Int32 -> String, passName: String, z: Int32, zero: Vec2.Vec2,
                    maskSlots: Map[Vector[Int32], Live2dMask.MaskSlot],
                    batches: List[Live2dBatch.MergedMesh],
                    accRev: List[Render.PlacedItem]): List[Render.PlacedItem] =
        match batches {
            case Nil => accRev
            case b :: rest =>
                let tex = textureNameOf(b#textureIndex);
                let blend = match b#blend {
                    case Live2dCore.BlendMode.Normal   => DrawCmd.BlendMode.Normal
                    case Live2dCore.BlendMode.Add      => DrawCmd.BlendMode.Add
                    case Live2dCore.BlendMode.Multiply => DrawCmd.BlendMode.Multiply
                };
                let baseItem = Render.texturedPolygon(tex, b#vertices, b#triangles, z)
                    |> Render.tinted({ r = b#multiplyR, g = b#multiplyG, b = b#multiplyB })
                    |> Render.fade(b#opacity)
                    |> Render.blended(blend);
                let item =
                    if (Vector.isEmpty(b#maskIndices)) baseItem
                    else match Map.get(b#maskIndices, maskSlots) {
                        case None => baseItem
                        case Some(slot) =>
                            let mask: DrawCmd.PolyAlphaMask = {
                                texture = passName,
                                uvRect = {
                                    position = Vec2.v2(slot#uvX, slot#uvY),
                                    size = Vec2.v2(slot#uvW, slot#uvH)
                                },
                                channel = toDrawChannel(slot#channel),
                                mode = match b#maskMode {
                                    case Live2dCore.MaskMode.Normal   => DrawCmd.MaskMode.Normal
                                    case Live2dCore.MaskMode.Inverted => DrawCmd.MaskMode.Inverted
                                }
                            };
                            Render.alphaMasked(mask, baseItem)
                    };
                toItemsLoop(textureNameOf, passName, z + 1, zero, maskSlots, rest, Render.at(zero, item) :: accRev)
        }

    /// マスク計画から App.withPassPlan へ渡す 1 本のマスクアトラス PassPlan を組み立てる。
    pub def toMaskPassPlan(textureNameOf: Int32 -> String, maskPlan: Live2dMask.MaskAtlasPlan): Render.PassPlan =
        if (Live2dMask.isEmpty(maskPlan)) Render.passPlan(Nil)
        else {
            let zero = Vec2.v2(0.0, 0.0);
            let items = toMaskItemsLoop(textureNameOf, 0, zero, maskPlan#draws, Nil) |> List.reverse;
            let passName = Live2dMask.atlasPassName();
            let maskPass: Render.Pass = {
                name = passName,
                clear = RenderTarget.LoadOp.Clear({ r = 0.0, g = 0.0, b = 0.0 }),
                items = items
            };
            {
                targets = Map#{ passName => RenderTarget.windowDescriptor() }
                | Render.passPlan(maskPass :: Nil)
            }
        }

    def toMaskItemsLoop(textureNameOf: Int32 -> String, z: Int32, zero: Vec2.Vec2,
                        draws: List[Live2dMask.MaskDraw],
                        accRev: List[Render.PlacedItem]): List[Render.PlacedItem] =
        match draws {
            case Nil => accRev
            case md :: rest =>
                let tex = textureNameOf(md#textureIndex);
                let chColor = match md#channel {
                    case Live2dMask.MaskChannel.Red   => { r = 1.0, g = 0.0, b = 0.0 }
                    case Live2dMask.MaskChannel.Green => { r = 0.0, g = 1.0, b = 0.0 }
                    case Live2dMask.MaskChannel.Blue  => { r = 0.0, g = 0.0, b = 1.0 }
                };
                let clipRect = {
                    position = Vec2.v2(md#clipX, md#clipY),
                    size = Vec2.v2(md#clipW, md#clipH)
                };
                let item = Render.texturedPolygon(tex, md#vertices, md#triangles, z)
                    |> Render.alphaOnlyMask
                    |> Render.tinted(chColor)
                    |> Render.blended(DrawCmd.BlendMode.Add)
                    |> Render.clipped(clipRect);
                toMaskItemsLoop(textureNameOf, z + 1, zero, rest, Render.at(zero, item) :: accRev)
        }

    def toDrawChannel(ch: Live2dMask.MaskChannel): DrawCmd.MaskChannel = match ch {
        case Live2dMask.MaskChannel.Red   => DrawCmd.MaskChannel.Red
        case Live2dMask.MaskChannel.Green => DrawCmd.MaskChannel.Green
        case Live2dMask.MaskChannel.Blue  => DrawCmd.MaskChannel.Blue
    }
}
