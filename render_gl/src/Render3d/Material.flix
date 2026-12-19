mod Render3d.Material {
    import java.util.HashMap
    import fge.gl.GlContext
    import java.lang.Object
    use Render3d.TextureTable3d
    use Render3d.{MaterialEntry, MeshDraw, TextureRead, TextureSlot, TextureSource}
    use Scene3dRenderer.{RegisteredTexture}
    use Render3d.TextureTable3d.{TextureHit, findTexture}

    /// 1 回の prepare の材質の表（GL の backend の持ち物）。entries = 聞かれた順の材質のプログラム（組めなかった物は program が 0）・
    /// orders = 計画へ返す順の番号（entries と同じ並び・0 = 使えないので頂点の色で描く）。
    // WhyNot: 描く時に材質の鍵の字で materialsRef から引き直さない — 計画は同じプログラムの材質を 1 つの問い合わせにまとめ（ScenePlan.requestOf）、
    //   木の鍵がぶつかった材質だけを別の問い合わせにする。字で引くと、その 2 つが同じ鍵の 1 つの控えを指し、後で組み直した方のプログラムで両方を描く。
    pub type alias MaterialTable = { entries = Vector[MaterialEntry], orders = Vector[Int32] }

    /// 表の handle 番の材質のプログラム。
    pub def entryAt(table: MaterialTable, handle: Int32): MaterialEntry = Vector.get(handle, table#entries)

    /// 場面 1 つの中で引いた材質の絵。使い方（heldUseOf の番号）ごとに、名前 → BoundTexture。drawScene が場面ごとに作り、行の絵を上げる時（uploadRows）に置き、
    /// 貼る時（bindMaterial）に読む。控えに無い名前は引いて置く。
    // WhyNot: 場面をまたいで持たない — 登録の絵の段つきの写しは元の版（copyStamp）が替わると TextureTable3d.ensure がコマの途中でも作り直し、番号が替わる。
    //   場面 1 つの中では版が替わらず、絵を捨てるのはコマの終わりの sweepTextures3d だけなので、控えた番号は古くならない。
    // WhyNot: 影の地図と SSAO の mask の絵をこれで引かない — 場面の行を上げる前に描くので、控えはまだ無い（今の resolveTextureAs で引く）。
    // WhyNot: 鍵を (名前, TextureUse) の Flix の値にしない — java.util.HashMap は Java の equals と hashCode で比べ、Flix の値の等しさと合う保証が無い。
    pub type alias HeldTextures = Array[HashMap[String, Object], Global]

    pub def freshHeldTextures(): HeldTextures \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Array#{ new HashMap(), new HashMap(), new HashMap(), new HashMap() } @ Global
    }

    /// 使い方の HeldTextures の並びの番号。
    pub def heldUseOf(textureUse: Texture3d.TextureUse): Int32 = match textureUse {
        case Texture3d.TextureUse.MaterialTexture                    => 0
        case Texture3d.TextureUse.NormalMap                          => 1
        case Texture3d.TextureUse.Lightmap(Texture3d.ColorSpace.Srgb)   => 2
        case Texture3d.TextureUse.Lightmap(Texture3d.ColorSpace.Linear) => 3
    }

    /// プログラム entry と材質 m で頭の物 head の batch を描く時に貼る絵の (知らせの中の呼び名, 名前, 使い方)（材質の絵・法線マップ・lightmap。描く時の知らせと同じ呼び名・同じ段の鍵）。
    pub def materialTextureNames(entry: MaterialEntry, m: Scene3d.MaterialFields, head: MeshDraw): List[TextureRead] =
        let reads = if (List.isEmpty(entry#texReads)) Nil
                    else Scene3d.Backend.materialTexReadsOf(m) |> List.take(Scene3d.Backend.maxMaterialTextures())
                        |> List.map(nf -> ("材質の絵", fst(nf), Texture3d.TextureUse.MaterialTexture));
        let normal = if (entry#normalMapped) m#normalMap |> Option.toList |> List.map(n -> ("材質の絵", n#texture, Texture3d.TextureUse.NormalMap)) else Nil;
        let baked = if (entry#lightmapped) Scene3d.Backend.lightmapOfFields(head#fields) |> Option.toList
                        |> List.map(lm -> ("lightmap の絵", lm#texture, Texture3d.TextureUse.Lightmap(lm#colorSpace))) else Nil;
        List.flatten(reads :: normal :: baked :: Nil)

    /// 段つきの写しを作り直す鍵（元の絵の番号と版。どちらかが変われば元の絵が作り直された）。
    pub def copyStamp(t: RegisteredTexture): String = "${t#texId}:${t#version}"

    pub def mipCopyKey(gl: GlContext, name: String, average: Mip.Average): String \ IO = name + ":" + mipKeyOf(gl, average)

    pub def mipKeyOf(gl: GlContext, average: Mip.Average): String \ IO = TextureTable3d.mipKeyOf(gl.prefersGpuMipmap(), average)

    /// width × height の絵の段の辺の列（段 0 から 1 × 1 まで）。
    pub def mipSizesOf(width: Int32, height: Int32): List[(Int32, Int32)] =
        if (width <= 1 and height <= 1) (width, height) :: Nil
        else (width, height) :: mipSizesOf(Int32.max(1, width / 2), Int32.max(1, height / 2))

    /// 名前 name の絵を使い方 textureUse で gl に貼る時の、絵の表 table の鍵（gen = 今のコマの世代）。source のどこにも無い名前は None。
    pub def textureSlotOf(gl: GlContext, table: TextureTable3d.Table, gen: Int64, source: TextureSource, name: String, textureUse: Texture3d.TextureUse): Option[TextureSlot] \ IO =
        let average = Texture3d.mipAverageOf(Texture3d.mipSpaceOf(textureUse));
        findTexture(source, name) |> Option.map(hit -> match hit {
            case TextureHit.Own(t)        => TextureTable3d.sceneSlotOf(table, gen, t, mipKeyOf(gl, average))
            case TextureHit.Registered(_) => TextureSlot.Copy(mipCopyKey(gl, name, average))
        })

    /// 段の列を GPU に置いた時の大きさ（バイト）。
    pub def chainBytes(chain: List[ShaderEval.TexData]): Int64 =
        chain |> List.foldLeft((acc, td) -> acc + Int32.toInt64(td#width) * Int32.toInt64(td#height) * 4i64, 0i64)

    /// 1 つの鍵に並べる、木の違う材質のプログラムの数の目安（超えたら知らせる）。
    // WhyNot: 64 bit の鍵の偶然のぶつかりで知らせない — 2 つ目からは "#番号" の鍵で正しく描ける。目安を超えるのは、毎コマ自分と等しくない木（NaN）を作る時。
    pub def thrashLimit(): Int32 = 8

    /// entries = (鍵, プログラムの番号, 最後に使った世代)。追い出す材質の鍵。今と前のコマで使った材質
    /// （Pass の場面は画面のコマの 1 つ前の世代で描かれる）と、先に上げた preloaded は選ばない。
    pub def materialEvictions(gen: Int64, preloaded: Set[Int32], entries: List[(String, Int32, Int64)]): List[String] =
        let live = entries |> List.filterMap(e -> { let (_, program, lastUsed) = e; if (lastUsed >= gen - 1i64) Some(program) else None }) |> List.toSet;
        let pinned = Set.union(live, preloaded);
        // WhyNot: 上限を固定の数にしない — 材質の数はゲームが決めるので、多いゲームで毎コマ作っては捨てるだけになる。
        RenderShaderCache.computeEvictions({ entries = entries, pinned = pinned, cap = Int32.max(64, Set.size(pinned) * 2) })
}
