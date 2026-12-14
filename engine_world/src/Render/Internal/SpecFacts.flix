// Render.Internal.SpecFacts — 面の Spec から求める値（texReads・texNames・paramNames・World/Normal を読むか）を、同じ Spec（同じ参照）につき 1 度だけ求めて持ち回る表と、
// それを使う drawShaders・missingShaderParams・shadersReadingWorld3d の中身。App は 1 コマに 1 枚作り（App.Internal.Paint.buildPainted）、
// resolvePassReads と全部の submitGpuItems で分け合い、引いた物を TileCache#specFacts で次のコマへ渡す。ゲームからは呼ばない（Render の中身）。
pub mod Render.Internal.SpecFacts {
    import java.lang.{Object => JObject}
    import java.util.IdentityHashMap

    /// 面の Spec 1 つから求める値。どれも Spec の中身だけで決まる（ShaderDoc の pub の関数と同じ答え）。
    pub type alias Facts = { texReads = List[(String, ShaderDoc.FilterMode)], texNames = List[String], paramNames = List[String], world3d = Bool }

    /// 前のコマに引いた (Spec, 答え) の列（次のコマの tableFrom に渡す）。
    pub type alias Carried = List[(ShaderDoc.Spec, Facts)]

    /// 1 コマの表。now = このコマに引いた物・before = 前のコマに引いた物（引いたら now へ写す）・used = now に入れた順の列（carry の答え）。
    /// WhyNot: Spec の中身を鍵にしない — 中身の比べ・ハッシュがそれだけで木を辿り、省きたい走査と同じだけ掛かる。鍵は不変の値の参照なので、同じ参照の答えは変わらない。
    /// WhyNot: before を前のコマの now のまま持ち越さない — 使わなくなった Spec を持ち続ける。今のコマに引いた物だけを渡すので、持つのは多くても 2 コマぶん。
    pub type alias Table = { now = IdentityHashMap[JObject, JObject], before = IdentityHashMap[JObject, JObject], used = Ref[Carried, Static] }

    /// 前のコマの覚えの無い表（値として持つ所・テスト）。1 回きりの呼び出しの中で引くなら freshIO を unsafe IO の塊の中で使う。
    pub def fresh(): Table = tableFrom(Nil)

    /// fresh の、効果のある形。1 回きりの入口（Render.drawShaders・missingShaderParams・shadersReadingWorld3d・PassReads.resolve）は
    /// unsafe IO の塊の中でこれを let に置き、同じ塊の中で使う。
    /// WhyNot: 1 回きりの入口で純粋な fresh() を let に置いて渡さない — 純粋な let は closure の中へ畳まれて、面ごとに空の表になりうる。
    pub def freshIO(): Table \ IO = tableFromIO(Nil)

    /// 前のコマに引いた carried から始める表。
    pub def tableFrom(carried: Carried): Table = unsafe IO { tableFromIO(carried) }

