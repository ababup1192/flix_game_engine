// App.Internal.Paint — World を 1 コマの絵にして描き手へ渡す所: カメラの確定・View と HUD の合成・タイル層と静的層・Pass・Shader 面と 3D の場面の振り分け・字の用意・絵の値段の知らせ。
// ゲームからは呼ばない（App の中身。ゲームの src・test で App.Internal. を書くと lint が止める）。
pub mod App.Internal.Paint {
    import java.lang.System

    /// withFonts で宣言された名前を先に全部引いておき、名前 → アトラスの純粋な引き当てを作る。
    /// view は純粋（ef）なので、その場で getFontAtlas を呼べない — ここで先に解いておく。
    /// 宣言していない名前は既定フォントへ落とす（字が消えるより既定で出るほうがよい）。
    def fontResolver(fonts: List[String], dflt: FontAtlas, warnOnce: WarnSink.WarnSink): (String -> FontAtlas) \ Platform.GpuResources =
        let table = fonts |> List.foldLeft((acc, n) ->
            Map.insert(n, Platform.GpuResources.getFontAtlas(n), acc),
            (Map.empty(): Map[String, FontAtlas]));
        name -> match Map.get(name, table) {
            case Some(atlas) => atlas
            case None if name == "default" => dflt
            case None => WarnSink.warnThen(warnOnce,
                Log.fellBackLine("font", "ctx#fontOf(\"${name}\")", "既定の書体", "App.withFonts に宣言が無い"), dflt)
        }

    /// withUi の画面が字の幅を測る表を、書き出し（ブラウザ版）から読んでおく。
    pub def prepareUi(app: App[w, ef]): Unit \ Fs.FileRead + IO =
        match App.Internal.RecFields.lookOf(App.rec(app))#ui {
            case None => ()
            case Some(UiHost.Screen.Screen(fns)) => (fns#prepare)()
        }

