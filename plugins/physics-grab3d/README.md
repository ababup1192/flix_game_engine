# physics-grab3d

剛体の一点をマウスやタッチで掴み、バネと減衰で動かします。重心から離れた点を引くと回転します。

## 導入

ゲームのルートで `bin/fge plugin add physics-grab3d --example` を実行します。

- 依存プラグイン　なし
- 使用スコープ　core, 3d
- [サンプル](example.flix) · [テスト](test/)

[例](example.flix)は箱をドラッグして引く 3Dの画面です。engine 0.152.0 以降（`Ui` が必要）で、`App.loadAndLaunch(() -> PhysicsGrab3dExample.app())` で開けます。

## API

1. 押した瞬間に、選択した剛体の ID と `PhysicsGrab3d.localPoint(point, body)` の戻り値を記録します。point はヒット位置の世界座標、body は `PhysicsWorld3d.bodyOf` で取得した状態です。重心を掴むならローカル座標は `Vec3.zero()` です。
2. 固定ステップごとに同じ ID の最新の状態を読み、`PhysicsGrab3d.pull(s, target, anchor, body)` を `PhysicsWorld3d.updateBodies` に渡すリストに追加します。target は世界座標、anchor は保存したローカル座標です。
3. 指を離すか剛体を削除したら入力状態をクリアします。解放後の運動はそのときの速度に従います。

設定 s は `{stiffness = 80.0, damping = 12.0, maxForce = 100.0}` のように指定します。単位は順に N/m、N·s/m、N です。負値は 0 として扱います。質量が小さいときや時間刻みが粗いときはバネを弱めてください。

目標自体が移動するときは `pullWithVelocity(s, target, velocity, anchor, body)` で世界座標系の目標速度（m/s）を指定できます。作用点の速度には角速度も含みます。

## 注意点

レイによる選択、ドラッグする平面や奥行き、ID の管理はゲーム側で決めます。固定体への力はエンジンが無視します。
