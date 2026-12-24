pub mod Plugin.AimPick {
    use fge::{CollisionShape3d, Num, Ray3d, Vec3}

    /// 届く距離（m）。horizontal = 高さを無視して測った距離の上限・straight = まっすぐ測った距離の上限。両方を満たす物だけが届く。
    // WhyNot: まっすぐの距離だけで決めない。目の高さから見ると足元の物ほど遠く、正面の物と同じ値では届かない
    pub type alias Reach = { horizontal = Float64, straight = Float64 }
    /// 選べる物。box は視線をさえぎる体も兼ねる（自分の box では自分は隠れない）。id は列の中で 1 つだけにする。
    pub type alias Target[a] = { id = a, box = CollisionShape3d.Box3d, reach = Reach }
    /// coneDeg = 線が外れた時に拾う角度・stickyDeg = 直前の対象の角度から引く値・stickySeconds = 引く値が 0 になるまでの秒。
    pub type alias Settings = { coneDeg = Float64, stickyDeg = Float64, stickySeconds = Float64 }
    /// target = 今の対象・recent = 最後に選ばれた物と、線が当たってからの秒。
    pub type alias Focus[a] = { target = Option[a], recent = Option[(a, Float64)] }

    pub def settings(): Settings = { coneDeg = 5.0, stickyDeg = 2.0, stickySeconds = 0.4 }
    /// まっすぐ測って meters まで届く。
    pub def within(meters: Float64): Reach = { horizontal = meters, straight = meters }
    pub def noFocus(): Focus[a] = { target = None, recent = None }

    /// 1 コマ進める。ray = 見ている線（`Camera3d.forwardRay`・`Camera3d.screenPointToRay`）・blockers = 選べないが視線をさえぎる箱。
    pub def step(s: Settings, dt: Float64, ray: Ray3d.Ray3d, blockers: List[CollisionShape3d.Box3d], targets: List[Target[a]], focus: Focus[a]): Focus[a] with Eq[a] =
        match byRay(ray, blockers, targets) {
            case Some(id) => { target = Some(id), recent = Some((id, 0.0)) }
            case None     =>
                let aged = focus#recent |> Option.map(p -> (fst(p), snd(p) + dt));
                match byCone(s, focus, ray, blockers, targets) {
                    case None     => { target = None, recent = aged }
                    case Some(id) => { target = Some(id), recent = if (Option.map(fst, aged) == Some(id)) aged else Some((id, 0.0)) }
                }
        }

    /// 直前の対象を考えずに 1 つ選ぶ。線が当たる物が先で、外れた時だけ coneDeg 以内で線にいちばん近い物。
    pub def pick(s: Settings, ray: Ray3d.Ray3d, blockers: List[CollisionShape3d.Box3d], targets: List[Target[a]]): Option[a] with Eq[a] =
        (step(s, 0.0, ray, blockers, targets, noFocus()))#target

    /// 線が最初に当たる物。手前がさえぎる箱か、届かない物なら None。
    pub def byRay(ray: Ray3d.Ray3d, blockers: List[CollisionShape3d.Box3d], targets: List[Target[a]]): Option[a] with Eq[a] =
        targets
            |> List.filterMap(t -> Ray3d.hitBox(ray, t#reach#straight, t#box) |> Option.map(h -> (t, h)))
            |> List.filter(p -> { let (t, h) = p; canReach(ray, t, h#point) and isVisible(ray, blockers, targets, t, h#point) })
            |> smallestBy(p -> snd(p)#distance)
            |> Option.map(p -> fst(p)#id)

    /// coneDeg 以内で、線にいちばん近い物。線が当たっているかは見ない。
    pub def byCone(s: Settings, focus: Focus[a], ray: Ray3d.Ray3d, blockers: List[CollisionShape3d.Box3d], targets: List[Target[a]]): Option[a] with Eq[a] =
        targets
            |> List.filterMap(t -> angleOf(s#coneDeg, ray, blockers, targets, t) |> Option.map(deg -> (t#id, deg - stickyOf(s, focus, t#id))))
            |> smallestBy(snd)
            |> Option.map(fst)

    /// 線から物までの角度（度）。maxDeg より外・届かない・隠れている時は None。長押しの間だけ広い角度で対象を保つ時に使う。
    // WhyNot: 箱の真ん中だけで測らない。大きい物は、端を見ている時に真ん中が遠い
    pub def angleOf(maxDeg: Float64, ray: Ray3d.Ray3d, blockers: List[CollisionShape3d.Box3d], targets: List[Target[a]], t: Target[a]): Option[Float64] with Eq[a] =
        (nearestOnBox(ray, t#box) :: t#box#center :: Nil) |> List.findMap(p -> {
            let deg = degreesTo(ray, p);
            if (deg <= maxDeg and canReach(ray, t, p) and isVisible(ray, blockers, targets, t, p)) Some(deg) else None
        })

    def stickyOf(s: Settings, focus: Focus[a], id: a): Float64 with Eq[a] = match focus#recent {
        case Some((prev, since)) if prev == id and since < s#stickySeconds => s#stickyDeg * (1.0 - since / s#stickySeconds)
        case _ => 0.0
    }

    def canReach(ray: Ray3d.Ray3d, t: Target[a], p: Vec3.Vec3): Bool =
        let d = Vec3.sub(p, Ray3d.origin(ray));
        Num.sqrt(d#x * d#x + d#z * d#z) <= t#reach#horizontal and Vec3.length(d) <= t#reach#straight

    /// 視線の始まりから p までの間に、t のほかの箱が無いか。
    def isVisible(ray: Ray3d.Ray3d, blockers: List[CollisionShape3d.Box3d], targets: List[Target[a]], t: Target[a], p: Vec3.Vec3): Bool with Eq[a] =
        let d = Vec3.sub(p, Ray3d.origin(ray));
        let sight = Ray3d.ray3d(Ray3d.origin(ray), d);
        let far = Float64.max(0.0, Vec3.length(d) - contactGap());
        let isOpen = box -> Option.isEmpty(Ray3d.hitBox(sight, far, box));
        List.forAll(isOpen, blockers) and (targets |> List.forAll(o -> o#id == t#id or isOpen(o#box)))
    // WhyNot: 0 にしない。棚に載った物や壁に付いた物が、触れている面に隠れたことになる
    def contactGap(): Float64 = 0.03

    def degreesTo(ray: Ray3d.Ray3d, p: Vec3.Vec3): Float64 =
        let d = Vec3.sub(p, Ray3d.origin(ray));
        Num.atan2(Vec3.length(Vec3.cross(Ray3d.direction(ray), d)), Vec3.dot(Ray3d.direction(ray), d)) * 180.0 / Num.pi()

    /// 箱の中で線にいちばん近い点。線の上の点と箱の上の点を交互に寄せる。
    def nearestOnBox(ray: Ray3d.Ray3d, box: CollisionShape3d.Box3d): Vec3.Vec3 =
        List.range(0, 6) |> List.foldLeft((p, _) -> {
            let along = Float64.max(0.0, Vec3.dot(Vec3.sub(p, Ray3d.origin(ray)), Ray3d.direction(ray)));
            CollisionShape3d.closestPoint(box, Ray3d.pointAt(ray, along))
        }, box#center)

    def smallestBy(f: a -> Float64, xs: List[a]): Option[a] =
        xs |> List.foldLeft((best, x) -> match best {
            case Some((_, d)) if d <= f(x) => best
            case _ => Some((x, f(x)))
        }, None) |> Option.map(fst)
}
