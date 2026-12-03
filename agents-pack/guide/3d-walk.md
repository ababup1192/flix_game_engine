### 3D の一人称・当たり・Ray
summary: 3D の一人称・当たり・Ray
keywords: 一人称, 当たり, Ray3d, 視点, 照準, walk, 歩き試し, places, near
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 一人称でマウスで視点を回す（カーソルを窓にキャプチャする） | `App.withMouseCapture(w -> ..)` + `frame#mouseDelta`（design px）で yaw・pitch を回す。クリックでキャプチャ・Esc で放す（ドラッグの差で代わりにしない・engine の `docs/modules/input.md` の「一人称の視点」） |
| Blender で名前を付けた物（扉・調べる物・当たり判定の箱・印の点）を glb から名前で引く | `Model3d.findNode(name, model)` / `nodesWithPrefix("COL_", model)`（たくさん引くなら `nodesByName`・印の点（`MK_*`）は読み込みの時に `Model3d.nodeOrigins(名前の一覧, model)` を 1 回: 欠けは `Err(欠けた名前)` で起動で分かる。`Map.getWithDefault` の既定の位置で黙って続けない）→ `node#world`・`node#localBounds`・`Model3d.nodeOrigin`（位置や大きさで探さない・座標を手で写さない。engine の `docs/scene3d.md`） |
| 3D の部屋を一人称で歩く（壁で止まる・段差を上る・坂・落ちる・扉に押される） | 箱は `Model3d.nodesWithPrefix("COL_", m) \|> CollisionShape3d.boxesOfNodes`（glb の `COL_*` のノード）→ `CollisionWorld3d.build(2.0, boxes)` → 毎コマ `CharacterBody3d.moveAndSlide(world, 扉の板, settings, 速さ, dt, body)`（自前で押し出し・床探しを書かない・地面と歩ける範囲も箱で入れる。engine の `docs/scene3d.md`） |
| 一人称で歩く体の範囲を見る・描く（体の箱・床の箱が坂か） | `CharacterBody3d.aabbOf(settings, body)`（`Mesh3d.Bounds`。箱にするなら `CollisionShape3d.boxOfBounds(Mat4.identity(), ..)` → `debugMesh`）・床の箱が坂かは `CharacterBody3d.isTilted(box)`（半径と高さから手で箱を組まない） |
| 一人称で見ている物を調べる（照準の先の物の名前・E で調べる・E で扉） | `Camera3d.forwardRay(cam)` → `Ray3d.pickNearest(ray, 距離, 的)`（的は `Ray3d.boxTargetsOf(n -> 鍵, nodes)`。壁も「壁」の鍵で入れて遮る。距離と向きの内積で代わりにしない） |
| 3D の部屋を作った・小物を置き直した（見えない壁・見えるのに通れる柵・外へ抜ける戸を止めたい） | ゲームのテストに `Assert.assertEq(expected = Nil, Scene3dCheck.check(visible, collisionWorld, bodySettings, start))` を 1 本（python で当たりを調べる道具を書かない・engine の `docs/scene3d.md` の「置いた物と当たりの食い違いを調べる」） |
| 一人称の 3D で「ここからあそこへ歩けるか」を確かめる（家に入れる・段差で詰まらない） | flow の表に `walker = Some({ pose, places, forward, turn = Flow.Turn.Keys(左, 右) })` + 場所は `*.places.json` の Doc → `walk <場所>`・`face <場所>`・`expect near=<場所>`（詰まった・落ちたらその行で止まる。秒を逆算した `hold forward 4.2` の並びを書かない・手本 retro3d-horror-starter の `e2e/stairs.flow`・engine の `docs/flow.md` の「歩き試し」） |
