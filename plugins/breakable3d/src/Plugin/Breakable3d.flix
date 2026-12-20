pub mod Plugin.Breakable3d {
    use fge::{PhysicsWorld3d}

    /// limit は軸力の上限 (N)、duration は破断までの連続超過時間 (秒)。
    pub type alias Settings = { limit = Float64, duration = Float64 }
    /// elapsed は連続超過時間 (秒)、broken は今回の判定結果。
    pub type alias ResultState = { elapsed = Float64, broken = Bool }

    /// 軸力の絶対値 (N) が制限を連続して超えた時間 (秒) を測る。破断後は呼び手がジョイントを外す。
    pub def step(s: Settings, load: Float64, dt: Float64, elapsed: Float64): ResultState =
        if (Float64.abs(load) > Float64.max(0.0, s#limit)) {
            let delta = Float64.max(0.0, dt);
            let total = Float64.max(0.0, elapsed) + delta;
            let duration = Float64.max(0.0, s#duration);
            // 1/60 秒を 6 回足した値が丸めで 0.1 秒にわずかに届かず、破断が 1 刻み遅れるのを防ぐ。
            { elapsed = total, broken = total >= duration or duration - total <= delta * 1.0e-12 }
        } else { elapsed = 0.0, broken = false }

    /// settings は監視条件、elapsed はセーブ時点の連続超過時間 (秒)。
    pub type alias Watch = { settings = Settings, elapsed = Float64 }

    enum Tracked { case Tracked(Map[Int32, Watch]) }

    /// 監視中のジョイント。破断や外部からの解除で監視を終える。
    pub type alias State = Tracked

    /// world は破断を反映した物理ワールド、state は次の監視状態、broken は今回破断した id の昇順。
    pub type alias Update = { world = PhysicsWorld3d.PhysicsWorld3d, state = State, broken = List[Int32] }

    /// ジョイントを登録する前の状態。
    pub def empty(): State = Tracked.Tracked(Map#{})

    /// 距離・ロープ・バネの監視を開始する。同じ id を再接続したときも 0 秒から始める。
    pub def watch(id: Int32, settings: Settings, state: State): State =
        restore(id, { settings = settings, elapsed = 0.0 }, state)

    /// セーブした監視条件と経過秒を戻す。
    pub def restore(id: Int32, saved: Watch, state: State): State = match state {
        case Tracked.Tracked(entries) =>
            Tracked.Tracked(Map.insert(id, { elapsed = Float64.max(0.0, saved#elapsed) | saved }, entries))
    }

    /// HUD やセーブ用に監視条件と経過秒を読む。監視していなければ None。
    pub def watchOf(id: Int32, state: State): Option[Watch] = match state {
        case Tracked.Tracked(entries) => Map.get(id, entries)
    }

    /// ジョイントを残したまま監視だけをやめる。
    pub def unwatch(id: Int32, state: State): State = match state {
        case Tracked.Tracked(entries) => Tracked.Tracked(Map.remove(id, entries))
    }

    /// 固定ステップ直後に 1 回呼ぶ。未計測なら経過秒を保ち、消えた id は通知せず監視から外す。
    pub def update(dt: Float64, world: PhysicsWorld3d.PhysicsWorld3d, state: State): Update = match state {
        case Tracked.Tracked(entries) if Map.isEmpty(entries) => { world = world, state = state, broken = Nil }
        case Tracked.Tracked(entries) =>
            // 解除前の同じステップのピークを使う。id ごとに World を走査し直さない。
            let (next, broken) = Vector.foldLeft((acc, sample) -> {
                let (active, ids) = acc;
                match (Map.get(sample#id, entries), sample#reaction) {
                    case (None, _) => acc
                    case (Some(item), None) => (Map.insert(sample#id, item, active), ids)
                    case (Some(item), Some(load)) =>
                        let result = step(item#settings, load#peak, dt, item#elapsed);
                        if (result#broken) (active, sample#id :: ids)
                        else (Map.insert(sample#id, { elapsed = result#elapsed | item }, active), ids)
                }
            }, (Map#{}, Nil), PhysicsWorld3d.jointReactions(world));
            let ids = List.reverse(broken);
            { world = PhysicsWorld3d.removeJoints(ids, world), state = Tracked.Tracked(next), broken = ids }
    }
}
