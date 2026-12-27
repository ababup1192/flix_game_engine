/// 画面の部品の名前。人が指さす単位で分ける。描く所（View・StarterPreview）と、カタログ（src/dev/catalog）が使う。
mod ScreenPart {
    use fge::GameCatalog

    pub enum Kind with Eq, ToString {
        case Title
        case Hero
        case QuitPrompt
    }

    instance GameCatalog.Entry[Kind] {
        pub def section(_: Kind): String = "画面の部品"
        pub def all(): List[Kind] = List#{Kind.Title, Kind.Hero, Kind.QuitPrompt}
        pub def label(k: Kind): GameCatalog.Label = match k {
            case Kind.Title      => { name = "題と始めるボタン", group = "表紙" }
            case Kind.Hero       => { name = "主人公", group = "遊びの画面" }
            case Kind.QuitPrompt => { name = "終了の確認", group = "遊びの画面" }
        }
    }
}
