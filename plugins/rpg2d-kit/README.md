# 2D RPG Kit

固定マップの街やランダムダンジョンで、現在の視界と探索済みの地形を分けます。core のみで動き、他のプラグインへの依存はありません。

```sh
bin/fge plugin add rpg2d-kit --example
```

ゲーム側でマップごとに `Plugin.Rpg2dKit.empty()` の結果を保持し、視界が変わった時に `Plugin.Rpg2dKit.observe(cells, memory)` の戻り値で更新します。cells はゲーム側で遮蔽を計算した座標の集合です。空集合を渡すと暗闇になります。

- `visible` は現在見える座標です。敵や移動する NPC はここにいる時だけ描きます。
- `seen` は現在までに見えた全座標です。視界の外では地形だけを暗く描けます。地形が変化する場合はゲーム側で最後に見たタイルも保存してください。

[固定マップの例](example.flix) の `Rpg2dKitExample.enterShop()` は通りから店に入り、入口を共有したまま通りを視界から外します。[単体テスト](test/TestPluginRpg2dKit.flix)
