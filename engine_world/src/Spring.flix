// Spring — 途中で動く目標を、速さを保ったまま追うばね。
// 利用例: カメラを主役に付いて行かせる / 銃や荷物を遅れて揺らす / 狙いを切り替えた時に頭をなめらかに回す /
//   メーターの針を値に追わせる。
// 目標が決まっていて「t 秒での値」を直に求めるなら Curve（dampedSpring・ease）。
// 注意: exp が wasm で最下位ビットずれるので、JVM とブラウザでビットまでは一致しない。
//   PhysicsWorld2d / PhysicsWorld3d へ渡す値には使わない。

pub mod Spring {

    /// value = 今の値 / velocity = 1 秒あたりの変わり方。World に持ち、毎コマ step で進める。
    pub type alias State = { value = Float64, velocity = Float64 }
    pub type alias State2 = { value = Vec2.Vec2, velocity = Vec2.Vec2 }
    pub type alias State3 = { value = Vec3.Vec3, velocity = Vec3.Vec3 }

    /// stiffness = 目標へ引く強さ（1/秒²）/ damping = 速さを抑える強さ（1/秒）。負は 0 と読む。
    pub type alias Settings = { stiffness = Float64, damping = Float64 }

    /// value で止まっている状態。
    pub def atRest(value: Float64): State = { value = value, velocity = 0.0 }
    pub def atRest2(value: Vec2.Vec2): State2 = { value = value, velocity = Vec2.zero() }
    pub def atRest3(value: Vec3.Vec3): State3 = { value = value, velocity = Vec3.zero() }

    /// 止まった所からなら、行き過ぎずに最も早く着く設定。速さが付いたまま目標が近くへ替わると、一度通り過ぎる。
    /// halfLife = 止まった所から、目標まで残り半分になる秒（0.0001 より短くはならない）。
    /// カメラは 0.1〜0.3、狙いや頭の向きは 0.03〜0.08 から試す。
    pub def critical(halfLife: Float64): Settings =
        // (1 + u) e^−u = 1/2 の根。
        let w = 1.6783469900166605 / Float64.max(0.0001, halfLife);
        { stiffness = w * w, damping = 2.0 * w }

    /// 揺れの速さと収まりやすさから作る設定。hertz = 抑えが無い時の 1 秒の往復の数 /
    /// dampingRatio = 0 で揺れ続ける・0.3 で何度か揺れる・0.7 で少し行き過ぎる・1 で critical と同じ。負は 0 と読む。
    pub def fromFrequency(hertz: Float64, dampingRatio: Float64): Settings =
        let w = Num.tau() * Float64.max(0.0, hertz);
        { stiffness = w * w, damping = 2.0 * Float64.max(0.0, dampingRatio) * w }

    /// dt 秒だけ target へ進める。目標が同じなら dt をどう分けても同じ所へ着き、長い dt でも発散しない。
    /// dt が 0 以下、dt か target が NaN・無限大なら s のまま返す。cfg は有限の数で渡す。
    // WhyNot: 小刻みに足し込まない — 強いばねと長いコマの組で発散し、30 fps と 60 fps で動きが変わる。
    pub def step(cfg: Settings, dt: Float64, target: Float64, s: State): State =
        if (not (dt > 0.0) or not Float64.isFinite(dt) or not Float64.isFinite(target)) s
        else {
            let k = Float64.max(0.0, cfg#stiffness);
            let d = Float64.max(0.0, cfg#damping) / 2.0;
            let gap = k - d * d;
            let x = s#value - target;
            let v = s#velocity;
            if (Float64.abs(gap) <= 1.0e-9 * d * d) {
                let e = Float64.exp(0.0 - d * dt);
                let b = v + d * x;
                { value = target + e * (x + b * dt), velocity = e * (v - d * b * dt) }
            } else if (gap > 0.0) {
                let w = Num.sqrt(gap);
                let e = Float64.exp(0.0 - d * dt);
                let (sn, cs) = (PortableMath.sin(w * dt), PortableMath.cos(w * dt));
                let b = (v + d * x) / w;
                { value = target + e * (x * cs + b * sn), velocity = e * (v * cs - (x * w + d * b) * sn) }
            } else {
                // WhyNot: 遅い側の根を h − d で求めない — d が大きいと桁落ちして、目標へ進まなくなる。
                let fast = 0.0 - (d + Num.sqrt(0.0 - gap));
                let slow = k / fast;
                let b = (v - slow * x) / (fast - slow);
                let a = x - b;
                let (ea, eb) = (a * Float64.exp(slow * dt), b * Float64.exp(fast * dt));
                { value = target + ea + eb, velocity = slow * ea + fast * eb }
            }
        }

    /// 角（ラジアン）を近い側から追う。value は −π〜π へ折り返さず、続いた値のまま返す。
    /// 真後ろの目標では、わずかな違いで回る側が入れ替わる。dt の分け方によっても回る側は変わりうる。
    // WhyNot: 折り返さない — 境を越えたコマで、前のコマとの差を使う計算が 1 周ぶん跳ぶ。
    pub def stepAngle(cfg: Settings, dt: Float64, target: Float64, s: State): State =
        step(cfg, dt, s#value + Num.angleDelta(s#value, target), s)

    /// step を成分ごとに行う。
    pub def step2(cfg: Settings, dt: Float64, target: Vec2.Vec2, s: State2): State2 =
        let one = axisStep(cfg, dt);
        let a = one(target#x, s#value#x, s#velocity#x);
        let b = one(target#y, s#value#y, s#velocity#y);
        { value = { x = a#value, y = b#value }, velocity = { x = a#velocity, y = b#velocity } }

    /// step を成分ごとに行う。
    pub def step3(cfg: Settings, dt: Float64, target: Vec3.Vec3, s: State3): State3 =
        let one = axisStep(cfg, dt);
        let a = one(target#x, s#value#x, s#velocity#x);
        let b = one(target#y, s#value#y, s#velocity#y);
        let c = one(target#z, s#value#z, s#velocity#z);
        { value = Vec3.v3(a#value, b#value, c#value), velocity = Vec3.v3(a#velocity, b#velocity, c#velocity) }

    def axisStep(cfg: Settings, dt: Float64, target: Float64, value: Float64, velocity: Float64): State =
        step(cfg, dt, target, { value = value, velocity = velocity })
}
