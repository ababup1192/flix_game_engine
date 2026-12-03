// Flow.Internal.Walk — flow の walk・face の 1 フレームごとの決め（着いた・落ちた・詰まった・max と、押す物）と問い near の値。
// World に依らない純粋な計算だけを置く。フレームを進める所は Flow の walkLine。
pub mod Flow.Internal.Walk {
    use GameEngine.Key

    pub enum Leg with Eq {
        case Walk
        case Face
    }

    /// walk・face の途中の様子。start = 歩き出した足元・lowest = 落ちたとみなす高さの基準・last = 前のフレームの足元・
    /// used = 使ったフレーム・max = フレームの上限・path = 歩いた道のり・airborne = 床を離れたままの秒・
    /// pushed = 今の区切りで前を押した秒・windowLeft = 今の区切りの初めの残りの距離・angle = 前のフレームの向きの差（度・右が正）。
    pub type alias LegRec = { leg = Leg, name = String, start = Vec3.Vec3, lowest = Float64, last = Vec3.Vec3,
                          used = Int32, max = Int32, maxSecs = Float64, path = Float64, airborne = Float64,
                          pushed = Float64, windowLeft = Float64, angle = Float64 }

    /// 1 フレームの決め: Go(次の様子, 前を押す, 回す向き -1 = 左・0・1 = 右)・Done(成功の知らせ)・Fail(理由)。
    pub enum LegMove {
        case Go(LegRec, Bool, Int32)
        case Done(Option[String])
        case Fail(String)
    }

    pub type alias LegKeys = { forward = Set[Key], left = Set[Key], right = Set[Key] }

    /// 着いたとみなす高さの差（m）。
    // WhyNot: 水平の距離だけで着いたにしない — 橋の下や上の階の真下を通っただけで着いたことになる。
    def arriveHeight(): Float64 = 1.0

    /// 前へ歩きながら向きを直してよい向きの差（度）。これを超える間はその場で回る。
    // WhyNot: 前を押したまま大きく回らない — 一定の速さで回るゲームでは小さな円を描いて着かない。
    def walkTurnLimit(): Float64 = 20.0

    /// 向きが合ったとみなす差（度）。
    def aimTolerance(): Float64 = 3.0

    /// 詰まりの判定: stuckWindow 秒前を押して stuckGain m も近づかなければ詰まった。
    def stuckWindow(): Float64 = 1.0
    def stuckGain(): Float64 = 0.1

    /// 落ちた判定: 床を離れたまま fallSecs 秒か、始まりと行き先の低い方より fallDepth m 下。
    def fallSecs(): Float64 = 1.5
    def fallDepth(): Float64 = 2.0