    def tableFromIO(carried: Carried): Table \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let before: IdentityHashMap[JObject, JObject] = new IdentityHashMap();
        List.forEach(e -> { let (spec, facts) = e; discard before.put(unchecked_cast(spec as JObject), unchecked_cast(facts as JObject)) }, carried);
        { now = new IdentityHashMap(), before = before, used = Ref.fresh(Static, Nil) }
    }

    /// このコマに引いた物（次のコマの tableFrom に渡す）。コマの最後の submitGpuItems の後で呼ぶ。
    pub def carry(table: Table): Carried \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(table#used)
    }

    /// spec の答え（表に無ければ求めて覚える）。
    pub def factsOf(table: Table, spec: ShaderDoc.Spec): Facts = unsafe { IO, Read[Global], Write[Global] } {
        let key: JObject = unchecked_cast(spec as JObject);
        if (table#now.containsKey(key)) unchecked_cast(table#now.get(key) as Facts)
        else {
            let facts = if (table#before.containsKey(key)) unchecked_cast(table#before.get(key) as Facts) else factsIn(spec);
            discard table#now.put(key, unchecked_cast(facts as JObject));
            Ref.put((spec, facts) :: Ref.get(table#used), table#used);
            facts
        }
    }

    /// spec の答えを求める（ShaderDoc.texReads・texNames・paramNames・usesWorld3d と同じ答え）。
    def factsIn(spec: ShaderDoc.Spec): Facts =
        let texReads = ShaderDoc.texReads(spec);
        { texReads = texReads, texNames = texReads |> List.map(fst) |> List.distinct,
          paramNames = ShaderDoc.paramNames(spec), world3d = ShaderDoc.usesWorld3d(spec) }

    /// Render.drawShaders の中身（説明はそちら）。答えは table から引く。
    pub def drawShadersWith(table: Table, programOf: ShaderDoc.Spec -> GpuHandle.ShaderProgram \ ef,
                            items: List[Render.PlacedItem]): List[DrawCmd.SurfaceRenderCmd] \ ef =
        drawShadersBy(specs -> List.map(factsOf(table), specs), programOf, items)

    /// 1 回きりの表で specs の答えを並べる（Render.drawShaders の道）。
    pub def factsOnce(specs: List[ShaderDoc.Spec]): List[Facts] = unsafe IO {
        let table = freshIO();
        List.map(factsOf(table), specs)
    }

    /// 面の Shader を拾い、その Spec の列の答えを factsFor で 1 回に求めてから描画依頼を作る。
    pub def drawShadersBy(factsFor: List[ShaderDoc.Spec] -> List[Facts], programOf: ShaderDoc.Spec -> GpuHandle.ShaderProgram \ ef,
                          items: List[Render.PlacedItem]): List[DrawCmd.SurfaceRenderCmd] \ ef =
        let surfaces = items |> List.filterMap(placed -> {
            let leaf = match placed#item {
                case Render.Item.Clipped(_) => fst(Render.unwrapClip(placed#item, None))
                // catch-all-ok: 種類ごとの腕を並べない — ここは Clipped を剥がすだけで、種類の見分けは asShader が全腕で持つ。
                case other                  => other
            };
            Render.asShader(leaf) |> Option.map(s -> (placed, s))
        });
        List.zip(surfaces, factsFor(List.map(ps -> snd(ps)#spec, surfaces))) |> List.map(sf -> {
            let ((placed, s), facts) = sf;
            // 位置は placed#at（カメラの平行移動＋ズームを済ませた点）、大きさは scaled 済みの rect#size から取る — HUD/画面固定（カメラ無しなら at は
            // rect#position のまま）は不変で、withCamera 下だけワールドの矩形が追従する。mask も rect 左上相対 + at にして画面座標にする。
            { program = programOf(s#spec),
              texReads = facts#texReads,
              rect = { position = placed#at, size = s#rect#size },
              mask = s#mask |> List.map(poly -> poly |> List.map(v -> Vec2.add(placed#at, v))),
              time = s#t, zIndex = s#zIndex, blend = s#blend, alpha = s#alpha,
              params = facts#paramNames |> List.map(n -> Map.getWithDefault(n, 0.0, s#params)) }
        })

    /// Render.shadersReadingWorld3d の中身（説明はそちら）。
    pub def world3dReadersWith(table: Table, items: List[Render.PlacedItem]): List[String] =
        items |> List.filterMap(placed -> {
            let (leaf, _clip) = Render.unwrapClip(placed#item, None);
            match Render.asShader(leaf) {
                case Some(s) if factsOf(table, s#spec)#world3d => Some(s#spec#name)
                case _                                         => None
            }
        }) |> List.distinct

    /// Render.missingShaderParams の中身（説明はそちら）。
    pub def missingParamsWith(table: Table, items: List[Render.PlacedItem]): List[(String, String)] =
        items |> List.flatMap(placed -> {
            let (leaf, _clip) = Render.unwrapClip(placed#item, None);
            match Render.asShader(leaf) {
                case Some(s) => factsOf(table, s#spec)#paramNames
                    |> List.filterMap(n -> if (Map.memberOf(n, s#params)) None else Some((s#spec#name, n)))
                case None => Nil
            }
        }) |> List.distinct
}
