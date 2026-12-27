# save-slots

手動、オート、クイックセーブを複数のスロットで管理します。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add save-slots --example
```

- 依存プラグイン　[save](../save/)
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

[例](example.flix)はセーブとロードの画面です。engine 0.152.0 以降（`Ui` が必要）で、`App.loadAndLaunch(() -> SaveSlotsExample.app())` で開けます。

## API

起動時に `SaveSlots.loadAll` で読み込み、`SaveSlots.outputs` を登録します。`SaveSlots.save(slot, meta, w)` で保存し、`SaveSlots.view(w)` から一覧を作ります。

## 注意点

上書き確認の結果が `Confirm` の場合は、確認画面で `confirm` または `cancel` を選べるようにします。オートセーブのタイミングはゲーム側で決めます。
