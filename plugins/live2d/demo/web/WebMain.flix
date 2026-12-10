// Live2D Web デモの入口（bin/fge export-web が組む）。
// Desktop の Main.flix と完全に同じ DemoGame.loadApp() を、Live2dWeb.runWeb + WebLayer + WebFs 上で起動する。
mod WebMain {
    use fge::{App, WebFs, WebLayer}

    pub def main(): Unit \ IO =
        run {
            match DemoGame.loadApp() {
                case Err(e) => println("[live2d-web] ${e}")
                case Ok(app) => App.launchWithDevTools(App.DevTools.none(), app)
            }
        } with Live2dWeb.runWeb
          with WebLayer.withProject(".")
          with WebFs.runFileRead
          with WebFs.runFileWrite
}
