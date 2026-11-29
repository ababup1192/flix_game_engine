// App.Internal.Paint.renderFrame の 1 コマを、描き手の偽物の上で流して頼みを集める口（描く所のテストが共に使う）。

mod RenderStub {

    /// 描き手が受けた頼み。
    pub enum RenderOp with Eq, ToString {
        /// Pass を開いた（その名前）。
        case Begin(String)
        /// renderCommands（静的層の依頼の id・key）。
        case Render(List[(String, String)])
        /// fillLetterbox（広げる絵の名前）。
        case Letterbox(String)
        /// preload3d（頼みの key）。
        case Preload(String)
    }

    pub def design(): Vec2.Vec2 = { x = 8.0, y = 8.0 }

    def atlas(): FontAtlas =
        { textureName = "", fontSize = 1.0, textureSize = 1.0, ascent = 0.0, descent = 0.0, lineGap = 0.0, glyphs = Map.empty() }

    /// design の窓 display で world の 1 コマを流し、次のコマの TileCache と、描き手が受けた頼みの並びを返す。
    /// preload = 描き手が preload3d に返す進み具合・warn = 知らせの受け手。
    pub def frame(app: App[Int32, {}], display: Display.Display, world: Int32, cache: App.Internal.Paint.TileCache,
                  preload: Scene3d.PreloadProgress, warn: String -> Unit): (App.Internal.Paint.TileCache, List[RenderOp]) \ IO =
        let log = Ref.fresh(Static, Nil);
        let note = op -> Ref.put(op :: Ref.get(log), log);
        let (next, _, _) = run {
            App.Internal.Paint.renderFrame(app, warn, None, design(), display, world,
                                           App.Internal.Paint.plainLook(Nil), cache, None, false)
        } with handler RenderTarget.Target {
            def beginTarget(spec, k) = { note(RenderOp.Begin(spec#name)); k(()) }
            def endTarget(k) = k(())
            def pixelScale(k) = k(1.0)
        } with handler Platform.Draw2d {
            def renderCommands(_sprites, _tileMaps, _polygons, staticLayers, k) = {
                note(RenderOp.Render(List.map(l -> (l#id, l#key), staticLayers)));
                k(())
            }
            def drawSurface(_cmd, k) = k(())
            def fillLetterbox(texture, k) = { note(RenderOp.Letterbox(texture)); k(()) }
        } with handler Platform.Draw3d {
            def drawScene3d(_cmd, k) = k(())
            def preload3d(cmd, k) = { note(RenderOp.Preload(cmd#key)); k(preload) }
        } with handler Platform.GpuResources {
            def initTileBuffer(_instances, _k) = bug!("unused")
            def updateTileBuffer(_vaoId, _instances, _k) = bug!("unused")
            def ensureTexture(_name, _key, _w, _h, _argb, k) = k(())
            def ensureGlyphs(_textureName, _codepoints, k) = k(())
            def getFontAtlas(_name, k) = k(atlas())
            def getTextureInfo(_name, k) = k(None)
            def buildProgram(_spec, k) = k(GpuHandle.wrapShaderProgram(0))
        };
        (next, List.reverse(Ref.get(log)))
}
