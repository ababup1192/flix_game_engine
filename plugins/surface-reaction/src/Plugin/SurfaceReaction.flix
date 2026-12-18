pub mod Plugin.SurfaceReaction {
    pub enum Surface with Eq {
        case Dry
        case Oil
        case Fire
        case Water
        case Ice
    }

    pub def heat(s: Surface): Surface =
        match s {
            case Surface.Oil => Surface.Fire
            case Surface.Ice => Surface.Water
            case _ => s
        }

    pub def chill(s: Surface): Surface =
        match s {
            case Surface.Fire => Surface.Dry
            case Surface.Water => Surface.Ice
            case _ => s
        }

    pub def spread(fire: Set[(Int32, Int32)], oil: Set[(Int32, Int32)]): Set[(Int32, Int32)] =
        Set.filter(p -> {
            let (x, y) = p;
            not Set.memberOf(p, fire) and (
                (x > -2147483648 and Set.memberOf((x - 1, y), fire)) or
                (x < 2147483647 and Set.memberOf((x + 1, y), fire)) or
                (y > -2147483648 and Set.memberOf((x, y - 1), fire)) or
                (y < 2147483647 and Set.memberOf((x, y + 1), fire)))
        }, oil)
}
