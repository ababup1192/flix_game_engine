// MultiMesh3d — 3D の場面（Scene3d）の部品。座標の約束は scene3d/Scene3d.flix の頭。

/// 同じ形を変換の並びで何体も置く物（閉じた型。Godot の MultiMesh・three.js の InstancedMesh・Unity の Graphics.RenderMeshInstanced に当たる）。
/// 場面の multiMeshes に載せると、GL と WebGPU の描き手は 1 体ずつの置いた物に開かずに並びを上げ、1 回の instanced draw で描く。
/// 群れ全体の境界で視錐台の外を間引く（1 体ずつは間引かない）。参照が同じ値を続けて渡すコマは、描き手が詰めた並びを持ち越す。
/// 向かない物（engine の docs/scene3d.md の「描く量」）: 1 体ずつ選ぶ・光らせる物・透けて重なる大きな板（不透明で描く）・骨で動く物（バインドポーズで描く）・
/// マップ全体に散らばった 1 つ（区画ごとに分ける）・動かない物（staticGroup）。
pub mod MultiMesh3d {
    import java.lang.Throwable

    type alias Fields[t] = { mesh = Mesh3d.Mesh3d, transforms = t, colors = Option[Vector[Float64]],
                             material = Option[Scene3d.Material3d], blendRequested = Bool, bounds = Option[Mesh3d.Bounds],
                             simulation = Option[Simulation3d.Simulation3d[Simulation3d.Elements]], castShadows = Bool }
    type alias Block = { first = Int32, rows = Vector[Float64], bounds = Option[Mesh3d.Bounds] }

    /// 中身（描き手と engine_tools 専用。ゲームは build・withColors・withMaterial で作る）。
    /// mesh = 形・transforms = 1 体 12 個（行優先の 3×4 = 基底の行 3 つ、各行の 4 つ目が平行移動。Godot の MultiMesh の buffer と同じ並び）・
    /// colors = 1 体 3 個（sRGB の rgb。頂点の色に掛ける。None なら白）・material = 材質（半透明は withMaterial で落としてある）・
    /// blendRequested = withMaterial に半透明の材質を渡されたか（描き手が知らせる）・bounds = 群れ全体の world の境界（頂点の無い形と 0 体は None）・
    /// simulation = 体の変換を描き手が見た目の仕事（Simulation3d）から求める時の宣言（その時 transforms は空か、描き手が置き換えた物）・
    /// castShadows = 影の地図（太陽・スポット・点光源）に描くか（既定 真。withCastShadows）。
    pub type alias MultiMeshFields = Fields[Vector[Float64]]

    enum MultiMeshData { case MultiMeshData(Fields[Vector[Block]]) }

    pub type alias MultiMesh3d = MultiMeshData

    /// GPU で動かす 1 体の値。A・B・C は seed の 3 本の Vec3、Time と Control は毎フレーム渡す値。四則のうち + - * は演算子で書ける。
    pub enum Signal with Eq, Order {
        case Ax, Ay, Az, Bx, By, Bz, Cx, Cy, Cz
        case Time, ControlX, ControlY, ControlZ
        case F(Float64)
        case Add(Signal, Signal), Sub(Signal, Signal), Mul(Signal, Signal)
        case Sin(Signal), Cos(Signal), Abs(Signal), Fract(Signal)
        case Min(Signal, Signal), Max(Signal, Signal), Mix(Signal, Signal, Signal)
    }

    instance Add[Signal] { pub def add(a: Signal, b: Signal): Signal = Signal.Add(a,b) }
    instance Sub[Signal] { pub def sub(a: Signal, b: Signal): Signal = Signal.Sub(a,b) }
    instance Mul[Signal] { pub def mul(a: Signal, b: Signal): Signal = Signal.Mul(a,b) }

    /// 位置・回転（ラジアンで Z → X → Y）・拡縮の式。それぞれ (x,y,z)。
    pub type alias Motion = { position = (Signal, Signal, Signal), rotation = (Signal, Signal, Signal), scale = (Signal, Signal, Signal) }

    /// 時刻と操作の値を渡して現在の群れを得る。個体数・色・seed は固定。
    pub type alias Animation = { time = Float64, control = Vec3.Vec3 } -> MultiMesh3d

