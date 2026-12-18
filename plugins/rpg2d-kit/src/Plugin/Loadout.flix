pub mod Plugin.Loadout {
    pub type alias Slots = Map[Int32, Int32]

    pub def empty(): Slots = Map.empty()

    pub def at(slot: Int32, slots: Slots): Option[Int32] =
        Map.get(slot, slots)

    pub def equip(slot: Int32, id: Int32, slots: Slots): Slots =
        Map.insert(slot, id, remove(id, slots))

    pub def remove(id: Int32, slots: Slots): Slots =
        removeMatches(id, Map.toList(slots), slots)

    def removeMatches(id: Int32, entries: List[(Int32, Int32)], slots: Slots): Slots =
        match entries {
            case Nil => slots
            case (slot, item) :: rest =>
                removeMatches(id, rest, if (item == id) Map.remove(slot, slots) else slots)
        }
}
