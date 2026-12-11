// Rig2d 正面カラー立ち絵デモ（Live2D 不要・外部 JAR 不要・100% 純粋 Flix）
// 操作:
//   マウス移動 : 3D 軸回転・首傾げ・黒目の視線追従・前髪＆ポニーのバネ物理揺れ
//   1〜5 キー  : 表情＆ポーズ切替（1:通常 2:笑顔[胸前組み手] 3:驚き 4:考え込み 5:頷き[胸前組み手]）
//   Space      : 次の表情へ切り替え
//   A キー     : 腕ポーズ切替（下ろし腕 A ↔ 胸前組み手腕 B）
//   T キー     : リップシンク（口パク）のオン／オフ
//   Esc        : 終了

use fge::{App, LwjglLayer, Resources}
use Plugin.Rig2d

mod RigDemoWorld {
    use fge::{App, GameEngine, Num}
    use Plugin.Rig2d

    pub type alias State = {
        elapsed = Float64,
        aimX = Float64,
        aimY = Float64,
        prevAimX = Float64,
        face = String,
        prevFace = Option[String],
        faceStartedAt = Float64,
        autoTalk = Bool,
        quitting = Bool,
        // Live2D 物理演算相当：加速度駆動の減衰バネ振り子
        ponyS1 = Rig2d.Spring,
        ponyS2 = Rig2d.Spring,
        hairFrontS = Rig2d.Spring,
        armS = Rig2d.Spring,
        elbowS = Rig2d.Spring,
        skirtS = Rig2d.Spring,
        shldrS = Rig2d.Spring,
        // 腕ポーズ A/B スロット（down <-> chest の滑らかなクロスフェード）
        armPose = String,
        prevArmPose = Option[String],
        armChangedAt = Float64,
        // 口の滑らかなクロスフェード用
        mouthVar = String,
        prevMouthVar = Option[String],
        mouthChangedAt = Float64
    }

    pub def initial(): State = {
        elapsed = 0.0,
        aimX = 0.0,
        aimY = 0.0,
        prevAimX = 0.0,
        face = "plain",
        prevFace = None,
        faceStartedAt = 0.0,
        autoTalk = true,
        quitting = false,
        ponyS1 = Rig2d.springZero(),
        ponyS2 = Rig2d.springZero(),
        hairFrontS = Rig2d.springZero(),
        armS = Rig2d.springZero(),
        elbowS = Rig2d.springZero(),
        skirtS = Rig2d.springZero(),
        shldrS = Rig2d.springZero(),
        armPose = "down",
        prevArmPose = None,
        armChangedAt = 0.0,
        mouthVar = "closed",
        prevMouthVar = None,
        mouthChangedAt = 0.0
    }

    def nextFaceOf(f: String): String = match f {
        case "plain"    => "happy"
        case "happy"    => "surprise"
        case "surprise" => "think"
        case "think"    => "nod"
        case _          => "plain"
    }

