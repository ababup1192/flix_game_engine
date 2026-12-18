# auto-skip

台詞を自動で送り、既読部分をスキップします。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add auto-skip --example
```

- 依存プラグイン　[conversation](../conversation/)
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

毎フレーム `Conversation.tick` の後に `AutoSkip.tick` を呼びます。既読判定には [backlog](../backlog/) の `Backlog.lastWasRead(w)` も利用できます。

## 注意点

選択肢では止めます。手動送りやメニュー操作に移るときは `AutoSkip.stop` を呼びます。
