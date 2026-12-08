// ブラウザ版の入口（bin/fge export-web だけが組む。src の外に置くのは、デスクトップの make check / make test の木に入れないため）。
// Main と同じ Game.app を、開発の道具なし（App.DevTools.none）でブラウザの handler 一式（WebLayer・WebFs）の上に走らせる。
mod WebMain {
    use fge::{App, Resources, WebFs, WebLayer}

    pub def main(): Unit \ IO =
        run {
            App.launchWithDevTools(App.DevTools.none(), Game.app(Controls.loadDocs())
                // WhyNot: Esc ですぐ終了にしない — デスクトップと同じく終了の確認（World.askQuit）で「はい」を選んだ時だけ終わる。
                |> App.withCloseRequest(Resources.mapWorld((_, w) -> World.askQuit(w)))
                |> App.quitWhen((_, h) -> Resources.read((_, w) -> World.isQuitting(w), h)))
        } with WebLayer.withProject3d(".")
          with WebFs.runFileRead
          with WebFs.runFileWrite
}
