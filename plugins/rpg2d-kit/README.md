# 2D RPG Kit

固定マップの街やランダムダンジョンで、現在の視界と探索済みの地形を分けます。core のみで動き、他のプラグインへの依存はありません。

```sh
bin/fge plugin add rpg2d-kit --example
```

ゲーム側でマップごとに `Plugin.Rpg2dKit.empty()` の結果を保持し、視界が変わった時に `Plugin.Rpg2dKit.observe(cells, memory)` の戻り値で更新します。cells はゲーム側で遮蔽を計算した座標の集合です。空集合を渡すと暗闇になります。

- `visible` は現在見える座標です。敵や移動する NPC はここにいる時だけ描きます。
- `seen` は現在までに見えた全座標です。視界の外では地形だけを暗く描けます。地形が変化する場合はゲーム側で最後に見たタイルも保存してください。

[固定マップの例](example.flix) の `Rpg2dKitExample.enterShop()` は通りから店に入り、入口を共有したまま通りを視界から外します。[単体テスト](test/TestPluginRpg2dKit.flix)

## 装備

`Plugin.Loadout.Slots` は装備枠の ID と品物の ID の対応表です。どちらも Int32 です。同じ種類の剣を二刀流にする場合は、剣ごとに別の ID を割り当てます。

- `Plugin.Loadout.empty()` で装備なしの状態を作ります。
- `Plugin.Loadout.at(slot, slots)` は指定した枠の品物を Some で返します。空き枠なら None です。
- `Plugin.Loadout.equip(slot, id, slots)` は同じ品物をほかの枠から外し、指定した枠に装備します。元の装備は上書きされます。
- `Plugin.Loadout.remove(id, slots)` は指定した品物を外します。未装備なら状態は変わりません。

所持品、装備できる枠の判定、能力値への反映はゲーム側で管理します。[装備の単体テスト](test/TestPluginLoadout.flix) と [Trade との併用例](../../testdata/plugin-composition/TestEquippedTrade.flix) では、持ち替えと売買成立時の装備解除を確認できます。
