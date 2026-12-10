// Live2dMask — Live2D クリッピングマスクを 1 枚の Pass（4×4 タイル × RGB 3ch = 最大 48 枠）へ詰める計画（Pure Flix）。
//
// WhyNot 1 マスクごとに Pass を切らない:
//   Live2D モデルは目・口・前髪など複数のマスク組を持つため、1 枚のマスクアトラス Pass へ
//   Clear(black) + alphaOnlyMask + BlendMode.Add で RGB 3 チャンネルへ詰め込むことで
//   描画パス数を 1 本に抑え、GL / WebGPU / SoftRaster で同一結果を得る。

pub mod Live2dMask {

    /// アトラス内の書き込み・読み取りチャンネル（RGB 3ch のみ使用）。
    pub enum MaskChannel with Eq, Order, ToString {
        case Red
        case Green
        case Blue
    }

    /// 1 つのユニークな maskIndices 組に割り当てたタイルと UV 範囲。
    pub type alias MaskSlot = {
        channel = MaskChannel,
        tileX = Float64,
        tileY = Float64,
        tileW = Float64,
        tileH = Float64,
        uvX = Float64,
        uvY = Float64,
        uvW = Float64,
        uvH = Float64
    }

    /// マスクアトラス Pass へ描く 1 ArtMesh 分の変換済みポリゴン。
    pub type alias MaskDraw = {
        textureIndex = Int32,
        channel = MaskChannel,
        clipX = Float64,
        clipY = Float64,
        clipW = Float64,
        clipH = Float64,
        vertices = List[{ x = Float64, y = Float64, u = Float64, v = Float64 }],
        triangles = Vector[Int32]
    }

    /// 1 フレーム分のマスクアトラス計画（本編側の slot 引き当て + Pass 側の描画リスト）。
    pub type alias MaskAtlasPlan = {
        slots = Map[Vector[Int32], MaskSlot],
        draws = List[MaskDraw]
    }

    /// 既定のマスクアトラス Pass 名。
    pub def atlasPassName(): String = "__live2d_mask_atlas"

    /// マスク計画が空（クリッピングを使う ArtMesh が 0 個）か。
    pub def isEmpty(plan: MaskAtlasPlan): Bool = Map.isEmpty(plan#slots)

    /// Drawable 列から 1 フレーム分のマスクアトラス計画（4×4 × 3ch = 最大 48 枠・各辺 2px ガター）を組む。
    pub def buildPlan(designW: Float64, designH: Float64, placement: Live2dBatch.Placement,
                      drawables: Vector[Live2dCore.Drawable]): MaskAtlasPlan =
        let safeW = if (designW > 1.0) designW else 1.0;
        let safeH = if (designH > 1.0) designH else 1.0;
        let uniqueKeys = collectUniqueMaskKeys(drawables);
        let maxSlots = 48;
        let (slots, drawsRev, _) = List.foldLeft((acc, key) -> {
            let (slotMap, dRev, slotIdx) = acc;
            if (slotIdx >= maxSlots) acc
            else {
                let slot = makeSlot(safeW, safeH, slotIdx);
                let nextMap = Map.insert(key, slot, slotMap);
                let nextDrawsRev = appendMaskDraws(safeW, safeH, placement, drawables, key, slot, dRev);
                (nextMap, nextDrawsRev, slotIdx + 1)
            }
        }, (Map.empty(), Nil, 0), uniqueKeys);
        { slots = slots, draws = List.reverse(drawsRev) }

    /// 可視な ArtMesh が参照するユニークな maskIndices を出現順に集める。
    def collectUniqueMaskKeys(drawables: Vector[Live2dCore.Drawable]): List[Vector[Int32]] =
        let (_, keysRev) = Vector.foldLeft((acc, d) -> {
            let (seen, outRev) = acc;
            let active = d#isVisible and d#opacity > 0.0 and Vector.length(d#indices) >= 3;
            if (not active or Vector.isEmpty(d#maskIndices)) acc
            else if (Set.memberOf(d#maskIndices, seen)) acc
            else (Set.insert(d#maskIndices, seen), d#maskIndices :: outRev)
        }, (Set.empty(), Nil), drawables);
        List.reverse(keysRev)

    /// スロット番号 0..47 から 4×4 グリッドのタイル座標・UV・チャンネルを計算する（各辺 2px ガター）。
    def makeSlot(designW: Float64, designH: Float64, slotIdx: Int32): MaskSlot =
        let tileIdx = slotIdx / 3;
        let ch = match Int32.modulo(slotIdx, 3) {
            case 0 => MaskChannel.Red
            case 1 => MaskChannel.Green
            case _ => MaskChannel.Blue
        };
        let col = Int32.modulo(tileIdx, 4);
        let row = tileIdx / 4;
        let tileW = designW / 4.0;
        let tileH = designH / 4.0;
        let gutter = 2.0;
        let innerX = Int32.toFloat64(col) * tileW + gutter;
        let innerY = Int32.toFloat64(row) * tileH + gutter;
        let innerW = Float64.max(1.0, tileW - 2.0 * gutter);
        let innerH = Float64.max(1.0, tileH - 2.0 * gutter);
        {
            channel = ch,
            tileX = innerX,
            tileY = innerY,
            tileW = innerW,
            tileH = innerH,
            uvX = innerX / designW,
            uvY = innerY / designH,
            uvW = innerW / designW,
            uvH = innerH / designH
        }

    def appendMaskDraws(designW: Float64, designH: Float64, placement: Live2dBatch.Placement,
                        drawables: Vector[Live2dCore.Drawable], key: Vector[Int32], slot: MaskSlot,
                        accRev: List[MaskDraw]): List[MaskDraw] =
        let total = Vector.length(drawables);
        let cx = placement#centerX;
        let cy = placement#centerY;
        let sc = placement#scale;
        let invW = 1.0 / designW;
        let invH = 1.0 / designH;
        Vector.foldLeft((dRev, maskIdx) -> {
            if (maskIdx < 0 or maskIdx >= total) dRev
            else {
                let md = Vector.get(maskIdx, drawables);
                if (Vector.length(md#indices) < 3) dRev
                else {
                    let n = Vector.length(md#vertexX);
                    let vertsRev = List.foldLeft((vAcc, i) -> {
                        let sx = cx + Vector.get(i, md#vertexX) * sc;
                        let sy = cy - Vector.get(i, md#vertexY) * sc;
                        let mx = slot#tileX + sx * invW * slot#tileW;
                        let my = slot#tileY + sy * invH * slot#tileH;
                        let u = Vector.get(i, md#uvX);
                        let v = 1.0 - Vector.get(i, md#uvY);
                        { x = mx, y = my, u = u, v = v } :: vAcc
                    }, Nil, List.range(0, n));
                    let item: MaskDraw = {
                        textureIndex = md#textureIndex,
                        channel = slot#channel,
                        clipX = slot#tileX,
                        clipY = slot#tileY,
                        clipW = slot#tileW,
                        clipH = slot#tileH,
                        vertices = List.reverse(vertsRev),
                        triangles = md#indices
                    };
                    item :: dRev
                }
            }
        }, accRev, key)
}
