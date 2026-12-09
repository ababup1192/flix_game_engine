# 動画 M5 ①: 3D の後がけ（PostStack）を動画にも通す

## 1 いまの形と困りごと

- 3D 雛形の動画には、実機と静止画（`make render`）にある後がけが乗らない。後がけはトーンマップ（AgX）・露出・彩度・ブルーム・ビネット・FXAA。
  動画だけ色と明るさが変わって見える。
- 静止画の `ShotOut` は `App.buildFrame` の `#plan` を `Render.passSpecsOf` へ渡すので、後がけが乗る（ShotOut.flix:97）。
- 動画の入口 `VideoOut.tapeCode` は、既定の絵（`scene = None`）を `App.buildFrame(...)#items` で作る。
  このとき `#plan` を捨て、`writeFrames` を呼ぶ（Pass なしの道）。
  `#items` には後がけの面（`ps_` の Pass の出口）が入っている。そのため 3D で `None` にすると、Pass を描かないまま貼るだけになり、絵が壊れる。
- そのため 3D 雛形の `src/dev/render/FlowVideo.flix` は、`scene = Some(View.frame ++ View.hud)` を渡して後がけを避けている。
  冒頭の WhyNot に「VideoOut.writeTape は Pass の計画を受ける口を持たない」とある。
- Pass を受ける書き出しの口は、もう `VideoOut.writeFramesWithPasses` として pub である（GPU の道は `App.Internal.Paint.drawPassPlan`、SoftRaster の道は `HeadlessRender.buildPassImages`）。
  使っているのは bench/scene3d の HazeVideo と PsxVideo だけ。

## 2 やること（レビュー 1 の 70 点を受けて直した版）

1. **`tapeCode` の既定の絵で、計画も使う**（engine_full/src/full/VideoOut.flix）
   - 小さい案から入れる。`PassesOf` はそのまま残す。
   - `spec#scene == None` の時、`scene` には `App.buildFrame(...)#items ++ staticPausedItems` を、`passes` には `App.buildFrame(...)#plan` を渡す。
     静止画の ShotOut と同じ形で、static 層は後がけの外に重ねる。
   - 1 コマで buildFrame を 2〜3 回呼ぶことになる。まず測り、費用が見える時だけ 2 段目で `FrameOf`（計画と絵を一緒に返す非 pub の型）へ寄せる。
     2 段目をやる時は、`video#scene` を読む 4 か所（`softFrame`・`bakeAll`・`paintWebGpuFrame`・`paintOne`）を全部替える。
     替え終えたことは `bin/fge refactor usages --label scene --receiver Video` で確かめる。
   - 後がけの骨組み（skeleton）は持ち回さない。WhyNot を 1 行書く（SoftRaster は糸を並べるので、順に依存させない。答えは build と同じ）。
2. **テープの道と clip の道へ passes を通す**
   - 非 pub の `writeTapeWith(…, passes)` を足し、pub の `writeTape` はそれへ委ねる（passes は None）。pub の形は変えない。
   - `writeTapeFiles` は、passes があれば `writeFramesWithPasses` を呼ぶ。
   - `clipCode` も `writeFrames` から、passes つきの書き出しへ替える。
   - `spec#scene = Some(f)` の時は今のまま（Pass なし）。外のゲームが写した古い FlowVideo の挙動は変わらない。
3. **3D 雛形の FlowVideo を `scene = None` にする**（templates/game-starter-3d/src/dev/render/FlowVideo.flix）
   - 後がけの WhyNot 行を消し、`sceneOf` も消す。
   - FLOW_VIEW の WhyNot は残す。
4. **文書**
   - `TapeSpec#scene` の doc を「None なら静止画（make render）と同じ絵（後がけ込み）。Some は後がけを通さない」に直す。
   - docs/flow.md の動画の節に 1 行足す（後がけが乗る・古い FlowVideo は scene = None にすると乗る）。
   - api-digest を作り直す。

