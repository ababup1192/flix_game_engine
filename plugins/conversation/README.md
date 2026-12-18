# conversation

Yarnの台詞、選択肢、コマンドの進行を管理します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add conversation --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

`Conversation.open` で開始し、毎フレーム `Conversation.tick` で文字を送ります。決定時に `Conversation.advance` を呼び、`Conversation.view(w)` の結果を描画します。

## 注意点

素材の読み込みを待っているときは、完了後に `Conversation.release(hooks, w)` を呼びます。
