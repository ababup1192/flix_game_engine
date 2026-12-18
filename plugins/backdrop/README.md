# backdrop

前後の背景を重ねてフェードやワイプで切り替えます。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add backdrop --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

`Backdrop.empty()` で初期化し、`Backdrop.apply(now, cue, w#backdrop)` で切り替えます。`Backdrop.view` と `Backdrop.frameOf` から各画像の透明度を取得します。

## 注意点

履歴を復元する際は `Backdrop.settle` で演出を完了させ、途中の背景が残るのを防ぎます。
