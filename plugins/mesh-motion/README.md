# mesh-motion

モーフの合成、まばたき、ボーンの揺れを制御します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add mesh-motion --example
```

- 依存プラグイン　なし
- 使用スコープ　core, 3d
- [サンプル](example.flix) · [テスト](test/)

## API

`Plugin.MorphMixer.transition` でプリセットを補間し、`Plugin.MorphMixer.blend` で合成します。`Plugin.Blink.pulse` でまばたきの重みを取得できます。

## 注意点

モデル側のモーフ名と設定を合わせます。ボーンの揺れには毎フレーム `Plugin.SpringBone.step` を呼びます。
