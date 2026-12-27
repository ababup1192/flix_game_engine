/// ルールの名前と説明。動く説明の中身は CatalogClips に書く。
mod RuleCatalog {
    use fge::GameCatalog

    pub enum Kind with Eq, ToString {
        case Walk
        case Edge
    }

    instance GameCatalog.Entry[Kind] {
        pub def section(_: Kind): String = "ルール"
        pub def all(): List[Kind] = List#{Kind.Walk, Kind.Edge}
        pub def label(k: Kind): GameCatalog.Label = match k {
            case Kind.Walk => { name = "歩く", group = "移動" }
            case Kind.Edge => { name = "画面の端", group = "移動" }
        }
    }

    def keys(names: List[String]): List[GameCatalog.Fact] = List.map(GameCatalog.docFact("assets/player.keys.json"), names)

    pub def detail(k: Kind): GameCatalog.Detail =
        let said = text -> GameCatalog.detail(GameCatalog.clip(GameCatalog.idOf(k)), text);
        match k {
            case Kind.Walk => said("スターターの見本。押している間、その向きへ歩く。") |> GameCatalog.withFacts(GameCatalog.docFact("assets/mygame.game.json", "heroSpeed") :: keys("left" :: "right" :: "up" :: "down" :: Nil))
            case Kind.Edge => said("スターターの見本。画面の端で止まり、外へは出ない。")
        }
}
