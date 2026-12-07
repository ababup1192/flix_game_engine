### ブラウザ版
summary: ブラウザ版の作り方（URL の場面・スマホの操作・縦画面・重さ）
keywords: export-web, スマホ, 十字キー, スティック, 縦画面, 長押し, fps
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 開発の道具を持たずに走らせる（ブラウザ版の入口） | `App.launchWithDevTools(App.DevTools.none(), app)`（`App.debugFromEnv()` を呼ばない・`withDebug` は値で） |
| `App.onRenderRequest` / `onShotRequest` を繋ぐ | `Game.app` でなく `Main` で（lint `dev-request-outside-main`） |
| ゲームをブラウザ（PC の Chrome など）向けに書き出す | `web/WebMain.flix`（写経元は game-starter）を置き `bin/fge export-web <ゲーム>`（型検査だけ `--check`・engine の `docs/web-export.md`「書き出す」） |
| URL から決まった場面・台本の行で開く（`?talk=Lair&line=46`） | `web/WebMain.flix` で `App.launchWithDevTools(WebLayer.devTools(), app)`（頁の旗と並べる: `?talk=Lair&fge=fps`・engine の `docs/web-export.md`「URL から決まった場面・台本の行で開く」） |
| スマホの時だけ字とボタンを大きく・並べ方を替える | View は `ctx#display#sizeClass == Display.SizeClass.Small`・当たりは `frame#sizeClass`・大きさは Doc・PC で試すのは `?fge=small,touch` |
| スマホで遊べるようにする（十字キー・タップ・長押し・払う・向き） | project.json の `web`（`keysDoc`・`virtualPad`・`touchGestures`・`orientation`）・ゲームの側はキーとクリックのまま |
| スマホの画面にスティックを出して 360 度歩かせる | `web.virtualPad: { stick: true }`（値は `frame#leftStick`・canvas の指から自前で作らない・engine の `docs/startup.md`「ブラウザ版の画面のスティック」） |
| 画面のスティックとボタンを HUD の絵の大きさと位置にそろえる | `web.virtualPad.stick` を `{ size, anchor, offset: {x, y}, visible: false }`・`buttons[]` も同じ欄（頁の JS や CSS を書き足さない・engine の `docs/startup.md`「スティックとボタンの大きさと置き場所」） |
| 指の長押しを読む（Esc と取り違えない） | キーの Doc に長押しの操作を足し `web.touchGestures.longPress` に（戻るのキーにしない） |
| スマホを縦に持った時に縦長の画面で起動する | `web.portraitDesign`・View は `ViewCtx#display#orientation`・当たりは `Display.orientationOf(frame#viewport)`（確かめ方は engine の `docs/web-export.md`「縦の画面で起動する」） |
| ブラウザ版の重さを測る（fps・CPU の ms） | URL に `?fge=fps`・`?fge=fps,webgl2`（前後は同じ場所で） |
| Scene3d のゲームをブラウザで動かす（3D が映らない） | 入口を `with WebLayer.withProject3d(".")`（`withProject` は 3D を描かない）・GL の誤りは `?fge=glcheck`・絵の解読の時間は `?fge=loadtime` |
