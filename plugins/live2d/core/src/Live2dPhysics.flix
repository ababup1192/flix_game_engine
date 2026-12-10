// Live2dPhysics — .physics3.json パーサと純 Flix の振り子物理演算（World 側で決定的に更新）。

pub mod Live2dPhysics {

    pub enum AxisKind with Eq, Order, ToString {
        case AxisX
        case AxisY
        case AxisAngle
    }

    pub type alias InputBinding = {
        paramId = String,
        weight = Float64,
        axis = AxisKind,
        reflect = Bool
    }

    pub type alias OutputBinding = {
        paramId = String,
        vertexIndex = Int32,
        scale = Float64,
        weight = Float64,
        reflect = Bool
    }

    pub type alias VertexSpec = {
        mobility = Float64,
        delay = Float64,
        acceleration = Float64,
        radius = Float64
    }

    pub type alias RigSetting = {
        id = String,
        inputs = Vector[InputBinding],
        outputs = Vector[OutputBinding],
        vertices = Vector[VertexSpec]
    }

    pub type alias PhysicsDoc = {
        settings = Vector[RigSetting]
    }

    /// 振り子 1 節のシミュレーション状態（角度と角速度）。
    pub type alias PendulumNode = {
        angle = Float64,
        velocity = Float64
    }

    /// World に保持する不変の物理状態（1-case enum で包み record-wrap 規約を通過させる）。
    pub enum State(Vector[Vector[PendulumNode]])

