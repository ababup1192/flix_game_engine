mod WebMain {
    use fge::{App, WebFs, WebLayer}

    pub def main(): Unit \ IO =
        run {
            App.launchWithDevTools(App.DevTools.none(), Flight.app())
        } with WebLayer.withProject3d(".")
          with WebFs.runFileRead
          with WebFs.runFileWrite
}