    /// fontNamesOf と同じ。withUi の画面が無い App では空。
    pub def uiFontNamesOf(app: App[w, ef], world: w): List[String] \ ef =
        if (Option.isEmpty(App.Internal.RecFields.lookOf(App.rec(app))#ui)) Nil else fontNamesOf(app, world)

    /// この World の 1 コマで名前から引ける書体: withFonts の宣言と、withUi の画面のテーマが使う名前。
    pub def fontNamesOf(app: App[w, ef], world: w): List[String] \ ef =
        let look = App.Internal.RecFields.lookOf(App.rec(app));
        match look#ui {
            case None => App.rec(app)#fonts
            case Some(UiHost.Screen.Screen(fns)) =>
                List.append(App.rec(app)#fonts, (fns#atlasNames)(UiHost.themeOf(look#uiTheme, fns, world)))
        }

    /// 絵を組む関数。view が無くても withUi の画面があれば、空の絵として組む。
    pub def viewOf(r: App.Rec[w, ef]): Option[(App.ViewCtx, w) -> List[Render.PlacedItem] \ ef] =
        let look = App.Internal.RecFields.lookOf(r);
        match look#view {
            case Some(v) => Some(App.Internal.RecFields.viewFnOf(v))
            case None => if (Option.isEmpty(look#ui)) None else Some((_, _) -> checked_ecast(Nil))
        }

    /// world から画面に出す絵一式を組む（実機の字のフォントで buildSceneItems）。diagnostics は前のフレームの診断で、
    /// view・hudView・視差レイヤの ViewCtx#diagnostics に入る。F8 スクラブ中は「表示中の瞬間」の World を渡すこと — 現在の world を
    /// 渡すと絵は過去・カメラは現在のズレた画面になり、注釈の当たり判定も全部ずれる。
    pub def sceneItems(app: App[w, ef], design: Vec2.Vec2, display: Display.Display, atlas: FontAtlas, warnOnce: WarnSink.WarnSink,
                       diagnostics: Option[FrameDiagnostics.Diagnostics], session: UiHost.UiSession, world: w,
                       toItems: (App.ViewCtx, w) -> List[Render.PlacedItem] \ ef):
            List[Render.PlacedItem] \ (ef + Platform.GpuResources) =
        let base = baseCtxWith(fontNamesOf(app, world), design, display, atlas, warnOnce, diagnostics);
        let layers = sceneLayers(app, design, base, session, world, toItems);
        List.append(layers#world, layers#hud)

    /// このコマの View に渡す進み具合: 前のコマに描き手が返した値。宣言の key がそれと違えば（最初のコマ・key が替わったコマ）まだ済んでいない値。
    // WhyNot: key が替わったコマに前の値を渡さない — 前の宣言の「済んだ」を見て集まりを載せると、そのコマで全部作って止まる。
    def progressFor(app: App[w, ef], tileCache: TileCache, world: w): Scene3d.PreloadProgress =
        let (key, progress) = tileCache#preload3d;
        match preloadCmd(app, tileCache#gen, world) {
            case Some(cmd) if Some(cmd#key) != key => { done = 0, total = 1 }
            case _                                 => progress
        }

    /// view・hudView に渡す ViewCtx の元（visible は層ごとに置き換わる）。
    def baseCtx(app: App[w, ef], design: Vec2.Vec2, display: Display.Display, atlas: FontAtlas, warnOnce: WarnSink.WarnSink,
                diagnostics: Option[FrameDiagnostics.Diagnostics]): App.ViewCtx \ Platform.GpuResources =
        baseCtxWith(App.rec(app)#fonts, design, display, atlas, warnOnce, diagnostics)

    // WhyNot: baseCtx の本体に ViewCtx の組み立てを書かない — World の型ごとに ViewCtx の大きな型の木ごと作り直される。
    def baseCtxWith(fonts: List[String], design: Vec2.Vec2, display: Display.Display, atlas: FontAtlas, warnOnce: WarnSink.WarnSink,
                    diagnostics: Option[FrameDiagnostics.Diagnostics]): App.ViewCtx \ Platform.GpuResources =
        { atlas = atlas, fontOf = fontResolver(fonts, atlas, warnOnce),
          visible = App.visibleOf(None, 1.0, design), warnOnce = warnOnce, diagnostics = diagnostics, display = display, preload3d = Scene3d.noPreload(), fixedAlpha = 0.0, physicsAlpha = 0.0 }

    /// 見えている矩形だけを置き換えた ViewCtx。
    // WhyNot: 多相な def の中で { visible = .. | base } と書かない — 理由は baseCtxWith と同じ。
    def ctxAt(base: App.ViewCtx, visible: Rect2.Rect2): App.ViewCtx = { visible = visible | base }

    def uiCtxOf(base: App.ViewCtx, visible: Rect2.Rect2): UiHost.Ctx =
        { atlas = base#atlas, fontOf = base#fontOf, visible = visible, display = base#display, warnOnce = base#warnOnce }

    /// look の値と 3D の用意の進みを入れた ViewCtx。
    def ctxWithLook(base: App.ViewCtx, preload3d: Scene3d.PreloadProgress, look: Look): App.ViewCtx =
        { preload3d = preload3d, fixedAlpha = look#fixedAlpha, physicsAlpha = look#physicsAlpha | base }

    /// view・視差レイヤの絵に camera を掛けた物（world）と、HUD の範囲へ持ち上げた hudView の絵（hud）。
    /// base の visible は層ごとに見えている矩形へ置き換わり、ほかの欄（字・知らせ・診断）はどの層にも同じ値で渡る。
    pub def sceneLayers(app: App[w, ef], design: Vec2.Vec2, base: App.ViewCtx, session: UiHost.UiSession, world: w,
                        toItems: (App.ViewCtx, w) -> List[Render.PlacedItem] \ ef): { world = List[Render.PlacedItem], hud = List[Render.PlacedItem] } \ ef =
        let r = App.rec(app);
        let (center, z) = resolvedCamera(r, world, design);
        let hud = match App.Internal.RecFields.lookOf(r)#hudView {
            case None    => Nil
            // HUD は画面固定なので、見えている矩形は常に design 全体（原点起点）で zoom も掛けない。
            case Some(h) => App.Internal.RecFields.viewFnOf(h)(ctxAt(base, App.visibleOf(None, 1.0, design)), world)
        };
        // 視差レイヤ: 見かけの center（parallaxCenter）で culling も合成も行う。hud は混ぜない。
        let layers = App.Internal.RecFields.lookOf(r)#parallaxLayers |> List.flatMap(fl -> {
            let (factor, lview) = fl;
            let lcenter = Option.map(c -> CameraRig.parallaxCenter(factor, c, design = design), center);
            App.composeScene(lcenter, z, design, { world = App.Internal.RecFields.viewFnOf(lview)(ctxAt(base, App.visibleOf(lcenter, z, design)), world), hud = Nil })
        });
        let screen = match App.Internal.RecFields.lookOf(r)#ui {
            case None => Nil
            case Some(UiHost.Screen.Screen(fns)) =>
                let look = App.Internal.RecFields.lookOf(r);
                (fns#draw)(UiHost.themeOf(look#uiTheme, fns, world), uiCtxOf(base, App.visibleOf(None, 1.0, design)), session, world)
        };
        let ctx = ctxAt(base, App.visibleOf(center, z, design));
        { world = List.append(layers, App.composeScene(center, z, design, { world = toItems(ctx, world), hud = Nil })),
          hud = App.composeScene(None, 1.0, design, { world = Nil, hud = List.append(hud, screen) }) }

    /// withUi の画面の絵と、鍵の付いた部品の矩形。画面が無ければ空。
    pub def uiParts(app: App[w, ef], design: Vec2.Vec2, base: App.ViewCtx, session: UiHost.UiSession, world: w):
            { items = List[Render.PlacedItem], rects = List[(Ui.Key, Rect2.Rect2)] } \ ef =
        let look = App.Internal.RecFields.lookOf(App.rec(app));
        match look#ui {
            case None => { items = Nil, rects = Nil }
            case Some(UiHost.Screen.Screen(fns)) =>
                let theme = UiHost.themeOf(look#uiTheme, fns, world);
                let ctx = uiCtxOf(base, App.visibleOf(None, 1.0, design));
                { items = (fns#draw)(theme, ctx, session, world), rects = (fns#rectsOf)(theme, ctx, session, world) }
        }

    /// 続けて描くコマの UI の動きを、コマの順に先に決める。描く順がコマの順でない描き出し（動画）が塗る前に呼ぶ。
    /// frames の session は番号（frame）を持ち、番号は続き。Bool = 描くコマ（ほかは順に進めるだけで控えない）。
    /// 塗り終わったら frames を Nil にしてもう一度呼び、控えを空にする。
    pub def recordUiMotion(app: App[w, ef], design: Vec2.Vec2, frames: List[(w, UiHost.UiSession, Bool)]): Unit \ ef + IO =
        let look = App.Internal.RecFields.lookOf(App.rec(app));
        match look#ui {
            case None => checked_ecast(())
            case Some(UiHost.Screen.Screen(fns)) =>
                (fns#record)(design, Display.desktop(design)#sizeClass, List.map(frame -> {
                    let (world, session, isWanted) = frame;
                    (UiHost.themeOf(look#uiTheme, fns, world), session, world, isWanted)
                }, frames))
        }

    /// 1 コマの Pass の計画と画面の絵（App.buildFrame の中身）。withPostStack があれば world を後がけの Pass へ回し、
    /// 画面には後がけの面と HUD を置く。計画の名前が重なれば後がけを掛けずに 1 行知らせる。
    pub def buildFrame(app: App[w, ef], design: Vec2.Vec2, base: App.ViewCtx, session: UiHost.UiSession, world: w,
                    toItems: (App.ViewCtx, w) -> List[Render.PlacedItem] \ ef): FramePlan \ ef =
        buildFrameReusing(app, design, base, session, world, toItems, None)

    /// buildFrame の、前のコマの後がけの骨組み skeleton を使い回す形（実機の毎コマ）。FramePlan#skeleton が次のコマの skeleton。
    pub def buildFrameReusing(app: App[w, ef], design: Vec2.Vec2, base: App.ViewCtx, session: UiHost.UiSession, world: w,
                    toItems: (App.ViewCtx, w) -> List[Render.PlacedItem] \ ef, skeleton: Option[PostStack.Skeleton]): FramePlan \ ef =
        let r = App.rec(app);
        let layers = sceneLayers(app, design, base, session, world, toItems);
        let gamePlan = (App.Internal.RecFields.lookOf(r)#passes)(world);
        match App.Internal.RecFields.lookOf(r)#postStack {
            case None       => { plan = gamePlan, items = worldThenHud(layers#world, layers#hud), skeleton = skeleton }
            case Some(post) => App.Internal.RecFields.postStackFnOf(post)({ base = base, design = design, clear = App.Internal.RecFields.lookOf(r)#screenClear, world = world, layers = layers, plan = gamePlan, skeleton = skeleton })
        }

    /// View の絵の後ろに HUD の絵を並べた列。HUD が無ければ world をそのまま返す。
    // WhyNot: List.append(world, Nil) に任せない — append は l1 を裏返してから積み直すので、HUD の無いゲームでも
    //   毎コマ world の長さの cons を 2 列作る（2000 個で 1 コマ約 96 KB。plans の frame-alloc）。
    def worldThenHud(world: List[Render.PlacedItem], hud: List[Render.PlacedItem]): List[Render.PlacedItem] =
        if (List.isEmpty(hud)) world else List.append(world, hud)

    /// 1 コマの Pass の計画と画面の絵。
    /// skeleton = 次のコマへ持ち回す後がけの骨組み（後がけが無いコマは受け取った物のまま）。
    pub type alias FramePlan = { plan = Render.PassPlan, items = List[Render.PlacedItem], skeleton = Option[PostStack.Skeleton] }

    /// 後がけ（withPostStack）へ渡す 1 コマ。base = View の ViewCtx の元・clear = 画面の地の色・
    /// layers = camera を掛けた View の絵と HUD の絵（sceneLayers）・plan = withPassPlan の計画。
    pub type alias PostInput[w] = {
        base = App.ViewCtx, design = Vec2.Vec2, clear = Color, world = w,
        layers = { world = List[Render.PlacedItem], hud = List[Render.PlacedItem] }, plan = Render.PassPlan, skeleton = Option[PostStack.Skeleton]
    }

    // App の通常の描画ループから直接呼ぶと、エフェクトを使わない Web 版にも Pass の構築処理が残る。
    pub def applyPostStackParamsFor(stackOf: (Display.SizeClass, w) -> PostStack.Stack \ ef, paramsOf: w -> PostStack.PostParams \ ef, input: PostInput[w]): FramePlan \ ef =
        applyStack(stackOf(input#base#display#sizeClass, input#world), paramsOf(input#world), postFrameOf(input))

    /// PostInput から world を除いた物（applyStack を World の型ごとに写さない）。
    type alias PostFrame = { base = App.ViewCtx, design = Vec2.Vec2, clear = Color,
                             layers = { world = List[Render.PlacedItem], hud = List[Render.PlacedItem] }, plan = Render.PassPlan, skeleton = Option[PostStack.Skeleton] }

    def postFrameOf(input: PostInput[w]): PostFrame =
        { base = input#base, design = input#design, clear = input#clear, layers = input#layers, plan = input#plan, skeleton = input#skeleton }

    def applyStack(stack: PostStack.Stack, params: PostStack.PostParams, input: PostFrame): FramePlan =
        let base = input#base;
        let layers = input#layers;
        let gamePlan = input#plan;
        let scale = base#display#designScale * base#display#scaleFactor;
        let pixels = Vec2.v2(input#design#x * scale, input#design#y * scale);
        let built = PostStack.buildReusingAt(input#skeleton, base#display#sizeClass, pixels,
            { size = input#design, clear = PostStack.fieldsOf(stack)#background |> Option.getWithDefault(input#clear), world = layers#world }, stack, params);
        let reserved = gamePlan#passes |> List.filter(p -> String.startsWith(prefix = PostStack.reservedPrefix(), p#name))
            |> List.map(p -> "[post] withPassPlan の Pass '${p#name}' が ps_ で始まる（ps_ は PostStack の Pass。名前を替える）");
        let lines = List.append(built#issues |> List.map(issue -> "[post] ${PostStack.issueText(issue)}"), reserved);
        let planned = match Render.mergePassPlans(gamePlan, built#plan) {
            case Ok(plan)     => { plan = plan, items = built#present :: layers#hud, skeleton = Some(built#skeleton) }
            // 後がけを掛けない画面（View の絵 + HUD）は、名前が重なった時だけ組む。
            // WhyNot: let で先に組まない — 使うのはこの枝だけなのに、毎コマ world の長さの cons を作る。
            case Err(clashes) =>
                warnClashesThen(base#warnOnce, clashes, { plan = gamePlan, items = worldThenHud(layers#world, layers#hud), skeleton = Some(built#skeleton) })
        };
        WarnSink.warnAllThen(base#warnOnce, lines, planned)

    /// 重なった名前を 1 つずつ知らせて plain を返す。
    def warnClashesThen(warnOnce: WarnSink.WarnSink, clashes: List[Render.PassPlanIssue], plain: FramePlan): FramePlan =
        WarnSink.warnAllThen(warnOnce, clashes |> List.map(c -> "[post] withPassPlan の Pass と名前が重なる（${c}）— 後がけを掛けない"), plain)

    /// 作った絵の一覧（withSpriteAtlases の絵 + withGeneratedTextures の絵）の 1 コマぶん。
    /// 同じ名前が 2 つ来たら後の方だけを使う — 両方渡すと毎フレーム key が入れ替わり、
    /// 大きさが違えば 1 枚ずつ GPU に置き去りになる。空の画素の絵は載せない。
    pub def generatedTexturesIn(r: App.Rec[w, ef], world: w): List[App.GeneratedTexture] =
        let look = App.Internal.RecFields.lookOf(r);
        List.append(App.generatedOfAtlases((look#spriteAtlases)(world)), (look#generatedTextures)(world))
            |> List.foldLeft((acc, t) -> Map.insert(t#name, t, acc), Map.empty())
            |> Map.valuesOf
            |> List.filter(t -> t#image#width > 0 and t#image#height > 0)

    /// key が同じ名前のまま続けて変わったコマ数がここに届いたら、毎コマ画素を作り直していると知らせる。
    // WhyNot: 小さくしない — テーマ替えや面の切り替えで数コマ続けて変わるのは正常。大きくもしない — 気づくまで毎コマの上げ直しの費用を払い続ける。
    def rebuildWarnFrames(): Int32 = 30

    def changedRunOf(seen: Map[String, GeneratedSeen], t: App.GeneratedTexture): Int32 =
        match Map.get(t#name, seen) {
            case None    => 0
            case Some(s) => if (s#key == t#key) 0 else s#changedRun + 1
        }

    /// 今のコマの作った絵を描画部へ渡し（同じ key の間は何も起きない）、前のコマにあって今のコマに無い名前を捨てる。
    /// 返すのは次のコマへ持ち回す覚え。
    def syncGenerated(warnOnce: WarnSink.WarnSink, textures: List[App.GeneratedTexture],
                      seen: Map[String, GeneratedSeen]): Map[String, GeneratedSeen] \ Platform.GpuResources =
        let live = textures |> List.foldLeft((acc, t) -> Map.insert(t#name, t, acc), Map.empty());
        Map.forEach((name, _) -> if (Map.memberOf(name, live)) () else Platform.GpuResources.dropTexture(name), seen);
        Map.forEach((name, t) -> Platform.GpuResources.ensureTexture(name, t#key, t#image#width, t#image#height, t#image#argb), live);
        let lines = live |> Map.toList |> List.filter(entry -> changedRunOf(seen, snd(entry)) == rebuildWarnFrames()) |> List.map(entry -> {
            let name = fst(entry);
            "[withGeneratedTextures] 絵 '${name}' の key が ${Int32.toString(rebuildWarnFrames())} コマ続けて変わっている — 毎コマ画素を作り直して GPU へ上げ直していないか（画素は World か Resources に作り置きする）"
        });
        WarnSink.warnAllThen(warnOnce, lines, live |> Map.map(t -> { key = t#key, changedRun = changedRunOf(seen, t) }))

    /// debug 有効時だけ、画面右上に小さく fps を出す絵を組む（無効なら空 = 本番に一切出ない）。
    /// fps 表示は withView を使うゲームのみ（view = None の自前描画ゲームには出ない）—
    /// renderFrame が App の絵を描かない構成では、ここで組んでも捨てられるだけなので組まない。
    /// 字はゲームのフォントではなく組み込みフォントで出す — ゲームごとにフォント名が違い、
    /// 特定の名前を当てにすると名前が違うゲームで fps 表示が出せなくなる。
    pub def fpsOverlayOf(r: App.Rec[w, ef], design: Vec2.Vec2, anno: Annotate.State): List[Render.PlacedItem] \ Platform.GpuResources =
        if (not r#debug or Option.isEmpty(viewOf(r))) Nil
        else {
            let atlas = Platform.GpuResources.getFontAtlas(BootFont.name());
            // 組み込みフォントはドット絵なので、作った大きさの等倍で出す。
            Annotate.fpsItems(atlas, atlas#fontSize, design, Annotate.fpsOf(anno))
        }

    /// App が待っている間の表示（withLoadingIndicator の答え）。待っていなければ空。Custom はゲームの View と同じ ViewCtx で、待ちの間は毎コマ呼ぶ。
    pub def loadingOverlayOf(app: App[w, ef], warnOnce: WarnSink.WarnSink, design: Vec2.Vec2, display: Display.Display,
                             wait: Option[LoadProgress.LoadWait], ripple: Option[Vec2.Vec2]): List[Render.PlacedItem] \ Platform.GpuResources =
        match (App.Internal.RecFields.loadingOf(App.rec(app))#loadingIndicator, wait) {
            case (_, None)                                   => Nil
            case (App.LoadingIndicator.Hidden, _)            => Nil
            case (App.LoadingIndicator.Default, Some(lw))    => App.Internal.LoadingView.itemsOf(design, lw, ripple)
            case (App.LoadingIndicator.Custom(f), Some(lw))  =>
                f(baseCtx(app, design, display, Platform.GpuResources.getFontAtlas("default"), warnOnce, None), lw)
        }

    /// 静的レイヤーを通常の動的アイテムとして描くための PlacedItem 列（F8 のズーム・パン中と、注釈の書き出し）。
    /// 全部の層の items（ワールド座標・並びの順に繋ぐ）に主 view と同じ camera（resolvedCamera → composeScene）を掛けて、
    /// 動的な絵と重なり順・位置を揃える。静的レイヤーが無ければ空。
    pub def staticPausedItems(app: App[w, ef], design: Vec2.Vec2, world: w): List[Render.PlacedItem] \ ef =
        let r = App.rec(app);
        match App.Internal.RecFields.lookOf(r)#staticLayers {
            case None    => Nil
            case Some(f) =>
                let (center, z) = resolvedCamera(r, world, design);
                let items = f(world) |> List.flatMap(spec -> (spec#items)());
                App.composeScene(center, z, design, { world = items, hud = Nil })
        }

    /// 静的レイヤー（withStaticLayers）を、この World の camera から解決した描画依頼の並びにする。
    /// id・key と polys（items → Render.draw の多角形チャンネル）はエンジンがキャッシュに使い、
    /// viewOffset/viewScale/halfDesign は動的な絵と同じ camera 値（resolvedCamera）から出すので、
    /// 静的な絵と動的な絵の視点は 1px もずれない。カメラ無しなら恒等（world 座標そのまま）。
    /// polys は items（純粋）だけを包むので、キャッシュヒット時に呼ばれても副作用は無い。
    /// 同じ id が 2 度あれば warnOnce で知らせる。
    // WhyNot: renderFrame へインライン展開させない — renderFrame を run で包むテストの閉包が JVM の 1 メソッドの上限（64KB）を超える。
    @DontInline
    def staticLayerCmds(app: App[w, ef], warnOnce: WarnSink.WarnSink, design: Vec2.Vec2, world: w): List[GameEngine.StaticLayerCmd] \ ef =
        let r = App.rec(app);
        match App.Internal.RecFields.lookOf(r)#staticLayers {
            case None    => Nil
            case Some(f) =>
                let specs = noteDuplicateStaticIds(warnOnce, f(world));
                let (center, z) = resolvedCamera(r, world, design);
                staticCmdsAt(center, z, design, specs)
        }

    /// 静的レイヤーの宣言を、解決した camera（中心と zoom）での描画依頼の並びにする。
    // WhyNot: staticLayerCmds の本体に置かない — World の型に依らないのに、World の型ごとに作り直される。
    def staticCmdsAt(center: Option[Vec2.Vec2], z: Float64, design: Vec2.Vec2, specs: List[App.StaticLayerSpec]): List[GameEngine.StaticLayerCmd] =
                let (viewOffset, viewScale, halfDesign) = match center {
                    case Some(c) => (c, { x = z, y = z }, Vec2.div(design, 2.0))
                    case None    => (Vec2.zero(), { x = 1.0, y = 1.0 }, Vec2.zero())
                };
                specs |> List.map(spec -> {
                    let items = spec#items;
                    { id = spec#id, key = spec#key,
                      // 箱で組んだ絵（ドット絵の走りなど）も生成できるよう、飾りの無い箱は
                      // 多角形へ直してから渡す — 静的層が生成するのは多角形チャンネルだけ。
                      polys = () -> {
                          // 群れ（MultiMesh2d）は多角形ではないので外す（Render.draw の Drawable は捨てる列で、切り出しつきは止まるため）。
                          // Sprite も外す（切り出し・fit つきは寸法を引かない Render.draw が止まるため）。
                          let (kept, groups, sprites) = Render.Internal.Extract.withoutGroupsAndSprites(Render.boxesAsPolys(items()));
                          let (_, polys) = Render.draw(kept);
                          // 絵つきは焼けず（RenderStatic.bake が外す）、サンクは作り直しの時だけ呼ばれるので 1 回だけ知らせる。
                          let skipped = List.count(pc -> not Option.isEmpty(pc#texture), polys);
                          let skippedPolys = if (skipped == 0) polys
                              else Log.warnThen("static layer ${spec#id}: 絵つきの多角形 ${Int32.toString(skipped)} 個は静的層に焼けないので描かれない（動的な Item で置く）", polys);
                          let skippedGroups = if (groups == 0) skippedPolys
                              else Log.warnThen("static layer ${spec#id}: 群れ（MultiMesh2d）${Int32.toString(groups)} 個は静的層に焼けないので描かれない（動的な Item で置く）", skippedPolys);
                          if (sprites == 0) skippedGroups
                          else Log.warnThen("static layer ${spec#id}: Sprite ${Int32.toString(sprites)} 個は静的層に焼けないので描かれない（動的な Item で置く）", skippedGroups) },
                      viewOffset = viewOffset, viewScale = viewScale, halfDesign = halfDesign }
                })

    /// 同じ id の静的層が 2 度並んでいれば知らせてから specs を返す（描き手は 2 つ目を別の層として持つ）。
    // WhyNot: Set.forEach で知らせない — warnThen の続きに値を渡して使わせる（WarnSink の WhyNot）。
    def noteDuplicateStaticIds(warnOnce: WarnSink.WarnSink, specs: List[App.StaticLayerSpec]): List[App.StaticLayerSpec] =
        let (_, dups) = List.foldLeft((acc, spec) -> {
            let (seen, found) = acc;
            if (Set.memberOf(spec#id, seen)) (seen, Set.insert(spec#id, found))
            else (Set.insert(spec#id, seen), found)
        }, (Set.empty(), Set.empty()), specs);
        Set.foldLeft((kept, id) ->
            WarnSink.warnThen(warnOnce, "[render] withStaticLayers の id \"${id}\" が 2 度並んでいる — 2 つ目からは別の層として持つので、並びの順がずれると作り直しになる。区画ごとに違う id を付ける", kept), specs, dups)

    /// タイル層の GPU 生成結果の持ち回し。ループが引数で持ち回す。
    /// gen は「Doc の読み直し（watchFile / reloadOn）が起きた回数」= タイル層の世代。
    /// entries は層のスロット（宣言リストの並び順）→ (生成した時点の世代, 生成した時の key, VAO, 数)。
    /// スロットで引くので、key が頻繁に転がる層（照明・カメラ追随で作り直しが多い地形など）でも
    /// VAO は 1 層に 1 本のまま — 作り直しは updateTileBuffer の入れ直しで済む。
    /// passTargets はこれまでに Pass として描いたターゲットの名前（GPU に残っている物。増えるだけ）—
    /// Pass の中で、このコマで宣言していない古いターゲットを読んだのを見分ける（Render.resolvePassReads）。
    /// preload3d = 前のコマに描き手が返した、先に上げる集まりの進み具合と、その宣言の key（次のコマの ViewCtx#preload3d）。
    /// autoPreload = View に初めて出た staticGroup を先に作る所の状態（App.Internal.AutoPreload）。
    /// postSkeleton = 前のコマに組んだ後がけの骨組み（withPostStack・withPostStackParams）。
    /// generated = 前のコマに withGeneratedTextures・withSpriteAtlases で載せた絵の名前 → その key と、key が続けて変わったコマ数
    /// （今のコマに無い名前を捨てるのと、毎コマ上げ直しの知らせに使う）。
    /// specFacts = 前のコマに引いた面の Spec の答え（texReads・paramNames など。次のコマの Built#facts の始まり）。
    /// （欄を足してよいのは App.Internal の型で api-digest に載らず、作るのが freshTileCache だけだから）
    pub type alias TileCache =
        { gen = Int32, entries = Map[String, (Int32, String, GpuHandle.TileVao, Int32)], passTargets = Set[String],
          generated = Map[String, GeneratedSeen],
          preload3d = (Option[GameEngine.StaticKey], Scene3d.PreloadProgress), autoPreload = App.Internal.AutoPreload.State, postSkeleton = Option[PostStack.Skeleton], passGraph = PassGraph,
          specFacts = CarriedFacts }

    /// 作った絵 1 枚の前のコマの覚え。changedRun = key が前のコマと違った状態が続いたコマ数。
    pub type alias GeneratedSeen = { key = String, changedRun = Int32 }

    /// まだ何も生成していない起動時の持ち回し。
    pub def freshTileCache(): TileCache =
        { gen = 0, entries = Map.empty(), passTargets = Set.empty(), generated = Map.empty(), preload3d = (None, Scene3d.noPreload()), autoPreload = App.Internal.AutoPreload.fresh(), postSkeleton = None, passGraph = None,
          specFacts = Nil }

    /// freshTileCache の、最初のコマの前に作った物（preloadBeforeLoop の答え）を持ち越す版。
    pub def freshTileCacheWith(preloaded: (Option[GameEngine.StaticKey], Scene3d.PreloadProgress)): TileCache =
        { preload3d = preloaded | freshTileCache() }

    /// camera 無しでも zoom があれば「画面中央の world 点 = design/2」を軸に据える正規化。
    /// App.composeScene・App.visibleOf・resolvedCamera が同じ規則を共有するための 1 点
    /// （NaN も 1.0 と等しくないので Some 側へ落ち、下流の safeZoom が丸める）。
    pub def zoomedCenter(center: Option[Vec2.Vec2], zoom: Float64, design: Vec2.Vec2): Option[Vec2.Vec2] =
        match center {
            case Some(c) => Some(c)
            case None    => if (zoom != 1.0) Some(Vec2.div(design, 2.0)) else None
        }

    /// 先に上げる物の宣言（withPreload3d）を、この World の頼みにする。ゲームの key に Doc の世代 docGen と変種の字を足すので、読み直しと変種が替わるたびに組み直す。
    /// instances と textures は包むだけで、ここでは読まない（variants は毎コマ読む。短い列）。
    pub def preloadCmd(app: App[w, ef], docGen: Int32, world: w): Option[Scene3d.PreloadCmd] =
        App.Internal.RecFields.lookOf(App.rec(app))#preload3d |> Option.map(App.Internal.RecFields.preload3dPlanOf) |> Option.map(plan -> {
            let variants = (plan#variants)(world);
            let variantKey = if (List.isEmpty(variants)) "" else (variants |> List.map(Scene3d.Backend.preloadVariantKey) |> String.intercalate(",")) + ":";
            { key = "${docGen}:${variantKey}" + (plan#key)(world), instances = () -> (plan#instances)(world), textures = () -> (plan#textures)(world),
              variants = variants, groups = () -> (plan#groups)(world), scenes = () -> (plan#scenes)(world) }
        })

    /// Doc の読み直しが起きたフレームで世代を進める。ゲームの書く key は素のまま、
    /// 世代の不一致が「作り直しが要る」の判定になる（tileCacheHit が見る）。
    // どの Doc がどのタイル層に効くかの依存表は持たない — 無関係な Doc の保存でも全層が
    // 作り直されるが、保存は人の手の速さでしか起きず、作り直しは 1 回のバッファ転送で済む。
    pub def bumpTileGen(fired: Bool, cache: TileCache): TileCache =
        if (fired) { gen = cache#gen + 1 | cache } else cache

    /// スロットに取ってある生成結果を引く。生成した時点の世代と key が今と一致した時だけ使い回せる。
    pub def tileCacheHit(slot: String, key: String, cache: TileCache): Option[(GpuHandle.TileVao, Int32)] =
        Map.get(slot, cache#entries) |> Option.flatMap(e -> {
            let (g, k, vao, n) = e;
            if (g == cache#gen and k == key) Some((vao, n)) else None
        })

    /// スロットに生成結果があれば、その VAO を返す（世代・key が古くてもよい —
    /// updateTileBuffer で中身を入れ直す先として使う）。
    pub def tileCacheVaoAt(slot: String, cache: TileCache): Option[GpuHandle.TileVao] =
        Map.get(slot, cache#entries) |> Option.map(e -> {
            let (_, _, vao, _) = e;
            vao
        })

    /// 生成した結果をスロットへ上書きで置く（一覧表は宣言中のレイヤーの数までしか育たない）。
    pub def tileCacheStore(slot: String, key: String, vao: GpuHandle.TileVao, count: Int32,
                           cache: TileCache): TileCache =
        { entries = Map.insert(slot, (cache#gen, key, vao, count), cache#entries) | cache }

    /// 宣言されたタイル層を描画コマンドにする。スロット（宣言リストの並び順）に同じ世代・
    /// 同じ key でキャッシュ済みなら使い回し、key か世代が変われば同じ VAO へ中身を
    /// 入れ直す（updateTileBuffer）。新しいスロットだけ initTileBuffer で VAO を作る —
    /// key が毎バケツ転がる層でも GPU バッファは 1 層 1 本のまま。
    /// 位置と倍率は動的な絵と同じ camera 値（resolvedCamera）から出すので視点はずれない。
    def tileLayerCmds(app: App[w, ef], design: Vec2.Vec2, world: w, specs: List[TileLayerSpec], cache: TileCache):
            (List[GameEngine.TileMapRenderCmd], TileCache) \ (ef + Platform.GpuResources) =
        let r = App.rec(app);
        match specs {
            case Nil => (Nil, cache)
            case _   =>
                let (center, z) = resolvedCamera(r, world, design);
                tileCmdsAt(center, z, design, specs, cache)
        }

    /// タイル層の宣言を、解決した camera（中心と zoom）での描画コマンドにする（キャッシュの使い回しは tileLayerCmds の doc）。
    // WhyNot: tileLayerCmds の本体に置かない — World の型に依らないのに、World の型ごとに作り直される。
    def tileCmdsAt(center: Option[Vec2.Vec2], z: Float64, design: Vec2.Vec2, specs: List[TileLayerSpec], cache: TileCache):
            (List[GameEngine.TileMapRenderCmd], TileCache) \ Platform.GpuResources =
                let (cmds, nextCache) = List.foldLeft((acc, entry) -> {
                    let (i, spec) = entry;
                    let slot = "${i}";
                    let (done, c) = acc;
                    let (vao, count) = match tileCacheHit(slot, spec#key, c) {
                        case Some(h) => h
                        case None    =>
                            let ts = spec#tileSet#atlasSource#tileSize;
                            let tilesOf = spec#tiles;
                            let instances = TileLayer.buildInstances(tilesOf(), spec#tileSet, ts);
                            match tileCacheVaoAt(slot, c) {
                                case Some(v) => Platform.GpuResources.updateTileBuffer(v, instances)
                                case None    => Platform.GpuResources.initTileBuffer(instances)
                            }
                    };
                    let (pos, scale) = match center {
                        case Some(c0) => (Vec2.add(Vec2.mul(Vec2.sub(spec#origin, c0), z),
                                                   Vec2.div(design, 2.0)),
                                          ({ x = z, y = z }: Vec2.Vec2))
                        case None     => (spec#origin, ({ x = 1.0, y = 1.0 }: Vec2.Vec2))
                    };
                    let cmd: GameEngine.TileMapRenderCmd = {
                        textureName = spec#tileSet#atlasSource#textureName,
                        tileSize    = spec#tileSet#atlasSource#tileSize,
                        position    = pos,
                        tileScale   = scale,
                        color       = { r = 1.0, g = 1.0, b = 1.0 },
                        zIndex      = spec#zIndex,
                        tileVaoId   = vao,
                        tileCount   = count };
                    (cmd :: done, tileCacheStore(slot, spec#key, vao, count, c))
                }, ((Nil: List[GameEngine.TileMapRenderCmd]), cache), List.zipWithIndex(specs));
                (List.reverse(cmds), nextCache)

    /// タイル層を通常の動的アイテムとして描くための PlacedItem 列（F8 のズーム・パン中と、注釈の書き出し）。
    /// staticPausedItems と同じ理屈 — F8 のズーム・パンは描く前の絵に掛けるので、
    /// GPU タイル経路の camera では追随できない。CPU 投影（TileScene.toItems）で普通のアイテムに変換する。
    pub def tilePausedItems(app: App[w, ef], design: Vec2.Vec2, world: w): List[Render.PlacedItem] \ ef =
        let r = App.rec(app);
        match App.Internal.RecFields.lookOf(r)#tileLayers {
            case None    => Nil
            case Some(f) =>
                let (center, z) = resolvedCamera(r, world, design);
                let items = f(world) |> List.flatMap(TileScene.toItems);
                App.composeScene(center, z, design, { world = items, hud = Nil })
        }

    /// 1 コマの見え方。走っている間は等倍（plainLook）、F8 で止めている間はズーム・パン（pausedLook）。
    /// どちらも同じ renderFrame で描く。
    pub type alias Look = {
        view = Annotate.View,                  // 絵に掛けるズーム・パン（等倍なら掛けない）
        inspected = List[Render.PlacedItem],   // 見え方と一緒に動く重ね物（ドラッグ中の矩形）
        fixed = List[Render.PlacedItem],       // 見え方の後に重ねる物（fps・トースト・スクラブの位置）
        fixedAlpha = Float64,                  // ViewCtx#fixedAlpha に渡す系の固定刻みの端数（止めた画面は 0）
        physicsAlpha = Float64,                // ViewCtx#physicsAlpha に渡す物理の刻みの端数（止めた画面は 0）
        camera3d = Option[Camera3d.Camera3d],  // 自由カメラ（3D）の姿勢。Some の間だけ主役の Scene3d の姿勢を差し替える
        ui = UiHost.UiSession  // 描く World と組の、withUi の画面の選びと送った位置
    }

    /// 等倍の見え方に fixed を重ねるだけの Look。design は等倍なので使われず、0 で足りる。
    pub def plainLook(fixed: List[Render.PlacedItem]): Look =
        { view = { zoom = 1.0, pan = Vec2.zero(), design = Vec2.zero() }, inspected = Nil, fixed = fixed, fixedAlpha = 0.0, physicsAlpha = 0.0, camera3d = None, ui = UiHost.freshSession() }

    /// フレームをまたいで持ち回す、描き方の覚え（タイル層の VAO・欠けの無かった字の指紋・予算を知らせたか）。
    pub type alias Painted = { tileCache = TileCache, glyphSeen = Option[Int64], budgetWarned = Bool }

    /// GPU の道へ 1 枚分（画面のコマか、開いている Pass の中）の描き物を渡す。順は Shader 面（drawSurface）→ 3D の場面
    /// （drawScene3d）→ 残りの 2D（drawWith → renderCommands）。面と場面は 2D の列から外して二重に描かない。
    /// 重なり順は描き手が (zIndex, 種類, 追加順) で合流させて決める（docs/z-bands.md）。
    /// warnOnce = 同じ z の並びと Param の渡し忘れの知らせ（黙らせるなら WarnSink.quiet()）。
    /// tiles と staticLayers は画面のコマの物（Pass の中は Nil）。
    // WhyNot: 面も場面も無いコマで withoutShaders / withoutScenes3d を通さない — filter が全件を作り直す。
    //   drawShaders・drawScenes3d と同じ unwrapClip で見るので、命令が空 = 外す物も無い。
    pub def submitGpuItems(warnOnce: WarnSink.WarnSink, items: List[Render.PlacedItem],
                           tiles: List[GameEngine.TileMapRenderCmd], staticLayers: List[GameEngine.StaticLayerCmd]):
            Unit \ Platform.Rendering =
        submitGpuItemsWith(None, warnOnce, items, tiles, staticLayers)

    /// 以前の pass で描画済みのターゲット名。
    type alias PassTargets = Set[String]

    /// 通常描画とキャプチャは同じフレームの表を共有し、単独の描画では None を渡す。
    type alias FactsTable = Render.Internal.SpecFacts.Table
    type alias CarriedFacts = Render.Internal.SpecFacts.Carried
    type alias PassGraph = Option[Render.Internal.PassReads.Compiled]
    type alias FrameFacts = Option[FactsTable]

    /// 前のコマに引いた答えから始める、このコマの表。
    def factsTableFrom(carried: CarriedFacts): FactsTable = Render.Internal.SpecFacts.tableFrom(carried)

    /// このコマに引いた答え（次のコマの factsTableFrom に渡す）。
    def carryFacts(facts: FactsTable): CarriedFacts \ IO = Render.Internal.SpecFacts.carry(facts)

    /// known に、描いた Pass の名前を足す。
    def withPassNames(passes: List[Render.Pass], known: PassTargets): PassTargets =
        passes |> List.foldLeft((acc, p) -> Set.insert(p#name, acc), known)

    /// submitGpuItems の、面の Spec の答えを facts（App の 1 コマの表）から引く形。None は 1 回きりの呼び出し（Render の pub の関数がそれぞれの表で引く）。
    // WhyNot: None の代わりに SpecFacts.fresh() を渡さない — 純粋な表は closure の中へ畳まれて面ごとに空になりうる（Render.drawShaders の WhyNot）。
    def submitGpuItemsWith(facts: FrameFacts, warnOnce: WarnSink.WarnSink, items: List[Render.PlacedItem],
                           tiles: List[GameEngine.TileMapRenderCmd], staticLayers: List[GameEngine.StaticLayerCmd]):
            Unit \ Platform.Rendering =
        let sceneCmds = Render.drawScenes3d(items);
        let shaderCmds = noteSurfaceZ(warnOnce, facts, items, sceneCmds,
            drawShadersFrom(facts, spec -> Platform.GpuResources.buildProgram(spec), items));
        List.forEach(cmd -> Platform.Draw2d.drawSurface(cmd), shaderCmds);
        List.forEach(cmd -> Platform.Draw3d.drawScene3d(cmd), sceneCmds);
        let withoutSurfaces = if (List.isEmpty(shaderCmds)) items else Render.withoutShaders(items);
        let itemsToDraw = if (List.isEmpty(sceneCmds)) withoutSurfaces else Render.withoutScenes3d(withoutSurfaces);
        // drawWith(getTextureInfo): sourceRect 付き Sprite（PxSprite.drawQuad のアトラス 1 クアッド等）の UV を
        // registry の寸法で解決する。sourceRect 無しの絵は draw と同一の Drawable になる。
        let textureInfoOf = name -> Platform.GpuResources.getTextureInfo(name);
        // 群れは Drawable に広げず列のまま描き手へ渡す（積むのは renderCommands の前。描き手が同じ z の中の順を決める）。
        // 同じ z の後ろに Sprite などがある群れだけ、今の道（残りの items と一緒に 1 匹ずつ Drawable）に残る。
        let parted = Render.Internal.MultiMeshItem.partitionMultiMeshes(itemsToDraw);
        let noted = WarnSink.warnAllThen(warnOnce, parted#fallen |> List.map(g -> slowGroupLine(g)), parted);
        List.forEach(fast -> Platform.Draw2d.drawMultiMesh2d(Render.Internal.MultiMeshItem.toRenderCmd(textureInfoOf, fast)), noted#fast);
        let (sprites, polygons) = Render.drawWith(textureInfoOf, noted#rest);
        Platform.Draw2d.renderCommands(sprites, tiles, polygons, staticLayers)

    /// 面の描画依頼（facts が None なら 1 回きりの Render.drawShaders）。
    def drawShadersFrom(facts: FrameFacts, programOf: ShaderDoc.Spec -> GpuHandle.ShaderProgram \ ef,
                        items: List[Render.PlacedItem]): List[DrawCmd.SurfaceRenderCmd] \ ef =
        match facts {
            case Some(t) => Render.Internal.SpecFacts.drawShadersWith(t, programOf, items)
            case None    => Render.drawShaders(programOf, items)
        }

    /// 速い道に乗れず今の道に残した群れ（絵の名前・z）の知らせ（同じ（絵の名前・z）は warnOnce が 1 回にまとめる）。
    def slowGroupLine(g: (String, Int32)): String =
        "[render] 群れ ${fst(g)} @ z=${Int32.toString(snd(g))}: 同じ z の後ろに Sprite・Box・字・面がある群れは速い道に乗らず、1 匹ずつ描く今の道になる（絵は同じ・遅い）— 群れの z を後ろの描き物より大きくする（docs/performance.md の 12 節）"

    /// 面か 3D の場面のある画面で、面か場面の後ろに同じ z の描き物を並べた z・面と場面を同じ z に並べた z と、
    /// 値の渡されていない Param を知らせてから shaderCmds を返す（面も場面も無ければ見ない）。
    def noteSurfaceZ(note: WarnSink.WarnSink, facts: FrameFacts, items: List[Render.PlacedItem], sceneCmds: List[d], shaderCmds: List[c]): List[c] =
        if (List.isEmpty(shaderCmds) and List.isEmpty(sceneCmds)) shaderCmds
        else
            let lines = Render.surfaceZShared(items) |> List.map(z ->
                "[render] z=${Int32.toString(z)}: ShaderDoc の面か 3D の場面の後ろに同じ z の描き物がある（または面と場面が同じ z にある）— 同じ z の中では面と場面が一番手前（面 → 場面の順）に描かれ、並びの順は効かない。手前に出す物の z を大きくする（docs/z-bands.md）");
            let zNoted = WarnSink.warnAllThen(note, lines, shaderCmds);
            if (List.isEmpty(shaderCmds)) zNoted else noteMissingParams(note, facts, items, zNoted)

    /// 面の Spec の Param のうち値の渡されていない物を知らせてから shaderCmds を返す（その値は 0 で描く）。
    def noteMissingParams(note: WarnSink.WarnSink, facts: FrameFacts, items: List[Render.PlacedItem], shaderCmds: List[c]): List[c] =
        let missing = match facts {
            case Some(t) => Render.Internal.SpecFacts.missingParamsWith(t, items)
            case None    => Render.missingShaderParams(items)
        };
        let lines = missing |> List.map(sp -> {
            let (specName, param) = sp;
            "[render] 面 ${specName}: param '${param}' の値が渡されていない — 0 で描きました。Render.withShaderParams で値を付ける（docs/shader-doc.md）"
        });
        noteWorld3dOnSurface(note, facts, items, WarnSink.warnAllThen(note, lines, shaderCmds))

    /// World / Normal を読む Spec が 2D の面に置かれていることを知らせてから shaderCmds を返す（その値は 0 で描く）。
    def noteWorld3dOnSurface(note: WarnSink.WarnSink, facts: FrameFacts, items: List[Render.PlacedItem], shaderCmds: List[c]): List[c] =
        let readers = match facts {
            case Some(t) => Render.Internal.SpecFacts.world3dReadersWith(t, items)
            case None    => Render.shadersReadingWorld3d(items)
        };
        WarnSink.warnAllThen(note, readers |> List.map(specName ->
            "[render] 面 ${specName}: world / normal は 3D の材質（Scene3d.withMaterial）だけが値を持つ — 2D の面では 0 で描きました（docs/shader-doc.md）"), shaderCmds)

    /// 絵の値段の上限（1 フレームに組む描き物の数）。docs/performance.md の R3
    /// 「動的 PlacedItem < 2000 個/フレーム」から借りた既定値で、
    /// bin/lint-rules/check-render-budget.json の defaultCap と同じ数。
    def budgetCap(): Int32 = 2000

    /// 予算を超えていたら標準エラーへ 1 回だけ知らせる（戻り値は「もう知らせたか」）。
    /// headless の検査（reference-check の予算判定）は代表フレーム 1 枚しか見ないので、
    /// Fx の最悪化・場面の切り替わり・GIF でしか作らない場面はここでしか捕まらない。
    /// WhyNot: 毎フレーム出さない — 遅い画面をさらに遅くし、ログも読めなくなる。
    def warnOverBudget(count: Int32, warned: Bool): Bool \ IO =
        if (warned or count < budgetCap()) warned
        else {
            System.err.println("budget: この 1 フレームで ${count} 個の描き物を組みました"
                + "（上限 ${budgetCap()} 個）。盤や群れを毎フレーム組み直していませんか —"
                + " タイル層は App.withTileLayers・同じ絵を何千も並べているなら MultiMesh2d（逆引き: make module Q=毎フレーム）");
            true
        }

    /// view の投影した絵を描画命令にしてエンジンへ渡す。タイルマップは withTileLayers の
    /// 宣言があるときだけ生成して添える（持ち回しの TileCache を返す）。画面へ出す（presentFrame）のは呼ぶ側。
    /// view = None のゲームは App では描かない（camera / hudView もこの場合は効かない。系は純粋なので、系から描く手段も無い）。
    /// fps は debug 有効時だけ隅に重ねる（本番は Nil を渡すので描画に一切現れない）。
    /// diagnostics は view・hudView の ViewCtx#diagnostics へ渡す前のフレームの診断（実機の道だけ Some になりうる）。
    pub def renderFrame(app: App[w, ef], warnOnce: WarnSink.WarnSink, diagnostics: Option[FrameDiagnostics.Diagnostics],
                        design: Vec2.Vec2, display: Display.Display, world: w, look: Look,
                        tileCache: TileCache, glyphSeen: Option[Int64], budgetWarned: Bool):
            (TileCache, Option[Int64], Bool) \ (ef + Platform.Rendering + RenderTarget.Target + IO) =
        let built = buildPainted(app, warnOnce, diagnostics, design, display, world, look, tileCache);
        submitPainted(app, warnOnce, design, world, built, tileCache, glyphSeen, budgetWarned)

    /// 1 コマの組み立ての結果（GPU に触らずに作った物）。submitPainted がそのまま描き手へ渡す。
    /// items = 画面の絵（見え方と重ね物を掛けた後）・plan = 計画の問題を直した Pass の列・letterbox = 余りへ塗る絵（余りの無いコマは None）・
    /// tiles = タイル層の宣言（見え方が等倍の時だけ）・retained = 見え方が等倍か（タイル層と静的層を GPU の道で描くか）・
    /// facts = このコマの面の Spec の答えの表（resolvePassReads と全部の submitGpuItems で分け合い、最後に TileCache#specFacts へ渡す）。
    /// （欄を足してよいのは App.Internal の型で api-digest に載らないから。字で組むのは buildPainted とテスト 1 か所だけ）
    pub type alias Built = { items = List[Render.PlacedItem], plan = Render.PassPlan, letterbox = Option[List[Render.PlacedItem]],
                             tiles = List[TileLayerSpec], retained = Bool, postSkeleton = Option[PostStack.Skeleton], passGraph = PassGraph,
                             facts = FactsTable }

    /// 組み立てた 1 コマが名前で引く絵とフォント（画面・Pass の中・余りの絵・タイル層のアトラス）。3D の場面の中は数えない。
    pub def assetNamesOf(built: Built): Set[String] =
        let passItems = built#plan#passes |> List.flatMap(p -> p#items);
        let tileNames = built#tiles |> List.map(spec -> spec#tileSet#atlasSource#textureName) |> List.toSet;
        Set.union(tileNames, Render.assetNames(List.append(List.append(passItems, Option.getWithDefault(Nil, built#letterbox)), built#items)))

    /// world から 1 コマを組む（GPU に触らない。字のアトラスは引くだけ）。view = None のゲームは None。
    /// 計画の問題の知らせはここで出す。
    pub def buildPainted(app: App[w, ef], warnOnce: WarnSink.WarnSink, diagnostics: Option[FrameDiagnostics.Diagnostics],
                         design: Vec2.Vec2, display: Display.Display, world: w, look: Look, tileCache: TileCache):
            Option[Built] \ (ef + Platform.GpuResources) =
        let r = App.rec(app);
        viewOf(r) |> Option.map(toItems -> {
            let atlas = Platform.GpuResources.getFontAtlas("default");
            let declared = baseCtxWith(fontNamesOf(app, world), design, display, atlas, warnOnce, diagnostics);
            let ctx = ctxWithLook(declared, progressFor(app, tileCache, world), look);
            let framed = buildFrameReusing(app, design, ctx, look#ui, world, toItems, tileCache#postSkeleton);
            let frame = match look#camera3d {
                case None => framed
                case Some(free) =>
                    let swapped = App.Internal.FreeCamera3d.swapSceneCamera(free, design, framed#plan, framed#items);
                    { plan = swapped#plan, items = swapped#items | framed }
            };
            let facts = factsTableFrom(tileCache#specFacts);
            let resolved = Render.Internal.PassReads.resolveReusing(facts, tileCache#passTargets, frame#plan, tileCache#passGraph);
            let plan = notePassIssues(warnOnce, { plan = resolved#plan, issues = resolved#issues });
            let letterboxItems = letterboxItemsOf(app, design, ctx, world);
            // タイル層と静的層は GPU 側でカメラを掛けるので、見え方（F8 のズーム・パン）を掛けられない。
            // 見え方が等倍でない間だけ、ほかの絵と同じ PlacedItem に直して一緒に掛ける。
            let retained = Annotate.isIdentity(look#view);
            let scene = frame#items;
            let base = if (retained) scene
                       else List.append(tilePausedItems(app, design, world),
                                        List.append(scene, staticPausedItems(app, design, world)));
            let inspected = Annotate.applyInspectItems(look#view,
                if (List.isEmpty(look#inspected)) base else List.append(base, look#inspected));
            // fixed は本番ビルドで Nil — 空の append で本編全件を cons し直さない。
            let items = if (List.isEmpty(look#fixed)) inspected else List.append(inspected, look#fixed);
            let tiles = if (retained) (App.Internal.RecFields.lookOf(r)#tileLayers |> Option.map(f -> f(world)) |> Option.getWithDefault(Nil)) else Nil;
            { items = items, plan = plan, letterbox = letterboxItems, tiles = tiles, retained = retained, postSkeleton = frame#skeleton, passGraph = resolved#compiled, facts = facts }
        })

    /// buildPainted で組んだ 1 コマを描き手へ渡す（アトラスの上げ・先に上げる 3D・Pass・余り・字の用意・タイル層・本編の順）。
    /// 画面へ出す（presentFrame）のは呼ぶ側。built が None（view = None）なら何もしない。
    // WhyNot: renderFrame へインライン展開させない — 3D と Pass を持つ App を GpuOffscreen.handle の下で描く閉包（paintOnce）が
    //   JVM の 1 メソッドの上限（64KB）を超える。
    @DontInline
    pub def submitPainted(app: App[w, ef], warnOnce: WarnSink.WarnSink, design: Vec2.Vec2, world: w, built: Option[Built],
                          tileCache: TileCache, glyphSeen: Option[Int64], budgetWarned: Bool):
            (TileCache, Option[Int64], Bool) \ (ef + Platform.Rendering + RenderTarget.Target + IO) =
        let r = App.rec(app);
        match built {
            case None        => (tileCache, glyphSeen, budgetWarned)
            case Some(frame) =>
                let generated = syncGenerated(warnOnce, generatedTexturesIn(r, world), tileCache#generated);
                let (shown, preloaded, auto) = preloadAndCover(app, warnOnce, design, world, frame, tileCache);
                let passList = shown#plan#passes;
                renderPasses(warnOnce, Some(shown#facts), design, shown#plan);
                Option.forEach(drawLetterbox(warnOnce, Some(shown#facts), design), shown#letterbox);
                let letterboxItems = Option.getWithDefault(Nil, shown#letterbox);
                let cacheSeen = { passTargets = withPassNames(passList, tileCache#passTargets)
                                  | { generated = generated, preload3d = preloaded, autoPreload = auto, postSkeleton = frame#postSkeleton, passGraph = frame#passGraph | tileCache } };
                let retained = shown#retained;
                let items = shown#items;
                // 字の欠け照合はレンダーターゲットの中の字も一緒に見る（ターゲットも本編と
                // 同じ「初めて出る字は 1 コマ遅れる」に乗せる）。
                let itemsForGlyphs = List.append(List.append(List.flatMap(p -> p#items, passList), letterboxItems), items);
                // アトラスに無い字があれば、描く前に用意してもらう（初めて出る字は 1 コマ遅れる）。
                // たいていは空振りで、そのときは何も起きない。glyphSeen は「欠けが無かった
                // フレームの字の指紋」— 同じ指紋の間は 1 字ずつの照合を引き直さない。
                // アトラスは ensureGlyphs でしか育たず、育つのは欠けが出たフレームだけなので、
                // 欠けゼロの指紋を覚えても古い答えを返す余地が無い。欠けが出たフレームは
                // 覚えない（作った直後にアトラスが育ち、同じ字でも答えが変わるため）。
                let fp = Render.glyphFingerprint(itemsForGlyphs);
                let nextSeen = if (glyphSeen == Some(fp)) glyphSeen else {
                    let missing = Render.missingGlyphs(itemsForGlyphs);
                    Map.forEach((textureName, cps) -> Platform.GpuResources.ensureGlyphs(textureName, cps),
                                missing);
                    if (Map.isEmpty(missing)) Some(fp) else None
                };
                // 面と 3D の場面は別チャンネル（Platform.Draw2d.drawSurface・Platform.Draw3d.drawScene3d）へ積み、残りの 2D と一緒に描き手が z で合流させる。
                let (tileCmds, nextCache) = if (retained) tileLayerCmds(app, design, world, shown#tiles, cacheSeen) else (Nil, cacheSeen);
                submitGpuItemsWith(Some(shown#facts), warnOnce, items, tileCmds, if (retained) staticLayerCmds(app, warnOnce, design, world) else Nil);
                let carried = carryFacts(shown#facts);
                // 数えるのは itemsForGlyphs（本編 + レンダーターゲットの中）— headless の
                // 検査と同じ量にそろえる。タイル層・静的層は GPU 側で 1 層 1 draw call に
                // なるので、ここには最初から乗っていない（= 正しく静的化した絵は安いまま）。
                // 知らせた後は数えない — List.length も毎フレームの一巡で、答えはもう使われない。
                ({ specFacts = carried | nextCache }, nextSeen,
                 if (budgetWarned) true
                 else warnOverBudget(List.length(itemsForGlyphs), budgetWarned))
        }

    /// 先に作る宣言（withPreload3d と、View に初めて出た staticGroup）を描き手へ渡し、作り終えていない集まりを外して黒を足したコマと、
    /// 次のコマの ViewCtx#preload3d に渡す (宣言の key, 進み具合) と、自動の状態を返す。
    // WhyNot: 控えの key に自動の分を入れない — progressFor が宣言だけの key と比べるので、毎コマ「済んでいない」になり ViewCtx#preload3d が済まなくなる。
    // WhyNot: renderFrame へインライン展開させない — renderFrame を run で包むテストの閉包が JVM の 1 メソッドの上限（64KB）を超える。
    @DontInline
    def preloadAndCover(app: App[w, ef], warnOnce: WarnSink.WarnSink, design: Vec2.Vec2, world: w, frame: Built, tileCache: TileCache):
            (Built, (Option[GameEngine.StaticKey], Scene3d.PreloadProgress), App.Internal.AutoPreload.State) \ Platform.Rendering =
        let declared = preloadCmd(app, tileCache#gen, world);
        let declaredKey = Option.map(cmd -> cmd#key, declared);
        let mode = App.Internal.RecFields.lookOf(App.rec(app))#autoPreload3d;
        if (mode == App.AutoPreload3d.Off) {
            let progress = declared |> Option.map(Platform.Draw3d.preload3d) |> Option.getWithDefault(Scene3d.noPreload());
            (frame, (declaredKey, progress), tileCache#autoPreload)
        } else {
            let scenes = App.Internal.AutoPreload.scenesOfPlan(frame#plan) ::: App.Internal.AutoPreload.scenesOf(frame#items);
            let prepared = App.Internal.AutoPreload.prepare(declared, tileCache#gen, scenes, tileCache#autoPreload);
            let progress = prepared#cmd |> Option.map(Platform.Draw3d.preload3d) |> Option.getWithDefault(Scene3d.noPreload());
            let outcome = App.Internal.AutoPreload.settle(mode == App.AutoPreload3d.Cover, progress, prepared);
            let notices = if (prepared#stopped) App.Internal.AutoPreload.stoppedText() :: Nil else Nil;
            WarnSink.warnAllThen(warnOnce, notices, (coveredFrame(design, outcome#strip, outcome#cover, frame), (declaredKey, progress), outcome#state))
        }

    /// 最初のコマの前に、宣言 cmd（withPreload3d）の先に作る物を済むまで作り、最初のコマの tileCache#preload3d に入れる (宣言の key, 進み具合) を返す。
    /// 1 回ごとに report(done, total) を呼ぶので、呼ぶ側は起動画面のゲージを動かせる。撮る文脈と先に作らない描き手は、最初の答えが total 0 なので 1 回で抜け、何も持ち越さない。
    // WhyNot: 多相の def にしない — World の型ごとに 1 回の繰り返しの本体が写される。launchFrom は宣言 cmd を作る 1 行だけを多相で呼ぶ。
    // WhyNot: 世代を進める空のコマ（renderCommands と presentFrame）を挟まない — 起動画面の上へ空のコマが出て、毎回の present の値段も払う。予算の締めだけを preload3dWithin で開け直す。
    // WhyNot: 予算の締めを 1 回で長く取らない — 1 本の task が手を返さず、起動画面のゲージが止まる。
    pub def preloadBeforeLoop(cmd: Option[Scene3d.PreloadCmd], report: (Int32, Int32) -> Unit \ efR):
            (Option[GameEngine.StaticKey], Scene3d.PreloadProgress) \ (efR + Platform.Draw3d) =
        match cmd {
            case None    => (None, Scene3d.noPreload())
            case Some(c) =>
                let first = Platform.Draw3d.preload3dWithin(c, preloadBeforeLoopBudgetMs());
                if (first#total <= 0) (None, Scene3d.noPreload())
                else (Some(c#key), preloadUntilDone(c, first, report, 1))
        }

    /// 1 回の preload3dWithin で作りかけを進める予算（ミリ秒）。ブラウザの起動画面が手を返す間隔（50 ms）より短くする。
    def preloadBeforeLoopBudgetMs(): Int32 = 40

    /// 進み具合 progress が済むまで、report を呼びながら preload3dWithin を繰り返す。回数の上限は進まない描き手でループの前から出られなくなるのを止める。
    def preloadUntilDone(c: Scene3d.PreloadCmd, progress: Scene3d.PreloadProgress, report: (Int32, Int32) -> Unit \ efR, n: Int32):
            Scene3d.PreloadProgress \ (efR + Platform.Draw3d) =
        report(progress#done, progress#total);
        if (progress#done >= progress#total or n >= 1000) progress
        else preloadUntilDone(c, Platform.Draw3d.preload3dWithin(c, preloadBeforeLoopBudgetMs()), report, n + 1)

    /// 起動の World の最初のコマに映る 3D（bootPlanOf の答え）。cmd = 先に作る宣言・declaredKey = ゲームの宣言（withPreload3d）の key・
    /// extras = 集まりの後に上げる、集まりでない物の組（1 組が 1 回の頼み）・prepared = 自動の表（AutoPreload3d.Off なら None）。
    pub type alias BootPlan = { cmd = Option[Scene3d.PreloadCmd], declaredKey = Option[GameEngine.StaticKey],
                                extras = List[List[Scene3d.Instance3d]], textures = List[Texture3d.Texture3d], variants = List[Scene3d.PreloadVariant], scenes = List[Scene3d.Scene3dCmd],
                                prepared = Option[App.Internal.AutoPreload.Prepared] }

    /// 起動の World の 1 コマを組むだけ組んで（描かない）、起動画面の間に先に作る物を拾う。
    // WhyNot: 宣言（withPreload3d）だけを先に作らない — 宣言の無いゲームは、起動画面が消えてから最初の場面が出るまで黒い画面が続く。
    // WhyNot: launchFrom へインライン展開させない — preloadAndCover と同じ理由（JVM の 1 メソッドの上限）。
    @DontInline
    pub def bootPlanOf(app: App[w, ef], design: Vec2.Vec2, display: Display.Display, world: w): BootPlan \ (ef + Platform.GpuResources) =
        let cache = freshTileCache();
        let declared = preloadCmd(app, cache#gen, world);
        let declaredOnly = { cmd = declared, declaredKey = Option.map(cmd -> cmd#key, declared), extras = Nil, textures = Nil, variants = Nil, scenes = Nil, prepared = None };
        if (App.Internal.RecFields.lookOf(App.rec(app))#autoPreload3d == App.AutoPreload3d.Off) declaredOnly
        else match buildPainted(app, WarnSink.quiet(), None, design, display, world, plainLook(Nil), cache) {
            case None        => declaredOnly
            case Some(frame) =>
                let scenes = App.Internal.AutoPreload.scenesOfPlan(frame#plan) ::: App.Internal.AutoPreload.scenesOf(frame#items);
                let prepared = App.Internal.AutoPreload.prepare(declared, cache#gen, scenes, cache#autoPreload);
                { cmd = prepared#cmd, extras = scenes |> List.flatMap(perFrameItemsOf) |> chunksOf(bootExtraChunks()), textures = scenes |> List.flatMap(s -> s#textures),
                  variants = scenes |> List.filterMap(colorVariantOf), scenes = scenes, prepared = Some(prepared) | declaredOnly }
        }

    /// 場面のうち、集まりの先作りが作らない物: instances と、集まりの中の半透明か骨つきの物。
    // WhyNot: 集まりの物を外して数えない — 描き手は集まりの半透明の物（ガラスや瓶）を毎コマ描く側へ回すので、材質の program が最初のコマにまとめて組まれて止まる。
    def perFrameItemsOf(scene: Scene3d.Scene3dCmd): List[Scene3d.Instance3d] =
        scene#instances ::: (scene#groups |> List.flatMap(Scene3d.groupInstancesOf) |> List.filter(i -> {
            let fields = Scene3d.instanceFieldsOf(i);
            Scene3d.Backend.isBlendedFields(fields) or Option.nonEmpty(fields#pose)
        }))

    def colorVariantOf(scene: Scene3d.Scene3dCmd): Option[Scene3d.PreloadVariant] = match scene#output {
        case Scene3d.Output.Color    => Some(Scene3d.preloadVariantOf(scene))
        case Scene3d.Output.Depth(_) => None
    }

    /// 集まりでない物を上げる頼みの数の上限。
    // WhyNot: 1 回で全部上げない — 上げは途中で手を返さないので、人や小物の多い場面で起動画面が止まる。
    // WhyNot: もっと細かく分けない — 描き手は頼みの key が 300 コマの内に 30 回替わると知らせを出し、遊び始めの自動の先作りも key を 20 回まで替える。
    def bootExtraChunks(): Int32 = 6

    /// xs を順のまま、多くても n 個の組に分けた物。
    pub def chunksOf(n: Int32, xs: List[a]): List[List[a]] = match xs {
        case Nil => Nil
        case _   =>
            let size = (List.length(xs) + n - 1) / n;
            List.range(0, n) |> List.map(i -> xs |> List.drop(i * size) |> List.take(size)) |> List.filter(c -> not List.isEmpty(c))
    }

    /// 最初のコマの前に plan の物を作り、最初のコマの TileCache を返す。1 回ごとに report(済んだ数, 全部の数) を呼ぶ。
    /// 撮る文脈と先に作らない描き手は、最初の答えが total 0 なので 1 回で抜け、何も持ち越さない。
    // WhyNot: 集まりが無い（total 0）からと extras を飛ばさない — instances だけの 3D のゲームで、材質の program が最初のコマにまとめて組まれて止まる。
    //   先に作らない描き手は extras の頼みも何もせずに返す。
    pub def preloadBoot(plan: BootPlan, report: (Int32, Int32) -> Unit \ efR): TileCache \ (efR + Platform.Draw3d) =
        let extraCount = List.length(plan#extras);
        let (key, grouped) = preloadBeforeLoop(plan#cmd, (done, total) -> report(done, total + extraCount));
        plan#extras |> List.forEachWithIndex((i, instances) -> {
            discard Platform.Draw3d.preload3dWithin(extraCmdOf(plan, i, instances), preloadBeforeLoopBudgetMs());
            report(grouped#done + i + 1, grouped#total + extraCount)
        });
        // WhyNot: extras の key のまま抜けない — 最初のコマが元の key で頼み、控えの集まりを引き直す分がそのコマに乗る。
        let progress = if (extraCount == 0 or grouped#total <= 0) grouped else snd(preloadBeforeLoop(plan#cmd, (_, _) -> ()));
        match plan#prepared {
            case Some(prepared) if grouped#total > 0 =>
                { autoPreload = App.Internal.AutoPreload.settle(false, progress, prepared)#state | freshTileCacheWith((plan#declaredKey, progress)) }
            case _ => freshTileCacheWith((key, progress))
        }

    /// extras の i 番の組を上げる頼み。scenes は描き先の形式と変種を選ぶためだけに渡す。
    // WhyNot: 集まり（groups）を載せない — 作り終えた集まりを、組ごとに場面の数だけ引き直す。
    def extraCmdOf(plan: BootPlan, i: Int32, instances: List[Scene3d.Instance3d]): Scene3d.PreloadCmd =
        let base = plan#cmd |> Option.map(c -> c#key) |> Option.getWithDefault("auto");
        { key = "${base}|boot:${i}", instances = () -> instances, textures = () -> plan#textures, variants = plan#variants, groups = () -> Nil, scenes = () -> plan#scenes }

    /// frame の 3D の場面（本編と Pass）から名前 strip の集まりを外し、cover なら design 全体を覆う黒を足した物。
    def coveredFrame(design: Vec2.Vec2, strip: Set[String], cover: Bool, frame: Built): Built =
        let stripped = if (Set.isEmpty(strip)) frame
                       else { items = App.Internal.AutoPreload.withoutGroups(strip, frame#items),
                              plan = { passes = frame#plan#passes |> List.map(p -> { items = App.Internal.AutoPreload.withoutGroups(strip, p#items) | p }) | frame#plan } | frame };
        if (not cover) stripped
        else {
            let black: Render.PlacedItem = { at = Vec2.zero(), item = RawDraw.box(design, Color.rgb(0.0, 0.0, 0.0), ZBand.autoPreloadCover()) };
            { items = List.append(stripped#items, black :: Nil) | stripped }
        }

    /// 1 コマだけ描く（窓なしで GPU に塗る 1 枚撮り・動画。render_gl の GlOffscreen.handle の下で呼ぶ）。
    /// 実機の 1 フレームの描く所（renderFrame）と同じ道で、fps の重ねと予算の知らせは無し。
    /// 初めて出る字はこのコマでは欠ける（アトラスを育てるのはこのコマの後）ので、欠けが出たら描き直す（最大 3 回）。
    /// tileCache は同じ GL の文脈の間で持ち回す（最初は freshTileCache()）。画面へは出さない（読み戻すのは呼ぶ側）。
    pub def paintOnce(app: App[w, ef], world: w, tileCache: TileCache):
            TileCache \ (ef + Platform.Rendering + Platform.Window + RenderTarget.Target + IO) =
        let design = Platform.Window.getViewportRect()#size;
        let display = Platform.Window.getDisplay();
        def go(cache, left) = {
            let (next, seen, _) = renderFrame(app, WarnSink.quiet(), None, design, display, world, plainLook(Nil), cache, None, true);
            if (Option.isEmpty(seen) and left > 1) go(next, left - 1) else next
        };
        go(tileCache, 3)

    /// レンダーターゲットの列を本編より先に描く（宣言順・resolvePassReads を通した後の計画）。ターゲットの中は
    /// design 座標そのままで、Shader 面と 3D の場面も本編と同じ道（submitGpuItems）で描く。
    /// テクセル寸法は RenderTarget.texelSizeOf（名前の作り方と、描き手の画素の倍率 Target.pixelScale）。
    def renderPasses(warnOnce: WarnSink.WarnSink, facts: FrameFacts, design: Vec2.Vec2, plan: Render.PassPlan):
            Unit \ (Platform.Rendering + RenderTarget.Target) =
        let pixelScale = RenderTarget.Target.pixelScale();
        List.forEach(p -> {
            let descriptor = Render.targetDescriptorOf(plan, p#name);
            let (tw, th) = RenderTarget.texelSizeOf(design, pixelScale, descriptor);
            RenderTarget.Target.beginTarget({ name = p#name, width = tw, height = th, format = descriptor#format, clear = p#clear,
                                              samples = RenderTarget.samplesOf(descriptor) });
            submitGpuItemsWith(facts, warnOnce, p#items, Nil, Nil);
            RenderTarget.Target.endTarget()
        }, plan#passes)

    /// withLetterboxView があり窓に余りがあれば、その絵（字の用意と絵の値段に数える）。余りの無いコマは None。
    def letterboxItemsOf(app: App[w, ef], design: Vec2.Vec2, base: App.ViewCtx, world: w): Option[List[Render.PlacedItem]] \ ef =
        match App.Internal.RecFields.lookOf(App.rec(app))#letterboxView {
            case Some(v) if isLetterboxed(base#display, design) =>
                Some(App.composeScene(None, 1.0, design, { world = App.Internal.RecFields.viewFnOf(v)(ctxAt(base, App.visibleOf(None, 1.0, design)), world), hud = Nil }))
            case _ => None
        }

    /// 余りの絵を Pass（letterboxTarget。design の 1/4 の画素）へ描き、次の画面のコマで余りへ広げて塗るよう描き手に頼む
    /// （Platform.Draw2d.fillLetterbox）。
    // WhyNot: テクセルを design の大きさにしない — 余りは窓いっぱいに広げてぼかして見せる所で、小さく描いて 2 つの画素の間をなめらかにつないで広げる方が
    //   ぼけが強く、ぼかしの shader を塗る画素も 1/16 で済む。
    def drawLetterbox(warnOnce: WarnSink.WarnSink, facts: FrameFacts, design: Vec2.Vec2, items: List[Render.PlacedItem]):
            Unit \ (Platform.Rendering + RenderTarget.Target) =
        let size = n -> Int32.max(1, Float64.tryToInt32(Float64.round(n)) |> Option.getWithDefault(1));
        RenderTarget.Target.beginTarget({ name = letterboxTarget(), width = size(design#x / 4.0), height = size(design#y / 4.0),
                                          format = RenderTarget.Format.Rgba8Unorm, clear = RenderTarget.LoadOp.Clear({ r = 0.0, g = 0.0, b = 0.0 }),
                                          samples = 1 });
        submitGpuItemsWith(facts, warnOnce, items, Nil, Nil);
        RenderTarget.Target.endTarget();
        Platform.Draw2d.fillLetterbox(letterboxTarget())

    /// withLetterboxView の絵を描く Pass の名前。
    pub def letterboxTarget(): String = "fge_letterbox"

    /// 窓の大きさ display#size と design の縦横比が、余りの出るほど違うか（幅と高さの比で 0.5% より大きく違う時）。
    pub def isLetterboxed(display: Display.Display, design: Vec2.Vec2): Bool =
        if (display#size#x <= 0.0 or display#size#y <= 0.0 or design#x <= 0.0 or design#y <= 0.0) false
        else {
            let window = display#size#x / display#size#y;
            let wanted = design#x / design#y;
            Float64.abs(window - wanted) > wanted * 0.005
        }

    /// Pass の計画を、本編より先に今の描き先へ描く（実機の毎コマと同じ道: resolvePassReads → 倍率 → drawShaders → renderCommands）。
    /// known = これまでに作ったターゲットの名前（コマをまたいで増える。実機の TileCache#passTargets と同じ役）。返すのは次の known。
    /// 実機の外で GL に描く所（VideoOut の GPU の道）が、App を持たずに同じ道を通るための口。
    /// warnOnce = 計画の問題・同じ z の並び・Param の渡し忘れの知らせ（毎コマ呼ばれるので、同じ字を 1 回にまとめるのは渡す側）。
    pub def drawPassPlan(warnOnce: WarnSink.WarnSink, design: Vec2.Vec2, known: PassTargets, plan: Render.PassPlan):
            PassTargets \ (Platform.Rendering + RenderTarget.Target) =
        let resolved = notePassIssues(warnOnce, Render.resolvePassReads(known, plan));
        renderPasses(warnOnce, None, design, resolved);
        withPassNames(resolved#passes, known)

    /// 組み立て済みの絵を続けて描く動画が、前のコマから持ち越す物。known = これまでに描いた Pass の名前・facts = 前のコマに引いた面の Spec の答え。
    pub type alias CarriedFrame = { known = PassTargets, facts = CarriedFacts }

    /// 動画の 1 コマ（Pass の計画の後に本編の items）を今の描き先へ描く。返すのは次のコマへ渡す物。
    /// warnOnce = 計画の問題の知らせ（毎コマ呼ばれるので、同じ字を 1 回にまとめるのは渡す側）。
    // WhyNot: drawPassPlan と submitGpuItems を続けて呼ばない — どちらも 1 回きりの表で引くので、同じ面の Spec の木を毎コマ何度も辿る。
    pub def drawVideoFrame(warnOnce: WarnSink.WarnSink, design: Vec2.Vec2, carried: CarriedFrame, plan: Render.PassPlan, items: List[Render.PlacedItem]):
            CarriedFrame \ (Platform.Rendering + RenderTarget.Target + IO) =
        let facts = factsTableFrom(carried#facts);
        let resolved = if (List.isEmpty(plan#passes)) plan else resolveFramePasses(warnOnce, facts, carried#known, plan);
        if (List.isEmpty(resolved#passes)) () else renderPasses(warnOnce, Some(facts), design, resolved);
        submitGpuItemsWith(Some(facts), WarnSink.quiet(), items, Nil, Nil);
        { known = withPassNames(resolved#passes, carried#known),
          facts = carryFacts(facts) }

    def resolveFramePasses(note: WarnSink.WarnSink, facts: FactsTable, known: PassTargets, plan: Render.PassPlan): Render.PassPlan =
        notePassIssues(note, Render.Internal.PassReads.resolveWith(facts, known, plan))

    /// 連続キャプチャでも通常プレイと同じ表を全パスと最後の合成で共有する。
    pub def drawCapture(facts: FactsTable, design: Vec2.Vec2, plan: Render.PassPlan, present: Render.PlacedItem):
            Unit \ (Platform.Rendering + RenderTarget.Target) =
        let note = WarnSink.quiet();
        let resolved = resolveFramePasses(note, facts, Set.empty(), plan);
        renderPasses(note, Some(facts), design, resolved);
        submitGpuItemsWith(Some(facts), note, present :: Nil, Nil, Nil)

    /// 計画の問題を知らせてから、書き換えた計画を返す。
    def notePassIssues(note: WarnSink.WarnSink, resolved: { plan = Render.PassPlan, issues = List[Render.PassPlanIssue] }): Render.PassPlan =
        WarnSink.warnAllThen(note, resolved#issues |> List.map(issue -> "[render] pass: ${passIssueText(issue)}"), resolved#plan)

    /// Pass の計画の問題 1 件の知らせの字。
    def passIssueText(issue: Render.PassPlanIssue): String = match issue {
        case Render.PassPlanIssue.ReadsLaterPass(pass, reads)        => "'${pass}' がまだ描いていない '${reads}' を読む — 黒になる（読む Pass を前に宣言する。前のコマが欲しいなら自分の名前を読む）"
        case Render.PassPlanIssue.ReadsUndeclaredTarget(pass, reads) => "'${pass}' がこのコマで宣言していない '${reads}' を読む — 黒になる"
        case Render.PassPlanIssue.DuplicatePass(name)                => "'${name}' を 2 回宣言した — 2 回目以降は描かない"
        case Render.PassPlanIssue.ReservedPassName(name)             => "'${name}' に '@' がある — 描かない（'@' は history の別名に使う）"
        case Render.PassPlanIssue.UnknownDescriptor(name)            => "targets の '${name}' に当たる Pass が無い — 倍率が効いていない"
        case Render.PassPlanIssue.ScaleOutOfRange(name, scale)       =>
            "targets の '${name}' の scale ${scale} は 0 より大きく 1 以下の外 — 1 として描く（画面の画素で描くなら RenderTarget.windowDescriptor()）"
    }

    /// 確定した camera（中心と zoom）を World から 1 回だけ導く: zoom-only の正規化
    /// （zoomedCenter）→ cameraBounds クランプ。主 view と静的レイヤーがこの同じ値から
    /// 派生するので、動的な絵と静的な絵の視点が必ず一致する（1px もずれない）。
    pub def resolvedCamera(r: App.Rec[w, ef], world: w, design: Vec2.Vec2): (Option[Vec2.Vec2], Float64) \ ef =
        let z = match App.Internal.RecFields.lookOf(r)#zoom {
            case None    => 1.0
            case Some(f) => f(world)
        };
        let center0 = match App.Internal.RecFields.lookOf(r)#camera {
            case Some(f) => Some(f(world))
            case None    => None
        };
        let center = match (zoomedCenter(center0, z, design), App.Internal.RecFields.lookOf(r)#cameraBounds) {
            case (Some(c), Some(fb)) =>
                let seen = Vec2.div(design, CameraRig.safeZoom(z));
                Some(CameraRig.clampCenter(bounds = fb(world), seen = seen, c))
            case (c, _) => c
        };
        // 画素の升目に吸着させる（静的な絵と動く絵が同じ値を見るので、両者はずれない）。
        let snap = (App.Internal.RecFields.lookOf(r)#pixelSnap)(world);
        // 画面の画素に載せたいので、zoom を掛けた後の値で丸める（world 座標で丸めるだけでは
        // zoom が整数でないときに半画素ずれが残る）。
        let unit = snap * CameraRig.safeZoom(z);
        let snapped = if (not Float64.isFinite(unit) or unit <= 0.0) center
                      else Option.map(c -> { x = Float64.round(c#x * CameraRig.safeZoom(z)) / CameraRig.safeZoom(z),
                                             y = Float64.round(c#y * CameraRig.safeZoom(z)) / CameraRig.safeZoom(z) }, center);
        (snapped, z)
}