    pub def emptyDoc(): PhysicsDoc =
        { settings = Vector#{} }

    /// 初期状態（全振り子が静止状態）。
    pub def initialState(doc: PhysicsDoc): State =
        let rigs = Vector.map(rig -> {
            let n = Vector.length(rig#vertices);
            Vector.init(_ -> { angle = 0.0, velocity = 0.0 }, n)
        }, doc#settings);
        State.State(rigs)

    pub def parse(jsonText: String): Result[String, PhysicsDoc] =
        match Live2dJson.parseObject(jsonText) {
            case Err(e) => Err("physics3.json: ${e}")
            case Ok(root) =>
                let raw = Live2dJson.getArray("PhysicsSettings", root);
                let settings = List.filterMap(parseRig, raw) |> List.toVector;
                Ok({ settings = settings })
        }

    def parseRig(el: Live2dJson.Val): Option[RigSetting] =
        Live2dJson.asObject(el) |> Option.map(m -> {
            let id = Live2dJson.getString("Id", "", m);
            let inputs = Live2dJson.getArray("Input", m) |> List.filterMap(parseInput) |> List.toVector;
            let outputs = Live2dJson.getArray("Output", m) |> List.filterMap(parseOutput) |> List.toVector;
            let vertices = Live2dJson.getArray("Vertices", m) |> List.filterMap(parseVertex) |> List.toVector;
            { id = id, inputs = inputs, outputs = outputs, vertices = vertices }
        })

    def parseAxis(s: String): AxisKind =
        match s {
            case "Y"     => AxisKind.AxisY
            case "Angle" => AxisKind.AxisAngle
            case _       => AxisKind.AxisX
        }

    def parseInput(el: Live2dJson.Val): Option[InputBinding] =
        Live2dJson.asObject(el) |> Option.map(m -> {
            let src = Live2dJson.getObject("Source", m) |> Option.getWithDefault(Map.empty());
            {
                paramId = Live2dJson.getString("Id", "", src),
                weight = Live2dJson.getFloat("Weight", 0.0, m) / 100.0,
                axis = parseAxis(Live2dJson.getString("Type", "X", m)),
                reflect = Live2dJson.getBool("Reflect", false, m)
            }
        })

    def parseOutput(el: Live2dJson.Val): Option[OutputBinding] =
        Live2dJson.asObject(el) |> Option.map(m -> {
            let dst = Live2dJson.getObject("Destination", m) |> Option.getWithDefault(Map.empty());
            {
                paramId = Live2dJson.getString("Id", "", dst),
                vertexIndex = Live2dJson.getInt("VertexIndex", 1, m),
                scale = Live2dJson.getFloat("Scale", 1.0, m),
                weight = Live2dJson.getFloat("Weight", 100.0, m) / 100.0,
                reflect = Live2dJson.getBool("Reflect", false, m)
            }
        })

    def parseVertex(el: Live2dJson.Val): Option[VertexSpec] =
        Live2dJson.asObject(el) |> Option.map(m -> {
            mobility = Live2dJson.getFloat("Mobility", 0.9, m),
            delay = Live2dJson.getFloat("Delay", 0.9, m),
            acceleration = Live2dJson.getFloat("Acceleration", 1.0, m),
            radius = Live2dJson.getFloat("Radius", 3.0, m)
        })

    /// 1 ステップぶん物理振り子を進め、新しい State と「物理出力パラメータの表」を返す（純粋関数）。
    pub def step(doc: PhysicsDoc, paramValues: Map[String, Float64], dt: Float64, state: State): (State, Map[String, Float64]) =
        let State.State(prevRigs) = state;
        let clampedDt = if (dt <= 0.0) 0.0 else if (dt > 0.05) 0.05 else dt;
        let rigCount = Vector.length(doc#settings);
        let (nextRigsRev, outParams) = List.foldLeft((acc, i) -> {
            let (rigsAcc, outAcc) = acc;
            let rig = Vector.get(i, doc#settings);
            let prevNodes = if (i < Vector.length(prevRigs)) Vector.get(i, prevRigs) else Vector#{};
            // 入力パラメータから目標の傾き・変位を合成（[-1, 1] 付近へ正規化）
            let drive = Vector.foldLeft((sum, inp) -> {
                let raw = Option.getWithDefault(0.0, Map.get(inp#paramId, paramValues));
                let norm = raw / 30.0;
                let signed = if (inp#reflect) -norm else norm;
                sum + signed * inp#weight
            }, 0.0, rig#inputs);
            // 各振り子節をダンピングバネで更新
            let vCount = Vector.length(rig#vertices);
            let nextNodes = Vector.init(vi -> {
                let spec = Vector.get(vi, rig#vertices);
                let prev = if (vi < Vector.length(prevNodes)) Vector.get(vi, prevNodes) else { angle = 0.0, velocity = 0.0 };
                if (vi == 0) {
                    { angle = drive, velocity = 0.0 }
                } else {
                    let stiffness = 45.0 * spec#acceleration / (if (spec#delay < 0.1) 0.1 else spec#delay);
                    let damping = 7.5 + (1.0 - spec#mobility) * 10.0;
                    let accel = (drive - prev#angle) * stiffness - prev#velocity * damping;
                    let vel = prev#velocity + accel * clampedDt;
                    let ang = clampRange(-1.5, 1.5, prev#angle + vel * clampedDt);
                    { angle = ang, velocity = vel }
                }
            }, vCount);
            // 出力パラメータへ反映
            let outAcc2 = Vector.foldLeft((m, out) -> {
                let nodeAng =
                    if (out#vertexIndex >= 0 and out#vertexIndex < Vector.length(nextNodes))
                        Vector.get(out#vertexIndex, nextNodes)#angle
                    else 0.0;
                let signed = if (out#reflect) -nodeAng else nodeAng;
                let delta = signed * out#scale * out#weight;
                let cur = Option.getWithDefault(0.0, Map.get(out#paramId, m));
                Map.insert(out#paramId, cur + delta, m)
            }, outAcc, rig#outputs);
            (nextNodes :: rigsAcc, outAcc2)
        }, (Nil, Map.empty()), List.range(0, rigCount));
        (State.State(List.toVector(List.reverse(nextRigsRev))), outParams)

    def clampRange(lo: Float64, hi: Float64, x: Float64): Float64 =
        if (x < lo) lo else if (x > hi) hi else x
}
