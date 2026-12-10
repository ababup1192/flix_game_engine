// Live2D Desktop PoC — Hiyori.moc3 を JDK 22+ FFM + Render.texturedPolygon で描画するデモ。
// マウス位置で顔・視線・体を追従し、呼吸と瞬きを純粋な World 更新で進める。

import java.io.File
import java.lang.Math
import java.lang.Throwable
import java.nio.file.Files

use fge::{App, LwjglLayer, Resources}

mod DemoWorld {
    use fge::{App, GameEngine, Num}

    /// 再生状態（World に持つ軽量な純粋データ）。
    pub type alias State = {
        elapsed = Float64,
        aimX = Float64,
        aimY = Float64,
        quitting = Bool
    }

    pub def initial(): State =
        { elapsed = 0.0, aimX = 0.0, aimY = 0.0, quitting = false }

    pub def update(frame: App.Frame, _res: DemoRes.Res, w: State): State =
        let vp = frame#viewport;
        let nx = Num.clamp(-1.0, 1.0, (frame#cursor#x / vp#x - 0.5) * 2.0);
        let ny = Num.clamp(-1.0, 1.0, (0.5 - frame#cursor#y / vp#y) * 2.0);
        let smooth = Num.clamp(0.0, 1.0, frame#dt * 8.0);
        let ax = w#aimX + (nx - w#aimX) * smooth;
        let ay = w#aimY + (ny - w#aimY) * smooth;
        let quit = w#quitting or App.justPressed(GameEngine.Key.Escape, frame);
        { elapsed = w#elapsed + frame#dt, aimX = ax, aimY = ay, quitting = quit }
}

mod DemoRes {
    use fge::{App, PortableMath, Render}

    pub type alias Res = {
        evaluator = Live2dCore.Evaluator,
        paramMap = Map[String, Int32]
    }

    pub def view(_ctx: App.ViewCtx, res: Res, w: DemoWorld.State): List[Render.PlacedItem] =
        let p = (name, value, acc) ->
            match Map.get(name, res#paramMap) {
                case Some(idx) => (idx, value) :: acc
                case None      => acc
            };
        let t = w#elapsed;
        let breath = (PortableMath.sin(t * 2.0) + 1.0) * 0.5;
        let phase = t - Int32.toFloat64(Float64.clampToInt32(min = 0, max = 1000000, nanValue = 0, t / 4.0)) * 4.0;
        let eyeOpen = if (phase > 3.82 and phase < 3.94) 0.0 else 1.0;
        let paramList = Nil
            |> p("ParamAngleX", w#aimX * 30.0)
            |> p("ParamAngleY", w#aimY * 30.0)
            |> p("ParamAngleZ", w#aimX * w#aimY * -15.0)
            |> p("ParamEyeBallX", w#aimX)
            |> p("ParamEyeBallY", w#aimY)
            |> p("ParamBodyAngleX", w#aimX * 10.0)
            |> p("ParamBreath", breath)
            |> p("ParamEyeLOpen", eyeOpen)
            |> p("ParamEyeROpen", eyeOpen);
        let input: Live2dCore.EvalInput = {
            params = List.toVector(paramList),
            partOpacities = Vector#{}
        };
        let drawables = Live2dCore.evaluate(res#evaluator, input);
        let placement: Live2dBatch.Placement = {
            centerX = 320.0,
            centerY = 420.0,
            scale = 520.0
        };
        let batches = Live2dBatch.buildBatches(placement, drawables);
        let texName = i -> if (i == 0) "hiyori_tex_0" else "hiyori_tex_1";
        Live2dRender.toItems(texName, 10, batches)
}

def readBytes(path: String): Result[String, Vector[Int8]] \ IO =
    try {
        let f = new File(path);
        let arr = Files.readAllBytes(f.toPath());
        Ok(Array.toVector(arr))
    } catch {
        case e: Throwable => Err("ファイルを読み込めない: ${path} (${e.toString()})")
    }

def main(): Unit \ IO =
    if (LwjglLayer.ensureMainThread()) ()
    else {
        let libPath = "vendor/live2d/native/libLive2DCubismCore.dylib";
        let mocPath = "vendor/live2d/hiyori/Hiyori.moc3";
        run {
            match readBytes(mocPath) {
                case Err(e) => println("[live2d-demo] ${e}")
                case Ok(mocBytes) =>
                    match Live2dCore.loadEvaluator(mocBytes) {
                        case Err(e) => println("[live2d-demo] ${e}")
                        case Ok(ev) =>
                            let meta = Live2dCore.metaOf(ev);
                            println("[live2d-demo] Loaded Hiyori: params=${Vector.length(meta#parameters)} drawables=${Vector.length(meta#drawableIds)}");
                            let res: DemoRes.Res = {
                                evaluator = ev,
                                paramMap = Live2dCore.paramIndexMap(meta)
                            };
                            let app = App.make(Resources.of(res, DemoWorld.initial()))
                                |> App.addSystem(Resources.system(DemoWorld.update))
                                |> App.withView(Resources.view(DemoRes.view))
                                |> App.quitWhen((_, h) -> Resources.read((_, w) -> w#quitting, h));
                            run {
                                App.launch(app)
                            } with LwjglLayer.withProject(".")
                              with Fs.FileRead.runWithIO
                              with Fs.FileWrite.runWithIO
                    }
            }
        } with Live2dDesktop.runDesktop(libPath)
    }
