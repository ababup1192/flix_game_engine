# backlog

会話と選択の履歴を保存し、以前の台詞に戻ります。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add backlog --example
```

- 依存プラグイン　[conversation](../conversation/)
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

[例](example.flix)は会話の履歴の画面です。engine 0.152.0 以降（`Ui` が必要）で、`App.loadAndLaunch(() -> BacklogExample.app())` で開けます。

履歴の送りはキーとパッドだけです。ホイールと指では送れません。

## API

`Backlog.empty(200)` で上限を200件に設定します。会話のフックに `Backlog.recordLine` と `Backlog.recordChoice` を登録し、`Backlog.view(w)` で古い順に表示します。

## 注意点

履歴から戻る操作を受け付ける前に、各行の `canReturn` を確認します。
