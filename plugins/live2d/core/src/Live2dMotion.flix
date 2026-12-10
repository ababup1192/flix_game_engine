// Live2dMotion — .motion3.json パーサとカーブ評価器（Linear / Bezier / Stepped / InverseStepped）。

pub mod Live2dMotion {

    pub enum TargetKind with Eq, Order, ToString {
        case Parameter
        case PartOpacity
        case Model
    }

    pub enum Segment {
        case Linear(Float64, Float64, Float64, Float64)
        case Bezier(Float64, Float64, Float64, Float64, Float64, Float64, Float64, Float64)
        case Stepped(Float64, Float64, Float64, Float64)
        case InverseStepped(Float64, Float64, Float64, Float64)
    }

    pub type alias Curve = {
        target = TargetKind,
        id = String,
        startTime = Float64,
        startValue = Float64,
        segments = Vector[Segment]
    }

    pub type alias MotionClip = {
        duration = Float64,
        fps = Float64,
        looping = Bool,
        curves = Vector[Curve]
    }

    pub type alias MotionSample = {
        params = Map[String, Float64],
        partOpacities = Map[String, Float64]
    }

    pub def parse(jsonText: String): Result[String, MotionClip] =
        match Live2dJson.parseObject(jsonText) {
            case Err(e) => Err("motion3.json: ${e}")
            case Ok(root) =>
                let meta = Live2dJson.getObject("Meta", root) |> Option.getWithDefault(Map.empty());
                let duration = Live2dJson.getFloat("Duration", 0.0, meta);
                let fps = Live2dJson.getFloat("Fps", 30.0, meta);
                let looping = Live2dJson.getBool("Loop", false, meta);
                let curvesRaw = Live2dJson.getArray("Curves", root);
                let curves = List.filterMap(parseCurve, curvesRaw) |> List.toVector;
                Ok({ duration = duration, fps = fps, looping = looping, curves = curves })
        }

    def parseCurve(el: Live2dJson.Val): Option[Curve] =
        Live2dJson.asObject(el) |> Option.flatMap(m -> {
            let targetStr = Live2dJson.getString("Target", "Parameter", m);
            let target = match targetStr {
                case "PartOpacity" => TargetKind.PartOpacity
                case "Model"       => TargetKind.Model
                case _             => TargetKind.Parameter
            };
            let id = Live2dJson.getString("Id", "", m);
            let nums = Live2dJson.getArray("Segments", m)
                |> List.filterMap(Live2dJson.asFloat)
                |> List.toVector;
            if (Vector.length(nums) < 2) None
            else {
                let t0 = Vector.get(0, nums);
                let v0 = Vector.get(1, nums);
                let segs = decodeSegments(nums, 2, t0, v0, Nil) |> List.toVector;
                Some({ target = target, id = id, startTime = t0, startValue = v0, segments = segs })
            }
        })

    def decodeSegments(nums: Vector[Float64], pos: Int32, t0: Float64, v0: Float64,
                       accRev: List[Segment]): List[Segment] =
        let len = Vector.length(nums);
        if (pos >= len) List.reverse(accRev)
        else {
            let segType = Float64.clampToInt32(min = 0, max = 3, nanValue = 0, Vector.get(pos, nums));
            match segType {
                case 1 =>
                    if (pos + 6 >= len) List.reverse(accRev)
                    else {
                        let c1t = Vector.get(pos + 1, nums);
                        let c1v = Vector.get(pos + 2, nums);
                        let c2t = Vector.get(pos + 3, nums);
                        let c2v = Vector.get(pos + 4, nums);
                        let t1  = Vector.get(pos + 5, nums);
                        let v1  = Vector.get(pos + 6, nums);
                        decodeSegments(nums, pos + 7, t1, v1,
                            Segment.Bezier(t0, v0, c1t, c1v, c2t, c2v, t1, v1) :: accRev)
                    }
                case 2 =>
                    if (pos + 2 >= len) List.reverse(accRev)
                    else {
                        let t1 = Vector.get(pos + 1, nums);
                        let v1 = Vector.get(pos + 2, nums);
                        decodeSegments(nums, pos + 3, t1, v1, Segment.Stepped(t0, v0, t1, v1) :: accRev)
                    }
                case 3 =>
                    if (pos + 2 >= len) List.reverse(accRev)
                    else {
                        let t1 = Vector.get(pos + 1, nums);
                        let v1 = Vector.get(pos + 2, nums);
                        decodeSegments(nums, pos + 3, t1, v1, Segment.InverseStepped(t0, v0, t1, v1) :: accRev)
                    }
                case _ =>
                    if (pos + 2 >= len) List.reverse(accRev)
                    else {
                        let t1 = Vector.get(pos + 1, nums);
                        let v1 = Vector.get(pos + 2, nums);
                        decodeSegments(nums, pos + 3, t1, v1, Segment.Linear(t0, v0, t1, v1) :: accRev)
                    }
            }
        }

