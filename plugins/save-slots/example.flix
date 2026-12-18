// 起動時に Plugin.SaveSlots.loadAll で読んだ状態を渡します。
// タイトルの「つづきから」は None なら無効にし、Some なら entry#payload を復元します。
pub mod SaveSlotsExample {
    pub def resume(slots: Plugin.SaveSlots.State): Option[Plugin.SaveSlots.Entry] =
        let world = { slots = slots };
        match Plugin.SaveSlots.latestSlot(world) {
            case None => None
            case Some(slot) => Plugin.SaveSlots.entryAt(slot, world)
        }
}
