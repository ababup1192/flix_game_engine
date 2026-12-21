// MIT License
//
// Copyright (c) 2026 Gait Motion contributors
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

pub mod Plugin.GaitMotion {
    use fge::{Mat4, Num, Quat, Skin3d, Vec3}
    pub enum Mode { case Walk, Run, Mix, CrouchWalk, Crawl, ProneCrawl }

    type alias Key = (Float64, Vec3.Vec3)
    type alias Leg = { phase = Float64, base = Float64, down = Float64, forward = Float64,
                       knee = Float64, foot = Float64, toe = Float64 }

    def radians(d: Float64): Float64 = d * Num.pi() / 180.0

    def smooth(t: Float64): Float64 =
        let u = Num.clamp01(t);
        u * u * (3.0 - 2.0 * u)

    def progress(t: Float64, a: Float64, b: Float64, lo: Float64, hi: Float64, n: Int32): Float64 =
        let u = (lo + hi) * 0.5;
        if (n == 0) u
        else if (a * u + (b - a) * u * u * u * (1.0 - 0.5 * u) < t)
            progress(t, a, b, u, hi, n - 1)
        else progress(t, a, b, lo, u, n - 1)

    def timing(mode: Mode, frame: Float64): (Float64, Float64, Float64) = match mode {
        case Mode.CrouchWalk => (frame / 44.0, 0.0, 0.0)
        case Mode.Crawl => (frame / 46.2, 0.0, 0.0)
        case Mode.ProneCrawl => (frame / 60.0, 0.0, 0.0)
        case Mode.Walk => (frame / 32.0, 0.0, 0.0)
        case Mode.Run => (frame / 20.0, 1.0, 1.0)
        case Mode.Mix =>
            let t = Num.wrapTo(396.0, frame);
            let p = if (t < 136.0) t / 32.0
                else if (t < 162.0) 4.25 + progress(t - 136.0, 32.0, 20.0, 0.0, 1.0, 45)
                else if (t < 282.0) 5.25 + (t - 162.0) / 20.0
                else if (t < 308.0) 11.25 + progress(t - 282.0, 20.0, 32.0, 0.0, 1.0, 45)
                else 12.25 + (t - 308.0) / 32.0;
            (p, smooth((p - 4.29) / 0.69) * (1.0 - smooth((p - 11.28) / 0.712)),
                smooth((p - 4.59) / 0.258) * (1.0 - smooth((p - 11.59) / 0.258)))
    }

    def slope(a: Float64, b: Float64): Float64 =
        if (a * b > 0.0) 2.0 * a * b / (a + b) else 0.0

