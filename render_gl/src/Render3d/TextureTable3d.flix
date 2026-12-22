// Render3d.TextureTable3d — 3D の材質の絵の置き場の表（Render3d.TextureSlot → 番号・段の数・大きさ・最後に使ったコマ）を、GL（Render3d.Material）と
// WebGPU（Render3d.WebGpuRenderer）が同じ関数で育てる。番号を振る・作り直すか・上げられなかった絵をいつ試し直すか・上限で捨てる物を選ぶのはここ。
// GPU の絵を作る（make）・捨てる（destroy）所だけを backend の関数で受け、backend は番号から自分の物を引く。
// 場面の絵の鍵（sceneSlotOf）は Texture3d.contentHash で引き当て、控えの絵（弱い参照）と画素を比べて確かめる（Render3d.ContentMatch）。
// 中身の違う絵が同じ鍵に当たったら、鍵に "#番号" を足した次の鍵を引く。
// 番号は計画の行の絵の組（Render3d.SceneList の reads）に載り、行を流す時に backend が作る（numberOf で振ってから ensure で作る）。
// WhyNot: 表を backend ごとに持たない — 上限の数え方・先に上げた物の守り方・試し直しの間が 2 本に分かれ、片方だけ直す事になる（Render3d.MeshTable と同じ）。
mod Render3d.TextureTable3d {
    import java.lang.Object
    import java.lang.ref.WeakReference
    use Render3d.{TextureSlot, TextureSource}
    use Render3d.Internal.CacheBudget.{Budget, budgetEvictions, isOverBudget}

    /// 作った絵の中身。levels = 段の数・bytes = 段を合わせた置き場の大きさ・stamp = 作り直しの鍵（段つきの写しは元の絵の番号と版・場面の絵は ""）。
    pub type alias Created = { levels = Int32, bytes = Int64, stamp = String }

    /// 絵 1 枚の控え。handle = 番号・created = 作った物（まだなら None）・lastUsed = 最後に使ったコマの世代（要素 1 つ）・
    /// picture = この番号に作る場面の絵（弱い参照。sceneSlotOf が引き当てた絵と画素を比べる相手。全体の登録の絵の写しは None）。
    pub type alias Entry = { handle = Int32, created = Option[Created], lastUsed = Array[Int64, Global], picture = Option[WeakReference[Object]] }

    /// 表。entries = 鍵 → 控え・free = 捨てた後に使い回す番号・next = まだ使っていない一番小さい番号（要素 1 つ）・
    /// retry = 作れなかった鍵 → 最後に試したコマの世代（retryFrames の間は試さない）・dropped = 前に takeDropped を呼んでから捨てた番号・
    /// checked = 控えの絵と画素を比べて同じと確かめた組。
    pub type alias Table = {
        entries = Ref[Map[TextureSlot, Entry], Global], free = Ref[List[Int32], Global], next = Array[Int32, Global], retry = Ref[Map[TextureSlot, Int64], Global],
        dropped = Ref[List[Int32], Global], checked = Render3d.ContentMatch.Checked
    }

    /// 名前で引いた絵。Own = 場面の textures の絵・Registered = 全体の登録の絵。
    pub enum TextureHit {
        case Own(Texture3d.Texture3d)
        case Registered(Scene3dRenderer.RegisteredTexture)
    }

