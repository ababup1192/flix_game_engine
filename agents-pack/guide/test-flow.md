### テスト・flow・記録と再生・セーブ
summary: テスト・flow・記録と再生・セーブの互換
keywords: PropertyTest, Doc 色, DocField hex, traceFrame, e2e, flow, withStarts, withShots, SaveFormat, LogCapture, FIXED_DT, DocSpec, DocField, Doc, 動画, writeFlow, flowTake
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| テストで系に渡す 1 コマ（キー・dt・カーソル）を組む | `{ down = Set#{Key.Space}, justPressed = Set#{Key.Space}, dt = 0.016 \| App.emptyFrame() }`（全部の欄を書かない・差から作るなら `App.frameOf`） |
| どう遊んでも崩れない決まりを確かめる（性質テスト） | `PropertyTest.forAll` |
| テストで実機と同じ 1 コマを進める（時計・固定刻み・系・音） | `App.traceFrame`（`App.freshStepState()` から持ち回す）か列ごと `App.trace`（`App.Internal.*` は書かない・lint-forbid の app-internal） |
| e2e の手順を画面なしで流す | `e2e/<名前>.flow` + `App.withFlow`・`bin/fge flow check`・`bin/fge flow` |
| `run` で入れる部品の flow を単独で流す | 部品にも親と同じ設定の行（`fps`・`ready`）を書く（違えば `bin/fge flow check` が止める）・離した時に受ける押し方も `ready off` は要らない |
| セーブして読み直しても後の遊びが変わらないか | flow の表に `saveRoundTrip = Some({ save, load, unsaved })` + 落ち着いた所に `saveload` の 1 行 → `bin/fge flow`（ウィンドウを開いたまま読み直さない・engine の `docs/flow.md`「セーブの読み直しの門」） |
| 好きな場面から起動・記録を再生 | `App.withStarts`（`START=`・`startOrBug`）・`bin/fge flow` |
| 描き出しの場面を実機で開く | `App.withShots`（`Shots.names`）+ `bin/fge run SHOT=<場面>` |
| 記録の再生が起動時刻などで `expect world=` に止まる | `App.withWorldSummaryMask`（その欄だけ決まった値へ） |
| 実機の窓の絵が毎回同じかを頭の数コマで確かめる | `FLIX_GE_FIXED_DT=1/60` + `FLIX_GE_HIDDEN=1` + `FLIX_GE_FRAME_SHOT=<フォルダ>` + `START=<場面>` で `make run RUN_SECONDS=30` を 2 回し `frame-N.png` を比べる（撮るのは 64 枚まで・窓は閉じない） |
| セーブの形を変える・古いセーブを読む・控えを残す | `SaveFormat.make` + `withMigration` → `SaveFormat.load` / `save`（未来の版は上書きしない） |
| どの版のゲームが書いたセーブかを残す | `SaveFormat.withGameVersion("1.4.0")`・読むのは `SaveFormat.gameVersionOf(json)`・上げ忘れはテスト `testSaveGameVersionMatchesFlixToml`（project.json の `"version"` は使わない・形の版と別で読み方を分ける材料にしない） |
| Doc 色（color・カラー）の欄・Doc に色を置く・数の範囲と見出しを付ける | `DocField.hex("sky", get, set)`（Color・"#rrggbb"）・整数 `DocField.int`・範囲 `DocField.range(0.0, 1.0, 欄)`・見出し `DocField.label("空", 欄)`（`DocSpec.make` の 1 欄）|
| Doc（JSON）の欄を足す・新しい Doc を作る | `DocSpec.make` に `DocField.float` / `int` / `bool` / `hex` / `rgb` / `vec2` / `choice` を 1 欄 1 行・`DocSpec.loadOr`・テストは `DocSpec.checkFiles`（`JsonCodec.*Or` を並べない） |
| Doc の schema を作る | `DocSpec.writeSchemas` を project.json の tasks から（手で書かない） |
| 出した版のセーブが新しい版でも読めるか | `test/save-samples/*.json` + `SaveFormat.checkSamples(フォルダ, 読み関数, 形式)` が `Nil`（engine の `docs/save-compat.md`） |
| 知らせ（`Log.warnThen`）の経路と文面をテストで確かめる | `let (value, lines) = LogCapture.capture(() -> 式)`（System.setErr を自分で差し替えない） |
| flow の `mark in_<名前>` / `out_<名前>` の区間を動画にする | `VideoOut.writeFlow(settings, video, app, flowPath)`・Pass を使う画面は `VideoOut.flowTake` → `writeFramesWithPasses`（区間の切り出しを自前で書かない） |
