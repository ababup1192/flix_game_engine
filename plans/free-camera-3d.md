# DEBUG のカメラモード（自由カメラ）を 2D・3D の両方で使えるようにする（第 4 版）

人の要望: 「2D・3D 含め、カメラモードに切り替えたら、ドラッグで移動、ピンチイン・ピンチアウトでズームアウトなどもできたらいい」。
第 3 版（レビュー 2 回目 79 点）からの直し（第 4 版）:
- 今回やるのは **段 0〜2（デスクトップの 2D・3D）だけ**（人の決め 2026-12-06）。ブラウザ・タッチと macOS のピンチは後の段で、今回は触らない。
- 段の番号を 11 節にそろえた（3 = macOS のピンチ・4 = ブラウザ・タッチ）。
- 回り込みの record の型は `Annotate` の側に置く（`Annotate.OrbitState`）。公開の `Annotate` が Internal の型を持たない向きにする。pub は **+2**（`Annotate.FreeCamera`・`Annotate.OrbitState`）。

引き継ぎメモ: `plans/free-camera-3d.notes.md`（各段の終わりに担当が書く）。

## 1. 目的

DEBUG で止めた画面（F8）の自由カメラを、2D だけでなく 3D の場面でも使えるようにし、2D と 3D の操作の感覚をそろえる。

- 2D: ドラッグでパン・ホイール（ピンチ）で寄り引き
- 3D: ドラッグで回り込み（orbit）・平行移動（pan）・ホイール（ピンチ）で寄り引き（dolly）

## 2. 今の形（調べた事実）

| 物 | 場所 | 内容 |
|---|---|---|
| C の受け口 | `App.Internal.Halt.pausedStep`（Halt.flix:19） | 止めた 1 コマの中で C を見て `Annotate.State#freeCamera`（`Option[{ center, zoom }]`）を入り切り。入る時は `gameCameraOf` でゲームのカメラから始める |
| カメラの差し替え（2D） | `App.Internal.Halt.freeCameraApp`（Halt.flix:134） | `App.withCamera`・`App.withZoom` で App を差し替え、`cameraBounds` を外す。World・View には触れない |
| 入力 → 差分 | `App.Internal.Halt.annotateStep`（Halt.flix:114）→ `Annotate.freeCameraStep` | パン = 中ボタン、または Space＋左。寄り引き = `frame#wheel`（1 刻み 1.25 倍）。矩形の注釈は左ドラッグで生きている |
| 入力の読み方 | pausedStep の `input` | カーソル・ボタンは `Platform.Input` の直読み。ホイールだけは loop が Frame へ入れた `frame#wheel` |
| 止める判断 | `App.Internal.Runner.decideBranch`（Runner.flix:212） | 入力は `{ f8Pressed, canDebug, remoteHold, wasPaused }`。F8 しか見ない |
| 3D の描く物 | `Render.Item.Scene3d(Scene3d.Scene3dCmd)` | `sc#camera : Camera3d`（eye・yaw・pitch・fovY・near・far・lensShift・roll）。`Render.Item.Clipped({ rect, inner })` の中にも入れる。App に 3D カメラの口は無い |
| 描く直前の木 | `App.Internal.Paint.buildPainted`（Paint.flix:557）の `frame`（`buildFrameReusing` の `FramePlan`: `items`・`plan`・`skeleton`） | `postStack` が無い時は world の層が `frame#items` に入る。`postStack` がある時は world の層が `frame#plan` の scene パスへ回り、`frame#items` には後がけの面と HUD だけが残る（hd2d・fps3d がこちら。`TestPostStack.testPostStackPutsTheViewIntoTheScenePass`） |
| 3D の当たり | `Camera3d.screenPointToRay`・`Camera3d.centerRayDirection`・`Ray3d.nearestInstance`（`instances` だけを見る。`Annotate.named3d` が使用） | レイ → 一番近い置いた物と距離（`RayHit#distance`） |
| 入力の口 | `Platform.Input#consumeScrollDelta(): Float64` | ホイールの y だけ |
| 記録 | 止めた間の入力は flow に書かない | カメラモードの入力は Frame に入らず、flow の変更は不要 |

