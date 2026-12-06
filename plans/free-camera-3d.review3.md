# free-camera-3d 第 4 版 レビュー（3 回目）

対象: `plans/free-camera-3d.md`（第 4 版）・`plans/free-camera-3d.notes.md`（段 0）。
照らしたソース（`bin/fge refactor show`）: `Camera3d.forward / right / up / levelRight / levelUp / centerRayDirection / screenPointToRay / viewMatrix / projectionMatrix / worldToScreen`・`Annotate.freeCameraStep`・`App.Internal.Halt.annotateStep / freeCameraApp / gameCameraOf`・`Scene3d.Scene3dCmd / ScreenInputs`・`PostStack.Internal.Passes.largestSceneIndex / sceneIn / depthItemOf`。

## 点数: 84 / 100

段 0 の事実はほぼ全部入っていて、骨（毎コマ木を組み直した後で差し替える・World/View に触れない・far を替えない）は正しい。
減点は「入った瞬間に跳ばない」を崩す所が 2 つ残っている事、寄り引きと pan の向き（符号）が 2D と逆になりうる書き方、
「カメラが等しい物を替える」が far 違い・スクラブで穴になる事、Halt の判断を純粋な関数へ出す切り方が決まっていない事。

## 段 0 の事実の入り方

| 事実 | 計画 | 判定 |
|---|---|---|
| 印が要らない（cameraEntry は引数で渡す） | §6.5 に入っている | 良い |
| far を替えない | §4 の 3 つ目に入っている | 良い。ただし §6.3 の「カメラを丸ごと `free` へ替える」と組み合わさると、スクラブで game の far が変わった時に depth の range と食い違う（必須 4） |
| Look を組むのは 2 か所 | §6.3 は「欄を足す」だけ | 任意: `plainLook`・`pausedLook` の 2 か所と、更新構文の 2 か所は直さない事を 1 行書く |
| Clipped を辿る先例 | §6.3 に「Clipped の中まで」 | 任意: `Passes.sceneIn`・`AutoPreload.scenesOfItem` の形（`case Scene3d / case Clipped(c) => … c#inner / case _`）で書くと 1 行 |
| `largestSceneIndex` と同じ規則 | §6.2 に規則（面積最大・同点は前）はある | 良い。出典を 1 行書く（PostStack が screenInputs を入れる場面と主役がそろう理由になる） |
| 段 0 の確かめ事項の残り | §6.1「段 0 で確かめる」・§9「置き場は段 0 で」・§11 の段 0 の一覧 | 任意: 済んだので結果へ書き替える（門は `make test-engine_world`、置き場は `engine_world/test/TestFreeCamera3d.flix`、許容差の補助は自前の `near`） |

## 数式の確かめ（Camera3d と照らした）

- forward: `(sin yaw·cos p, −sin p, cos yaw·cos p)`・pitch 正で下・yaw 0 で +z。計画・メモと一致。y が上（地面 y = 0 の交点の扱いも合う）。
- 往復: `cameraOf(s) = { eye = s#pivot − forward({ yaw = s#yaw, pitch = s#pitch | s#base }) × s#dist, yaw = s#yaw, pitch = s#pitch | s#base }` とすれば、
  `pivot = eye + forward × d`・`dist = d`・yaw/pitch を base から写した時に eye は浮動小数の誤差の内で戻る。
  `fovY・near・far・lensShift・roll` は `| s#base` で写るので、`viewMatrix`（right・up・forward と eye だけ）も `projectionMatrix`（lensShift・fovY・near・far）も同じになる。**lensShift と roll があっても跳ばない**。
  - pivot は forward の軸の上なので、lensShift がある時は画面の真ん中ではなく「軸が写る所」に留まって回る。これは正しい（真ん中のレイの当たりへ置くと入った瞬間は良くても、回すと pivot が画面の上を動く）。docs に 1 行あると良い（任意）。
- pan の量: 距離 dist の面の見える高さは `2·dist·tan(fovY/2)`、それが `size#y` px に写るので 1 px は `2·dist·tan(fovY/2) / size#y`。縦横とも同じ（画素は正方形）。lensShift は量を変えない。正しい。向きは必須 2。
- 寄り引き: 向きが逆になりうる（必須 1）。

## 必須（実装に入る前に計画を直す）

1. **dolly の符号を 2D とそろえる。** `Annotate.freeCameraStep` は `zoom × 1.25^scroll`（scroll 正 = 寄る）。計画 §4・§9 の「距離に `1.25^刻み` をかける」は scroll 正で**離れる**。`dist × 1.25^(−scroll)` と書き、テストの期待値もこの式にする。

