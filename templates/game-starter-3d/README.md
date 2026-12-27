# My Game

flix_game_engine の 3D スターター。表紙（Start を選ぶと始まる）と、段差と坂のある小さな広場を、
主人公（flix くん）で歩ける三人称の骨組みです。主人公の後ろのカメラをマウスで回して見回します。
WASD で移動、Space でジャンプ。キーは `assets/player.keys.json` で変更できます。
移動は `World.walked` の `ThirdPerson.step`、カメラは `SceneView.cameraOf` の `FollowCamera.follow` で設定します。
主人公の GLB とポーズは `src/Hero.flix`、地形は `src/Level.flix` で別々に変更できます。
`make new-game` で生成された時点で check / test / render が全部通る状態です（このフォルダのままでも組めます）。

## 始め方

Flix コンパイラはエンジンリポの `bin/flix` ラッパ経由で呼ぶので、devbox shell の外でも動きます。
エンジンの場所が既定（生成時に埋め込み）と違うときは `ENGINE=/path/to/flix_game_engine` を付けてください。

| コマンド | 何をするか |
|---|---|
| `make run`    | ゲームを起動する（ウィンドウが開く。WASD で歩く・クリックでマウスを取り込んで見回す・Esc で放す／終了の確認） |
| `make debug`  | 保存即反映(watchFile)と F8 を有効にして起動 |
| `make check`  | 型検査だけ走らせる（一番速い確認） |
| `make test`   | テストを実行する |
| `make render-all`   | 比べる全場面を `build/shots/` へ描き出す（GPU が既定・`FGE_GPU=off` で CPU。人は見ない） |
| `make render SHOT=main` | その場面だけ `debug/main.png` へ描き出す（GPU が既定・CPU に固定は `FGE_GPU=off`） |
| `make reference-check`  | 描き出した絵をリファレンス画像とバイト比較する |
| `make flow FLOW=e2e/walk.flow` | 手順書（1 行 1 手）を画面なしで実機と同じ道に流す（場所の名前へ歩く） |
| `START="at x=4 y=0.6 z=-2 yaw=90" make run` | 始まりの登録簿（`src/dev/Starts.flix`）の場面から起動する |

## 1 フレームの流れ

入力 → `Controls.update`（キーとマウスを入力へ）→ `World.step`（純粋な状態遷移。歩きは engine の `CharacterBody3d.moveAndSlide`）→
`View.frame`（3D の場面）→ 後がけ（`LookDoc.postOf`）→ `MenuView.view`（表紙・操作の案内・確認の窓）。

## 読む順（全体像のつかみ方）

