/// カタログの入口（bin/fge catalog build が流す）。部品・ルール・敵・道具を足したら、名前の enum と sections へ足す。書き方は bin/fge guide カタログ。
// WhyNot: Game・DevHooks・View から呼ばない。描き出しの物を引くので、ブラウザ版で組めなくなる。
mod CatalogBook {
    use fge::{CatalogOut, GameCatalog, HeadlessLoad, Resources}

    def overview(): GameCatalog.Overview = {
        pitch = "スターターの見本。広場を歩いて回る。",
        camera = GameCatalog.detail(GameCatalog.shot("main"), "スターターの見本。主人公の後ろを追う三人称。"),
        pacing = GameCatalog.detail(GameCatalog.clip(GameCatalog.idOf(RuleCatalog.Kind.Walk)), "スターターの見本。止まらずに進む。"),
        controls = GameCatalog.detail(GameCatalog.shot("title"), "スターターの見本。WASD で歩き、Space で跳び、マウスか QE で見回す。Esc で終了の確認。"),
        winCondition = GameCatalog.detail(GameCatalog.shot("ramp"), "スターターの見本。勝ちの条件はまだ無い。"),
        loseCondition = GameCatalog.detail(GameCatalog.shot("walk"), "スターターの見本。負けの条件はまだ無い。")
    }

    pub def write(): Unit \ IO =
        let res = run { HeadlessLoad.handle(Controls.loadDocs) } with Fs.FileRead.runWithIO;
        CatalogOut.write({
            title = GameDoc.rec(res#game)#title,
            overview = overview(),
            sections = List#{ GameCatalog.section(ScreenCatalog.detail), GameCatalog.section(RuleCatalog.detail) },
            screens = List#{
                { name = "表紙", howToOpen = "起動すると出る", shot = "title" },
                { name = "遊びの画面", howToOpen = "表紙で Enter を押すか、画面を押す", shot = "main" },
                { name = "終了の確認", howToOpen = "Esc か、ウィンドウの閉じるボタンで出る", shot = "quit" }
            },
            clips = List.map(Resources.liftClip(res), CatalogClips.all(res))
        }, (ctx, w) -> View.groups(ctx, View.inputOf(w#resources, w#world)), Game.app(res))
}
