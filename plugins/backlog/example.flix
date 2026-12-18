// セーブ時に Backlog.readKeys で保存した既読情報を、ロード時に空の履歴へ戻す。
mod BacklogExample {
    use Plugin.Backlog

    pub def restore(limit: Int32, keys: List[String]): Backlog.State =
        let world = Backlog.withRead(keys, { backlog = Backlog.empty(limit) });
        world#backlog
}
