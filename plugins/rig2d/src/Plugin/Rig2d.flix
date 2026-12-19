// Rig2d — Live2D 不要の汎用 2D マルチメッシュスキニング＋キーフレームタイムライン＋バネ物理＋瞬き／口パク（純粋）。
// 外部 JAR・ネイティブ依存ゼロ、100% 純粋 Flix + Render.texturedPolygon。Desktop (WebGPU/GL) と Web (WASM) の両方でそのまま動く。
pub mod Plugin.Rig2d {
    use fge::{Color, Curve, JsonCodec, Num, Rect2, Render, Vec2}
    use Util.Json.Json

    pub type alias Bone = { name = String, parent = Int32, x = Float64, y = Float64 }

    pub type alias Vertex = {
        rx = Float64, ry = Float64,
        u = Float64, v = Float64,
        b0 = Int32, w0 = Float64,
        b1 = Int32, w1 = Float64,
        b2 = Int32, w2 = Float64
    }

    pub type alias PartMesh = {
        name = String,
        slot = String,
        variant = String,
        fillTex = String,
        rimTex = String,
        verts = Vector[Vertex],
        tris = Vector[Int32]
    }

    pub type alias Model = {
        aspect = Float64,
        bones = Vector[Bone],
        parts = List[PartMesh]
    }

    pub type alias BonePose = { deg = Float64, dx = Float64, dy = Float64, sx = Float64, sy = Float64 }

    pub type alias Keyframe = { at = Float64, pose = Map[String, BonePose] }

    pub type alias Clip = { duration = Float64, keys = List[Keyframe] }

    pub type alias SlotBlend = { now = String, prev = Option[String], xf = Float64 }

    /// フレーム積分の減衰バネ振り子（Live2D の物理演算グループ相当）。
    pub type alias Spring = { pos = Float64, vel = Float64 }

    pub def springZero(): Spring = { pos = 0.0, vel = 0.0 }

