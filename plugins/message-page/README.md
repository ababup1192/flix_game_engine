# message-page

会話を一行ずつ表示したり、ページ単位で積み重ねたりします。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add message-page --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

`MessagePage.empty()` で初期化し、`MessagePage.makeFits` でページに収まるか判定します。行が届いたら `MessagePage.show` を呼びます。

## 注意点

行数を計算するときは、本文とルビに描画時と同じ倍率を適用します。
