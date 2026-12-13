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
    type alias Batch = { span = Span, rest = Items, groups = List[Scene3d.StaticGroup], names = Set[String], boxes = List[Mesh3d.Bounds], touched = Ref[List[Vector[Array[Int64, Static]]],Static], used = Int64 }
    type alias State = { last = Int64, previous = Items, candidate = Option[Span], batches = List[Batch], serial = Int64 }
    pub type alias Cache = Ref[State, Static]

    pub def fresh(): Cache \ IO =
        let enabled = Object.toOption(System.getenv("FLIX_GE_NO_AUTO_STATIC")) != Some("1");
        Ref.fresh(Static, { last = -1i64, previous = Nil, candidate = None, batches = Nil, serial = if (enabled) 0i64 else -1i64 })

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

    def findBatch(batches: List[Batch], items: Items): Option[Batch] \ IO = match batches {
        case Nil => None
        case b :: rest =>
            let s = b#span;
            if (fits(s, items)) Some(b)
            else {
                // WhyNot: scanning the entire list for each old background makes a miss expensive.
                let start = Int32.max(0, s#start - 8);
                match shifted(s, List.drop(start, items), start, s#start + 8) {
                    case Some(span) => Some({ span = span | b })
                    case None => findBatch(rest, items)
                }
            }
    }

    // WhyNot: Sampling every 64th item misses a fence interleaved with moving actors.
    // Store (dynamic count, static count) only when a static run ends.
    def scan(a: Items, b: Items, skip: Int32, n: Int32, total: Int32, acc: Runs): Runs \ IO = match (a, b) {
        case (x :: xs, y :: ys) =>
            if (unchanged(x, y) and eligible(x)) scan(xs, ys, skip, n + 1, total + 1, acc)
            else if (n == 0) scan(xs, ys, skip + 1, 0, total, acc)
            else scan(xs, ys, 1, 0, total, (skip, n) :: acc)
        case _ =>
            if (total < 64) Nil
            else List.reverse(if (n == 0) acc else (skip, n) :: acc)
    }

    def candidate(items: Items, previous: Items): Option[Span] \ IO =
        match scan(items, previous, 0, 0, 0, Nil) {
            case Nil => None
            case (start, count) :: more => Some({ start = start, count = count, source = List.drop(start, items), more = more })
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

    def makeBatch(s: Span, serial: Int64, gen: Int64): Batch \ IO =
        let located = selectSlots(s#source, s#count, s#more, true, Nil) |> List.filterMap(i -> Scene3d.worldBoundsOf(i) |> Option.map(b -> (i,b)));
        let parts = cells(located,2);
        let groups = parts |> List.mapWithIndex((n,p) ->
            Scene3d.staticGroup("fge.auto.${serial}.${n}", List.mapWithIndex((i,x) -> (Int32.toString(i),x),fst(p))));
        let names = groups |> List.map(g -> Scene3d.staticGroupFieldsOf(g)#name) |> List.toSet;
        { span = s, rest = selectSlots(s#source, s#count, s#more, false, Nil), groups = groups, names = names, boxes = List.map(snd,parts), touched = Ref.fresh(Static,Nil), used = gen }

    // A depth pass in the same frame is not additional evidence of stability.
    def observe(cache: Cache, gen: Int64, items: Items): Option[Batch] \ IO =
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
                Ref.put({ batches = kept, previous = Nil, candidate = None, last = gen | st }, cache);
                Some(b)
            case None if gen == st#last => None
            case None =>
                match Option.filter(s -> gen == st#last + 1i64 and fits(s,items), st#candidate) {
                    case Some(s) =>
                        let b = makeBatch(s,st#serial,gen);
                        Ref.put({ last = gen, previous = Nil, candidate = None, batches = b :: List.take(3,recent), serial = st#serial + 1i64 },cache);
                        Some(b)
                    case _ =>
                        let found = if (gen == st#last + 1i64) candidate(items, st#previous) else None;
                        Ref.put({ last = gen, previous = items, candidate = found, batches = recent | st },cache);
                        None
                }
        }

    pub def prepare(cache: Cache, gen: Int64, ready: (Scene3d.Scene3dCmd,Scene3d.StaticGroup) -> Option[Vector[Array[Int64, Static]]] \ IO,
                    cmd: Scene3d.RenderCmd): Scene3d.RenderCmd \ IO =
        let scene = cmd#scene;
        let items = scene#instances;
        let st = Ref.get(cache);
        if (List.isEmpty(List.drop(63,items)) or st#serial < 0i64) {
            if (gen - st#last > 128i64 and (not List.isEmpty(st#previous) or not List.isEmpty(st#batches)))
                Ref.put({ previous = Nil, batches = Nil, candidate = None | st },cache) else ();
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

    // WhyNot: off-camera casters can shadow visible geometry. Filter only
    // after shadow planning and encoding, retaining all cached shadow rows.
    pub def visible(cache: Cache, scene: Scene3d.Scene3dCmd, carried: List[a]): List[a] \ IO =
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

    def visibleCells(boxes: List[Mesh3d.Bounds], carried: List[a], inside: Mesh3d.Bounds -> Bool): List[a] =
        match (boxes, carried) {
            case (box :: bs, c :: cs) =>
                let rest = visibleCells(bs, cs, inside);
                if (inside(box)) c :: rest else rest
            case _ => carried
        }
}
