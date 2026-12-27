// Render.Internal.Extract — Item を描画命令（Drawable / PolygonRenderCmd）へ写す所: draw / drawWith の走査・clip 矩形の重ね・葉ごとの Drawable 作り・Shader 面をテクスチャ 1 枚の sprite に落とす判定。
// ゲームからは呼ばない（Render の中身）。
pub mod Render.Internal.Extract {
    /// draw / drawWith の共通トラバーサル。Clipped を剥がして有効な clip 矩形（入れ子は交差）を決め、
    /// 葉を Drawable / PolygonRenderCmd へ振り分けてから clip 矩形を刻む。振り分けの分岐を 1 本に
    /// しておかないと、Clipped の扱いが 2 経路で割れる。
    /// 2 列は 1 回の走査で同時に積む。列ごとに走査を分けると、描く物 1 個につき
    /// Clipped の剥がしと葉の振り分けが 2 度ずつ走る（物量の多い画面では、その 2 度目が
    /// そのままフレーム時間に乗る）。
    /// clip も region も無い Sprite と Box は toDs を通らない（Render.toDrawables と同じ値を直に積む）。
    /// toDs はその 2 つについて Render.toDrawables と同じ値を返す物に限る。
    // WhyNot: 逆順の cons で積んで最後に List.reverse しない — 積んだ cons は Drawable の間に散らばり、戻す 1 巡が
    //   物 1 個につきキャッシュの外れを 1 回払う。並んだ入れ物へ積み、後ろから List にする。
    // WhyNot: ループのラムダを別の def へ出さない — ラムダは List.forEach のループの中へ展開されるので、pushPlaced の呼び出しの後に
    //   ループの続きが来て末尾呼び出しにならない。def に出すと、その def が呼び出しで終わる形（JIT から外れる形）になる。
    pub def drawInto(toDs: (Render.Item, Vec2.Vec2) -> List[GameEngine.Drawable] \ ef,
                 items: List[Render.PlacedItem]): (List[GameEngine.Drawable], List[GameEngine.PolygonRenderCmd]) \ ef =
        region rc {
            let ds: MutList[GameEngine.Drawable, rc] = MutList.empty(rc);
            let ps: MutList[GameEngine.PolygonRenderCmd, rc] = MutList.empty(rc);
            List.forEach(placed -> if (pushPlain(ds, placed)) () else pushPlaced(toDs, ds, ps, placed), items);
            (MutList.toList(ds), MutList.toList(ps))
        }

    /// drawInto の drawWith 版。clip の無い region つき Sprite も toDs を通さずに積む。region つき Sprite の絵の寸法は、
    /// 描き始めに絵の名前ごとに 1 回だけ textureInfoOf で引いて表にする。ほかの物は toDrawablesAtlas を通す。
    // WhyNot: region つき Sprite を toDrawablesAtlas に任せない — textureInfoOf（effect）と toDs（effect）を 1 個ごとに払い、
    //   アトラスの絵を数千個並べる画面では 1 コマの半分がここに乗る（docs/performance.md の 13 節）。
    pub def drawIntoAtlas(textureInfoOf: String -> Option[GameEngine.TextureInfo] \ ef,
                          items: List[Render.PlacedItem]): (List[GameEngine.Drawable], List[GameEngine.PolygonRenderCmd]) \ ef =
        let infos = regionTextureNames(items) |> Set.foldLeft((m, name) -> Map.insert(name, textureInfoOf(name), m), Map.empty());
        let toDs = (item, pos) -> toDrawablesAtlas(textureInfoOf, item, pos);
        region rc {
            let ds: MutList[GameEngine.Drawable, rc] = MutList.empty(rc);
            let ps: MutList[GameEngine.PolygonRenderCmd, rc] = MutList.empty(rc);
            // 寸法を引く絵が無い画面は、Sprite 1 個ごとの切り出しと fit の見分けを 2 度払わない。
            if (Map.isEmpty(infos))
                List.forEach(placed -> if (pushPlainOrMesh(ds, placed)) () else pushPlaced(toDs, ds, ps, placed), items)
            else
                List.forEach(placed -> if (pushPlainAtlas(infos, ds, placed)) () else pushPlaced(toDs, ds, ps, placed), items);
            (MutList.toList(ds), MutList.toList(ps))
        }

    /// pushPlain に、clip の無い切り出し無しの群れを足した物（drawIntoAtlas で寸法を引く絵が無い時）。
    // WhyNot: 群れを pushPlain に足さない — pushPlain は draw も使い、切り出しつきの群れは止まる必要がある。
    //   pushPlaced へ落とすと 1 匹ごとの List が出来る。
    def pushPlainOrMesh(ds: MutList[GameEngine.Drawable, rc], placed: Render.PlacedItem): Bool \ Read[rc] + Write[rc] =
        match placed#item {
            case Render.Item.MultiMesh2d(g) =>
                pushMultiMesh(None, ds, placed#at, g);
                true
            // catch-all-ok: 群れ以外は pushPlain が受ける。
            case _ => pushPlain(ds, placed)
        }

