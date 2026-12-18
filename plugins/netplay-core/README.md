# netplay-core

対戦の入力をバイナリに変換し、サーバーで順序を確定します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add netplay-core --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

送信に `Plugin.NetplayCore.encodeUplink(encodeCmd, seq, cmd)`、受信に `Plugin.NetplayCore.decodeDownlink(decodeCmd, bytes)` を使います。

## 注意点

ゲーム固有のコマンド形式は送受信側でそろえます。通信サーバーも必要な場合は [netplay-server](../netplay-server/) を参照してください。
