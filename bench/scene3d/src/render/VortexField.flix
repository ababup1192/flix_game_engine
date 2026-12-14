mod VortexField {
    use fge::{Curve, Num, Vfx3d, Vfx3dDoc}

    def cubic(x: Float64): Float64 = x * x * (3.0 - 2.0 * x)

    def smooth(lo: Float64, hi: Float64, x: Float64): Float64 =
        cubic(Num.clamp01((x - lo) / (hi - lo)))

    def hash(x: Float64, y: Float64, z: Float64): Float64 =
        let a = Num.fract(x * 0.1031);
        let b = Num.fract(y * 0.1031);
        let c = Num.fract(z * 0.1031);
        let d = a * (b + 33.33) + b * (c + 33.33) + c * (a + 33.33);
        Num.fract((a + b + 2.0 * d) * (c + d))

    def noise(x: Float64, y: Float64, z: Float64): Float64 =
        let i = Float64.floor(x);
        let j = Float64.floor(y);
        let k = Float64.floor(z);
        let u = cubic(x - i);
        let v = cubic(y - j);
        let w = cubic(z - k);
        let front = Num.lerp(
            Num.lerp(hash(i, j, k), hash(i + 1.0, j, k), u),
            Num.lerp(hash(i, j + 1.0, k), hash(i + 1.0, j + 1.0, k), u), v);
        let back = Num.lerp(
            Num.lerp(hash(i, j, k + 1.0), hash(i + 1.0, j, k + 1.0), u),
            Num.lerp(hash(i, j + 1.0, k + 1.0), hash(i + 1.0, j + 1.0, k + 1.0), u), v);
        Num.lerp(front, back, w)

    def pulse(phase: Float64, center: Float64, sharpness: Float64): Float64 =
        let d = phase - center;
        Float64.exp(-sharpness * d * d)

    pub def unityFunnel(cfg: Vfx3dDoc.Volume, life: Float64): Vfx3d.VolumeField =
        (p, t) -> {
            let progress = Num.clamp01(t / life);
            let y = p#y * Curve.piecewiseLinear(cfg#heightScale, progress);
            let h = cfg#size#y * y;
            let root = smooth(0.0, 1.33, h);
            let lag = t - 0.145 * h;
            let early = pulse(lag, 0.19, 95.0);
            let late = pulse(lag, 0.58, 66.0);
            let gust = early + 0.77 * late + smooth(1.0, 1.21, t) *
                (0.54 * pulse(lag, 1.11, 49.0) + 0.68 * pulse(lag, 1.63, 58.0));
            let x = cfg#size#x * 0.5 * p#x -
                root * (0.13 * Num.sin(h * 1.02 - t * 3.0) + 0.10 * h + 0.07 * h * smooth(2.5, 5.5, h)) -
                (0.095 * early - 0.09 * late) * smooth(0.28, 3.0, h);
            let z = cfg#size#z * 0.5 * p#z -
                root * (0.13 * Num.sin(h * 0.83 - t * 2.0)) -
                (0.10 * late - 0.07 * early) * smooth(0.28, 3.0, h);
            let r = Num.sqrt(x * x + z * z);
            let radius = cfg#size#x * 0.5 * Curve.piecewiseLinear(cfg#radius, y);
            let spread = 1.0 + 0.16 * h;
            if (radius <= 0.0 or r > 1.54 * radius + 0.48 * spread) {
                {density = 0.0, emission = 0.0}
            } else {
                let a = Num.atan2(z, x);
                let rotation = Curve.piecewiseLinear(cfg#rotation, progress);
                let winding = a - cfg#twist * Num.log(1.0 + 0.30 * h) -
                    0.43 * (1.0 - Float64.exp(-1.25 * h)) - rotation;
                let flank = 0.5 + 0.5 * Num.cos(a - rotation - 0.68 * h + 0.6);
                let shear = gust * (0.22 + 0.78 * flank);
                let phase = winding + 0.22 * Num.sin(1.1 * h - 1.5 * t) +
                    0.57 * shear + 0.13 * Num.sin(2.25 * h - 5.1 * t);
                let lx = Num.cos(phase);
                let lz = Num.sin(phase);
                let wander = noise(2.2 * lx, 2.2 * lz, 0.72 * h - 1.5 * t);
                let grit = noise(15.0 * lx, 15.0 * lz, 2.8 * h - 4.0 * t);
                let ripple = noise(6.0 * lx, 6.0 * lz, 2.0 * h - 2.6 * t) - 0.5;
                let patch = noise(2.9 * lx, 2.9 * lz, 0.43 * h - 1.42 * t);
                let helix = cfg#frequency * phase + 1.55 * (wander - 0.5);
                let ridge = 0.5 + 0.5 * Num.cos(helix);
                let grooves = 0.5 + 0.5 * Num.cos(3.0 * helix + 0.69 * Num.sin(0.85 * h - t) + 1.3 * (wander - 0.5));
                let packet = smooth(0.14, 0.79, wander + 0.27 * grit);
                let face = radius * (1.0 + 0.14 * shear) + (0.23 + 0.16 * shear) * ripple +
                    (0.13 * ridge + 0.075 * grooves * packet) * (0.76 + 0.14 * h) - r;
                let edge = 1.0 - smooth(0.065, 0.155, Float64.abs(face) / spread);
                let skin = edge * (0.40 + 1.06 * ridge + 0.73 * grooves) * (0.54 + 0.80 * patch);
                let bankPhase = 3.0 * winding + 0.62 * (wander - 0.5) + 0.19 * Num.sin(1.7 * h - 2.8 * t);
                let saw = Num.fract(bankPhase / Num.tau());
                let bank = smooth(0.035, 0.17, saw) * (1.0 - smooth(0.17, 0.95, saw));
                let packed = smooth(-0.035, 0.095, radius * (0.83 + 0.14 * bank) + 0.067 * ripple - r);
                let outer = Float64.exp(-Float64.abs(face + 0.12 + 0.30 * ripple) * 10.0) *
                    packet * (0.14 + 1.08 * grooves);
                let tip = 1.0 - smooth(0.71, 1.06, p#y - 0.11 * ridge - 0.13 * wander);
                let heightDensity = Curve.piecewiseLinear(cfg#densityByHeight, p#y);
                let thread = noise(4.3 * lx, 4.3 * lz, 1.22 * h - 3.8 * t);
                let wisps = noise(9.0 * lx, 9.0 * lz, 2.1 * h - 3.4 * t);
                let wave = helix * 2.38 + 2.85 * (patch - 0.5) + 1.27 * (wisps - 0.5) +
                    0.87 * Num.sin(h * 2.4 - t * 8.0);
                let stripe = Num.cos(wave) + 0.33 * Num.cos(wave * 2.0 + 0.7) + 0.41 * (grit - 0.5);
                let fiber = Num.cos(wave * 3.0 + 1.7 * wisps + 0.68 * Num.sin(h * 2.0 + winding));
                let split = smooth(-0.90, 0.18, fiber + 0.72 * (grit - 0.5));
                let tongue = smooth(-0.7, -0.35, stripe) * smooth(0.18, 0.52, patch + 0.29 * grit) *
                    smooth(0.16, 0.69, patch + 0.62 * (thread - 0.5) + 0.2 * grit) * (0.12 + 0.88 * split);
                let shell = Float64.exp(-Float64.abs(face + 0.10 + 0.06 * stripe + 0.12 * (wisps - 0.5)) * 12.0 / spread);
                let sheetPhase = helix * 1.57 + 0.75 * Num.sin(1.8 * h - 5.0 * t) + 1.25 * (patch - 0.5);
                let band = Num.cos(sheetPhase) + 0.34 * Num.cos(wave + 2.0 * wisps) + 0.55 * (thread - 0.5);
                let flameEdge = face + 0.05 + 0.035 * h + 0.13 * band + 0.16 * (grit - 0.5);
                let sheet = Float64.exp(-Float64.abs(flameEdge) * 13.0 / Num.sqrt(spread)) *
                    smooth(-0.42, 0.48, band) * smooth(0.17, 0.65, patch + 0.43 * wisps);
                let shredded = smooth(0.18, 0.70, thread + 0.58 * (wisps - 0.5) + 0.22 * Num.sin(wave * 3.2));
                let gap = smooth(0.24, 0.80, Num.cos(sheetPhase + 0.73) + 0.60 * (grit - 0.5));
                let flame = (shell * tongue * (1.7 + 1.4 * grooves) + sheet * (0.8 + 2.9 * shredded)) *
                    (1.0 - 0.77 * gap);
                let sootHeight = smooth(2.1, 3.65, h - 0.88 * x + 0.85 * (thread - 0.5));
                let sootRadius = radius + 0.26 + 0.29 * sootHeight + 0.34 * (patch - 0.5);
                let soot = 2.7 * sootHeight * smooth(2.98, 3.4, t) * (1.0 - smooth(4.95, 5.50, t)) *
                    Float64.exp(-2.9 * Float64.abs(r - sootRadius)) *
                    smooth(0.24, 0.70, patch + 0.32 * (thread - 0.5)) * (1.0 - smooth(-0.85, 0.85, x));
                let gritSkin = skin * (0.23 + 1.15 * smooth(0.22, 0.76, wisps + 0.22 * (grit - 0.5)));
                let mass = packed * (0.46 + 0.22 * bank) + 0.53 * gritSkin + 0.41 * outer + 1.05 * flame;
                let density = tip * heightDensity * (mass + soot);
                let hotPart = smooth(0.045, 0.88, flame + 0.14 * tongue) *
                    (0.65 + 0.35 * smooth(0.05, 1.14, stripe + 0.44 * (wisps - 0.5)));
                let heat = hotPart * (mass / Float64.max(0.001, mass + 4.0 * soot));
                {density = density, emission = heat}
            }
        }

    pub def ground(cfg: Vfx3dDoc.Volume, life: Float64): Vfx3d.VolumeField =
        (p, t) -> {
            let progress = Num.clamp01(t / life);
            let x = p#x * cfg#size#x * 0.5;
            let z = p#z * cfg#size#z * 0.5;
            let r = Num.sqrt(x * x + z * z);
            let limit = 0.5 * cfg#size#x * Curve.piecewiseLinear(cfg#radius, p#y);
            if (r > limit + 0.12 or limit <= 0.0) {
                {density = 0.0, emission = 0.0}
            } else {
                let h = cfg#size#y * p#y * Curve.piecewiseLinear(cfg#heightScale, progress);
                let ang = Num.atan2(z, x) + 0.64 * r +
                    0.59 * Curve.piecewiseLinear(cfg#rotation, progress) - 0.67 * h;
                let driftX = Num.cos(ang) * (r - 0.34 * h);
                let driftZ = Num.sin(ang) * (r - 0.34 * h);
                let boil = noise(5.5 * x, 5.5 * z, 8.0 * h - 7.0 * t);
                let fuel = noise(2.7 * driftX + 0.21 * (boil - 0.5), 2.7 * driftZ, t * 0.96);
                let tongue = noise(6.2 * x + 2.9 * h, 6.2 * z - 2.1 * h, h * 3.4 - t * 7.0);
                let base = 1.0 - smooth(0.70, 1.58, r);
                let edge = 1.0 - smooth(limit - 0.38, limit + 0.12, r + 0.28 * (fuel - 0.5));
                let fuelBed = edge * smooth(0.26, 0.68, fuel + 0.28 * (boil - 0.5) + 0.30 * base);
                let tip = 0.045 + 0.13 * base + (0.47 + 0.38 * base) * smooth(0.21, 0.77, tongue) * fuelBed;
                let fringe = fuelBed * (1.0 - smooth(0.39 * tip, tip + 0.035, h)) *
                    smooth(0.30, 0.66, tongue + 0.20 * base);
                let ash = edge * Float64.exp(-8.3 * h) * (0.30 + 0.65 * (1.0 - fuel));
                let density = Curve.piecewiseLinear(cfg#densityByHeight, p#y) *
                    (ash + 3.45 * fringe);
                {density = density, emission = smooth(0.01, 0.36, fringe) * (0.55 + 0.45 * tongue)}
            }
        }
}
