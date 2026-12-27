/// 画面の UI（表紙・操作の案内・終了の確認）。ボタン・一覧・HUD はここに足す。選び・決定・戻るはキー・マウス・指のどれでもエンジンが受ける。
mod MenuView {

    use fge::{NamedItems, Ui}

    pub type alias In = { onTitle = Bool, askingQuit = Bool }

    pub def inputOf(w: World.World): In = { onTitle = World.isTitle(w), askingQuit = World.isAskingQuit(w) }

    pub def view(res: Res.Res, w: In): Ui.Node[World.Press] =
        // WhyNot: 確認の窓を遊びの表示に重ねない。後ろの表示の並びが、窓の出入りで動かないようにする。
        if (w#askingQuit) {
            let g = GameDoc.rec(res#game);
            Ui.confirm({ question = g#quitPrompt, yes = (g#quitYes, World.Press.QuitYes), no = (g#quitNo, World.Press.QuitNo) })
                |> NamedItems.withUiName(ScreenPart.Kind.QuitPrompt)
        }
        else if (w#onTitle) title(res)
        else controls(res)

    def title(res: Res.Res): Ui.Node[World.Press] =
        let g = GameDoc.rec(res#game);
        let card = Ui.panel(Ui.Surface.Window, Ui.column(
                Ui.text(Ui.Role.Display, g#title) ::
                (Ui.button(g#startLabel, World.Press.Start) |> Ui.initialFocus |> Ui.minWidth(120.0)) :: Nil)
            |> Ui.gap(Ui.Gap.Large) |> Ui.align(Ui.Align.Center) |> Ui.textAlign(Ui.TextAlign.Center))
            |> Ui.padding(Ui.Gap.Large) |> Ui.minWidth(240.0) |> Ui.maxWidth(World.width() - 40.0)
            |> Ui.anchor(Ui.Align.Center, Ui.Align.Start);
        Ui.stack(card :: Nil) |> Ui.padding(Ui.Gap.Px(28.0)) |> Ui.fill |> NamedItems.withUiName(ScreenPart.Kind.Title)

    def controls(res: Res.Res): Ui.Node[World.Press] =
        let g = GameDoc.rec(res#game);
        let hints = Ui.keyHints(("WASD", g#moveLabel) :: ("Space", g#jumpLabel) :: ("Mouse", g#lookLabel) :: ("Esc", g#quitYes) :: Nil)
            |> Ui.gap(Ui.Gap.Large) |> Ui.anchor(Ui.Align.Center, Ui.Align.End) |> NamedItems.withUiName(ScreenPart.Kind.Controls);
        Ui.stack(hints :: Nil) |> Ui.padding(Ui.Gap.Px(6.0)) |> Ui.fill
}
