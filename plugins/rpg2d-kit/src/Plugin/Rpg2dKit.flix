pub mod Plugin.Rpg2dKit {
    pub type alias Memory = {
        visible = Set[(Int32, Int32)],
        seen = Set[(Int32, Int32)]
    }

    pub def empty(): Memory =
        { visible = Set#{}, seen = Set#{} }

    pub def observe(cells: Set[(Int32, Int32)], old: Memory): Memory =
        { visible = cells, seen = Set.union(old#seen, cells) }
}
