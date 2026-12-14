// WhyNot: 座標を別の向きで書かない。engine の向き（足元の高さ込み・m）。
mod PlacesDoc {
    use fge::{DocJson, Flow, JsonCodec, Vec3}
    use Util.Json.Json

    pub enum Doc(Map[String, Flow.Place])

    pub def placesOf(d: Doc): Map[String, Flow.Place] = match d { case Doc.Doc(m) => m }

    pub def path(): String = "assets/mygame.places.json"

    pub def defaults(): Doc = Doc.Doc(Map.empty())

    def fromJson(text: String): Option[Doc] = DocJson.decodeObject(fromRoot, text)

    pub def load(p: String): Doc \ Fs.FileRead = DocJson.loadOr(fromJson, defaults(), p)

    def fromRoot(root: Map[String, Json]): Doc =
        Map.get("rows", root) |> Option.flatMap(JsonCodec.decodeList(rowOf)) |> Option.getWithDefault(Nil)
            |> List.toMap |> Doc.Doc

    def rowOf(element: Json): Option[(String, Flow.Place)] =
        JsonCodec.expectObject(element) |> Option.flatMap(row ->
            Map.get("name", row) |> Option.flatMap(JsonCodec.expectString) |> Option.map(name ->
                (name, { at = Vec3.v3(JsonCodec.floatOr("x", 0.0, row), Stage.height(JsonCodec.floatOr("y", 0.0, row)), JsonCodec.floatOr("z", 0.0, row)),
                         radius = JsonCodec.floatOr("radius", 0.5, row) })))
}