    /// バネ定数 stiffness・減衰 damping で target へ物理追従する（dt は自動クランプ）。
    pub def stepSpring(s: Spring, target: Float64, stiffness: Float64, damping: Float64, dt: Float64): Spring =
        let h = Float64.min(0.033, Float64.max(0.0, dt));
        let acc = (target - s#pos) * stiffness - s#vel * damping;
        let nv = s#vel + acc * h;
        let np = s#pos + nv * h;
        { pos = np, vel = nv }

    /// 3x3 制御点の 2 次ベジェ曲面ワープ（Live2D のワープデフォーマ相当）。
    /// 正規化領域 (u0..u1, v0..v1) 内の各頂点を 9 制御点の変位 (dx, dy) で C∞ 滑らかに変形する。
    /// targets が空なら全パーツに適用。
    pub type alias Warp3x3 = {
        targets = Set[String],
        u0 = Float64, v0 = Float64, u1 = Float64, v1 = Float64,
        p00 = Vec2.Vec2, p10 = Vec2.Vec2, p20 = Vec2.Vec2,
        p01 = Vec2.Vec2, p11 = Vec2.Vec2, p21 = Vec2.Vec2,
        p02 = Vec2.Vec2, p12 = Vec2.Vec2, p22 = Vec2.Vec2
    }

    def warpTargetsPart(w: Warp3x3, partName: String): Bool =
        Set.isEmpty(w#targets) or Set.memberOf(partName, w#targets)

    def evalWarp3x3(w: Warp3x3, rx: Float64, ry: Float64): (Float64, Float64) =
        let du = w#u1 - w#u0;
        let dv = w#v1 - w#v0;
        if (du <= 0.0001 or dv <= 0.0001) (0.0, 0.0)
        else {
            let s = Float64.max(0.0, Float64.min(1.0, (rx - w#u0) / du));
            let t = Float64.max(0.0, Float64.min(1.0, (ry - w#v0) / dv));
            let is = 1.0 - s;
            let it = 1.0 - t;
            let bu0 = is * is;
            let bu1 = 2.0 * s * is;
            let bu2 = s * s;
            let bv0 = it * it;
            let bv1 = 2.0 * t * it;
            let bv2 = t * t;
            let r0x = bu0 * w#p00#x + bu1 * w#p10#x + bu2 * w#p20#x;
            let r0y = bu0 * w#p00#y + bu1 * w#p10#y + bu2 * w#p20#y;
            let r1x = bu0 * w#p01#x + bu1 * w#p11#x + bu2 * w#p21#x;
            let r1y = bu0 * w#p01#y + bu1 * w#p11#y + bu2 * w#p21#y;
            let r2x = bu0 * w#p02#x + bu1 * w#p12#x + bu2 * w#p22#x;
            let r2y = bu0 * w#p02#y + bu1 * w#p12#y + bu2 * w#p22#y;
            (bv0 * r0x + bv1 * r1x + bv2 * r2x, bv0 * r0y + bv1 * r1y + bv2 * r2y)
        }

    def sumWarps(warps: List[Warp3x3], rx: Float64, ry: Float64): (Float64, Float64) =
        warps |> List.foldLeft((acc, w) -> {
            let (ax, ay) = acc;
            let (dx, dy) = evalWarp3x3(w, rx, ry);
            (ax + dx, ay + dy)
        }, (0.0, 0.0))

    /// 2D パーツに与える 3D 奥行き形状（身体の真ん中の縦軸に対する厚み z）。
    pub enum DepthProfile {
        /// 球面／楕円体（顔・目・口用）: 中心 (cx, cy), 半径 (rx, ry), 最大手前厚み depth
        case Sphere(Float64, Float64, Float64, Float64, Float64)
        /// 縦円柱（胴体・両腕用）: 軸 cx, 半径 rx, 最大厚み depth, 胸元盛り上がり (cy, ry, bump)
        case Cylinder(Float64, Float64, Float64, Float64, Float64, Float64)
        /// 一定深度の平面（後ろ髪など奥レイヤー用）
        case Flat(Float64)
    }

    /// 身体の中心に 1 本の軸を通した真の 3D 回転（Yaw: 左右向き / Pitch: 上下頷き）＋透視投影。
    pub type alias Axis3D = {
        targets = Set[String],
        cx = Float64,
        cy = Float64,
        yawDeg = Float64,
        pitchDeg = Float64,
        focal = Float64,
        depth = DepthProfile
    }

    def axisTargetsPart(ax: Axis3D, partName: String): Bool =
        Set.isEmpty(ax#targets) or Set.memberOf(partName, ax#targets)

    def evalDepth(profile: DepthProfile, rx: Float64, ry: Float64): Float64 = match profile {
        case DepthProfile.Sphere(cx, cy, radX, radY, depth) =>
            let dx = (rx - cx) / Float64.max(0.001, radX);
            let dy = (ry - cy) / Float64.max(0.001, radY);
            let q = Float64.max(0.0, 1.0 - dx * dx - dy * dy);
            // 中央を広く保ち、端っこほど奥へ丸く巻き込む Live2D 風スーパー楕円プロファイル
            let s1 = Num.sqrt(q);
            let s2 = Num.sqrt(s1);
            depth * (0.45 * s1 + 0.55 * s2)
        case DepthProfile.Cylinder(cx, radX, depth, chestY, chestRy, chestBump) =>
            let dx = (rx - cx) / Float64.max(0.001, radX);
            let q = Float64.max(0.0, 1.0 - dx * dx);
            // 中央はフラットに広く、肩外側・腕・スカート端ほど奥へキュッと丸く畳み込む
            let s1 = Num.sqrt(q);
            let s2 = Num.sqrt(s1);
            let baseZ = depth * (0.40 * s1 + 0.60 * s2);
            let cdy = (ry - chestY) / Float64.max(0.001, chestRy);
            let cq = Float64.max(0.0, 1.0 - dx * dx * 1.4 - cdy * cdy);
            baseZ + chestBump * cq
        case DepthProfile.Flat(z) => z
    }

    def applyAxis3D(ax: Axis3D, aspect: Float64, rx: Float64, ry: Float64): (Float64, Float64) =
        let x0 = (rx - ax#cx) * aspect;
        let y0 = ry - ax#cy;
        let z0 = evalDepth(ax#depth, rx, ry);
        let yRad = ax#yawDeg * Num.pi() / 180.0;
        let pRad = ax#pitchDeg * Num.pi() / 180.0;
        let (cy, sy) = (Num.cos(yRad), Num.sin(yRad));
        let (cp, sp) = (Num.cos(pRad), Num.sin(pRad));
        // Y 軸回転（身体の中心軸まわりの左右向き）
        let x1 = x0 * cy + z0 * sy;
        let z1 = (0.0 - x0) * sy + z0 * cy;
        // X 軸回転（上下頷き・見上げ）
        let y2 = y0 * cp + z1 * sp;
        let z2 = (0.0 - y0) * sp + z1 * cp;
        // 正面 (yaw=0, pitch=0) で元絵と 100% 一致するように基準透視倍率を正規化
        let f = Float64.max(0.8, ax#focal);
        let baseP = f / Float64.max(0.35, f - z0);
        let persp = (f / Float64.max(0.35, f - z2)) / baseP;
        (ax#cx + (x1 * persp) / aspect, ax#cy + y2 * persp)

    def applyAxes3D(axes: List[Axis3D], aspect: Float64, rx: Float64, ry: Float64): (Float64, Float64) =
        axes |> List.foldLeft((acc, ax) -> {
            let (px, py) = acc;
            applyAxis3D(ax, aspect, px, py)
        }, (rx, ry))

    pub def identityPose(): BonePose = { deg = 0.0, dx = 0.0, dy = 0.0, sx = 1.0, sy = 1.0 }

    pub def rotPose(deg: Float64): BonePose = { deg = deg, dx = 0.0, dy = 0.0, sx = 1.0, sy = 1.0 }

    pub def lerpPose(a: BonePose, b: BonePose, t: Float64): BonePose =
        let mix = (x, y) -> x + (y - x) * t;
        { deg = mix(a#deg, b#deg), dx = mix(a#dx, b#dx), dy = mix(a#dy, b#dy), sx = mix(a#sx, b#sx), sy = mix(a#sy, b#sy) }

    pub def addPose(a: BonePose, b: BonePose): BonePose =
        { deg = a#deg + b#deg, dx = a#dx + b#dx, dy = a#dy + b#dy, sx = a#sx * b#sx, sy = a#sy * b#sy }

    pub def lerpPoseMap(a: Map[String, BonePose], b: Map[String, BonePose], t: Float64): Map[String, BonePose] =
        let keys = Set.union(Map.keysOf(a), Map.keysOf(b)) |> Set.toList;
        keys |> List.map(k -> {
            let p0 = Map.get(k, a) |> Option.getWithDefault(identityPose());
            let p1 = Map.get(k, b) |> Option.getWithDefault(identityPose());
            (k, lerpPose(p0, p1, t))
        }) |> List.toMap

    // ── 純粋バネ物理・チェーン進行波・自動瞬き・自動リップシンク ──

    pub def springEase(rawP: Float64): Float64 =
        let p = Float64.max(0.0, Float64.min(1.0, rawP));
        if (p <= 0.0) 0.0
        else if (p >= 1.0) 1.0
        else if (p < 0.14) {
            let t = p / 0.14;
            0.0 - 0.09 * Num.sin(t * Num.pi())
        } else if (p < 0.58) {
            let t = (p - 0.14) / 0.44;
            let smooth = t * t * (3.0 - 2.0 * t);
            smooth * 1.13
        } else {
            let t = (p - 0.58) / 0.42;
            let decay = (1.0 - t) * (1.0 - t);
            1.0 + 0.13 * decay * Num.cos(t * Num.pi() * 2.15)
        }

    pub def inertiaWave(rawP: Float64, lag: Float64): Float64 =
        let p = Float64.max(0.0, Float64.min(1.0, (rawP - lag) / Float64.max(0.05, 1.0 - lag)));
        if (p <= 0.0 or p >= 1.0) 0.0
        else Num.sin(p * Num.pi() * 2.5) * (1.0 - p) * (1.0 - p)

    pub def chainWave(sec: Float64, freq: Float64, phaseStep: Float64, baseAmp: Float64, segment: Int32): Float64 =
        let segF = Int32.toFloat64(segment);
        let phase = segF * phaseStep;
        let gain = 1.0 + segF * 0.42;
        (Num.sin(sec * freq - phase) * 0.72 + Num.sin(sec * freq * 1.85 - phase * 1.3 + 0.5) * 0.28) * baseAmp * gain

    /// 自然な不規則間隔の自動瞬き（閉じている間 true。3.7秒周期と 6.3秒周期を重ねて機械的にならないようにする）。
    pub def isBlinking(sec: Float64): Bool =
        blinkStage(sec) == 2

    /// 3 段階瞬き（0 = 開, 1 = 半目, 2 = 閉）。開→半目→閉→半目→開の滑らかな瞬き用。
    pub def blinkStage(sec: Float64): Int32 =
        let stageOf = (period: Float64, startAt: Float64) -> {
            let p = sec - Float64.floor(sec / period) * period;
            let d = p - startAt;
            if (d < 0.0 or d >= 0.16) 0
            else if (d < 0.04 or d >= 0.12) 1
            else 2
        };
        Int32.max(stageOf(3.7, 3.52), stageOf(6.3, 6.12))

    /// 話している間の自然なリップシンク（0 = 閉じ, 1 = 小開き, 2 = 中開き）。
    pub def lipSyncLevel(sec: Float64, talking: Bool): Int32 =
        if (not talking) 0
        else {
            let wave = Num.sin(sec * 16.0) * 0.55 + Num.sin(sec * 25.3 + 0.8) * 0.45;
            if (wave > 0.28) 2
            else if (wave > -0.20) 1
            else 0
        }

    // ── マルチキーフレーム・タイムライン評価 ──

    pub def evalClip(clip: Clip, startPose: Map[String, BonePose], since: Float64): Map[String, BonePose] =
        let t = Float64.max(0.0, since);
        let chain = { at = 0.0, pose = startPose } :: clip#keys;
        def walk(ks: List[Keyframe]): Map[String, BonePose] = match ks {
            case Nil => startPose
            case k0 :: Nil => k0#pose
            case k0 :: k1 :: rest =>
                if (t <= k1#at) {
                    let span = k1#at - k0#at;
                    let u = if (span <= 0.0) 1.0 else Float64.max(0.0, Float64.min(1.0, (t - k0#at) / span));
                    lerpPoseMap(k0#pose, k1#pose, Curve.ease(Curve.Ease.InOutSine, u))
                } else {
                    walk(k1 :: rest)
                }
        };
        walk(chain)

    // ── JSON 読み込み ──

    def parseBone(json: Json): Option[Bone] =
        JsonCodec.expectObject(json) |> Option.map(obj -> {
            name = JsonCodec.stringOr("name", "", obj),
            parent = JsonCodec.intOr("parent", -1, obj),
            x = JsonCodec.floatOr("x", 0.5, obj),
            y = JsonCodec.floatOr("y", 0.5, obj)
        })

    def jsonFloat(json: Json): Option[Float64] = match json {
        case Json.JNumber(n) => BigDecimal.tryToFloat64(n)
        case _               => None
    }

    def jsonInt(json: Json): Option[Int32] = match json {
        case Json.JNumber(n) => BigDecimal.tryToInt32(n)
        case _               => None
    }

    def parseVertex(json: Json): Option[Vertex] =
        match json {
            case Json.JArray(vec) =>
                match Vector.toList(vec) {
                    case rxJ :: ryJ :: uJ :: vJ :: b0J :: w0J :: b1J :: w1J :: b2J :: w2J :: Nil =>
                        forM (rx <- jsonFloat(rxJ); ry <- jsonFloat(ryJ);
                              u <- jsonFloat(uJ); v <- jsonFloat(vJ);
                              b0 <- jsonInt(b0J); w0 <- jsonFloat(w0J);
                              b1 <- jsonInt(b1J); w1 <- jsonFloat(w1J);
                              b2 <- jsonInt(b2J); w2 <- jsonFloat(w2J))
                        yield { rx = rx, ry = ry, u = u, v = v, b0 = b0, w0 = w0, b1 = b1, w1 = w1, b2 = b2, w2 = w2 }
                    case _ => None
                }
            case _ => None
        }

    def parsePart(json: Json): Option[PartMesh] =
        forM (obj <- JsonCodec.expectObject(json);
              vertsList <- Map.get("verts", obj) |> Option.flatMap(JsonCodec.decodeList(parseVertex));
              trisList  <- Map.get("tris", obj)  |> Option.flatMap(JsonCodec.decodeList(jsonInt)))
        yield {
            name = JsonCodec.stringOr("name", "", obj),
            slot = JsonCodec.stringOr("slot", "", obj),
            variant = JsonCodec.stringOr("variant", "default", obj),
            fillTex = JsonCodec.stringOr("fillTex", "", obj),
            rimTex = JsonCodec.stringOr("rimTex", "", obj),
            verts = List.toVector(vertsList),
            tris = List.toVector(trisList)
        }

    pub def fromJson(raw: String): Option[Model] =
        forM (root <- Util.Json.parse(raw) |> Result.toOption |> Option.flatMap(JsonCodec.expectObject);
              bonesList <- Map.get("bones", root) |> Option.flatMap(JsonCodec.decodeList(parseBone));
              partsList <- Map.get("parts", root) |> Option.flatMap(JsonCodec.decodeList(parsePart)))
        yield {
            aspect = JsonCodec.floatOr("aspect", 0.75, root),
            bones = List.toVector(bonesList),
            parts = partsList
        }

    // ── FK + LBS ──

    pub type alias WorldBone = {
        wx = Float64, wy = Float64,
        m00 = Float64, m01 = Float64,
        m10 = Float64, m11 = Float64,
        rx = Float64, ry = Float64
    }

    pub def computeWorldBones(model: Model, poses: Map[String, BonePose], rect: Rect2.Rect2): Vector[WorldBone] =
        let n = Vector.length(model#bones);
        let w = rect#size#x;
        let h = rect#size#y;
        let ox = rect#position#x;
        let oy = rect#position#y;
        region rc {
            let out: Array[WorldBone, rc] = Array.repeat(rc, n, { wx = ox, wy = oy, m00 = 1.0, m01 = 0.0, m10 = 0.0, m11 = 1.0, rx = ox, ry = oy });
            def loop(i: Int32): Unit \ { Read[rc], Write[rc] } =
                if (i >= n) ()
                else {
                    let b = Vector.get(i, model#bones);
                    let rx = ox + b#x * w;
                    let ry = oy + b#y * h;
                    let p = Map.get(b#name, poses) |> Option.getWithDefault(identityPose());
                    let rad = p#deg * Num.pi() / 180.0;
                    let (c, s) = (Num.cos(rad), Num.sin(rad));
                    let l00 = c * p#sx;
                    let l01 = (0.0 - s) * p#sy;
                    let l10 = s * p#sx;
                    let l11 = c * p#sy;
                    let wb = if (b#parent < 0 or b#parent >= i) {
                        { wx = rx + p#dx * h, wy = ry + p#dy * h, m00 = l00, m01 = l01, m10 = l10, m11 = l11, rx = rx, ry = ry }
                    } else {
                        let parentBone = Array.get(b#parent, out);
                        let relX = rx - parentBone#rx + p#dx * h;
                        let relY = ry - parentBone#ry + p#dy * h;
                        let wx = parentBone#wx + parentBone#m00 * relX + parentBone#m01 * relY;
                        let wy = parentBone#wy + parentBone#m10 * relX + parentBone#m11 * relY;
                        let m00 = parentBone#m00 * l00 + parentBone#m01 * l10;
                        let m01 = parentBone#m00 * l01 + parentBone#m01 * l11;
                        let m10 = parentBone#m10 * l00 + parentBone#m11 * l10;
                        let m11 = parentBone#m10 * l01 + parentBone#m11 * l11;
                        { wx = wx, wy = wy, m00 = m00, m01 = m01, m10 = m10, m11 = m11, rx = rx, ry = ry }
                    };
                    Array.put(wb, i, out);
                    loop(i + 1)
                };
            loop(0);
            Array.toVector(out)
        }

    pub def evaluatePart(wb: Vector[WorldBone], part: PartMesh, rect: Rect2.Rect2): List[{ pos = Vec2.Vec2, uv = Vec2.Vec2 }] =
        evaluatePartWarped(wb, Nil, part, rect)

    pub def evaluatePartWarped(wb: Vector[WorldBone], warps: List[Warp3x3], part: PartMesh, rect: Rect2.Rect2): List[{ pos = Vec2.Vec2, uv = Vec2.Vec2 }] =
        evaluatePart3D(wb, Nil, warps, 0.75, part, rect)

    pub def evaluatePart3D(wb: Vector[WorldBone], axes: List[Axis3D], warps: List[Warp3x3], aspect: Float64, part: PartMesh, rect: Rect2.Rect2): List[{ pos = Vec2.Vec2, uv = Vec2.Vec2 }] =
        let nBones = Vector.length(wb);
        let ox = rect#position#x;
        let oy = rect#position#y;
        let w = rect#size#x;
        let h = rect#size#y;
        let activeAxes = axes |> List.filter(ax -> axisTargetsPart(ax, part#name));
        let hasAxes = not List.isEmpty(activeAxes);
        let activeWarps = warps |> List.filter(wp -> warpTargetsPart(wp, part#name));
        let hasWarps = not List.isEmpty(activeWarps);
        let applyBone = (bi: Int32, vx: Float64, vy: Float64) -> {
            let idx = if (bi >= 0 and bi < nBones) bi else 0;
            let b = Vector.get(idx, wb);
            let dx = vx - b#rx;
            let dy = vy - b#ry;
            (b#wx + b#m00 * dx + b#m01 * dy, b#wy + b#m10 * dx + b#m11 * dy)
        };
        let nVerts = Vector.length(part#verts);
        def build(i: Int32, acc: List[{ pos = Vec2.Vec2, uv = Vec2.Vec2 }]): List[{ pos = Vec2.Vec2, uv = Vec2.Vec2 }] =
            if (i < 0) acc
            else {
                let v = Vector.get(i, part#verts);
                let (drx, dry) = if (hasWarps) sumWarps(activeWarps, v#rx, v#ry) else (0.0, 0.0);
                let (rx3, ry3) = if (hasAxes) applyAxes3D(activeAxes, aspect, v#rx + drx, v#ry + dry) else (v#rx + drx, v#ry + dry);
                let vx = ox + rx3 * w;
                let vy = oy + ry3 * h;
                let (x0, y0) = applyBone(v#b0, vx, vy);
                let (x1, y1) = if (v#w1 > 0.0) applyBone(v#b1, vx, vy) else (0.0, 0.0);
                let (x2, y2) = if (v#w2 > 0.0) applyBone(v#b2, vx, vy) else (0.0, 0.0);
                let px = x0 * v#w0 + x1 * v#w1 + x2 * v#w2;
                let py = y0 * v#w0 + y1 * v#w1 + y2 * v#w2;
                build(i - 1, { pos = { x = px, y = py }, uv = { x = v#u, y = v#v } } :: acc)
            };
        build(nVerts - 1, Nil)

    def partAlphaOf(slots: Map[String, SlotBlend], part: PartMesh): Float64 =
        match Map.get(part#slot, slots) {
            case None => if (part#variant == "default") 1.0 else 0.0
            case Some(sb) =>
                if (part#variant == sb#now) {
                    match sb#prev {
                        case Some(pv) if pv != sb#now => sb#xf
                        case _                        => 1.0
                    }
                } else if (sb#prev == Some(part#variant)) {
                    1.0 - sb#xf
                } else {
                    0.0
                }
        }

    /// 1 パス通常カラー描画（パーツ順に描画: base → eyes → mouth など）。
    pub def renderColorParts(
        model: Model,
        poses: Map[String, BonePose],
        slots: Map[String, SlotBlend],
        rect: Rect2.Rect2,
        tint: Color,
        alpha: Float64,
        z: Int32
    ): List[Render.PlacedItem] =
        renderColorPartsWarped(model, poses, Nil, slots, rect, tint, alpha, z)

    /// ワープデフォーマ付きカラー描画（Live2D のワープデフォーマ＋ボーン FK の2段構成）。
    pub def renderColorPartsWarped(
        model: Model,
        poses: Map[String, BonePose],
        warps: List[Warp3x3],
        slots: Map[String, SlotBlend],
        rect: Rect2.Rect2,
        tint: Color,
        alpha: Float64,
        z: Int32
    ): List[Render.PlacedItem] =
        renderColorParts3D(model, poses, Nil, warps, slots, rect, tint, alpha, z)

    /// 3D 軸回転プロジェクタ（Yaw/Pitch + 透視投影）＋ワープデフォーマ＋ボーン FK 統合描画。
    pub def renderColorParts3D(
        model: Model,
        poses: Map[String, BonePose],
        axes: List[Axis3D],
        warps: List[Warp3x3],
        slots: Map[String, SlotBlend],
        rect: Rect2.Rect2,
        tint: Color,
        alpha: Float64,
        z: Int32
    ): List[Render.PlacedItem] =
        if (alpha <= 0.001 or List.isEmpty(model#parts)) Nil
        else {
            let wb = computeWorldBones(model, poses, rect);
            let origin = { x = 0.0, y = 0.0 };
            model#parts |> List.zipWithIndex |> List.filterMap(match (idx, part) -> {
                let pa = alpha * partAlphaOf(slots, part);
                if (pa <= 0.005 or Vector.isEmpty(part#verts) or Vector.isEmpty(part#tris)) None
                else {
                    let verts = evaluatePart3D(wb, axes, warps, model#aspect, part, rect);
                    let tinted = Render.tinted(tint, Render.texturedPolygon(part#fillTex, verts, part#tris, z + idx));
                    let styled = if (pa < 0.999) Render.fade(pa, tinted) else tinted;
                    Some(Render.at(origin, styled))
                }
            })
        }
}
