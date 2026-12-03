### 入力・窓・機種
summary: 入力（パッド・スティック・右クリック）・窓（全画面・閉じる確認）・機種と起動
keywords: Platform, renderCommands, FLIX_GE_BACKEND, パッド, 全画面, LoadProgress, 起動
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 閉じるボタンで「終了しますか？」・ゲームから終了 | `App.withCloseRequest` + `App.quitWhen` |
| 設定の画面でウィンドウ ⇄ 全画面をその場で切り替える | `App.withFullscreen`（World から宣言・系で `setFullscreen` を呼ばない） |
| パッドの Start でメニュー・ポーズを開く・パッドの機種（Steam か）で案内の絵を替える | Start は `Key.Menu`（`Enter` ではない）・Select は `Key.Backspace`・機種は `frame#padKind`（engine の `docs/gamepad.md`） |
| パッドのスティックで 360 度に動かす・右スティックでカメラを回す（キーの 8 方向でなく倒した向きと強さ） | `frame#leftStick` / `frame#rightStick`（長さ 0..1・右が +x・上が +y・遊びは外した値・つないでいなければ (0, 0)）を速さと向きに掛ける。上下左右のキーへの読み替えも残る・遊んだ記録は `lstick=` / `rstick=`（engine の `docs/modules/input.md`） |
| テストで入力・窓・描く op を偽物にする・機種の handler を自分で書く | 触る役の effect だけを張る: `Platform.Input`・`Platform.Window`・`Platform.FrameClock`・`Platform.Draw2d`・`Platform.Draw3d`・`Platform.GpuResources`・`Platform.Diagnostics`・`Platform.Annotation`（handler は effect ごとに 1 つずつ書く・`Input` は必ず `Platform.Input` と書く） |
| 自分で `renderCommands` を呼んで窓へ出す（bench・自前のループ） | `Platform.Draw2d.renderCommands` の後に `Platform.Window.presentFrame()`（1 フレームの終わりに 1 回・`renderCommands` は swap しない）。イベントの取り込みは 1 フレームに 1 回 `Platform.Window.pollEvents()`（`shouldClose` は問うだけ） |
| 右クリック・中ボタンを読む | `frame#mouseClickedButtons`（押した瞬間）・`frame#mouseButtons`（押している間）を `Set.memberOf(GameEngine.MouseButton.Right, ..)` で引く（`mouseDown`・`mouseClicked` は左だけ・`isMouseButtonPressed` を系から呼ばない）。flow では `mouse=right` |
| PC の描き手を選ぶ（既定は WebGPU。GL の絵と比べたい・WebGPU で絵が崩れたので GL で確かめたい） | 何も付けなければ WebGPU・`bin/fge run FLIX_GE_BACKEND=gl` で GL（WebGPU を使えない機械は `[backend] WebGPU を使えない` を 1 行言って GL で起動する）。ブラウザも既定は WebGPU で、頁の URL に `?fge=webgl2` で WebGL2（WebGPU を使えないブラウザは `[backend] WebGPU を使えない` を console に 1 行出して WebGL2 で起動する） |
| PC（デスクトップ）で起動の数秒内に、初めて出る字を足すヒッチ（hitch.md に「足した字」）が出る・`glyphs: used` にすると起動が遅い | `make font-bake`（`build/font-atlas/` へ生成し、起動がフォントと大きさの合う時だけ読む。生成した後に足した字は実行中に足す・新しければ何もしない。`glyphs` は auto のまま・dist は自動で詰める） |
| 起動の読み込みが数秒かかる・起動画面でカーソルが応答なしのくるくるになる | `LoadProgress.mapWithProgress` / `parMapWithProgress` で区切る・並列の仕事で絵を解くなら頭で `LoadProgress.imageDecoder()` を受けて渡す（`Texture3d.decodeUsing`・glb は頭で作った `Model3d.loader()` を渡す）・テストの入口は `HeadlessLoad.handle` か `LoadProgress.runNoop`・main は `App.loadAndLaunch`（engine の `docs/startup.md` の「読み込みを区切る」） |
| macOS で窓を開くゲームの main の頭（`-XstartOnFirstThread` で起動し直す） | `if (LwjglLayer.ensureMainThread()) () else …` |