    /// 名前 name の絵を引く。"tex3d:" は source#own・ほかは全体の登録から。無ければ None。
    pub def findTexture(source: TextureSource, name: String): Option[TextureHit] \ IO =
        if (String.startsWith(prefix = Texture3d.namePrefix(), name)) Map.get(name, source#own) |> Option.map(TextureHit.Own)
        else (source#textureOf)(name) |> Option.map(TextureHit.Registered)

    /// 名前 name の絵が場面の half の絵（Texture3d.Format.Rgba16Float）か（全体の登録の絵と無い絵は偽）。
    pub def isHalfTexture(source: TextureSource, name: String): Bool \ IO =
        findTexture(source, name) |> Option.exists(hit -> match hit {
            case TextureHit.Own(t)        => Texture3d.formatOf(t) == Texture3d.Format.Rgba16Float
            case TextureHit.Registered(_) => false
        })

    /// 置き場の鍵の、段の作り方の部分。gpuMip = backend が段を GPU に作らせる（GL の prefersGpuMipmap）。
    // WhyNot: GPU が段を作る機種で平均の仕方を鍵に入れない — generateMipmap は平均の仕方を選べないので、色と法線に貼った同じ絵が同じ段の 2 枚になる。
    /// 字は Mip.Average の ToString と同じ。
    // WhyNot: ToString.toString(average) を呼ばない — 絵 1 枚を引くたびに同じ字を作り直す（毎コマ、行の数 × 絵の数）。
    pub def mipKeyOf(gpuMip: Bool, average: Mip.Average): String =
        if (gpuMip) "gpu" else match average {
            case Mip.Average.SrgbCurve => "SrgbCurve"
            case Mip.Average.Raw       => "Raw"
        }

    /// width × height の絵の段の数（段 0 から 1 × 1 まで・次の段の辺は floor(n / 2)。Mip.build と同じ数え方）。
    pub def levelsOf(width: Int32, height: Int32): Int32 =
        if (width <= 1 and height <= 1) 1 else 1 + levelsOf(Int32.max(1, width / 2), Int32.max(1, height / 2))

    /// 材質の絵の名前 name を使い方 textureUse で貼る時の、表 table の鍵と段の数（計画が行の reads と values に書く。gen = 今のコマの世代）。
    /// gpuMip は mipKeyOf と同じ。レンダーターゲットは段 1。上下を返して読む絵（GL のレンダーターゲット。GL の描き手が表を通さずに貼る）と、どこにも無い名前は None（表に載せない）。
    pub def readOf(table: Table, gen: Int64, gpuMip: Bool, source: TextureSource, name: String, textureUse: Texture3d.TextureUse): Option[(TextureSlot, Int32)] \ IO =
        findTexture(source, name) |> Option.flatMap(readOfHit(table, gen, gpuMip, name, textureUse))

    /// readOf の、名前 name を引いた絵 hit が既にある形。
    pub def readOfHit(table: Table, gen: Int64, gpuMip: Bool, name: String, textureUse: Texture3d.TextureUse, hit: TextureHit): Option[(TextureSlot, Int32)] \ IO =
        let mipKey = mipKeyOf(gpuMip, Texture3d.mipAverageOf(Texture3d.mipSpaceOf(textureUse)));
        match hit {
            case TextureHit.Own(t)        => Some((sceneSlotOf(table, gen, t, mipKey), levelsOf(Texture3d.width(t), Texture3d.height(t))))
            case TextureHit.Registered(t) =>
                if (t#flipped) None
                else Some((TextureSlot.Copy(name + ":" + mipKey), if (t#renderTarget) 1 else levelsOf(roundSide(t#width), roundSide(t#height))))
        }

    def roundSide(v: Float64): Int32 = Float64.tryToInt32(Float64.round(v)) |> Option.getWithDefault(1)

    /// 作れなかった絵を試し直すまでのコマの数。
    // WhyNot: 毎コマ試し直さない — 機種が絵を持つまでの間、毎コマ GPU のテクスチャを作っては捨てる。
    pub def retryFrames(): Int64 = 60i64

    /// 空の表。
    pub def fresh(): Table \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { entries = Ref.fresh(Global, Map.empty()), free = Ref.fresh(Global, Nil), next = Array#{0} @ Global, retry = Ref.fresh(Global, Map.empty()),
          dropped = Ref.fresh(Global, Nil), checked = Render3d.ContentMatch.fresh() }
    }

    /// 場面の絵 t を段の作り方 mipKey（mipKeyOf）で置く鍵（無ければ控えを作って番号を振る。GPU には作らない）。lastUsed を gen にする。
    /// 同じ鍵の控えの絵と画素が違えば、鍵に "#番号" を足した次の鍵を引く。
    pub def sceneSlotOf(table: Table, gen: Int64, t: Texture3d.Texture3d, mipKey: String): TextureSlot \ IO =
        Render3d.ContentMatch.advanceTo(table#checked, gen);
        let base = Texture3d.contentHash(t);
        sceneSlotAt(table, gen, t, base, mipKey, base, 1)

    /// 控えの絵が捨てられていて、前のコマから使っていない控えは、別の鍵へ退けて slot に t の控えを作り直す（画素を比べられない）。
    // WhyNot: 控えの絵が捨てられた控えを次の鍵へ飛ばすだけにしない — 絵を作り直しては手放すゲームで、鍵の列が長くなり続ける。
    def sceneSlotAt(table: Table, gen: Int64, t: Texture3d.Texture3d, base: String, mipKey: String, key: String, next: Int32): TextureSlot \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let slot = TextureSlot.Scene(key + ":" + mipKey);
        let entries = Ref.get(table#entries);
        match Map.get(slot, entries) {
            case None        => putScene(table, gen, t, slot, entries)
            case Some(found) =>
                if (isSamePicture(table, found, t)) { Array.put(gen, 0, found#lastUsed); slot }
                else if (isGonePicture(found) and Array.get(0, found#lastUsed) < gen - 1i64)
                    putScene(table, gen, t, slot, Map.insert(TextureSlot.Scene("${key}!${Int32.toString(found#handle)}:${mipKey}"), found, Map.remove(slot, entries)))
                else sceneSlotAt(table, gen, t, base, mipKey, "${base}#${Int32.toString(next)}", next + 1)
        }
    }

    def putScene(table: Table, gen: Int64, t: Texture3d.Texture3d, slot: TextureSlot, entries: Map[TextureSlot, Entry]): TextureSlot \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let picture: Object = unchecked_cast(t as Object);
        Render3d.ContentMatch.keep(table#checked, picture);
        let entry = { handle = takeHandle(table), created = None, lastUsed = Array#{gen} @ Global,
                      picture = Some(Render3d.ContentMatch.weakOf(picture)) };
        Ref.put(Map.insert(slot, entry, entries), table#entries);
        Ref.put(Map.remove(slot, Ref.get(table#retry)), table#retry);
        slot
    }

    def isSamePicture(table: Table, e: Entry, t: Texture3d.Texture3d): Bool \ IO = match e#picture {
        case Some(w) => Render3d.ContentMatch.isSameWeak(table#checked, w, unchecked_cast(t as Object),
                            (a, b) -> Texture3d.isSameContent(unchecked_cast(a as Texture3d.Texture3d), unchecked_cast(b as Texture3d.Texture3d)))
        case None    => false
    }

    def isGonePicture(e: Entry): Bool \ IO = match e#picture {
        case Some(w) => Render3d.ContentMatch.isGone(w)
        case None    => true
    }

    /// 鍵 slot の番号（無ければ振る。GPU には作らない）。どちらでも lastUsed を gen にする。
    pub def numberOf(table: Table, gen: Int64, slot: TextureSlot): Int32 \ IO = touch(table, gen, slot)#handle

    // WhyNot: 使った世代を書くのに Map.insert しない — 木の道を作り直し、毎コマ 行の数 × 絵の数だけ割り当てる。
    def touch(table: Table, gen: Int64, slot: TextureSlot): Entry \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let entries = Ref.get(table#entries);
        match Map.get(slot, entries) {
            case Some(found) => Array.put(gen, 0, found#lastUsed); found
            case None        => putEntry(table, entries, slot, { handle = takeHandle(table), created = None, lastUsed = Array#{gen} @ Global, picture = None })
        }
    }

    def putEntry(table: Table, entries: Map[TextureSlot, Entry], slot: TextureSlot, entry: Entry): Entry \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put(Map.insert(slot, entry, entries), table#entries);
        entry
    }

    def takeHandle(table: Table): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match Ref.get(table#free) {
        case h :: rest =>
            Ref.put(rest, table#free);
            h
        case Nil =>
            let h = Array.get(0, table#next);
            Array.put(h + 1, 0, table#next);
            h
    }
    }

    /// 鍵 slot の絵の番号と作った物（lastUsed を gen にする）。作っていないか stamp が違えば、前の物を destroy で捨ててから make(番号) で作る。
    /// make が None（作れない）なら控えずに None を返し、retryFrames の間は make を呼ばずに None を返す。
    // WhyNot: 作れなかった絵を作った物として控えない — 控えると機種が後から絵を持っても、置き場から落ちるまで黒いまま。
    pub def ensure(table: Table, destroy: Int32 -> Unit \ IO, gen: Int64, slot: TextureSlot, stamp: String,
                   make: Int32 -> Option[{ levels = Int32, bytes = Int64 }] \ IO): Option[(Int32, Created)] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let entry = touch(table, gen, slot);
        match entry#created {
            case Some(c) if c#stamp == stamp => Some((entry#handle, c))
            case old =>
                if (Option.nonEmpty(old)) destroy(entry#handle) else ();
                let waiting = Map.get(slot, Ref.get(table#retry)) |> Option.exists(tried -> gen - tried < retryFrames());
                let made = if (waiting) None else make(entry#handle);
                match made {
                    case Some(m) =>
                        let created = { levels = m#levels, bytes = m#bytes, stamp = stamp };
                        Ref.put(Map.insert(slot, { created = Some(created) | entry }, Ref.get(table#entries)), table#entries);
                        Ref.put(Map.remove(slot, Ref.get(table#retry)), table#retry);
                        Some((entry#handle, created))
                    case None =>
                        Ref.put(Map.insert(slot, { created = None | entry }, Ref.get(table#entries)), table#entries);
                        if (waiting) () else Ref.put(Map.insert(slot, gen, Ref.get(table#retry)), table#retry);
                        None
                }
        }
    }

    /// 前に呼んでから捨てた番号（上限で捨てた絵と、番号を振っただけで古くなった物）を返し、控えを空にする。画面のコマの終わりに 1 回呼ぶ。
    pub def takeDropped(table: Table): Set[Int32] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let dropped = List.toSet(Ref.get(table#dropped));
        Ref.put(Nil, table#dropped);
        dropped
    }

    /// 番号 handles の絵の lastUsed の入れ物（表を一巡する）。
    pub def lastUsedCellsOf(table: Table, handles: Set[Int32]): Vector[Array[Int64, Global]] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Set.isEmpty(handles)) Vector.empty()
        else Ref.get(table#entries) |> Map.valuesOf |> List.filter(e -> Set.memberOf(e#handle, handles)) |> List.map(e -> e#lastUsed) |> List.toVector
    }

    /// 番号 handles の絵を今のコマ gen で使った物にする（表を一巡する。名前を引き直さずに持ち越した行の絵を使った物にする）。
    pub def touchHandles(table: Table, gen: Int64, handles: Set[Int32]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Set.isEmpty(handles)) ()
        else Ref.get(table#entries) |> Map.forEach((_, e) -> if (Set.memberOf(e#handle, handles)) Array.put(gen, 0, e#lastUsed) else ())
    }

    /// 作った絵の鍵 → 控え。
    pub def createdOf(table: Table): Map[TextureSlot, (Int32, Created, Int64)] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(table#entries) |> Map.filterMap(e -> e#created |> Option.map(c -> (e#handle, c, Array.get(0, e#lastUsed))))
    }

    /// 置き場の上限 budget を超えた時だけ、今と前のコマで使っていない古い物から（先に上げた preloaded は後へ）destroy で捨て、捨てた鍵と、
    /// 捨てた後も上限を超えているかを返す（Pass の場面は画面のコマの 1 つ前の世代で描かれる）。作っていない番号で gen − 1 より前の物も外す。
    /// 場面の絵（TextureSlot.Scene）は枚数に数え、段つきの写しは大きさにだけ数える。画面のコマの終わりに 1 回呼ぶ。
    pub def sweep(table: Table, destroy: Int32 -> Unit \ IO, gen: Int64, budget: Budget, preloaded: Set[TextureSlot]): (List[TextureSlot], Bool) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (hasNothingToSweep(Ref.get(table#entries), gen, budget)) (Nil, false)
        else sweepOver(table, destroy, gen, budget, preloaded)
    }

    /// 上限の内で、外す古い番号（作っていない物）も無いか（数え方は Render3d.Internal.CacheBudget.budgetTotals と同じ）。
    // WhyNot: 毎コマ createdOf と budgetEntries の list を作ってから上限を比べない — 上限の内のコマ（ほとんど全部）で絵の数だけ割り当てる。
    def hasNothingToSweep(entries: Map[TextureSlot, Entry], gen: Int64, budget: Budget): Bool \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let (n, size, stale) = Map.foldLeftWithKey((acc, slot, e) -> {
            let (count, bytes, anyStale) = acc;
            match e#created {
                case Some(c) => (if (isCounted(slot)) count + 1 else count, bytes + c#bytes, anyStale)
                case None    => (count, bytes, anyStale or Array.get(0, e#lastUsed) < gen - 1i64)
            }
        }, (0, 0i64, false), entries);
        not stale and n <= budget#count and size <= budget#size
    }

    def sweepOver(table: Table, destroy: Int32 -> Unit \ IO, gen: Int64, budget: Budget, preloaded: Set[TextureSlot]): (List[TextureSlot], Bool) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let entries = Ref.get(table#entries);
        let budgetEntries = createdOf(table) |> Map.toList |> List.map(ke -> {
            let (slot, (_, c, lastUsed)) = ke;
            (slot, { lastUsed = lastUsed, size = c#bytes, counted = isCounted(slot), preloaded = Set.memberOf(slot, preloaded) })
        });
        let victims = budgetEvictions(budget, gen - 1i64, budgetEntries);
        let stale = entries |> Map.filter(e -> Option.isEmpty(e#created) and Array.get(0, e#lastUsed) < gen - 1i64) |> Map.keysOf;
        let dropped = List.foldLeft((acc, slot) -> Set.insert(slot, acc), stale, victims);
        dropped |> Set.forEach(slot -> Map.get(slot, entries) |> Option.forEach(e -> drop(table, destroy, e)));
        Ref.put(Set.foldLeft((acc, slot) -> Map.remove(slot, acc), entries, dropped), table#entries);
        let victimSet = List.toSet(victims);
        (victims, isOverBudget(budget, List.filter(ke -> not Set.memberOf(fst(ke), victimSet), budgetEntries)))
    }

    def isCounted(slot: TextureSlot): Bool = match slot {
        case TextureSlot.Scene(_) => true
        case TextureSlot.Copy(_)  => false
    }

    def drop(table: Table, destroy: Int32 -> Unit \ IO, e: Entry): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (Option.isEmpty(e#created)) () else destroy(e#handle);
        Ref.put(e#handle :: Ref.get(table#free), table#free);
        Ref.put(e#handle :: Ref.get(table#dropped), table#dropped)
    }

    /// 表の絵を全部捨てる。
    pub def release(table: Table, destroy: Int32 -> Unit \ IO): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(table#entries) |> Map.forEach((_, e) -> if (Option.isEmpty(e#created)) () else destroy(e#handle));
        Ref.put(Map.empty(), table#entries);
        Ref.put(Nil, table#free);
        Ref.put(Nil, table#dropped);
        Array.put(0, 0, table#next);
        Ref.put(Map.empty(), table#retry)
    }
}