1. まず `make run` で遊ぶ（Enter で始まり、WASD で歩き、マウスで見回す）。
2. 宣言の一覧は 1 手で見られる:
   `bin/fge refactor outline src/Game.flix,src/World.flix,src/Res.flix,src/Level.flix,src/Hero.flix,src/Plugin/FollowCamera.flix,src/SceneView.flix,src/View.flix,src/Controls.flix,src/Sound.flix`
   配線（App の組み立て・入力→状態→描画の渡し方）の実例は `bin/fge refactor show Game.app,World.step,View.frame,Controls.update` の 1 手（全部で約 3k 字）。
   直す所の本文は `bin/fge refactor show <Mod.名前>`、呼び手や型も一緒に見るなら `bin/fge refactor context <Mod.名前>`。
   各ファイルの役目（**エントリ→状態→描画** の順）:
   1. `src/Game.flix` … App の組み立て。実機の起動（`src/Main.flix`）・flow・テストが同じ `Game.app` を使う。
   2. `src/World.flix` … 遊びの状態と、次の状態を作る規則（`step`。純粋）。画面は `Screen` の enum（`Title`・`Play`）。
   3. `src/Res.flix` … 描く元（Doc・広場 `Level`・主人公の部品 `Hero`・後がけ）。Doc を足すときは World でなくここに欄と `with*` を足す。
   4. `src/Level.flix` … 広場の形（多角形）と当たりの箱（坂は傾けた箱）。形のコードの道具は `src/Shapes.flix`。
   5. `src/Hero.flix` … 主人公を assets/flix_kun.glb（Blockbench のボクセルモデル。元は assets/flix_kun.bbmodel）の部品で組む。歩きの手足の振りと瞬きは部品の行列だけを毎コマ替えて出す。
   6. `src/Plugin/FollowCamera.flix` … 主人公の後ろを回るカメラ。間に当たりの箱があれば手前へ寄る。
   7. `src/SceneView.flix`・`src/View.flix` … 場面（空・太陽の影・霞）。画面の UI は `src/MenuView.flix`、その色と字は `src/MenuTheme.flix`。層の表は `src/ZOrder.flix`。
   8. `src/Controls.flix` … キーとマウスの入力・マウスの取り込み・Doc の読み込みと読み直し。
   9. `src/dev/Starts.flix`・`src/dev/E2e.flix` … 始まりの登録簿と、`e2e/*.flow` の語彙（役・問い・場所の名前）。
   10. `src/dev/render/SceneRender.flix` … 決定的な場面を PNG に描き出す（リファレンス画像用。描き方はエンジンの `ShotOut`。場面を足す手順は `src/dev/Shots.flix` から。API の型は engine の `docs/api-digest/engine_full.md`）。`src/dev/` は開発用（テスト・描き出し・schema の書き直し。`DevHooks` がこれらを `Game.app` へ繋ぐ）で、遊びを直す時は読まない（出荷はされる）。
3. 見た目・手触り・キーは `assets/` の Doc（保存即反映）をいじる:
   - `assets/*.look.json` … 太陽と影・空と霞・ポストプロセス。`psx` を true にすると PS1 風の粗さになる。
   - `assets/*.walk.json` … 歩く速さ・カメラの距離と角度・マウスの感度。
   - `assets/*.places.json` … 場所の名前と点（flow の `walk <名前>`・始まりの `place`）。
   - `assets/player.keys.json` … キー割り当て。`assets/*.game.json` … 表紙の題・ボタン・操作の案内・確認の文言。

それぞれに Studio 用の schema が並んでいて、`project.json` の `editor.resources` が宣言しています。欄を足す時は `src/doc/` の `*Doc.flix`（欄の宣言）を直し、`bin/fge task doc-schema` で schema を書き直します。

## 動く箱でメッシュを共有する

`Level.build` は起動時に `Scenery.build` を呼び、返ってきた関数を `SceneView.sceneOf` が毎フレーム実行します。
同じ形の物は、白い単位メッシュと材質を関数の外で 1 回だけ作ります。次の例は大きさと色が違う箱を 2 個、広場で回します。
`src/Scenery.flix` の mod 内に `use fge::{Color, Mat4, Mesh3d, Mesh3dShapes, Vec3}` を追加し、空の `build` を置き換えてください。

```flix
pub def build(): List[Scene3d.Scene3dCmd -> Scene3d.Scene3dCmd] =
    let white = Surface.neutral();
    let cube = Mesh3dShapes.box(Vec3.v3(1.0, 1.0, 1.0), white) |> Mesh3d.fromPolygons;
    let metal = Surface.make(white, Surface.Finish.Metal(0.4), 0.0);
    let layer = (scene: Scene3d.Scene3dCmd) -> {
        let rotation = Vec3.v3(0.0, scene#time, 0.0);
        let box = (center: Vec3.Vec3, size: Vec3.Vec3, tint: Color) ->
            Scene3d.meshInstance(cube, Mat4.trs(center, rotation, size))
                |> Scene3d.withMaterial(metal)
                |> Scene3d.withTint(tint);
        let orange = box(Vec3.v3(-2.6, 1.4, 0.0), Vec3.v3(0.6, 0.4, 0.6), Color.rgb(1.0, 0.5, 0.1));
        let blue = box(Vec3.v3(-2.6, 2.0, 0.0), Vec3.v3(0.4, 0.5, 0.4), Color.rgb(0.1, 0.6, 1.0));
        { instances = orange :: blue :: scene#instances | scene }
    };
    layer :: Nil
```