## 3. 結論（要点）

1. **入る口**: 動いている間の `C` は使わない。**`Shift+F8` で「止めてそのままカメラモードへ入る」を足す**。F8 で止めてから C、も今のまま使える。
2. **差し替える場所**: `buildPainted` が `frame` を組んだ直後、描く木の全部（`frame#items` と `frame#plan#passes` の items。どちらも `Clipped` の中まで）から Scene3d を探し、主役と同じカメラの物だけ `camera` を差し替える。World・View には触れない。
3. **操作の手本**は three.js の OrbitControls に、Unity の Scene ビューの手（Alt＋左・中ドラッグ）を足した形。2D はそれに寄せる。
4. **ピンチ**: `Platform.Input` の eff は足さない。macOS は 2 本指スクロール（= ホイール）で dolly、Windows のピンチは Ctrl 付きホイール（= ホイール）でそのまま dolly。

## 4. 操作と入力の割り当て

| 操作 | 2D | 3D | 入力源 |
|---|---|---|---|
| 左ドラッグ | パン | 回り込み（orbit） | 左 |
| Alt＋左ドラッグ | パン | 回り込み | Alt を `isKeyPressed` で読む |
| 中・右ドラッグ・Shift＋左・Space＋左 | パン | pan（画面の右・上へ） | 中・右ボタン・修飾キー |
| 寄り引き | カーソル下を保って zoom | pivot へ寄る（dolly。距離に `1.25^刻み` をかける） | ホイール |
| 入る・出る | `Shift+F8`（動いている間から）・止めてから `C`。出るのは `C` | 同じ | |

- カメラモードの間は左ドラッグがカメラ。矩形の注釈はモードを出てから（docs に 1 行）。
- 回り込みの pitch は ±89° に収める。dist は `[near × 2, far の半分]`。
- 回り込みの間もゲームの `roll`・`lensShift`・`fovY`・`near`・`far` を保つ（段 0: depth 系 Pass の range と `screenInputs#depthRange` はゲームの far から作られ swap で替わらないので、far を替えると AO・霧・DoF がずれる）。dist の上限 `far/2` で遠くが切れるのを防ぐ。

## 5. 案（案 B を取る）

3D の計算は `Camera3d` の公開の関数にせず、`Annotate` と `App.Internal` に閉じる。需要が出たら Camera3d へ移す。

## 6. 設計

### 6.1 状態と型

Flix のテストは別の mod から呼ぶので、テストから呼ぶ物は pub にする。

- 3D の計算は `App.Internal.FreeCamera3d`（新しい 1 ファイル）に置き、pub にする（Internal の pub は公開の口に数えない）。関数: `orbitOf`・`orbitStep`・`cameraOf`・`pivotOf`・`mainScene`・`swapSceneCamera`・`gesture`。
- 回り込みの状態の型は **`Annotate.OrbitState = { pivot, yaw, pitch, dist, base }`**（`base` は入った時の主役の `Camera3d`）。`Annotate` の側に置くので、公開の `Annotate` は Internal に依存しない。
- **`Annotate.FreeCamera`** は pub enum: `Flat({ center, zoom })` と `Orbit(Annotate.OrbitState)`。
- `Annotate.State#freeCamera: Option[FreeCamera]`。段 0 で `Annotate.State` が engine の外で record として組まれていないかを確かめる。
- 再開（F8）で `freeCamera` を `None` へ戻す。スクラブ（← →・Home/End・P）の間は `base` を保つ。

### 6.2 主役の決め方

`FreeCamera3d.mainScene(design, items)`: 描く木の Scene3d のうち、面積が最大（同点は列の前）で、design の面積の半分以上（ちょうど半分は主役）の物の `Camera3d`。無ければ None。
- 入る時: 止めた World の絵から `mainScene` を引き、あれば `Orbit`、無ければ `Flat`。
- 毎コマ: 描く直前にも同じ関数で主役を決め直す。

