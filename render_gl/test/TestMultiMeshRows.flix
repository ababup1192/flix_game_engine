// MultiMesh2d の群れを列のまま instance へ詰める道（emitMultiMesh）が、群れを 1 匹ずつの Drawable に広げた道（emitMerged の MSprite）と
// 同じ instance 列・同じ行になることを固定する。
// WhyNot: 比べ役を Extract.multiMeshDrawables にしない — それは engine_world にあり render_gl のテストからは見えない。期待値の側は pushMember と同じ式を
//   DrawCmd.fromParts で手で組む（層をまたぐ本当の比べは BenchMultiCheck の門）。
// WhyNot: mod TestMultiMeshRows にしない — 行を作る関数は RenderFrame の中の pub でない関数で、子のモジュールからしか呼べない。
mod RenderFrame.TestMultiMeshRows {
    import com.sun.management.{ThreadMXBean => SunThreadMXBean}
    import java.lang.Thread
    import java.lang.management.ManagementFactory
    import java.nio.FloatBuffer
    use RenderFrame.{Merged, blendCode, closeRuns, emitMerged, stateSize}
    use RenderFrame.Internal.MultiMeshRows.multiMeshCaps
    use RenderFrame.Internal.RenderList.{RenderList, instanceFloats, newRenderList, nextInstanceOf, rowCountOf, rowsOf, vertexFloats}
    use RenderFrame.TestRenderList.cellAt

    // ── 組み立て ──

