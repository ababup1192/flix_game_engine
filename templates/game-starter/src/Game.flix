// Game — App の組み立て。実機の起動（Main）・flow の入口（E2e）・テストが同じ物を使う。
// Doc は App を組む前に読み、その値から描く元（Res）を作る（壊れていても defaults で必ず起動する）。
// App の w は描く元と遊びの状態（World）の組（Resources.With）で、系・絵・問いは Resources の口で両方を受ける。
//
// App.game の 1 レコード: init = 出発点の組（Res と初期の World）・update = 毎フレームの更新（1 本の合成関数）・
// view = (Res, World) → 何をどこに描くか・reloads = Nil（保存即反映・F1・表示中の名乗りは App.withDocTable が配線する）。
// 音は Sound.flix（効果音は World の前後の差から App.withAudio・曲は App.withSustained）。足し方は art/sound.snd.star の頭。
// ウィンドウにしか効かない口（終了の確認・注釈）は Main が後ろから足す。
mod Game {
    use fge::{App, Resources}

    pub def app(loaded: Res.Res): App.App[Resources.With[Res.Res, World.World], {}] =
        App.game({
            init = Resources.of(loaded, World.initial()),
            update = Resources.system(Controls.update),
            view = Resources.view(View.frame),
            reloads = Nil
        })
            |> App.withDocTable(DocRow.toDocTable(Res.docRows()))
            |> App.withAudio(ws -> Sound.cueNames({ before = ws#before#world, after = ws#after#world }))
            |> App.withSustained(Resources.read((_, w) -> Sound.sustainOf(w)))
            // 開発の道具（START=・描き出し・flow・指紋）が名前で引く物。
            |> DevHooks.attach
            // WhyNot: Main で足さない — 描き出しの GPU の道（ShotOut.oneMain の GpuShot.renderShots）も Game.app で塗るので、
            // Main だけに繋ぐと描き出しで絵が黙って欠ける。テスト・flow では使われないだけで害は無い。
            |> App.withSpriteAtlases(Resources.read((res, _) -> Res.atlases(res)))
            |> App.withStaticLayer(Resources.read((res, _) -> View.staticKey(res#theme)),
                                   Resources.read((res, _) -> View.frameBorder(res#theme)))
}
