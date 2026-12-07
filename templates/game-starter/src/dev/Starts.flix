mod Starts {
    use fge::Resources

    /// 登録簿。先頭が起動の既定。
    pub def all(): List[Resources.Start[Res.Res, World.World]] =
        { name = "title", doc = "表紙（起動の既定）", args = Map.empty(), build = (_, w, _) -> Ok(w) } ::
        { name = "play", doc = "主人公が画面の真ん中に立つ所", args = Map.empty(), build = (_, w, _) -> Ok(World.begin(w)) } ::
        { name = "at", doc = "主人公を x・y（design の px。画面の外は内へ寄せる）に置いた所", args = Map#{"x" => "0", "y" => "0"}, build = at } :: Nil

    def at(res: Res.Res, w: World.World, args: Map[String, String]): Result[String, World.World] =
        forM (
            x <- coordOf("x", args);
            y <- coordOf("y", args)
        ) yield World.placeHero(res, { x = x, y = y }, w)

    def coordOf(name: String, args: Map[String, String]): Result[String, Float64] =
        let text = Map.getWithDefault(name, "0", args);
        Float64.fromString(text) |> Option.toOk("${name} は数（'${text}'）")
}