    pub def update(frame: App.Frame, _res: RigDemoView.Res, w: State): State =
        let dt = Float64.min(0.033, Float64.max(0.001, frame#dt));
        let vp = frame#viewport;
        let nx = Num.clamp(-1.0, 1.0, (frame#cursor#x / Float64.max(1.0, vp#x) - 0.5) * 2.0);
        let ny = Num.clamp(-1.0, 1.0, (0.5 - frame#cursor#y / Float64.max(1.0, vp#y)) * 2.0);
        let smooth = Num.clamp(0.0, 1.0, dt * 7.5);
        let ax = w#aimX + (nx - w#aimX) * smooth;
        let ay = w#aimY + (ny - w#aimY) * smooth;
        let velAimX = Num.clamp(-8.0, 8.0, (ax - w#prevAimX) / dt);
        let nextT = w#elapsed + dt;
        let picked =
            if (App.justPressed(GameEngine.Key.Digit1, frame)) Some("plain")
            else if (App.justPressed(GameEngine.Key.Digit2, frame)) Some("happy")
            else if (App.justPressed(GameEngine.Key.Digit3, frame)) Some("surprise")
            else if (App.justPressed(GameEngine.Key.Digit4, frame)) Some("think")
            else if (App.justPressed(GameEngine.Key.Digit5, frame)) Some("nod")
            else if (App.justPressed(GameEngine.Key.Space, frame)) Some(nextFaceOf(w#face))
            else None;
        let (face, prevFace, startedAt) = match picked {
            case Some(nf) => (nf, Some(w#face), nextT)
            case None     => (w#face, w#prevFace, w#faceStartedAt)
        };
        let impulse = match picked {
            case Some("surprise") => 18.0
            case Some("happy")    => 13.0
            case Some("nod")      => 8.0
            case Some(_)          => 6.0
            case None             => 0.0
        };
        // 体幹スウェイ＋カーソル速度を物理振り子の目標へ入力
        let swayT = nextT * 0.88;
        let bodyTilt = ax * 4.8 + Num.sin(swayT) * 1.8 + Num.sin(swayT - 0.35) * 2.2;
        let ponyTarget1 = 0.0 - bodyTilt * 0.8 - velAimX * 3.2 + Num.sin(nextT * 1.50) * 3.0 + impulse;
        let ponyS1 = Rig2d.stepSpring(w#ponyS1, ponyTarget1, 42.0, 5.2, dt);
        let ponyS2 = Rig2d.stepSpring(w#ponyS2, ponyS1#pos * 1.35 - velAimX * 2.0, 28.0, 4.0, dt);
        // 独立前髪＆もみあげ：頭の動きにワンテンポ遅れてふわっと揺れるバネ物理
        let hairFrontTarget = 0.0 - ax * 2.2 - velAimX * 1.4 + Num.sin(nextT * 1.65 - 0.5) * 1.0 + impulse * 0.25;
        let hairFrontS = Rig2d.stepSpring(w#hairFrontS, hairFrontTarget, 55.0, 6.5, dt);
        // 腕は重力カウンター（-0.85 * bodyTilt）へバネ追従
        let armS   = Rig2d.stepSpring(w#armS, 0.0 - bodyTilt * 0.85 - velAimX * 0.7, 36.0, 6.0, dt);
        let elbowS = Rig2d.stepSpring(w#elbowS, armS#pos * 0.45 + Num.sin(nextT * 1.50 - 1.0) * 1.2, 24.0, 4.8, dt);
        let skirtS = Rig2d.stepSpring(w#skirtS, bodyTilt * 0.65 - velAimX * 1.4, 30.0, 4.5, dt);
        let shldrTarget = match face {
            case "surprise" => 0.45
            case "happy"    => 0.12
            case "think"    => -0.10
            case _          => 0.0
        };
        let shldrS = Rig2d.stepSpring(w#shldrS, shldrTarget, 34.0, 6.8, dt);

        // 腕ポーズ A (down) <-> B (chest) の切替（A キー手動、または表情連動）
        let toggleArm = App.justPressed(GameEngine.Key.A, frame);
        let nextArmPose =
            if (toggleArm) (if (w#armPose == "down") "chest" else "down")
            else match picked {
                case Some("happy") => "chest"
                case Some("nod")   => "chest"
                case Some(_)       => "down"
                case None          => w#armPose
            };
        let (armPose, prevArmPose, armChangedAt) =
            if (nextArmPose != w#armPose) (nextArmPose, Some(w#armPose), nextT)
            else (w#armPose, w#prevArmPose, w#armChangedAt);

        let talkOn = if (App.justPressed(GameEngine.Key.T, frame)) not w#autoTalk else w#autoTalk;
        // 口バリアントの遷移をトラックして 0.07s クロスフェード補間する
        let talkPhase = nextT - Float64.floor(nextT / 4.5) * 4.5;
        let isTalking = talkOn and talkPhase < 3.0;
        let lipLvl = Rig2d.lipSyncLevel(nextT, isTalking);
        let targetMouth = match face {
            case "happy"    => if (isTalking and lipLvl == 0) "closed" else "smile"
            case "surprise" => if (isTalking and lipLvl == 2) "talk" else "surprise"
            case "think"    => if (isTalking and lipLvl >= 1) "surprise" else "think"
            case _          =>
                if (lipLvl == 2) "talk"
                else if (lipLvl == 1) "surprise"
                else "closed"
        };
        let (mouthVar, prevMouthVar, mouthChangedAt) =
            if (targetMouth != w#mouthVar) (targetMouth, Some(w#mouthVar), nextT)
            else (w#mouthVar, w#prevMouthVar, w#mouthChangedAt);

        let quit = w#quitting or App.justPressed(GameEngine.Key.Escape, frame);
        {
            elapsed = nextT,
            aimX = ax,
            aimY = ay,
            prevAimX = ax,
            face = face,
            prevFace = prevFace,
            faceStartedAt = startedAt,
            autoTalk = talkOn,
            quitting = quit,
            ponyS1 = ponyS1,
            ponyS2 = ponyS2,
            hairFrontS = hairFrontS,
            armS = armS,
            elbowS = elbowS,
            skirtS = skirtS,
            shldrS = shldrS,
            armPose = armPose,
            prevArmPose = prevArmPose,
            armChangedAt = armChangedAt,
            mouthVar = mouthVar,
            prevMouthVar = prevMouthVar,
            mouthChangedAt = mouthChangedAt
        }
}

mod RigDemoView {
    use fge::{App, Color, Curve, Num, Render}
    use Plugin.Rig2d

    pub type alias Res = { model = Rig2d.Model }

    def endPoseOf(face: String): Map[String, Rig2d.BonePose] =
        let r = d -> Rig2d.rotPose(d);
        let b = (d, dx, dy) -> { deg = d, dx = dx, dy = dy, sx = 1.0, sy = 1.0 };
        match face {
            case "happy" => Map#{
                "pelvis"   => b(1.2,  0.0, -0.005),
                "chest"    => b(1.2,  0.0, -0.003),
                "head"     => b(-5.0, 0.0, -0.003),
                "pony1"    => r(5.5),  "pony2"    => r(9.0),
                // 腕は横に開かず、肩が少し弾んで重力で ±2° だけ自然に揺れる
                "armL"     => b(2.0,  0.0, -0.004), "forearmL" => r(-1.5),
                "armR"     => b(-2.0, 0.0, -0.004), "forearmR" => r(1.5),
                "skirtL"   => r(2.5),  "skirtR"   => r(-2.5)
            }
            case "surprise" => Map#{
                "pelvis"   => b(-1.0, 0.0, -0.007),
                "chest"    => b(-1.2, 0.0, -0.004),
                "head"     => b(1.8,  0.0, -0.005),
                "hairBack" => b(0.0,  0.0,  0.002),
                "pony1"    => r(9.0),  "pony2"    => r(14.0),
                // 驚きは肩をギュッとすくめ（dy < 0）、腕はハの字ではなくわずかに内側へすぼめる
                "armL"     => b(-1.8, 0.003, -0.009), "forearmL" => r(1.0),
                "armR"     => b(1.8, -0.003, -0.009), "forearmR" => r(-1.0),
                "skirtL"   => r(3.5),  "skirtR"   => r(-3.5)
            }
            case "think" => Map#{
                "pelvis"   => b(-1.8, -0.004, 0.003),
                "chest"    => b(-1.8,  0.0,   0.002),
                "head"     => b(8.5,   0.003, 0.003),
                "hairBack" => b(0.0,  -0.002, -0.001),
                "pony1"    => r(-4.5), "pony2"    => r(-7.5),
                // 考え込み：首をかしげる側と逆の肩が少し脱力して下がる
                "armL"     => b(-1.0, 0.0,  0.004), "forearmL" => r(-1.5),
                "armR"     => b(-1.5, 0.0, -0.002), "forearmR" => r(2.0)
            }
            case "nod" => Map#{
                "pelvis"   => b(0.0, 0.0, 0.0),
                "chest"    => b(0.0, 0.0, 0.0),
                "head"     => b(0.0, 0.0, 0.0),
                "hairBack" => b(0.0, 0.0, 0.0)
            }
            case _ => Map.empty()
        }

    def clipOf(face: String): Rig2d.Clip =
        let r = d -> Rig2d.rotPose(d);
        let b = (d, dx, dy) -> { deg = d, dx = dx, dy = dy, sx = 1.0, sy = 1.0 };
        let endP = endPoseOf(face);
        match face {
            case "happy" => {
                duration = 1.00,
                keys =
                    { at = 0.14, pose = Map#{ "pelvis" => b(-0.8, 0.0, 0.007), "head" => b(2.0, 0.0, 0.004),
                                              "armL" => b(-1.0, 0.0, 0.003), "armR" => b(1.0, 0.0, 0.003) } } ::
                    { at = 0.40, pose = Map#{ "pelvis" => b(2.2, 0.0, -0.013), "chest" => b(2.0, 0.0, -0.005),
                                              "head" => b(-7.0, 0.0, -0.005), "pony1" => r(12.0), "pony2" => r(18.0),
                                              "armL" => b(3.0, 0.0, -0.007), "forearmL" => r(-2.0),
                                              "armR" => b(-3.0, 0.0, -0.007), "forearmR" => r(2.0) } } ::
                    { at = 1.00, pose = endP } :: Nil
            }
            case "surprise" => {
                duration = 0.95,
                keys =
                    { at = 0.09, pose = Map#{ "pelvis" => b(0.0, 0.0, 0.005) } } ::
                    { at = 0.26, pose = Map#{ "pelvis" => b(-1.5, 0.0, -0.015), "chest" => b(-1.8, 0.0, -0.006),
                                              "head" => b(3.0, 0.0, -0.007), "hairBack" => b(0.0, 0.0, 0.003),
                                              "pony1" => r(16.0), "pony2" => r(22.0),
                                              "armL" => b(-2.5, 0.004, -0.013), "forearmL" => r(1.5),
                                              "armR" => b(2.5, -0.004, -0.013), "forearmR" => r(-1.5),
                                              "skirtL" => r(4.0), "skirtR" => r(-4.0) } } ::
                    { at = 0.95, pose = endP } :: Nil
            }
            case "nod" => {
                // 上品な1回の自然な頷き（肩がフッと脱力してわずかに下がり、腕が重力で1.5°だけ揺れる）
                duration = 0.85,
                keys =
                    { at = 0.12, pose = Map#{ "chest" => b(0.0, 0.0, -0.001), "head" => b(0.0, 0.0, -0.002), "hairBack" => b(0.0, 0.0,  0.001) } } ::
                    { at = 0.36, pose = Map#{ "chest" => b(0.0, 0.0,  0.003), "head" => b(1.8, 0.0,  0.0085), "hairBack" => b(0.0, 0.0, -0.002),
                                              "armL" => b(1.2, 0.0, 0.0045), "forearmL" => r(-1.0),
                                              "armR" => b(-1.2, 0.0, 0.0045), "forearmR" => r(1.0),
                                              "pony1" => r(5.0), "pony2" => r(8.0) } } ::
                    { at = 0.85, pose = endP } :: Nil
            }
            case _ => {
                duration = 0.75,
                keys = { at = 0.75, pose = endP } :: Nil
            }
        }

    pub def view(_ctx: App.ViewCtx, res: Res, w: RigDemoWorld.State): List[Render.PlacedItem] =
        let sec = w#elapsed;
        let since = sec - w#faceStartedAt;
        let clip = clipOf(w#face);
        let startPose = w#prevFace |> Option.map(endPoseOf) |> Option.getWithDefault(endPoseOf(w#face));
        let p = if (clip#duration <= 0.0) 1.0 else Float64.max(0.0, Float64.min(1.0, since / clip#duration));
        let isTrans = Option.nonEmpty(w#prevFace) and p < 1.0;
        let baseMap = Rig2d.evalClip(clip, startPose, if (isTrans) since else clip#duration + 1.0);

        // ── 身体の真ん中に 1 本の縦軸 (x = 0.50) を通した真の 3D 軸回転 (Yaw / Pitch + 透視投影) ──
        let bp0        = sec * 1.45;
        let swayT      = sec * 0.78;
        let breathWave = Num.sin(bp0);

        // 頷き（5 キー）は上品な 3D 球面ピッチ回転（最大 6.5° で顔が崩れない）
        let nodPitch =
            if (w#face == "nod" and since >= 0.0 and since < 0.85) {
                if (since < 0.14) (0.0 - 1.5) * Num.sin((since / 0.14) * Num.pi() * 0.5)
                else if (since < 0.38) {
                    let u = (since - 0.14) / 0.24;
                    (0.0 - 1.5) + 8.0 * (u * u * (3.0 - 2.0 * u))
                } else {
                    let u = (since - 0.38) / 0.47;
                    6.5 * (1.0 - u * u * (3.0 - 2.0 * u))
                }
            } else 0.0;

        // 1 本の縦軸まわりの 3D 回転角：さらに控えめ(±4.5°前後)にして輪郭固定感を消す
        let faceYawBias = match w#face {
            case "think"    => 2.2
            case "happy"    => -1.5
            case _          => 0.0
        };
        let facePitchBias = match w#face {
            case "surprise" => -1.8
            case "think"    => 1.2
            case _          => 0.0
        };
        let bodyYaw   = Num.clamp(-4.5, 4.5, w#aimX * 3.6 + Num.sin(swayT) * 1.5 + faceYawBias * 0.4);
        let bodyPitch = Num.clamp(-1.8, 1.8, (0.0 - w#aimY) * 1.0 + nodPitch * 0.10);
        let headYaw   = Num.clamp(-5.0, 5.0, w#aimX * 4.2 + Num.sin(swayT - 0.45) * 1.8 + faceYawBias);
        let headPitch = Num.clamp(-3.5, 5.0, (0.0 - w#aimY) * 2.4 + nodPitch * 0.75 + facePitchBias);

        // 自動会話サイクル（3.0秒話して 1.5秒休む）
        let talkPhase = sec - Float64.floor(sec / 4.5) * 4.5;
        let isTalking = w#autoTalk and talkPhase < 3.0;
        let talkBob   = if (isTalking) Num.sin(sec * 3.4) * 0.6 else 0.0;

        // 1) 胴体＋両腕（腕 A & 腕 B）：中央は広く、端っこほど奥へ丸く畳み込む Live2D 曲面パース
        let bodyAxis: Rig2d.Axis3D = {
            targets = Set#{"torso", "arm_l", "arm_r", "arms_chest"},
            cx = 0.50, cy = 0.56,
            yawDeg = bodyYaw, pitchDeg = bodyPitch, focal = 1.85,
            depth = Rig2d.DepthProfile.Cylinder(0.50, 0.35, 0.125, 0.44, 0.14, 0.028)
        };

        // 2) 頭＋目（白目・黒目・まぶた枠・半目・各表情）＋口：共通の 3D 球面パース
        let headTargets = Set#{
            "head",
            "eyes_open_sclera", "eyes_open_pupils", "eyes_open_frame", "eyes_half",
            "eyes_closed", "eyes_smile", "eyes_wide", "eyes_think",
            "mouth_closed", "mouth_talk", "mouth_smile", "mouth_surprise", "mouth_think"
        };
        let headAxis: Rig2d.Axis3D = {
            targets = headTargets,
            cx = 0.50, cy = 0.225,
            yawDeg = headYaw, pitchDeg = headPitch, focal = 1.90,
            depth = Rig2d.DepthProfile.Sphere(0.50, 0.225, 0.20, 0.16, 0.085)
        };

        // 2.5) 独立前髪＋もみあげ：顔よりわずかに手前 (depth = 0.098) → 回転時に顔の手前を立体的に滑る！
        let hairFrontAxis: Rig2d.Axis3D = {
            targets = Set#{"hair_front"},
            cx = 0.50, cy = 0.225,
            yawDeg = headYaw, pitchDeg = headPitch, focal = 1.90,
            depth = Rig2d.DepthProfile.Sphere(0.50, 0.225, 0.20, 0.16, 0.098)
        };

        // 3) 後ろ髪：head と完全一体化（別回転ゼロ＋ごく浅い奥行き z = -0.012）→ 後ろにもう1人分浮く感を完全消去！
        let hairBackAxis: Rig2d.Axis3D = {
            targets = Set#{"hair_back"},
            cx = 0.50, cy = 0.225,
            yawDeg = headYaw, pitchDeg = headPitch, focal = 1.90,
            depth = Rig2d.DepthProfile.Flat(-0.012)
        };

        // 4) サイドポニー：頭の付け根と深度を合わせた共通軸 (z = +0.018) → 付け根が外れず大きく揺らせる！
        let ponyAxis: Rig2d.Axis3D = {
            targets = Set#{"ponytail"},
            cx = 0.50, cy = 0.225,
            yawDeg = headYaw, pitchDeg = headPitch, focal = 1.90,
            depth = Rig2d.DepthProfile.Flat(0.018)
        };

        // 呼吸感の演出：肩や体は動かさず、胸元中央（赤いリボン＆マフラー房）だけふわっと上下呼吸！
        let v2 = (x, y) -> { x = x, y = y };
        let ribbonBreathWarp: Rig2d.Warp3x3 = {
            targets = Set#{"torso"},
            u0 = 0.30, v0 = 0.34, u1 = 0.70, v1 = 0.62,
            p00 = v2(0.0, 0.0), p10 = v2(0.0, 0.0 - breathWave * 0.0040), p20 = v2(0.0, 0.0),
            p01 = v2(0.0, 0.0), p11 = v2(0.0, 0.0 - breathWave * 0.0050), p21 = v2(0.0, 0.0),
            p02 = v2(0.0, 0.0), p12 = v2(0.0, 0.0 - breathWave * 0.0018), p22 = v2(0.0, 0.0)
        };

        // 目線（黒目）追従：カーソル追従 + 自然な微細揺らぎ
        let gazeX = Num.clamp(-1.0, 1.0, w#aimX + Num.sin(sec * 0.65) * 0.14) * 0.0052;
        let gazeY = Num.clamp(-1.0, 1.0, 0.0 - w#aimY) * 0.0028;

        // 2D ボーン：顔が向いている方向へ自然に傾く（Z回転）＋サイドポニーの華やかなバネ揺れ
        let boneAt = bn -> Map.get(bn, baseMap) |> Option.getWithDefault(Rig2d.identityPose());
        let finalPoses = res#model#bones |> Vector.toList |> List.map(b -> {
            let bn = b#name;
            let bp = match bn {
                case "root"     => Rig2d.identityPose()
                case "pelvis"   => { deg = w#aimX * 0.8 + Num.sin(swayT) * 0.7, dx = 0.0, dy = 0.0, sx = 1.0, sy = 1.0 }
                case "chest"    => { deg = w#aimX * 1.1 + Num.sin(swayT - 0.35) * 0.9, dx = 0.0, dy = breathWave * 0.0006, sx = 1.0, sy = 1.0 }
                case "head"     => { deg = (boneAt(bn))#deg * 0.45 + w#aimX * 4.8 + Num.sin(swayT - 0.45) * 2.2 + talkBob, dx = 0.0, dy = 0.0, sx = 1.0, sy = 1.0 }
                case "eyeballs"  => { deg = 0.0, dx = gazeX, dy = gazeY, sx = 1.0, sy = 1.0 }
                case "hairFront" => Rig2d.rotPose(Num.clamp(-4.5, 4.5, w#hairFrontS#pos))
                case "armsChest" => { deg = 0.0, dx = 0.0, dy = 0.0 - breathWave * 0.0045 - (if (isTalking) Float64.abs(Num.sin(sec * 3.2)) * 0.002 else 0.0), sx = 1.0, sy = 1.0 }
                case "hairBack"  => Rig2d.identityPose()
                case "pony1"    => Rig2d.rotPose(Num.clamp(-14.0, 14.0, w#ponyS1#pos * 0.85))
                case "pony2"    => Rig2d.rotPose(Num.clamp(-20.0, 20.0, (w#ponyS2#pos - w#ponyS1#pos) * 0.95))
                case "armL"     => Rig2d.identityPose()
                case "forearmL" => Rig2d.identityPose()
                case "armR"     => Rig2d.identityPose()
                case "forearmR" => Rig2d.identityPose()
                case "skirtL"   => Rig2d.rotPose(w#skirtS#pos * 0.32)
                case "skirtR"   => Rig2d.rotPose(0.0 - w#skirtS#pos * 0.32)
                case _          => Rig2d.identityPose()
            };
            (bn, bp)
        }) |> List.toMap;

        // 目スロット（表情 + 3 段階瞬き 開→半目→閉→半目→開 + 頷き伏し目）
        let nodStage =
            if (w#face == "nod" and since > 0.22 and since < 0.46) {
                if (since > 0.27 and since < 0.40) 2 else 1
            } else 0;
        let bStage = Int32.max(Rig2d.blinkStage(sec), nodStage);
        let eyeVar = match w#face {
            case "happy"    => "smile"
            case "surprise" => if (bStage == 2) "closed" else if (bStage == 1) "half" else "wide"
            case "think"    => if (bStage == 2) "closed" else if (bStage == 1) "half" else "think"
            case _          => if (bStage == 2) "closed" else if (bStage == 1) "half" else "open"
        };
        let armXf   = Curve.ease(Curve.Ease.InOutSine, Num.clamp(0.0, 1.0, (sec - w#armChangedAt) / 0.25));
        let mouthXf = Num.clamp(0.0, 1.0, (sec - w#mouthChangedAt) / 0.07);
        let slots: Map[String, Rig2d.SlotBlend] = Map#{
            "arms"  => { now = w#armPose,  prev = w#prevArmPose,  xf = armXf },
            "eyes"  => { now = eyeVar,     prev = None,           xf = 1.0 },
            "mouth" => { now = w#mouthVar, prev = w#prevMouthVar, xf = mouthXf }
        };

        // 画面中央に頭頂・手先まで綺麗に収めて配置（640x720 に対して aspect=0.75 → 510x680）
        let rect = { position = { x = 65.0, y = 32.0 }, size = { x = 510.0, y = 680.0 } };
        let white: Color = { r = 1.0, g = 1.0, b = 1.0 };
        let axes  = bodyAxis :: headAxis :: hairFrontAxis :: hairBackAxis :: ponyAxis :: Nil;
        let warps = ribbonBreathWarp :: Nil;
        Rig2d.renderColorParts3D(res#model, finalPoses, axes, warps, slots, rect, white, 1.0, 10)
}

def main(): Unit \ IO =
    if (LwjglLayer.ensureMainThread()) ()
    else {
        run {
            match Fs.FileRead.read("assets/chinatsu/rig_chinatsu.json") |> Result.toOption |> Option.flatMap(Rig2d.fromJson) {
                case None => println("[rig2d-demo] assets/chinatsu/rig_chinatsu.json を読み込めない")
                case Some(model) =>
                    let res: RigDemoView.Res = { model = model };
                    let app = App.make(Resources.of(res, RigDemoWorld.initial()))
                        |> App.addSystem(Resources.system(RigDemoWorld.update))
                        |> App.withView(Resources.view(RigDemoView.view))
                        |> App.quitWhen((_, h) -> Resources.read((_, w) -> w#quitting, h));
                    App.launch(app |> App.withDebug(App.debugFromEnv()))
            }
        } with LwjglLayer.withProject(".")
          with Fs.FileRead.runWithIO
          with Fs.FileWrite.runWithIO
    }
