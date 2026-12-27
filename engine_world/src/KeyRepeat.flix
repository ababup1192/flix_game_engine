// KeyRepeat — 押し続けたキーの繰り返し（OS の key repeat と同じ: 押した時に 1 回、少し待ってから一定の間隔）。
// k はキーそのものでも向き（Dir4 など）でもよい。向きを入れれば上下左右を 1 つの State で扱える。

pub mod KeyRepeat {

    /// delay = 押してから繰り返しが始まるまでの秒、interval = 繰り返しの間隔の秒。
    pub type alias Config = { delay = Float64, interval = Float64 }

    /// active = 繰り返しの対象（離すと None）、waited = 前に返してから貯まった秒。
    enum StateValue[k] {
        case StateValue({ active = Option[k], waited = Float64, repeating = Bool })
    }

    pub type alias State[k] = StateValue[k]

    pub def defaults(): Config = { delay = 0.35, interval = 0.08 }

    pub def empty(): State[k] = StateValue.StateValue({ active = None, waited = 0.0, repeating = false })

    /// 1 フレーム分。pressed = このフレームで押した物、held = 押している物。
    /// 戻り値の Option はこのフレームで動かす物（押した時と、繰り返しの時）。
    /// 押した物だけが動き始め（押したまま画面を開いても動かない）、後から押した物が勝つ。
    /// 返すのは 1 回の呼びで最大 1 回。
    pub def step(cfg: Config, keys: { pressed = Option[k], held = List[k] }, dt: Float64,
                 s: State[k]): (State[k], Option[k]) with Eq[k] =
        let StateValue.StateValue(state) = s;
        match (keys#pressed, state#active) {
            case (Some(key), _) =>
                (StateValue.StateValue({ active = Some(key), waited = 0.0, repeating = false }), Some(key))
            case (None, Some(key)) if List.memberOf(key, keys#held) =>
                let waited = state#waited + dt;
                let due = if (state#repeating) cfg#interval else cfg#delay;
                // WhyNot: 余りを次へ持ち越さない。重いフレームの後にまとめて何個も進む。
                if (waited >= due)
                    (StateValue.StateValue({ waited = 0.0, repeating = true | state }), Some(key))
                else
                    (StateValue.StateValue({ waited = waited | state }), None)
            case _ => (empty(), None)
        }

    /// 繰り返しに入っているか（一覧の端で、繰り返し中は止め、押し直した時だけ反対へ回す時に使う）。
    pub def isRepeating(s: State[k]): Bool =
        let StateValue.StateValue(state) = s;
        state#repeating
}
