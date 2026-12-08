mod Starts {
    use fge::Resources

    /// 登録簿。先頭が起動の既定。
    pub def all(): List[Resources.Start[Res.Res, World.World]] =
        { name = "gate", doc = "村の入口の会話の頭（起動の既定）", args = Map.empty(), build = (res, w, _) -> Ok(World.begin(res, w)) } :: Nil
}
