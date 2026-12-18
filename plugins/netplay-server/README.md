# netplay-server

WebSocketでバイナリを送受信するゲームサーバーを起動します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add netplay-server --example
```

- 依存プラグイン　[netplay-core](../netplay-core/)
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

`Plugin.NetplayServer.serve(Plugin.NetplayServer.defaultConfig(), hooks)` で起動します。テストでは `start` と `portOf` を使い、終了時に `stop` を呼びます。

## 注意点

サーバー用のJVMで実行します。状態同期で同じ時点のスナップショットと差分が必要な場合は、同じ tick の状態を返します。