    def registry(): RenderAsset.TextureRegistry =
        Map#{"a" => { id = GpuHandle.wrapTextureId(5), width = 16.0, height = 8.0 },
             "b" => { id = GpuHandle.wrapTextureId(6), width = 8.0, height = 8.0 },
             "fx" => { id = GpuHandle.wrapTextureId(7), width = 8.0, height = 8.0 },
             "font_x" => { id = GpuHandle.wrapTextureId(9), width = 32.0, height = 32.0 }}

    def meshOf(texture: String, xs: Vector[Float64], ys: Vector[Float64]): MultiMesh2d.MultiMesh2d =
        MultiMesh2d.build(texture, None, xs, ys)

    /// 群れ 1 つの依頼。群れ全体の値はすべて素の既定（位置 0・大きさ 1・回転 0・白・不透明）。
    def cmdOf(mesh: MultiMesh2d.MultiMesh2d): DrawCmd.MultiMesh2dRenderCmd =
        let { texture = texture | _ } = MultiMesh2d.fieldsOf(mesh);
        { mesh = mesh, texture = texture, uvOffset = { x = 0.0, y = 0.0 }, uvScale = { x = 1.0, y = 1.0 }, regionSize = None, textureSize = None,
          tint = None, alpha = 1.0, blend = DrawCmd.BlendMode.Normal, zIndex = 0, position = { x = 0.0, y = 0.0 }, scale = 1.0, rotation = 0.0, clip = None }

    def threeAt(texture: String): DrawCmd.MultiMesh2dRenderCmd =
        cmdOf(meshOf(texture, Vector#{3.0, 10.0, -4.0}, Vector#{2.0, -7.0, 5.0}))

    def spriteOf(texture: String, x: Float64, blend: DrawCmd.BlendMode, clip: Option[Rect2.Rect2]): DrawCmd.Drawable =
        DrawCmd.make({
          texture = texture, position = { x = x, y = 2.0 }, scale = { x = 1.0, y = 1.0 },
          rotation = 0.0, color = { r = 1.0, g = 0.5, b = 0.25 }, alpha = 1.0,
          centered = false, uvOffset = { x = 0.0, y = 0.0 }, uvScale = { x = 1.0, y = 1.0 },
          zIndex = 0, style = None, clip = clip, blend = blend, mask = Nil, squashY = 1.0 })

    def plain(texture: String): DrawCmd.Drawable = spriteOf(texture, 0.0, DrawCmd.BlendMode.Normal, None)

    def clipRect(): Rect2.Rect2 = { position = { x = 1.0, y = 2.0 }, size = { x = 30.0, y = 20.0 } }

    def triangle(): DrawCmd.PolygonRenderCmd =
        { vertices = { x = 0.0, y = 0.0 } :: { x = 4.0, y = 0.0 } :: { x = 0.0, y = 4.0 } :: Nil, color = { r = 0.0, g = 0.0, b = 0.0 },
          alpha = 1.0, zIndex = 0, clip = None, blend = DrawCmd.BlendMode.Normal, grad = None, triangles = None, texture = None }

    /// 群れの 1 匹ずつを、Extract.pushMember と同じ式で Drawable にした列（期待値の側）。
    def referenceOf(cmd: DrawCmd.MultiMesh2dRenderCmd): List[DrawCmd.Drawable] =
        let { mesh = mesh, texture = texture, uvOffset = uvOffset, uvScale = uvScale, regionSize = regionSize, textureSize = textureSize, tint = tint,
              alpha = alpha, blend = blend, zIndex = z, position = pos, scale = s, rotation = r, clip = clip | _ } = cmd;
        let { xs = xs, ys = ys, rotations = rots, scales = scs, colors = colors | _ } = MultiMesh2d.fieldsOf(mesh);
        let turns = Num.tau() * r;
        let c = Num.cos(turns);
        let sn = Num.sin(turns);
        let colorValues = Option.getWithDefault(Vector.empty(), colors);
        List.range(0, Vector.length(xs)) |> List.map(i -> {
            let x = Vector.get(i, xs);
            let y = MultiMesh2d.valueAt(ys, i, 0.0);
            let size = MultiMesh2d.valueAt(scs, i, 1.0) * s;
            let shown = match (regionSize, textureSize) {
                case (Some(a), Some(b)) => { x = size * a#x / b#x, y = size * a#y / b#y }
                case _                  => { x = size, y = size }
            };
            let color = match tint {
                case Some(t) => t
                case None    =>
                    if (Vector.length(colorValues) >= i * 3 + 3)
                        { r = Vector.get(i * 3, colorValues), g = Vector.get(i * 3 + 1, colorValues), b = Vector.get(i * 3 + 2, colorValues) }
                    else { r = 1.0, g = 1.0, b = 1.0 }
            };
            DrawCmd.fromParts(texture, { x = pos#x + s * (x * c - y * sn), y = pos#y + s * (x * sn + y * c) }, shown,
                              Num.tau() * (MultiMesh2d.valueAt(rots, i, 0.0) + r), color, alpha, true, uvOffset, uvScale, z, None, clip, blend, Nil)
        })

    /// items を順に積んだ RenderList と run の状態（run はまだ閉じていない）。capacity = instance の入れ物の数。
    def emitAll(items: List[Merged], upsideDown: Set[String], warnLog: Ref[Set[String], Global], capacity: Int32): (RenderList, Array[Int32, Global]) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let st: Array[Int32, Global] = Array.empty(Global, stateSize());
        let list = newRenderList(FloatBuffer.allocate(instanceFloats() * Int32.max(1, capacity)), FloatBuffer.allocate(vertexFloats() * 64));
        emitMerged(st, list, 1.0, 1.0, registry(), upsideDown, warnLog, items);
        (list, st)
    }

    def freshWarnLog(): Ref[Set[String], Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.fresh(Global, Set.empty())
    }

    /// "missing" を知らせ済みの控え（知らせの文を標準エラーへ出させない）。
    def knownMissing(): Ref[Set[String], Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.fresh(Global, Set#{"missing"})
    }

    /// 使った instance の float 全部と、行の欄（0〜11）全部。
    def snapshot(list: RenderList): (List[Float32], List[List[Int32]]) \ IO =
        let used = nextInstanceOf(list);
        (List.range(0, used * instanceFloats()) |> List.map(i -> list#instances.get(i)),
         List.range(0, rowCountOf(list)) |> List.map(row -> List.range(0, 12) |> List.map(col -> cellAt(rowsOf(list), row, col))))

    /// 群れを Drawable に広げた道（emitMerged の MSprite）で積んで閉じた結果。
    def viaDrawables(cmd: DrawCmd.MultiMesh2dRenderCmd, upsideDown: Set[String]): (List[Float32], List[List[Int32]]) \ IO =
        let items = referenceOf(cmd) |> List.map(Merged.MSprite);
        let (list, st) = emitAll(items, upsideDown, freshWarnLog(), List.length(items));
        closeRuns(st, list);
        snapshot(list)

    /// 群れを列のまま積む道（MMultiMesh2d）で積んで閉じた結果。入れ物は caps の数ちょうど（足りなければ書き込みで落ちる）。
    def viaGroup(cmd: DrawCmd.MultiMesh2dRenderCmd, upsideDown: Set[String]): (List[Float32], List[List[Int32]]) \ IO =
        let (list, st) = emitAll(Merged.MMultiMesh2d(cmd) :: Nil, upsideDown, freshWarnLog(), multiMeshCaps(cmd :: Nil));
        closeRuns(st, list);
        snapshot(list)

    def same(cmd: DrawCmd.MultiMesh2dRenderCmd, upsideDown: Set[String]): Unit \ {Assert, IO} =
        Assert.assertEq(expected = viaDrawables(cmd, upsideDown), viaGroup(cmd, upsideDown))

    // ── 道の一致（1〜6） ──

    /// 回転・大きさ・色なしの素の群れ。
    @Test
    def testPlainGroupMatchesDrawables(): Unit \ {Assert, IO} = same(threeAt("a"), Set.empty())

    /// 1 匹の回転と大きさ（短い列）・群れの回転・大きさ・位置・alpha を全部掛けた群れ。
    @Test
    def testRotatedScaledGroupMatchesDrawables(): Unit \ {Assert, IO} =
        let mesh = meshOf("a", Vector#{3.0, 10.0, -4.0}, Vector#{2.0, -7.0})
                   |> MultiMesh2d.withRotations(Vector#{0.25, 0.1})
                   |> MultiMesh2d.withScales(Vector#{2.0, 0.5, 1.5});
        same({ rotation = 0.125, scale = 1.5, position = { x = 40.0, y = 25.0 }, alpha = 0.7 | cmdOf(mesh) }, Set.empty())

    /// 切り出し（regionSize・textureSize・uv）つき。
    @Test
    def testRegionGroupMatchesDrawables(): Unit \ {Assert, IO} =
        same({ regionSize = Some({ x = 8.0, y = 4.0 }), textureSize = Some({ x = 16.0, y = 8.0 }),
               uvOffset = { x = 0.5, y = 0.0 }, uvScale = { x = 0.5, y = 0.5 } | threeAt("a") }, Set.empty())

    /// tint があれば全員その色。
    @Test
    def testTintedGroupMatchesDrawables(): Unit \ {Assert, IO} =
        same({ tint = Some({ r = 0.2, g = 0.4, b = 0.6 }) | threeAt("a") }, Set.empty())

    /// 匹ごとの色（colors）がある群れ。
    @Test
    def testPerMemberColorsMatchDrawables(): Unit \ {Assert, IO} =
        let mesh = meshOf("a", Vector#{3.0, 10.0, -4.0}, Vector#{2.0, -7.0, 5.0})
                   |> MultiMesh2d.withColors(i -> { r = Int32.toFloat64(i) / 4.0, g = 0.5, b = 0.25 });
        same(cmdOf(mesh), Set.empty())

    /// 上下逆の描き先の絵は uv が反転する。
    @Test
    def testUpsideDownTargetFlipsUv(): Unit \ {Assert, IO} =
        same({ uvOffset = { x = 0.25, y = 0.25 }, uvScale = { x = 0.5, y = 0.5 } | threeAt("fx") }, Set#{"fx"})

    /// font_ で始まる絵は sdf で描く。
    @Test
    def testFontTextureGroupMatchesDrawables(): Unit \ {Assert, IO} = same(threeAt("font_x"), Set.empty())

    /// 空の絵の群れは箱の枝（位置は raw のまま・寸法は大きさ）。
    @Test
    def testEmptyTextureGroupMatchesDrawables(): Unit \ {Assert, IO} = same(threeAt(""), Set.empty())

    // ── 絵が無い・0 匹 ──

    /// 絵が registry に無い群れは行を作らず、前後の同じ絵の Sprite は 1 つの run のまま。
    @Test
    def testMissingTextureKeepsSpriteRun(): Unit \ {Assert, IO} =
        let items = Merged.MSprite(plain("a")) :: Merged.MMultiMesh2d(threeAt("missing")) :: Merged.MSprite(plain("a")) :: Nil;
        let (list, st) = emitAll(items, Set.empty(), knownMissing(), 2);
        closeRuns(st, list);
        Assert.assertEq(expected = (1, 2), (rowCountOf(list), cellAt(rowsOf(list), 0, 2)))

    /// 知らせ済みの名前の群れは、控えを増やさず行も作らない（毎コマ同じ知らせを出さない）。
    @Test
    def testKnownMissingTextureAddsNothing(): Unit \ {Assert, IO} = unsafe { Read[Global], Write[Global] } as IO {
        let warnLog = knownMissing();
        let (list, _) = emitAll(Merged.MMultiMesh2d(threeAt("missing")) :: Merged.MMultiMesh2d(threeAt("missing")) :: Nil, Set.empty(), warnLog, 0);
        Assert.assertEq(expected = (Set#{"missing"}, 0), (Ref.get(warnLog), rowCountOf(list)))
    }

    /// 絵が無い群れの前に溜まった多角形は行へ閉じる。
    @Test
    def testMissingTextureClosesPolygonRun(): Unit \ {Assert, IO} =
        let (list, _) = emitAll(Merged.MPoly(triangle()) :: Merged.MMultiMesh2d(threeAt("missing")) :: Nil, Set.empty(), knownMissing(), 0);
        Assert.assertEq(expected = 1, rowCountOf(list))

    /// 0 匹の群れは何も変えない（溜まった多角形も閉じない）。
    @Test
    def testEmptyGroupChangesNothing(): Unit \ {Assert, IO} =
        let empty = cmdOf(meshOf("a", Vector.empty(), Vector.empty()));
        let (list, _) = emitAll(Merged.MPoly(triangle()) :: Merged.MMultiMesh2d(empty) :: Nil, Set.empty(), freshWarnLog(), 0);
        Assert.assertEq(expected = (0, 0), (rowCountOf(list), nextInstanceOf(list)))

    // ── run の鍵 ──

    /// 同じ絵・blend・clip の Sprite が前後にあれば群れと 1 行になる。
    @Test
    def testSameKeySpritesShareTheGroupRow(): Unit \ {Assert, IO} =
        let items = Merged.MSprite(plain("a")) :: Merged.MMultiMesh2d(threeAt("a")) :: Merged.MSprite(plain("a")) :: Nil;
        let (list, st) = emitAll(items, Set.empty(), freshWarnLog(), 5);
        closeRuns(st, list);
        Assert.assertEq(expected = (1, 5), (rowCountOf(list), cellAt(rowsOf(list), 0, 2)))

    /// blend が違う群れは別の行（前・群れ・後ろで 3 行）。
    @Test
    def testDifferentBlendSplitsRows(): Unit \ {Assert, IO} =
        let added = { blend = DrawCmd.BlendMode.Add | threeAt("a") };
        let items = Merged.MSprite(plain("a")) :: Merged.MMultiMesh2d(added) :: Merged.MSprite(plain("a")) :: Nil;
        let (list, st) = emitAll(items, Set.empty(), freshWarnLog(), 5);
        closeRuns(st, list);
        Assert.assertEq(expected = (3, blendCode(DrawCmd.BlendMode.Add)), (rowCountOf(list), cellAt(rowsOf(list), 1, 4)))

    /// clip つきの群れの鍵は、同じ clip の Sprite の鍵と等しい（同じ行になる）。
    @Test
    def testClippedGroupSharesRowWithClippedSprite(): Unit \ {Assert, IO} =
        let items = Merged.MSprite(spriteOf("a", 0.0, DrawCmd.BlendMode.Normal, Some(clipRect()))) ::
                    Merged.MMultiMesh2d({ clip = Some(clipRect()) | threeAt("a") }) :: Nil;
        let (list, st) = emitAll(items, Set.empty(), freshWarnLog(), 4);
        closeRuns(st, list);
        Assert.assertEq(expected = (1, 4), (rowCountOf(list), cellAt(rowsOf(list), 0, 2)))

    /// 群れの行の clip は DrawCmd.clipPixels の画素の矩形。
    @Test
    def testClippedGroupRowKeepsClipPixels(): Unit \ {Assert, IO} =
        let (list, st) = emitAll(Merged.MMultiMesh2d({ clip = Some(clipRect()) | threeAt("a") }) :: Nil, Set.empty(), freshWarnLog(), 3);
        closeRuns(st, list);
        Assert.assertEq(expected = (1, DrawCmd.clipPixels({ scaleX = 1.0, scaleY = 1.0 }, clipRect())),
                        (cellAt(rowsOf(list), 0, 5), (cellAt(rowsOf(list), 0, 6), cellAt(rowsOf(list), 0, 7), cellAt(rowsOf(list), 0, 8), cellAt(rowsOf(list), 0, 9))))

    /// 5,000 匹の群れは 1 行（draw call 1）。
    @Test
    def testBigGroupIsOneRow(): Unit \ {Assert, IO} =
        let n = 5000;
        let xs = List.range(0, n) |> List.map(Int32.toFloat64) |> List.toVector;
        let cmd = cmdOf(meshOf("a", xs, xs));
        let (list, st) = emitAll(Merged.MMultiMesh2d(cmd) :: Nil, Set.empty(), freshWarnLog(), multiMeshCaps(cmd :: Nil));
        closeRuns(st, list);
        Assert.assertEq(expected = (1, n), (rowCountOf(list), cellAt(rowsOf(list), 0, 2)))

    // ── 入れ物の数 ──

    /// 入れ物の数は群れの匹の数の合計（Sprite の数と別に足す）。
    @Test
    def testCapsAreTheSumOfMembers(): Unit \ Assert =
        let two = cmdOf(meshOf("a", Vector#{1.0, 2.0}, Vector#{1.0, 2.0}));
        Assert.assertEq(expected = (5, 5), (multiMeshCaps(threeAt("a") :: two :: Nil), multiMeshCaps(two :: threeAt("a") :: Nil)))

    // ── 割り当て ──

    /// body を 1 回動かす間に今のスレッドが割り当てたバイト数の、暖機の後の 8 回の最小。
    // WhyNot: 1 回だけ測らない — JIT が C1 から C2 へ替わる前後の回は匹ごとに割り当てて見え、同じ道でも 100 倍ぶれる（暖機 3 回では 3 MB 台が出た）。
    def allocatedBytes(body: Unit -> a \ IO): Int64 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let bean = unchecked_cast(ManagementFactory.getThreadMXBean() as SunThreadMXBean);
        let sink = Ref.fresh(Global, (None: Option[a]));
        List.forEach(_ -> Ref.put(Some(body()), sink), List.range(0, 60));
        let id = Thread.currentThread().threadId();
        let once = (_: Int32) -> {
            let before = bean.getThreadAllocatedBytes(id);
            Ref.put(Some(body()), sink);
            bean.getThreadAllocatedBytes(id) - before
        };
        let least = List.foldLeft((acc, i) -> Int64.min(acc, once(i)), Int64.maxValue(), List.range(0, 8));
        discard Ref.get(sink);
        least
    }

    def groupOf(n: Int32): DrawCmd.MultiMesh2dRenderCmd =
        let xs = List.range(0, n) |> List.map(Int32.toFloat64) |> List.toVector;
        cmdOf(meshOf("a", xs, xs))

    /// 群れの道が emit で割り当てるバイト数（入れ物は先に取り、測るのは列を積む間だけ）。
    def emitBytes(items: List[Merged], capacity: Int32): Int64 \ IO =
        let buffer = FloatBuffer.allocate(instanceFloats() * capacity);
        let verts = FloatBuffer.allocate(vertexFloats());
        allocatedBytes(() -> unsafe { Read[Global], Write[Global] } as IO {
            let st: Array[Int32, Global] = Array.empty(Global, stateSize());
            let list = newRenderList(buffer, verts);
            emitMerged(st, list, 1.0, 1.0, registry(), Set.empty(), Ref.fresh(Global, Set.empty()), items);
            closeRuns(st, list);
            rowCountOf(list)
        })

    /// 匹を 8 倍にしても割り当ては 2 倍に届かない（匹ごとの割り当てが無い）。
    @Test
    def testAllocationDoesNotGrowWithMembers(): Unit \ {Assert, IO} =
        let small = emitBytes(Merged.MMultiMesh2d(groupOf(1000)) :: Nil, 1000);
        let large = emitBytes(Merged.MMultiMesh2d(groupOf(8000)) :: Nil, 8000);
        Assert.assertEq(expected = true, large < 2i64 * small)

    /// 群れの道の割り当ては、Drawable の道より 64 KB を越えて多くならない（8,000 匹）。
    @Test
    def testAllocationIsNoMoreThanDrawablePath(): Unit \ {Assert, IO} =
        let n = 8000;
        let drawables = referenceOf(groupOf(n)) |> List.map(Merged.MSprite);
        let viaGroupBytes = emitBytes(Merged.MMultiMesh2d(groupOf(n)) :: Nil, n);
        let viaDrawableBytes = emitBytes(drawables, n);
        Assert.assertEq(expected = true, viaGroupBytes <= viaDrawableBytes + 65536i64)
}
