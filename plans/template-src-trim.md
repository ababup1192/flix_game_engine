# templates/game-starter・game-starter-3d の src 直下をさらに整理する候補

読むだけの調べ。物差し = 「ゲームのコードとして変更が（頻繁に）起こるか」。DevHooks への移し（Game の 5 行）は済み扱いで除く。
行数は 2D / 3D の `wc -l` とファイルの目視。refactor は使わず、テンプレの .flix を Read・cat で丸読みした（1 ファイルが短いため）。

## 候補（推しの順）

### 1. Main.flix の開発の道具 3 行を DevHooks へ（Main の中身を空に近づける）
- 場所: Main.main の `withAnnotationContext`（F8 の注釈）・`withDebug(App.debugFromEnv())`・`onRenderRequest(SceneRender.allShots)`。2D・3D とも各 4〜6 行、同一。
- 案: dev へ移す。`src/dev/DevHooks.flix` に `withDevTools(app)` のような 1 本（注釈・debug・render 要求をまとめる）を置き、Main は `Game.app(...) |> 終了の確認 2 行 |> DevHooks.withDevTools` にする。
  Main の WhyNot（Game.app へ入れない = テスト・flow・ブラウザ版と共有するため）は DevHooks の側へ引っ越す。
- 頻度: ほぼ起こらない（道具の口は決まった形）。手間: 小。
- 壊れそうな所: lint rules の appFiles に `src/dev/DevHooks.flix` を足す（App の境目。E2e・SceneRender を呼ぶため）。pub-no-caller は Main から呼ぶので通る。
  README の「`App.withDebug`・`App.withAnnotationContext`・`App.onRenderRequest`（`src/Main.flix`）」の 1 行（2D 59 行・3D 56 行）を直す。
- 効果: Main が「終了の確認の 2 行だけ」になり、ゲームを直す人は開発の道具を読まずに済む。

### 2. Controls.docTable・loadDocs の「Doc 1 つ = 3 か所に同じ名前が出る」決まった書き方（engine 拡張・相談が要る）
- 場所: 2D・3D の Controls.loadDocs / docTable（各 15〜25 行）と Res の `with*`（2D 5 行・3D 5 行）と Res.Docs・Res.Res の欄の宣言。
  Doc を 1 つ足すたびに Doc 宣言・Docs・Res・build・with*・loadDocs・docTable の 7 か所を直す。変更は「Doc を足す時」だけ起こる中頻度。
- 案: engine 拡張。`DocTable` に「欄名・path・load・setter」を 1 行で書く口（例: `Resources.docRow(label, path, load, set)` が loadDocs 側と reload 側の両方を導出）。
  先に engine 側の相談が要る。テンプレ側だけでできる削減は無い（型が Doc ごとに違うため）。
- 手間: 大（engine の型設計）。壊れそうな所: Studio の docId・project.json editor.resources の id と対応、既存ゲームの移行メモ。
- 注意: 汎用性の判断は人。今回は「候補」止まり。

### 3. 2D Res の bakeAtlas・atlasName・atlases・withBaked（約 25 行）を engine へ（engine 拡張・相談が要る）
- 場所: game-starter/src/Res.flix の bakeAtlas（PxSpriteAtlas.bake + 画素ハッシュで鍵）・atlases・atlasName・withBaked。
- 案: engine の PxSpriteAtlas に「Doc と色の解き方から (Baked, key) を返す」口があれば寄せられる。ドット絵を使う 2D ゲームはどれも同じ書き方になる決まった物。
  Res には `atlas`・`atlasKey` の欄だけ残る。頻度: ほぼ起こらない。手間: 中。壊れそうな所: Game.app の withSpriteAtlases・View の drawQuad が atlasName（"px"）を名前で待ち合わせている。3D は影響なし。

### 4. Controls.update の終了の確認の分岐（Enter で終わる・Esc で戻る・Esc で askQuit）と、Main の withCloseRequest・quitWhen（engine 拡張）
- 場所: 2D・3D の Controls.update の先頭 8 行（3D は取り込み中の Esc の分岐が 1 行増える）・Main の 2 行・World の askQuit・answerQuit・isAskingQuit・isQuitting と Press.QuitYes/QuitNo。
- 案: engine に「終了の確認」の既製部品（状態 3 つ + 入力の写し + 窓の View）を足す案。2D・3D で同一なので汎用性はあるが、窓の見た目は画風でゲームごとに変わる。
  状態と入力だけ寄せる中間案もある。手間: 大。頻度: 決まった書き方なので低い。相談してから。
- 3D は本文が 2D とずれ始めている（取り込み中の Esc・captureMouse）ので、寄せるなら 2D 側の素の形からにする。

### 5. ZOrder.flix（2D 26 行・3D 24 行）
- 変更の頻度: 層（ポーズ・持ち物）を足す時だけ。中身は enum + zRange + layers() の決まった形。
- 案: dev へは移せない（View と Main の注釈が使う・ゲームの層なので src に残す方が筋）。現状維持を推す。engine に寄せる口も無い（層の名前はゲームごと）。
  下の「残す物」へ。

## 残すべき物（理由 1 行）
- Game.flix: App の組み立ての中心。ゲームが機能（音・HUD・後がけ）を足す入口（DevHooks 移し後は開発行が消えて、さらに読みやすい）。
- Controls.update・axisOf・inputOf・tapAt: 操作の中身そのもの。ゲームごとに変わる。
- World.flix・View.flix・Res の欄（Doc の束）: 遊びの規則と絵で、最も変更が起こる。
- ZOrder.flix: ゲームの層の宣言（上の 5）。
- 3D の Hero・Level・OrbitCamera・SceneView・Shapes: 場面の中身。ゲームが最も直す所で、engine の Camera3d・Scene3d の上に載せた書き方の見本でもある。
  Shapes の jitter は plans/noise-int-hash.md（別件）と重なる可能性があるが、dev へ移す物ではない。
- Controls.loadDocs の loadShader（2D）: 壊れた Doc の扱いの方針（見本の面に落とす）で、ゲームが決める。

## 移すと壊れる所の総覧
- templates/*/lint/rules.flix: appFiles（Main・Game・dev/E2e・dev/Starts のパス直書き）、isViewFile の `src/View`・`View.flix` の前方一致、isAppBoundary の `src/dev/render/`。
  新しく dev に置くファイルが App の境目の呼び先（E2e・SceneRender・Starts）を呼ぶなら appFiles への追加が要る。置かないと isRuleSide（World を読むなど）の規則に当たる。
- pub-no-caller の allowIn: Fn.SceneRender_all・SceneRender_one・DocSchemas_write・E2e_play・E2e_vocab・FlowVideo_play は名前で固定。移すと Flixlint.Names の名前が変わる。
- project.json: tasks の `DocSchemas.write`、`shots` の写し。Makefile の名前呼び（make render・flow・tape）。
- README（2D 35〜59 行・3D 34〜56 行）の「src/Main.flix の開発の道具」記述と番号つきのファイル一覧。agent-eval（2D にあり、パスを期待に持つ可能性。未確認）。
- templates の agents-pack / AGENTS.local.md に src のパス記述があれば要確認（未確認）。

## まとめ
- テンプレだけで今すぐできる削減は 1（Main → DevHooks）のみ。残りは engine の口を足す相談（2・3・4）で、効果は「Doc を足す時の 7 か所」が最大。
- src 直下はすでに「ゲームの遊びを書くファイル」だけになりつつあり、これ以上 dev へ移せる物はほぼ無い。
