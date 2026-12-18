// A pure charge-based scheduler. The caller owns the units, eligibility and turn cost.
// IDs must be unique. Smaller IDs win ties. Cost and rates must be positive.
pub mod Plugin.TurnGauge {
    pub type alias Rules[a] = {
        cost=Int32, id=a -> Int32, rate=a -> Int32,
        charge=a -> Int32, update=(a, Int32) -> a
    }

    pub def ticks(r:Rules[a], unit:a):Int32 =
        let remaining=r#cost-(r#charge)(unit);
        if(remaining<=0) 0 else 1+(remaining-1)/(r#rate)(unit)

    pub def next(r:Rules[a], units:List[a]):Option[a] = match units {
        case Nil => None
        case first :: rest =>
            Some(List.foldLeft((best,u) -> {
                let t=ticks(r,u);
                let b=ticks(r,best);
                if(t<b or (t==b and (r#id)(u)<(r#id)(best))) u else best
            },first,rest))
    }

    pub def advance(r:Rules[a], dt:Int32, unit:a):a =
        (r#update)(unit,(r#charge)(unit)+dt*(r#rate)(unit))

    pub def spend(r:Rules[a], unit:a):a =
        (r#update)(unit,(r#charge)(unit)-r#cost)

    // Keep overrun when several gauges cross the threshold on the same tick.
    pub def preview(r:Rules[a], count:Int32, units:List[a]):List[a] =
        if(count<=0) Nil else match next(r,units) {
            case None => Nil
            case Some(actor) =>
                let dt=ticks(r,actor);
                let after=List.map(u -> advance(r,dt,if((r#id)(u)==(r#id)(actor)) spend(r,u) else u),units);
                actor :: preview(r,count-1,after)
        }
}