    /// 指定時刻（秒）のモーション値をサンプルする。looping が true なら duration で折り返す。
    pub def sampleAt(clip: MotionClip, timeSec: Float64): MotionSample =
        let t =
            if (clip#duration <= 0.0) 0.0
            else if (clip#looping) {
                let wraps = Int32.toFloat64(Float64.clampToInt32(min = 0, max = 1000000, nanValue = 0, timeSec / clip#duration));
                let rem = timeSec - wraps * clip#duration;
                if (rem < 0.0) 0.0 else rem
            } else {
                if (timeSec < 0.0) 0.0 else if (timeSec > clip#duration) clip#duration else timeSec
            };
        Vector.foldLeft((acc, curve) -> {
            let v = evalCurve(curve, t);
            match curve#target {
                case TargetKind.Parameter   => { params = Map.insert(curve#id, v, acc#params) | acc }
                case TargetKind.PartOpacity => { partOpacities = Map.insert(curve#id, v, acc#partOpacities) | acc }
                case TargetKind.Model       => acc
            }
        }, { params = Map.empty(), partOpacities = Map.empty() }, clip#curves)

    def evalCurve(curve: Curve, t: Float64): Float64 =
        let n = Vector.length(curve#segments);
        if (n == 0 or t <= curve#startTime) curve#startValue
        else evalSegmentLoop(curve#segments, 0, n, t, curve#startValue)

    def evalSegmentLoop(segs: Vector[Segment], i: Int32, n: Int32, t: Float64, fallback: Float64): Float64 =
        if (i >= n) fallback
        else {
            let seg = Vector.get(i, segs);
            let (tEnd, vEnd) = segmentEnd(seg);
            if (t <= tEnd or i == n - 1) evalSegment(seg, t)
            else evalSegmentLoop(segs, i + 1, n, t, vEnd)
        }

    def segmentEnd(seg: Segment): (Float64, Float64) =
        match seg {
            case Segment.Linear(_, _, t1, v1)               => (t1, v1)
            case Segment.Bezier(_, _, _, _, _, _, t1, v1)   => (t1, v1)
            case Segment.Stepped(_, _, t1, v1)              => (t1, v1)
            case Segment.InverseStepped(_, _, t1, v1)       => (t1, v1)
        }

    def evalSegment(seg: Segment, t: Float64): Float64 =
        match seg {
            case Segment.Linear(t0, v0, t1, v1) =>
                let span = t1 - t0;
                if (span <= 1.0e-9) v1
                else {
                    let u = clamp01((t - t0) / span);
                    v0 + (v1 - v0) * u
                }
            case Segment.Bezier(t0, v0, _c1t, c1v, _c2t, c2v, t1, v1) =>
                let span = t1 - t0;
                if (span <= 1.0e-9) v1
                else {
                    let u = clamp01((t - t0) / span);
                    let inv = 1.0 - u;
                    inv * inv * inv * v0
                    + 3.0 * inv * inv * u * c1v
                    + 3.0 * inv * u * u * c2v
                    + u * u * u * v1
                }
            case Segment.Stepped(_t0, v0, t1, v1) =>
                if (t < t1) v0 else v1
            case Segment.InverseStepped(t0, v0, _t1, v1) =>
                if (t <= t0) v0 else v1
        }

    def clamp01(x: Float64): Float64 =
        if (x < 0.0) 0.0 else if (x > 1.0) 1.0 else x
}
