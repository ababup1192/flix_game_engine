### テスト・flow・記録と再生・セーブ
summary: テスト・flow・記録と再生・セーブの互換
keywords: drag, ドラッグ, 払う, ui:名前, セーブ, ロード, 続きから, 記録, save, PropertyTest, Doc 色, DocField hex, traceFrame, e2e, flow, withStarts, withShots, SaveFormat, LogCapture, FIXED_DT, DocSpec, DocField, Doc, doc new, Doc 足す, scaffold, 動画, video, flowTake, Flow.Cut
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| テストで系に渡す 1 コマ（キー・dt・カーソル）を組む | `{ down = Set#{Key.Space}, justPressed = Set#{Key.Space}, dt = 0.016 \| App.emptyFrame() }`（全部の欄を書かない・差から作るなら `App.frameOf`） |
| テストを速く流す・並べたせいで落ちたか確かめる | `bin/fge test` は 4 件ずつ同時に流す。同じファイルへ書くテストは名前を分ける。「1 件だけの流し直しで通った」と出た・終わらない時は `FGE_TEST_JOBS=1 bin/fge test` |
| どう遊んでも崩れない決まりを確かめる（性質テスト） | `PropertyTest.forAll` |
| テストで実機と同じ 1 コマを進める（時計・固定刻み・系・音） | `App.traceFrame`（`App.freshStepState()` から持ち回す）か列ごと `App.trace`（`App.Internal.*` は書かない・lint-forbid の app-internal） |
| `.flow` の動詞と書き方（`start tap hold release drag move wait until expect drive mark run saveload walk face`・設定 `fps ready`）を引く | `bin/fge flow --help`（各動詞 1 行・問いの書き方まで）。`bin/fge flow run <flow>` は語彙が古ければ自分で書き直し、書き間違いの FAIL だけで止まる |
| ドラッグ・払う操作を flow に書く（持ち物を捨てる・カードを出す） | `drag ui:slot3 to ui:trash`（`over`・`speed`・`mouse=right`）・`hold`/`move`/`release`。画面の外の名前の点は `App.withFlow` の `points` |
| e2e の手順を画面なしで流す | `e2e/<名前>.flow` + `App.withFlow`・`bin/fge flow check`・`bin/fge flow` |
| `run` で入れる部品の flow を単独で流す | 部品にも親と同じ設定の行（`fps`・`ready`）を書く（違えば `bin/fge flow check` が止める）・離した時に受ける押し方も `ready off` は要らない |
| セーブして読み直しても後の遊びが変わらないか | flow の表に `saveRoundTrip = Some({ save, load, unsaved })` + 落ち着いた所に `saveload` の 1 行 → `bin/fge flow`（ウィンドウを開いたまま読み直さない・`saveload` は表に `saveRoundTrip` がある時だけ書ける） |
| 好きな場面から起動・記録を再生 | `App.withStarts`（`START=`・`startOrBug`）・`bin/fge flow` |
| 描き出しの場面を実機で開く | `App.withShots`（`Shots.names`）+ `bin/fge run SHOT=<場面>` |
| 記録の再生が起動時刻などで `expect world=` に止まる | `App.withWorldSummaryMask`（その欄だけ決まった値へ） |
| 実機の窓の絵が毎回同じかを頭の数コマで確かめる | `FLIX_GE_FIXED_DT=1/60` + `FLIX_GE_HIDDEN=1` + `FLIX_GE_FRAME_SHOT=<フォルダ>` + `START=<場面>` で `make run RUN_SECONDS=30` を 2 回し `frame-N.png` を比べる（撮るのは 64 枚まで・窓は閉じない） |
| ゲームにセーブ・ロード・続きから・宿で記録を足す | `bin/fge plugin add save`（`Plugin.Save`。版つきの包み・古い版の控え・未来の版を上書きしない決め・書けない時の警告・`App.addOutput` への 1 行まで入る。値 ⇄ JSON の 2 関数と `SaveFormat.make("名前", 版)` だけ書く。`SaveFormat.save` は `Fs.FileRead` も要り `addOutput` から呼べないので、自前の Saves を書く前に Plugin を見る） |
| セーブの形を変える（版を上げる）・古いセーブを読む | `SaveFormat.make("名前", 版) \|> SaveFormat.withMigration(旧版, 書き換え)` を `Plugin.Save.make` へ渡す（控え・未来の版は Plugin が守る。決まりは engine の `docs/save-compat.md`） |
| どの版のゲームが書いたセーブかを残す | `SaveFormat.withGameVersion("1.4.0")`・読むのは `SaveFormat.gameVersionOf(json)`・上げ忘れはテスト `testSaveGameVersionMatchesFlixToml`（project.json の `"version"` は使わない・形の版と別で読み方を分ける材料にしない） |
| Doc 色（color・カラー）の欄・Doc に色を置く・数の範囲と見出しを付ける | `DocField.hex("sky", get, set)`（Color・"#rrggbb"）・整数 `DocField.int`・範囲 `DocField.range(0.0, 1.0, 欄)`・見出し `DocField.label("空", 欄)`（`DocSpec.make` の 1 欄）|
| Doc（JSON）の欄を足す・新しい Doc を作る | 新しい Doc は `bin/fge doc new <名前> 'key:型=既定'…` → `bin/fge task doc-schema`。欄は `DocSpec.make` に `DocField.float` / `int` / `bool` / `hex` / `rgb` / `vec2` / `choice` を 1 欄 1 行・`DocSpec.loadOr`・テストは `DocSpec.checkFiles`（`JsonCodec.*Or` を並べない） |
| Doc の schema を作る | `DocSpec.writeSchemas` を project.json の tasks から（手で書かない） |
| 出した版のセーブが新しい版でも読めるか | `test/save-samples/*.json` + `SaveFormat.checkSamples(フォルダ, 読み関数, 形式)` が `Nil`（engine の `docs/save-compat.md`） |
| 知らせ（`Log.warnThen`）の経路と文面をテストで確かめる | `let (value, lines) = LogCapture.capture(() -> 式)`（System.setErr を自分で差し替えない） |
| 動画（音付き mp4）を撮る。撮りたい状況を `start <名前> key=value` か `start shot:<場面>` で組み → `mark in_<名前>` ～ `out_<名前>` で囲む（表紙から `wait` で歩いて行かない） | `bin/fge video e2e/<名前>.flow`（→ `debug/video/<名前>.mp4`・始まりから先で待つ所だけ `until <問い> max <秒>`・`in_<名前>@4` は時間の流れを縮めて見せたい区間だけ・組が無ければ全体・`--cpu`・`--fps`・`--out`・`make video FLOW=…`。ffmpeg が要る。見本は雛形の `e2e/tape.flow`。自前の絵の道は `VideoOut.flowTake` → `writeFrames`（Pass は `writeFramesWithPasses`）で、区間の切り出しは `Flow.Cut`） |
