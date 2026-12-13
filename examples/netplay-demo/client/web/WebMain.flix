// WebMain — ブラウザ（TeaVM Wasm）クライアントのエントリポイント。
// GameClient は PC と完全共有し、App.launchWithNetAndDevTools + WebNet.runWithIO で起動する。
mod WebMain {
    use fge::{App, WebFs, WebLayer, WebNet}

    pub def main(): Unit \ IO =
        run {
            App.launchWithNetAndDevTools(
                App.DevTools.none(),
                GameClient.netStep,
                GameClient.app("ws://127.0.0.1:8080/ws", true)
            )
        } with WebLayer.withProject(".")
          with WebFs.runFileRead
          with WebFs.runFileWrite
          with WebNet.runWithIO
}
