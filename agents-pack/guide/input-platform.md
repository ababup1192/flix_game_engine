### 入力・窓・機種
summary: 入力（パッド・スティック・右クリック）・窓（全画面・閉じる確認）・機種と起動
keywords: Platform, 払う, スワイプ, ドラッグ, つかむ, Pointer, 窓の大きさ, 1280x720, project.json, renderCommands, FLIX_GE_BACKEND, パッド, 全画面, LoadProgress, 起動, 引数, args, 環境変数, K=V
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| ゲームの起動スクリプト run.sh を書く | `#!/bin/sh` + `cd "$(dirname "$0")" || exit 1` + `exec bin/fge run "$@"`（`java -jar` や `flix` を直に呼ばない・引数は `NAME=値` で環境変数）|
| 起動の引数（`./run.sh 5000` のような引数・args・環境変数）をゲームで読む・起動の時に値を渡す | 渡す: `bin/fge run NAME=5000`（`K=V` は環境変数になる・`bin/fge debug`・`headless` も同じ）か `NAME=5000 make run`（`make run NAME=5000` も同じ。素の `5000` は渡せない）・読む: 入口の頭で `Flow.Cli.envOr("NAME", "既定")` か `import java.lang.System` の `System.getenv("NAME")`（無いと null なので `Object.isNull` を先に）→ 文字列を `Int32.fromString` などで数にして World の初期値へ |
| 閉じるボタンで「終了しますか？」・ゲームから終了 | `App.withCloseRequest` + `App.quitWhen` |
| ゲームの窓を 1280x720 で起動する（窓の大きさ・解像度・1280） | `project.json` の `designWidth`・`designHeight`（描く大きさ）と `windowWidth`・`windowHeight`（OS の窓）を 1280・720 に（`FLIX_GE_WINDOW_SIZE=1280x720` は試しに窓を替える旗） |
| ウィンドウ ⇄ 全画面を切り替える | `App.withFullscreen`（系で `setFullscreen` を呼ばない） |
| パッドの Start でメニュー・機種で案内の絵を替える | Start は `Key.Menu`（`Enter` ではない）・Select は `Key.Backspace`・機種は `frame#padKind`（engine の `docs/gamepad.md`） |
| パッドのスティックで 360 度に動かす・カメラを回す | `frame#leftStick` / `frame#rightStick`（長さ 0..1・上が +y・遊びは外した値）・記録は `lstick=` / `rstick=` |
| テストで入力・窓・描く op を偽物にする・handler を書く | 触る役の effect だけ張る: `Platform.Input`・`Platform.Window`・`Platform.FrameClock`・`Platform.Draw2d`・`Platform.Draw3d`・`Platform.GpuResources`・`Platform.Diagnostics`・`Platform.Annotation`（handler は effect ごとに 1 つ） |
| 自分で `renderCommands` を呼んで窓へ出す（bench） | `Platform.Draw2d.renderCommands` の後に `Platform.Window.presentFrame()`（1 コマに 1 回・`renderCommands` は swap しない）・`Platform.Window.pollEvents()` も 1 コマに 1 回 |
| つかむ・ドラッグ・払う（スワイプ・フリック）・長押し・タップ（マウスと 1 本指） | `Pointer.step(Pointer.defaults(), frame, w#ptr)` を毎コマ 1 回（`w#ptr` は `Pointer.empty()` で始める）→ `Down`・`Tap`・`LongPress`・`DragStart`・`Drag`・`DragEnd`（`swipe`）・`Cancel`。押した部品は `startKey`、落とした先は `overKey`（`App.withUi` の画面の `Ui.key`）。引く部品には `onPress` を付けず `Tap` で受ける（`onPress` の部品・`modal`・`Ui.blockPointer` の上のクリックは左右とも frame から抜かれる）。自前で押した点や速さを持たない |
| 右クリック・中ボタンを読む | `frame#mouseClickedButtons` / `frame#mouseButtons` を `Set.memberOf(GameEngine.MouseButton.Right, ..)` で（`mouseDown`・`mouseClicked` は左だけ・`isMouseButtonPressed` を系から呼ばない）・flow は `mouse=right` |
| PC の描き手を GL にする | `bin/fge run FLIX_GE_BACKEND=gl`・ブラウザは `?fge=webgl2` |
| 初めて出る字のヒッチ（「足した字」） | `make font-bake`（`glyphs: used` にしない） |
| 起動の読み込みが長い・カーソルが応答なしになる | `LoadProgress.mapWithProgress` / `parMapWithProgress`・絵は `LoadProgress.imageDecoder()`・glb は頭で作った `Model3d.loader()`・main は `App.loadAndLaunch`（engine の `docs/startup.md`「読み込みを区切る」） |
| 読み込みを区切ったコードのテスト | `HeadlessLoad.handle` か `LoadProgress.runNoop` |
| macOS で窓を開く main の頭 | `if (LwjglLayer.ensureMainThread()) () else …` |
