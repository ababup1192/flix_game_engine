use fge::{App, LwjglLayer, Resources}

def main(): Unit \ IO =
    if (LwjglLayer.ensureMainThread()) ()
    else {
        run {
            App.loadAndLaunch(() -> {
                Game.app(Controls.loadDocs())
                    // WhyNot: Esc ですぐ終了にしない — quitWhen を差し替えて、Esc も閉じるボタンも確認（Controls.update）へ回す。
                    |> App.withCloseRequest(Resources.mapWorld((_, w) -> World.askQuit(w)))
                    |> App.quitWhen((_, h) -> Resources.read((_, w) -> World.isQuitting(w), h))
                    |> DevHooks.attachWindow
                    // WhyNot: Game.app で繋がない — Game.app はテスト・flow・ブラウザ版と共有するので、開発の道具（POST /render）を持たせない。
                    |> App.onRenderRequest(SceneRender.allShots)
            })
        } with LwjglLayer.withProject(".")
          with Fs.FileRead.runWithIO
          with Fs.FileWrite.runWithIO
    }
