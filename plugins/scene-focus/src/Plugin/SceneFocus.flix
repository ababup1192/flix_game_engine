pub mod Plugin.SceneFocus {
    use fge::{Clock}

    pub def firstActive(fallback: a, candidates: List[(Bool, a)]): a = match candidates {
        case Nil => fallback
        case (true, value) :: _ => value
        case _ :: rest => firstActive(fallback, rest)
    }

    pub def pace(paused: Bool): Clock.Pace[c, Unit] =
        let mode = if (paused) Clock.Run.Paused(()) else Clock.Run.Running;
        Clock.paceOf(mode)
}
