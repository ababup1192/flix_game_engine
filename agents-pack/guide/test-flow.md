### テスト・flow・記録と再生・セーブ
summary: テスト・flow・記録と再生・セーブの互換
keywords: PropertyTest, traceFrame, e2e, flow, withStarts, withShots, SaveFormat, LogCapture, FIXED_DT, DocSpec, DocField, Doc, 動画, writeFlow, flowTake
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| テストで系に渡す 1 コマ（押したキー・dt・カーソル）を組む | `{ down = Set#{Key.Space}, justPressed = Set#{Key.Space}, dt = 0.016 \| App.emptyFrame() }`（字で `App.Frame` の全部の欄を書かない。前のコマとの差から作るなら `App.frameOf`） |
| どう遊んでも崩れない決まりを確かめる（性質テスト） | `PropertyTest.forAll`（画面なしで `App.trace` と同じ道） |
| テストで実機と同じ 1 コマ（時計・固定刻み・押した瞬間の持ち越し・系・音）を進める | `App.traceFrame`（`App.freshStepState()` から持ち回す）か列ごと `App.trace`（`App.Internal.*` は App の中身で、ゲームの src と test に書くと lint-forbid の app-internal が止める） |
| e2e・動画の手順を書いて画面なしで流す（失敗は行番号つき） | `e2e/<名前>.flow` + `App.withFlow`・`bin/fge flow check`・`bin/fge flow` |
| `run` で入れる部品の flow を単独でも流す（親の `fps`・`ready` が抜けて別の速さ・待ち方になる） | 部品にも親と同じ設定の行を書く。食い違いは `bin/fge flow check` が「run で入れる親と設定が違う」で止める。離した時に受ける押し方（点のタップ）も `ready off` は要らない（返事は離したフレームの後に確かめる） |
| 途中でセーブして読み直しても後の遊びが変わらないか確かめる（書く時に値を落とす・自分で書いたキーを読めない、を欄の一覧なしで止める） | flow の表（`App.withFlow`）に `saveRoundTrip = Some({ save, load, unsaved })`（実機と同じ書く関数・「つづきから」と同じ読み方・load の 2 つ目は起動したての World）+ flow の落ち着いた所に `saveload` の 1 行 → `bin/fge flow` が読み直さない流れと問いの値・最後のセーブを比べる（ウィンドウを開いたまま読み直さない・engine の `docs/flow.md` の「セーブの読み直しの門」） |
| 好きな場面から起動・テスト・遊んだ通りに再生 | `App.withStarts`（`START=`・`startOrBug`）・記録は `bin/fge flow` で再生 |
| 描き出しの場面（`Shots.names`）の World から実機で開く | `App.withShots`（`<ゲーム>/src/Shots.flix`）+ `bin/fge run SHOT=<場面>` |
| 記録の再生が起動した時刻などの外の値で `expect world=` に止まる | `App.withWorldSummaryMask`（その欄だけ決まった値へ） |
| 実機の窓の絵が同じ起動で毎回同じかを、頭の数コマを撮って確かめる（2 コマ目以降も） | `FLIX_GE_FIXED_DT=1/60`（dt を固定）+ `FLIX_GE_HIDDEN=1` + `FLIX_GE_FRAME_SHOT=<フォルダ>` + `START=<場面>` で `make run RUN_SECONDS=30` を 2 回（撮る口は 64 枚で止まるだけで窓は閉じない）し、`frame-N.png` を比べる |
| セーブの形を変える・古い版のセーブを今の形で読む・上書き前に控えを残す | `SaveFormat.make` + `withMigration`（版 n → n+1）→ `SaveFormat.load` / `save`（未来の版は上書きしない・欄を足すだけなら既定値で読む） |
| どの版のゲームが書いたセーブかを残す（不具合の報告・未来の版を断る文面に「1.6.0 で書いた」） | `SaveFormat.withGameVersion("1.4.0")` → 包みに `gameVersion`・読むのは `SaveFormat.gameVersionOf(json)`・上げ忘れはゲームのテスト `testSaveGameVersionMatchesFlixToml`（flix.toml の version と `getGameVersion` を照らす。project.json の `"version"` はファイルの形の番号なので使わない）・形の番号 `make` の版とは別で読み方を分ける材料にしない（engine の `docs/save-compat.md`） |
| Doc（JSON）の欄を足す・新しい Doc を作る（読む・schema・既定値・範囲を 1 か所に） | `DocSpec.make` に `DocField.float` / `int` / `bool` / `hex` / `rgb` / `vec2` / `choice` を 1 欄 1 行・読むのは `DocSpec.loadOr`・テストは `DocSpec.checkFiles` に 1 行（`JsonCodec.*Or` を並べない・schema は手で書かず `DocSpec.writeSchemas` を project.json の tasks から） |
| 出した版のセーブが新しい版でも読めるかをテストで確かめる | `test/save-samples/*.json` + `SaveFormat.checkSamples(フォルダ, 読み関数, 形式)` が `Nil`（決まりの全文は engine の `docs/save-compat.md`） |
| 知らせ（`Log.warnThen` など）を出す経路をテストで通す・知らせの文面を確かめる | `let (value, lines) = LogCapture.capture(() -> 式)`（stderr に出るとテストの実行器が FAIL にする。テストで System.setErr を自分で差し替えない） |
| e2e の flow の `mark in_<名前>` / `out_<名前>` の区間を動画にする（区間の切り出し・間引き・印の組の確かめを自前で書かない） | `VideoOut.writeFlow(settings, video, app, flowPath)`（音を混ぜる・Pass を使う画面は `VideoOut.flowTake` で区間のフレームと間引いた World を受けて `writeFramesWithPasses`。手本 retro3d-horror-starter・rpg-starter の `<ゲーム>/src/render/VideoRender.flix`）。flow を `walk` で書けば、動画は歩けた証拠になる |
