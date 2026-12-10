// Live2D Desktop PoC — Hiyori.moc3 + pose3 + motion3 + physics3 を JDK 22+ FFM + Render.texturedPolygon で描画するデモ。
// マウス位置で顔・視線・体を追従、Space キーで待機モーション ON/OFF、物理振り子で髪・リボン・スカートが揺れる。

import java.io.File
import java.lang.Throwable
import java.nio.charset.StandardCharsets
import java.nio.file.Files

use fge::{App, LwjglLayer, Resources}

mod DemoWorld {
    use fge::{App, GameEngine, Num}

    /// 再生状態（World に持つ軽量な純粋データ。物理状態・評価入力も含めて決定的）。
    pub type alias State = {
        elapsed = Float64,
        aimX = Float64,
        aimY = Float64,
        motionEnabled = Bool,
        physics = Live2dPhysics.State,
        evalInput = Live2dCore.EvalInput,
        quitting = Bool
    }

    pub def initial(res: DemoRes.Res): State =
        let initPhys = Live2dPhysics.initialState(res#physicsDoc);
        let initInput = DemoRes.buildEvalInput(res, 0.0, 0.0, 0.0, true, Map.empty());
        {
            elapsed = 0.0,
            aimX = 0.0,
            aimY = 0.0,
            motionEnabled = true,
            physics = initPhys,
            evalInput = initInput,
            quitting = false
        }

    pub def update(frame: App.Frame, res: DemoRes.Res, w: State): State =
        let vp = frame#viewport;
        let nx = Num.clamp(-1.0, 1.0, (frame#cursor#x / vp#x - 0.5) * 2.0);
        let ny = Num.clamp(-1.0, 1.0, (0.5 - frame#cursor#y / vp#y) * 2.0);
        let smooth = Num.clamp(0.0, 1.0, frame#dt * 8.0);
        let ax = w#aimX + (nx - w#aimX) * smooth;
        let ay = w#aimY + (ny - w#aimY) * smooth;
        let toggleMotion = App.justPressed(GameEngine.Key.Space, frame);
        let motionOn = if (toggleMotion) not w#motionEnabled else w#motionEnabled;
        let quit = w#quitting or App.justPressed(GameEngine.Key.Escape, frame);
        let nextElapsed = w#elapsed + frame#dt;
        let (baseParams, motionPartOps) = DemoRes.sampleBase(res, nextElapsed, ax, ay, motionOn);
        let (nextPhys, physOut) = Live2dPhysics.step(res#physicsDoc, baseParams, frame#dt, w#physics);
        let nextInput = DemoRes.packEvalInput(res, baseParams, physOut, motionPartOps);
        {
            elapsed = nextElapsed,
            aimX = ax,
            aimY = ay,
            motionEnabled = motionOn,
            physics = nextPhys,
            evalInput = nextInput,
            quitting = quit
        }
}

mod DemoRes {
    use fge::{App, PortableMath, Render}

    pub type alias Res = {
        evaluator = Live2dCore.Evaluator,
        paramMap = Map[String, Int32],
        partMap = Map[String, Int32],
        poseDoc = Live2dPose.PoseDoc,
        idleMotion = Option[Live2dMotion.MotionClip],
        physicsDoc = Live2dPhysics.PhysicsDoc
    }

    pub def sampleBase(res: Res, t: Float64, aimX: Float64, aimY: Float64,
                       motionOn: Bool): (Map[String, Float64], Map[String, Float64]) =
        let (fromMotion, partOps) =
            if (motionOn)
                match res#idleMotion {
                    case Some(clip) =>
                        let s = Live2dMotion.sampleAt(clip, t);
                        (s#params, s#partOpacities)
                    case None => (Map.empty(), Map.empty())
                }
            else (Map.empty(), Map.empty());
        let breath = (PortableMath.sin(t * 2.0) + 1.0) * 0.5;
        let phase = t - Int32.toFloat64(Float64.clampToInt32(min = 0, max = 1000000, nanValue = 0, t / 4.0)) * 4.0;
        let eyeOpen = if (phase > 3.82 and phase < 3.94) 0.0 else 1.0;
        let addParam = (name, delta, m) -> {
            let cur = Option.getWithDefault(0.0, Map.get(name, m));
            Map.insert(name, cur + delta, m)
        };
        let params = fromMotion
            |> addParam("ParamAngleX", aimX * 30.0)
            |> addParam("ParamAngleY", aimY * 30.0)
            |> addParam("ParamAngleZ", aimX * aimY * -15.0)
            |> addParam("ParamEyeBallX", aimX)
            |> addParam("ParamEyeBallY", aimY)
            |> addParam("ParamBodyAngleX", aimX * 10.0)
            |> Map.insert("ParamBreath", breath)
            |> Map.insert("ParamEyeLOpen", eyeOpen)
            |> Map.insert("ParamEyeROpen", eyeOpen);
        (params, partOps)

    pub def packEvalInput(res: Res, baseParams: Map[String, Float64],
                          physOut: Map[String, Float64],
                          motionPartOps: Map[String, Float64]): Live2dCore.EvalInput =
        let mergedParams = Map.foldLeftWithKey((m, k, v) -> Map.insert(k, v, m), baseParams, physOut);
        let paramPairsRev = Map.foldLeftWithKey((acc, name, v) -> {
            match Map.get(name, res#paramMap) {
                case Some(idx) => (idx, v) :: acc
                case None      => acc
            }
        }, Nil, mergedParams);
        let partOps = Live2dPose.resolvePartOpacities(res#poseDoc, res#partMap, motionPartOps);
        {
            params = List.toVector(List.reverse(paramPairsRev)),
            partOpacities = partOps
        }

    pub def buildEvalInput(res: Res, t: Float64, aimX: Float64, aimY: Float64,
                           motionOn: Bool, physOut: Map[String, Float64]): Live2dCore.EvalInput =
        let (baseParams, motionPartOps) = sampleBase(res, t, aimX, aimY, motionOn);
        packEvalInput(res, baseParams, physOut, motionPartOps)

    def designSize(): (Float64, Float64) = (640.0, 720.0)

    def placement(): Live2dBatch.Placement = {
        centerX = 320.0,
        centerY = 420.0,
        scale = 520.0
    }

    def texName(i: Int32): String =
        if (i == 0) "hiyori_tex_0" else "hiyori_tex_1"

    pub def passPlan(res: Res, w: DemoWorld.State): Render.PassPlan =
        let (dw, dh) = designSize();
        let drawables = Live2dCore.evaluate(res#evaluator, w#evalInput);
        let maskPlan = Live2dMask.buildPlan(dw, dh, placement(), drawables);
        Live2dRender.toMaskPassPlan(texName, maskPlan)

    pub def view(_ctx: App.ViewCtx, res: Res, w: DemoWorld.State): List[Render.PlacedItem] =
        let (dw, dh) = designSize();
        let drawables = Live2dCore.evaluate(res#evaluator, w#evalInput);
        let maskSlots = Live2dMask.buildSlots(dw, dh, drawables);
        let batches = Live2dBatch.buildBatches(placement(), drawables);
        Live2dRender.toItems(texName, 10, maskSlots, batches)
}

def readBytes(path: String): Result[String, Vector[Int8]] \ IO =
    try {
        let f = new File(path);
        let arr = Files.readAllBytes(f.toPath());
        Ok(Array.toVector(arr))
    } catch {
        case e: Throwable => Err("ファイルを読み込めない: ${path} (${e.toString()})")
    }

def readText(path: String): Result[String, String] \ IO =
    try {
        let f = new File(path);
        Ok(Files.readString(f.toPath(), StandardCharsets.UTF_8))
    } catch {
        case e: Throwable => Err("テキストを読み込めない: ${path} (${e.toString()})")
    }

def main(): Unit \ IO =
    if (LwjglLayer.ensureMainThread()) ()
    else {
        let libPath = "vendor/live2d/native/libLive2DCubismCore.dylib";
        let mocPath = "vendor/live2d/hiyori/Hiyori.moc3";
        let poseDoc = readText("vendor/live2d/hiyori/Hiyori.pose3.json")
            |> Result.flatMap(Live2dPose.parse)
            |> Result.getWithDefault(Live2dPose.empty());
        let idleMotion = readText("vendor/live2d/hiyori/Hiyori_m01.motion3.json")
            |> Result.flatMap(Live2dMotion.parse)
            |> Result.toOption;
        let physicsDoc = readText("vendor/live2d/hiyori/Hiyori.physics3.json")
            |> Result.flatMap(Live2dPhysics.parse)
            |> Result.getWithDefault(Live2dPhysics.emptyDoc());
        run {
            match readBytes(mocPath) {
                case Err(e) => println("[live2d-demo] ${e}")
                case Ok(mocBytes) =>
                    match Live2dCore.loadEvaluator(mocBytes) {
                        case Err(e) => println("[live2d-demo] ${e}")
                        case Ok(ev) =>
                            let meta = Live2dCore.metaOf(ev);
                            println("[live2d-demo] Loaded Hiyori: params=${Vector.length(meta#parameters)} drawables=${Vector.length(meta#drawableIds)} physicsRigs=${Vector.length(physicsDoc#settings)}");
                            let res: DemoRes.Res = {
                                evaluator = ev,
                                paramMap = Live2dCore.paramIndexMap(meta),
                                partMap = Live2dPose.partIndexMap(meta),
                                poseDoc = poseDoc,
                                idleMotion = idleMotion,
                                physicsDoc = physicsDoc
                            };
                            let app = App.make(Resources.of(res, DemoWorld.initial(res)))
                                |> App.addSystem(Resources.system(DemoWorld.update))
                                |> App.withPassPlan(Resources.read(DemoRes.passPlan))
                                |> App.withView(Resources.view(DemoRes.view))
                                |> App.withDebug(App.debugFromEnv())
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
