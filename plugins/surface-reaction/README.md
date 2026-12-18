# Surface Reaction

地面の加熱、冷却、油への延焼を扱う Feature です。core のみで使えます。

```sh
bin/fge plugin add surface-reaction --example
```

`Plugin.SurfaceReaction.Surface` は Dry、Oil、Fire、Water、Ice の5種類です。

- `Plugin.SurfaceReaction.heat(s)` は Oil を Fire に、Ice を Water に変えます。
- `Plugin.SurfaceReaction.chill(s)` は Fire を Dry に、Water を Ice に変えます。

それぞれ他の状態は変化しません。

`Plugin.SurfaceReaction.spread(fire, oil)` に火と油の座標集合を渡すと、火の上下左右に隣接している油の座標だけを返します。すでに燃えているマスは結果に含みません。1回の呼び出しで1マス先まで延焼します。負の座標も使えます。壁を越えて火が届かないようにする場合は、壁のマスを油の集合から除外してください。

ゲーム側で実行するタイミングを決め、結果を油の集合から除いて火の集合に加えます。消火の順番、燃焼時間、ダメージもゲーム側で決めます。[接続例](example.flix) の `SurfaceReactionExample.nextFire()` では油が2マス続いていても最初の1マスだけに火が移ります。

[単体テスト](test/TestPluginSurfaceReaction.flix)・[2D RPG Kit で視界内の延焼だけを表示する例](../../testdata/plugin-composition/TestVisibleFire.flix)