    /// 初期値から各体の動きを頂点シェーダーで求める。起動時に群れを作り、動きごとに式を渡して Animation を作る。
    /// 風・波と同じく頂点を動かす材質を使う。影を落とさない装飾用。描き出しでは CPU で同じ式を解く。
    pub def animated(setup: { mesh = Mesh3d.Mesh3d, count = Int32, seed = Int32 -> (Vec3.Vec3, Vec3.Vec3, Vec3.Vec3),
                              color = Int32 -> Color, material = Scene3d.Material3d }): Motion -> Animation = region seeds {
        let seed = i -> {
            let (a,b,c) = setup#seed(i);
            Mat4.ofLinearRows(a,b,c)
        };
        let base = build(setup#mesh,setup#count,seed) |> withColors(setup#color) |> withMaterial(setup#material);
        // WhyNot: 純粋な初期化やシェーダー生成がラムダ内にインライン化されると毎フレーム全体を作り直す。
        let MultiMeshData.MultiMeshData(r) = Ref.get(Ref.fresh(seeds, base));
        // WhyNot: seed の位置で視錐台から落とさない。影の pass も seed を行列として読んでしまう。
        motion -> region programs {
            let program = Ref.get(Ref.fresh(programs, MultiMesh3d.Internal.Motion.compile(motion)));
            frame -> {
                let material = Option.map(m -> Scene3d.Internal.Wind.withMotion({program=program,time=frame#time,control=frame#control},m), r#material);
                MultiMeshData.MultiMeshData({material=material, bounds=None, castShadows=false | r})
            }
        }
    }

    /// mesh を n 体、i 体目を worldOf(i) の行列で置く（行列の下の行は読まない）。群れ全体の境界もここで出す。
    pub def build(mesh: Mesh3d.Mesh3d, n: Int32, worldOf: Int32 -> Mat4.Mat4): MultiMesh3d =
        let count = Int32.max(0, n);
        let blocks = buildBlocks(mesh, count, worldOf);
        MultiMeshData.MultiMeshData({ mesh = mesh, transforms = blocks, colors = None, material = None, blendRequested = false, bounds = combinedBounds(blocks), simulation = None, castShadows = true })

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
            let MultiMeshData.MultiMeshData(r) = resolved(mm);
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

    // WhyNot: 以前の境界に足すだけでは端の体が内側へ移動しても境界が縮まらない。
    def buildBlocks(mesh: Mesh3d.Mesh3d, count: Int32, worldOf: Int32 -> Mat4.Mat4): Vector[Block] =
        let size = 256;
        let n = (count + size - 1) / size;
        let blockAt = i -> buildBlock(mesh, i * size, Int32.min(size, count - i * size), worldOf, None);
        // WhyNot: 小さい群れまで分割すると並列化の費用が勝つ。大きい群れでも区間を増やすほど合計 CPU 時間が増える。
        if (count < 8192) Vector.range(0, n) |> Vector.map(blockAt)
        else {
            // WhyNot: par の途中で例外が外へ出ると呼び手が結果を待ち続ける。純粋な計算で起きた例外だけを合流後に投げ直す。
            let part = (start, end) -> try { Ok(Vector.range(start, end) |> Vector.map(blockAt)) } catch {
                case e: Throwable => Err(e)
            };
            let unwrap = result -> match result {
                case Ok(blocks) => blocks
                case Err(e) => unsafe IO { throw e }
            };
            // WhyNot: Flix 0.80 の par は末尾の式をほかの結果を待った後で評価するため、そこに大きな区間を置くと直列になる。
            let k = n / 3;
            par (xs <- part(0, k); ys <- part(k, 2 * k); zs <- part(2 * k, 3 * k); rest <- part(3 * k, n))
            yield Vector.append(Vector.append(unwrap(xs), unwrap(ys)), Vector.append(unwrap(zs), unwrap(rest)))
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
    def putFrom(a: Array[Float64, r], worldOf: Int32 -> Mat4.Mat4, first: Int32, i: Int32, n: Int32): Unit \ r =
        if (i >= n) () else { putOne(a, worldOf(first + i), i); putFrom(a, worldOf, first, i + 1, n) }

    // WhyNot: 末尾を呼び出しで終えない — 物の数だけ回る putFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    @DontInline
    def putOne(a: Array[Float64, r], world: Mat4.Mat4, i: Int32): Unit \ r =
        let m = Mat4.asRows(world);
        let o = i * 12;
        let put = (k: Int32) -> Array.put(Vector.get(k, m), o + k, a);
        put(0); put(1); put(2); put(3); put(4); put(5); put(6); put(7); put(8); put(9); put(10); put(11);
        ()

    /// 箱の中心と、中心から角までの距離。
    def centerAndRadiusOf(b: Mesh3d.Bounds): (Vec3.Vec3, Float64) =
        let c = Vec3.mul(Vec3.add(b#min, b#max), 0.5);
        let h = Vec3.mul(Vec3.sub(b#max, b#min), 0.5);
        (c, Num.sqrt(h#x * h#x + h#y * h#y + h#z * h#z))

    // 群れ全体の境界 = 各体の (形の境界の真ん中を写した点) ± (形の境界の対角の半分 × 3×3 の Frobenius の長さ) の最小と最大。
    // WhyNot: 各体の 8 つの角を写さない — 体ごとに 8 回の写しになり、作る代金が詰める代金を超える。球で囲めば外れる側（大きめ）に倒れるだけで、絵は変わらない。
    def boundsOf(mesh: Mesh3d.Mesh3d, a: Array[Float64, r], acc: Array[Float64, r], n: Int32): Option[Mesh3d.Bounds] \ r =
        if (n == 0 or Mesh3d.vertexCount(mesh) == 0) None
        else {
            let (c, radius) = centerAndRadiusOf(Mesh3d.bounds(mesh));
            // WhyNot: 中心はブロック内で共通。体ごとに 3 行ぶんのレコード参照を繰り返さない。
            growFrom(acc, a, c#x, c#y, c#z, radius, 0, n);
            let at = (k: Int32) -> Array.get(k, acc);
            Some({ min = Vec3.v3(at(0), at(1), at(2)), max = Vec3.v3(at(3), at(4), at(5)) })
        }

    def growFrom(acc: Array[Float64, r], a: Array[Float64, r], cx: Float64, cy: Float64, cz: Float64, radius: Float64, i: Int32, n: Int32): Unit \ r =
        if (i >= n) () else {
            growOne(acc, a, cx, cy, cz, radius, i);
            growFrom(acc, a, cx, cy, cz, radius, i + 1, n)
        }

    // WhyNot: 末尾を呼び出しで終えない — growFrom のループが JIT から外れる（docs/performance.md の 13 節）。
    @DontInline
    def growOne(acc: Array[Float64, r], a: Array[Float64, r], cx: Float64, cy: Float64, cz: Float64, radius: Float64, i: Int32): Unit \ r =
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
    def putColors(rgb: Array[Float64, r], colorOf: Int32 -> Color, i: Int32, n: Int32): Unit \ r =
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
        let MultiMeshData.MultiMeshData(r) = resolved(mm);
        let blend = Scene3d.materialFieldsOf(m)#blend;
        MultiMeshData.MultiMeshData({ material = Some(if (blend) Scene3d.withAlphaBlend(false, m) else m), blendRequested = blend | r })

    /// 群れが影の地図（太陽・スポット・点光源）に描かれるかを決める（既定 真）。偽の群れは色の pass・奥行きには今どおり描く。
    /// 影を落とさなくてよい遠い草のように、影の地図の draw と頂点を減らしたい群れに使う。引数の順は `Scene3d.withInstanceCastShadows` と同じ。
    // WhyNot: 体ごとの欄にしない — 群れ単位で足り、体ごとの欄は 1 体 12 float の並びを伸ばす。transforms・colors の参照は変えない（描き手の控えの鍵）。
    pub def withCastShadows(on: Bool, mm: MultiMesh3d): MultiMesh3d =
        let MultiMeshData.MultiMeshData(r) = if (on) resolved(mm) else mm;
        MultiMeshData.MultiMeshData({ castShadows = on | r })

    // WhyNot: CPU の描き出しや、材質・行列を上書きする時に内部の seed を行列として見せない。
    def resolved(mm: MultiMesh3d): MultiMesh3d =
        let MultiMeshData.MultiMeshData(r) = mm;
        match Option.flatMap(m -> Scene3d.Internal.Wind.motionOf(Scene3d.materialFieldsOf(m)), r#material) {
            case None => mm
            case Some(frame) =>
                let rows = Vector.flatten(Vector.map(b -> b#rows,r#transforms));
                let blocks = buildBlocks(r#mesh,countOf(mm),i -> MultiMesh3d.Internal.Motion.matrixAt(frame,rows,12*i));
                MultiMeshData.MultiMeshData({transforms=blocks,bounds=combinedBounds(blocks),
                    material=Option.map(Scene3d.withoutWorldPositionOffset,r#material) | r})
        }

    /// 連続した行列を読む（CPU の描き出しと engine_tools 専用）。描画時は Backend.blocksOf を使う。
    pub def fieldsOf(mm: MultiMesh3d): MultiMeshFields =
        let MultiMeshData.MultiMeshData(r) = resolved(mm);
        let blocks = r#transforms;
        let rows = if (Vector.length(blocks) == 1) Vector.get(0, blocks)#rows
                   else Vector.flatten(Vector.map(b -> b#rows, blocks));
        { transforms = rows | r }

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
        applyMaterialAndShadows(r, Scene3d.meshInstance(r#mesh, Mat4.identity()))

    // WhyNot: headOf と toInstances に同じ式を 2 つ書かない — toInstances は headOf を通らず、片方の直し忘れで CPU と GPU の描き手の絵が食い違う。
    def applyMaterialAndShadows(r: Fields[t], placed: Scene3d.Instance3d): Scene3d.Instance3d =
        let shadowed = Scene3d.withInstanceCastShadows(r#castShadows, placed);
        match r#material {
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
            applyMaterialAndShadows(r, Scene3d.withTint(colorAt(r#colors, i), Scene3d.meshInstance(r#mesh, world)))
        })
}
