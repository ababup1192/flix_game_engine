use fge::{App, LwjglLayer}

def main(): Unit \ IO =
    if (LwjglLayer.ensureMainThread()) ()
    else {
        run {
            App.loadAndLaunch(() -> {
                Game.app(Controls.loadDocs())
                    |> DevHooks.attachWindow
                    // WhyNot: Game.app で繋がない — Game.app はテスト・flow・ブラウザ版と共有するので、開発の道具（POST /render）を持たせない。
                    |> App.onRenderRequest(SceneRender.allShots)
            })
        } with LwjglLayer.withProject(".")
          with Fs.FileRead.runWithIO
          with Fs.FileWrite.runWithIO
    }
