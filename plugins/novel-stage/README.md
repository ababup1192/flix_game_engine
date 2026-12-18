# novel-stage

台詞、選択肢、立ち絵、背景、履歴をまとめて管理します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add novel-stage --example
```

- 依存プラグイン　[conversation](../conversation/)、[backlog](../backlog/)、[auto-skip](../auto-skip/)、[portraits](../portraits/)、[backdrop](../backdrop/)、[message-page](../message-page/)
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

`NovelStage.empty(cfg)` で初期化し、`NovelStage.driver(prog, cfg, fits)` で進行を制御します。`NovelStage.viewModel` の結果をゲーム側で描画します。

## 注意点

Worldには会話の状態を保存し、Driverは使用時に作成します。描画する内容がない場合も扱います。
