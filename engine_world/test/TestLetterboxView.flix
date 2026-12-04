// App.withLetterboxView: 窓の比が design と違うコマだけ、その絵を Pass へ描いてから描き手に余りへ広げるよう頼む所（App.Internal.Paint.renderFrame）。

mod TestLetterboxView {

    def design(): Vec2.Vec2 = { x = 8.0, y = 8.0 }

    /// design と同じ比の窓（余りが無い）。
    def square(): Display.Display = Display.desktop(design())

    /// design の倍の幅の窓（左右に余りが出る）。
    def wide(): Display.Display = { size = { x = 16.0, y = 8.0 } | Display.desktop(design()) }

    def drawing(app: App[Int32, ef]): App[Int32, ef] =
        app |> App.withView((_ctx, _world) -> checked_ecast(Nil))

    def withLetterbox(app: App[Int32, ef]): App[Int32, ef] =
        app |> App.withLetterboxView((_ctx, _world) -> checked_ecast(Nil))

    /// display の窓で app の 1 コマを流し、描き手が受けた op の並び（begin:<名前> = Pass を開く・render = renderCommands・letterbox:<名前> = fillLetterbox）。
    def opsOn(display: Display.Display, app: App[Int32, {}]): List[String] \ IO =
        snd(RenderStub.frame(app, display, 0, App.Internal.Paint.freshTileCache(), Scene3d.noPreload(), WarnSink.quiet()))
            |> List.filterMap(op -> match op {
                case RenderStub.RenderOp.Begin(name)        => Some("begin:${name}")
                case RenderStub.RenderOp.Render(_)          => Some("render")
                case RenderStub.RenderOp.Letterbox(texture) => Some("letterbox:${texture}")
                case _                                      => None
            })

    /// 余りのある窓では、絵を Pass に描き、広げる頼みを本編の renderCommands より先に出す。
    @Test
    def testWideWindowPaintsLetterboxBeforeTheScreen(): Unit \ {Assert, IO} =
        let name = App.Internal.Paint.letterboxTarget();
        Assert.assertEq(expected = "begin:${name}" :: "render" :: "letterbox:${name}" :: "render" :: Nil,
                        opsOn(wide(), App.make(0) |> drawing |> withLetterbox))

    /// 窓の比が design と同じなら、絵を描かず頼みも出さない。
    @Test
    def testSameAspectSkipsTheLetterbox(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "render" :: Nil, opsOn(square(), App.make(0) |> drawing |> withLetterbox))

    /// withLetterboxView の無い App は、余りのある窓でも頼みを出さない（余りは描き手が黒で塗る）。
    @Test
    def testNoLetterboxViewSendsNothing(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = "render" :: Nil, opsOn(wide(), App.make(0) |> drawing))

    /// design の倍の幅の窓には余りがある。
    @Test
    def testWideWindowIsLetterboxed(): Unit \ Assert =
        Assert.assertTrue(App.Internal.Paint.isLetterboxed(wide(), design()))

    /// 比の違いが 0.5% 以内の窓は余りと見なさない。
    @Test
    def testTinyDifferenceIsNotLetterboxed(): Unit \ Assert =
        Assert.assertFalse(App.Internal.Paint.isLetterboxed({ size = { x = 8.02, y = 8.0 } | Display.desktop(design()) }, design()))
}
