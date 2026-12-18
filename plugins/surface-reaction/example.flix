// SurfaceReactionExample.nextFire() で延焼先を求め、手番ごとにそのマスを油から除いて火に加えます。
mod SurfaceReactionExample {
    pub def nextFire(): Set[(Int32, Int32)] =
        let fire = Set#{(0, 0)};
        let oil = Set#{(1, 0), (2, 0)};
        Set.union(fire, Plugin.SurfaceReaction.spread(fire, oil))
}
