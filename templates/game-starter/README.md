# My Game

flix_game_engine のスターター。表紙（Start を選ぶと始まる）と、主人公（ドット絵）を矢印キーで動かせるだけの、
「ここから自分のゲームを育てる」ための骨組みが入っています。
`make new-game` で生成された時点で check / test / render が全部通る状態です（このフォルダのままでも組めます）。

## 始め方

Flix コンパイラはエンジンリポの `bin/flix` ラッパ経由で呼ぶので、devbox shell の外でも動きます。
エンジンの場所が既定（生成時に埋め込み）と違うときは `ENGINE=/path/to/flix_game_engine` を付けてください。

| コマンド | 何をするか |
|---|---|
| `make run`    | ゲームを起動する（ウィンドウが開く） |
| `make debug`  | 保存即反映(watchFile)と F8 を有効にして起動 |
| `make check`  | 型検査だけ走らせる（一番速い確認） |
| `make test`   | テストを実行する |
| `bin/fge visual-check <role>` | main で操作できる入力を e2e/vocab.json から選ぶ。クリックは role の代わりに x,y、20 フレームの長押しは --hold。FFmpeg が必要。debug/visual-check/ の待機と操作の動画を確認し、visual-quality.json を変更と一緒にコミットする。 |
| `make render-all`   | 比べる全場面を `build/shots/` へ描き出す（GPU が既定・`FGE_GPU=off` で CPU。人は見ない） |
| `make render SHOT=main` | その場面だけ `debug/main.png` へ描き出す（GPU が既定・CPU に固定は `FGE_GPU=off`） |
| `make reference-check`  | 描き出した絵をリファレンス画像とバイト比較する |
| `make reference-update` | いまの `build/shots/` をリファレンス画像として更新する |
| `make flow FLOW=e2e/quit.flow` | 手順書（1 行 1 手）を画面なしで実機と同じ道に流す |
| `START="at x=40 y=200" make run` | 始まりの登録簿（`src/dev/Starts.flix`）の場面から起動する |

スクロールが要るなら engine の Camera を足す（このスターターは画面 1 枚で動く）。

## 1 フレームの流れ

入力 → `Controls.update`（キーを軸へ）→ `World.step`（純粋な状態遷移）→ `View.frame`（絵のリスト）→ `SortingLayer.compose`（層の重ね）。

## 読む順（全体像のつかみ方）

1. まず `make run` で遊ぶ（Enter で始まり、矢印キーで主人公が動く）。
2. 宣言の一覧は 1 手で見られる:
   `bin/fge refactor outline src/Game.flix,src/World.flix,src/Res.flix,src/View.flix,src/ZOrder.flix,src/Controls.flix,src/Sound.flix,src/Main.flix`
   配線（App の組み立て・入力→状態→描画の渡し方）の実例は `bin/fge refactor show Game.app,World.step,View.frame,Controls.update` の 1 手（全部で約 3k 字）。
   直す所の本文は `bin/fge refactor show <Mod.名前>`、呼び手や型も一緒に見るなら `bin/fge refactor context <Mod.名前>`。
   各ファイルの役目（**エントリ→状態→描画** の順）:
   1. `src/Game.flix` … App の組み立て。実機の起動（`src/Main.flix`）・flow・テストが同じ `Game.app` を使う。
   2. `src/World.flix` … 遊びの状態そのものと、次の状態を作る規則（`step`。純粋）。画面は `Screen` の enum（`Title`・`Play`）。
   3. `src/Res.flix` … 描く元（Doc と、Doc から作る仕上げ済みのドット絵・アトラス）。Doc を足すときは World でなくここに欄と `with*` を足す。
   4. `src/View.flix` … 場面と縁の枠を合成する。表紙と終了の確認は `src/MenuView.flix`、その色と字は `src/MenuTheme.flix`。起動見本の描画は `src/StarterPreview.flix` にまとめてある。
   5. `src/ZOrder.flix` … 画面全体の層の表。新しい層はここに case を足す。
   6. `src/Controls.flix` … キーの割り当てと Doc の読み込み・読み直し。Esc で終了の確認を出す（閉じるボタンは Main の `App.withCloseRequest`）。
   7. `src/dev/Starts.flix` … 始まりの登録簿。起動（`START=`）・flow の `start`・テストが名前で場面を組む。
   8. `src/dev/E2e.flix` … `e2e/*.flow` の語彙（役・問い）と指紋。手順書の書き方は engine の `engine_world/src/Flow.flix` 冒頭。
   9. `src/dev/render/SceneRender.flix` … 決定的な場面を PNG に描き出す（リファレンス画像用。描き方はエンジンの `ShotOut`。場面を足す手順は `src/dev/Shots.flix` から。API の型は engine の `docs/api-digest/engine_full.md`）。`src/dev/` は開発用（テスト・描き出し・schema の書き直し。`DevHooks` がこれらを `Game.app` へ繋ぐ）で、遊びを直す時は読まない（出荷はされる）。
