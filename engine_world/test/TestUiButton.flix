// UiButton — 範囲の中の左クリックだけが押しになる・描く物に枠と地と字がある。
mod TestUiButton {

    def atlas(): FontAtlas =
        let glyph = { xOff = 0.0, yOff = 0.0, glyphW = 6.0, glyphH = 12.0, advance = 6.0, s0 = 0.0, t0 = 0.0, s1 = 0.0, t1 = 0.0 };
        { textureName = "font_ui", fontSize = 16.0, textureSize = 256.0, ascent = 12.0, descent = 4.0, lineGap = 0.0, effectRange = 0.0,
          glyphs = List.range(32, 127) |> List.map(cp -> (cp, glyph)) |> List.toMap }

    def rect(): Rect2.Rect2 = { position = { x = 10.0, y = 20.0 }, size = { x = 100.0, y = 40.0 } }

    def style(): UiButton.Style =
        { fill = Color.rgb(0.2, 0.2, 0.2), hoverFill = Color.rgb(0.4, 0.4, 0.4), border = Color.rgb(1.0, 1.0, 1.0),
          borderWidth = 2.0, textColor = Color.rgb(1.0, 1.0, 0.0), fontSize = 16.0, z = 5 }

    def makeAt(x: Float64, y: Float64, clicked: Bool, s: UiButton.Style): UiButton.Button =
        UiButton.make(atlas(), { cursor = { x = x, y = y }, clicked = clicked }, rect(), "OK", s)

    def isText(p: Render.PlacedItem): Bool = match p#item { case Render.Item.Text(_) => true case _ => false }
    def isBox(p: Render.PlacedItem): Bool = match p#item { case Render.Item.Box(_) => true case _ => false }

    @Test
    def testClickInsideIsClicked(): Unit \ Assert =
        Assert.assertEq(expected = true, makeAt(50.0, 40.0, true, style())#clicked)

    @Test
    def testClickOutsideIsNotClicked(): Unit \ Assert =
        Assert.assertEq(expected = false, makeAt(500.0, 40.0, true, style())#clicked)

    @Test
    def testHoverWithoutClickIsNotClicked(): Unit \ Assert =
        Assert.assertEq(expected = false, makeAt(50.0, 40.0, false, style())#clicked)

    @Test
    def testDrawsOneLabel(): Unit \ Assert =
        Assert.assertEq(expected = 1, List.length(List.filter(isText, makeAt(0.0, 0.0, false, style())#items)))

    @Test
    def testDrawsBorderAndFill(): Unit \ Assert =
        Assert.assertEq(expected = 2, List.length(List.filter(isBox, makeAt(0.0, 0.0, false, style())#items)))

    @Test
    def testNoBorderWidthDrawsFillOnly(): Unit \ Assert =
        Assert.assertEq(expected = 1, List.length(List.filter(isBox, makeAt(0.0, 0.0, false, { borderWidth = 0.0 | style() })#items)))

    @Test
    def testPanelHasNoText(): Unit \ Assert =
        Assert.assertEq(expected = 0, List.length(List.filter(isText, UiButton.panel(rect(), style()))))
}
