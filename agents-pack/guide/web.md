### ブラウザ版
summary: ブラウザ版の作り方（URL の場面・スマホの操作・縦画面・重さ）
keywords: export-web, スマホ, 十字キー, スティック, 縦画面, 長押し, fps
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 開発の道具（リモートデバッグ・flow の記録・ゲームの名簿・ヒッチの見張り・Doc の保存検知・F8 の注釈）を持たずに走らせる（ブラウザ版の入口など） | `App.launchWithDevTools(App.DevTools.none(), app)`（`App.debugFromEnv()` は呼ばず `withDebug` は値で・`App.launch` / `loadAndLaunch` はデスクトップの道具 `App.DevTools.desktop(env)` のまま）・`App.onRenderRequest` / `onShotRequest` は `Game.app` でなく `Main` で繋ぐ（lint `dev-request-outside-main`） |
| ゲームをブラウザ（PC の Chrome など）で遊べる形に書き出す | ゲームに `web/WebMain.flix`（rpg-starter の物が写経元）を置き `bin/fge export-web <ゲーム>`（出力 `build/web`・型検査だけは `--check`・engine の `docs/web-export.md` の「書き出す」） |
| ブラウザ版を URL から決まった場面・台本の行で開く（`?talk=Lair&line=46` のようなリンク・テープの「ここから遊ぶ」） | `web/WebMain.flix` で `App.launchWithDevTools(WebLayer.devTools(), app)`（クエリの最初の鍵が Start の名前。頁の旗は `?fge=fps` のように `fge` の 1 つの鍵に並べるので Start と順を気にせず一緒に付けられる（`?talk=Lair&fge=fps`）・engine の `docs/web-export.md` の「URL から決まった場面・台本の行で開く」） |
| スマホ（指の小さい画面）の時だけ字とボタンを大きくする・並べ方を替える | View は `ctx#display#sizeClass == Display.SizeClass.Small`・当たりは `frame#sizeClass`・大きさは Doc に出す（PC では頁を `?fge=small,touch`・engine の `docs/web-export.md` の「スマホの時だけ字とボタンを大きくする」） |
| ブラウザ版をスマホで遊べるようにする（十字キーとボタン・タップ・長押し・払う・向き） | project.json の `web`（`keysDoc`・`virtualPad`・`touchGestures`・`orientation`）。ゲームの側はキーとクリックのまま（指の読み替えは engine の `docs/web-export.md` の「スマホで遊べるようにする」） |
| ブラウザ版のスマホで、画面にスティックを出してキャラを 360 度歩かせる（倒した向きと強さ） | project.json の `web.virtualPad: { stick: true }`（値はパッドと同じ `frame#leftStick`・canvas の指から自前で作らない・engine の `docs/startup.md` の「ブラウザ版の画面のスティック」） |
| ブラウザ版のスマホの画面のスティックとボタンを、ゲームの HUD が描いた絵の大きさと位置にそろえる（絵はゲーム・当たりだけ） | `web.virtualPad.stick` を `{ size, anchor, offset: {x, y}, visible: false }` にし、`buttons[]` の 1 個ずつにも同じ欄（design px・offset は角から丸の中心まで・全部に書くか全部から消す・engine の `docs/startup.md` の「スティックとボタンの大きさと置き場所」）。頁の JS や CSS を書き足さない |
| ブラウザ版の指の長押しを、キーボードの Esc（戻るのキー）と取り違えずに読む（押した所のボタンの名前を出す・ほかの所は隠す） | キーの Doc に長押しだけの操作を足し `web.touchGestures.longPress` に（戻るのキーにしない・engine の `docs/web-export.md` の「長押しを Esc（戻るのキー）と取り違えない」） |
| スマホを縦に持った時に縦長の画面で起動する（縦の並べ方を足す） | project.json の `web.portraitDesign`・View は `ViewCtx#display#orientation`・当たりは `Display.orientationOf(frame#viewport)`（確かめ方は engine の `docs/web-export.md` の「縦の画面で起動する」） |
| ブラウザ版の重さを測る（fps・CPU の ms・WebGPU か WebGL2 か・スマホで） | 頁の URL に `?fge=fps`（左上に fps・CPU の ms・描き手。どのゲームの書き出しでも同じ）・`?fge=fps,webgl2` で比べる。GPU の時間はブラウザでは出ない・前と後は同じ場所で比べる・スマホは人に URL を開いてもらう（engine の `docs/web-export.md` の「ブラウザで重さを測る」） |
| Scene3d のゲームをブラウザで動かす（3D が映らない・マウスの視点・glb の絵） | `web/WebMain.flix` の入口を `with WebLayer.withProject3d(".")` にする（`withProject` は 3D を描かず、`export-web` と起動の時に 1 回言う。wasm は 3D のぶん太る）。`LoadProgress.imageDecoder`・`App.withMouseCapture` はそのまま効く。頁の `?fge=glcheck` は GL の誤りを console へ・`?fge=loadtime` は絵の解読の時間を `console.time` へ出す（Mip の時間はデスクトップの F3 と hitch の 3D の区間 `mip`） |