3. 色・絵・キーは `assets/` の Doc（保存即反映）をいじる:
   - `assets/*.theme.json` … 見本の基本色。`src/doc/ThemeDoc.flix` が読む。
   - `assets/player.keys.json` … キー割り当て。`src/doc/KeysDoc.flix` が読む。
   - `assets/*.game.json` … 主人公の速さと、表紙・終了の確認の文言。`src/doc/GameDoc.flix` が読む。
   - `assets/*.sprite.json` … ドット絵（文字格子）。`legend` はテーマの色名と `"#rrggbb"` を混ぜられます。動き（idle・walk・sway）は `clips` で束ねます。
   - `assets/*.shader.json` … 背景の塗り（画素ごとの計算）。書き方は engine の `docs/shader-doc.md`。

それぞれに Studio 用の schema が並んでいて、`project.json` の `editor.resources` が宣言しています。欄を足す時は `src/doc/` の `*Doc.flix`（欄の宣言）を直し、`bin/fge task doc-schema` で schema を書き直します。

## 音

最初から効果音 2 つ（始める・終了の確認）が鳴ります。BGM は入っていません。ゲームに合わせて作ってください（手順は `bin/fge guide BGM`。作らないとコミットが止まります）。効果音の台本は `art/sound.snd.star`（足すのは 1 行）、WAV は `atelier/`、名前と鳴らす所は `src/Sound.flix`。

- `atelier/` の音は試しの置き場です。配る前に人が `assets/` へ写して採用し、`project.json` の `sounds` の path を替えます（`dist` は `assets` と `project.json` だけを入れます）。
- ブラウザ版へ出す時、自作の音なら `AUDIO=ok` を付けます（付けないと web の書き出しが止まります）。

## ゲームを作る人が消してよい物

どれもゲームの骨組みの外側に付いているので、要らなければ消せます。

- `e2e/walk.flow`・`e2e/title.flow`・`e2e/tape.flow` … 手順書の見本。`e2e/vocab.json` は `make flow-vocab` で作り直す。
- `World.Quit`・`MenuView.view` … 終了の確認の窓。外すと Esc と閉じるボタンは即終了になる。
- `App.withDebug`・`App.withAnnotationContext`（`src/dev/DevHooks.flix` の `attachWindow`）・`App.onRenderRequest`（`src/Main.flix`）… 開発の道具の口。

## 起動見本を自分の場面に替える

`src/View.flix` の `View.sceneParts` の中身を作品の部品の列に差し替え、`src/StarterPreview.flix` を削除します。
部品 1 つは `(NamedItems.named(ScreenPart.Kind.Hero), 描く物)` の組で、描く物は `ZStack.Tree[Layer, World.Press]` です。名前で呼ばない背景は `NamedItems.unnamed("海")` にします。
消えた部品は、`src/ScreenPart.flix` と `src/dev/catalog/ScreenCatalog.flix` からも消します。
描画とタップ判定はこの場面を共有します。`View.inputOf` が必要な状態だけを `SceneInput.In` にまとめます。移動範囲は `World.place` で決まり、絵の寸法や倍率を変えても変わりません。

## 絵の開発ループ

- **画風は最初に決めて `AGENTS.local.md` に書く**。この骨組みの見た目は一例で、
  作品の画風は自由です。`bin/fge guide 潮灯り` で作画例の目次を引けます。
- 見る絵は直した場面だけ `make render SHOT=<場面>`（GPU・`debug/`）、動きは動画かテープ。
- `make render-all` で `build/shots/` に同じ場面の PNG を描き出し、`make reference-update` で更新、`make reference-check` で防護。

## AI エージェント向け指針の配布（sync-agents）

エンジン側で `make sync-agents GAME=/path/to/このゲーム` を実行すると、エンジン共通の
エージェント指針（agents-pack/AGENTS.core.md）とこのゲームの `AGENTS.local.md` を連結した
`AGENTS.md` が生成され、共通スキルが `.claude/skills/` にコピーされます。`AGENTS.md` は
生成物なので直接編集せず、ゲーム固有の原則は `AGENTS.local.md` に書いて再 sync してください。
