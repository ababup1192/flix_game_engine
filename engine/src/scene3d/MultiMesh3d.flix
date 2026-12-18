// MultiMesh3d — 3D の場面（Scene3d）の部品。座標の約束は scene3d/Scene3d.flix の頭。

/// 同じ形を変換の並びで何体も置く物（閉じた型。Godot の MultiMesh・three.js の InstancedMesh・Unity の Graphics.RenderMeshInstanced に当たる）。
/// 場面の multiMeshes に載せると、GL と WebGPU の描き手は 1 体ずつの置いた物に開かずに並びを上げ、1 回の instanced draw で描く。
/// 群れ全体の境界で視錐台の外を間引く（1 体ずつは間引かない）。参照が同じ値を続けて渡すコマは、描き手が詰めた並びを持ち越す。
/// 向かない物（engine の docs/scene3d.md の「描く量」）: 1 体ずつ選ぶ・光らせる物・透けて重なる大きな板（不透明で描く）・骨で動く物（バインドポーズで描く）・
/// マップ全体に散らばった 1 つ（区画ごとに分ける）・動かない物（staticGroup）。
pub mod MultiMesh3d {
    import java.lang.Throwable

    // cpuMotion は描画時の診断用。公開する MultiMeshFields の形は保つ。
    type alias Fields[t] = { mesh = Mesh3d.Mesh3d, transforms = t, colors = Option[Vector[Float64]],
                             material = Option[Scene3d.Material3d], blendRequested = Bool, bounds = Option[Mesh3d.Bounds],
                             cpuMotion = Option[String],
                             simulation = Option[Simulation3d.Simulation3d[Simulation3d.Elements]], castShadows = Bool }
    type alias Block = { first = Int32, rows = Vector[Float64], bounds = Option[Mesh3d.Bounds] }

    /// 中身（描き手と engine_tools 専用。ゲームは build・withColors・withMaterial で作る）。
    /// mesh = 形・transforms = 1 体 12 個（行優先の 3×4 = 基底の行 3 つ、各行の 4 つ目が平行移動。Godot の MultiMesh の buffer と同じ並び）・
    /// colors = 1 体 3 個（sRGB の rgb。頂点の色に掛ける。None なら白）・material = 材質（半透明は withMaterial で落としてある）・
    /// blendRequested = withMaterial に半透明の材質を渡されたか（描き手が知らせる）・bounds = 群れ全体の world の境界（頂点の無い形と 0 体は None）・
    /// simulation = 体の変換を描き手が見た目の仕事（Simulation3d）から求める時の宣言（その時 transforms は空か、描き手が置き換えた物）・
    /// castShadows = 影の地図（太陽・スポット・点光源）に描くか（既定 真。withCastShadows）。
    pub type alias MultiMeshFields = { mesh = Mesh3d.Mesh3d, transforms = Vector[Float64], colors = Option[Vector[Float64]],
                                       material = Option[Scene3d.Material3d], blendRequested = Bool, bounds = Option[Mesh3d.Bounds],
                                       simulation = Option[Simulation3d.Simulation3d[Simulation3d.Elements]], castShadows = Bool }

    enum MultiMeshData { case MultiMeshData(Fields[Vector[Block]]) }

    pub type alias MultiMesh3d = MultiMeshData

    enum Slot with Eq, Order { case Particle(Int32), Frame(Int32) }

    /// 動きを表すスカラー式。F は定数、+ - * は演算子で書ける。入力は animated から受け取る。
    pub enum Signal with Eq, Order {
        case Input(Slot), F(Float64)
        case Add(Signal, Signal), Sub(Signal, Signal), Mul(Signal, Signal)
        case Sin(Signal), Cos(Signal), Abs(Signal), Fract(Signal)
        case Min(Signal, Signal), Max(Signal, Signal), Mix(Signal, Signal, Signal)
    }

    instance Add[Signal] { pub def add(a: Signal, b: Signal): Signal = Signal.Add(a,b) }
    instance Sub[Signal] { pub def sub(a: Signal, b: Signal): Signal = Signal.Sub(a,b) }
    instance Mul[Signal] { pub def mul(a: Signal, b: Signal): Signal = Signal.Mul(a,b) }

