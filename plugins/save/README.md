# save

データのバージョンを管理しながらセーブとロードを行います。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add save --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

`Plugin.Save.make(SaveFormat.make("名前", 版), toJson, fromJson)` で変換方法を指定します。`Plugin.Save.load` で読み込み、`Plugin.Save.request` で保存を予約します。

## 注意点

書き込みには `Plugin.Save.output` の登録が必要です。新しいバージョンで作ったデータは古いバージョンから上書きできません。
