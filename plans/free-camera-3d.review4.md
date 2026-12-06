# free-camera-3d 段 1b の後のレビュー（4 回目・仕様漏れ）

対象: worktree-agent-a26c4c3720dbe068e の `git diff main...HEAD`（3de471b01・1e1fbd649）と `plans/free-camera-3d.md`（第 4 版）・`.notes.md`（段 0〜1b）・`.review3.md`。
引いたソース: `App.Internal.FreeCamera3d` 全体・`App.Internal.Halt.pausedStep / annotateStep`・`Annotate.step / resetView`・`App.Internal.Paint.buildPainted`・`Runner.decideBranch / localStep`・`PostStack.Internal.Passes.largestSceneIndex / depthItemOf / sceneInputsIn`・`Scene3d.ScreenInputsFields`。

## 点数: 87 / 100

review3 の必須 1〜5 は全部入っている（dolly の符号・pan の向きと量・入った瞬間に dist と pitch を収めない・姿勢だけ替える・判断を純粋な関数へ）。
freeCamera が None の時に絵と入力が変わる所は見つからなかった。減点は計画 §9 のテスト 2 行の漏れと、C を矩形のドラッグ中に押した時に注釈が書き出される振る舞いの変化。

## 1. 計画 9 節・review3 必須の漏れ

| 項目 | 判定 |
|---|---|
| review3 必須 1 dolly の符号 | 入った（FreeCamera3d.flix:70 `1.25^(−scroll)`・testDollyMultipliesDistanceByInverseStep） |
| 必須 2 pan の向き・量・orbit の向き | 入った（:69・testPanMovesEyeAgainstTheDragInScreenAxes）。yaw は `+=` だが、この Camera3d の向き（yaw 増 = 目が左へ回る）では手前の面がカーソルに付いてくる向きで、OrbitControls と同じ見え方。review3 の `−=` は別の約束の書き方だったので今の形で良い |
| 必須 3 入った瞬間に跳ばない | 入った（pivotOf が先に収める・orbitOf は pitch を収めない・真上のテストあり） |
| 必須 4 姿勢だけ替える | 入った（swapSceneCamera :139・far 違いとスクラブの far のテストあり） |
| 必須 5 判断を純粋な関数へ | 入った（toggle・enter・gesture・step・flatOf・poseOf・scenesOf・mainScene） |
| §9「再開で freeCamera が None」 | **漏れ**（下の必須 1） |
| §9「スクラブで base が変わらない」 | **漏れ**（下の必須 1） |
| §9「主役のカメラが base と違うコマでも差し替わる」 | testSwapKeepsTheMainFarWhenItDiffersFromTheEnteredBase で実質足りる（swap は base を見ない形なので構造で守られる） |
| §9 decideBranch | 3 本入った。remoteHold の Shift+F8 は既存 testDecideBranchRemoteHoldBlocksF8 と同じ式（toggled が偽）なので無くて良い |
| §9 画素の差 | 1c の手（入る前の 1 コマと入った直後・動かす前の 1 コマの差 0 を必ず数える） |

## 2. 振る舞い

- **None の時の画素の差 0**: 守られている。Halt は `toggle` が C も cameraEntry も無ければ current（None）をそのまま返し、`flatOf(None)` で `freeCameraApp` は前と同じ。Paint は `look#camera3d` が None なら `framed` をそのまま使う（Paint.flix:566）。annotateStep の None の枝は `Annotate.step` のまま。Runner は Shift を読むだけ。engine_web・templates・bench・tools に decideBranch・Halt.pausedStep・Look・freeCamera を使う所は無い。
- **2D の Flat の操作**: 中・Space＋左・ホイールは前のまま。左（修飾なし）・Alt＋左・右・Shift＋左が pan に増え、カメラモード中の矩形は描けなくなった。計画どおり（docs 段 2 に 1 行）。
- **再開とスクラブ**: 再開は `Annotate.resetView` が None（Annotate.flix:79）。スクラブは `scrubStep`・`jumpStep` が freeCamera を触らず、毎コマ mainScene を決め直すのでゲームのカメラが動いても替わる。正しい（テストだけ無い）。
- **止めている間の Shift+F8**: Resuming・cameraEntry 偽（テストあり）。remoteHold の時は toggled が偽なので cameraEntry も偽。正しい。
- **入る時の Paint.sceneItems**: `toggle` の `enter` の中だけで呼ぶ（Halt.flix:40-50）。毎コマは呼ばない。正しい。
- **swapSceneCamera の届く所**: plan の全 Pass（PostStack の scene パス・depth のコピー・ゲーム自身の Pass）と items、`Clipped` の中まで。`ScreenInputsFields` はカメラの行列を持たない（depth の名前と range だけ）ので、姿勢だけ替えても SSAO の入力とずれない。
- **主役が無いコマ**: swap は何もしない・enter は Flat。正しい。

## 必須（直す）

1. **§9 のテスト 2 行を足す**（engine_world/test/TestAnnotate.flix か TestFreeCamera3d.flix）。
   - `Annotate.resetView({ freeCamera = Some(Orbit(…)) | Annotate.initial() })#freeCamera` が None（`isOrbit`/`Option.isEmpty` で 1 アサート）。今 resetView のテストは 0 本（usages: test 0）。
   - `Annotate.scrubStep`（または `jumpStep`）を Orbit の状態で通しても `flatOf`/`poseOf` の値が同じ（`poseOf` の eye を `near` で比べる）。scrubStep・jumpStep は pub なので Halt を通さずに書ける。

