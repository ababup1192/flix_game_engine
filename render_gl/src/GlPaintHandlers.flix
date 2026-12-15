// GlPaintHandlers — 塗りのコア（RenderPaint）で受ける Platform の描く effect・GPU の資源・診断・RenderTarget.Target の handler。
// ウィンドウありの描き手（LwjglLayer）とウィンドウなしの描き手（GlOffscreen）が同じ物を重ねて使う（画面の大きさの読み方と、画面へ塗ったコマの始末を引数で渡す）。
//
// WhyNot Draw2d・Draw3d・GpuResources を 1 つの handler にまとめない: op を 1 つ足した時に止まる handler を、その effect の物だけにする。
// 代わりに、積む op（drawSurface・drawScene3d）と出す op（renderCommands）が分け合う状態はどれも同じ paint に置くので、
// 3 つには同じ paint を渡す（Platform の頭の「同じ handler の組から張る」）。

mod GlPaintHandlers {
    import fge.gl.GlContext
    import java.lang.System

    /// GPU の資源（タイルのバッファ・テクスチャ・字・シェーダーのプログラム）を paint の登録簿で受ける。
    pub def handleGpuResources(gl: GlContext, paint: RenderPaint.GlPaint.Paint, fonts: RenderPaint.Fonts, f: Unit -> a \ ef): a \ (ef - Platform.GpuResources) + IO =
        run f() with handler Platform.GpuResources {
            def initTileBuffer(instances, k) = k(RenderPaint.GlPaint.initTileBuffer(gl, paint, instances))
            def updateTileBuffer(vaoId, instances, k) = k(RenderPaint.GlPaint.updateTileBuffer(gl, paint, vaoId, instances))
            def ensureTexture(name, key, width, height, argb, k) = {
                RenderPaint.GlPaint.ensureTexture(gl, paint, name, key, width, height, argb);
                k(())
            }
            def dropTexture(name, k) = {
                RenderPaint.GlPaint.dropTexture(gl, paint, name);
                k(())
            }
            def ensureGlyphs(textureName, codepoints, k) = {
                RenderPaint.ensureGlyphs(fonts, textureName, codepoints);
                if (Set.isEmpty(codepoints)) ()
                else RenderPaint.GlPaint.noteDiagnostics(paint, d -> { glyphsAdded = d#glyphsAdded + Set.size(codepoints) | d });
                k(())
            }
            def getFontAtlas(name, k) = k(RenderPaint.fontAtlas(fonts, name))
            def getTextureInfo(name, k) = {
                RenderPaint.GlPaint.ensureRadialBuiltinNamed(gl, paint, name);
                k(RenderPaint.GlPaint.textureInfo(paint, name))
            }
            def buildProgram(spec, k) = k(RenderPaint.GlPaint.buildProgram(gl, paint, spec))
        }

    /// 2D の描き物の列を paint で塗る。framebufferSize = 今の描き先の画素の大きさ。
    /// onScreen = 画面（レンダーターゲットの外）へ塗った時に、塗りの始まりと終わりの時刻（System.nanoTime）を受け取る。
    pub def handleDraw2d(gl: GlContext, paint: RenderPaint.GlPaint.Paint, framebufferSize: Unit -> (Int32, Int32) \ fx,
                         onScreen: (Int64, Int64) -> Unit \ fx, f: Unit -> a \ ef): a \ (ef - Platform.Draw2d) + fx + IO =
        run f() with handler Platform.Draw2d {
            def renderCommands(sprites, tileMaps, polygons, staticLayers, k) = {
                let (fbW, fbH) = framebufferSize();
                let groups = RenderPaint.GlPaint.pendingMultiMeshCount(paint);
                let paintFrom = System.nanoTime();
                let toScreen = RenderPaint.GlPaint.submitFrame(gl, paint, fbW, fbH, sprites, tileMaps, polygons, staticLayers);
                let paintTo = System.nanoTime();
                RenderPaint.GlPaint.noteFrame(paint, paintTo - paintFrom, 0i64,
                    () -> List.length(sprites) + groups + List.length(polygons) + List.length(tileMaps));
                if (toScreen) onScreen(paintFrom, paintTo) else ();
                k(())
            }
            def drawSurface(cmd, k) = {
                RenderPaint.GlPaint.queueSurface(paint, cmd);
                k(())
            }
            def drawMultiMesh2d(cmd, k) = {
                RenderPaint.GlPaint.queueMultiMesh2d(paint, cmd);
                k(())
            }
            def fillLetterbox(texture, k) = {
                RenderPaint.GlPaint.queueLetterbox(paint, texture);
                k(())
            }
        }

    /// 3D の場面を paint の列へ積む（出すのは同じ paint の Draw2d.renderCommands）。ahead = 先に作る宣言を受けて作るか
    /// （偽なら何もせず済んだ進み具合を返す。撮る文脈 — 1 枚撮り・dt を固定したウィンドウ・撮る頁 — で偽にする）。
    pub def handleDraw3d(ahead: Bool, paint: RenderPaint.GlPaint.Paint, f: Unit -> a \ ef): a \ (ef - Platform.Draw3d) + IO =
        handleDraw3dWith(ahead, ahead, paint, f)

    /// handleDraw3d の、最初のコマの前の先作り（preload3dWithin）だけを aheadBeforeLoop で別に決める版。
    /// 撮る文脈でも前の先作りだけを通して、その絵を同期の道と比べる（ループの中の先作りは ahead のまま偽にして、黒の明けるコマを揺らさない）。
    pub def handleDraw3dWith(ahead: Bool, aheadBeforeLoop: Bool, paint: RenderPaint.GlPaint.Paint, f: Unit -> a \ ef): a \ (ef - Platform.Draw3d) + IO =
        run f() with handler Platform.Draw3d {
            def drawScene3d(cmd, k) = {
                RenderPaint.GlPaint.queueScene3d(paint, cmd);
                k(())
            }
            def preload3d(cmd, k) = if (ahead) k(RenderPaint.GlPaint.preloadScene3d(paint, cmd)) else k(Scene3d.noPreload())
            def preload3dWithin(cmd, budgetMs, k) = if (aheadBeforeLoop) k(RenderPaint.GlPaint.preloadScene3dWithin(paint, cmd, budgetMs)) else k(Scene3d.noPreload())
        }

    /// 1 コマごとの描く側の診断を paint で集める。
    pub def handleDiagnostics(paint: RenderPaint.GlPaint.Paint, f: Unit -> a \ ef): a \ (ef - Platform.Diagnostics) + IO =
        run f() with handler Platform.Diagnostics {
            def setDiagnosticsEnabled(on, k) = {
                RenderPaint.GlPaint.setDiagnosticsEnabled(paint, on);
                k(())
            }
            def consumeDiagnostics(k) = k(RenderPaint.GlPaint.consumeDiagnostics(paint))
        }

    /// レンダーターゲットの切り替えを paint で受ける。framebufferSize は handleDraw2d と同じ（画素の倍率を出す元）。
    pub def handleTarget(gl: GlContext, paint: RenderPaint.GlPaint.Paint, framebufferSize: Unit -> (Int32, Int32) \ fx,
                         f: Unit -> a \ ef): a \ (ef - RenderTarget.Target) + fx + IO =
        run f() with handler RenderTarget.Target {
            def beginTarget(spec, k) = {
                RenderPaint.GlPaint.beginTarget(gl, paint, spec);
                k(())
            }
            def endTarget(k) = {
                RenderPaint.GlPaint.endTarget(gl, paint);
                k(())
            }
            def pixelScale(k) = {
                let (fbW, fbH) = framebufferSize();
                k(RenderPaint.GlPaint.pixelScaleOf(paint, fbW, fbH))
            }
        }
}