## 3 決めた点・影響

- **SoftRaster の道では後がけを外す**（人の決定。最初の案の「SoftRaster でも塗る」は取りやめ）: 動画の道で GPU を使わずに SoftRaster で塗る時
  （`--cpu`・GPU が使えない時の自動の切り替え・`FGE_VIDEO_PAINT=frames:` で一部だけ塗る時）は、passes を外し、絵も後がけを掛けない物
  （`App.Internal.Paint.sceneLayers` の world + hud + static 層。今の雛形 3D の動画と同じ絵）に替える。
  外す時は `[video] GPU で塗らないので後がけ（PostStack）を載せずに撮る` を 1 行出す。黙って外さない。
  items に `ps_` の面が残ったまま Pass だけ外すと絵が壊れるので、絵の組みごと替える。静止画（ShotOut）は触らない。
- **後がけのある 3D は、全部のコマの鍵が `-` になる**（`keyWithoutPainting` は Pass のあるコマに鍵を作らない）。
  そのため次の 2 つが効かなくなる。
  - WebGPU の道で、同じ鍵のコマを写して使い回す仕組み。
  - `go/internal/migrate` で、変わらないコマの塗りを飛ばす仕組み（`noKey`）。
  どちらも全部の画素を比べる道へ落ちるだけで、壊れはしない（遅くなるだけ）。今回はこれを許す。鍵を Pass の命令から畳む口（DrawHash.withPasses）は別の仕事にする。
- **2D**: 雛形 2D（game-starter）は withPassPlan・withPostStack を持たないので、絵も鍵も今と同じになる。
  外の 2D で withPassPlan だけを使うゲームは、Pass が描かれるようになり、鍵が `-` になる（正しい絵になる方向の変化）。

## 4 確かめ方

- `make test-engine_full` 相当と、`flix check`（雛形 2D・3D）。
- 比べるのは mp4 ではなく、失われないコマ（`make tape` の ffv1、または `--cpu` の連番 PNG）。
  比べるコマは、静止画と同じ world になるコマを選ぶ。例: tape.flow の `start shot:ramp` の直後の 1 コマを、`make render SHOT=ramp` と比べる。
  - `--cpu` で撮ると知らせの 1 行が出ること、絵が前（後がけなし）と同じで壊れていないことを確かめる（静止画との比べは取りやめ）。
  - GPU のコマと静止画は塗り手が違う（AgX が画素で一致しない）ので、色調で見る（平均の明るさ・彩度）。
  - 前（後がけなし）と後の同じコマを並べ、後がけが乗ったことを見る。
- 雛形 2D の動画が前と同じコマ数で撮れること。
- 時間を測る: 3D の tape.flow を GPU・`--cpu`・`FGE_VIDEO_PAINT=frames:` の 3 つで、前後に撮る。
- 静止画（reference）は触らないので、`reference-check` は変わらないはず。変わったら止める。

## 5 触らない物

- 倍速の音（M5 ③）・`--view`・`--from/--to`・expect の履歴。
- DrawHash.withPasses（Pass のあるコマの鍵）。
- bench/scene3d の HazeVideo と PsxVideo（pub の形を変えないので、そのまま通る）。
- retro3d・hd2d などのテンプレ。

## 6 レビュー 2（87 点）の残りの軽い点

- passes の型は、`writeTapeWith` と `clipCode` のどちらも `PassesOf[w]`（Option）にそろえる。
- 2 段目の FrameOf へ進む目安: buildFrame の 2 回目以降の費用が、塗りの時間の 1 割を超えた時。
- 比べるコマは、tape.json の mark `ramp` の番号から引く。
- `--cpu` のコマと静止画で差がほぼ 0 にならない時は、先に設定を見比べる。見る所は、FlowVideo（background を黒に上書き・scale=2）と SceneRender の設定、generated の引き方（`sizeInfoOf` と `generatedTextureInfo`）。違いがあれば、それを差の理由として書く。
