// Render.Internal.Inspect — Render の 描く物を調べる側（glyphFingerprint・assetNames・shaderSurfaces・withoutShaders・drawScenes3d など）（Render の中身・ゲームからは Render の pub 越しに呼ぶ。型と doc は Render に置く）。
pub mod Render.Internal.Inspect {

    pub def glyphFingerprint(items: List[Render.PlacedItem]): Int64 =
        items |> List.foldLeft((acc, placed) -> {
            let leaf = match placed#item {
                case Render.Item.Clipped(_) => fst(Render.unwrapClip(placed#item, None))
                // catch-all-ok: 種類ごとの腕を並べない — ここは Clipped を剥がすだけで、種類の見分けは下の match が全腕で持つ。
                case other           => other
            };
            match leaf {
                case Render.Item.Text(t) => textFingerprint(acc, t#fontAtlas#textureName, t#text)
                case Render.Item.Styled(s) =>
                    let Render.StyledShape.TextShape(t) = s#shape;
                    textFingerprint(acc, t#fontAtlas#textureName, t#text)
                case Render.Item.Sprite(_) => acc
                case Render.Item.Box(_) => acc
                case Render.Item.Poly(_) => acc
                case Render.Item.Shader(_) => acc
                case Render.Item.Scene3d(_) => acc
                case Render.Item.MultiMesh2d(_) => acc
                case Render.Item.Clipped(_) => bug!("Render.glyphFingerprint: unwrapClip が Clipped を剥がすのでここには届かない")
            }
        }, -3750763034362895579i64)

    def textFingerprint(acc: Int64, textureName: String, text: String): Int64 =
        text |> String.toList |> List.foldLeft((inner, ch) -> {
            let cp = TextLayout.charToCodePoint(ch);
            inner * 1099511628211i64 + Int32.toInt64(cp)
        }, acc * 1099511628211i64 + Int32.toInt64(Hash.hash(textureName)))

    pub def assetNames(items: List[Render.PlacedItem]): Set[String] = unsafe IO {
        let texNamesOf = Render.specTable();
        items |> List.foldLeft((acc, placed) -> match Render.unwrapClip(placed#item, None) {
            case (Render.Item.Sprite(s), _) => Set.insert(s#texture, acc)
            case (Render.Item.Poly(p), _)   => p#texture |> Option.map(t -> Set.insert(t#name, acc)) |> Option.getWithDefault(acc)
            case (Render.Item.Text(t), _)   => Set.insert(t#fontAtlas#textureName, acc)
            case (Render.Item.Styled(s), _) =>
                let Render.StyledShape.TextShape(t) = s#shape;
                Set.insert(t#fontAtlas#textureName, acc)
            case (Render.Item.Shader(s), _) => List.foldLeft((names, n) -> Set.insert(n, names), acc, Render.cachedBySpec(texNamesOf, ShaderDoc.texNames, s#spec))
            case (Render.Item.MultiMesh2d(g), _) => Set.insert(Render.Internal.MultiMeshItem.textureOf(g), acc)
            case (Render.Item.Box(_), _)     => acc
            case (Render.Item.Scene3d(_), _) => acc
            case (Render.Item.Clipped(_), _) => bug!("Render.assetNames: unwrapClip が Clipped を剥がすのでここには届かない")
        }, Set.empty())
    }

    pub def missingGlyphs(items: List[Render.PlacedItem]): Map[String, Set[Int32]] =
        items |> List.foldLeft((acc, placed) -> {
            let (leaf, _clip) = Render.unwrapClip(placed#item, None);
            match leaf {
                case Render.Item.Text(t) => withMissing(t#fontAtlas, t#text, acc)
                case Render.Item.Styled(s) =>
                    let Render.StyledShape.TextShape(t) = s#shape;
                    withMissing(t#fontAtlas, t#text, acc)
                case Render.Item.Sprite(_) => acc
                case Render.Item.Box(_) => acc
                case Render.Item.Poly(_) => acc
                case Render.Item.Shader(_) => acc
                case Render.Item.Scene3d(_) => acc
                case Render.Item.MultiMesh2d(_) => acc
                case Render.Item.Clipped(_) => bug!("Render.missingGlyphs: unwrapClip が Clipped を剥がすのでここには届かない")
            }
        }, Map.empty())

    /// text の字のうち atlas に無い字を acc へ足す。
    def withMissing(atlas: FontAtlas, text: String, acc: Map[String, Set[Int32]]): Map[String, Set[Int32]] =
        if (not hasMissingGlyph(atlas, text, 0, String.length(text))) acc
        else {
            let missing = text |> String.toList |> List.filterMap(ch -> {
                let cp = TextLayout.charToCodePoint(ch);
                // 改行は字ではない（レイアウトの区切り）。
                if (cp == 10 or Map.memberOf(cp, atlas#glyphs)) None else Some(cp)
            });
            let had = Map.get(atlas#textureName, acc) |> Option.getWithDefault(Set.empty());
            Map.insert(atlas#textureName, Set.union(had, List.toSet(missing)), acc)
        }

    // 先に字の列を作らずに見る — 欠けた字はたいてい無く、毎コマすべての字の列を作って捨てることになるため。
    def hasMissingGlyph(atlas: FontAtlas, text: String, i: Int32, n: Int32): Bool =
        if (i >= n) false
        else {
            let cp = TextLayout.charToCodePoint(String.charAt(i, text));
            if (cp != 10 and not Map.memberOf(cp, atlas#glyphs)) true
            else hasMissingGlyph(atlas, text, i + 1, n)
        }

    pub def shaderSurfaces(items: List[Render.PlacedItem]): List[Render.ShaderSurface] =
        items |> List.filterMap(placed -> {
            let (leaf, _clip) = Render.unwrapClip(placed#item, None);
            match Render.asShader(leaf) {
                case Some(s) =>
                    Some({ rect = { position = placed#at, size = s#rect#size },
                           spec = ShaderDoc.Internal.bindRectSize(s#rect#size, ShaderDoc.bindParams(s#params, foldAlpha(s#alpha, s#spec))), time = s#t,
                           mask = s#mask |> List.map(poly ->
                               poly |> List.map(v -> Vec2.add(placed#at, v))),
                           zIndex = s#zIndex, blend = s#blend })
                case None => None
            }
        })

    /// GL の無い道へ渡す Spec: 面の濃さを場の alpha への掛け算に畳む（1.0 ならそのまま）。
    /// CPU はシェーダーを作らないので、Spec が毎コマ違っても重くならない。GL は uAlpha で同じ式（clamp(場の alpha × 濃さ)）になる。
    def foldAlpha(k: Float64, spec: ShaderDoc.Spec): ShaderDoc.Spec =
        if (k == 1.0) spec
        else match spec#out {
            case ShaderDoc.Out.Fill(fill) =>
                { out = ShaderDoc.Out.Fill({ alpha = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul,
                        a = fill#alpha, b = ShaderDoc.Field.Const(k) }) | fill }) | spec }
        }

    pub def surfaceZShared(items: List[Render.PlacedItem]): List[Int32] =
        let (_, _, shared) = items |> List.foldLeft((acc, placed) -> {
            let (surfaceZs, sceneZs, found) = acc;
            let (leaf, _clip) = Render.unwrapClip(placed#item, None);
            let z = Render.zOf(leaf);
            match leaf {
                case Render.Item.Shader(_)  =>
                    (Set.insert(z, surfaceZs), sceneZs, if (Set.memberOf(z, sceneZs)) Set.insert(z, found) else found)
                case Render.Item.Scene3d(_) =>
                    (surfaceZs, Set.insert(z, sceneZs), if (Set.memberOf(z, surfaceZs)) Set.insert(z, found) else found)
                case Render.Item.Sprite(_)      => markIfShared(z, surfaceZs, sceneZs, found, acc)
                case Render.Item.Box(_)         => markIfShared(z, surfaceZs, sceneZs, found, acc)
                case Render.Item.Text(_)        => markIfShared(z, surfaceZs, sceneZs, found, acc)
                case Render.Item.Styled(_) => markIfShared(z, surfaceZs, sceneZs, found, acc)
                case Render.Item.Poly(_)        => markIfShared(z, surfaceZs, sceneZs, found, acc)
                case Render.Item.MultiMesh2d(_) => markIfShared(z, surfaceZs, sceneZs, found, acc)
                case Render.Item.Clipped(_)     => bug!("Render.surfaceZShared: unwrapClip が Clipped を剥がすのでここには届かない")
            }
        }, ((Set.empty(): Set[Int32]), (Set.empty(): Set[Int32]), (Set.empty(): Set[Int32])));
        Set.toList(shared)

    /// 面でも場面でもない物の z が、面か場面の z と同じなら found へ足す（同じなら acc のまま）。
    def markIfShared(z: Int32, surfaceZs: Set[Int32], sceneZs: Set[Int32], found: Set[Int32],
                     acc: (Set[Int32], Set[Int32], Set[Int32])): (Set[Int32], Set[Int32], Set[Int32]) =
        if (Set.memberOf(z, surfaceZs) or Set.memberOf(z, sceneZs)) (surfaceZs, sceneZs, Set.insert(z, found)) else acc

    pub def withoutShaders(items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        items |> List.filter(placed -> {
            let (leaf, _clip) = Render.unwrapClip(placed#item, None);
            Option.isEmpty(Render.asShader(leaf))
        })

    pub def drawScenes3d(items: List[Render.PlacedItem]): List[Scene3d.RenderCmd] =
        items |> List.filterMap(placed -> match placed#item {
            case Render.Item.Scene3d(sc) => Some({ at = placed#at, clip = None, scene = sc })
            case Render.Item.MultiMesh2d(_) => None
            case Render.Item.Clipped(_)  =>
                let (leaf, clip) = Render.unwrapClip(placed#item, None);
                Render.asScene3d(leaf) |> Option.map(sc -> { at = placed#at, clip = clip, scene = sc })
            // catch-all-ok: Clipped 以外の種類の腕を並べない — 外側が見るのは「clip なしの Scene3d」と「Clipped（下で剥がして asScene3d が全腕で見る）」だけ。
            case _                => None
        })

    pub def withoutScenes3d(items: List[Render.PlacedItem]): List[Render.PlacedItem] =
        items |> List.filter(placed -> {
            let (leaf, _clip) = Render.unwrapClip(placed#item, None);
            Option.isEmpty(Render.asScene3d(leaf))
        })
}
