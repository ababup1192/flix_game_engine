// PlacesDoc — school.places.json（名前を付けた場所）の宣言ドキュメント層。
// flow の walk・face の行き先と問い near が引く（E2e の walker）。座標は engine の向き（x は配置の表の −x）。
// fail-open — 読めない・壊れているときは場所の無い表へ落とす（walk の行は「場所が無い」で止まる）。
mod PlacesDoc {
    use fge::{DocJson, Flow, JsonCodec, Vec3}
    use Util.Json.Json

    pub enum Doc(Map[String, Flow.Place])

    pub def placesOf(d: Doc): Map[String, Flow.Place] = match d { case Doc.Doc(m) => m }

    pub def path(): String = "assets/school.places.json"

    pub def defaults(): Doc = Doc.Doc(Map.empty())

    def fromJson(text: String): Option[Doc] = DocJson.decodeObject(fromRoot, text)

    pub def load(p: String): Doc \ Fs.FileRead = DocJson.loadOr(fromJson, defaults(), p)

    def fromRoot(root: Map[String, Json]): Doc =
        Map.get("rows", root) |> Option.flatMap(JsonCodec.decodeList(rowOf)) |> Option.getWithDefault(Nil)
            |> List.toMap |> Doc.Doc

    /// 1 行（name・x・y・z・radius）→ (名前, 場所)。名前の無い行は読めない（表ごと既定へ落とす）。
    def rowOf(element: Json): Option[(String, Flow.Place)] =
        JsonCodec.expectObject(element) |> Option.flatMap(row ->
            Map.get("name", row) |> Option.flatMap(JsonCodec.expectString) |> Option.map(name ->
                (name, { at = Vec3.v3(JsonCodec.floatOr("x", 0.0, row), JsonCodec.floatOr("y", 0.0, row), JsonCodec.floatOr("z", 0.0, row)),
                         radius = JsonCodec.floatOr("radius", 0.5, row) })))
}
