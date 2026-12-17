# 三人称の移動と追従カメラ

`game-starter-3d` には導入済み。最初から WASD で移動し、Space でジャンプできる。
速度や体格は `assets/*.walk.json`、操作は `assets/player.keys.json` で変更する。
既存のゲームには `bin/fge plugin add third-person --example` で追加する。

## 移動を組み込む

`use Plugin.ThirdPerson` を宣言する。開始時に `ThirdPerson.stateAt(feet, yaw)` を保存し、
更新ごとに次の値で置き換える。yaw は視点の絶対角（ラジアン）。前後左右は -1〜1 の軸で、斜め移動も最高速度を超えない。
jump は押した瞬間だけ true にする。

```flix
let input = { forward = forward, strafe = strafe, yaw = yaw, jump = pressed };
ThirdPerson.step(world, ThirdPerson.settings(), input, dt, state)
```

world は `CollisionWorld3d.build` で作った静的な当たり判定。動く箱がある場合は
`ThirdPerson.stepWith(world, boxes, settings, input, dt, state)` に毎フレーム渡す。
出現位置は足元。空中配置もできる。接地は最初の物理更新で確定する。

## 操作感を変える

- 散策ゲームなら `{ speed = 2.0, jumpSpeed = 0.0 | ThirdPerson.settings() }` で歩行に絞れる。
- アクションゲームなら `{ jumpSpeed = 5.0, windup = 0.08 | ThirdPerson.settings() }` で踏み切りを調整できる。
- 段差の上限、重力、坂の角度は設定の body に渡す `CharacterBody3d.Settings` で決める。

モデルは `state#body#feet` に置き、`state#heading` の向きに回す。
`state#groundDistance` を歩幅で割ると足運びの周期になる。ジャンプ中は `state#jumping`、
落下も含む滞空時間は `state#flight`、着地後の残り秒数は `state#landing` で読める。
ボーン名やアニメーションクリップは描画側で選ぶ。

## カメラだけを使う

`use Plugin.FollowCamera` を宣言し、任意の注視点を渡す。例えば車の中心や、主人公と仲間の中点を追える。

```flix
FollowCamera.follow(boxes, target, yaw, pitch, 4.0, 0.9)
```

距離は m、角度と縦画角はラジアン。pitch は正で見下ろす。
障害物があると距離を縮め、上へ回れば距離を確保できる場合は角度も変える。
角度を固定したい場合は `{ maxPitch = pitch | FollowCamera.settings() }` を
`followWith` の先頭に渡す。衝突は球を最大 0.15 m 間隔で調べる近似判定。

## 遮蔽物を自動で処理する

3D スターターは Level で配置した物を `Plugin.Occlusion.auto` に渡す。
木や柱など、個別に薄くしたい物はメッシュを分ける。glTF なら物ごとに別のノードにする。
ひとまとめのメッシュから個々の木や岩を識別することはできない。

自動判定は m 単位の外接箱とマテリアル、スキンの有無を使う。半透明・スキン付き・すでにディザーを使う物は対象外。
幅または奥行きが12 m以上の物と、横幅か奥行きが4 m以上で高さ0.5 m未満の薄い床は地形として扱う。
それ以外で全辺が0.9 m未満の小物は完全に消えるまで、ほかの設置物は20%までディザーで薄くなる。
視線が外接箱に80 ms以上当たったときだけフェードを開始する。細い枝や穴のある形状では外接箱の余白でも反応する。

```flix
let objects = List.map(Occlusion.auto, items);
let next = Occlusion.step(objects, walls, target, yaw, pitch, distance, dt, previous);
let cam = Occlusion.camera(objects, walls, target, yaw, pitch, distance, fovY, next);
Occlusion.draw(objects, cam, target, hero, next)
```

- 初回は `Plugin.Occlusion.initial()`。物理更新で step の結果を保存し、描画では同じ状態を camera と draw に渡す。
  状態はリストの順番に対応するので、配置の追加・削除・並べ替え時には初期化する。動く物は同じ位置の要素を更新する。
- walls は地形用のコライダーだけにする。室内全体を囲むメッシュには壁ごとの箱を渡す。
  視点は最大9%だけ近づく。それ以上の遮蔽は近クリップ面を動かすので、同じ距離の周辺物も欠ける場合がある。
- 個別の指定は `Plugin.Occlusion.fade(item)`、不透明のまま主人公の輪郭を出す `Plugin.Occlusion.keepOpaque(item)`、
  無視する `Plugin.Occlusion.withMode(Plugin.Occlusion.Mode.Ignore, item)`。地形は `Plugin.Occlusion.Mode.Terrain`、小物は `Plugin.Occlusion.Mode.Hide`。
- hero は主人公のインスタンス一覧。遮蔽時には透視投影を使って法線に沿う輪郭の光を重ねる。
  Web では輪郭を使う場面も shaderScenes に含め、web/shader-variants.json を更新する。
