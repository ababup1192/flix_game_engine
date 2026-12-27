# Trade

商品1種類の売買を扱う Feature です。core のみで使えます。

```sh
bin/fge plugin add trade --example
```

`Plugin.Trade.Market` の `gold` はプレイヤーの所持金、`owned` は商品の所持数、`stock` は店の在庫です。単価と各フィールドは非負の Int32 です。

- `Plugin.Trade.buy(price, m)` は代金を払い、店の在庫から1個受け取ります。
- `Plugin.Trade.sell(price, m)` は1個を店に戻し、代金を受け取ります。

残高や個数が足りない場合、負の値が含まれる場合、結果が Int32 の範囲を超える場合は元の状態を返します。単価0の譲渡も扱えるため、成立の判定には所持数の変化を使います。

複数の商品を扱う場合は、取引ごとに最新の所持金と対象商品の個数を渡します。価格、品目、店員との会話、手番の進行はゲーム側で決めます。店の資金に上限はありません。

[例](example.flix)は店の画面です。engine 0.152.0 以降（`Ui` が必要）で、`App.loadAndLaunch(() -> TradeExample.app())` で開けます。`TradeExample.visitShop()` は所持金10で商品を6で買い、3で売って所持金7を返します。[単体テスト](test/TestPluginTrade.flix)
