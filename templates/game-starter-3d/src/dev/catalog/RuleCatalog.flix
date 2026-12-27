/// ルールの名前と説明。動く説明の中身は CatalogClips に書く。
mod RuleCatalog {
    use fge::GameCatalog

    pub enum Kind with Eq, ToString {
        case Walk
        case Jump
        case Camera
    }

    instance GameCatalog.Entry[Kind] {
        pub def section(_: Kind): String = "ルール"
        pub def all(): List[Kind] = List#{Kind.Walk, Kind.Jump, Kind.Camera}
        pub def label(k: Kind): GameCatalog.Label = match k {
            case Kind.Walk   => { name = "歩く", group = "移動" }
            case Kind.Jump   => { name = "跳ぶ", group = "移動" }
            case Kind.Camera => { name = "カメラ", group = "視点" }
        }
    }

    def keys(names: List[String]): List[GameCatalog.Fact] = List.map(GameCatalog.docFact("assets/player.keys.json"), names)

    def walk(names: List[String]): List[GameCatalog.Fact] = List.map(GameCatalog.docFact("assets/mygame.walk.json"), names)

    pub def detail(k: Kind): GameCatalog.Detail =
        let said = text -> GameCatalog.detail(GameCatalog.clip(GameCatalog.idOf(k)), text);
        match k {
            case Kind.Walk => said("スターターの見本。カメラの向きを前にして歩く。体は歩く向きへ回る。")
                |> GameCatalog.withFacts(walk("speed" :: "stride" :: "turnRate" :: "radius" :: "height" :: Nil) ::: keys("forward" :: "back" :: "left" :: "right" :: Nil))
            case Kind.Jump => said("スターターの見本。床に立っている時だけ跳べる。") |> GameCatalog.withFacts(keys("jump" :: Nil))
            case Kind.Camera => said("スターターの見本。主人公の後ろを回る。マウスかキーで向きを変える。")
                |> GameCatalog.withFacts(walk("distance" :: "targetHeight" :: "fovDeg" :: "yawStartDeg" :: "pitchStartDeg" :: "pitchMinDeg" :: "pitchMaxDeg" :: "turnDegPerSec" :: "mouseDegPerPx" :: Nil))
                |> GameCatalog.withFacts(keys("turnLeft" :: "turnRight" :: Nil))
        }
}
