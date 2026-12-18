pub mod Plugin.ActionInput {
    pub type alias Buffer[a,p] = List[{action=a, payload=p, remaining=Int32}]

    pub def empty(): Buffer[a,p] = Nil

    /// ticks includes the first simulation tick. Never age on render-only frames.
    pub def push(action:a, payload:p, ticks:Int32, buffer:Buffer[a,p]): Buffer[a,p] =
        if(ticks<=0) buffer
        else buffer ::: List#{{action=action,payload=payload,remaining=ticks}}

    pub def peek(action:a, buffer:Buffer[a,p]): Option[p] with Eq[a] =
        List.find(item -> item#action==action,buffer) |> Option.map(item -> item#payload)

    /// A rejected transition must leave other actions and later presses intact.
    pub def consume(action:a, buffer:Buffer[a,p]): Buffer[a,p] with Eq[a] =
        match buffer {
            case Nil => Nil
            case item :: rest => if(item#action==action) rest else item :: consume(action,rest)
        }

    pub def advance(buffer:Buffer[a,p]): Buffer[a,p] =
        List.filterMap(item -> if(item#remaining<=1) None else Some({remaining=item#remaining-1 | item}),buffer)
}