円柱なら `Mesh3dShapes.cylinder(1.0, 1.0, 1.0, 16, white)` で半径 1・高さ 1 の形を作り、倍率を `Vec3.v3(半径, 高さ, 半径)` にします。
分割数の違う形は別々に作ります。毎フレームのメッシュ生成は `bin/fge view-perf --all` で確認できます。

### 物理を固定ステップで動かす場合

剛体の姿勢は `View.frame` で読み、メッシュと材質は `Res` に持たせます。
例えば `App.withFixedStep` で 60 Hz に設定し、固定更新ごとに物理も必ず 1 回進める構成なら、
`View.frame` の `_ctx` を `ctx` に変え、`PhysicsWorld3d.interpolatedPoseOf(id, ctx#fixedAlpha, physics)` で前回と今回の姿勢の間を描けます。
物理が独自に時間を貯めて進む構成では、その端数に対応する `ctx#physicsAlpha` を使います。
`Some((position, rotation))` なら `Mat4.mul(Mat4.translate(position), Mat4.mul(Quat.toMat4(rotation), Mat4.scale(size)))` が箱の行列です。
`None` ならその剛体を描きません。補間した値は描画専用で、物理の状態には書き戻しません。

## 音

最初から効果音 2 つ（始める・終了の確認）が鳴ります。BGM は入っていません。ゲームに合わせて作ってください（手順は `bin/fge guide BGM`。作らないとコミットが止まります）。効果音の台本は `art/sound.snd.star`（足すのは 1 行）、WAV は `atelier/`、名前と鳴らす所は `src/Sound.flix`。

- `atelier/` の音は試しの置き場です。配る前に人が `assets/` へ写して採用し、`project.json` の `sounds` の path を替えます（`dist` は `assets` と `project.json` だけを入れます）。
- ブラウザ版へ出す時、自作の音なら `AUDIO=ok` を付けます（付けないと web の書き出しが止まります）。

## ゲームを作る人が消してよい物

- `e2e/walk.flow`・`e2e/title.flow` … 手順書の見本。`e2e/vocab.json` は `make flow-vocab` で作り直す。
- `World.Quit`・`MenuView.view` … 終了の確認の窓。外すと Esc と閉じるボタンは即終了になる。
- `App.withDebug`・`App.withAnnotationContext`（`src/dev/DevHooks.flix` の `attachWindow`）・`App.onRenderRequest`（`src/Main.flix`）… 開発の道具の口。

## 絵の開発ループ

- **画風は最初に決めて `AGENTS.local.md` に書く**。この骨組みの見た目（昼の低ポリ）は一例で、
  そのまま引き継ぐ物ではありません（好みの聞き取りは `/style-interview`、部品選びは engine の `docs/art-ref/visual-dict.md`）。
- 見る絵は直した場面だけ `make render SHOT=<場面>`（GPU・`debug/`）。
- `make render-all` で `build/shots/` に同じ場面の PNG を描き出し、`make reference-update` で更新、`make reference-check` で防護。

## AI エージェント向け指針の配布（sync-agents）

エンジン側で `make sync-agents GAME=/path/to/このゲーム` を実行すると、エンジン共通の
エージェント指針（agents-pack/AGENTS.core.md）とこのゲームの `AGENTS.local.md` を連結した
`AGENTS.md` が生成され、共通スキルが `.claude/skills/` にコピーされます。`AGENTS.md` は
生成物なので直接編集せず、ゲーム固有の原則は `AGENTS.local.md` に書いて再 sync してください。
