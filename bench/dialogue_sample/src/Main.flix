use fge::{App, LwjglLayer, Resources}
use Plugin.SaveSlots

def main(): Unit \ IO =
    if (LwjglLayer.ensureMainThread()) ()
    else {
        run {
            App.loadAndLaunch(() -> {
                Game.app(Controls.loadDocs())
                    |> withSlotOutputs
                    |> DevHooks.attachWindow
                    // WhyNot: Game.app で繋がない — Game.app はテスト・flow・ブラウザ版と共有するので、開発の道具（POST /render）を持たせない。
                    |> App.onRenderRequest(SceneRender.allShots)
            })
        } with LwjglLayer.withProject(".")
          with Fs.FileRead.runWithIO
          with Fs.FileWrite.runWithIO
    }

// WhyNot: Game.app で繋がない — Game.app はテスト・flow・ブラウザ版と共有するので、ディスクへ書く出力を持たせない。
def withSlotOutputs(app: App.App[Resources.With[Res.Res, World.World], {}]): App.App[Resources.With[Res.Res, World.World], {}] =
    SaveSlots.outputs(SaveSlots.codec(), 6, w -> w#slots)
        |> List.foldLeft((acc, out) -> App.addOutput(Resources.liftOutput(out), acc), app)