    def tangent(keys: Vector[Key], i: Int32): Vec3.Vec3 =
        let last = Vector.length(keys) - 1;
        let j = if (i == last) 0 else i;
        let (x, a) = Vector.get(if (j == 0) last - 1 else j - 1, keys);
        let (y, b) = Vector.get(j, keys);
        let (z, c) = Vector.get(j + 1, keys);
        let u = Vec3.mul(Vec3.sub(b, a), 1.0 / (y - x + (if (j == 0) 1.0 else 0.0)));
        let v = Vec3.mul(Vec3.sub(c, b), 1.0 / (z - y));
        Vec3.v3(slope(u#x, v#x), slope(u#y, v#y), slope(u#z, v#z))

    def curve(keys: Vector[Key], t: Float64, i: Int32): Vec3.Vec3 =
        let (x, a) = Vector.get(i, keys);
        let (y, b) = Vector.get(i + 1, keys);
        if (t > y and i + 2 < Vector.length(keys)) curve(keys, t, i + 1)
        else {
            let s = (t - x) / (y - x);
            let m = Vec3.sub(Vec3.mul(tangent(keys, i), 1.0 - s), Vec3.mul(tangent(keys, i + 1), s));
            Vec3.add(Vec3.add(a, Vec3.mul(Vec3.sub(b, a), smooth(s))), Vec3.mul(m, (y - x) * s * (1.0 - s)))
        }

    def walk(): Vector[Key] = Vector#{
        (0.0, Vec3.v3(22.0, 5.0, -17.0)),
        (0.1, Vec3.v3(21.0, 16.0, 0.0)),
        (0.18, Vec3.v3(13.0, 14.0, 0.0)),
        (0.33, Vec3.v3(-5.0, 5.0, 0.0)),
        (0.47, Vec3.v3(-14.0, 9.0, 7.0)),
        (0.5, Vec3.v3(-14.0, 14.0, 12.0)),
        (0.59375, Vec3.v3(-2.0, 44.0, 54.0)),
        (0.69, Vec3.v3(13.0, 62.0, 49.0)),
        (0.78, Vec3.v3(24.0, 55.0, 24.0)),
        (0.88, Vec3.v3(25.0, 19.0, -10.0)),
        (0.96, Vec3.v3(23.0, 5.0, -19.0)),
        (1.0, Vec3.v3(22.0, 5.0, -17.0))
    }

    def runKeys(): Vector[Key] = Vector#{
        (0.0, Vec3.v3(24.0, 19.0, -6.0)),
        (0.08, Vec3.v3(22.0, 37.0, 0.0)),
        (0.15, Vec3.v3(19.0, 44.0, 2.0)),
        (0.24, Vec3.v3(6.0, 37.0, 14.0)),
        (0.35, Vec3.v3(-11.0, 26.0, 49.0)),
        (0.43, Vec3.v3(-9.0, 52.0, 70.0)),
        (0.5, Vec3.v3(0.0, 76.0, 85.0)),
        (0.65, Vec3.v3(27.0, 98.0, 76.0)),
        (0.75, Vec3.v3(40.0, 75.0, 32.0)),
        (0.86, Vec3.v3(34.0, 29.0, -5.0)),
        (0.94, Vec3.v3(26.0, 17.0, -10.0)),
        (1.0, Vec3.v3(24.0, 19.0, -6.0))
    }

