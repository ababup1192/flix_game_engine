// App.Internal.Paint.renderFrame の 1 コマを、描き手の偽物の上で流して頼みを集める口（描く所のテストが共に使う）。

mod RenderStub {

    /// 描き手が受けた頼み。
    pub enum RenderOp with Eq, ToString {
        /// Pass を開いた（その名前）。
        case Begin(String)
        /// renderCommands（静的層の依頼の id・key）。
        case Render(List[(String, String)])
        /// 直前の renderCommands に ZBand.autoPreloadCover の z の描き物があった。
        case Cover
        /// fillLetterbox（広げる絵の名前）。
        case Letterbox(String)
        /// preload3d（頼みの key・groups の名前・scenes の数）。
        case Preload(String, List[String], Int32)
        /// preload3dWithin（頼みの key・予算 ms）。
        case PreloadWithin(String, Int32)
        /// drawScene3d（場面の groups の名前）。
        case Draw3d(List[String])
        /// ensureTexture（名前・key）。
        case Ensure(String, String)
        /// dropTexture（名前）。
        case Drop(String)
    }

    pub def design(): Vec2.Vec2 = { x = 8.0, y = 8.0 }

    /// 最初のコマの前の preloadBeforeLoop を流し、持ち越す (key, 進み具合) と、描き手が受けた頼みの並びを返す。
    /// steps = preload3dWithin が 1 回ごとに返す進み具合（尽きたら最後の値を返し続ける）。
    pub def preloadBeforeLoop(cmd: Option[Scene3d.PreloadCmd], steps: List[Scene3d.PreloadProgress], report: (Int32, Int32) -> Unit \ IO):
            ((Option[GameEngine.StaticKey], Scene3d.PreloadProgress), List[RenderOp]) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let log = Ref.fresh(Global, Nil);
        let left = Ref.fresh(Global, steps);
        let next = () -> match Ref.get(left) {
            case p :: Nil  => p
            case p :: rest => { Ref.put(rest, left); p }
            case Nil       => Scene3d.noPreload()
        };
        let held = run {
            App.Internal.Paint.preloadBeforeLoop(cmd, report)
        } with handler Platform.Draw3d {
            def drawScene3d(_cmd, k) = k(())
            def preload3d(_cmd, k) = k(Scene3d.noPreload())
            def preload3dWithin(c, budgetMs, k) = { Ref.put(RenderOp.PreloadWithin(c#key, budgetMs) :: Ref.get(log), log); k(next()) }
        };
        (held, List.reverse(Ref.get(log)))
    }

    /// 起動の World の先作り（bootPlanOf → preloadBoot）を流し、最初のコマの TileCache と、描き手が受けた頼みの並びを返す。
    /// progress = 描き手が preload3dWithin に返す進み具合。
    @DontInline
    pub def boot(app: App[Int32, {}], world: Int32, progress: Scene3d.PreloadProgress, report: (Int32, Int32) -> Unit \ IO):
            (App.Internal.Paint.TileCache, List[RenderOp]) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let log = Ref.fresh(Global, Nil);
        let cache = run {
            App.Internal.Paint.preloadBoot(App.Internal.Paint.bootPlanOf(app, design(), Display.desktop(design()), world), report)
        } with handler Platform.Draw3d {
            def drawScene3d(_cmd, k) = k(())
            def preload3d(_cmd, k) = k(progress)
            def preload3dWithin(cmd, budgetMs, k) = { Ref.put(RenderOp.PreloadWithin(cmd#key, budgetMs) :: Ref.get(log), log); k(progress) }
        } with handler Platform.GpuResources {
            def initTileBuffer(_instances, _k) = bug!("unused")
            def updateTileBuffer(_vaoId, _instances, _k) = bug!("unused")
            def ensureTexture(_name, _key, _w, _h, _argb, k) = k(())
            def dropTexture(_name, k) = k(())
            def ensureGlyphs(_textureName, _codepoints, k) = k(())
            def getFontAtlas(_name, k) = k(atlas())
            def getTextureInfo(_name, k) = k(None)
            def buildProgram(_spec, k) = k(GpuHandle.wrapShaderProgram(0))
        };
        (cache, List.reverse(Ref.get(log)))
    }

    pub def atlas(): FontAtlas =
        { textureName = "", fontSize = 1.0, textureSize = 1.0, ascent = 0.0, descent = 0.0, lineGap = 0.0, effectRange = 0.0, glyphs = Map.empty() }

    def nameOf(g: Scene3d.StaticGroup): String = Scene3d.staticGroupFieldsOf(g)#name

    def isCover(d: DrawCmd.Drawable): Bool = DrawCmd.zIndexOf(d) == ZBand.autoPreloadCover()

    // WhyNot: renderFrame を frame の run の中へ直に書かない — run の本体の閉包へ renderFrame が展開され、frame を呼ぶ所ごとに同じ大きなコードが生まれる。
    @DontInline
    def paint(app: App[Int32, {}], warn: WarnSink.WarnSink, display: Display.Display, world: Int32, cache: App.Internal.Paint.TileCache):
            (App.Internal.Paint.TileCache, Option[Int64], Bool) \ Platform.Rendering + RenderTarget.Target + IO =
        App.Internal.Paint.renderFrame(app, warn, None, design(), display, world, App.Internal.Paint.plainLook(Nil), cache, None, false)

    /// design の窓 display で world の 1 コマを流し、次のコマの TileCache と、描き手が受けた頼みの並びを返す。
    /// preload = 描き手が preload3d に返す進み具合・warn = 知らせの受け手。
    pub def frame(app: App[Int32, {}], display: Display.Display, world: Int32, cache: App.Internal.Paint.TileCache,
                  preload: Scene3d.PreloadProgress, warn: WarnSink.WarnSink): (App.Internal.Paint.TileCache, List[RenderOp]) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        frameKeeping(Ref.fresh(Global, Nil), app, display, world, cache, preload, warn)
    }

    /// frame と同じで、描き手が受けた静的層の依頼そのものも statics へ残す。
    // WhyNot: 呼ぶ所へインライン展開させない — 4 つの handler の閉包が、frame を呼ぶテストの def ごとに書き写されてコード生成が重くなる。
    @DontInline
    pub def frameKeeping(statics: Ref[List[GameEngine.StaticLayerCmd], Global], app: App[Int32, {}], display: Display.Display,
                         world: Int32, cache: App.Internal.Paint.TileCache, preload: Scene3d.PreloadProgress,
                         warn: WarnSink.WarnSink): (App.Internal.Paint.TileCache, List[RenderOp]) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let log = Ref.fresh(Global, Nil);
        let note = op -> Ref.put(op :: Ref.get(log), log);
        let (next, _, _) = run {
            paint(app, warn, display, world, cache)
        } with handler RenderTarget.Target {
            def beginTarget(spec, k) = { note(RenderOp.Begin(spec#name)); k(()) }
            def endTarget(k) = k(())
            def pixelScale(k) = k(1.0)
        } with handler Platform.Draw2d {
            def renderCommands(sprites, _tileMaps, polygons, staticLayers, k) = {
                note(RenderOp.Render(List.map(l -> (l#id, l#key), staticLayers)));
                Ref.put(staticLayers, statics);
                if (List.exists(isCover, sprites) or List.exists(p -> p#zIndex == ZBand.autoPreloadCover(), polygons)) note(RenderOp.Cover) else ();
                k(())
            }
            def drawSurface(_cmd, k) = k(())
            def drawMultiMesh2d(_cmd, k) = k(())
            def fillLetterbox(texture, k) = { note(RenderOp.Letterbox(texture)); k(()) }
        } with handler Platform.Draw3d {
            def drawScene3d(cmd, k) = { note(RenderOp.Draw3d(List.map(nameOf, cmd#scene#groups))); k(()) }
            def preload3d(cmd, k) = { note(RenderOp.Preload(cmd#key, List.map(nameOf, (cmd#groups)()), List.length((cmd#scenes)()))); k(preload) }
            def preload3dWithin(cmd, budgetMs, k) = { note(RenderOp.PreloadWithin(cmd#key, budgetMs)); k(preload) }
        } with handler Platform.GpuResources {
            def initTileBuffer(_instances, _k) = bug!("unused")
            def updateTileBuffer(_vaoId, _instances, _k) = bug!("unused")
            def ensureTexture(name, key, _w, _h, _argb, k) = { note(RenderOp.Ensure(name, key)); k(()) }
            def dropTexture(name, k) = { note(RenderOp.Drop(name)); k(()) }
            def ensureGlyphs(_textureName, _codepoints, k) = k(())
            def getFontAtlas(_name, k) = k(atlas())
            def getTextureInfo(_name, k) = k(None)
            def buildProgram(_spec, k) = k(GpuHandle.wrapShaderProgram(0))
        };
        (next, List.reverse(Ref.get(log)))
    }
}