### 6.3 差し替え

`FreeCamera3d.swapSceneCamera(free: Camera3d, design, plan: Render.PassPlan, items): { plan, items }`（純粋）。

- 毎コマ、木の中から `mainScene` で主役を決め直し、そのカメラと等しい Scene3d を全部 `free` へ替える（`base` との一致では選ばない。スクラブでゲームのカメラが動くと外れるため）。
- 辿る範囲: `frame#items` と `frame#plan#passes` の全部（`Clipped` の `inner` の中まで）。scene パスを名前で特別扱いしない。
- `Paint.Look` に欄 `camera3d: Option[Camera3d]`（free だけ）を足す。`plainLook` は None。
- 確かめる: `postSkeleton` が Scene3d のカメラを抱えていないか。抱えていればカメラモードの間は使い回さない。
- 限界（docs に 1 行）: View がカメラから決める物（区画 LOD・View 側のカリング・DoF の焦点）は止めた World の絵のまま。

### 6.4 pivot と入った瞬間の保証

- pivot は `forward` の軸の上: 画面の真ん中のレイが当たった所を `forward` へ射影した長さ `d` を奥行きとし、`pivot = eye + forward × d`、`dist = d`。
- 当たらない時は y = 0 の地面の交点（レイが下向きの時）を `forward` へ射影、それも無ければ `10 m × unitsPerMeter`。
- 当たりの対象: `instances` に加え、`staticGroup`・`multiMeshes` の物も `Scene3d.instancesOf` を通して列にする。上限の距離は `far`。重さは段 1c で測る。
- テスト（必須）: lensShift と roll が 0 でないカメラで、入った直後の `cameraOf(orbitOf(base, pivot))` が base と等しい（許容差つき）。

### 6.5 入る口（Shift+F8）

`decideBranch` の入力に `cameraPressed`（Shift が押されている）、戻り値に `cameraEntry: Bool` を足す。
- Running で Shift+F8: 止めて `cameraEntry = true`。段 0: `Runner.localStep` は decideBranch を受けた同じコマで `pausedStep` を呼ぶので、LoopState の印は要らない。`decided#cameraEntry` を `Runner.pausedStep` から `Halt.pausedStep` へ引数で渡す。
- 止めている間の Shift+F8: F8 と同じ（再開・`freeCamera` を None）。`cameraEntry` は偽。
- F8 単独・止めてからの C は今のまま。C は Running では見ない。
- docs に 1 行: Shift はゲームの走る（sprint）でも使われるので、気になる時は F8 で止めてから C。

## 7. 入力

`Platform.Input` の既存の読みだけ（`isMouseButtonPressed`・`isKeyPressed`（Shift・Alt・Space）・`frame#wheel`）。eff の口を足さない。止めた間の入力は flow に書かない。

## 8. pub の増減

| 名前 | 公開 |
|---|---|
| `Annotate.FreeCamera`（enum） | +1 |
| `Annotate.OrbitState`（record の type alias） | +1 |
| `App.Internal.FreeCamera3d` の関数 | 0（Internal） |
| `Paint.Look#camera3d`・`decideBranch` の `cameraPressed`・`cameraEntry` | 0（Internal） |
| `Platform.Input` | 0 |

## 9. テスト（純粋な関数・1 テスト 1 アサート・期待値は式から・許容差で比べる）

`engine_world/test/TestFreeCamera3d.flix`（新規。置き場は段 0 で確かめる）。