    def bounce(): Vector[Key] = Vector#{
        (0.0, Vec3.v3(81.8, 0.0, 0.0)),
        (0.1, Vec3.v3(81.5, 0.0, 0.0)),
        (0.2, Vec3.v3(80.3, 0.0, 0.0)),
        (0.3, Vec3.v3(79.8, 0.0, 0.0)),
        (0.4, Vec3.v3(81.6, 0.0, 0.0)),
        (0.5, Vec3.v3(83.5, 0.0, 0.0)),
        (0.6, Vec3.v3(85.1, 0.0, 0.0)),
        (0.7, Vec3.v3(85.8, 0.0, 0.0)),
        (0.8, Vec3.v3(86.35, 0.0, 0.0)),
        (0.9, Vec3.v3(84.45, 0.0, 0.0)),
        (1.0, Vec3.v3(81.8, 0.0, 0.0))
    }

    def rig(): Vector[(String, Int32, Vec3.Vec3)] = Vector#{
        ("hips", -1, Vec3.v3(0.0, 0.0, 0.0)),
        ("L5", 0, Vec3.v3(0.0, 10.0, 0.0)),
        ("L4", 1, Vec3.v3(0.0, 4.0, 0.0)),
        ("L3", 2, Vec3.v3(0.0, 4.0, 0.0)),
        ("L2", 3, Vec3.v3(0.0, 4.0, 0.0)),
        ("L1", 4, Vec3.v3(0.0, 4.0, 0.0)),
        ("lower_chest", 5, Vec3.v3(0.0, 5.0, 0.0)),
        ("mid_chest", 6, Vec3.v3(0.0, 8.0, 0.0)),
        ("chest", 7, Vec3.v3(0.0, 8.0, 0.0)),
        ("neck", 8, Vec3.v3(0.0, 7.0, 0.0)),
        ("head", 9, Vec3.v3(0.0, 6.0, 0.0)),
        ("clavicle.L", 8, Vec3.v3(2.0, 0.0, 0.0)),
        ("upper_arm.L", 11, Vec3.v3(12.0, 0.0, 0.0)),
        ("forearm.L", 12, Vec3.v3(0.0, -25.0, 0.0)),
        ("hand.L", 13, Vec3.v3(0.0, -22.0, 0.0)),
        ("thigh.L", 0, Vec3.v3(7.5, 0.0, 0.0)),
        ("shin.L", 15, Vec3.v3(0.0, -40.0, 0.0)),
        ("foot.L", 16, Vec3.v3(0.0, -36.0, 0.0)),
        ("toe.L", 17, Vec3.v3(0.0, -9.0, 14.0)),
        ("clavicle.R", 8, Vec3.v3(-2.0, 0.0, 0.0)),
        ("upper_arm.R", 19, Vec3.v3(-12.0, 0.0, 0.0)),
        ("forearm.R", 20, Vec3.v3(0.0, -25.0, 0.0)),
        ("hand.R", 21, Vec3.v3(0.0, -22.0, 0.0)),
        ("thigh.R", 0, Vec3.v3(-7.5, 0.0, 0.0)),
        ("shin.R", 23, Vec3.v3(0.0, -40.0, 0.0)),
        ("foot.R", 24, Vec3.v3(0.0, -36.0, 0.0)),
        ("toe.R", 25, Vec3.v3(0.0, -9.0, 14.0))
    }

    def leg(phase: Float64, lower: Float64, hipY: Float64): Leg =
        let a = curve(walk(), phase, 0);
        let b = curve(runKeys(), phase, 0);
        let v = Vec3.add(a, Vec3.mul(Vec3.sub(b, a), lower));
        let thigh = radians(v#x);
        let shin = radians(v#x - v#y);
        let toe = v#z - 0.85 * Float64.max(0.0, v#z - 4.0);
        let pitch = radians(v#z);
        let heel = 9.0 * Num.cos(pitch) - 6.0 * Num.sin(pitch);
        let ball = 9.0 * Num.cos(pitch) + 14.0 * Num.sin(pitch);
        let tip = ball + 8.0 * Num.sin(radians(toe));
        { phase = phase, base = Float64.max(heel, Float64.max(ball, tip)) - hipY,
          down = 40.0 * Num.cos(thigh) + 36.0 * Num.cos(shin),
          forward = 40.0 * Num.sin(thigh) + 36.0 * Num.sin(shin),
          knee = v#y, foot = v#z, toe = toe }

    def reachSquared(knee: Float64): Float64 =
        40.0 * 40.0 + 36.0 * 36.0 + 2.0 * 40.0 * 36.0 * Num.cos(radians(knee))

    def solveLeg(l: Leg, height: Float64, lower: Float64): (Float64, Float64) =
        let p = l#phase;
        let stance = Num.lerp(0.59375, 0.35, lower);
        let free = if (lower > 0.0 and lower < 1.0 and p < 0.5) 0.0
                   else smooth((p - stance) / 0.06) * smooth((1.0 - p) / 0.055);
        let gap = free * Float64.max(Num.lerp(1.15, 2.2, lower), height - l#base - l#down);
        let y = height - l#base - gap;
        let target = reachSquared(Float64.max(4.0, l#knee - 3.0));
        let reach = if (y * y > target) reachSquared(4.0) else target;
        let limit = Num.sqrt(Float64.max(0.0, reach - y * y));
        // 両脚支持で後ろの膝を曲げすぎないように足首を後ろに逃がす。
        let low = reachSquared(l#knee + 3.0) - y * y;
        let z = if (p >= 0.46 and p <= 0.625 and l#forward < 0.0 and low > 0.0)
                    Float64.min(l#forward, -Num.sqrt(low)) else l#forward;
        let f = Num.clamp(-limit, limit, z);
        bend(y, f, 40.0, 36.0, 1.0)

    def mul(a: Quat.Quat, b: Quat.Quat): Quat.Quat =
        { w = a#w * b#w - a#x * b#x - a#y * b#y - a#z * b#z,
          x = a#w * b#x + a#x * b#w + a#y * b#z - a#z * b#y,
          y = a#w * b#y - a#x * b#z + a#y * b#w + a#z * b#x,
          z = a#w * b#z + a#x * b#y - a#y * b#x + a#z * b#w }

    def rotation(x: Float64, y: Float64, z: Float64): Quat.Quat =
        let a = radians(x) * 0.5;
        let b = radians(y) * 0.5;
        let c = radians(z) * 0.5;
        mul({ x = 0.0, y = 0.0, z = Num.sin(c), w = Num.cos(c) },
            mul({ x = 0.0, y = Num.sin(b), z = 0.0, w = Num.cos(b) },
                { x = Num.sin(a), y = 0.0, z = 0.0, w = Num.cos(a) }))

    def joint(v: Vec3.Vec3, q: Quat.Quat): Skin3d.JointPose =
        { translation = Vec3.mul(v, 0.01), rotation = q, scale = Vec3.one() }

    /// Y 上、+Z 前、単位 m。初期化時に一度作る。
    pub def makeSkin(): Result[String, Skin3d.Skin3d] =
        let bones = rig();
        Skin3d.make({
            names = Vector.map(b -> { let (n, _, _) = b; n }, bones),
            parents = Vector.map(b -> { let (_, i, _) = b; i }, bones),
            rest = Vector.map(b -> { let (_, _, v) = b; joint(v, Quat.identity()) }, bones),
            inverseBinds = None, rootTransform = Mat4.identity()
        })

    // 接地中は地面と同じ速度で後退し、離地中だけ滑らかに前へ戻す。
    def stride(p: Float64, support: Float64, distance: Float64): (Float64, Float64) =
        let u = Num.clamp01((p - support) / (1.0 - support));
        let lift = Num.sin(Num.pi() * u);
        (distance * (support * 0.5 - p + smooth(u)), lift * lift)

    def degrees(x: Float64): Float64 = x * 180.0 / Num.pi()

    def tilt(drop: Float64, length: Float64): Float64 =
        90.0 - degrees(Num.asin(Num.clamp(-1.0, 1.0, drop / length)))

    // 肘と膝は逆向きに曲がるため、交点を選ぶ符号を分ける。
    def bend(y: Float64, z: Float64, a: Float64, b: Float64, sign: Float64): (Float64, Float64) =
        let d = Num.sqrt(y * y + z * z);
        let along = (a * a - b * b + d * d) / (2.0 * d);
        let h = sign * Num.sqrt(Float64.max(0.0, a * a - along * along));
        let k = (along * z + h * y) / d;
        let drop = (along * y - h * z) / d;
        (-degrees(Num.atan2(k, drop)), -degrees(Num.atan2(z - k, y - drop)))

    def pitch(x: Float64): Quat.Quat = rotation(x, 0.0, 0.0)

    def segment(x: Float64, spread: Float64): Quat.Quat =
        mul(pitch(x), rotation(0.0, 0.0, spread))

    def crawlHip(p: Float64): Float64 =
        let (z, lift) = stride(p, 0.68, 32.0);
        7.0 + 4.0 * lift + Num.sqrt(1600.0 - z * z)

    /// 立位から両足支持、手掌支持、膝支持、前腕支持へ移り、4.8 秒以降は匍匐前進を続ける。
    /// 逆再生する場合は 4.8 から 0 まで秒を減らす。前進はゲーム側で加える。
    pub def descentAt(seconds: Float64): Vector[Skin3d.JointPose] =
        let t = if (Float64.isFinite(seconds)) seconds else 0.0;
        if (t >= 4.8) lowPose(Num.fract((t - 4.8) / 2.0), Mode.ProneCrawl, 1.0)
        else if (t >= 3.4) lowPose(0.0, Mode.ProneCrawl, smooth((t - 3.4) / 1.4))
        else {
            let squat = smooth(t / 1.1);
            let plant = smooth((t - 1.25) / 1.05);
            let lean = 31.0 * squat + 67.0 * plant;
            let head = 5.0 * squat + 39.0 * plant;
            let height = 84.8 - 25.8 * squat - 12.0 * plant;
            let torso = pitch(lean);
            let trunk = Vector#{torso, torso, torso, torso, torso, torso, torso, torso, torso,
                pitch((lean + head) * 0.5), pitch(head)};
            let shoulder = height + 47.0 * Num.cos(radians(lean));
            let reach = 48.0 - 47.0 * Num.sin(radians(lean));
            let (upper, lower) = bend(Float64.min(46.5, shoulder - 4.0), reach * plant, 25.0, 22.0, -1.0);
            let side = s -> {
                let kneel = smooth((t - 2.25 - 0.15 * s) / 0.82);
                let foot = 120.0 * kneel;
                let toe = 150.0 * kneel;
                let ankle = ankleHeight(foot, toe) + 9.0 * Num.sin(Num.pi() * kneel);
                let (hipAngle, kneeAngle) = bend(height - 9.0, 12.0 * squat - 12.0 * plant, 40.0, 36.0, 1.0);
                let thigh = hipAngle * (1.0 - kneel);
                let knee = height - 40.0 * Num.cos(radians(thigh));
                let shin = if (kneel == 0.0) kneeAngle else tilt(knee - ankle, 36.0);
                let armAngle = Num.lerp(-12.0 * squat, upper, plant);
                let spread = s * (8.0 + 6.0 * squat) * (1.0 - plant);
                let elbowY = shoulder - 25.0 * Num.cos(radians(armAngle)) * Num.cos(radians(spread));
                let fore = Float64.min(Num.lerp(-8.0 - 59.0 * squat, lower, plant), -tilt(elbowY - 4.0, 22.0));
                Vector#{torso, segment(armAngle, spread), pitch(fore),
                    pitch(Num.lerp(-8.0 - 57.0 * squat, -90.0, plant)),
                    pitch(thigh), pitch(shin), pitch(foot), pitch(toe)}
            };
            localPose(Vec3.v3(0.0, height, -12.0 * squat * (1.0 - plant)), Vector.append(trunk, Vector.append(side(1.0), side(-1.0))))
        }

    def ankleHeight(foot: Float64, toe: Float64): Float64 =
        9.0 * Num.cos(radians(foot)) + 14.0 * Num.sin(radians(foot)) + 8.0 * Num.sin(radians(toe))

    // 手と膝の前後位置だけで静力学を解く。接地していない側を平均に入れない。
    def contactZ(l: Vec3.Vec3, r: Vec3.Vec3, floorY: Float64): Float64 =
        if (l#y > floorY + 0.0001) r#z
        else if (r#y > floorY + 0.0001) l#z
        else (l#z + r#z) * 0.5

    /// 四つ這い専用。前後 2 点支持に簡略化した手側の鉛直反力 / 体重。体重は力の単位。
    /// 範囲外の値は静的につり合わないため、0〜1 に丸めない。
    pub def crawlHandShareAt(seconds: Float64): Float64 =
        let parents = Vector.map(b -> { let (_, i, _) = b; i }, rig());
        let world = Skin3d.jointWorlds(parents, sampleAt(Mode.Crawl, seconds));
        let point = i -> Mat4.apply(Vector.get(i, world), Vec3.zero());
        let limb = i -> {
            let z = j -> point(i + j)#z;
            0.028 * Num.lerp(z(12), z(13), 0.436) + 0.022 * Num.lerp(z(13), z(14), 0.682)
            + 0.100 * Num.lerp(z(15), z(16), 0.433) + 0.0465 * Num.lerp(z(16), z(17), 0.433)
            + 0.0145 * Num.lerp(z(17), z(18), 0.5)
        };
        let ear = Mat4.apply(Vector.get(10, world), Vec3.v3(0.0, 0.10, 0.0));
        let center = 0.497 * Num.lerp(point(0)#z, point(8)#z, 0.495) + 0.081 * ear#z + limb(0) + limb(8);
        let hand = contactZ(point(14), point(22), 0.04);
        let knee = contactZ(point(16), point(24), 0.07);
        (center - knee) / (hand - knee)

    def lowPose(p: Float64, mode: Mode, descent: Float64): Vector[Skin3d.JointPose] =
        let crouch = match mode { case Mode.CrouchWalk => true case _ => false };
        let prone = match mode { case Mode.ProneCrawl => true case _ => false };
        let a = Num.tau() * p;
        let sway = descent * Num.sin(a - 0.5);
        let wave = Num.cos(a * 2.0);
        let left = crawlHip(p);
        let right = crawlHip(Num.fract(p + 0.5));
        let height = if (crouch) 59.0 - 1.6 * wave else if (prone) Num.lerp(47.0, 13.0 + 0.7 * wave, descent) else (left + right) * 0.5;
        let roll = if (crouch) -3.0 * sway else if (prone) 7.0 * sway else degrees(Num.asin((left - right) / 15.0));
        let root = Vec3.v3((if (crouch) 4.5 else 2.0) * sway, height, 0.0);
        let lean = if (crouch) 31.0 else if (prone) 98.0 - 12.0 * descent else 98.0;
        let twist = if (prone) -8.0 else if (crouch) 4.0 else -7.0;
        let spine = w -> rotation(lean + (if (crouch) 10.0 * (w - 0.5) else 0.0),
            twist * Num.sin(w * Num.pi()) * sway, Num.lerp(roll, -3.0 * sway, w));
        let head = if (crouch) 5.0 else if (prone) 44.0 + 8.0 * descent else 44.0;
        let trunk = Vector#{spine(0.0), spine(0.09), spine(0.16), spine(0.235), spine(0.31),
            spine(0.39), spine(0.55), spine(0.775), spine(1.0), pitch((lean + head) * 0.5), pitch(head)};
        let bones = rig();
        let chest = Vector.range(0, 8) |> Vector.foldLeft((v, i) -> {
            let (_, _, offset) = Vector.get(i + 1, bones);
            Vec3.add(v, Mat4.applyDir(Quat.toMat4(Vector.get(i, trunk)), offset))
        }, root);
        let side = (phase, s) -> {
            let hip = height + 7.5 * s * Num.sin(radians(roll));
            let shoulder = chest#y - 14.0 * s * Num.sin(radians(3.0 * sway));
            let clavicle = spine(1.0);
            if (crouch) {
                let (z, lift) = stride(phase, 0.66, 56.0);
                let (thigh, shin) = bend(hip - 9.0 - 5.0 * lift, z, 40.0, 36.0, 1.0);
                let arm = -12.0 + 18.0 * Num.cos(phase * Num.tau());
                Vector#{clavicle, segment(arm, 14.0 * s), pitch(arm - 55.0), pitch(arm - 53.0),
                    pitch(thigh), pitch(shin), pitch(0.0), pitch(0.0)}
            } else {
                let handPhase = Num.fract(phase + 0.5);
                let (reach, up) = stride(handPhase, if (prone) 0.68 else 0.6497, if (prone) 24.0 else 32.0);
                let (z, lift) = stride(phase, 0.68, if (prone) 24.0 else 32.0);
                let ankle = ankleHeight(120.0, 150.0) + 2.0 * lift;
                let (arm, forearm, thigh, shin) = if (prone) {
                    let forward = 7.0 + reach;
                    let wrist = 4.0 + descent * (1.0 + 5.0 * up);
                    let (_, startForearm) = bend(47.0 + 47.0 * Num.cos(radians(98.0)) - 4.0,
                        48.0 - 47.0 * Num.sin(radians(98.0)), 25.0, 22.0, -1.0);
                    let fore = Num.lerp(startForearm, -90.0, descent);
                    let elbow = wrist + 22.0 * Num.cos(radians(fore)) * Num.cos(radians(19.0 * descent));
                    let radius = Num.sqrt(Float64.max(0.0, 625.0 - (shoulder - elbow) * (shoulder - elbow)));
                    let azimuth = descent * tilt(forward, radius);
                    let swing = radians(180.0 * descent - azimuth);
                    let upper = segment(degrees(Num.atan2(radius * Num.cos(swing), shoulder - elbow)),
                        s * degrees(Num.asin(radius * Num.sin(swing) / 25.0)));
                    let back = 29.0 - z;
                    let kneeY = 7.0 + 3.0 * lift;
                    let vertical = hip - kneeY;
                    let spread = descent * tilt(Num.sqrt((hip - kneeY) * (hip - kneeY) + back * back), 40.0);
                    (upper, segment(fore, -s * 19.0 * descent),
                     segment(tilt(vertical, 40.0 * Num.cos(radians(spread))), s * spread),
                     segment(tilt(kneeY - ankle, 36.0 * Num.cos(radians(spread * 0.6))), -s * spread * 0.6))
                } else {
                    let (upper, lower) = bend(shoulder - 4.0 - 6.0 * up, 48.0 + reach - chest#z, 25.0, 22.0, -1.0);
                    (pitch(upper), pitch(lower), pitch(-degrees(Num.asin(z / 40.0))),
                     pitch(tilt(7.0 + 4.0 * lift - ankle, 36.0)))
                };
                Vector#{clavicle, arm, forearm, pitch(-90.0), thigh, shin, pitch(120.0), pitch(150.0)}
            }
        };
        localPose(root, Vector.append(trunk, Vector.append(side(p, 1.0), side(Num.fract(p + 0.5), -1.0))))

    /// 経過秒から makeSkin と同じ順番のローカルポーズを求める。
    pub def sampleAt(mode: Mode, seconds: Float64): Vector[Skin3d.JointPose] =
        let frame = seconds * 30.0;
        let (cycles, upper, lower) = timing(mode, if (Float64.isFinite(frame)) frame else 0.0);
        let p = Num.fract(cycles);
        match mode {
            case Mode.Walk => upright(p, upper, lower)
            case Mode.Run => upright(p, upper, lower)
            case Mode.Mix => upright(p, upper, lower)
            case _ => lowPose(p, mode, 1.0)
        }

    def upright(p: Float64, upper: Float64, lower: Float64): Vector[Skin3d.JointPose] =
        let a = p * Num.tau();
        let yaw = -Num.lerp(4.8, 6.3, lower) * Num.cos(a + 0.2);
        let roll = 3.2 * Num.sin(a + 0.45);
        let chest = Num.lerp(4.3, 7.2, upper) * Num.cos(a - 0.25);
        let lean = -Num.lerp(3.0, 7.5, upper);
        let hipY = 7.5 * Num.sin(radians(roll)) * Num.cos(radians(yaw));
        let left = leg(p, lower, hipY);
        let right = leg(Num.fract(p + 0.5), lower, -hipY);
        let (lead, rear) = if (p < 0.5) (left, right) else (right, left);
        let half = lead#phase;
        let walkY = Num.lerp(lead#base + lead#down, rear#base + rear#down, smooth((half - 0.436) / 0.064));
        let height = Num.lerp(walkY, curve(bounce(), 2.0 * half, 0)#x, lower);
        let root = Vec3.v3(Num.lerp(2.3, 1.25, lower) * Num.sin(a + 0.35), height, 0.0);
        let spine = w -> rotation(lean * w, Num.lerp(yaw, chest, w), Num.lerp(roll, -roll * 0.25, w));
        let side = (l, s) -> {
            let (thigh, shin) = solveLeg(l, height, lower);
            let t = Num.tau() * l#phase;
            let back = Num.cos(t - 0.19);
            let arm = Num.lerp(5.0 + 16.0 * back, 13.0 + 31.0 * back, upper);
            let elbow = Num.lerp(20.0 - 10.0 * Num.cos(t - 0.52), 82.0 - 16.0 * Num.cos(t - 0.61), upper);
            let turn = 3.0 * s;
            Vector#{rotation(lean, chest + 2.2 * Num.cos(a - 0.16), 0.0),
                    rotation(arm, chest, 11.0 * s), rotation(arm - elbow, chest, 6.0 * s),
                    rotation(arm - elbow + 3.0, chest, 5.0 * s), rotation(thigh, turn, 0.0),
                    rotation(shin, turn, 0.0), rotation(l#foot, turn, 0.0), rotation(l#toe, turn, 0.0)}
        };
        let trunk = Vector#{rotation(0.0, yaw, roll), spine(0.09), spine(0.16), spine(0.235),
            spine(0.31), spine(0.39), spine(0.55), spine(0.775), spine(1.0),
            rotation(0.55 * lean, 0.55 * chest, 0.0), rotation(0.12 * lean, 0.14 * chest, 0.0)};
        let world = Vector.append(trunk, Vector.append(side(left, 1.0), side(right, -1.0)));
        localPose(root, world)

    def localPose(root: Vec3.Vec3, world: Vector[Quat.Quat]): Vector[Skin3d.JointPose] =
        Vector.zip(rig(), world) |> Vector.map(pair -> {
            let ((_, parent, offset), q) = pair;
            if (parent < 0) joint(root, q)
            else {
                let r = Vector.get(parent, world);
                joint(offset, mul({ w = r#w, x = -r#x, y = -r#y, z = -r#z }, q))
            }
        })
}