    /// 位置・回転（ラジアンで Z → X → Y）・拡縮の式。それぞれ (x,y,z)。
    pub type alias Motion = { position = (Signal, Signal, Signal), rotation = (Signal, Signal, Signal), scale = (Signal, Signal, Signal) }

    /// 初期値またはフレームから、式で使う値を選ぶ。登録は初期化時だけ。
    pub type alias Input[a: Type, r: Eff] = (a -> Float64) -> Signal \ r

    /// 毎フレーム、ゲームの状態を渡して現在の群れを得る。
    pub type alias Animation[f] = f -> MultiMesh3d

    /// 影を落とさない群れを作る。初期値とフレームの値を選び、動きの種類ごとに式を返す。種類が 1 つなら () を使う。
    /// 固定の式は初回だけ計算する。動く式は GPU を優先し、風・波の併用や入力が多い場合は同じ式を CPU で計算する。
    @DontInline
    pub def animated(rc: Region[r], setup: { mesh = Mesh3d.Mesh3d, count = Int32, seed = Int32 -> s,
            color = Int32 -> Color, material = Scene3d.Material3d },
            describe: (Input[s, Read[r] + Write[r]], Input[f, Read[r] + Write[r]]) -> (k -> Motion) \ Read[r] + Write[r]): (k -> Animation[f]) \ Read[r] + Write[r] =
        let particles = Ref.fresh(rc, Nil);
        let frames = Ref.fresh(rc, Nil);
        let motion = describe(
            read -> { let i = List.length(Ref.get(particles)); Ref.put(read :: Ref.get(particles), particles); Signal.Input(Slot.Particle(i)) },
            read -> { let i = List.length(Ref.get(frames)); Ref.put(read :: Ref.get(frames), frames); Signal.Input(Slot.Frame(i)) });
        let fixed = List.toVector(List.reverse(Ref.get(particles)));
        let changing = List.toVector(List.reverse(Ref.get(frames)));
        // WhyNot: 純粋な初期化やシェーダー生成がラムダにインライン化されると、全体を毎フレーム作り直す。
        let shared = Ref.get(Ref.fresh(rc, if (MultiMesh3d.Internal.Motion.fits(fixed, changing))
            Some(MultiMesh3d.Internal.Motion.prepare(setup, fixed, changing)) else None));
        mode -> region programs {
            let layout = Ref.get(Ref.fresh(programs, MultiMesh3d.Internal.Motion.layout(motion(mode), fixed, changing)));
            let prepared = Ref.get(Ref.fresh(programs, match shared {
                case Some(p) => p
                case None => MultiMesh3d.Internal.Motion.prepare(setup,layout#fixed,layout#changing)
            }));
            let expr = layout#expr;
            let readers = layout#changing;
            let MultiMeshData.MultiMeshData(r) = prepared#base;
            if (Vector.isEmpty(readers)) {
                let still = Ref.get(Ref.fresh(programs, MultiMesh3d.Internal.Motion.evaluate(prepared, expr, _ -> 0.0)));
                _ -> still
            } else if (Option.nonEmpty(prepared#reason)) {
                frame -> region inputs {
                    let values = Ref.get(Ref.fresh(inputs, Vector.map(read -> read(frame), readers)));
                    let MultiMeshData.MultiMeshData(cpu) = MultiMesh3d.Internal.Motion.evaluate(prepared, expr, i -> Vector.get(i,values));
                    MultiMeshData.MultiMeshData({cpuMotion = prepared#reason | cpu})
                }
            } else {
                let program = Ref.get(Ref.fresh(programs, MultiMesh3d.Internal.Motion.compile(expr)));
                frame -> {
                    let values = MultiMesh3d.Internal.Motion.uniforms(readers, frame, program);
                    let material = Option.map(m -> Scene3d.Internal.Wind.withMotion(values,m), r#material);
                    // WhyNot: seed の行列は描画位置ではないので、ここで視錐台の外と判定しない。
                    MultiMeshData.MultiMeshData({material=material, bounds=None | r})
                }
            }
        }

    /// mesh を n 体、i 体目を worldOf(i) の行列で置く（行列の下の行は読まない）。群れ全体の境界もここで出す。
    pub def build(mesh: Mesh3d.Mesh3d, n: Int32, worldOf: Int32 -> Mat4.Mat4): MultiMesh3d =
        let count = Int32.max(0, n);
        let blocks = buildBlocks(mesh, count, worldOf);
        MultiMeshData.MultiMeshData({ mesh = mesh, transforms = blocks, colors = None, material = None, blendRequested = false, cpuMotion = None, bounds = combinedBounds(blocks), simulation = None, castShadows = true })

    /// 独立した群れを組み、渡した順にまとめる。各関数を 1 回ずつ呼び、並列に組める。
    /// 例: collect(List#{() -> birds(t), () -> fish(t), () -> boats(t)}) を場面の multiMeshes に渡す。
    pub def collect(groups: List[Unit -> List[MultiMesh3d]]): List[MultiMesh3d] =
        match groups {
            case _ :: _ :: _ :: _ if MultiMesh3d.Internal.Parallel.enabled() =>
                let builders = List.toVector(groups);
                mapOrdered(true, Vector.length(builders), i -> Vector.get(i, builders)())
                    |> Vector.toList |> List.flatten
            case _ => List.flatMap(f -> f(), groups)
        }

    /// 複数の部品で個体の姿勢を共有する。poseOf は個体ごとに 1 回だけ評価する。
    /// part(mesh, (i, pose) -> world) は build と同じ群れを返し、部品別に材質や影を選べる。
    /// 例: buildParts(n, worldAt, part -> List#{part(body, (_, m) -> m), part(rotor, (_, m) -> Mat4.mul(m, spin))})
    pub def buildParts(count: Int32, poseOf: Int32 -> a,
                       assemble: ((Mesh3d.Mesh3d, (Int32, a) -> Mat4.Mat4) -> MultiMesh3d) -> List[MultiMesh3d]): List[MultiMesh3d] =
        let n = Int32.max(0, count);
        let poses = mapOrdered(n >= 8192 and MultiMesh3d.Internal.Parallel.enabled(), n, poseOf);
        assemble((mesh, worldOf) -> build(mesh, n, i -> worldOf(i, Vector.get(i, poses))))

    /// 全体の行列だけを更新する。色・材質・影の設定は元の群れから引き継ぐ。
    pub def withTransforms(worldOf: Int32 -> Mat4.Mat4, mm: MultiMesh3d): MultiMesh3d =
        withTransformsIn({ start = 0, end = countOf(mm) }, worldOf, mm)

    /// [start, end) に入る体だけ worldOf に元の添字を渡す。範囲外は無視する。
    /// 範囲と重なるブロックだけ行列と境界を作り直す。元の群れは変えない。
    pub def withTransformsIn(range: { start = Int32, end = Int32 }, worldOf: Int32 -> Mat4.Mat4, mm: MultiMesh3d): MultiMesh3d =
        let n = countOf(mm);
        let start = Int32.max(0, range#start);
        let end = Int32.min(n, range#end);
        if (start >= end) mm else {
            let MultiMeshData.MultiMeshData(r) = mm;
            match Option.flatMap(m -> Scene3d.Internal.Wind.motionOf(Scene3d.materialFieldsOf(m)), r#material) {
                case Some(frame) =>
                    bakeMotion(mm, frame, Some("初期化後に行列を上書き"), Some({start=start, end=end, worldOf=worldOf}))
                case None =>
                    let blocks = if (start == 0 and end == n) buildBlocks(r#mesh, n, worldOf)
                        else Vector.map(b -> {
                            let count = Vector.length(b#rows) / 12;
                            let lo = Int32.max(0, start - b#first);
                            let hi = Int32.min(count, end - b#first);
                            if (lo >= hi) b
                            else buildBlock(r#mesh, b#first, count, worldOf, if (lo == 0 and hi == count) None else Some((b#rows, lo, hi)))
                        }, r#transforms);
                    MultiMeshData.MultiMeshData({ transforms = blocks, bounds = combinedBounds(blocks) | r })
            }
        }

    // WhyNot: 以前の境界に足すだけでは端の体が内側へ移動しても境界が縮まらない。
    def buildBlocks(mesh: Mesh3d.Mesh3d, count: Int32, worldOf: Int32 -> Mat4.Mat4): Vector[Block] =
        // 小さい形や大量の粒を細かく分けると、判定と転送の費用が節約分を超える。
        let triangles = Mesh3d.triangleCount(mesh);
        let size = if (count > 4096 or triangles < 512) 256
                   else if (triangles >= 2048) 8 else 32;
        let n = (count + size - 1) / size;
        let blockAt = i -> buildBlock(mesh, i * size, Int32.min(size, count - i * size), worldOf, None);
        mapOrdered(count >= 8192 and MultiMesh3d.Internal.Parallel.enabled(), n, blockAt)

    // 姿勢を全部そろえてから各部品へ進むので、同じ群れを二重に並列化しない。
    def mapOrdered(parallel: Bool, n: Int32, at: Int32 -> a): Vector[a] =
        // WhyNot: 小さい群れまで分割すると並列化の費用が勝つ。大きい群れでも区間を増やすほど合計 CPU 時間が増える。
        if (not parallel) Vector.range(0, n) |> Vector.map(at)
        else {
            // WhyNot: par の途中で例外が外へ出ると呼び手が結果を待ち続ける。純粋な計算で起きた例外だけを合流後に投げ直す。
            let part = (start, end) -> try { Ok(Vector.range(start, end) |> Vector.map(at)) } catch {
                case e: Throwable => Err(e)
            };
            let unwrap = result -> match result {
                case Ok(blocks) => blocks
                case Err(e) => unsafe IO { throw e }
            };
            // WhyNot: Flix 0.80 の par は末尾の式をほかの結果を待った後で評価するため、そこに大きな区間を置くと直列になる。
            // 余りが 2 個なら両端へ 1 個ずつ配る。5 群なら 2・1・2。
            let k = n / 3 + (if (Int32.modulo(n, 3) == 2) 1 else 0);
            let j = n - k;
            par (xs <- part(0, k); ys <- part(k, j); zs <- part(j, n); _ <- ())
            yield Vector.append(Vector.append(unwrap(xs), unwrap(ys)), unwrap(zs))
        }

    def buildBlock(mesh: Mesh3d.Mesh3d, first: Int32, count: Int32, worldOf: Int32 -> Mat4.Mat4, patch: Option[(Vector[Float64], Int32, Int32)]): Block =
        region rc {
            let (a, start, end) = match patch {
                case None => (Array.repeat(rc, count * 12, 0.0), 0, count)
                case Some((rows, lo, hi)) => (Vector.toArray(rc, rows), lo, hi)
            };
            putFrom(a, worldOf, first, start, end);
            let acc = Array#{ Float64.maxValue(), Float64.maxValue(), Float64.maxValue(), Float64.minValue(), Float64.minValue(), Float64.minValue() } @ rc;
            let bounds = boundsOf(mesh, a, acc, count);
            // WhyNot: ここで再度コピーしない。どちらの分岐もこの region 専用の新しい配列で、以降は書かない。
            { first = first, rows = unchecked_cast(a as Vector[Float64]), bounds = bounds }
        }

    // WhyNot: 元の群れの箱を広げるだけでは、端にあった体が内側へ動いても箱が縮まない。
    def combinedBounds(blocks: Vector[Block]): Option[Mesh3d.Bounds] =
        Vector.foldLeft((acc, block) -> match (acc, block#bounds) {
            case (None, b) => b
            case (a, None) => a
            case (Some(a), Some(b)) =>
                let lo = a#min; let hi = a#max;
                let l = b#min; let h = b#max;
                Some({ min = Vec3.v3(Float64.min(lo#x, l#x), Float64.min(lo#y, l#y), Float64.min(lo#z, l#z)),
                       max = Vec3.v3(Float64.max(hi#x, h#x), Float64.max(hi#y, h#y), Float64.max(hi#z, h#z)) })
        }, None, blocks)

    // WhyNot: worldOf を putOne に渡すと、特殊化したループでも体ごとにクロージャを作る。
    def putFrom(a: Array[Float64, r], worldOf: Int32 -> Mat4.Mat4, first: Int32, i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) () else { putOne(a, worldOf(first + i), i); putFrom(a, worldOf, first, i + 1, n) }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る putFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    @DontInline
    def putOne(a: Array[Float64, r], world: Mat4.Mat4, i: Int32): Unit \ Read[r] + Write[r] =
        let m = Mat4.asRows(world);
        let o = i * 12;
        Array.put(Vector.get(0, m), o + 0, a);
        Array.put(Vector.get(1, m), o + 1, a);
        Array.put(Vector.get(2, m), o + 2, a);
        Array.put(Vector.get(3, m), o + 3, a);
        Array.put(Vector.get(4, m), o + 4, a);
        Array.put(Vector.get(5, m), o + 5, a);
        Array.put(Vector.get(6, m), o + 6, a);
        Array.put(Vector.get(7, m), o + 7, a);
        Array.put(Vector.get(8, m), o + 8, a);
        Array.put(Vector.get(9, m), o + 9, a);
        Array.put(Vector.get(10, m), o + 10, a);
        Array.put(Vector.get(11, m), o + 11, a);
        ()

    /// 箱の中心と、中心から角までの距離。
    def centerAndRadiusOf(b: Mesh3d.Bounds): (Vec3.Vec3, Float64) =
        let c = Vec3.mul(Vec3.add(b#min, b#max), 0.5);
        let h = Vec3.mul(Vec3.sub(b#max, b#min), 0.5);
        (c, Num.sqrt(h#x * h#x + h#y * h#y + h#z * h#z))

    // 群れ全体の境界 = 各体の (形の境界の真ん中を写した点) ± (形の境界の対角の半分 × 3×3 の Frobenius の長さ) の最小と最大。
    // WhyNot: 各体の 8 つの角を写さない — 体ごとに 8 回の写しになり、作る代金が詰める代金を超える。球で囲めば外れる側（大きめ）に倒れるだけで、絵は変わらない。
    def boundsOf(mesh: Mesh3d.Mesh3d, a: Array[Float64, r], acc: Array[Float64, r], n: Int32): Option[Mesh3d.Bounds] \ Read[r] + Write[r] =
        if (n == 0 or Mesh3d.vertexCount(mesh) == 0) None
        else {
            let (c, radius) = centerAndRadiusOf(Mesh3d.bounds(mesh));
            // WhyNot: 中心はブロック内で共通。体ごとに 3 行ぶんのレコード参照を繰り返さない。
            growFrom(acc, a, c#x, c#y, c#z, radius, 0, n);
            let at = (k: Int32) -> Array.get(k, acc);
            Some({ min = Vec3.v3(at(0), at(1), at(2)), max = Vec3.v3(at(3), at(4), at(5)) })
        }

    def growFrom(acc: Array[Float64, r], a: Array[Float64, r], cx: Float64, cy: Float64, cz: Float64, radius: Float64, i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) () else {
            growOne(acc, a, cx, cy, cz, radius, i);
            growFrom(acc, a, cx, cy, cz, radius, i + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — growFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    @DontInline
    def growOne(acc: Array[Float64, r], a: Array[Float64, r], cx: Float64, cy: Float64, cz: Float64, radius: Float64, i: Int32): Unit \ Read[r] + Write[r] =
        let o = i * 12;
        let m = (k: Int32) -> Array.get(o + k, a);
        let xx = m(0); let xy = m(1); let xz = m(2);
        let yx = m(4); let yy = m(5); let yz = m(6);
        let zx = m(8); let zy = m(9); let zz = m(10);
        let reach = radius * Num.sqrt(xx*xx + xy*xy + xz*xz + yx*yx + yy*yy + yz*yz + zx*zx + zy*zy + zz*zz);
        let x = xx * cx + xy * cy + xz * cz + m(3);
        let y = yx * cx + yy * cy + yz * cz + m(7);
        let z = zx * cx + zy * cy + zz * cz + m(11);
        let low = (k: Int32, v: Float64) -> Array.put(Float64.min(Array.get(k, acc), v - reach), k, acc);
        let high = (k: Int32, v: Float64) -> Array.put(Float64.max(Array.get(k, acc), v + reach), k, acc);
        low(0, x); low(1, y); low(2, z); high(3, x); high(4, y); high(5, z);
        ()

    /// i 体目の色を colorOf(i) にする（sRGB。頂点の色に掛ける。instances の withTint と同じ意味）。
    pub def withColors(colorOf: Int32 -> Color, mm: MultiMesh3d): MultiMesh3d =
        let MultiMeshData.MultiMeshData(r) = mm;
        let n = countOf(mm);
        let colors = region rc {
            let rgb = Array.repeat(rc, n * 3, 0.0);
            putColors(rgb, colorOf, 0, n);
            Array.toVector(rgb)
        };
        MultiMeshData.MultiMeshData({ colors = Some(colors) | r })

    // WhyNot: RGB ごとに色関数を呼ぶと同じ体の色を 3 回計算する。
    def putColors(rgb: Array[Float64, r], colorOf: Int32 -> Color, i: Int32, n: Int32): Unit \ Read[r] + Write[r] =
        if (i >= n) () else {
            let color = colorOf(i);
            Array.put(color#r, i * 3, rgb);
            Array.put(color#g, i * 3 + 1, rgb);
            Array.put(color#b, i * 3 + 2, rgb);
            putColors(rgb, colorOf, i + 1, n)
        }

    /// 材質を付ける。半透明の材質は不透明として描く（中の 1 体ずつを奥から手前に並べられないため）。描き手は初めて描くコマに 1 回知らせる。
    // WhyNot: 半透明を描き手の側で落とさない — 計画と CPU の描き手（toInstances）の 2 か所で落とすことになり、片方の直し忘れで絵が食い違う。
    pub def withMaterial(m: Scene3d.Material3d, mm: MultiMesh3d): MultiMesh3d =
        let MultiMeshData.MultiMeshData(r) = resolved(mm, Some("初期化後に材質を上書き"));
        let blend = Scene3d.materialFieldsOf(m)#blend;
        MultiMeshData.MultiMeshData({ material = Some(if (blend) Scene3d.withAlphaBlend(false, m) else m), blendRequested = blend | r })

    /// 群れが影の地図（太陽・スポット・点光源）に描かれるかを決める（既定 真）。偽の群れは色の pass・奥行きには今どおり描く。
    /// 影を落とさなくてよい遠い草のように、影の地図の draw と頂点を減らしたい群れに使う。引数の順は `Scene3d.withInstanceCastShadows` と同じ。
    // WhyNot: 体ごとの欄にしない — 群れ単位で足り、体ごとの欄は 1 体 12 float の並びを伸ばす。transforms・colors の参照は変えない（描き手の控えの鍵）。
    pub def withCastShadows(on: Bool, mm: MultiMesh3d): MultiMesh3d =
        let MultiMeshData.MultiMeshData(r) = if (on) resolved(mm, Some("影の投影を有効化")) else mm;
        MultiMeshData.MultiMeshData({ castShadows = on | r })

    // WhyNot: CPU の描き出しや、材質・行列を上書きする時に内部の seed を行列として見せない。
    def resolved(mm: MultiMesh3d, reason: Option[String]): MultiMesh3d =
        let MultiMeshData.MultiMeshData(r) = mm;
        match Option.flatMap(m -> Scene3d.Internal.Wind.motionOf(Scene3d.materialFieldsOf(m)), r#material) {
            case None => mm
            case Some(frame) => bakeMotion(mm, frame, reason, None)
        }

    // WhyNot: 上書きされる行列の評価と、全ブロックを連結する一時コピーを避ける。
    def bakeMotion(mm: MultiMesh3d, frame: MultiMesh3d.Internal.Motion.Frame, reason: Option[String],
                   patch: Option[{start=Int32, end=Int32, worldOf=Int32 -> Mat4.Mat4}]): MultiMesh3d =
        let MultiMeshData.MultiMeshData(r) = mm;
        let n = countOf(mm);
        let blocks = match patch {
            case Some(p) if p#start == 0 and p#end == n => buildBlocks(r#mesh, n, p#worldOf)
            case _ =>
                let blockAt = j -> {
                    let b = Vector.get(j, r#transforms);
                    let at = i -> match patch {
                        case Some(p) if i >= p#start and i < p#end => p#worldOf(i)
                        case _ => MultiMesh3d.Internal.Motion.matrixAt(frame, b#rows, 12 * (i - b#first))
                    };
                    buildBlock(r#mesh, b#first, Vector.length(b#rows) / 12, at, None)
                };
                mapOrdered(n >= 8192 and MultiMesh3d.Internal.Parallel.enabled(), Vector.length(r#transforms), blockAt)
        };
        MultiMeshData.MultiMeshData({transforms=blocks,bounds=combinedBounds(blocks),cpuMotion=reason,
            material=Option.map(Scene3d.withoutWorldPositionOffset,r#material) | r})

    /// 連続した行列を読む（CPU の描き出しと engine_tools 専用）。描画時は Backend.blocksOf を使う。
    pub def fieldsOf(mm: MultiMesh3d): MultiMeshFields =
        let MultiMeshData.MultiMeshData(r) = resolved(mm, None);
        let blocks = r#transforms;
        let rows = if (Vector.length(blocks) == 1) Vector.get(0, blocks)#rows
                   else Vector.flatten(Vector.map(b -> b#rows, blocks));
        { mesh = r#mesh, transforms = rows, colors = r#colors, material = r#material,
          blendRequested = r#blendRequested, bounds = r#bounds, simulation = r#simulation, castShadows = r#castShadows }

    /// 置く体の数。
    pub def countOf(mm: MultiMesh3d): Int32 =
        let MultiMeshData.MultiMeshData(r) = mm;
        if (Vector.isEmpty(r#transforms)) 0 else {
            let last = Vector.get(Vector.length(r#transforms) - 1, r#transforms);
            last#first + Vector.length(last#rows) / 12
        }

    /// i 体目の色（colors が無いか足りなければ白・描き手と engine_tools 専用）。
    pub def colorAt(colors: Option[Vector[Float64]], i: Int32): Color = match colors {
        case Some(c) if Vector.length(c) >= i * 3 + 3 => Color.rgb(Vector.get(i * 3, c), Vector.get(i * 3 + 1, c), Vector.get(i * 3 + 2, c))
        case _                                         => Color.rgb(1.0, 1.0, 1.0)
    }

    /// 体を原点に置いた 1 体（描き手と engine_tools 専用。材質のプログラム・絵の名前・先に用意する物を 1 体で決める時に使う）。
    pub def headOf(mm: MultiMesh3d): Scene3d.Instance3d =
        let MultiMeshData.MultiMeshData(r) = mm;
        applyMaterialAndShadows(r#material, r#castShadows, Scene3d.meshInstance(r#mesh, Mat4.identity()))

    // WhyNot: headOf と toInstances に同じ式を 2 つ書かない — toInstances は headOf を通らず、片方の直し忘れで CPU と GPU の描き手の絵が食い違う。
    def applyMaterialAndShadows(material: Option[Scene3d.Material3d], castShadows: Bool, placed: Scene3d.Instance3d): Scene3d.Instance3d =
        let shadowed = Scene3d.withInstanceCastShadows(castShadows, placed);
        match material {
            case Some(m) => Scene3d.withMaterial(m, shadowed)
            case None    => shadowed
        }

    /// 材質が読む絵の名前（体は同じ材質なので headOf の 1 体で数える・描き手と engine_tools 専用）。
    // WhyNot: toInstances で開いて数えない — 毎コマ数える道（ブラウザの使った絵の記録・撮りの鍵）で全部の体を作ることになる。
    pub def textureNamesOf(mm: MultiMesh3d): List[String] = Scene3d.Backend.textureNamesOf(headOf(mm))

    /// 1 体ずつの置いた物に作り直した並び（CPU の描き手と描き出しの鍵が使う。来た順）。全部の体を作るので、毎コマ呼ぶ道（GL・WebGPU の描き手）では使わない。
    pub def toInstances(mm: MultiMesh3d): List[Scene3d.Instance3d] =
        let r = fieldsOf(mm);
        let t = (k: Int32) -> Vector.get(k, r#transforms);
        List.range(0, countOf(mm)) |> List.map(i -> {
            let o = i * 12;
            let world = Mat4.mul(Mat4.translate(Vec3.v3(t(o + 3), t(o + 7), t(o + 11))),
                                 Mat4.ofLinearRows(Vec3.v3(t(o), t(o + 1), t(o + 2)), Vec3.v3(t(o + 4), t(o + 5), t(o + 6)), Vec3.v3(t(o + 8), t(o + 9), t(o + 10))));
            applyMaterialAndShadows(r#material, r#castShadows, Scene3d.withTint(colorAt(r#colors, i), Scene3d.meshInstance(r#mesh, world)))
        })
}
