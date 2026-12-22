// Immutable instances can share a static draw plan across cameras and passes.
// WhyNot: Scene names and mesh hashes do not identify a placement. A material,
// pose or transform change must invalidate the plan before this frame is drawn.
pub mod Render3d.ScenePlan.StaticPlacement {
    import java.lang.{Object => JObject}
    import java.lang.System
    import java.lang.ref.WeakReference

    type alias Items = List[Scene3d.Instance3d]
    type alias Runs = List[(Int32, Int32)]
    type alias Span = { start = Int32, count = Int32, source = Items, more = Runs }
    type alias Batch = { span = Span, rest = Items, groups = List[Scene3d.StaticGroup], names = Set[String], boxes = List[Mesh3d.Bounds], touched = Ref[List[Vector[Array[Int64, Global]]],Global], used = Int64 }
    type alias State = { misses = Int32, last = Int64, previous = Items, candidate = Option[Span], batches = List[Batch], serial = Int64 }
    pub type alias Cache = Ref[State, Global]

    pub def fresh(): Cache \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let enabled = RenderNullable.optionalString(System.getenv("FLIX_GE_NO_AUTO_STATIC")) != Some("1");
        Ref.fresh(Global, { misses = 0, last = -1i64, previous = Nil, candidate = None, batches = Nil, serial = if (enabled) 0i64 else -1i64 })
    }

    def same(x: a, y: a): Bool \ IO =
        new WeakReference(unchecked_cast(x as JObject)).refersTo(unchecked_cast(y as JObject))

    def eligible(i: Scene3d.Instance3d): Bool =
        let f = Scene3d.instanceFieldsOf(i);
        f#ditherOpacity == 1.0 and Option.isEmpty(f#pose) and
        not Scene3d.Backend.isBlendedFields(f) and
        not Option.exists(m -> Option.nonEmpty(Scene3d.materialFieldsOf(m)#worldPositionOffset), f#material) and
        Option.isEmpty(Scene3d.skinningOf(i)) and Mesh3d.vertexCount(f#mesh) > 0

    def sameLightmap(a: Option[Scene3d.Lightmap], b: Option[Scene3d.Lightmap]): Bool = match (a, b) {
        case (None, None) => true
        case (Some(x), Some(y)) =>
            x#texture == y#texture and x#intensity == y#intensity and x#maxLevels == y#maxLevels and x#colorSpace == y#colorSpace and
            x#uvRect#position#x == y#uvRect#position#x and x#uvRect#position#y == y#uvRect#position#y and
            x#uvRect#size#x == y#uvRect#size#x and x#uvRect#size#y == y#uvRect#size#y
        case _ => false
    }

    def sameSurface(a: Option[Scene3d.Material3d], b: Option[Scene3d.Material3d]): Bool \ IO = match (a, b) {
        case (None, None) => true
        case (Some(x), Some(y)) =>
            Render3d.ScenePlan.MaterialIntern.sameValue(Scene3d.materialFieldsOf(x), Scene3d.materialFieldsOf(y))
        case _ => false
    }

    // WhyNot: Comparing only the mesh or the transform can leave stale shadows or textures.
    def unchanged(x: Scene3d.Instance3d, y: Scene3d.Instance3d): Bool \ IO =
        let a = Scene3d.instanceFieldsOf(x);
        let b = Scene3d.instanceFieldsOf(y);
        let p = Mat4.asRows(a#world);
        let q = Mat4.asRows(b#world);
        // WhyNot: The identity checks allocate weak references. Reject translation changes first.
        Vector.get(3, p) == Vector.get(3, q) and Vector.get(7, p) == Vector.get(7, q) and Vector.get(11, p) == Vector.get(11, q) and
        (same(x, y) or (
            Option.isEmpty(a#pose) and Option.isEmpty(b#pose) and ContentHash.isSameFloat64s(p, q) and
            a#castShadows == b#castShadows and a#ditherOpacity == b#ditherOpacity and a#name == b#name and
            a#tint#r == b#tint#r and a#tint#g == b#tint#g and a#tint#b == b#tint#b and
            sameLightmap(a#lightmap, b#lightmap) and sameSurface(a#material, b#material) and
            (same(a#mesh, b#mesh) or Mesh3d.isSameContent(a#mesh, b#mesh))))

    def matches(a: Items, b: Items, n: Int32, more: Runs): Bool \ IO =
        if (n == 0) match more {
            case Nil => true
            case (skip, take) :: rest => matches(List.drop(skip, a), List.drop(skip, b), take, rest)
        } else match (a, b) {
            case (x :: xs, y :: ys) => if (unchanged(x, y)) matches(xs, ys, n - 1, more) else false
            case _ => false
        }

    def fits(s: Span, items: Items): Bool \ IO =
        let tail = List.drop(s#start, items);
        same(s#source, tail) or matches(s#source, tail, s#count, s#more)

    // WhyNot: Moving actors can shift an immutable background. Only accept
    // the exact shared tail here. A matching first object could hide edits.
    def shifted(s: Span, tail: Items, pos: Int32, limit: Int32): Option[Span] \ IO = match tail {
        case Nil => None
        case _ :: rest =>
            if (same(s#source, tail)) Some({ start = pos | s })
            else if (pos >= limit) None
            else shifted(s, rest, pos + 1, limit)
    }

    // WhyNot: an effect inserted before a rebuilt background shifts the run without
    // preserving list identity. Try at most one full value comparison per batch.
    def rebuiltShift(s: Span, tail: Items, pos: Int32, limit: Int32): Option[Span] \ IO = match (s#source, tail) {
        case (first :: _, x :: xs) =>
            if (pos != s#start and unchanged(first, x))
                if (matches(s#source, tail, s#count, s#more)) Some({ start = pos | s }) else None
            else if (pos >= limit) None
            else rebuiltShift(s, xs, pos + 1, limit)
        case _ => None
    }

    def findBatch(batches: List[Batch], items: Items): Option[Batch] \ IO = match batches {
        case Nil => None
        case b :: rest =>
            let s = b#span;
            if (fits(s, items)) Some(b)
            else {
                // WhyNot: scanning the entire list for each old background makes a miss expensive.
                let start = Int32.max(0, s#start - 8);
                let tail = List.drop(start, items);
                let hit = match shifted(s, tail, start, s#start + 8) {
                    case None => rebuiltShift(s, tail, start, s#start + 8)
                    case found => found
                };
                match hit {
                    case Some(span) => Some({ span = span | b })
                    case None => findBatch(rest, items)
                }
            }
    }

    // WhyNot: 影を落とさず毎回組み直す同じ形の列は通常のバッチで既にまとまる。
    // 一時停止だけで静的キャッシュを作ると、初回の構築費を回収できない。
    def preferBatch(moving: Bool, x: Scene3d.Instance3d, previous: Scene3d.Instance3d, rest: Items): Bool \ IO = match rest {
        case next :: _ =>
            let a = Scene3d.instanceFieldsOf(x);
            let b = Scene3d.instanceFieldsOf(next);
            not a#castShadows and not b#castShadows and (moving or not same(x, previous)) and
            same(a#mesh, b#mesh) and sameSurface(a#material, b#material)
        case Nil => false
    }

    // WhyNot: Sampling every 64th item misses a fence interleaved with moving actors.
    // Store (dynamic count, static count) only when a static run ends.
    def scan(moving: Bool, a: Items, b: Items, skip: Int32, n: Int32, total: Int32, acc: Runs): Runs \ IO = match (a, b) {
        case (x :: xs, y :: ys) =>
            if (unchanged(x, y) and eligible(x) and not preferBatch(moving, x, y, xs)) scan(moving, xs, ys, skip, n + 1, total + 1, acc)
            else if (n == 0) scan(moving, xs, ys, skip + 1, 0, total, acc)
            else scan(moving, xs, ys, 1, 0, total, (skip, n) :: acc)
        case _ =>
            if (total < 64) Nil
            else List.reverse(if (n == 0) acc else (skip, n) :: acc)
    }

    def splitsBatch(items: Items, tail: Items, start: Int32, count: Int32, more: Runs): Bool =
        let rest = List.append(List.take(start, items), selectSlots(tail, count, more, false, Nil));
        let keys = List.filterMap(x -> {
            let f = Scene3d.instanceFieldsOf(x);
            if (f#castShadows) None else Some(Mesh3d.contentHash(f#mesh))
        }, rest) |> List.toSet;
        not Set.isEmpty(keys) and List.exists(x -> {
            let f = Scene3d.instanceFieldsOf(x);
            not f#castShadows and Set.memberOf(Mesh3d.contentHash(f#mesh), keys)
        }, selectSlots(tail, count, more, true, Nil))

    def candidate(items: Items, previous: Items, moving: Bool): Option[Span] \ IO =
        match scan(moving, items, previous, 0, 0, 0, Nil) {
            case Nil => None
            case (start, count) :: more =>
                let tail = List.drop(start, items);
                // WhyNot: 固定物と移動物で共有する影なしの形を分割するとドローが増え、同じ深度での順序も変わる。
                if (not moving and splitsBatch(items, tail, start, count, more)) candidate(items, previous, true)
                else Some({ start = start, count = count, source = tail, more = more })
        }

    // WhyNot: The cached dynamic slots must never replace the current frame's actors.
    def selectSlots(items: Items, n: Int32, more: Runs, keepStatic: Bool, acc: Items): Items =
        let saved = if (keepStatic) List.foldLeft((xs, x) -> x :: xs, acc, List.take(n, items)) else acc;
        let tail = List.drop(n, items);
        match more {
            case Nil => if (keepStatic) List.reverse(saved) else List.append(List.reverse(saved), tail)
            case (skip, take) :: rest =>
                let out = if (keepStatic) saved else List.foldLeft((xs, x) -> x :: xs, saved, List.take(skip, tail));
                selectSlots(List.drop(skip, tail), take, rest, keepStatic, out)
        }

    def min3(a: Vec3.Vec3, b: Vec3.Vec3): Vec3.Vec3 =
        Vec3.v3(Float64.min(a#x,b#x),Float64.min(a#y,b#y),Float64.min(a#z,b#z))

    def max3(a: Vec3.Vec3, b: Vec3.Vec3): Vec3.Vec3 =
        Vec3.v3(Float64.max(a#x,b#x),Float64.max(a#y,b#y),Float64.max(a#z,b#z))

    // WhyNot: 1 件でも安全な範囲が得られなければ、グループの一部だけの箱では判定しない。
    pub def groupBounds(items: List[Scene3d.Instance3d]): Option[Mesh3d.Bounds] =
        let bounds = (i: Scene3d.Instance3d) -> if (eligible(i)) Scene3d.worldBoundsOf(i) else None;
        match items {
            case Nil => None
            case head :: tail =>
                let box = List.foldLeft((acc, i) -> match (acc, bounds(i)) {
                    case (Some(a), Some(b)) => Some({ min = min3(a#min,b#min), max = max3(a#max,b#max) })
                    case _ => None
                }, bounds(head), tail);
                // WhyNot: GPU の Float32 変換で画面端に残る面を落とさない。
                box |> Option.map(b -> {
                    let pad = (x: Float64) -> 0.01 + 0.00001 * Float64.abs(x);
                    let lo = (x: Float64) -> x - pad(x);
                    let hi = (x: Float64) -> x + pad(x);
                    { min = Vec3.v3(lo(b#min#x),lo(b#min#y),lo(b#min#z)), max = Vec3.v3(hi(b#max#x),hi(b#max#y),hi(b#max#z)) }
                })
        }

    pub def inView(f: Frustum.Frustum): Option[Mesh3d.Bounds] -> Bool =
        let id = Mat4.identity();
        bounds -> match bounds {
            case None => true
            case Some(b) => Frustum.intersectsBox(f,b#min,b#max,id)
        }

    type alias Located = (Scene3d.Instance3d, Mesh3d.Bounds)

    // Bound the number of shadow submissions even for a very spread out set.
    def cells(items: List[Located], depth: Int32): List[(Items,Mesh3d.Bounds)] = match items {
        case Nil => Nil
        case (_,first) :: rest =>
            let box = List.foldLeft((acc,p) -> {
                let b = snd(p);
                { min = min3(acc#min,b#min), max = max3(acc#max,b#max) }
            }, first, rest);
            let d = Vec3.sub(box#max, box#min);
            let axis = (v: Vec3.Vec3) -> if (d#x >= d#y and d#x >= d#z) v#x else if (d#y >= d#z) v#y else v#z;
            let single = () -> (List.map(fst,items),box) :: Nil;
            if (depth == 0 or List.length(items) < 256 or axis(d) < 8.0) single() else {
                let mid = axis(box#min) + axis(box#max);
                let (lo, hi) = List.partition(p -> axis(snd(p)#min) + axis(snd(p)#max) < mid, items);
                // WhyNot: rewriting draw order across overlapping cells changes
                // which surface wins equal-depth tests on coplanar geometry.
                if (List.length(lo) < 64 or List.length(hi) < 64 or
                    List.exists(p -> 2.0 * axis(snd(p)#max) >= mid, lo) or
                    List.exists(p -> 2.0 * axis(snd(p)#min) <= mid, hi)) single()
                else List.append(cells(lo,depth-1), cells(hi,depth-1))
            }
    }

    // 軽い形を分割すると draw call の増加が勝つ。頂点数は自動 Static に切り替わるときだけ調べる。
    def dense(items: List[Located], budget: Int32): Bool =
        if (budget <= 0) true else match items {
            case Nil => false
            case (item, _) :: rest => dense(rest, budget - Mesh3d.vertexCount(Scene3d.instanceFieldsOf(item)#mesh))
        }

    // WhyNot: 先頭の地面だけが境界をまたぐ街では、地面を先に描いて残りを分割できる。
    // 奥行きが同じ面の順序を変えないため、途中の物を先頭へ移さない。
    def districts(items: List[Located]): List[(Items, Mesh3d.Bounds)] =
        let parts = cells(items, 2);
        match (items, parts) {
            case ((floor, b) :: rest, (_, whole) :: Nil) if not List.isEmpty(List.drop(1023, rest)) =>
                let d = Vec3.sub(whole#max, whole#min);
                let span = Vec3.sub(b#max, b#min);
                if (span#x < d#x * 0.75 or span#z < d#z * 0.75 or not dense(rest, 3000000)) parts
                else match cells(rest, 2) {
                    case a :: c :: more => (floor :: Nil, b) :: a :: c :: more
                    case _ => parts
                }
            case _ => parts
        }

    def makeBatch(s: Span, serial: Int64, gen: Int64): Batch \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let located = selectSlots(s#source, s#count, s#more, true, Nil) |> List.filterMap(i -> Scene3d.worldBoundsOf(i) |> Option.map(b -> (i,b)));
        let parts = districts(located);
        let groups = parts |> List.mapWithIndex((n,p) ->
            Scene3d.staticGroup("fge.auto.${serial}.${n}", List.mapWithIndex((i,x) -> (Int32.toString(i),x),fst(p))));
        let names = groups |> List.map(g -> Scene3d.staticGroupFieldsOf(g)#name) |> List.toSet;
        { span = s, rest = selectSlots(s#source, s#count, s#more, false, Nil), groups = groups, names = names, boxes = List.map(snd,parts), touched = Ref.fresh(Global,Nil), used = gen }
    }

    // A depth pass in the same frame is not additional evidence of stability.
    def observe(cache: Cache, gen: Int64, items: Items): Option[Batch] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let st = Ref.get(cache);
        // Keep only the last few backgrounds warm across cuts. These are
        // the same last-used cells the preload path already maintains.
        let recent = List.filter(b -> gen - b#used <= 900i64, st#batches);
        if (gen != st#last and Int64.modulo(gen,64i64) == 0i64)
            List.forEach(b -> List.forEach(v -> Vector.forEach(a -> Array.put(gen,0,a),v),Ref.get(b#touched)),recent)
        else ();
        match findBatch(recent, items) {
            case Some(b) =>
                let kept = { used = gen | b } :: List.filter(x -> not same(x#groups,b#groups),recent);
                Ref.put({ misses = 0, batches = kept, previous = Nil, candidate = None, last = gen | st }, cache);
                Some(b)
            case None if gen == st#last => None
            case None =>
                match Option.filter(s -> gen == st#last + 1i64 and fits(s,items), st#candidate) {
                    case Some(s) =>
                        let b = makeBatch(s,st#serial,gen);
                        Ref.put({ misses = 0, last = gen, previous = Nil, candidate = None, batches = b :: List.take(3,recent), serial = st#serial + 1i64 },cache);
                        Some(b)
                    case _ =>
                        // WhyNot: 動く物ばかりの場面で全件の比較を毎回繰り返さない。
                        // 既存のキャッシュの照合と、候補を採用する直前の照合は省かない。
                        let consecutive = gen == st#last + 1i64;
                        let moving = consecutive and st#misses >= 4;
                        let inspect = not moving or Int64.modulo(gen, 8i64) == 0i64;
                        let found = if (consecutive and inspect) candidate(items, st#previous, moving) else None;
                        let misses = if (not consecutive or Option.nonEmpty(found)) 0 else Int32.min(4, st#misses + 1);
                        Ref.put({ misses = misses, last = gen, previous = items, candidate = found, batches = recent | st },cache);
                        None
                }
        }
    }

    pub def prepare(cache: Cache, gen: Int64, ready: (Scene3d.Scene3dCmd,Scene3d.StaticGroup) -> Option[Vector[Array[Int64, Global]]] \ IO,
                    cmd: Scene3d.RenderCmd): Scene3d.RenderCmd \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let scene = cmd#scene;
        let items = scene#instances;
        let st = Ref.get(cache);
        if (List.isEmpty(List.drop(63,items)) or st#serial < 0i64) {
            if (gen - st#last > 128i64 and (not List.isEmpty(st#previous) or not List.isEmpty(st#batches)))
                Ref.put({ misses = 0, previous = Nil, batches = Nil, candidate = None | st },cache) else ();
            cmd
        } else match observe(cache,gen,items) |> Option.filter(b -> {
            // WhyNot: 同名のグループは構築中のキャッシュを共有するので、準備を始める前に通常描画へ戻す。
            not List.exists(g -> Set.memberOf(Scene3d.staticGroupFieldsOf(g)#name, b#names), scene#groups)
        }) |> Option.filter(b -> {
            let cellsReady = List.filterMap(ready(scene),b#groups);
            Ref.put(cellsReady,b#touched);
            List.length(cellsReady) == List.length(b#groups)
        }) {
            case Some(b) =>
                let s = b#span;
                let tail = List.drop(s#start,items);
                let rest = if (same(tail,s#source)) b#rest else selectSlots(tail, s#count, s#more, false, Nil);
                let loose = List.append(List.take(s#start,items),rest);
                // WhyNot: GL と WebGPU は既存のグループを通常の不透明な面より先に描く。同じ深度での順序を逆転させない。
                let groups = List.append(scene#groups, b#groups);
                { scene = { instances = loose, groups = groups | scene } | cmd }
            case _ => cmd
        }
    }

    // WhyNot: off-camera casters can shadow visible geometry. Filter only
    // after shadow planning and encoding, retaining all cached shadow rows.
    pub def visible(cache: Cache, scene: Scene3d.Scene3dCmd, carried: List[a]): List[a] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (List.isEmpty(carried)) carried else
        let batches = Ref.get(cache)#batches;
        if (List.isEmpty(batches)) carried else
        let n = List.length(scene#groups);
        match List.find(b -> {
            let offset = n - List.length(b#boxes);
            offset >= 0 and same(b#groups, List.drop(offset, scene#groups))
        }, batches) {
            case None => carried
            case Some(b) =>
                let f = Scene3d.frustumOf(scene);
                let id = Mat4.identity();
                let offset = n - List.length(b#boxes);
                let cells = List.drop(offset, carried);
                let lit = visibleCells(b#boxes, cells, box -> Frustum.intersectsBox(f,box#min,box#max,id));
                if (offset == 0) lit else List.append(List.take(offset, carried), lit)
        }
    }

    def visibleCells(boxes: List[Mesh3d.Bounds], carried: List[a], inside: Mesh3d.Bounds -> Bool): List[a] =
        match (boxes, carried) {
            case (box :: bs, c :: cs) =>
                let rest = visibleCells(bs, cs, inside);
                if (inside(box)) c :: rest else rest
            case _ => carried
        }
}
