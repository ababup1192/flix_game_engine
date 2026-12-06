// Game — App の組み立て。実機の起動（Main）・flow の入口（E2e）・テストが同じ物を使う。
// Doc は App を組む前に読み、その値から描く元（Res）を作る（壊れていても defaults で必ず起動する）。
// App の w は描く元と遊びの状態（World）の組（Resources.With）で、系・絵・問いは Resources の口で両方を受ける。
//
// App.game の 1 レコード: init = 出発点の組（Res と初期の World）・update = 毎フレームの更新（1 本の合成関数）・
// view = (Res, World) → 何をどこに描くか・reloads = Nil（保存即反映・F1・表示中の名乗りは App.withDocTable が配線する）。
// 音は engine の docs/audio.md の「音の通り道」（App.withAudio + Emit.since）で足す。
// ウィンドウにしか効かない口（終了の確認・注釈）は Main が後ろから足す。
mod Game {
    use fge::{App, Resources}

    pub def app(docs: Res.Docs): App.App[Resources.With[Res.Res, World.World], {}] =
        App.game({
            init = Resources.of(Res.build(docs), World.initial()),
            update = Resources.system(Controls.update),
            view = Resources.view(View.frame),
            reloads = Nil
        })
            |> App.withDocTable(Controls.docTable())
            // 好きな場面から起動する・テストと flow が場面を名前で組む（START="at x=40 y=200" など）。
            |> App.withStarts(Starts.all() |> List.map(Resources.liftStart))
            // 描き出しの場面を実機でも開く（START=shot:main。描き出しと同じ World から始まる）。
            |> App.withShots(Resources.shotsOf(Shots.names(), Shots.worldOf))
            // e2e/<名前>.flow の語彙（役・問い）と、記録の再生が比べる指紋。
            |> App.withFlow(E2e.table())
            |> App.withFingerprint(Resources.read(E2e.fingerprint))
            // 1 行の要点（flow の失敗・リモートの /step が最後の World として見せる）。
            |> App.withStatusLine(Resources.read(E2e.fingerprint))
            // WhyNot: Main で足さない — 描き出しの GPU の道（SceneRender.oneJob の GpuShot.renderShots）も Game.app で塗るので、
            // Main だけに繋ぐと描き出しで絵が黙って欠ける。テスト・flow では使われないだけで害は無い。
            |> App.withSpriteAtlases(Resources.read((res, _) -> Res.atlases(res)))
            |> App.withStaticLayer(Resources.read((res, _) -> View.staticKey(res#theme)),
                                   Resources.read((res, _) -> View.frameBorder(res#theme)))
}