2. **pan の向きと単位を書く。** 2D は「つかんだ絵が付いてくる向き = カメラは逆へ動く」（`center − drag/zoom`）。3D も同じにするなら
   `Δ = (−right × dx + up × dy) × 2·dist·tan(fovY/2) / size#y`（dy は画面の下が正・`right`・`up` は `Camera3d.right / up` = roll を掛けた画面の軸。`levelRight` ではない）。eye と pivot に同じ Δ を足す。
   §4 の「pan（画面の右・上へ）」と §9 の「right の向きへ同じ量」はこの符号に書き替える。`dx・dy` は design の px（`annotateStep` の cursor と同じ）で、`size#y` も design の px である事を前提に書く（下の任意 4）。
   orbit も向きと量を 1 行決める（例: OrbitControls と同じ `yaw −= 2π·dx / size#y`・`pitch += 2π·dy / size#y`、つかんだ物が付いてくる向き）。

3. **入った瞬間に clamp で跳ばない。** 今の書き方だと 2 か所で eye が動く。
   - dist: `pivot = eye + forward × d`・`dist = d` の後に `[near×2, far/2]` へ収めると eye が動く。壁際（d < 2·near）・地面の交点が遠い（d > far/2）・既定の `10 m × unitsPerMeter`（far=100・unitsPerMeter=16 なら 160 > 50）で起きる。
     **d を先に `[near×2, far/2]` へ収めてから pivot を置く**（eye は動かず、pivot が軸の上を寄るだけ）。テストを 1 本足す（当たりが far/2 より遠い時も入った直後の eye が base と等しい）。
   - pitch: 真上から見下ろす 3D（pitch = π/2）を入った時に ±89° へ収めると 1° 跳ぶ。**orbitOf は pitch を収めない（base の値のまま）。orbitStep だけが収め、範囲は `[min(−89°, base), max(89°, base)]` ではなく「動かした結果を ±89° へ、ただし動かさない時は元のまま」**。テストを 1 本（pitch = π/2 のカメラで入った直後の eye と forward が base と等しい）。
   - orbitOf は yaw・pitch を `pivot − eye` から atan2 で計算し直さず、base から写す（pitch が 90° 近くで不安定・yaw が 2π 回った値の時に欄の比べが外れる）。

4. **差し替えは「姿勢（eye・yaw・pitch・roll）が主役と等しい Scene3d」の「姿勢だけ」を替える。** 計画は「カメラ（record 全体）が等しい物を、カメラ全体ごと `free` へ」。
   - 2 つの Scene3d が別の far（空や遠景だけ far を大きくした場面を重ねる形）だと、等しくないので遠景が替わらず、回すと空と地面がずれる。
   - `free` は `base` の far・near・fovY・lensShift を持つので、スクラブでゲームの far（や fovY）が変わったコマでは、色の場面だけが base の far になり、depth の Pass（`depthItemOf` が `cmd#camera` を写し、range はそのコマのゲームの far から作る）と食い違う。§4 で避けたはずの AO・霧・DoF のずれが戻る。
   - 直し: `Look#camera3d` は `Option[{ eye, yaw, pitch }]`（または Camera3d のまま、使うのは姿勢だけ）。`swapSceneCamera` は主役と `eye・yaw・pitch・roll` が等しい Scene3d の camera を `{ eye = …, yaw = …, pitch = … | cmd#camera }` で替える。far・near・fovY・lensShift・roll は各場面の物のまま残るので「far を替えない」が式の形で守られる。
   - これで「主役を毎コマ決め直す」方式の残りの穴は塞がる: 次のコマは World から組み直した木（替える前の物）から決め直すので、前のコマで替えた事は残らない（`buildFrameReusing` が使い回すのは postSkeleton だけで、骨組みは camera を持たない。段 0 の 3）。
   - テスト: 「far だけ違う 2 つの場面がどちらも替わり、far はそれぞれのまま」「スクラブで主役の far が base と違っても、替えた後の far は主役の物」を足す。

5. **Halt.pausedStep の判断を純粋な関数へ出す切り方を決めて §6・§9 に書く。** 今の §6.1 の関数の並び（`orbitOf…gesture`）だと、入り切り・Flat/Orbit の分かれ・左ドラッグの割り当ては Halt の中に残りテストが無い。提案（全部 `App.Internal.FreeCamera3d` の pub、Halt は呼ぶだけにする）:
   | 関数 | 中身 | テスト |
   |---|---|---|
   | `toggle(current: Option[FreeCamera], cPressed: Bool, cameraEntry: Bool, enter: Unit -> FreeCamera): Option[FreeCamera]`（または enter の結果を値で受ける） | C で入り切り・cameraEntry なら入る | C で None ↔ Some・cameraEntry で Some・入っている時の cameraEntry は今のまま |
   | `enter(design, scenes: List[(Vec2, Scene3dCmd)], flat: { center, zoom }): FreeCamera` | mainScene → pivotOf → `Orbit`、無ければ `Flat(flat)` | 半分未満で Flat・半分以上で Orbit |
   | `gesture(input: { left, middle, right, alt, shift, space, drag, scroll }): Gesture`（Gesture = Orbit(Vec2) / Pan(Vec2) / Dolly(Float64) / None。2D は Orbit を Pan として読む） | §4 の表をそのまま | §9 の gesture 3 行 |
   | `step(fc: FreeCamera, g, input の cursorFromCenter, sceneSize): FreeCamera` | Flat → `Annotate.freeCameraStep`・Orbit → orbitStep/pan/dolly | 既存の 2D のテストと同じ値になる事 1 本 |
   | `flatOf(Option[FreeCamera]): Option[{center, zoom}]`・`poseOf(Option[FreeCamera]): Option[…]` | `freeCameraApp` と `pausedLook` へ渡す物 | Orbit の時 flatOf は None |
   | `scenesOf(plan: Render.PassPlan, items): List[(Vec2, Scene3dCmd)]`・`mainScene(design, scenes)` | 木を辿る所と選ぶ所を分ける | mainScene の 4 行を scenes の列で書ける（PassPlan を組まずに済む） |
   Halt 側に残るのは「Platform.Input を読んで record にする」「`Paint.sceneItems` を呼ぶ」だけにする。これで §9 の「再開で None」以外は純粋な関数のテストになる（再開は `Annotate.resetView` の既存の形でテストできる）。