    pub def legKeysOf(keys: LegKeys, forward: Bool, turn: Int32): Set[Key] =
        let turning = if (turn < 0) keys#left else if (turn > 0) keys#right else Set.empty();
        if (forward) Set.union(keys#forward, turning) else turning

    pub def legOf(leg: Leg, name: String, maxSecs: Float64, max: Int32, pose: Flow.Pose, target: Flow.Place): LegRec =
        { leg = leg, name = name, start = pose#feet, lowest = Float64.min(pose#feet#y, target#at#y), last = pose#feet,
          used = 0, max = max, maxSecs = maxSecs, path = 0.0, airborne = 0.0,
          pushed = 0.0, windowLeft = horizontalGap(pose#feet, target#at), angle = 0.0 }

    pub def legMoveOf(dt: Float64, rec: LegRec, pose: Flow.Pose, target: Option[Flow.Place]): LegMove = match target {
        case None        => LegMove.Fail("${legVerb(rec)} ${rec#name}: ${noPlaceWhy(rec#name)}")
        case Some(place) => legMove(dt, rec, pose, place)
    }

    /// 今の姿勢を受けて、着いた・落ちた・詰まった・max を決め、続けるなら押す物を決める。
    def legMove(dt: Float64, rec0: LegRec, pose: Flow.Pose, place: Flow.Place): LegMove =
        let feet = pose#feet;
        let stepped = if (rec0#used == 0) 0.0 else dt;
        let rec = { path = rec0#path + Vec3.length(Vec3.sub(feet, rec0#last)), last = feet,
                    airborne = if (pose#onFloor) 0.0 else rec0#airborne + stepped | rec0 };
        let left = horizontalGap(feet, place#at);
        let angle = angleTo(pose#facing, feet, place#at);
        match rec#leg {
            case Leg.Walk => walkMove(dt, rec, feet, place, left, angle)
            case Leg.Face => faceMove(rec, feet, left, angle)
        }

    def walkMove(dt: Float64, rec: LegRec, feet: Vec3.Vec3, place: Flow.Place, left: Float64, angle: Float64): LegMove =
        let window = rec#pushed >= stuckWindow();
        let rise = place#at#y - feet#y;
        if (isInside(feet, place)) LegMove.Done(Some(walkNote(dt, rec, feet)))
        else if (left <= place#radius) LegMove.Fail(legWhy(dt, rec, "真上か真下に来たが高さが ${showNum(Float64.abs(rise))} m 違う", feet, left, angle))
        else if (rec#airborne >= fallSecs() or feet#y < rec#lowest - fallDepth()) LegMove.Fail(legWhy(dt, rec, "落ちた", feet, left, angle))
        else if (window and rec#windowLeft - left < stuckGain()) LegMove.Fail(legWhy(dt, rec, "詰まった", feet, left, angle))
        else if (rec#used >= rec#max) LegMove.Fail(legWhy(dt, rec, maxText(rec), feet, left, angle))
        else {
            let forward = Float64.abs(angle) <= walkTurnLimit();
            let turn = if (Float64.abs(angle) > aimTolerance()) signOf(angle) else 0;
            let pushed = (if (window) 0.0 else rec#pushed) + (if (forward) dt else 0.0);
            let windowLeft = if (window) left else rec#windowLeft;
            LegMove.Go({ used = rec#used + 1, pushed = pushed, windowLeft = windowLeft, angle = angle | rec }, forward, turn)
        }

    /// 向きが合った（行き過ぎて差の符号が変わった時も合ったとする）・足元が場所の真上なら終わり。
    // WhyNot: 差が aimTolerance に入るまで回し続けない — 1 フレームに回る角が 2 × aimTolerance を超えるゲームでは左右に振れ続ける。
    def faceMove(rec: LegRec, feet: Vec3.Vec3, left: Float64, angle: Float64): LegMove =
        let crossed = rec#used > 0 and rec#angle * angle < 0.0 and Float64.abs(angle) < 90.0;
        if (left < 0.001 or Float64.abs(angle) <= aimTolerance() or crossed) LegMove.Done(None)
        else if (rec#used >= rec#max) LegMove.Fail(legWhy(0.0, rec, maxText(rec), feet, left, angle))
        else LegMove.Go({ used = rec#used + 1, angle = angle | rec }, false, signOf(angle))

    def signOf(x: Float64): Int32 = if (x < 0.0) -1 else 1

    def horizontalGap(a: Vec3.Vec3, b: Vec3.Vec3): Float64 =
        let dx = b#x - a#x;
        let dz = b#z - a#z;
        Num.sqrt(dx * dx + dz * dz)

    /// facing から feet → at の水平の向きまでの角（度・-180..180・右 = +Z から +X の方へ回る向きが正）。
    def angleTo(facing: Vec3.Vec3, feet: Vec3.Vec3, at: Vec3.Vec3): Float64 =
        let dx = at#x - feet#x;
        let dz = at#z - feet#z;
        let cross = facing#z * dx - facing#x * dz;
        let dot = facing#x * dx + facing#z * dz;
        PortableMath.atan2(cross, dot) * 180.0 / PortableMath.pi()

    def isInside(feet: Vec3.Vec3, place: Flow.Place): Bool =
        horizontalGap(feet, place#at) <= place#radius and Float64.abs(place#at#y - feet#y) <= arriveHeight()


    pub def nearName(feet: Vec3.Vec3, places: Map[String, Flow.Place]): String =
        places |> Map.foldLeftWithKey((best, name, place) ->
            if (not isInside(feet, place)) best
            else {
                let gap = horizontalGap(feet, place#at);
                match best {
                    case Some((bestGap, _)) if bestGap <= gap => best
                    case _                                    => Some((gap, name))
                }
            }, None) |> Option.map(snd) |> Option.getWithDefault("-")

    def legVerb(rec: LegRec): String = if (rec#leg == Leg.Walk) "walk" else "face"

    def maxText(rec: LegRec): String = "max（${showNum(rec#maxSecs)} 秒）に当たった"

    def legWhy(dt: Float64, rec: LegRec, what: String, feet: Vec3.Vec3, left: Float64, angle: Float64): String =
        let secs = Int32.toFloat64(rec#used) * dt;
        let timed = if (dt > 0.0) "${showNum(secs)} 秒・" else "";
        "${legVerb(rec)} ${rec#name}: ${what}（${timed}残り ${showNum(left)} m・足元 (${showNum(feet#x)}, ${showNum(feet#y)}, ${showNum(feet#z)})・" +
        "向きの差 ${showNum(Float64.abs(angle))}°）"

    def walkNote(dt: Float64, rec: LegRec, feet: Vec3.Vec3): String =
        let rise = feet#y - rec#start#y;
        let sign = if (rise >= 0.0) "+" else "";
        "walk ${rec#name} ${showNum(Int32.toFloat64(rec#used) * dt)} 秒・道のり ${showNum(rec#path)} m・上った高さ ${sign}${showNum(rise)} m"

    /// 小数 2 桁に丸めた字。
    def showNum(x: Float64): String =
        let rounded = Float64.round(x * 100.0) / 100.0;
        Float64.toString(if (rounded == 0.0) 0.0 else rounded)

    pub def noWalkerWhy(): String = "ゲームの flow の表（App.withFlow）に walker が無い"
    pub def noPlaceWhy(place: String): String = "場所 '${place}' は walker の places に無い"
}
