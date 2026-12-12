// WebMain — ブラウザ（TeaVM Wasm）クライアントのエントリポイント。
// GameClient は PC と完全共有し、通信ハンドラだけ WebNet.runWithIO に差し替える。
mod WebMain {
    use fge::{App, WebFs, WebLayer, WebNet}

    pub def main(): Unit \ IO =
        run {
            App.launchForBench(GameClient.app("ws://127.0.0.1:8080/ws", true))
        } with WebLayer.withProject(".")
          with WebFs.runFileRead
          with WebFs.runFileWrite
          with WebNet.runWithIO
}
