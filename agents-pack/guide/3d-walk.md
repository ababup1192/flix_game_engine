### 3D の一人称・当たり・Ray
summary: 3D の一人称・当たり・Ray
keywords: 一人称, 当たり, Ray3d, 視点, 照準, walk, 歩き試し, places, near, IK, Ik3d, 足, 手, 膝, 肘, Quat, SyncTrack, RootMotion, 走り, 前転, 足並み, 足が滑る, ルートモーション, root motion
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 手や足を決めた点へ届かせる（IK） | `Ik3d.solveTwoBone` → 骨の向きは `Quat.mul(Quat.rotationArc(今の骨の向き, 新しい骨の向き), 今の根からの向き)` → `Skin3d.withWorldRotations(parents, 番号 -> Some(向き) か None, 姿勢)` → `Pose3d.compute`（例は `Skin3d.withWorldRotations` の doc） |
| 歩きと走りを混ぜると足が滑る・左右がずれる | 足の着く時刻を `SyncTrack.make` → `SyncTrack.group`（読み込みで 1 回）→ 毎コマ `SyncTrack.advance(組, 重み, dt, 位相)` → `SyncTrack.timeSpanAt` の時刻で姿勢を引いて `Pose3d.blend`（秒や割合で時刻を合わせない・使い方は `SyncTrack` の doc） |
| 前転・踏み込みの動きの分だけ体を進める（ルートモーション） | `RootMotion.make` → `RootMotion.between(動き, t0, t1, loop)` → `RootMotion.worldOffset(向き, 移動)` を dt で割って `CharacterBody3d.moveAndSlide` へ（向きは `移動#yaw` を足す・決め打ちの速さで進めない） |
| 一人称でマウスで視点を回す（キャプチャ） | `App.withMouseCapture(w -> ..)` + `frame#mouseDelta`（ドラッグで代えない） |
| Blender で名前を付けた物（扉・当たりの箱）を glb から引く | `Model3d.findNode(name, model)` / `nodesWithPrefix("COL_", model)`・多いなら `nodesByName` → `node#world`・`node#localBounds`（位置や大きさで探さない・座標を手で写さない） |
| glb の印の点（`MK_*`）を引く | 読み込みで 1 回 `Model3d.nodeOrigins(名前の一覧, model)`（欠けは `Err`・`Map.getWithDefault` の既定で黙って続けない）・1 つは `Model3d.nodeOrigin` |
| 3D の部屋を一人称で歩く（壁で止まる・段差・坂・扉） | `Model3d.nodesWithPrefix("COL_", m) \|> CollisionShape3d.boxesOfNodes` → `CollisionWorld3d.build(2.0, boxes)` → 毎コマ `CharacterBody3d.moveAndSlide(world, 扉の板, settings, 速さ, dt, body)`（地面も箱で入れる・押し出し・床探しを自前で書かない・engine の `docs/scene3d.md`） |
| 一人称の体の範囲を見る・床の箱が坂か | `CharacterBody3d.aabbOf(settings, body)` → `CollisionShape3d.boxOfBounds(Mat4.identity(), ..)` → `debugMesh`・`CharacterBody3d.isTilted(box)`（手で箱を組まない） |
| 照準の先の物を調べる（E で扉） | `Camera3d.forwardRay(cam)` → `Ray3d.pickNearest(ray, 距離, 的)`・的は `Ray3d.boxTargetsOf(n -> 鍵, nodes)`（壁も入れて遮る・内積で代わりにしない） |
| 見えない壁・通れる柵・外へ抜ける戸を止める | テストに `Assert.assertEq(expected = Nil, Scene3dCheck.check(visible, collisionWorld, bodySettings, start))`（python で当たりを調べない） |
| 一人称で「ここからあそこへ歩けるか」を確かめる | flow の `walker = Some({ pose, places, forward, turn = Flow.Turn.Keys(左, 右) })` + `*.places.json` → `walk <場所>`・`face <場所>`・`expect near=<場所>`（`hold forward 4.2` の並びを書かない。`walk` は着くまで前を押して向きを合わせ、詰まる・落ちる・`max` 秒で止まる。`face` は向きだけ。`near=<場所>` は表の `walker` がある時の問い） |
