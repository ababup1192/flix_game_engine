# third-person

三人称の移動、ジャンプ、カメラ追従、遮蔽物の表示を制御します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add third-person --example
```

- 依存プラグイン　なし
- 使用スコープ　core, 3d
- [サンプル](example.flix) · [テスト](test/)

## API

`ThirdPerson.stateAt(feet, yaw)` で初期化し、`ThirdPerson.step(world, settings, input, dt, state)` で更新します。

## 注意点

キャラクターと操作の割り当てはゲーム側で用意します。カメラだけを使う場合は `Plugin.FollowCamera.follow` を呼べます。