## 任意

1. **C を矩形のドラッグ中に押すと、その矩形が確定して注釈が書き出される**（Halt.flix:131 付近 `Annotate.step({ leftDown = false, … })`）。前は camera モードでも `leftDown and not panActive` を渡していたので矩形は続いた。今は入ったコマで `releasedEdge` が立ち `acceptRect` → `saveAnnotation` がチケットを書く。直すなら入る時に `dragStart = None` にする（Halt で toggle が None → Some になったコマだけ）か、カメラモード中は `leftDown = state#prevLeftDown` を渡す。出る時も逆向きに、左を押したまま C で出ると次のコマで矩形が始まる（害は小さい）。
2. **`prevPanActive` に 2 つの意味**（Annotate.State の欄。Annotate.step では「虫眼鏡の pan 中」、Halt.annotateStep:136 では「カメラのドラッグ中」）。出入りのコマで混ざっても差分は 1 コマぶんの移動量だけで実害は無いが、読む人が迷う。annotateStep に WhyNot を 1 行（「欄を分けない — 出入りのコマでも prevMouse が毎コマ更新されるので跳ばない」）か、欄を `prevDragActive` へ分ける。
3. **annotateStep の判断（dragging・drag の量・矩形を止める）が Halt の非 pub に残りテストが無い**（Halt.flix:123-138）。`FreeCamera3d.dragOf({ left, middle, right, cursor, prevMouse, prevActive }): (Vec2, Bool)` のように出すと純粋なテストにできる。今は 1c の手で見る。
4. **Halt の重複**: `App.Internal.RecFields.lookOf(r)#view` の match と `getFontAtlas("default")`＋`Paint.sceneItems` の組が enterCamera（Halt.flix:40-50）と矩形確定（:77-96）の 2 か所。`let toItemsOpt = Option.map(viewFnOf, lookOf(r)#view)` を先頭で 1 回作り、`sceneItemsOf(toItems)` の小さな局所関数にまとめられる。
5. **コメント**: Halt.flix:38-39 の 2 行（「入る時はゲームのカメラのまま始める」「3D の主役は止めた World の絵から引く（view の無いゲームは…Flat）」）は How。前者は消し、後者は WhyNot の形（「毎コマの木（frame）から引かない — 入るコマではまだ組んでいない。止めた World の絵で足りる」）にする。FreeCamera3d.flix:1-3 の頭の「Halt と Paint はここを呼ぶだけで…」も How 寄り。
6. **名前**: `App.Internal.FreeCamera3d` は Flat（2D）の step・toggle・flatOf も持つので、`App.Internal.FreeCamera` の方が中身に合う。`Paint.Look#camera3d` は姿勢しか使わないので `freePose` などにすると swap の意図が欄名で読める（Internal なので pub の増減は無い）。
7. **小さな整理**: `scenesOfItem` の `case Render.Item.MultiMesh2d(_) => Nil`（FreeCamera3d.flix:97）は次の `case _ => Nil` と同じで要らない（Passes.sceneIn から写した形）。Clipped を辿る同じ形が Passes.sceneIn・AutoPreload.scenesOfItem・FreeCamera3d.scenesOfItem の 3 つになった。`Render.onLeaf` を pub にして寄せるのは engine の拡張なので今回はやらず、記録だけ。
8. **scenesOf の順（Pass → items）の穴**: ゲーム自身の Pass に design と同じ大きさで別のカメラの Scene3d（画面いっぱいの render target・分割画面）が主役より前にあると、そちらが主役になり本当の場面が回らない。今の engine・テンプレートに当たる物は見当たらない（mirror・reflection の Pass は無い）。docs の限界に 1 行で足りる。
9. **docs 段 2 に足す限界**（notes の「残した事」に加えて）: 画面いっぱいの 3D の背景を持つ 2D のゲームは Orbit になり 2D の pan が効かない（気になる時は…の逃げ道は今は無い）・スクラブで場面が切り替わると前の場面の姿勢が新しい主役へ掛かる・Shift を押したまま左ドラッグを始めると pan（review3 任意 7）。

## 3. 1b の担当が計画から外した所の判断

| 外した所 | 判定 |
|---|---|
| `toggle` の enter を `\ ef` に | 妥当。enter が GPU（font atlas）と view を触るので値で受けると毎コマ組むことになる。遅延のための効果多相は Flix の普通の書き方 |
| MouseInput に欄を足さず annotateStep に keys を渡す | 妥当。`Annotate.MouseInput` は pub なので欄を足すと公開の形が変わる。Internal の引数で済ませる方が pub の増減 0 を守れる |
| prevPanActive を「いずれかのボタンのドラッグ中」に | 動きは正しい（ボタンを持ち替えても prevMouse からの差なので跳ばない）。意味が 2 つになる点は任意 2 |
| view が無いゲームは Flat | 妥当。debugView のゲームは 3D を描かないので主役が無い。計画の範囲外の新設を避けている |

## refactor の回数・grep

refactor で引いた回数: 約 16 回（outline 2・show 9・usages 4・search 4）。.flix に grep を使ったのは 1 回: engine_web・templates・bench・tools に decideBranch・Halt.pausedStep・freeCamera・plainLook・Paint.Look を使う所が無いか（engine_web は build/engine_full_web が無く索引に入らないため）。
