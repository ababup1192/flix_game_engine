/// 画面の部品の説明。
mod ScreenCatalog {
    use fge::GameCatalog
    use ScreenPart.Kind

    def words(key: String): GameCatalog.Fact = GameCatalog.docFact("assets/mygame.game.json", key)

    pub def detail(k: Kind): GameCatalog.Detail = match k {
        case Kind.Title      => GameCatalog.detail(GameCatalog.onScreen(), "スターターの見本。表紙の題と、始めるボタン。") |> GameCatalog.withFacts(words("title") :: words("startLabel") :: Nil)
        case Kind.Controls   => GameCatalog.detail(GameCatalog.onScreen(), "スターターの見本。遊んでいる間、画面の下に出る操作の案内。") |> GameCatalog.withFacts(words("moveLabel") :: words("jumpLabel") :: words("lookLabel") :: Nil)
        case Kind.QuitPrompt => GameCatalog.detail(GameCatalog.onScreen(), "ゲームを閉じる前の確認の窓。初めの選びは「戻る」。Esc でも、窓の外を押しても遊びへ戻る。") |> GameCatalog.withFacts(words("quitPrompt") :: Nil)
    }
}