| テスト | 期待値 |
|---|---|
| orbit しても pivot までの距離が変わらない | 前の dist |
| orbit の pitch は ±89° に収まる | `89 × π / 180` |
| `orbitOf` → `cameraOf` の往復で eye が戻る | 元の eye |
| lensShift と roll が 0 でないカメラで、入った直後の `cameraOf` が base と等しい（必須） | base の値 |
| dolly は `1.25^刻み` を距離にかけ、`[near × 2, far/2]` に収まる | 式と上下限 |
| pan で eye と pivot が right の向きへ同じ量動く | `right × 2 × dist × tan(fovY/2) × px / sc#size#y` |
| pivotOf: 当たりが無く下向きなら y = 0 の交点 | 0.0 |
| pivotOf: 上向きなら 10 m×unitsPerMeter 先 | 10 × unitsPerMeter |
| pivotOf: groups・multiMeshes の中の物にも当たる | 置いた位置からの式 |
| gesture: 左（修飾なし）・Alt＋左は orbit（3D）・pan（2D） | 入力の px |
| gesture: Shift＋左・中・右・Space＋左は pan | 入力の px |
| gesture: ホイールは zoomSteps | 入力の値 |
| mainScene: 面積が最大・半分以上・ちょうど半分は主役・同点は列の前 | — |
| 主役が半分未満なら `Flat` | `Flat` |
| 主役のカメラが `base` と違うコマでも差し替わる | `free` |
| swapSceneCamera: 同じカメラの 2 つとも替わる・違うカメラは替わらない・HUD の Box は不変・`Clipped` の中も替わる | — |
| ゲーム自身の Pass の中の主役も替わる・PostStack の scene パスの中も替わる | `free` |
| decideBranch: Running で Shift+F8 → 止まり `cameraEntry` が真・Paused で Shift+F8 → Resuming で偽 | — |
| 再開で `freeCamera` が None・スクラブで `base` が変わらない | — |
| 既存 `testFreeCameraStepDragsInWorldUnitsAndClampsZoom` | 変えない |

画素: 止めた画面を出た後の 1 コマと入る前の 1 コマの画素の差の数を先に出す。差が出たら入れる前に止めて報告。

## 10. docs

- `docs/performance.md`（止めた画面のキーの節）: 3D の操作・`Shift+F8`・矩形の注釈はモードを出てから・中 = pan（Unity と同じ。Godot の中 = 回り込みとは違う）・View がカメラから決める物の限界・Shift と sprint。
- `docs/api-digest/engine_world.md`: 生成し直す。

## 11. 段

| 段 | 内容 | 門 |
|---|---|---|
| 0 | usages で前提を確かめる（下の一覧） | 読むだけ |
| 1a | `Annotate.FreeCamera`・`OrbitState`・`FreeCamera3d` の純粋な関数とテスト | `make test-engine_world`（名前は段 0 で確かめる）・`bin/fge layers check` |
| 1b | `swapSceneCamera`・`mainScene`・`Look#camera3d`・`cameraEntry`・`Halt` へつなぐ・`Shift+F8`・再開の None・左ドラッグの割り当て・テスト | 同上・`flix check` |
| 1c | 手で確かめる（hd2d・fps3d_lab・2D のゲーム）・画素の差の数・重さ | 手とスクリーンショット |
| 2 | docs の更新 | `make lint` |
| 3（今回やらない） | macOS のピンチ（FFM） | |
| 4（今回やらない） | ブラウザ・タッチ（止めた画面の新設を含む） | |

段 0 で確かめる事: `Look` を組む所の数・`State#freeCamera` の使われ所・`Annotate.State` を engine の外で組んでいないか・`postSkeleton` がカメラを抱えるか・`decideBranch` の呼び手とテスト・`Scene3d.instancesOf` の有無と形・許容差で比べるテストの補助・テストの置き場と make の門の名前・api-digest の生成の流儀。

## 13. やらない事

動いたままのカメラ操作・Running の `C`・World・View の変更・カメラの値の書き戻し・フライスルー・カメラの保存・ブラウザ版・`Camera3d` への公開の関数の追加・`Platform.Input` の eff の追加・View がカメラから決める物の再計算・3D の注釈の自由カメラへの追従。