    /// items の中の、clip の無い region つき Sprite の絵の名前の集まり。
    def regionTextureNames(items: List[Render.PlacedItem]): Set[String] =
        items |> List.foldLeft((acc, placed) -> match placed#item {
            case Render.Item.Sprite(s) if Option.nonEmpty(s#sourceRect) or Option.nonEmpty(s#fit) =>
                if (Set.memberOf(s#texture, acc)) acc else Set.insert(s#texture, acc)
            case Render.Item.MultiMesh2d(g) if Option.nonEmpty(MultiMesh2d.fieldsOf(g#mesh)#sourceRect) =>
                let name = Render.Internal.MultiMeshItem.textureOf(g);
                if (Set.memberOf(name, acc)) acc else Set.insert(name, acc)
            case Render.Item.Sprite(_)      => acc
            case Render.Item.MultiMesh2d(_) => acc
            case Render.Item.Text(_)        => acc
            case Render.Item.Styled(_) => acc
            case Render.Item.Box(_)         => acc
            case Render.Item.Poly(_)        => acc
            case Render.Item.Shader(_)      => acc
            case Render.Item.Scene3d(_)     => acc
            case Render.Item.Clipped(_)     => acc
        }, Set.empty())

    /// items から群れと Sprite を外した列と、外した群れの数・Sprite の数。
    pub def withoutGroupsAndSprites(items: List[Render.PlacedItem]): (List[Render.PlacedItem], Int32, Int32) =
        let (ungrouped, groups) = Render.Internal.MultiMeshItem.withoutGroups(items);
        let (kept, sprites) = withoutSprites(ungrouped);
        (kept, groups, sprites)

    /// items から Sprite（Clipped の中も）を外した列と、外した数。多角形しか焼けない静的層へ渡す前に使う。
    pub def withoutSprites(items: List[Render.PlacedItem]): (List[Render.PlacedItem], Int32) =
        let kept = items |> List.filter(placed -> match Render.leafOf(placed#item) {
            case Render.Item.Sprite(_) => false
            // catch-all-ok: 外すのは Sprite だけで、ほかは後の描く道が受ける。
            case _ => true
        });
        (kept, List.length(items) - List.length(kept))

    /// pushPlain に、clip の無い region つき Sprite（寸法は infos から引く）を足した物。
    // WhyNot: pushPlain に infos を足して 1 つにしない — draw（寸法を引かない道）の 1 個ごとに使わない表の引数を運ぶ。
    @DontInline
    def pushPlainAtlas(infos: Map[String, Option[GameEngine.TextureInfo]], ds: MutList[GameEngine.Drawable, rc],
                       placed: Render.PlacedItem): Bool \ Read[rc] + Write[rc] =
        match placed#item {
            case Render.Item.Sprite(s) if Option.nonEmpty(s#sourceRect) or Option.nonEmpty(s#fit) =>
                let info = Map.get(s#texture, infos) |> Option.flatten;
                MutList.push(regionSpriteDrawable(s#texture, s#tint, s#alpha, fittedScale(s#scale, s#fit, s#sourceRect, info), s#rotation, s#centered, s#flipH, s#flipV,
                                                  s#sourceRect, s#zIndex, s#blend, s#maskPolys, s#squashY, info, placed#at), ds);
                true
            case Render.Item.MultiMesh2d(g) =>
                pushMultiMesh(Map.get(Render.Internal.MultiMeshItem.textureOf(g), infos) |> Option.flatten, ds, placed#at, g);
                true
            // catch-all-ok: 残りの種類の腕を並べない — 速い道は数の多い 2 種類だけで、ほかは網羅の pushPlain・toDrawables が受ける。
            case _ => pushPlain(ds, placed)
        }

    /// placed が clip も region も無い Sprite か Box なら、その Drawable を ds の末尾へ積んで true。ほかは積まずに false。
    /// 積む値は draw の toDs（Render.toDrawables）とも drawWith の toDs（toDrawablesAtlas）とも同じ。
    // WhyNot: 全部を pushPlaced に任せない — toDs は effect を持つので、呼ぶたびに続きを運ぶ入れ物を作る。数の多い 2 種類だけ、
    //   effect の無い道で先に済ませる（ブラウザ版はこの入れ物の割り当てがそのまま 1 コマの時間に出る）。
    // WhyNot: 欄を並べる所を Render.toDrawables と共有の def に寄せない — 寄せた形は同じ絵 20,000 個で 1 コマが目に見えて遅くなった
    //   （bench/sprite_stress/RESULTS.md）。2 つの道が同じ値を作る事は TestClip が欄を全部比べて守る。
    @DontInline
    def pushPlain(ds: MutList[GameEngine.Drawable, rc], placed: Render.PlacedItem): Bool \ Read[rc] + Write[rc] =
        match placed#item {
            case Render.Item.Sprite(s) if Option.isEmpty(s#sourceRect) and Option.isEmpty(s#fit) =>
                MutList.push(spriteDrawable(s#texture, s#tint, s#alpha, s#scale, s#rotation, s#centered, s#flipH, s#flipV,
                                            None, s#zIndex, s#blend, s#maskPolys, s#squashY, placed#at), ds);
                true
            case Render.Item.Box(b) =>
                MutList.push(boxDrawable(b#size, b#color, b#alpha, b#rotation, b#style, b#zIndex, b#blend, placed#at), ds);
                true
            // catch-all-ok: 残りの種類の腕を並べない — 速い道に乗らない物は false を返して網羅の pushPlaced へ落とす。
            case _ => false
        }

    /// placed 1 個ぶんの描画命令を、2 列の末尾へ積む。
    // WhyNot: drawInto のループのラムダへ書き下さない — ループは呼んだ関数の中へインライン展開され、toDs の中身まで 1 つのメソッドに入ると
    //   8000 バイトを超えて JVM が JIT しない。末尾を呼び出しで終えないのは、ループを途中から JIT（OSR）させるため
    //   （docs/performance.md の 13 節）。
    @DontInline
    def pushPlaced(toDs: (Render.Item, Vec2.Vec2) -> List[GameEngine.Drawable] \ ef,
                   ds: MutList[GameEngine.Drawable, rc], ps: MutList[GameEngine.PolygonRenderCmd, rc],
                   placed: Render.PlacedItem): Unit \ ef + Read[rc] + Write[rc] =
        let at = placed#at;
        // Clipped でない物は Render.unwrapClip を呼ばない（呼ぶと返す値の箱とタプルを 1 個ごとに作る。Render.unwrapClip の WhyNot）。
        // clip 矩形が無いときは刻まない。作りたての Drawable / 描画命令は clip = None なので、
        // ここで None を書き直すと、同じ値を入れ直すためだけにフィールドの
        // 抜き差しが描く物の数だけ走る（clip 矩形を使う画面はごく一部）。
        match placed#item {
            case Render.Item.Clipped(_) => pushClipped(toDs, ds, ps, placed)
            case Render.Item.Poly(p)    => MutList.push(polyCmd(at, p), ps)
            // catch-all-ok: 種類ごとの腕を増やさない — 8000 バイト（JIT）の上限があり、残りは網羅の toDs が受ける。
            case other                  => toDs(other, at) |> List.forEach(d -> MutList.push(d, ds))
        };
        // WhyNot: この () を消さない — match の枝の呼び出しが末尾になり、drawInto のループが JIT から外れる。
        ()

    /// Clipped の placed 1 個ぶん（pushPlaced の clip のある枝）。剥がした芯に、交差した clip 矩形を刻んで積む。
    // WhyNot: pushPlaced の中へ書き下さない — pushPlaced は drawInto のループから毎個呼ばれ、8000 バイトを超えると JIT されない。
    //   clip のある画面はごく一部なので、枝ごと別の def に出して pushPlaced を小さく保つ。
    def pushClipped(toDs: (Render.Item, Vec2.Vec2) -> List[GameEngine.Drawable] \ ef,
                    ds: MutList[GameEngine.Drawable, rc], ps: MutList[GameEngine.PolygonRenderCmd, rc],
                    placed: Render.PlacedItem): Unit \ ef + Read[rc] + Write[rc] =
        let at = placed#at;
        let (leaf, clip) = Render.unwrapClip(placed#item, None);
        match (leaf, clip) {
            case (Render.Item.Poly(p), None)    => MutList.push(polyCmd(at, p), ps)
            case (Render.Item.Poly(p), Some(_)) => MutList.push({ clip = clip | polyCmd(at, p) }, ps)
            case (other, None)                  => toDs(other, at) |> List.forEach(d -> MutList.push(d, ds))
            case (other, Some(_))               =>
                toDs(other, at) |> List.forEach(d -> MutList.push(DrawCmd.withClip(clip, d), ds))
        }

    /// Poly を置き場所 pos の描画命令へ（全頂点に pos を加算）。
    def polyCmd(pos: Vec2.Vec2,
                p: { vertices = List[Vec2.Vec2], color = Color, alpha = Float64, zIndex = Int32,
                     blend = DrawCmd.BlendMode, grad = Option[List[DrawCmd.VertexTint]],
                     triangles = Option[Vector[Int32]], texture = Option[DrawCmd.PolyTexture] }): GameEngine.PolygonRenderCmd =
        { vertices = List.map(v -> Vec2.add(v, pos), p#vertices),
          color = p#color, alpha = p#alpha, zIndex = p#zIndex, clip = None, blend = p#blend,
          grad = p#grad, triangles = p#triangles, texture = p#texture }

    /// 3D を描けない道で場面の代わりに塗る色。
    pub def scene3dStandIn(): Color = { r = 0.08, g = 0.08, b = 0.1 }

    /// clip 矩形 rect を既存の clip と重ねる（両方あれば交差）。
    pub def mergeClip(rect: Rect2.Rect2, existing: Option[Rect2.Rect2]): Option[Rect2.Rect2] =
        match existing {
            case None    => Some(rect)
            case Some(r) => Some(Rect2.intersect(rect, r))
        }

    /// 絵の中の範囲 region を UV の (始点, 大きさ) へ。region か絵の寸法が無ければ絵の全体。
    pub def regionUv(sourceRect: Option[Rect2.Rect2], info: Option[GameEngine.TextureInfo]): (Vec2.Vec2, Vec2.Vec2) =
        match (sourceRect, info) {
            case (Some(rect), Some(ti)) => ({x = rect#position#x / ti#width, y = rect#position#y / ti#height},
                                            {x = rect#size#x / ti#width, y = rect#size#y / ti#height})
            case _                      => ({x = 0.0, y = 0.0}, {x = 1.0, y = 1.0})
        }

    /// 箱 fit に収める倍率を掛けた scale。箱の指定か絵の寸法が無ければ scale のまま。
    pub def fittedScale(scale: Vec2.Vec2, fit: Option[Vec2.Vec2], sourceRect: Option[Rect2.Rect2],
                        info: Option[GameEngine.TextureInfo]): Vec2.Vec2 =
        match (fit, info) {
            case (Some(box), Some(ti)) =>
                let size = match sourceRect {
                    case Some(r) => r#size
                    case None => { x = ti#width, y = ti#height }
                };
                if (size#x <= 0.0 or size#y <= 0.0) scale
                else Vec2.mul(scale, Float64.min(box#x / size#x, box#y / size#y))
            case _ => scale
        }

    /// 切り出した矩形 region を scale 倍で見せるための、描き手へ渡す scale（= scale × region / 絵の寸法）。
    /// region か絵の寸法が無ければ scale のまま（regionUv の UV も絵の全体になる）。
    // WhyNot: scale × uvScale と書かない — 掛ける順で末尾の桁が変わり、整数倍の縁が 1 画素ずれうる。
    def sourceScale(scale: Vec2.Vec2, sourceRect: Option[Rect2.Rect2], info: Option[GameEngine.TextureInfo]): Vec2.Vec2 =
        match (sourceRect, info) {
            case (Some(rect), Some(ti)) => {x = scale#x * rect#size#x / ti#width, y = scale#y * rect#size#y / ti#height}
            case _                      => scale
        }

    /// region atlas 対応の射影（drawWith のため）。textureSize を引いて UV を計算する
    /// （uvOffset = regionPos/texSize, uvScale = regionSize/texSize）。
    /// 描き手は「テクスチャ全体の寸法 × scale」で張るので、scale に uvScale を掛けて
    /// 表示の大きさを「切り出した矩形の大きさ × scale」にする（寸法が引けない時は絵の全体 × scale）。
    /// 非 region スプライト・text・box は pure 経路と同一。
    // WhyNot: 呼ぶ所へインライン展開させない — ループの 1 個ぶんに Shader 面の判定まで入り、メソッドが JIT の上限を超える。
    @DontInline
    pub def toDrawablesAtlas(textureInfoOf: String -> Option[GameEngine.TextureInfo] \ ef,
                         item: Render.Item, pos: Vec2.Vec2): List[GameEngine.Drawable] \ ef =
        match item {
            // WhyNot: region の無い絵も regionUv に通して済ませない — 寸法を引く textureInfoOf（effect）を 1 個ごとに払う。
            case Render.Item.Sprite(s) if Option.isEmpty(s#sourceRect) and Option.isEmpty(s#fit) => Render.toDrawables(item, pos)
            case Render.Item.Sprite(s) =>
                let info = textureInfoOf(s#texture);
                regionSpriteDrawable(s#texture, s#tint, s#alpha, fittedScale(s#scale, s#fit, s#sourceRect, info), s#rotation,
                                     s#centered, s#flipH, s#flipV, s#sourceRect, s#zIndex, s#blend, s#maskPolys, s#squashY,
                                     info, pos) :: Nil
            // テクスチャ 1 枚を読むだけの面は、代表色の中間の灰より元の絵の方が近い（GL も ShaderEval も使わない命令だけの経路）。
            // 色の計算（灰色化・明るさ）は落とす — 場を画素ごとに評価するのは GL か ShaderEval の仕事。
            case Render.Item.Shader(s) => match textureReadOf(s#spec, s#t) {
                case Some((name, area)) => match textureInfoOf(name) {
                    case Some(ti) if ti#width > 0.0 and ti#height > 0.0 =>
                        DrawCmd.fromParts(
                           name, pos,
                           { x = s#rect#size#x / (ti#width * area#size#x),
                             y = s#rect#size#y / (ti#height * area#size#y) },
                           0.0, Render.white(), s#alpha, false,
                           area#position, area#size, s#zIndex, None,
                           None, s#blend, s#mask) :: Nil
                    case _ => Render.toDrawables(item, pos)
                }
                case None => Render.toDrawables(item, pos)
            }
            case Render.Item.MultiMesh2d(g) => multiMeshDrawables(multiMeshInfo(textureInfoOf, g), g, pos)
            // catch-all-ok: 残りの種類の腕を並べない — 速い道で特別に扱うのは上の 3 種類だけで、ほかは網羅の toDrawables が受ける。
            case other => Render.toDrawables(other, pos)
        }

    /// 群れの絵の寸法（切り出しの無い群れは寸法が要らないので引かない）。
    def multiMeshInfo(textureInfoOf: String -> Option[GameEngine.TextureInfo] \ ef,
                      g: Render.Internal.MultiMeshItem.Group): Option[GameEngine.TextureInfo] \ ef =
        if (Option.isEmpty(MultiMesh2d.fieldsOf(g#mesh)#sourceRect)) None
        else textureInfoOf(Render.Internal.MultiMeshItem.textureOf(g))

    /// 群れ 1 つぶんの Drawable の列（info は切り出しの寸法。引けない・要らない時は None で、絵の全体 × 大きさ。
    /// 切り出しがあるのに info が無い群れは Sprite と同じ落ち方で、全体 × 大きさになる）。
    pub def multiMeshDrawables(info: Option[GameEngine.TextureInfo], g: Render.Internal.MultiMeshItem.Group,
                               pos: Vec2.Vec2): List[GameEngine.Drawable] =
        region rc {
            let ds: MutList[GameEngine.Drawable, rc] = MutList.empty(rc);
            pushMultiMesh(info, ds, pos, g);
            MutList.toList(ds)
        }

    /// 寸法を引かない道（Render.toDrawables）の群れ。切り出しつきは Sprite と同じく止まる。
    pub def multiMeshPlainOrBug(g: Render.Internal.MultiMeshItem.Group, pos: Vec2.Vec2): List[GameEngine.Drawable] =
        match MultiMesh2d.fieldsOf(g#mesh)#sourceRect {
            case Some(_) => bug!("Render: sourceRect needs the texture size — draw with Render.drawWith(textureInfoOf), or pass sourceRect=None")
            case None    => multiMeshDrawables(None, g, pos)
        }

    /// 群れ 1 つぶんの Drawable を ds の末尾へ積む（1 匹 1 個・並びは xs の順）。
    /// 1 匹の位置は pos + 群れの大きさ × R(群れの回転) × (x, y)、回転は 1 匹の回転 + 群れの回転、大きさは 1 匹の大きさ × 群れの大きさ。
    // WhyNot: 1 匹ぶんを呼ぶ所へインライン展開させない — ループの 1 匹ぶんが大きいと JIT されない（docs/performance.md の 13 節）。
    @DontInline
    def pushMultiMesh(info: Option[GameEngine.TextureInfo], ds: MutList[GameEngine.Drawable, rc], pos: Vec2.Vec2,
                      g: Render.Internal.MultiMeshItem.Group): Unit \ Read[rc] + Write[rc] =
        let { zIndex = z, tint = tint, alpha = alpha, blend = blend, scale = s, rotation = r, mesh = mesh | _ } = g;
        let { texture = texture, sourceRect = sourceRect, xs = xs, ys = ys, rotations = rots, scales = scs, colors = colors | _ } =
            MultiMesh2d.fieldsOf(mesh);
        let turns = Num.tau() * r;
        let look = { texture = texture, sourceRect = sourceRect, info = info, tint = tint, alpha = alpha, blend = blend, z = z,
                     pos = pos, s = s, r = r, c = Num.cos(turns), sn = Num.sin(turns) };
        pushMembers(ds, look, xs, ys, rots, scs, Option.getWithDefault(Vector.empty(), colors), 0, Vector.length(xs));
        ()

    def pushMembers(ds: MutList[GameEngine.Drawable, rc],
                    look: { texture = String, sourceRect = Option[Rect2.Rect2], info = Option[GameEngine.TextureInfo],
                            tint = Option[Color], alpha = Float64, blend = DrawCmd.BlendMode, z = Int32,
                            pos = Vec2.Vec2, s = Float64, r = Float64, c = Float64, sn = Float64 },
                    xs: Vector[Float64], ys: Vector[Float64], rots: Vector[Float64], scs: Vector[Float64], colors: Vector[Float64],
                    i: Int32, n: Int32): Unit \ Read[rc] + Write[rc] =
        if (i >= n) () else { pushMember(ds, look, xs, ys, rots, scs, colors, i); pushMembers(ds, look, xs, ys, rots, scs, colors, i + 1, n) }

    // WhyNot: 末尾を呼び出しで終えない — pushMembers のループが JIT から外れる（docs/performance.md の 13 節）。
    @DontInline
    def pushMember(ds: MutList[GameEngine.Drawable, rc],
                   look: { texture = String, sourceRect = Option[Rect2.Rect2], info = Option[GameEngine.TextureInfo],
                           tint = Option[Color], alpha = Float64, blend = DrawCmd.BlendMode, z = Int32,
                           pos = Vec2.Vec2, s = Float64, r = Float64, c = Float64, sn = Float64 },
                   xs: Vector[Float64], ys: Vector[Float64], rots: Vector[Float64], scs: Vector[Float64], colors: Vector[Float64],
                   i: Int32): Unit \ Read[rc] + Write[rc] =
        let x = Vector.get(i, xs);
        let y = MultiMesh2d.valueAt(ys, i, 0.0);
        let size = MultiMesh2d.valueAt(scs, i, 1.0) * look#s;
        let color = match look#tint {
            case Some(t) => t
            case None    => memberColor(colors, i)
        };
        MutList.push(regionSpriteDrawable(look#texture, color, look#alpha, { x = size, y = size },
                                          MultiMesh2d.valueAt(rots, i, 0.0) + look#r, true, false, false,
                                          look#sourceRect, look#z, look#blend, Nil, 1.0, look#info,
                                          { x = look#pos#x + look#s * (x * look#c - y * look#sn),
                                            y = look#pos#y + look#s * (x * look#sn + y * look#c) }), ds);
        // WhyNot: この () を消さない — 末尾が呼び出しになり、pushMembers のループが JIT から外れる。
        ()

    /// i 匹目の色（colors が無いか足りなければ白）。
    def memberColor(colors: Vector[Float64], i: Int32): Color =
        if (Vector.length(colors) >= i * 3 + 3) { r = Vector.get(i * 3, colors), g = Vector.get(i * 3 + 1, colors), b = Vector.get(i * 3 + 2, colors) }
        else Render.white()

    /// 面の式がテクスチャ 1 枚だけを読み、読む位置が shift（u・v それぞれの 1 次式で決まる平行移動と伸び縮み）だけで
    /// 決まるなら、そのテクスチャの名前と読む範囲（uv 0〜1 の矩形）。範囲は面の左上・右下で shift を評価して出す。
    /// None（矩形 1 枚に写せない）: uv を変えて読む節（ShaderDoc.remappedChild）の下に tex か ref がある
    /// （ref は bindings の値で、どの uv で読んだ物かをここでは辿らない）・shift のずらし量が 1 次式でない
    /// （isAffineIn）・読む所ごとに範囲が食い違う。
    /// Linear で読む Spec も None（sprite に落とすと Nearest で貼られて実機と変わる）。
    def textureReadOf(spec: ShaderDoc.Spec, t: Float64): Option[(String, Rect2.Rect2)] =
        if (ShaderDoc.texReads(spec) |> List.exists(read -> snd(read) == ShaderDoc.FilterMode.Linear)) None
        else match ShaderDoc.texNames(spec) {
            case name :: Nil =>
                let nodes = ShaderDoc.fieldsOf(spec)
                    |> List.flatMap(field -> ShaderDoc.foldField((acc, node) -> node :: acc, Nil, field));
                let shifts = List.filterMap(plainShiftRead, nodes);
                let bends = nodes |> List.exists(node -> match (ShaderDoc.remappedChild(node), plainShiftRead(node)) {
                    case (Some(child), None) => countNodes(isTexOrRef, child :: Nil) > 0
                    case _                   => false
                });
                let bare = if (List.count(isTex, nodes) > List.length(shifts)) Some(wholeArea()) :: Nil else Nil;
                let areas = List.append(bare, shifts |> List.map(sh -> shiftedArea(sh#dx, sh#dy, t)));
                if (bends) None
                else match areas {
                    case Some(first) :: rest if List.forAll(a -> Option.exists(sameArea(first), a), rest) => Some((name, first))
                    case _ => None
                }
            case _ => None
        }

    /// tex をそのまま shift で読む節で、dx が u だけの 1 次式・dy が v だけの 1 次式なら、そのずらし量。
    def plainShiftRead(node: ShaderDoc.Field): Option[{ dx = ShaderDoc.Field, dy = ShaderDoc.Field }] =
        match node {
            case ShaderDoc.Field.Shift(sh) => match sh#of {
                case ShaderDoc.Field.Tex(_) if isAffineIn(ShaderDoc.Axis.U, sh#dx) and isAffineIn(ShaderDoc.Axis.V, sh#dy) => Some({ dx = sh#dx, dy = sh#dy })
                case _ => None
            }
            case _ => None
        }

    /// field が uv の axis の側だけの 1 次式（a × uv + b。a・b は uv を含まない）か。1 次式なら左上・右下の 2 点で
    /// 写す先の矩形が決まる。もう片方の軸の uv（斜めの歪み）・掛け算の両側の uv（曲線）・min / max / step の uv（折れ線）は偽。
    // 許す場を並べる側にするのは、場を足した時に「曲がらない」と黙って扱わないため。
    def isAffineIn(axis: ShaderDoc.Axis, field: ShaderDoc.Field): Bool =
        match field {
            case ShaderDoc.Field.Uv(uv)  => uv#axis == axis
            case ShaderDoc.Field.Bin(bn) => match bn#op {
                case ShaderDoc.BinOp.Add  => isAffineIn(axis, bn#a) and isAffineIn(axis, bn#b)
                case ShaderDoc.BinOp.Sub  => isAffineIn(axis, bn#a) and isAffineIn(axis, bn#b)
                case ShaderDoc.BinOp.Mul  => (isUvFree(bn#a) and isAffineIn(axis, bn#b)) or (isAffineIn(axis, bn#a) and isUvFree(bn#b))
                case ShaderDoc.BinOp.Min  => isUvFree(field)
                case ShaderDoc.BinOp.Max  => isUvFree(field)
                case ShaderDoc.BinOp.Step => isUvFree(field)
                case ShaderDoc.BinOp.Div  => isAffineIn(axis, bn#a) and isUvFree(bn#b)
                case ShaderDoc.BinOp.PowPositive => isUvFree(field)
            }
            case _ => isUvFree(field)
        }

    /// field が uv に依らない（面のどこでも同じ値）か。定数・時間と、その計算だけ。
    def isUvFree(field: ShaderDoc.Field): Bool =
        match field {
            case ShaderDoc.Field.Const(_) => true
            case ShaderDoc.Field.Time(tm) => isUvFree(tm#offset)
            case ShaderDoc.Field.Param(_) => true
            case ShaderDoc.Field.Bin(bn)  => isUvFree(bn#a) and isUvFree(bn#b)
            case ShaderDoc.Field.Un(un)   => isUvFree(un#of)
            case ShaderDoc.Field.Pow(pw)  => isUvFree(pw#of)
            case _                        => false
        }

    def isTex(node: ShaderDoc.Field): Bool = match node {
        case ShaderDoc.Field.Tex(_) => true
        case _                      => false
    }

    def isTexOrRef(node: ShaderDoc.Field): Bool = match node {
        case ShaderDoc.Field.Tex(_) => true
        case ShaderDoc.Field.Ref(_) => true
        case _                      => false
    }

    /// fields の木の節のうち p を満たす物の数。
    def countNodes(p: ShaderDoc.Field -> Bool, fields: List[ShaderDoc.Field]): Int32 =
        fields |> List.foldLeft((acc, field) -> ShaderDoc.foldField((n, node) -> if (p(node)) n + 1 else n, acc, field), 0)

    def sameArea(a: Rect2.Rect2, b: Rect2.Rect2): Bool =
        let near = (x, y) -> Float64.abs(x - y) < areaTolerance();
        near(a#position#x, b#position#x) and near(a#position#y, b#position#y) and
        near(a#size#x, b#size#x) and near(a#size#y, b#size#y)

    /// 2 つの uv を同じと見る差（浮動小数の評価のずれを吸う。4096 px のテクスチャの 1 px より小さい）。
    def areaTolerance(): Float64 = 1.0 / 4096.0

    def wholeArea(): Rect2.Rect2 = { position = { x = 0.0, y = 0.0 }, size = { x = 1.0, y = 1.0 } }

    /// shift が面の左上 (0, 0) と右下 (1, 1) を写す先から作る読む範囲（ずらし量は isAffineIn の 1 次式なので 2 点で決まる）。
    /// 大きさが 0 以下（裏返し・潰れ）は None。
    def shiftedArea(dx: ShaderDoc.Field, dy: ShaderDoc.Field, t: Float64): Option[Rect2.Rect2] =
        let at = (u, v) -> { x = u + ShaderEval.evalField(dx, { x = u, y = v }, t),
                             y = v + ShaderEval.evalField(dy, { x = u, y = v }, t) };
        let lo = at(0.0, 0.0);
        let hi = at(1.0, 1.0);
        let size = { x = hi#x - lo#x, y = hi#y - lo#y };
        if (size#x > 0.0 and size#y > 0.0) Some({ position = lo, size = size }) else None

    /// 切り出しの無い Sprite の Drawable。sourceRect 付きは絵の寸法が要るので止まる —
    /// 切り出す絵は `Render.drawWith(textureInfoOf)` で描く（toDrawablesAtlas が UV と大きさを解く）。
    pub def spriteDrawable(texture: String, tint: Color, alpha: Float64, scale: Vec2.Vec2,
                       rotation: Float64, centered: Bool, flipH: Bool, flipV: Bool,
                       sourceRect: Option[Rect2.Rect2], zIndex: Int32, blend: DrawCmd.BlendMode,
                       maskPolys: List[List[Vec2.Vec2]], squashY: Float64, pos: Vec2.Vec2): GameEngine.Drawable =
        match sourceRect {
            case Some(_) => bug!("Render: sourceRect needs the texture size — draw with Render.drawWith(textureInfoOf), or pass sourceRect=None")
            case None    =>
                squashedOrSame(squashY, DrawCmd.fromParts(
                  texture,
                  pos,
                  {x = scale#x * flipSign(flipH), y = scale#y * flipSign(flipV)},
                  radiansOf(rotation),
                  tint,
                  alpha,
                  centered,
                  {x = 0.0, y = 0.0},
                  {x = 1.0, y = 1.0},
                  zIndex,
                  None,
                  None,
                  blend,
                  maskPolys))
        }

    /// region つき Sprite の Drawable。UV は region を絵の寸法 info で割った値、大きさは「切り出した矩形 × scale」
    /// （info が無ければ絵の全体 × scale）。
    def regionSpriteDrawable(texture: String, tint: Color, alpha: Float64, scale: Vec2.Vec2,
                             rotation: Float64, centered: Bool, flipH: Bool, flipV: Bool,
                             sourceRect: Option[Rect2.Rect2], zIndex: Int32, blend: DrawCmd.BlendMode,
                             maskPolys: List[List[Vec2.Vec2]], squashY: Float64,
                             info: Option[GameEngine.TextureInfo], pos: Vec2.Vec2): GameEngine.Drawable =
        let (uvOff, uvScl) = regionUv(sourceRect, info);
        let shown = sourceScale(scale, sourceRect, info);
        squashedOrSame(squashY, DrawCmd.fromParts(
           texture, pos,
           {x = shown#x * flipSign(flipH), y = shown#y * flipSign(flipV)},
           radiansOf(rotation), tint, alpha, centered,
           uvOff, uvScl, zIndex, None,
           None, blend, maskPolys))

    /// squashY が 1.0 でない時だけ Drawable に載せる。
    // WhyNot: 1.0 でも withSquashY を通さない — つぶさない絵（ほぼ全部）が 1 個ごとに Drawable をもう 1 個作る。
    pub def squashedOrSame(squashY: Float64, d: GameEngine.Drawable): GameEngine.Drawable =
        if (squashY == 1.0) d else DrawCmd.withSquashY(squashY, d)

    def flipSign(b: Bool): Float64 = if (b) -1.0 else 1.0

    /// 回転数（1 周 = 1.0）→ 描画命令のラジアン。単位の境目はここ 1 か所だけ。
    def radiansOf(turns: Float64): Float64 = Num.tau() * turns

    pub def textDrawables(content: String, fontAtlas: FontAtlas, fontSize: Float64,
                      tint: Color, alpha: Float64, rotation: Float64, zIndex: Int32,
                      wrapWidth: Option[Float64], pos: Vec2.Vec2): List[GameEngine.Drawable] =
        // engine の public 純粋射影に委譲。文字色（SDF 描画では color がそのまま文字色）と
        // zIndex は Text の visual に 1 回だけ書き込む — 出来上がった列を withTintAndZIndex で
        // map し直すと、文字 1 字につき捨てる Drawable が 1 個ずつ増えるため。
        let ds = Text.toDrawables(
            Text.make(content, fontAtlas, fontSize)
                |> Text.setWrapWidth(wrapWidth)
                |> Text.mapVisual(v -> v |> Visual.setColor(tint) |> Visual.setZIndex(zIndex)),
            pos);
        // 濃さは薄めた時だけ字ごとに書き直す（不透明の字は作り直さない）。
        let faded = if (alpha >= 1.0) ds else ds |> List.map(DrawCmd.withAlpha(alpha));
        if (rotation == 0.0) faded
        else faded |> List.map(turnGlyph(rotation, fontAtlas#textureSize, pos))

    /// 層を重ねた形 1 つの描画命令。
    pub def styledDrawables(s: { style = LayerStyle.LayerStyle, alpha = Float64, shape = Render.StyledShape, rotation = Float64, zIndex = Int32 },
                            pos: Vec2.Vec2): List[GameEngine.Drawable] = match s#shape {
        case Render.StyledShape.TextShape(t) =>
            let layers = { style = s#style, alpha = s#alpha, rotation = radiansOf(s#rotation) };
            let labelOf = text -> Text.make(text, t#fontAtlas, t#fontSize)
                |> Text.setWrapWidth(t#wrapWidth)
                |> Text.mapVisual(v -> v |> Visual.setColor(t#tint) |> Visual.setZIndex(s#zIndex));
            match t#pieces {
                case Nil => Text.toLayerDrawables(layers, labelOf(t#text), pos)
                case pieces => Text.toSpreadLayerDrawables(layers, List.map(p -> (labelOf(p#text), p#x), pieces), pos)
            }
    }

    /// 文字 1 つぶんの四角を、文字列の置き場所 pivot のまわりに回して置き直す。
    /// 描画側は四角を自分の中心で回すので、中心を公転させたうえで同じ角度を持たせると
    /// 文字列全体が 1 枚の板のように回る。グリフの四角の大きさは
    /// scale × アトラス辺長（Text.toDrawables がそう組んでいる）。
    def turnGlyph(t: Float64, textureSize: Float64, pivot: Vec2.Vec2,
                  d: GameEngine.Drawable): GameEngine.Drawable =
        let DrawCmd.Drawable.Drawable(_tex, px, py, sx, sy, _rot,
                                      _cr, _cg, _cb, _a, _cen,
                                      _uox, _uoy, _usx, _usy, _z,
                                      _style, _clip, _blend, _mask, _sq, _ly) = d;
        let size = { x = sx * textureSize, y = sy * textureSize };
        let half = Vec2.div(size, 2.0);
        let moved = Render.rotAbout(t, pivot, Vec2.add({x = px, y = py}, half));
        DrawCmd.withPositionAndRotation(Vec2.sub(moved, half), radiansOf(t), d)

    pub def boxDrawable(size: Vec2.Vec2, color: Color, alpha: Float64, rotation: Float64,
                    style: Option[GameEngine.BoxStyle], zIndex: Int32, blend: DrawCmd.BlendMode,
                    pos: Vec2.Vec2): GameEngine.Drawable =
        // texture=""・centered=false・position=左上・scale=ピクセルサイズ・style=Some で単色塗り。
        DrawCmd.fromParts(
          "",
          pos,
          size,
          radiansOf(rotation),
          color,
          alpha,
          false,
          {x = 0.0, y = 0.0},
          {x = 1.0, y = 1.0},
          zIndex,
          style,
          None,
          blend,
          Nil)
}
