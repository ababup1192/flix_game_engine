# Roguelike Kit

フロアごとに形の違う部屋を選び、中心を基準に反転して配置します。通路や宝箱のルールと乱数生成はゲーム側で指定します。

```sh
bin/fge plugin add roguelike-kit --example
```

- `Plugin.RoguelikeKit.draw(count, poolSize, pick)` は 0 から poolSize 未満の ID を重複なしで最大 count 件返します。負の件数は 0 として扱います。pick は抽選番号と残り件数を受け取り、残り件数未満の非負整数を返します。範囲外の値は剰余で範囲内に戻します。均等な抽選には指定範囲の一様乱数を使ってください。
- `Plugin.RoguelikeKit.contains(outline, room, x, y)` は中心からの距離が各軸の半径以内のとき、左右と上下の反転を適用し、形の ID と中心からの相対座標を outline に渡します。半径は 0 以上を指定します。各部屋の抽選と反転はフロア生成時に一度決めます。

- `Plugin.Corridor.connect(centers, horizontalFirst)` はリスト順に中心をつなぎ、両端を含む通路の座標集合を返します。各区間は true で横、false で縦から進みます。空なら空集合、1 点ならその点を返します。障害物や境界は考慮しないため、マップ内の中心を指定して結果を床に加えてください。[通路のテスト](test/TestPluginCorridor.flix)

[接続例](example.flix)では 2 部屋を配置します。同じファイルの `RoguelikeKitExample.route()` は 3 部屋をつなぎます。部屋の重なり判定、階段への到達可能性はゲーム側で確認してください。依存は core のみです。[テスト](test/TestPluginRoguelikeKit.flix)
