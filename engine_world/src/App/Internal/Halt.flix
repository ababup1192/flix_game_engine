// App.Internal.Halt — F8 で止めた画面の 1 コマ（時間スクラブ・ズームとパン・矩形の注釈の書き出し）と、止めた画面の描き方。
// ゲームからは呼ばない（App の中身。ゲームの src・test で App.Internal. を書くと lint が止める）。
pub mod App.Internal.Halt {

    /// 一時停止中に扱う 1 フレームぶんの描画チャンネル（エンジンへそのまま渡せる形）。
    type alias DebugChannels = {
        drawables = List[GameEngine.Drawable],
        tileMaps = List[GameEngine.TileMapRenderCmd],
        polygons = List[GameEngine.PolygonRenderCmd]
    }

    /// 一時停止中の 1 フレーム。← → の時間スクラブで表示する瞬間を選び、マウスを読んで
    /// ズーム・パン・ドラッグを進め、矩形が確定したら「表示中の瞬間」の注釈一式を書き出し、
    /// その World の絵に見え方とドラッグ中の矩形を重ねて描く。
    /// World には一切触れない（凍結中の絵は選んだ World から毎フレーム投影し直す）。
    /// view のゲームは走っている間と同じ renderFrame で描く（見え方だけが pausedLook）。
    /// debugView（生チャンネル投影）のゲームは描画命令へ見え方を掛ける（renderPaused）。
    /// 塗ったコマを画面へ出す（presentFrame）のは呼ぶ側。saveAnnotation は注釈を書き出す開発の道具（書いたフォルダ。持たなければ None）。
    pub def pausedStep(gameApp: App[w, ef], saveAnnotation: GameEngine.AnnotationRequest -> Option[String] \ efTools, warnOnce: WarnSink.WarnSink, design: Vec2.Vec2, display: Display.Display, world: w, history: List[w], frame: App.Frame,
                       cameraEntry: Bool, anno: Annotate.State, painted: App.Internal.Paint.Painted):
            (Annotate.State, Option[String], App.Internal.Paint.Painted) \ (ef + Platform.Input + Platform.Rendering + RenderTarget.Target + efTools + IO) =
        let r = App.rec(gameApp);
        let historyLen = Int32.max(1, List.length(history));
        let arrowed = Annotate.scrubStep(
            { back = App.isDown(GameEngine.Key.Left, frame),
              backEdge = App.justPressed(GameEngine.Key.Left, frame),
              fwd = App.isDown(GameEngine.Key.Right, frame),
              fwdEdge = App.justPressed(GameEngine.Key.Right, frame) },
            historyLen, anno);
        let scrubbed = Annotate.jumpStep(
            { home = App.justPressed(GameEngine.Key.Home, frame),
              end = App.justPressed(GameEngine.Key.End, frame),
              next = App.justPressed(GameEngine.Key.RightBracket, frame),
              prev = App.justPressed(GameEngine.Key.LeftBracket, frame),
              play = App.justPressed(GameEngine.Key.P, frame) },
            historyLen, arrowed);
        let displayed = App.worldAt(history, scrubbed#scrub, world);
        // WhyNot: 3D の主役を毎コマの木（frame）から引かない — 入るコマではまだ組んでいない。止めた World の絵で足りる。
        let enterCamera = () -> {
            let flat = gameCameraOf(r, design, displayed);
            match App.Internal.RecFields.lookOf(r)#view {
                case Some(v) =>
                    let atlas = Platform.GpuResources.getFontAtlas("default");
                    let items = App.Internal.Paint.sceneItems(gameApp, design, display, atlas, warnOnce, frame#diagnostics, displayed, App.Internal.RecFields.viewFnOf(v));
                    App.Internal.FreeCamera3d.enter(design, App.Internal.FreeCamera3d.scenesOf(Render.passPlan(Nil), items), flat)
                case None => Annotate.FreeCamera.Flat(flat)
            }
        };
        let toggled = App.Internal.FreeCamera3d.afterToggle(scrubbed#freeCamera,
                          App.Internal.FreeCamera3d.toggle(scrubbed#freeCamera, App.justPressed(GameEngine.Key.C, frame), cameraEntry, enterCamera), scrubbed);
        let app = freeCameraApp(gameApp, App.Internal.FreeCamera3d.flatOf(toggled#freeCamera));
        // WhyNot: マウスを frame から取らない — frame は pollEvents の前に組むので 1 コマ古く、止めたコマの frame#cursor はキャプチャした時の位置で止まっている。
        let input = { cursor = Platform.Input.getMousePosition(),
                      leftDown = Platform.Input.isMouseButtonPressed(GameEngine.MouseButton.Left),
                      middleDown = Platform.Input.isMouseButtonPressed(GameEngine.MouseButton.Middle),
                      spaceDown = App.isDown(GameEngine.Key.Space, frame),
                      // ホイールは loop が Frame へ埋め込んだ後なので、二度読みせず frame から引く
                      scroll = frame#wheel,
                      design = design };
        let keys = { right = Platform.Input.isMouseButtonPressed(GameEngine.MouseButton.Right),
                     alt = App.isDown(GameEngine.Key.LeftAlt, frame) or App.isDown(GameEngine.Key.RightAlt, frame),
                     shift = App.isDown(GameEngine.Key.LeftShift, frame) or App.isDown(GameEngine.Key.RightShift, frame) };
        let (next, emitted) = annotateStep(input, keys, toggled);
        // 注釈のフレーム番号は「表示中の瞬間」のもの（スクラブぶんを引く）
        let shownFrame = next#frame - Int32.toInt64(next#scrub);
        // 矩形が確定した瞬間だけ、表示中の World をゲームのダンプ関数でテキスト化する
        // （world.json としてチケットに同梱。繋がれていなければ空 = 同梱しない）
        let dumpText = match (emitted, App.Internal.RecFields.toolsOf(r)#worldDump) {
            case (Some(rect), Some(f)) => f(rect, displayed)
            case _                     => ""
        };
        let context = match (emitted, App.Internal.RecFields.annotationContextOf(r)) {
            case (Some(_), Some(f)) => f(displayed)
            case _                  => Annotate.noContext()
        };
        let dump = { text = dumpText, context = context };
        match Option.map(App.Internal.RecFields.viewFnOf, App.Internal.RecFields.lookOf(r)#view) {
            case Some(toItems) =>
                // 注釈に残す物（等倍の描画命令・当たり）は、矩形が確定したフレームだけ組む。
                // 絵は displayed（スクラブで表示中の瞬間）から導く — 注釈の hits も同じ items を使う。
                // 止めている間も本編と同じ renderFrame で 1 コマ全部を描く（シェーダー面・レンダーターゲット・
                // 字の用意も同じ規則）。ズーム・パンは描く前の絵に掛ける（pausedLook）。
                let paint = (look, p) -> {
                    let (cache, seen, warned) = App.Internal.Paint.renderFrame(app, warnOnce, frame#diagnostics, design, display, displayed, look,
                                                            p#tileCache, p#glyphSeen, p#budgetWarned);
                    { tileCache = cache, glyphSeen = seen, budgetWarned = warned }
                };
                // 矩形が確定したフレームは、等倍・重ね物無しのコマを先に塗ってからスクリーンショットを撮る
                // （saveAnnotation は直前に塗ったコマを撮る）。当たりは同じ瞬間の絵から等倍で数える。
                let (saved, afterShot) = match emitted {
                    case Some(rect) =>
                        let shotPainted = paint(App.Internal.Paint.plainLook(Nil), painted);
                        let atlas = Platform.GpuResources.getFontAtlas("default");
                        let items = List.append(App.Internal.Paint.tilePausedItems(app, design, displayed),
                                    List.append(App.Internal.Paint.sceneItems(app, design, display, atlas, warnOnce, frame#diagnostics, displayed, toItems),
                                                App.Internal.Paint.staticPausedItems(app, design, displayed)));
                        let hitList = Annotate.hits(name -> Platform.GpuResources.getTextureInfo(name), rect, items);
                        (saveAnnotation(buildAnnotationRequest(design, rect, shownFrame, dump, hitList)), shotPainted)
                    case None => (None, painted)
                };
                let shown = toastAfter(emitted, saved, next);
                (shown, saved, paint(pausedLook(design, input#cursor, historyLen, shown), afterShot))
            case None => match App.Internal.RecFields.debugViewOf(r) {
                case Some((fontName, toChannels)) =>
                    let atlas = Platform.GpuResources.getFontAtlas(fontName);
                    let (drawables, tileMaps, polygons) = toChannels(displayed);
                    let hitList = match emitted {
                        case Some(rect) =>
                            Annotate.hitsFromDrawables(name -> Platform.GpuResources.getTextureInfo(name), rect, drawables)
                        case None => Nil
                    };
                    let (shown, saved) = finishPaused(saveAnnotation, { design = design, cursor = input#cursor, atlas = atlas,
                                                         historyLen = historyLen, shownFrame = shownFrame },
                                                       next, emitted, dump,
                                                       { drawables = drawables, tileMaps = tileMaps, polygons = polygons }, hitList);
                    (shown, saved, painted)
                case None => (next, None, painted)
            }
        }

    /// 止めた画面のマウス 1 手。自由カメラ中は左・中・右ボタンのドラッグとホイールがカメラを動かす
    /// （操作の割り当ては FreeCamera3d.gesture）。矩形の注釈はカメラモードを出てから。虫眼鏡（Annotate の zoom・pan）は等倍のまま。
    def annotateStep(input: Annotate.MouseInput, keys: { right = Bool, alt = Bool, shift = Bool }, state: Annotate.State): (Annotate.State, Option[Rect2.Rect2]) =
        match state#freeCamera {
            case None => Annotate.step(input, state)
            case Some(camera) =>
                let dragging = input#leftDown or input#middleDown or keys#right;
                let drag = if (dragging and state#prevPanActive) Vec2.sub(input#cursor, state#prevMouse) else Vec2.zero();
                let g = App.Internal.FreeCamera3d.gesture({ left = input#leftDown, middle = input#middleDown, right = keys#right,
                                                            alt = keys#alt, shift = keys#shift, space = input#spaceDown,
                                                            drag = drag, scroll = input#scroll });
                let moved = App.Internal.FreeCamera3d.step(camera, g, { cursorFromCenter = Vec2.sub(input#cursor, Vec2.div(input#design, 2.0)),
                                                                        height = input#design#y });
                let (next, emitted) = Annotate.step({ leftDown = false, middleDown = false,
                                                      spaceDown = false, scroll = 0.0 | input }, state);
                // WhyNot: prevPanActive を欄に分けない — 入退場のコマでも prevMouse は毎コマ更新されるので、持ち替えても差分は 1 コマぶんで跳ばない。
                ({ freeCamera = Some(moved), prevPanActive = dragging | next }, emitted)
        }

    /// 止めた瞬間の World で、ゲームのカメラが映している中心と倍率（カメラの無いゲームは画面中央・等倍）。
    def gameCameraOf(r: App.Rec[w, ef], design: Vec2.Vec2, world: w): { center = Vec2.Vec2, zoom = Float64 } \ ef =
        let (center, zoom) = App.Internal.Paint.resolvedCamera(r, world, design);
        { center = Option.getWithDefault(Vec2.div(design, 2.0), center), zoom = zoom }

    /// 自由カメラの間だけ、App のカメラと倍率の欄を差し替える（World には触れない）。
    /// カメラの範囲（レベルの端）は外す: 端の外まで見渡すのが目的。
    def freeCameraApp(app: App[w, ef], camera: Option[{ center = Vec2.Vec2, zoom = Float64 }]): App[w, ef] =
        match camera {
            case None => app
            case Some(c) =>
                let free = App.withCamera(_ -> c#center, App.withZoom(_ -> c#zoom, app));
                App.App(App.Internal.RecFields.mapLook(g -> { cameraBounds = None | g }, App.rec(free)))
        }

    /// 注釈を書き出したフレームは保存先のトーストを出し、それ以外はトーストの残りを 1 フレーム減らす。
    def toastAfter(emitted: Option[Rect2.Rect2], saved: Option[String], anno: Annotate.State): Annotate.State =
        match (emitted, saved) {
            case (Some(_), Some(path)) => Annotate.showToast("Saved debug file\n${path}", anno)
            case (Some(_), None)       => anno
            case (None, _)             => Annotate.tickToast(anno)
        }

    /// 止めている間の見え方: ズーム・パン（anno の zoom と pan）と、ドラッグ中の矩形（見え方と一緒に動く）・
    /// 保存のトーストとスクラブの位置（見え方の後に重ね、ズーム中も画面に固定）。
    /// デバッグの小物の字は組み込みフォント — ゲームのフォントは出た字から順に用意するので、
    /// 用意の無い字が欠けうる。組み込みフォントは常に全部そろっている。
    def pausedLook(design: Vec2.Vec2, cursor: Vec2.Vec2, historyLen: Int32, anno: Annotate.State): App.Internal.Paint.Look =
        let view = Annotate.viewOf(design, anno);
        // WhyNot: 字を出さないコマにもアトラスを作らない — 止めている間は毎コマ通り、作るたびに字の表を解き直す。
        let debugAtlas = lazy BootFont.atlas();
        let toast = match anno#toast {
            case Some(t) => Annotate.toastItems(force debugAtlas, (force debugAtlas)#fontSize, t#message)
            case None    => Nil
        };
        let scrub = if (anno#scrub > 0 and anno#scrubShow > 0)
                        Annotate.scrubIndicatorItems(force debugAtlas, (force debugAtlas)#fontSize, design, anno#scrub, historyLen)
                    else Nil;
        { view = view,
          inspected = match anno#dragStart {
              case Some(start) => Annotate.overlayItems(start, Annotate.toDesign(view, cursor))
              case None        => Nil
          },
          fixed = List.append(toast, List.append(scrub, Annotate.heavyBandItems(design, anno#scrub, historyLen, anno#heavy))), fixedAlpha = 0.0, physicsAlpha = 0.0,
          camera3d = App.Internal.FreeCamera3d.poseOf(anno#freeCamera) }

    /// debugView のゲームの一時停止フレームの締め: 矩形が確定していれば注釈を書き出してトーストを出し、凍結画面を描く。
    /// 返すのは次の停止の状態と、書き出したチケットのフォルダ（遊んだ記録の写しを入れる所）。
    def finishPaused(saveAnnotation: GameEngine.AnnotationRequest -> Option[String] \ efTools, ctx: { design = Vec2.Vec2, cursor = Vec2.Vec2, atlas = FontAtlas,
                            historyLen = Int32, shownFrame = Int64 },
                     anno: Annotate.State, emitted: Option[Rect2.Rect2],
                     dump: { text = String, context = Annotate.Table },
                     channels: DebugChannels, hitList: List[Annotate.Hit]): (Annotate.State, Option[String]) \ (Platform.Draw2d + efTools) =
        // saveAnnotation は直前に塗ったコマを撮るので、等倍・重ね物無しのコマを先に塗る。
        let saved = match emitted {
            case Some(rect) =>
                Platform.Draw2d.renderCommands(channels#drawables, channels#tileMaps, channels#polygons, Nil);
                saveAnnotation(buildAnnotationRequest(ctx#design, rect, ctx#shownFrame, dump, hitList))
            case None => None
        };
        let shown = toastAfter(emitted, saved, anno);
        renderPaused(ctx, shown, channels);
        (shown, saved)

    /// 確定した矩形の注釈一式（JSON・README の要約）を、開発の道具の saveAnnotation へ渡す依頼に組む。
    /// ファイルへの書き出しとスクリーンショット撮影・シャッター音は道具（デスクトップは Platform.Annotation の handler）が引き受ける。
    def buildAnnotationRequest(design: Vec2.Vec2, rect: Rect2.Rect2, frameNo: Int64,
                               dump: { text = String, context = Annotate.Table },
                               hitList: List[Annotate.Hit]): GameEngine.AnnotationRequest =
        let dumpText = dump#text;
        let body = Annotate.readmeBodyWith(dump#context, { frame = frameNo, rect = rect }, hitList);
        {
            frame = frameNo, rect = rect,
            json = Annotate.annotationJsonWith(dump#context, { frame = frameNo, design = design, rect = rect }, hitList),
            readmeBody = if (dumpText == "") body else body + "\n- シム状態のダンプ: world.json",
            worldDump = dumpText }

    /// debugView のゲームの凍結中の絵を描く: ドラッグ中の矩形を重ね、ズーム・パンを適用して描画命令にする。
    /// 保存完了メッセージとスクラブ位置は見え方の適用後に重ねるので、ズーム中も画面に固定される。
    /// 等倍・ずらし無し・表示物無しのときは通常描画と同じ命令列になる。
    def renderPaused(ctx: { design = Vec2.Vec2, cursor = Vec2.Vec2, atlas = FontAtlas,
                            historyLen = Int32, shownFrame = Int64 },
                     anno: Annotate.State, channels: DebugChannels): Unit \ Platform.Draw2d =
        let view = Annotate.viewOf(ctx#design, anno);
        let overlay = match anno#dragStart {
            case Some(start) => Annotate.overlayItems(start, Annotate.toDesign(view, ctx#cursor))
            case None        => Nil
        };
        let (overlaySprites, overlayPolygons) = Render.draw(overlay);
        // デバッグの小物はゲームのフォントを使わない。ゲームのフォントは「出た字から順に用意する」
        // ので、まだ用意されていない字は出せず、しかもこの停止中の経路は追加で作ることを頼まない。
        // 組み込みフォント（常に全部そろっているドット絵の字）を決め打ちで使う。
        let debugAtlas = lazy BootFont.atlas();
        let toastPlaced = match anno#toast {
            case Some(t) => Annotate.toastItems(force debugAtlas, (force debugAtlas)#fontSize, t#message)
            case None    => Nil
        };
        let scrubPlaced = if (anno#scrub > 0 and anno#scrubShow > 0)
                              Annotate.scrubIndicatorItems(force debugAtlas, (force debugAtlas)#fontSize, ctx#design,
                                                           anno#scrub, ctx#historyLen)
                          else Nil;
        let (fixedSprites, fixedPolygons) = Render.draw(List.append(toastPlaced, scrubPlaced));
        // debugView のゲームは静的レイヤー（withStaticLayers）を持たないので、retained の静的依頼は無し（Nil）。
        Platform.Draw2d.renderCommands(
            List.append(Annotate.applyInspect(view, List.append(channels#drawables, overlaySprites)), fixedSprites),
            Annotate.applyInspectTiles(view, channels#tileMaps),
            List.append(Annotate.applyInspectPoly(view, List.append(channels#polygons, overlayPolygons)), fixedPolygons),
            Nil)
}
