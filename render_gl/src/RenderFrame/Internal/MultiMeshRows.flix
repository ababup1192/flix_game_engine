// RenderFrame.Internal.MultiMeshRows — MultiMesh2d の群れ 1 つを、Drawable に広げずに列（xs・ys・…）から instance の入れ物へ直に詰める。
// 行（run）の鍵の扱いと 38 float の式は Sprite と同じ物（RenderFrame.pushSpriteKeyed・writeInstCore）を通す。
pub mod RenderFrame.Internal.MultiMeshRows {
    import java.nio.FloatBuffer
    use RenderFrame.{blendCode, closePolyRun, closeSpriteRun, runFirstSlot, warnMissingTexture, writeInstCore}
    use RenderFrame.Internal.RenderList.{RenderList, nextInstanceOf}

    /// 群れの列に積む instance の入れ物の数（匹の数の合計）。
    pub def multiMeshCaps(cmds: List[DrawCmd.MultiMesh2dRenderCmd]): Int32 = multiMeshCapsFrom(cmds, 0)

    // WhyNot: foldLeft にしない — 群れは少数でも、毎コマ通る所に閉包を足さない。
    def multiMeshCapsFrom(cmds: List[DrawCmd.MultiMesh2dRenderCmd], acc: Int32): Int32 = match cmds {
        case Nil         => acc
        case cmd :: rest =>
            let { xs = xs | _ } = MultiMesh2d.fieldsOf(cmd#mesh);
            multiMeshCapsFrom(rest, acc + Vector.length(xs))
    }

    /// 群れ 1 つを run へ積む。0 匹なら何も変えない。絵が registry に無ければ知らせて描かない（sprite の run は切らない）。
    // WhyNot: 空の絵の群れに originAxis を通さない — emitSprite の空の絵の枝は位置を raw のまま渡す（箱と同じ）。
    pub def emitMultiMesh(st: Array[Int32, Global], list: RenderList, scaleX: Float64, scaleY: Float64,
                          registry: RenderAsset.TextureRegistry, upsideDownTargets: Set[String],
                          warnLog: Ref[Set[String], Global], cmd: DrawCmd.MultiMesh2dRenderCmd): Unit \ IO =
        let { mesh = mesh, texture = tex | _ } = cmd;
        let { xs = xs | _ } = MultiMesh2d.fieldsOf(mesh);
        if (Vector.length(xs) == 0) ()
        else {
            closePolyRun(st, list);
            if (String.isEmpty(tex)) emitResolved(st, list, scaleX, scaleY, 0, 1.0, 1.0, false, false, false, cmd)
            else match Map.get(tex, registry) {
                case Some(info) =>
                    let flipped = Set.memberOf(tex, upsideDownTargets);
                    emitResolved(st, list, scaleX, scaleY, GpuHandle.textureIdInt(info#id), info#width, info#height, true, flipped,
                                 String.startsWith({ prefix = "font_" }, tex), cmd)
                case None => warnMissingTexture(warnLog, tex)
            }
        }

    /// 絵が決まった群れを、run の鍵を 1 回だけ決めて instance へ書く。texW・texH = registry の寸法（空の絵は 1.0）・flipped = 上下逆の描き先の絵。
    def emitResolved(st: Array[Int32, Global], list: RenderList, scaleX: Float64, scaleY: Float64,
                     texId: Int32, texW: Float64, texH: Float64, useTex: Bool, flipped: Bool, sdf: Bool,
                     cmd: DrawCmd.MultiMesh2dRenderCmd): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { mesh = mesh, uvOffset = uvOffset, uvScale = uvScale, regionSize = regionSize, textureSize = textureSize, tint = tint,
              alpha = alpha, blend = blend, position = position, scale = s, rotation = r, clip = clip | _ } = cmd;
        let { xs = xs, ys = ys, rotations = rots, scales = scs, colors = colors | _ } = MultiMesh2d.fieldsOf(mesh);
        let n = Vector.length(xs);
        let blendC = blendCode(blend);
        let (clipFlag, x0, y0, x1, y1) = match clip {
            case None    => (0, 0, 0, 0, 0)
            case Some(rect) =>
                let (cx0, cy0, cx1, cy1) = DrawCmd.clipPixels({ scaleX = scaleX, scaleY = scaleY }, rect);
                (1, cx0, cy0, cx1, cy1)
        };
        let count = Array.get(7, st);
        let sameKey = count != 0
            and Array.get(0, st) == texId
            and Array.get(6, st) == blendC
            and Array.get(1, st) == clipFlag
            and (clipFlag == 0 or (Array.get(2, st) == x0 and Array.get(3, st) == y0
                                   and Array.get(4, st) == x1 and Array.get(5, st) == y1));
        let first = if (sameKey) Array.get(runFirstSlot(), st) + count
                    else {
                        closeSpriteRun(st, list);
                        let at = nextInstanceOf(list);
                        Array.put(at, runFirstSlot(), st);
                        Array.put(texId, 0, st);
                        Array.put(clipFlag, 1, st);
                        Array.put(x0, 2, st);
                        Array.put(y0, 3, st);
                        Array.put(x1, 4, st);
                        Array.put(y1, 5, st);
                        Array.put(blendC, 6, st);
                        Array.put(0, 7, st);
                        at
                    };
        let (hasRegion, regW, regH, tW, tH) = match (regionSize, textureSize) {
            case (Some(rs), Some(ts)) => (true, rs#x, rs#y, ts#x, ts#y)
            case _                    => (false, 1.0, 1.0, 1.0, 1.0)
        };
        let (useTint, tr, tg, tb) = match tint {
            case Some(t) => (true, t#r, t#g, t#b)
            case None    => (false, 1.0, 1.0, 1.0)
        };
        let turns = Num.tau() * r;
        let uoy = if (flipped) 1.0 - uvOffset#y else uvOffset#y;
        let usy = if (flipped) 0.0 - uvScale#y else uvScale#y;
        writeMembersFrom(list#instances, first, 0, n, xs, ys, rots, scs, Option.getWithDefault(Vector.empty(), colors),
                         position#x, position#y, s, r, Num.cos(turns), Num.sin(turns), alpha,
                         useTint, tr, tg, tb, texW, texH, hasRegion, regW, regH, tW, tH, useTex,
                         uvOffset#x, uoy, uvScale#x, usy, useTex, sdf);
        Array.put(Array.get(7, st) + n, 7, st)
    }

    /// i 匹目から n 匹目の手前までを instance の slot + i 番目から順に書く。1 匹の式は Extract.pushMember（群れを Drawable へ広げる道）と同じ順で計算する。
    // WhyNot: 1 匹ごとの包みの def・record の束を挟まない — 1 匹ごとに呼び出しが 1 段増えて sprite の submit が 12〜15% 遅くなった（段 0 の測り）。
    // WhyNot: sx の掛け算と割り算の順を変えない — 変えると末尾の桁が変わり、整数倍の縁が 1 画素ずれうる（Extract.sourceScale）。
    @DontInline
    def writeMembersFrom(data: FloatBuffer, first: Int32, i: Int32, n: Int32,
                         xs: Vector[Float64], ys: Vector[Float64], rots: Vector[Float64], scs: Vector[Float64], colors: Vector[Float64],
                         gx: Float64, gy: Float64, s: Float64, r: Float64, c: Float64, sn: Float64, alpha: Float64,
                         useTint: Bool, tr: Float64, tg: Float64, tb: Float64, texW: Float64, texH: Float64,
                         hasRegion: Bool, regW: Float64, regH: Float64, tW: Float64, tH: Float64, centered: Bool,
                         uox: Float64, uoy: Float64, usx: Float64, usy: Float64, useTex: Bool, sdf: Bool): Unit \ IO =
        if (i >= n) ()
        else {
            let x = Vector.get(i, xs);
            let y = MultiMesh2d.valueAt(ys, i, 0.0);
            let size = MultiMesh2d.valueAt(scs, i, 1.0) * s;
            let sx = if (hasRegion) size * regW / tW else size;
            let sy = if (hasRegion) size * regH / tH else size;
            let displayW = texW * sx;
            let displayH = texH * sy;
            let px = gx + s * (x * c - y * sn);
            let py = gy + s * (x * sn + y * c);
            let posX = if (centered) px - displayW / 2.0 else px;
            let posY = if (centered) py - displayH / 2.0 else py;
            let rot = Num.tau() * (MultiMesh2d.valueAt(rots, i, 0.0) + r);
            let hasColor = Vector.length(colors) >= i * 3 + 3;
            let cr = if (useTint) tr else if (hasColor) Vector.get(i * 3, colors) else 1.0;
            let cg = if (useTint) tg else if (hasColor) Vector.get(i * 3 + 1, colors) else 1.0;
            let cb = if (useTint) tb else if (hasColor) Vector.get(i * 3 + 2, colors) else 1.0;
            writeInstCore(data, first + i, posX, posY, displayW, displayH, rot, cr, cg, cb, alpha, uox, uoy, usx, usy, 1.0, None, useTex, sdf);
            writeMembersFrom(data, first, i + 1, n, xs, ys, rots, scs, colors, gx, gy, s, r, c, sn, alpha,
                             useTint, tr, tg, tb, texW, texH, hasRegion, regW, regH, tW, tH, centered, uox, uoy, usx, usy, useTex, sdf)
        }
}
