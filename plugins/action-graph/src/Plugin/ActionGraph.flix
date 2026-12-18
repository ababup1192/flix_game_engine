pub mod Plugin.ActionGraph {
    pub type alias Cursor[a] = { node = a, elapsed = Float64 }
    pub type alias Edge[a, e] = { source = a, target = a, delay = Float64, enabled = Bool, event = e }
    pub type alias Result[a, e] = { cursor = Cursor[a], event = Option[e] }

    pub def init(node: a): Cursor[a] = { node = node, elapsed = 0.0 }

    pub def edge(source: a, target: a, delay: Float64, enabled: Bool, event: e): Edge[a, e] =
        { source = source, target = target, delay = delay, enabled = enabled, event = event }

    /// One decision per simulation tick, in list order. Time advances before
    /// evaluating delays. Explicit self transitions restart the clock too.
    pub def step(dt: Float64, edges: List[Edge[a, e]], current: Cursor[a]): Result[a, e] with Eq[a] =
        let age = current#elapsed + Float64.max(0.0, dt);
        match List.find(r -> r#enabled and r#source == current#node and age >= r#delay, edges) {
            case Some(r) => { cursor = init(r#target), event = Some(r#event) }
            case None => { cursor = { elapsed = age | current }, event = None }
        }

    pub type alias Window[a, e] = { first = Int32, last = Int32, source = a, target = a, enabled = Bool, event = e }

    pub enum Decision with Eq, ToString {
        case Selected, LowerPriority, WrongSource, Disabled, InvalidWindow, TooEarly, TooLate
    }

    /// Inclusive simulation ticks since entering the node. A negative or reversed window never opens.
    pub def window(first: Int32, last: Int32, source: a, target: a, enabled: Bool, event: e): Window[a, e] =
        { first = first, last = last, source = source, target = target, enabled = enabled, event = event }

    def decision(age: Int32, r: Window[a, e], node: a): Decision with Eq[a] =
        if (r#first < 0 or r#last < r#first) Decision.InvalidWindow
        else if (r#source != node) Decision.WrongSource
        else if (not r#enabled) Decision.Disabled
        else if (age < r#first) Decision.TooEarly
        else if (age > r#last) Decision.TooLate
        else Decision.Selected

    /// Pass the current tick, starting at zero. Reset age on any transition, including reentry.
    pub def stepTicks(age: Int32, edges: List[Window[a, e]], node: a): Option[(a, e)] with Eq[a] =
        match List.find(r -> decision(age, r, node) == Decision.Selected, edges) {
            case Some(r) => Some((r#target, r#event))
            case None => None
        }

    /// One result per candidate, in list order. Only eligible alternatives lose on priority.
    pub def explainTicks(age: Int32, edges: List[Window[a, e]], node: a): List[Decision] with Eq[a] =
        let (_, results) = List.foldLeft((acc, r) -> {
            let (chosen, prev) = acc;
            let reason = decision(age, r, node);
            let ok = reason == Decision.Selected;
            let status = if (chosen and ok) Decision.LowerPriority else reason;
            (chosen or ok, status :: prev)
        }, (false, Nil), edges);
        List.reverse(results)

    pub type alias Active[a] = {phase=a, age=Int32, timeout=Option[(Int32,a)]}
    pub type alias Rule[a,e] = {target=a, event=e, sources=Option[List[a]], enabled=Bool,
        first=Int32, last=Int32, timeout=Option[(Int32,a)]}

    pub def idle(phase: a): Active[a] = {phase=phase, age=0, timeout=None}

    /// Without allowFrom, every source including the target itself is eligible.
    pub def define(target: a, event: e): Rule[a,e] =
        {target=target, event=event, sources=None, enabled=true,
         first=0, last=2147483647, timeout=None}

    pub def allowFrom(sources: List[a], rule: Rule[a,e]): Rule[a,e] =
        {sources=Some(sources) | rule}

    pub def require(condition: Bool, rule: Rule[a,e]): Rule[a,e] =
        {enabled=rule#enabled and condition | rule}

    /// Inclusive frame window on the source, independent of target duration.
    pub def during(first: Int32, last: Int32, rule: Rule[a,e]): Rule[a,e] =
        {first=first, last=last | rule}

    /// Entry counts as tick one. Non-positive durations disable the rule.
    pub def duration(ticks: Int32, finish: a, rule: Rule[a,e]): Rule[a,e] =
        {timeout=Some((ticks,finish)), enabled=rule#enabled and ticks>0 | rule}

    /// Pick once before simulation. Only the winning event should consume input.
    pub def enter(current: Active[a], rules: List[Rule[a,e]]): Option[(Active[a],e)] with Eq[a] =
        let winner=List.find(r -> {
            let allowed=match r#sources {
                case None => true
                case Some(xs) => List.exists(x -> x==current#phase,xs)
            };
            let edge=window(r#first,r#last,current#phase,r#target,r#enabled and allowed,r#event);
            decision(current#age,edge,current#phase)==Decision.Selected
        }, rules);
        Option.map(r -> ({phase=r#target,age=0,timeout=r#timeout},r#event),winner)

    /// Advance once after simulation. An early finish uses the same exit as expiry.
    pub def advance(finishEarly: Bool, current: Active[a]): Active[a] =
        match current#timeout {
            case Some((ticks,exit)) if finishEarly or current#age>=ticks-1 => idle(exit)
            case _ => if(current#age==2147483647) current else {age=current#age+1 | current}
        }
}
