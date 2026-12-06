// Starts — 始まりの登録簿（App.withStarts。Game が Resources.liftStart で組の行へ持ち上げる）。名前と引数から、新しく作った初期の World を場面へ組む。
// 起動（START="at x=4 z=-2 yaw=90"）・リモートの POST /start・flow の `start at`・テストの App.startOrBug が同じ表を引く。
// 場面を足したら、その場面へ入る始まりもここに 1 行足す（テストと flow がその場面から始められる）。
mod Starts {
    use fge::{Num, Resources, Vec3}

    /// 登録簿。先頭が起動の既定。
    pub def all(): List[Resources.Start[Res.Res, World.World]] =
        { name = "title", doc = "表紙（起動の既定）", args = Map.empty(), build = (_, w, _) -> Ok(w) } ::
        { name = "play", doc = "広場の始めの場所（Doc の場所 start）に立つ所", args = Map.empty(), build = (res, w, _) -> Ok(World.begin(res, w)) } ::
        { name = "at", doc = "足元 x・y・z（m）に立ち、yaw（度・0 で +Z・90 で +X）を向いた所。y は立つ床の高さに合わせる",
          args = Map#{"x" => "0", "y" => "0", "z" => "0", "yaw" => "0"}, build = at } ::
        { name = "place", doc = "場所の表（mygame.places.json）の at=<名前> の所に立ち、yaw（度）を向いた所（flow の walk と同じ名前）",
          args = Map#{"at" => "", "yaw" => "0"}, build = place } :: Nil

    def at(res: Res.Res, w: World.World, args: Map[String, String]): Result[String, World.World] =
        forM (
            x <- numOf("x", args);
            y <- numOf("y", args);
            z <- numOf("z", args);
            yaw <- numOf("yaw", args)
        ) yield World.placeAt(res, Vec3.v3(x, y, z), yaw * Num.pi() / 180.0, w)

    def place(res: Res.Res, w: World.World, args: Map[String, String]): Result[String, World.World] =
        let name = Map.getWithDefault("at", "", args);
        forM (
            spot <- Map.get(name, PlacesDoc.placesOf(res#places)) |> Option.toOk("at の '${name}' は mygame.places.json に無い場所");
            yaw <- numOf("yaw", args)
        ) yield World.placeAt(res, spot#at, yaw * Num.pi() / 180.0, w)

    def numOf(name: String, args: Map[String, String]): Result[String, Float64] =
        let text = Map.getWithDefault(name, "0", args);
        Float64.fromString(text) |> Option.toOk("${name} は数（'${text}'）")
}
