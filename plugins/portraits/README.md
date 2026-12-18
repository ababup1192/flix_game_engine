# portraits

立ち絵や小物の重ね順と話者へのフォーカスを管理します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add portraits --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

`Portraits.empty()` で初期化し、`Portraits.apply` で配置を変更します。`Portraits.view` の結果を重ね順に描画します。

## 注意点

地の文では `Portraits.withSpeaker` の話者に `None` を渡します。同じ名前の立ち絵を複数出す場合は表示位置も確認します。