## 任意

1. **入る時と毎コマで見る木が違う。** 入る時は `Paint.sceneItems`（world と hud の層だけ）、毎コマは `frame#items + frame#plan`。ゲーム自身の Pass の中にしか 3D が無いゲームは入る時に `Flat` になり、以後ずっと 3D は動かない（メモ §6 の「差し替え自体は効く」は Orbit の時だけ）。今回は docs の限界に 1 行で良い。直すなら `enter` に `Built` 由来の scenes を渡す（前のコマの `frame` を Halt へ返す）が、配線が増えるので今回はやらない方が良い。
2. **§9 のテスト「ゲーム自身の Pass の中の主役も替わる」は 1 の理由で「入る時は Flat になる」と食い違う。** 期待値を「swapSceneCamera に Orbit の姿勢を渡せば Pass の中も替わる」と書き分ける。
3. **走査の順番を決める。** `scenesOf` が items を先に見るか plan#passes を先に見るかで「同点は前」が変わる。postStack では world が plan 側にあるので、plan#passes → items の順が PostStack の `largestSceneIndex`（plan の中を見る）とそろう。depth のコピーは同じ姿勢なのでどちらでも替わるが、順番は 1 行書く。
4. **半分の閾値と pan の量の px は design の px を前提にしている。** Scene3d を小さい render target へ描いてから Sprite で引き伸ばすゲーム（`resolution` を使わず自前の Pass で縮める形）だと、`size` が design の半分未満になり Flat に落ちる・pan の量がずれる。段 1c で hd2d・fps3d_lab の主役の `size` が design と同じかを最初に見る（同じなら何もしない）。
5. **矩形確定の撮影の不一致。** 2D は自由カメラのまま撮れ、3D は `plainLook`（camera3d = None）でゲームのカメラのまま撮れる（メモ §6 の最後）。今回は「3D はゲームのカメラで撮る」を docs に 1 行（矩形はモードを出てからなので実害は小さい）。
6. **限界の一覧に足す**: 平面の映り込み・ミニマップなど、ゲームが主役のカメラから作った別のカメラの場面は姿勢が違うので替わらない（回すと映り込みが元の角度のまま）。
7. **Shift+F8 の直後の Shift。** Shift を押したまま左ドラッグを始めると orbit でなく pan になる。docs に 1 行で足りる（「Shift を離してから」）。
8. **テストの比べ方。** `FreeCamera` と record に `Eq`・`ToString` を前提にしない。`Assert.assertEq(expected = true, near(...))` か `isFlat(fc): Bool` を返すテスト用の小さな match で比べる（TestAnnotate の形）。往復のテストは yaw・pitch の欄でなく eye と `Camera3d.forward` を `near` で比べる。
9. **地面の交点**は `t > 0`（目より前）だけを取る。目が y < 0 にある時を「当たらない」に落とす事を 1 行。
10. **pub +2 は妥当。** `Annotate.State` は engine の外で組まれていない（段 0 の 3）ので、`freeCamera` の型替えで壊れるゲームは無い。`Annotate.OrbitState` は `FreeCamera` が使うので L の「使われない pub」に掛からない。テストから `App.Internal.*` を呼ぶのは `TestApp`→`Runner.decideBranch` の先例どおり。`Annotate` → `Camera3d`・`Vec3` の向きは `named3d` で既にある。層の上で新しい向きは増えない（`bin/fge layers check` は段 1a の門で確かめれば足りる）。

## やり過ぎ・足りない所

- やり過ぎ: 無し。段 3・4 を切り出した範囲は適切。`Camera3d` を公開しない案 B も良い。
- 足りない: 必須 1〜5。特に 3（入った瞬間の跳び）と 4（姿勢だけ替える）は、画素の差の確かめ（§9 の最後）で「入った直後・動かす前の 1 コマと入る前の 1 コマの差が 0」を足せば手でも拾える。この 1 行も §9 に足す。
