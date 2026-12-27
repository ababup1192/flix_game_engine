// App.Internal.FreeCamera3d — 止めた画面の自由カメラのうち、3D（回り込み・pan・dolly）と、入り切り・操作の割り当て・
// 描く木の中のカメラの差し替えの判断。Halt と Paint はここを呼ぶだけで、判断はここの純粋な関数に置く。
// ゲームからは呼ばない（App の中身）。
pub mod App.Internal.FreeCamera3d {

    /// 描く木の中の場面 1 つ（置き場所と中身）。
    pub type alias Scene = (Vec2.Vec2, Scene3d.Scene3dCmd)

    /// 1 コマの操作。orbit・pan は design の px の移動量（画面の下・右が正）・scroll はホイールの刻み（正 = 寄る）。
    pub type alias Gesture = { orbit = Vec2.Vec2, pan = Vec2.Vec2, scroll = Float64 }

    /// 回り込みの中心とその距離（pivotOf の答え）。
    pub type alias Pivot = { pivot = Vec3.Vec3, dist = Float64 }


    /// 回り込みの pitch の上下限（真上・真下の特異点を避ける）。
    def pitchLimit(): Float64 = 89.0 * Num.pi() / 180.0

    /// pivot までの距離の範囲。下限が上限より優先される。
    def clampDist(c: Camera3d.Camera3d, d: Float64): Float64 =
        Float64.max(c#near * 2.0, Float64.min(c#far / 2.0, d))

    // ── 回り込みの状態 ──

    /// 状態から作るカメラ。向きは状態の yaw・pitch、それ以外（fovY・near・far・lensShift・roll）は base のまま。
    pub def cameraOf(s: Annotate.OrbitState): Camera3d.Camera3d =
        let c = { yaw = s#yaw, pitch = s#pitch | s#base };
        { eye = Vec3.sub(s#pivot, Vec3.mul(Camera3d.forward(c), s#dist)) | c }

    // WhyNot: yaw・pitch を pivot - eye から atan2 で計算し直さない — 真上で不安定になり、入った直後に姿勢が動く。base から写す。
    /// base のカメラから入った状態。入った瞬間の見え方は base と同じ（pitch も収めない）。
    pub def orbitOf(base: Camera3d.Camera3d, p: Pivot): Annotate.OrbitState =
        { pivot = p#pivot, yaw = base#yaw, pitch = base#pitch, dist = p#dist, base = base }

    /// 場面の画面の真ん中のレイが当たった所（置いた物・groups・multiMeshes）の、forward の軸の上の点。
    /// 当たらなければ y = 0 の地面（目より下を向く時だけ）・それも無ければ 10 m 先。距離は先に [near×2, far/2] へ収めてから点を置く（eye が動かない）。
    pub def pivotOf(sc: Scene3d.Scene3dCmd): Pivot =
        let c = sc#camera;
        let fwd = Camera3d.forward(c);
        let ray = Camera3d.screenPointToRay(c, sc#size, Vec2.div(sc#size, 2.0));
        let depthOf = (p: Vec3.Vec3) -> Vec3.dot(Vec3.sub(p, c#eye), fwd);
        let hit = Ray3d.nearestInstance(ray, c#far, Scene3d.instancesOf(sc)) |> Option.map(match (_, h) -> depthOf(h#point));
        let dir = Ray3d.direction(ray);
        let ground = if (c#eye#y > 0.0 and dir#y < 0.0) Some(depthOf(Ray3d.pointAt(ray, 0.0 - c#eye#y / dir#y))) else None;
        let raw = match hit {
            case Some(d) => d
            case None => match ground {
                case Some(d) => d
                case None => 10.0 * sc#unitsPerMeter
            }
        };
        let d = clampDist(c, raw);
        { pivot = Vec3.add(c#eye, Vec3.mul(fwd, d)), dist = d }

    /// 1 コマぶん動かす。orbit → pan → dolly の順。height = 場面の高さ（design の px）。
    /// orbit は yaw += 2π·dx/height・pitch += 2π·dy/height（つかんだ物が付いてくる向き）。pitch は動かした時だけ ±89° へ収める。
    /// pan は dist の面の 1 px ぶん（2·dist·tan(fovY/2)/height）を、つかんだ物が付いてくる向き（カメラは逆）へ。
    /// dolly は dist × 1.25^(−scroll)（scroll 正 = 寄る。2D と同じ向き）を [near×2, far/2] へ収める。
    pub def orbitStep(s: Annotate.OrbitState, g: Gesture, height: Float64): Annotate.OrbitState =
        if (not (height > 0.0)) s
        else {
            let k = 2.0 * Num.pi() / height;
            let moved = g#orbit#x != 0.0 or g#orbit#y != 0.0;
            let turned = { yaw = s#yaw + k * g#orbit#x,
                           pitch = if (moved) Float64.max(0.0 - pitchLimit(), Float64.min(pitchLimit(), s#pitch + k * g#orbit#y)) else s#pitch | s };
            let c = cameraOf(turned);
            let perPx = 2.0 * turned#dist * Num.sin(c#fovY / 2.0) / Num.cos(c#fovY / 2.0) / height;
            let delta = Vec3.mul(Vec3.add(Vec3.mul(Camera3d.right(c), 0.0 - g#pan#x), Vec3.mul(Camera3d.up(c), g#pan#y)), perPx);
            let dist = if (g#scroll == 0.0) turned#dist else clampDist(turned#base, turned#dist * Float64.pow({ base = 1.25 }, 0.0 - g#scroll));
            { pivot = Vec3.add(turned#pivot, delta), dist = dist | turned }
        }

    // ── 操作の割り当て ──

    /// 入力を操作へ割り当てる。左 = orbit（2D では pan として読む）・Alt＋左 = orbit・Shift＋左・Space＋左・中・右 = pan。ホイール = scroll。
    pub def gesture(input: { left = Bool, middle = Bool, right = Bool, alt = Bool, shift = Bool, space = Bool, drag = Vec2.Vec2, scroll = Float64 }): Gesture =
        let panning = input#middle or input#right or (input#left and (input#shift or input#space) and not input#alt);
        let orbiting = input#left and not panning;
        { orbit = if (orbiting) input#drag else Vec2.zero(),
          pan = if (panning) input#drag else Vec2.zero(),
          scroll = input#scroll }

    /// 自由カメラを 1 コマ進める。Flat は 2D の Annotate.freeCameraStep（orbit も pan として読む）・Orbit は orbitStep。
    pub def step(fc: Annotate.FreeCamera, g: Gesture, view: { cursorFromCenter = Vec2.Vec2, height = Float64 }): Annotate.FreeCamera =
        match fc {
            case Annotate.FreeCamera.Flat(f) =>
                Annotate.FreeCamera.Flat(Annotate.freeCameraStep({ drag = Vec2.add(g#orbit, g#pan), scroll = g#scroll, cursorFromCenter = view#cursorFromCenter }, f))
            case Annotate.FreeCamera.Orbit(s) => Annotate.FreeCamera.Orbit(orbitStep(s, g, view#height))
        }

    // ── 主役と木 ──

    def scenesOfItem(at: Vec2.Vec2, item: Render.Item): List[Scene] = match item {
        case Render.Item.Scene3d(cmd) => (at, cmd) :: Nil
        case Render.Item.Clipped(c)   => scenesOfItem(at, c#inner)
        case Render.Item.Sprite(_) => Nil
        case Render.Item.Text(_) => Nil
        case Render.Item.Styled(_) => Nil
        case Render.Item.Box(_) => Nil
        case Render.Item.Poly(_) => Nil
        case Render.Item.Shader(_) => Nil
        case Render.Item.MultiMesh2d(_) => Nil
    }

    /// 描く木の中の場面を並びの順に（Pass の items → items。Clipped の中まで）。PostStack は world を Pass 側へ入れるので Pass を先に見る。
    pub def scenesOf(plan: Render.PassPlan, items: List[Render.PlacedItem]): List[Scene] =
        let inPasses = List.flatMap(p -> List.flatMap(placed -> scenesOfItem(placed#at, placed#item), p#items), plan#passes);
        List.append(inPasses, List.flatMap(placed -> scenesOfItem(placed#at, placed#item), items))

    def area(sc: Scene3d.Scene3dCmd): Float64 = sc#size#x * sc#size#y

    /// 主役の場面: 面積が最大（同点は並びの前。PostStack の largestSceneIndex と同じ）で、design の面積の半分以上（ちょうど半分を含む）の物。
    pub def mainScene(design: Vec2.Vec2, scenes: List[Scene]): Option[Scene3d.Scene3dCmd] =
        let best = List.foldLeft((acc, s) -> match acc {
            case Some(b) if area(b) >= area(snd(s)) => acc
            case _ => Some(snd(s))
        }, None, scenes);
        match best {
            case Some(sc) if area(sc) * 2.0 >= design#x * design#y => Some(sc)
            case _ => None
        }

    def samePose(a: Camera3d.Camera3d, b: Camera3d.Camera3d): Bool =
        a#eye#x == b#eye#x and a#eye#y == b#eye#y and a#eye#z == b#eye#z and a#yaw == b#yaw and a#pitch == b#pitch and a#roll == b#roll

    def mapItem(f: Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd, item: Render.Item): Render.Item = match item {
        case Render.Item.Scene3d(cmd) => Render.Item.Scene3d(f(cmd))
        case Render.Item.Clipped(c)   => Render.Item.Clipped({ inner = mapItem(f, c#inner) | c })
        case Render.Item.Sprite(_) => item
        case Render.Item.Text(_) => item
        case Render.Item.Styled(_) => item
        case Render.Item.Box(_) => item
        case Render.Item.Poly(_) => item
        case Render.Item.Shader(_) => item
        case Render.Item.MultiMesh2d(_) => item
    }

    def mapPlaced(f: Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd, placed: Render.PlacedItem): Render.PlacedItem =
        { item = mapItem(f, placed#item) | placed }

    // WhyNot: カメラ全体（far・fovY・lensShift）を free へ替えない — depth の Pass の range はゲームの far から作られ、替えると AO・霧・DoF がずれる。
    /// 主役と同じ姿勢（eye・yaw・pitch・roll）の場面の、姿勢（eye・yaw・pitch）だけを free の物へ替える。ほかの場面・HUD は変えない。
    pub def swapSceneCamera(free: Camera3d.Camera3d, design: Vec2.Vec2, plan: Render.PassPlan,
                            items: List[Render.PlacedItem]): { plan = Render.PassPlan, items = List[Render.PlacedItem] } =
        match mainScene(design, scenesOf(plan, items)) {
            case None => { plan = plan, items = items }
            case Some(main) =>
                let swap = (cmd: Scene3d.Scene3dCmd) ->
                    if (samePose(cmd#camera, main#camera)) { camera = { eye = free#eye, yaw = free#yaw, pitch = free#pitch | cmd#camera } | cmd } else cmd;
                { plan = { passes = List.map(p -> { items = List.map(mapPlaced(swap), p#items) | p }, plan#passes) | plan },
                  items = List.map(mapPlaced(swap), items) }
        }

    // ── 入り切り ──

    /// 入る時の自由カメラ: 主役があれば Orbit（pivotOf の点で）・無ければ Flat(flat)。
    pub def enter(design: Vec2.Vec2, scenes: List[Scene], flat: { center = Vec2.Vec2, zoom = Float64 }): Annotate.FreeCamera =
        match mainScene(design, scenes) {
            case Some(sc) => Annotate.FreeCamera.Orbit(orbitOf(sc#camera, pivotOf(sc)))
            case None     => Annotate.FreeCamera.Flat(flat)
        }

    /// C で入り切り。cameraEntry（Shift+F8 で止めたコマ）なら、入っていない時に入る。入っている時の cameraEntry は何もしない。
    /// enter は入る時だけ評価する（レイの当たりは重い）。
    pub def toggle(current: Option[Annotate.FreeCamera], cPressed: Bool, cameraEntry: Bool, enter: Unit -> Annotate.FreeCamera \ ef): Option[Annotate.FreeCamera] \ ef =
        match current {
            case Some(_) => if (cPressed) None else current
            case None    => if (cPressed or cameraEntry) Some(enter()) else None
        }

    /// toggle の結果を状態へ入れる。入ったコマは矩形のドラッグを捨てる（捨てないと確定して注釈が書き出される）。
    pub def afterToggle(before: Option[Annotate.FreeCamera], after: Option[Annotate.FreeCamera], state: Annotate.State): Annotate.State =
        let entering = Option.isEmpty(before) and Option.nonEmpty(after);
        { freeCamera = after, dragStart = if (entering) None else state#dragStart | state }

    /// 2D のカメラの差し替えへ渡す物（Orbit の時は無し）。
    pub def flatOf(fc: Option[Annotate.FreeCamera]): Option[{ center = Vec2.Vec2, zoom = Float64 }] = match fc {
        case Some(Annotate.FreeCamera.Flat(f)) => Some(f)
        case _                                 => None
    }

    /// 3D の差し替えへ渡すカメラ（Flat の時は無し）。
    pub def poseOf(fc: Option[Annotate.FreeCamera]): Option[Camera3d.Camera3d] = match fc {
        case Some(Annotate.FreeCamera.Orbit(s)) => Some(cameraOf(s))
        case _                                  => None
    }
}
